#Requires -Version 7.4
# Offline recovery regression harness. Network operations are replaced.
[CmdletBinding()]
param(
    [version]$PnPModuleVersion,
    [string]$FixtureDirectory=(Join-Path $PSScriptRoot 'PilotReview-20261105-215147')
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if ($PSBoundParameters.ContainsKey('PnPModuleVersion')) {Import-Module PnP.PowerShell -RequiredVersion $PnPModuleVersion}
else {Import-Module PnP.PowerShell -MinimumVersion 3.2.0}
Import-Module (Join-Path $PSScriptRoot 'PulseLandingQuickLinks.psm1') -Force
$module=Get-Module PulseLandingQuickLinks
$testRoot=Join-Path $PSScriptRoot ('ResumeTestResults/'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($testRoot)
[ordered]@{PowerShell=[string]$PSVersionTable.PSVersion;PnPVersion=[string](Get-Module PnP.PowerShell | Select-Object -First 1 -ExpandProperty Version)} | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $testRoot 'Test-Environment.json')
$results=& $module {
    param($testRoot,$fixtures)
    $script:Cases=[Collections.Generic.List[object]]::new()
    function Assert($Condition,[string]$Message) {if (-not $Condition) {throw $Message}}
    function Case([string]$Name,[scriptblock]$Body) {
        try {Reset;& $Body;Assert ($script:Saves -eq 0) 'Recovery called Save';$script:Cases.Add([pscustomobject]@{Test=$Name;Passed=$true;Message=''})}
        catch {$script:Cases.Add([pscustomobject]@{Test=$Name;Passed=$false;Message=$_.Exception.Message})}
    }
    function Reset {
        $script:CaseRoot=Join-Path $testRoot ([guid]::NewGuid().ToString('N'))
        $script:Source=Join-Path $script:CaseRoot 'Source'
        $script:Reports=Join-Path $script:CaseRoot 'Reports'
        $null=[IO.Directory]::CreateDirectory($script:Source)
        foreach($name in @('Summary.json','Results.csv','CurrentPage.json','Component.json','Journal.jsonl')) {
            [IO.File]::Copy((Join-Path $fixtures $name),(Join-Path $script:Source $name))
        }
        foreach($backup in @(Get-ChildItem -LiteralPath $fixtures -Filter 'Before-*.json' -File)) {[IO.File]::Copy($backup.FullName,(Join-Path $script:Source $backup.Name))}
        $script:Live=Get-Content -LiteralPath (Join-Path $script:Source 'CurrentPage.json') -Raw | ConvertFrom-Json -AsHashtable -Depth 100
        $script:Original=Read-HqlPilotResumeSource $script:Source
        $script:Publishes=0;$script:Saves=0;$script:Connects=0;$script:Reads=0
        $script:FailPublish=$false;$script:BadPublishedContent=$false;$script:DriftAt=0;$script:WrongHub=$false;$script:CompetingReceipt=$false
        $script:Locked=$false;$script:Approval=$false;$script:CanEdit=$true;$script:HeaderType='PageTitleWebPart'
    }
    function Open-HqlConnection {param($Url,$ClientId,$Authentication,$ForceAuthentication);$script:Connects++;[pscustomobject]@{Url=$Url;Context=$null}}
    function Get-PnPSite {
        param($Includes,$Connection,$ErrorAction)
        [pscustomobject]@{Id=[guid]'a7dac35f-8013-40f7-b25b-e3fe33d4e78a';Url=$Connection.Url;IsHubSite=$false;HubSiteId=$(if($script:WrongHub){[guid]::Empty}else{$script:Original.HubId})}
    }
    function Get-PnPProperty {param($ClientObject,$Property,$Connection,$ErrorAction)}
    function Start-Sleep {param($Seconds)}
    function Get-HqlLanding {
        param($Connection,$SiteUrl,$DiagnosticDirectory)
        $script:Reads++
        if($script:DriftAt -gt 0 -and $script:Reads -ge $script:DriftAt){$script:Live.Fields.Title='Concurrent editor change'}
        if($script:CompetingReceipt -and $script:Reads -eq 3){Write-HqlJson (Join-Path $script:Reports ('Publication-'+$script:Original.Signature+'.json')) ([ordered]@{Signature=$script:Original.Signature;SiteUrl=$script:Original.SiteUrl;State='Attempted'})}
        $live=$script:Live
        $page=[pscustomobject]@{Controls=[Collections.Generic.List[object]]::new();Sections=[Collections.Generic.List[object]]::new();PageHeader=[pscustomobject]@{Type=$script:HeaderType};LayoutType='Article';ScheduledPublishDate=$null}
        $sections=@{};$columns=@{}
        foreach($entry in $live.Controls) {
            $sectionKey=[string]$entry.Section
            if(-not $sections.ContainsKey($sectionKey)) {
                $section=[pscustomobject]@{Order=[float]$entry.Section;Columns=[Collections.Generic.List[object]]::new()}
                $sections[$sectionKey]=$section;$page.Sections.Add($section)
            }
            $section=$sections[$sectionKey];$columnKey=$sectionKey+':'+$entry.Column
            if(-not $columns.ContainsKey($columnKey)) {
                $column=[pscustomobject]@{Order=[int]$entry.Column;Section=$section;IsVerticalSectionColumn=[bool]$entry.Vertical;Page=$page}
                $column | Add-Member ScriptProperty Controls {@($this.Page.Controls | Where-Object {[object]::ReferenceEquals($_.Column,$this)})}
                $columns[$columnKey]=$column;$section.Columns.Add($column)
            }
            $control=[pscustomobject]@{}
            foreach($key in $entry.Keys){$control | Add-Member NoteProperty $key $entry[$key]}
            $control.Section=$section;$control.Column=$columns[$columnKey]
            $page.Controls.Add($control)
        }
        $page | Add-Member ScriptMethod Save {$script:Saves++;throw 'Save is forbidden in recovery'}
        $page | Add-Member ScriptMethod Publish {
            param($Comment)
            $script:Publishes++
            if($script:FailPublish){throw 'Simulated ambiguous Publish failure'}
            $script:Live.FileState.MajorVersion=10;$script:Live.FileState.MinorVersion=0;$script:Live.FileState.Version='10.0';$script:Live.FileState.Level='Published'
            $script:Live.Fields._UIVersionString='10.0'
            if($script:BadPublishedContent){$script:Live.Controls[0].PropertiesJson='{"title":"wrong"}'}
        }
        $fields=@{};foreach($key in $live.Fields.Keys){$fields[$key]=$live.Fields[$key]}
        $permission=[pscustomobject]@{Allowed=$script:CanEdit};$permission | Add-Member ScriptMethod Has {param($Kind);$this.Allowed}
        $item=[pscustomobject]@{Id=[int]$live.ItemId;FieldValues=$fields;EffectiveBasePermissions=$permission}
        $state=@{};foreach($key in $live.FileState.Keys){$state[$key]=$live.FileState[$key]};$state.Locked=$script:Locked
        [pscustomobject]@{FileRef=$live.FileRef;WelcomePage=$script:Original.Before.WelcomePage;Snapshot=(Get-HqlPageSnapshot $item);Item=$item;Page=$page;State=[pscustomobject]$state;List=[pscustomobject]@{Id=[guid]$live.ListId;ForceCheckout=$false;EnableModeration=$script:Approval;EnableVersioning=$true;EnableMinorVersions=$true}}
    }
    function Run([hashtable]$Extra=@{}) {
        $options=@{DiagnosticDirectory=$script:Source;ReportDirectory=$script:Reports;Confirm=$false}
        foreach($key in $Extra.Keys){$options[$key]=$Extra[$key]}
        Invoke-PulsePilotResume @options
    }
    function Blocked($Result) {Assert ($Result.Status -eq 'Blocked' -and $script:Publishes -eq 0) ($Result | ConvertTo-Json -Compress)}
    function RejectSource {
        $rejected=$false
        try{$null=Run}catch{$rejected=$true}
        Assert ($rejected -and $script:Connects -eq 0 -and $script:Publishes -eq 0) 'Invalid source was not rejected before connecting'
    }
    Case 'Captured pilot preserves all 11 original controls and permits only its empty legacy placeholder' {
        $landing=Get-HqlLanding $null $script:Original.SiteUrl ''
        Assert-HqlPreservedControls $script:Original.Controls @(Get-HqlControlInventory $landing.Page) $script:Original.ButtonId Add
        Assert ((Get-HqlHeaderComparison $script:Original.Before.Snapshot.FieldValues.LayoutWebpartsContent $landing.Snapshot.FieldValues.LayoutWebpartsContent $script:Original.Controls $landing.Page) -eq 'EmptyPlaceholderNormalization') 'Captured header did not reproduce normalization'
    }
    Case 'Default recovery dry run is ready with zero publication calls' {$r=Run;Assert ($r.Mode -eq 'DryRun' -and $r.Status -eq 'ReadyToPublish' -and $script:Publishes -eq 0) $r.Message}
    Case 'Publish completes once with no Save or extra button' {$r=Run @{Mode='Publish'};Assert ($r.Status -eq 'PublishedAndVerified' -and $r.Verified -and $script:Publishes -eq 1 -and $script:Live.Controls.Count -eq 12) $r.Message}
    Case 'WhatIf forces read-only even when Publish requested' {$r=Run @{Mode='Publish';WhatIf=$true};Assert ($r.Mode -eq 'DryRun' -and $r.Status -eq 'ReadyToPublish' -and $script:Publishes -eq 0) $r.Message}
    Case 'DryRun switch overrides Publish' {$r=Run @{Mode='Publish';DryRun=$true};Assert ($r.Mode -eq 'DryRun' -and $r.Status -eq 'ReadyToPublish' -and $script:Publishes -eq 0) $r.Message}
    Case 'Changed persisted page blocks recovery' {$script:Live.Fields.Title='Changed';Blocked (Run @{Mode='Publish'})}
    Case 'Drift between verification and publication blocks recovery' {$script:DriftAt=3;Blocked (Run @{Mode='Publish'})}
    Case 'Different hub association blocks recovery' {$script:WrongHub=$true;Blocked (Run @{Mode='Publish'})}
    Case 'An editor lock blocks recovery' {$script:Locked=$true;Blocked (Run @{Mode='Publish'})}
    Case 'Approval workflow blocks recovery' {$script:Approval=$true;Blocked (Run @{Mode='Publish'})}
    Case 'Missing edit permission blocks recovery' {$script:CanEdit=$false;Blocked (Run @{Mode='Publish'})}
    Case 'Changed Banner properties cannot use placeholder exception' {$script:Live.Controls[0].PropertiesJson='{"title":"changed"}';Blocked (Run @{Mode='Publish'})}
    Case 'Changed saved button properties block recovery' {($script:Live.Controls | Where-Object WebPartId -EQ $script:Original.Definition.Id).PropertiesJson='{"linkTitle":"changed"}';Blocked (Run @{Mode='Publish'})}
    Case 'Extra controls block recovery despite unchanged synthetic raw snapshot' {$script:Live.Controls+=@($script:Live.Controls[0].Clone());$script:Live.Controls[-1].InstanceId=[guid]::NewGuid().ToString();Blocked (Run @{Mode='Publish'})}
    Case 'Changed header mode cannot use empty-placeholder exception' {$script:HeaderType='Custom';Blocked (Run @{Mode='Publish'})}
    Case 'Wrong source site is rejected before network access' {
        $path=Join-Path $script:Source 'CurrentPage.json';$data=Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -AsHashtable -Depth 100;$data.SiteUrl='https://example.sharepoint.com/sites/sample-d9298a10';Write-HqlJson $path $data;RejectSource
    }
    Case 'Missing SaveReturned evidence is rejected before network access' {
        $path=Join-Path $script:Source 'Journal.jsonl';$lines=@(Get-Content -LiteralPath $path | Where-Object {($_ | ConvertFrom-Json).Event -ne 'SaveReturned'});[IO.File]::WriteAllLines($path,[string[]]$lines);RejectSource
    }
    Case 'Original PublishAttempted evidence prevents a second publication' {
        [IO.File]::AppendAllText((Join-Path $script:Source 'Journal.jsonl'),"`n"+'{"Event":"PublishAttempted"}');RejectSource
    }
    Case 'Ambiguous publication failure leaves receipt and prevents automatic retry' {
        $script:FailPublish=$true;$r=Run @{Mode='Publish'};Assert ($r.Status -eq 'NeedsReviewAfterWrite' -and $script:Publishes -eq 1) $r.Message
        $script:FailPublish=$false;$again=Run @{Mode='Publish'};Assert ($again.Status -eq 'NeedsReviewAfterWrite' -and $script:Publishes -eq 1 -and $script:Connects -eq 1) 'Incomplete receipt allowed another call'
    }
    Case 'Completed publication receipt prevents another publication' {
        $r=Run @{Mode='Publish'};Assert $r.Verified $r.Message;$again=Run @{Mode='Publish'}
        Assert ($again.Status -eq 'AlreadyCompleted' -and -not $again.Verified -and $script:Publishes -eq 1 -and $script:Connects -eq 1) 'Completed receipt did not stop repeated publication'
    }
    Case 'A concurrent attempt receipt cannot be overwritten before Publish' {$script:CompetingReceipt=$true;Blocked (Run @{Mode='Publish'})}
    Case 'Post-publication verification catches Banner change without retrying Publish' {
        $script:BadPublishedContent=$true;$r=Run @{Mode='Publish'};Assert ($r.Status -eq 'NeedsReviewAfterWrite' -and -not $r.Verified -and $script:Publishes -eq 1) $r.Message
    }
    $script:Cases
} $testRoot (Resolve-Path -LiteralPath $FixtureDirectory).Path
$results | Export-Csv -LiteralPath (Join-Path $testRoot 'Tests.csv') -NoTypeInformation
$results | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $testRoot 'Tests.json')
$failed=@($results | Where-Object Passed -EQ $false)
$results | Format-Table Test,Passed,Message -Wrap
Write-Host "$($results.Count-$failed.Count)/$($results.Count) passed. Results: $testRoot"
if($failed.Count){throw "$($failed.Count) offline recovery tests failed."}
