#Requires -Version 7.4
#Requires -Modules PnP.PowerShell

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [object]$Connection,
    [string]$BaselinePath = 'workspace'
)

$ErrorActionPreference = 'Stop'
$expectedSite = 'https://example.sharepoint.com/sites/sample-6a32ecd0'
$baseline = Get-Content -LiteralPath $BaselinePath -Raw | ConvertFrom-Json
if ($baseline.SiteUrl -ne $expectedSite -or
    (Get-PnPWeb -Connection $Connection).Url.TrimEnd('/') -ne $expectedSite) {
    throw "Use the backed-up test-site connection: $expectedSite"
}
$libraryId = [guid]'fe459c49-3fad-40a2-8a0a-3eab1f18db29'
$catalogueId = [guid]'90fdc4b1-8c5b-4ff9-8e3f-8282a9c29c76'
if ([guid]$baseline.Library.Id -ne $libraryId -or [guid]$baseline.Catalogue.Id -ne $catalogueId) {
    throw 'The backup contains unexpected storage IDs.'
}
$library = Get-PnPList -Identity $libraryId -Connection $Connection -Includes RootFolder
$catalogue = Get-PnPList -Identity $catalogueId -Connection $Connection -Includes RootFolder
if ($library.Title -ne 'Pulse homepage quick links' -or
    $library.RootFolder.ServerRelativeUrl -ne '/sites/pulse-FH/PulseHomepageQuickLinks' -or
    $catalogue.Title -ne 'Pulse homepage quick links catalogue' -or
    $catalogue.RootFolder.ServerRelativeUrl -ne '/sites/pulse-FH/Lists/PulseHomepageQuickLinksCatalogue') {
    throw 'A renamed title or URL does not match the requested value.'
}
if ($library.ItemCount -ne $baseline.Library.ItemCount -or
    $catalogue.ItemCount -ne $baseline.Catalogue.ItemCount) {
    throw 'Item counts differ from the backup. Check for changes made since the backup; do not restore files automatically.'
}

$catalogueItems = @(Get-PnPListItem -List $catalogueId -Connection $Connection -PageSize 500)
$expectedCatalogueIds = @($baseline.Catalogue.ItemIds | Sort-Object)
$actualCatalogueIds = @($catalogueItems | ForEach-Object { $_.Id } | Sort-Object)
if (($expectedCatalogueIds -join ',') -ne ($actualCatalogueIds -join ',')) {
    throw 'Catalogue item IDs differ from the backup.'
}

$libraryItems = @(Get-PnPListItem -List $libraryId -Connection $Connection -PageSize 500 `
    -Query "<View Scope='RecursiveAll'><ViewFields><FieldRef Name='FileRef'/><FieldRef Name='FSObjType'/></ViewFields></View>")
$personalFiles = @($libraryItems | Where-Object { [int]$_.FieldValues['FSObjType'] -eq 0 })
$expectedFileIds = @($baseline.Library.Files | ForEach-Object { $_.Id } | Sort-Object)
$actualFileIds = @($personalFiles | ForEach-Object { $_.Id } | Sort-Object)
if (($expectedFileIds -join ',') -ne ($actualFileIds -join ',')) {
    throw 'Personal file item IDs differ from the backup.'
}

$matchingHashes = 0
foreach ($savedFile in $baseline.Library.Files) {
    $expectedUrl = $library.RootFolder.ServerRelativeUrl.TrimEnd('/') + '/' + $savedFile.RelativePath
    $currentFile = $personalFiles | Where-Object { $_.Id -eq $savedFile.Id }
    if ($currentFile.FieldValues['FileRef'] -ne $expectedUrl) {
        throw 'A personal file name or relative path differs from the backup.'
    }
    $stream = Get-PnPFile -Url $expectedUrl -AsMemoryStream -Connection $Connection
    if ($stream -isnot [IO.MemoryStream]) {
        throw 'The file read did not return a memory stream.'
    }
    try {
        $algorithm = [Security.Cryptography.SHA256]::Create()
        try { $currentHash = [BitConverter]::ToString($algorithm.ComputeHash($stream.ToArray())).Replace('-', '') }
        finally { $algorithm.Dispose() }
    } finally { $stream.Dispose() }
    if ($currentHash -ne $savedFile.SHA256) {
        throw 'A personal file differs from the backup. A save since the backup can cause this; do not overwrite it automatically.'
    }
    $matchingHashes++
}

Write-Host 'Storage titles and URLs: correct'
Write-Host "Catalogue item IDs: unchanged ($($catalogueItems.Count) items)"
Write-Host "Personal file IDs and filenames: unchanged ($($personalFiles.Count) files)"
Write-Host "Personal file contents match backup: $matchingHashes/$($baseline.Library.Files.Count)"
Write-Host 'Verification passed. No SharePoint content or settings were changed.'
