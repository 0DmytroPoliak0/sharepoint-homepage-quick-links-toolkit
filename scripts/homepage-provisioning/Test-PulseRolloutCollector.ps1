#Requires -Version 7.4
# Local collector regression. No network operations are permitted.
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$collector=Join-Path $PSScriptRoot 'Export-PulseRolloutDiagnostics.ps1'
$root=Join-Path $PSScriptRoot ('CollectorTestResults/'+[guid]::NewGuid().ToString('N'))
$source=Join-Path $root 'Source'
$null=[IO.Directory]::CreateDirectory($source)
function Write-TestJson([string]$Path,$Value){[IO.File]::WriteAllText($Path,(ConvertTo-Json -InputObject $Value -Depth 100),[Text.UTF8Encoding]::new($false))}
function Assert($Condition,[string]$Message){if(-not $Condition){throw $Message}}
$pilot='https://example.sharepoint.com/sites/sample-e4263878'
$other='https://example.sharepoint.com/sites/sample-afac2ce4'
$summary=[ordered]@{Mode='Apply';HubSiteUrl='https://example.sharepoint.com/sites/sample-6a32ecd0';Sites=4;Processed=4;Applied=1;AlreadyPresent=0;Blocked=1;Failed=2}
Write-TestJson (Join-Path $source 'Summary.json') $summary
$rows=@(
    [pscustomobject]@{SiteUrl=$pilot;Status='NeedsReviewAfterWrite';Message='VerifySavedContent : Page metadata/header changed: LayoutWebpartsContent.'},
    [pscustomobject]@{SiteUrl=$other;Status='Failed';Message='Simulated failure'},
    [pscustomobject]@{SiteUrl='https://example.sharepoint.com/sites/sample-aee40884';Status='AppliedAndRepublished';Message='Verified'},
    [pscustomobject]@{SiteUrl='https://example.sharepoint.com/sites/sample-6973dddd';Status='Blocked';Message='No vertical section'}
)
$rows | Export-Csv -LiteralPath (Join-Path $source 'Results.csv') -NoTypeInformation
[IO.File]::WriteAllText((Join-Path $source 'Journal.jsonl'),'{"Event":"SaveReturned"}')
[IO.File]::WriteAllText((Join-Path $source 'Before-test.json'),'{"Fields":{"CanvasContent1":"keep original","LayoutWebpartsContent":"<div></div>"}}')
$originalHashes=@{};foreach($file in Get-ChildItem -LiteralPath $source -File){$originalHashes[$file.Name]=(Get-FileHash -LiteralPath $file.FullName).Hash}
$t=$null;$errors=$null;$ast=[Management.Automation.Language.Parser]::ParseFile($collector,[ref]$t,[ref]$errors)
Assert ($errors.Count -eq 0) 'Collector parse failed'
$mutations=@($ast.FindAll({param($node)
    ($node -is [Management.Automation.Language.InvokeMemberExpressionAst] -and $node.Member.Value -match '^(Save|Publish|Update|SystemUpdate|CheckIn|CheckOut|ExecuteQuery|AddControl|Move)$') -or
    ($node -is [Management.Automation.Language.CommandAst] -and $node.GetCommandName() -match '^(Set|Add|Remove|Publish|Submit|Approve|Undo|Update|Invoke)-PnP')
},$true))
Assert ($mutations.Count -eq 0) 'Collector contains a SharePoint mutation call'
$reportsOnly=& $collector -RunDirectory $source -OutputDirectory (Join-Path $root 'ReportsOnly') -ReportsOnly
Assert ($reportsOnly.Captured -eq 0 -and $reportsOnly.Selected -eq 2 -and $reportsOnly.SharePointWrites -eq 0) 'Reports-only selection/counts are wrong'
$archive=[IO.Compression.ZipFile]::OpenRead($reportsOnly.ZipPath)
try{
    foreach($name in $originalHashes.Keys){
        $entry=$archive.GetEntry('OriginalRun/'+$name)
        Assert ($null -ne $entry) ('Missing source file in archive: '+$name)
        $stream=$entry.Open();try{$hash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($stream))}finally{$stream.Dispose()}
        Assert ($hash -eq $originalHashes[$name]) 'Archived source changed'
    }
}finally{$archive.Dispose()}
Import-Module PnP.PowerShell -MinimumVersion 3.2.0
Import-Module (Join-Path $PSScriptRoot 'PulseLandingQuickLinks.psm1') -Force
$module=Get-Module PulseLandingQuickLinks
& $module {
    param($fixture,$other)
    $script:CollectorFixture=Get-Content -LiteralPath $fixture -Raw | ConvertFrom-Json -AsHashtable -Depth 100
    $script:CollectorOther=$other;$script:CollectorOpened=[Collections.Generic.List[string]]::new();$script:CollectorClosed=0
    function script:Open-HqlConnection {param($Url,$ClientId,$Authentication,$ForceAuthentication);$script:CollectorOpened.Add($Url);[pscustomobject]@{Url=$Url}}
    function script:Close-HqlConnection {param($Connection);if($null -ne $Connection){$script:CollectorClosed++}}
    function script:Get-HqlLanding {
        param($Connection,$SiteUrl,$DiagnosticDirectory)
        if($SiteUrl -eq $script:CollectorOther){throw 'Simulated read denial'}
        $c=$script:CollectorFixture
        [pscustomobject]@{FileRef=$c.FileRef;WelcomePage='SitePages/Home.aspx';PageName=$c.PageName;List=[pscustomobject]@{Id=$c.ListId};Snapshot=[pscustomobject]@{Id=$c.ItemId;FieldValues=$c.Fields};State=[pscustomobject]$c.FileState;Page=[pscustomobject]@{LayoutType=$c.LayoutType;PageHeader=[pscustomobject]@{Type=$c.PageHeaderType};HeaderControls=@();Sections=@()};Web=[pscustomobject]@{CurrentUser=[pscustomobject]@{LoginName='offline-test'}}}
    }
    function script:Get-HqlControlInventory {param($Page);$script:CollectorFixture.Controls}
} (Join-Path $PSScriptRoot 'PilotReview-20261105-215147/CurrentPage.json') $other
# Prevent collector imports from replacing the private mocks; real modules are
# already loaded. An unexpected import is a test failure.
function Import-Module {
    param($Name,$MinimumVersion,[switch]$Force,$ErrorAction)
    if($Name -ne 'PnP.PowerShell' -and $Name -ne (Join-Path $PSScriptRoot 'PulseLandingQuickLinks.psm1')){throw 'Unexpected import in collector test'}
}
$captured=& $collector -RunDirectory $source -OutputDirectory (Join-Path $root 'Captured')
Assert ($captured.Selected -eq 2 -and $captured.Captured -eq 1 -and $captured.ReadErrors -eq 1 -and $captured.SharePointWrites -eq 0) 'Partial read failures did not retain expected collection counts'
$opened=& $module {,@($script:CollectorOpened)}
Assert ($opened.Count -eq 2 -and $opened[0] -eq $pilot -and $opened[1] -eq $other) 'Collector read an unrelated site'
$closed=& $module {$script:CollectorClosed}
Assert ($closed -eq 2) 'Collector did not close both connections'
$current=Join-Path $captured.CollectionDirectory 'CurrentPages/001/CurrentPage.json'
Assert ([IO.File]::Exists($current)) 'Successful current-page capture missing'
$currentData=Get-Content -LiteralPath $current -Raw | ConvertFrom-Json
Assert ($currentData.Controls.Count -eq 12 -and $currentData.Fields.CanvasContent1.Length -gt 0) 'Current control inventory or raw fields missing'
Assert ([IO.File]::Exists((Join-Path $captured.CollectionDirectory 'CurrentPages/002/ReadError.json'))) 'Read error was not preserved'
foreach($file in Get-ChildItem -LiteralPath $source -File){Assert ((Get-FileHash -LiteralPath $file.FullName).Hash -eq $originalHashes[$file.Name]) 'Source report was modified'}
$badRows=@($rows | ForEach-Object {$_.PSObject.Copy()});$badRows[0].SiteUrl='https://example.sharepoint.com/sites/sample-65677190'
$badRows | Export-Csv -LiteralPath (Join-Path $source 'Results.csv') -NoTypeInformation
$rejected=$false
try{$null=& $collector -RunDirectory $source -OutputDirectory (Join-Path $root 'Rejected')}catch{$rejected=$_.Exception.Message -like '*unexpected site URL*'}
Assert $rejected 'Foreign site URL was not rejected'
$cases=@('Source parses','No SharePoint mutation call sites','Reports-only performs no reads','Only failed rows selected','Archived reports/backups match original hashes','Successful current raw fields/controls captured','Read errors retained and collection continues','All connections closed','Original reports unchanged','Foreign site rejected before connection')
$results=@($cases | ForEach-Object {[pscustomobject]@{Test=$_;Passed=$true}})
Write-TestJson (Join-Path $root 'Tests.json') $results
Write-Host "$($results.Count)/$($results.Count) collector checks passed. Results: $root"
