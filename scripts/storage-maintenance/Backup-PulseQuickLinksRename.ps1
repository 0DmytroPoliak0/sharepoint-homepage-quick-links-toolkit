#Requires -Version 7.4
#Requires -Modules PnP.PowerShell

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [object]$Connection,

    [string]$BackupParent = (Join-Path $env:USERPROFILE 'Downloads')
)

$ErrorActionPreference = 'Stop'
$siteUrl = 'https://example.sharepoint.com/sites/sample-6a32ecd0'
$libraryId = [guid]'fe459c49-3fad-40a2-8a0a-3eab1f18db29'
$catalogId = [guid]'90fdc4b1-8c5b-4ff9-8e3f-8282a9c29c76'

# Read from the confirmed objects by ID. This script makes no SharePoint writes.
$web = Get-PnPWeb -Connection $Connection
if ($web.Url.TrimEnd('/') -ne $siteUrl) {
    throw "Connect to $siteUrl before running this test-site backup."
}

$lists = @(Get-PnPList -Connection $Connection -Includes RootFolder)
$library = $lists | Where-Object { $_.Id -eq $libraryId }
$catalog = $lists | Where-Object { $_.Id -eq $catalogId }
if (-not $library -or -not $catalog) {
    throw 'The confirmed catalogue or library ID was not found. No rename has been made.'
}
if ($library.RootFolder.ServerRelativeUrl -ne '/sites/pulse-FH/MyFavourites' -or
    $catalog.RootFolder.ServerRelativeUrl -ne '/sites/pulse-FH/Lists/PulseFavouritesCatalog') {
    throw 'An existing URL differs from the recorded baseline. Check the current names before continuing.'
}

$targetUrls = @(
    '/sites/pulse-FH/PulseHomepageQuickLinks'
    '/sites/pulse-FH/Lists/PulseHomepageQuickLinksCatalogue'
)
$targetTitles = @(
    'Pulse homepage quick links'
    'Pulse homepage quick links catalogue'
)
foreach ($list in $lists) {
    if ($list.Id -notin @($libraryId, $catalogId) -and
        ($list.RootFolder.ServerRelativeUrl -in $targetUrls -or $list.Title -in $targetTitles)) {
        throw "A target name or URL is already used by '$($list.Title)'. No rename has been made."
    }
}

$backupPath = Join-Path $BackupParent ('PulseQuickLinks-before-rename-' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
if (Test-Path -LiteralPath $backupPath) {
    throw 'The backup directory already exists; rerun to generate a fresh directory name.'
}
$filesPath = Join-Path $backupPath 'personal-files'
New-Item -ItemType Directory -Path $filesPath -Force | Out-Null

$libraryItems = @(Get-PnPListItem -List $libraryId -Connection $Connection -PageSize 500 `
    -Query "<View Scope='RecursiveAll'><ViewFields><FieldRef Name='FileRef'/><FieldRef Name='FileLeafRef'/><FieldRef Name='FSObjType'/></ViewFields></View>")
$catalogItems = @(Get-PnPListItem -List $catalogId -Connection $Connection -PageSize 500)

# Keep original item IDs and field values; this is a content snapshot, not a recreation script.
$catalogSnapshot = @($catalogItems | ForEach-Object {
    [ordered]@{ Id = $_.Id; Fields = $_.FieldValues }
})
ConvertTo-Json -InputObject $catalogSnapshot -Depth 20 |
    Set-Content -LiteralPath (Join-Path $backupPath 'catalogue-items.json') -Encoding utf8
Export-Clixml -InputObject $catalogSnapshot -LiteralPath (Join-Path $backupPath 'catalogue-items.clixml') -Depth 20
ConvertTo-Json -InputObject @($libraryItems | ForEach-Object {
    [ordered]@{ Id = $_.Id; Fields = $_.FieldValues }
}) -Depth 10 | Set-Content -LiteralPath (Join-Path $backupPath 'library-items.json') -Encoding utf8

$fileRecords = @()
foreach ($item in $libraryItems) {
    if ([int]$item.FieldValues['FSObjType'] -ne 0) { continue }
    $url = [string]$item.FieldValues['FileRef']
    $prefix = $library.RootFolder.ServerRelativeUrl.TrimEnd('/') + '/'
    if (-not $url.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
        throw "File is outside the confirmed library: $url"
    }
    $relativePath = $url.Substring($prefix.Length)
    $localPath = [IO.Path]::GetFullPath((Join-Path $filesPath $relativePath))
    $allowedPrefix = [IO.Path]::GetFullPath($filesPath).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
    if (-not $localPath.StartsWith($allowedPrefix, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'A file backup path resolves outside the backup directory.'
    }
    $localFolder = Split-Path -Path $localPath -Parent
    New-Item -ItemType Directory -Path $localFolder -Force | Out-Null
    Get-PnPFile -Url $url -Connection $Connection -AsFile -Path $localFolder -Filename ([IO.Path]::GetFileName($localPath)) | Out-Null
    if (-not (Test-Path -LiteralPath $localPath -PathType Leaf)) {
        throw "The file download was not found: $localPath"
    }
    $fileRecords += [ordered]@{
        Id = $item.Id
        Url = $url
        RelativePath = $relativePath
        Length = (Get-Item -LiteralPath $localPath).Length
        SHA256 = (Get-FileHash -LiteralPath $localPath -Algorithm SHA256).Hash
    }
}

# Include catalogue attachments if any exist.
$attachmentRecords = @()
foreach ($item in $catalogItems) {
    if (-not $item.FieldValues['Attachments']) { continue }
    $attachments = @(Get-PnPProperty -ClientObject $item -Property AttachmentFiles -Connection $Connection)
    foreach ($attachment in $attachments) {
        $attachmentPath = Join-Path (Join-Path $backupPath 'catalogue-attachments') ([string]$item.Id)
        New-Item -ItemType Directory -Path $attachmentPath -Force | Out-Null
        Get-PnPFile -Url $attachment.ServerRelativeUrl -Connection $Connection -AsFile -Path $attachmentPath -Filename $attachment.FileName | Out-Null
        $localAttachment = Join-Path $attachmentPath $attachment.FileName
        if (-not (Test-Path -LiteralPath $localAttachment -PathType Leaf)) {
            throw "An attachment download was not found: $localAttachment"
        }
        $attachmentRecords += [ordered]@{
            ItemId = $item.Id
            Url = $attachment.ServerRelativeUrl
            FileName = $attachment.FileName
            SHA256 = (Get-FileHash -LiteralPath $localAttachment -Algorithm SHA256).Hash
        }
    }
}

$supportsPath = (Get-Command Set-PnPList -ErrorAction Stop).Parameters.ContainsKey('Path')
$baseline = [ordered]@{
    CapturedAt = (Get-Date).ToString('o')
    SiteUrl = $siteUrl
    Library = [ordered]@{
        Id = $library.Id.ToString()
        Title = $library.Title
        Url = $library.RootFolder.ServerRelativeUrl
        ItemCount = $library.ItemCount
        CapturedItemCount = $libraryItems.Count
        Files = $fileRecords
    }
    Catalogue = [ordered]@{
        Id = $catalog.Id.ToString()
        Title = $catalog.Title
        Url = $catalog.RootFolder.ServerRelativeUrl
        ItemCount = $catalog.ItemCount
        CapturedItemCount = $catalogItems.Count
        ItemIds = @($catalogItems | ForEach-Object { $_.Id })
        Attachments = $attachmentRecords
    }
    SupportsSetListPath = $supportsPath
}
ConvertTo-Json -InputObject $baseline -Depth 12 |
    Set-Content -LiteralPath (Join-Path $backupPath 'baseline.json') -Encoding utf8

Write-Host "Backup complete: $backupPath"
Write-Host "Personal files downloaded: $($fileRecords.Count)"
Write-Host "Catalogue items captured: $($catalogItems.Count)"
Write-Host "Catalogue attachments downloaded: $($attachmentRecords.Count)"
Write-Host "Set-PnPList supports -Path: $supportsPath"
Write-Host 'SharePoint titles, URLs, content and permissions have not been changed.'
