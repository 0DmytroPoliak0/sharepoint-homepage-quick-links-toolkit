#Requires -Version 7.4
<#
.SYNOPSIS
Verifies and completes publication of the already-saved test-site pilot.
.DESCRIPTION
DryRun is the default. Publish is explicit. This command never calls Save,
adds a button, restores fields, or changes another site. Original backup and
current captured diagnostics are mandatory. It rejects changed source/live data
and records an attempt receipt before publication to prevent an automatic retry.
#>
[CmdletBinding(SupportsShouldProcess,ConfirmImpact='Medium')]
param(
    [string]$DiagnosticDirectory=(Join-Path $PSScriptRoot 'PilotDiagnostics-20261105-220600Z-07f9c8c3'),
    [ValidateSet('DryRun','Publish')][string]$Mode='DryRun',
    [switch]$DryRun,
    [guid]$ClientId='ec318d33-5d9e-5cc5-931d-0962596087e7',
    [switch]$ForceAuthentication,
    [string]$ReportDirectory=(Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'PulseLandingQuickLinks\ResumeReports'),
    [switch]$PassThru
)
$ErrorActionPreference='Stop'
Import-Module PnP.PowerShell -MinimumVersion 3.2.0 -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'PulseLandingQuickLinks.psm1') -Force -ErrorAction Stop
$options=@{}
foreach($key in $PSBoundParameters.Keys){if($key -ne 'PassThru'){$options[$key]=$PSBoundParameters[$key]}}
$summary=Invoke-PulsePilotResume @options
Write-Host "`n$($summary.Mode): $($summary.Status). Publish calls attempted: $($summary.PublishCallsAttempted). Verified: $($summary.Verified)."
Write-Host $summary.Message
Write-Host "Reports: $($summary.ReportDirectory)"
if($PassThru){$summary}
if($summary.Status -in @('Blocked','NeedsReviewAfterWrite','Declined')){throw "Pilot publication needs review: $($summary.Message) Reports: $($summary.ReportDirectory)"}
