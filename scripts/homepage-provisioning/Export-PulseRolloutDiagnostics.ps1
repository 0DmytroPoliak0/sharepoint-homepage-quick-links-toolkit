#Requires -Version 7.4
<#
.SYNOPSIS
Collects an Apply run and reads its failed pages without changing SharePoint.
.DESCRIPTION
Copies existing reports/backups, then reads the current homepages for Failed and
NeedsReviewAfterWrite rows. Read errors are recorded and collection continues.
No Save, Publish, restore, check-in/out, update or other SharePoint write is used.
#>
[CmdletBinding()]
param(
    [string]$RunDirectory=(Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'PulseLandingQuickLinks\Reports\20261106-001012Z-Apply-42915e4b'),
    [string]$OutputDirectory=$PSScriptRoot,
    [guid]$ClientId='ec318d33-5d9e-5cc5-931d-0962596087e7',
    [switch]$ForceAuthentication,
    [switch]$ReportsOnly
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$run=(Resolve-Path -LiteralPath $RunDirectory -ErrorAction Stop).Path
$summary=Get-Content -LiteralPath (Join-Path $run 'Summary.json') -Raw | ConvertFrom-Json -ErrorAction Stop
$rows=@(Import-Csv -LiteralPath (Join-Path $run 'Results.csv') -ErrorAction Stop)
if($summary.Mode -ne 'Apply' -or $summary.HubSiteUrl -ne 'https://example.sharepoint.com/sites/sample-6a32ecd0') {throw 'Expected a Pulse hub Apply run.'}
if($rows.Count -ne [int]$summary.Processed) {throw 'Results.csv row count differs from the source summary.'}
$targets=@($rows | Where-Object Status -In @('Failed','NeedsReviewAfterWrite'))
foreach($row in $targets) {
    $siteUri=$null
    if(-not [uri]::TryCreate($row.SiteUrl,[UriKind]::Absolute,[ref]$siteUri) -or $siteUri.Scheme -ne 'https' -or
        $siteUri.Host -ne 'intranet.example.org' -or -not $siteUri.IsDefaultPort -or $siteUri.UserInfo -or
        $siteUri.Query -or $siteUri.Fragment -or $siteUri.AbsolutePath -notmatch '^/(sites|teams)/[^/]+/?$') {throw 'A failed result contains an unexpected site URL; no connection was opened.'}
}
if(@($targets | ForEach-Object SiteUrl | Sort-Object -Unique).Count -ne $targets.Count) {throw 'Failed results contain duplicate site URLs.'}
$outputRoot=[IO.Path]::GetFullPath($OutputDirectory)
$collection=Join-Path $outputRoot ('RolloutDiagnostics-'+[datetime]::UtcNow.ToString('yyyyMMdd-HHmmss')+'Z-'+[guid]::NewGuid().ToString('N').Substring(0,8))
$original=Join-Path $collection 'OriginalRun'
$currentRoot=Join-Path $collection 'CurrentPages'
$null=[IO.Directory]::CreateDirectory($original)
$null=[IO.Directory]::CreateDirectory($currentRoot)
$manifest=@(foreach($file in Get-ChildItem -LiteralPath $run -File | Where-Object Extension -In @('.json','.jsonl','.csv')) {
    $destination=Join-Path $original $file.Name
    [IO.File]::Copy($file.FullName,$destination)
    $sourceHash=(Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
    if($sourceHash -ne (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash){throw ('Report copy differs from source: '+$file.Name)}
    [ordered]@{File=$file.Name;SHA256=$sourceHash;Bytes=$file.Length}
})
function Write-CollectorJson([string]$Path,$Value) {[IO.File]::WriteAllText($Path,(ConvertTo-Json -InputObject $Value -Depth 100),[Text.UTF8Encoding]::new($false))}
Write-CollectorJson (Join-Path $collection 'OriginalFileHashes.json') $manifest
Write-Host "Diagnostics only: $($targets.Count) failed results selected. SharePoint writes: 0."
$captures=[Collections.Generic.List[object]]::new()
$collectionError=''
try {
    if(-not $ReportsOnly -and $targets.Count) {
        Import-Module PnP.PowerShell -MinimumVersion 3.2.0 -ErrorAction Stop
        Import-Module (Join-Path $PSScriptRoot 'PulseLandingQuickLinks.psm1') -Force -ErrorAction Stop
        $module=Get-Module PulseLandingQuickLinks
        Write-CollectorJson (Join-Path $collection 'Runtime.json') ([ordered]@{
            PowerShell=[string]$PSVersionTable.PSVersion
            PnPVersion=[string](Get-Module PnP.PowerShell | Select-Object -First 1 -ExpandProperty Version)
            ModuleSHA256=(Get-FileHash -LiteralPath (Join-Path $PSScriptRoot 'PulseLandingQuickLinks.psm1')).Hash
        })
        $number=0
        foreach($row in $targets) {
            $number++
            $pageDirectory=Join-Path $currentRoot ('{0:D3}' -f $number)
            $null=[IO.Directory]::CreateDirectory($pageDirectory)
            $record=[pscustomobject][ordered]@{SiteUrl=$row.SiteUrl;OriginalStatus=$row.Status;OriginalMessage=$row.Message;CaptureDirectory=('CurrentPages/{0:D3}' -f $number);ReadSucceeded=$false;Error=''}
            Write-Host "[$number/$($targets.Count)] Reading $($row.SiteUrl)"
            try {
                & $module {
                    param($site,$clientId,$forceAuthentication,$directory)
                    $connection=$null
                    try {
                        $connection=Open-HqlConnection -Url $site -ClientId $clientId -Authentication Interactive -ForceAuthentication:$forceAuthentication
                        $landing=Get-HqlLanding $connection $site -DiagnosticDirectory $directory
                        Write-HqlJson (Join-Path $directory 'CurrentPage.json') ([ordered]@{
                            CapturedUtc=[datetime]::UtcNow.ToString('o');SiteUrl=$site
                            FileRef=$landing.FileRef;WelcomePage=$landing.WelcomePage;PageName=$landing.PageName
                            ListId=[string]$landing.List.Id;ItemId=$landing.Snapshot.Id;FileState=$landing.State
                            Fields=$landing.Snapshot.FieldValues;Controls=@(Get-HqlControlInventory $landing.Page)
                            LayoutType=[string]$landing.Page.LayoutType
                            PageHeaderType=[string](Get-HqlProperty (Get-HqlProperty $landing.Page 'PageHeader') 'Type' '')
                            HeaderControls=@(foreach($control in @(Get-HqlProperty $landing.Page 'HeaderControls' @())){
                                [ordered]@{InstanceId=[string](Get-HqlProperty $control 'InstanceId' '');WebPartId=[string](Get-HqlProperty $control 'WebPartId' '');PropertiesJson=[string](Get-HqlProperty $control 'PropertiesJson' '')}
                            })
                            Sections=@(foreach($section in $landing.Page.Sections){
                                [ordered]@{Order=$section.Order;Type=[string](Get-HqlProperty $section 'Type' '');Columns=@(foreach($column in $section.Columns){
                                    [ordered]@{Order=$column.Order;IsVertical=$column.IsVerticalSectionColumn;LayoutIndex=(Get-HqlProperty $column 'LayoutIndex');ColumnFactor=(Get-HqlProperty $column 'ColumnFactor')}
                                })}
                            })
                            Account=[string]$landing.Web.CurrentUser.LoginName
                        })
                    } finally {Close-HqlConnection $connection}
                } $row.SiteUrl $ClientId ($ForceAuthentication -and $number -eq 1) $pageDirectory
                $record.ReadSucceeded=$true
            } catch {
                $record.Error=$_.Exception.Message
                Write-CollectorJson (Join-Path $pageDirectory 'ReadError.json') ([ordered]@{SiteUrl=$row.SiteUrl;Message=$_.Exception.Message;Stack=$_.ScriptStackTrace})
                Write-Warning "Read failed; continuing: $($record.Error)"
            }
            $captures.Add($record)
            Write-CollectorJson (Join-Path $collection 'CaptureIndex.json') @($captures)
        }
    }
} catch {
    $collectionError=$_.Exception.Message
    Write-CollectorJson (Join-Path $collection 'CollectionError.json') ([ordered]@{Message=$collectionError;Stack=$_.ScriptStackTrace})
    Write-Warning "Current-page collection stopped. Original reports will still be packaged: $collectionError"
}
Write-CollectorJson (Join-Path $collection 'CaptureIndex.json') @($captures)
$result=[ordered]@{
    SourceRun=$run;SourceSites=[int]$summary.Sites;SourceApplied=[int]$summary.Applied;SourceAlreadyPresent=[int]$summary.AlreadyPresent
    SourceBlocked=[int]$summary.Blocked;SourceFailed=[int]$summary.Failed;SelectedPages=$targets.Count
    CurrentPageReads=@($captures | Where-Object ReadSucceeded -EQ $true).Count
    CurrentReadFailures=@($captures | Where-Object ReadSucceeded -EQ $false).Count
    ReportsOnly=[bool]$ReportsOnly;CollectionError=$collectionError;SharePointWrites=0;OriginalFiles=$manifest.Count
}
Write-CollectorJson (Join-Path $collection 'CollectionSummary.json') $result
$zip=Join-Path $outputRoot ('HPQL-'+(Split-Path $collection -Leaf)+'.zip')
[IO.Compression.ZipFile]::CreateFromDirectory($collection,$zip,[IO.Compression.CompressionLevel]::Optimal,$false)
Write-Host "`nCaptured current pages: $($result.CurrentPageReads)/$($targets.Count). Read errors: $($result.CurrentReadFailures)."
Write-Host 'SharePoint writes: 0. Original run reports/backups were copied unchanged.'
Write-Host "ZIP: $zip"
[pscustomobject]@{ZipPath=$zip;CollectionDirectory=$collection;Selected=$targets.Count;Captured=$result.CurrentPageReads;ReadErrors=$result.CurrentReadFailures;CollectionError=$collectionError;SharePointWrites=0}
