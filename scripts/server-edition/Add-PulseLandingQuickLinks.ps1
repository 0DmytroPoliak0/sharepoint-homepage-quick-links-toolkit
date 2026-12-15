#Requires -Version 7.4
<#
.SYNOPSIS
Adds the Pulse homepage quick-link button to hub-associated homepages.
.DESCRIPTION
DryRun is the default. Apply is explicit. DryRun and WhatIf prevent all
SharePoint writes, including in Apply mode. Local reports are always written.
Only directly associated site collections are discovered; IncludeHubSite is opt-in.
#>
[CmdletBinding(SupportsShouldProcess, ConfirmImpact='Medium')]
param(
    [ValidateSet('DryRun','Apply')][string]$Mode='DryRun',
    [switch]$DryRun,
    [string[]]$SiteUrl,
    [string]$SiteListPath,
    [string[]]$ExcludeSiteUrl,
    [switch]$IncludeHubSite,
    [string]$HubSiteUrl='https://example.sharepoint.com/sites/sample-6a32ecd0',
    [string]$ReferenceSiteUrl='https://example.sharepoint.com/sites/sample-0ccefa8c',
    [string]$WebPartTitle='Pulse add homepage quick link',
    [string]$WebPartPropertiesPath,
    [guid]$ClientId='ec318d33-5d9e-5cc5-931d-0962596087e7',
    [ValidateSet('Interactive','DeviceLogin')][string]$Authentication='Interactive',
    [switch]$PersistLogin,
    [switch]$ForceAuthentication,
    [string]$ReportDirectory=(Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'PulseLandingQuickLinks\Reports'),
    [switch]$PassThru
)
$ErrorActionPreference='Stop'
Import-Module PnP.PowerShell -MinimumVersion 3.4.1 -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'PulseLandingQuickLinks.psm1') -Force -ErrorAction Stop
$options=@{}
foreach ($key in $PSBoundParameters.Keys) { if ($key -ne 'PassThru') { $options[$key]=$PSBoundParameters[$key] } }
$summary=Invoke-PulseLandingQuickLinks @options
if ($summary.FatalError) {
    Write-Host "`n$($summary.Mode) STOPPED at $($summary.FatalStage). $($summary.Processed) of $($summary.Sites) selected sites inspected."
    Write-Host "Error: $($summary.FatalError)"
} else {
    Write-Host "`n$($summary.Mode): $($summary.Sites) sites; $($summary.Planned) planned; $($summary.Applied) verified changes; $($summary.AlreadyPresent) already correct; $($summary.Blocked) blocked; $($summary.Failed) failures."
}
Write-Host "Reports: $($summary.ReportDirectory)"
if ($PassThru) { $summary }
if ($summary.FatalError -or $summary.Failed -gt 0 -or $summary.Blocked -gt 0) {
    $reports=if ($summary.FatalError) {'Summary.json and Journal.jsonl; Results.csv is created only after site inspection starts'} else {'Results.csv, Summary.json and Journal.jsonl'}
    throw "Run needs review. See $reports in $($summary.ReportDirectory). $($summary.FatalError)"
}
