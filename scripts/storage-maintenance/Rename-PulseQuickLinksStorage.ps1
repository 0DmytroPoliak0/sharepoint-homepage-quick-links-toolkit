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
    throw "This rename is only for the backed-up test site: $expectedSite"
}
if (-not (Get-Command Set-PnPList).Parameters.ContainsKey('Path')) {
    throw 'The installed Set-PnPList does not support -Path.'
}

$targets = @(
    [pscustomobject]@{
        Id = [guid]'fe459c49-3fad-40a2-8a0a-3eab1f18db29'
        Original = $baseline.Library
        Title = 'Pulse homepage quick links'
        Path = 'PulseHomepageQuickLinks'
    },
    [pscustomobject]@{
        Id = [guid]'90fdc4b1-8c5b-4ff9-8e3f-8282a9c29c76'
        Original = $baseline.Catalogue
        Title = 'Pulse homepage quick links catalogue'
        Path = 'Lists/PulseHomepageQuickLinksCatalogue'
    }
)

# Preflight both objects before making either change. Existing IDs are retained.
$lists = @(Get-PnPList -Connection $Connection -Includes RootFolder)
foreach ($target in $targets) {
    if ([guid]$target.Original.Id -ne $target.Id) {
        throw 'The backup contains an unexpected object ID.'
    }
    $current = $lists | Where-Object { $_.Id -eq $target.Id }
    $destination = '/sites/pulse-FH/' + $target.Path
    if (-not $current) { throw "Object $($target.Id) was not found." }
    if ($current.ItemCount -ne $target.Original.ItemCount) {
        throw 'The current item count differs from the backup. Check for intervening changes before renaming.'
    }
    if ($current.Title -notin @($target.Original.Title, $target.Title) -or
        $current.RootFolder.ServerRelativeUrl -notin @($target.Original.Url, $destination)) {
        throw "Unexpected title or URL for object $($target.Id). Check it before renaming."
    }
    if (@($lists | Where-Object {
        $_.Id -ne $target.Id -and
        ($_.Title -eq $target.Title -or $_.RootFolder.ServerRelativeUrl -eq $destination)
    }).Count) {
        throw "Another list already uses the destination title or URL: $($target.Title)"
    }
}

foreach ($target in $targets) {
    $destination = '/sites/pulse-FH/' + $target.Path
    $current = Get-PnPList -Identity $target.Id -Connection $Connection -Includes RootFolder
    if ($current.Title -ne $target.Title -or $current.RootFolder.ServerRelativeUrl -ne $destination) {
        Write-Host "Renaming $($current.Title)..."
        Set-PnPList -Identity $target.Id -Title $target.Title -Path $target.Path -Connection $Connection | Out-Null
    }
    $updated = Get-PnPList -Identity $target.Id -Connection $Connection -Includes RootFolder
    [pscustomobject]@{
        Title = $updated.Title
        Id = $updated.Id
        ItemCount = $updated.ItemCount
        Url = $updated.RootFolder.ServerRelativeUrl
    } | Format-List | Out-Host
    if ($updated.Title -ne $target.Title -or $updated.RootFolder.ServerRelativeUrl -ne $destination) {
        throw "The resulting title or URL did not match for $($target.Id). Do not create a replacement list."
    }
    if ($updated.ItemCount -ne $target.Original.ItemCount) {
        throw 'The current item count differs from the backup. Check for intervening changes before continuing.'
    }
}

Write-Host 'Both titles and URLs match the new names. Existing object IDs and item counts are unchanged.'
Write-Host 'Refresh test.aspx and check that your saved links and catalogue load.'
