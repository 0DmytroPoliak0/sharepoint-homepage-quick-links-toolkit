#Requires -Version 7.4
<#
.SYNOPSIS
Collects the failed pilot's backup and current page data without SharePoint writes.
.DESCRIPTION
Reads one known test homepage and packages the existing pilot reports, original
Before backup, current raw page/header fields, model metadata and control inventory.
No page is saved, published, restored, checked in/out, or otherwise modified.
#>
[CmdletBinding()]
param(
    [string]$RunDirectory=(Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'PulseLandingQuickLinks\Reports\20261105-215147Z-Apply-cae1c526'),
    [string]$OutputDirectory=$PSScriptRoot,
    [guid]$ClientId='ec318d33-5d9e-5cc5-931d-0962596087e7',
    [switch]$ForceAuthentication
)
$ErrorActionPreference='Stop'
$site='https://example.sharepoint.com/sites/sample-e4263878'
$run=(Resolve-Path -LiteralPath $RunDirectory -ErrorAction Stop).Path
$summary=Get-Content -LiteralPath (Join-Path $run 'Summary.json') -Raw | ConvertFrom-Json -ErrorAction Stop
$rows=@(Import-Csv -LiteralPath (Join-Path $run 'Results.csv') -ErrorAction Stop)
if ($summary.Mode -ne 'Apply' -or $rows.Count -ne 1 -or $rows[0].SiteUrl -ne $site) {
    throw 'This collector is limited to the one-site PulseTestSiteCreation09-FH Apply run.'
}
$backupPath=[IO.Path]::GetFullPath([string]$rows[0].BackupPath)
if (-not $backupPath.StartsWith($run.TrimEnd('\')+'\',[StringComparison]::OrdinalIgnoreCase) -or -not [IO.File]::Exists($backupPath)) {
    throw 'The original Before backup must exist inside this pilot report folder.'
}
$backup=Get-Content -LiteralPath $backupPath -Raw | ConvertFrom-Json -ErrorAction Stop
if ($backup.SiteUrl -ne $site) { throw 'Backup site does not match the known pilot site.' }
$outputRoot=[IO.Path]::GetFullPath($OutputDirectory)
$null=[IO.Directory]::CreateDirectory($outputRoot)
$collection=Join-Path $outputRoot ('PilotDiagnostics-'+[datetime]::UtcNow.ToString('yyyyMMdd-HHmmss')+'Z-'+[guid]::NewGuid().ToString('N').Substring(0,8))
$null=[IO.Directory]::CreateDirectory($collection)
foreach ($file in Get-ChildItem -LiteralPath $run -File | Where-Object Extension -In @('.json','.jsonl','.csv')) {
    Copy-Item -LiteralPath $file.FullName -Destination (Join-Path $collection $file.Name) -ErrorAction Stop
}
Write-Host "Diagnostics only. Reading $site; no SharePoint writes."
$readSucceeded=$false
try {
    Import-Module PnP.PowerShell -MinimumVersion 3.2.0 -ErrorAction Stop
    Import-Module (Join-Path $PSScriptRoot 'PulseLandingQuickLinks.psm1') -Force -ErrorAction Stop
    $module=Get-Module PulseLandingQuickLinks
    & $module {
        param($site,$clientId,$forceAuthentication,$collection)
        $connection=$null
        try {
            $connection=Open-HqlConnection -Url $site -ClientId $clientId -Authentication Interactive -ForceAuthentication:$forceAuthentication
            $landing=Get-HqlLanding $connection $site -DiagnosticDirectory $collection
            Write-HqlJson (Join-Path $collection 'CurrentPage.json') ([ordered]@{
                CapturedUtc=[datetime]::UtcNow.ToString('o')
                SiteUrl=$site;FileRef=$landing.FileRef;PageName=$landing.PageName
                ListId=[string]$landing.List.Id;ItemId=$landing.Snapshot.Id;FileState=$landing.State
                Fields=$landing.Snapshot.FieldValues
                Controls=@(Get-HqlControlInventory $landing.Page)
                LayoutType=[string]$landing.Page.LayoutType
                PageHeaderType=[string]$landing.Page.PageHeader.Type
                HeaderControls=@(foreach($control in $landing.Page.HeaderControls){[pscustomobject]@{InstanceId=[string]$control.InstanceId;WebPartId=[string](Get-HqlProperty $control 'WebPartId' '');PropertiesJson=[string](Get-HqlProperty $control 'PropertiesJson' '')}})
                Sections=@(foreach($section in $landing.Page.Sections){[pscustomobject]@{Order=$section.Order;Type=[string]$section.Type;Columns=@(foreach($column in $section.Columns){[pscustomobject]@{Order=$column.Order;IsVertical=$column.IsVerticalSectionColumn;LayoutIndex=$column.LayoutIndex;ColumnFactor=$column.ColumnFactor}})}})
                Account=[string]$landing.Web.CurrentUser.LoginName
                PnPVersion=[string](Get-Module PnP.PowerShell | Select-Object -First 1 -ExpandProperty Version)
            })
        } finally { Close-HqlConnection $connection }
    } $site $ClientId $ForceAuthentication $collection
    $readSucceeded=$true
} catch {
    [ordered]@{Message=$_.Exception.Message;ExceptionType=$_.Exception.GetType().FullName;Stack=$_.ScriptStackTrace} |
        ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $collection 'CurrentReadError.json') -Encoding utf8
    Write-Warning "Current-page read failed; original reports and backup will still be packaged. $($_.Exception.Message)"
}
$zip=Join-Path $outputRoot 'HPQL-pilot-diagnostics.zip'
$files=@(Get-ChildItem -LiteralPath $collection -File | Select-Object -ExpandProperty FullName)
Compress-Archive -LiteralPath $files -DestinationPath $zip -Force -ErrorAction Stop
Write-Host "Current page read succeeded: $readSucceeded"
Write-Host "ZIP: $zip"
Write-Host 'SharePoint writes performed by this collector: 0. Keep the pilot unchanged until its header is reviewed.'
[pscustomobject]@{ZipPath=$zip;CurrentPageRead=$readSucceeded;FileCount=$files.Count;CollectionDirectory=$collection}
