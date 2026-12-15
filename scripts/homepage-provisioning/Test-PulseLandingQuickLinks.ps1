#Requires -Version 7.4
# Offline regression harness. Every connection and server operation is replaced.
[CmdletBinding()]
param([version]$PnPModuleVersion)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if ($PSBoundParameters.ContainsKey('PnPModuleVersion')) {
    Import-Module PnP.PowerShell -RequiredVersion $PnPModuleVersion -ErrorAction Stop
} else {
    Import-Module PnP.PowerShell -MinimumVersion 3.2.0 -ErrorAction Stop
}
Import-Module (Join-Path $PSScriptRoot 'PulseLandingQuickLinks.psm1') -Force
$module=Get-Module PulseLandingQuickLinks
$testRoot=Join-Path $PSScriptRoot ('TestResults/'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($testRoot)
[ordered]@{PowerShell=[string]$PSVersionTable.PSVersion;PnPVersion=[string](Get-Module PnP.PowerShell | Select-Object -First 1 -ExpandProperty Version);PnPCore=[string]([AppDomain]::CurrentDomain.GetAssemblies() | Where-Object {$_.GetName().Name -eq 'PnP.Core'} | Select-Object -First 1 -ExpandProperty FullName)} | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $testRoot 'Test-Environment.json') -Encoding utf8
$results=& $module {
    param($testRoot)
    $script:Cases=[Collections.Generic.List[object]]::new()
    $script:Hub='https://example.sharepoint.com/sites/pulse'
    $script:Reference='https://example.sharepoint.com/sites/technology'
    $script:Target='https://example.sharepoint.com/sites/department'
    $script:HubId=[guid]'30000000-0000-0000-0000-000000000001'
    $script:PartId='40000000-0000-0000-0000-000000000001'
    $script:ButtonId='50000000-0000-0000-0000-000000000001'
    $script:OriginalLanding=${function:Get-HqlLanding}
    $script:OriginalFileReader=${function:Get-HqlFileState}
    function Assert($Condition,[string]$Message) { if (-not $Condition) { throw $Message } }
    function Case([string]$Name,[scriptblock]$Body) {
        try { Reset; & $Body; $script:Cases.Add([pscustomobject]@{Test=$Name;Passed=$true;Message=''}) }
        catch { $script:Cases.Add([pscustomobject]@{Test=$Name;Passed=$false;Message=$_.Exception.Message}) }
    }
    function Reset {
        $script:Saves=0;$script:Publishes=0;$script:Connects=0;$script:LandingReads=0;$script:Sleeps=0
        $script:FailSave=$false;$script:FailPublish=$false;$script:DriftAt=0;$script:DropControl=$false
        $script:WrongHub=$false;$script:MissingApp=$false;$script:VersionMismatch=$false;$script:FatalDiscovery=$false
        $script:ServerVersionDelay=0;$script:WrongPublication=$false;$script:UnknownLock=$false
        $script:DeniedStage='';$script:OpenedUrls=[Collections.Generic.List[string]]::new()
        $script:LastListIdentity=$null;$script:ModelListMismatch=$false;$script:MissingHomepage=$false
        $script:ListReadCount=0;$script:ListRequests=[Collections.Generic.List[object]]::new();$script:BootstrapMissingHidden=$false
        $script:UnprojectedMissingHidden=$false;$script:ChangeOnSecondRead=$false;$script:ExplicitMissingField=''
        $script:ProjectedIdNeedsInclude=$false;$script:ModelIdMismatch=$false;$script:ModelPathMismatch=$false;$script:CachedPageIdMissing=$false
        $script:PreserveSaveVersion=$false;$script:PreservePublishedVersion=$false;$script:NoOpSave=$false;$script:RollbackPublication=$false
        $script:NormalizeEmptyHeader=$false;$script:HeaderType='Default';$script:CorruptBanner=$false
        $script:Manifest=@{id=$script:PartId;componentType='WebPart';version='1.0.0';preconfiguredEntries=@(@{title=@{default='Pulse add homepage quick link'};properties=@{}})} | ConvertTo-Json -Depth 12 -Compress
        $script:Component=[pscustomobject]@{Id=$script:PartId;Name='PulseAddHomepageQuickLink';Manifest=$script:Manifest}
        $script:Data=@{}
        foreach ($url in @($script:Reference,$script:Target,$script:Hub)) {
            $path=([uri]$url).AbsolutePath+'/SitePages/department-home.aspx'
            $controls=@(
                [pscustomobject]@{InstanceId='60000000-0000-0000-0000-000000000001';WebPartId='';Title='';Text='<p>Keep this page content</p>';PropertiesJson='';DataVersion='';ServerProcessedContent='';DynamicDataPaths='';DynamicDataValues='';Section=1;Column=1;Vertical=$false;Order=1},
                [pscustomobject]@{InstanceId='60000000-0000-0000-0000-000000000002';WebPartId='70000000-0000-0000-0000-000000000001';Title='Important links';Text='';PropertiesJson='{"links":["keep"],"title":"Important links"}';DataVersion='1.0';ServerProcessedContent='{}';DynamicDataPaths='{}';DynamicDataValues='{}';Section=1;Column=2;Vertical=$true;Order=1}
            )
            if ($url -eq $script:Reference) { $controls=@((Button $true 0);$controls) }
            $permission=[pscustomobject]@{Allowed=$true};$permission | Add-Member ScriptMethod Has {param($kind);$this.Allowed}
            $script:Data[$url]=[pscustomobject]@{
                FileRef=$path;WelcomePage='SitePages/department-home.aspx';Controls=$controls;Vertical=$true;Layout='Home';Schedule=$null;Permission=$permission
                Fields=@{ID=1;UniqueId='80000000-0000-0000-0000-000000000001';FileRef=$path;ContentTypeId='0x0101009D1CB255DA76424F860D91F20E6C4118';CanvasContent1='before';LayoutWebpartsContent='header';Title='Department';PromotedState=0;_UIVersionString='0.1';Modified='2026-11-04T12:00:00Z';CheckoutUser=$null}
                State=[pscustomobject]@{Level='Draft';CheckOutType='None';Locked=$false;LockedBy='';MajorVersion=0;MinorVersion=1;Version='0.1'}
                List=[pscustomobject]@{Id=[guid]'90000000-0000-0000-0000-000000000001';BaseTemplate=119;RootFolder=[pscustomobject]@{ServerRelativeUrl=([uri]$url).AbsolutePath+'/SitePages'};EnableVersioning=$true;EnableMinorVersions=$true;EnableModeration=$false;ForceCheckout=$false}
            }
        }
    }
    function Button([bool]$Vertical,[int]$Order) {
        [pscustomobject]@{InstanceId=$script:ButtonId;WebPartId=$script:PartId;Title='Pulse add homepage quick link';Text='';PropertiesJson='{}';DataVersion='1.0';ServerProcessedContent='{}';DynamicDataPaths='{}';DynamicDataValues='{}';Section=1;Column=$(if ($Vertical){2}else{1});Vertical=$Vertical;Order=$Order}
    }
    function Copy-TestItem($url) {
        $data=$script:Data[$url];$fields=@{};foreach($key in $data.Fields.Keys){$fields[$key]=$data.Fields[$key]}
        [pscustomobject]@{Id=1;FieldValues=$fields;EffectiveBasePermissions=$data.Permission;ParentList=$data.List}
    }
    function Copy-TestPage($url) {
        $data=$script:Data[$url]
        $section=[pscustomobject]@{Order=1;Columns=[Collections.Generic.List[object]]::new()}
        $page=[pscustomobject]@{SiteUrl=$url;PageHeader=[pscustomobject]@{Type=$script:HeaderType};PageId=$(if($script:CachedPageIdMissing){$null}else{1});PageListItem=[pscustomobject]@{Id=$(if($script:ModelIdMismatch){2}else{1});Values=@{ID=$(if($script:ModelIdMismatch){2}else{1});FileRef=$(if($script:ModelPathMismatch){$data.FileRef.Replace('department-home','other-page')}else{$data.FileRef});UniqueId=$data.Fields.UniqueId}};PagesLibrary=$(if($script:ModelListMismatch){[pscustomobject]@{Id=[guid]::NewGuid()}}else{$data.List});Controls=[Collections.Generic.List[object]]::new();Sections=@($section);LayoutType=$data.Layout;ScheduledPublishDate=$data.Schedule}
        $main=[pscustomobject]@{Order=1;Section=$section;IsVerticalSectionColumn=$false;Page=$page}
        $main | Add-Member ScriptProperty Controls { @($this.Page.Controls | Where-Object { [object]::ReferenceEquals($_.Column,$this) }) }
        $section.Columns.Add($main)
        $vertical=[pscustomobject]@{Order=2;Section=$section;IsVerticalSectionColumn=$true;Page=$page}
        $vertical | Add-Member ScriptProperty Controls { @($this.Page.Controls | Where-Object { [object]::ReferenceEquals($_.Column,$this) }) }
        if($data.Vertical){$section.Columns.Add($vertical)}
        foreach($entry in $data.Controls){
            $control=[pscustomobject]@{InstanceId=[guid]$entry.InstanceId;WebPartId=$entry.WebPartId;Title=$entry.Title;Text=$entry.Text;PropertiesJson=$entry.PropertiesJson;DataVersion=$entry.DataVersion;ServerProcessedContent=$entry.ServerProcessedContent;DynamicDataPaths=$entry.DynamicDataPaths;DynamicDataValues=$entry.DynamicDataValues;Section=$section;Column=$(if($entry.Vertical){$vertical}else{$main});Order=$entry.Order}
            $control | Add-Member ScriptMethod Move {param($column,$order);$this.Column=$column;$this.Section=$column.Section;$this.Order=$order}
            $page.Controls.Add($control)
        }
        $page | Add-Member ScriptMethod AvailablePageComponents {
            if($script:MissingApp -and $this.SiteUrl -eq $script:Target){return @()}
            if($script:VersionMismatch -and $this.SiteUrl -eq $script:Target){return [pscustomobject]@{Id=$script:PartId;Name='PulseAddHomepageQuickLink';Manifest=$script:Manifest.Replace('1.0.0','2.0.0')}}
            return $script:Component
        }
        $page | Add-Member ScriptMethod NewWebPart {param($component);[pscustomobject]@{InstanceId=[guid]::NewGuid();WebPartId=$component.Id;Title='Pulse add homepage quick link';Text='';PropertiesJson='{}';DataVersion='1.0';ServerProcessedContent='{}';DynamicDataPaths='{}';DynamicDataValues='{}';Order=1;Section=$null;Column=$null}}
        $page | Add-Member ScriptMethod AddControl {param($button,$column,$order);$button.Column=$column;$button.Section=$column.Section;$button.Order=$order;$this.Controls.Add($button)}
        $page | Add-Member ScriptMethod Save {
            $script:Saves++;if($script:FailSave){throw 'Simulated save failure'}
            if($script:NoOpSave){return}
            $data=$script:Data[$this.SiteUrl]
            $data.Controls=@(Get-HqlControlInventory $this)
            if($script:NormalizeEmptyHeader){$data.Fields.LayoutWebpartsContent=$null}
            if($script:CorruptBanner){foreach($control in $data.Controls){if($control.WebPartId -eq 'cbe7b0a9-3504-44dd-a3a3-0e5cacd07788'){$control.PropertiesJson='{"title":"changed"}'}}}
            if($script:DropControl){$data.Controls=@($data.Controls | Where-Object { $_.InstanceId -ne '60000000-0000-0000-0000-000000000001' })}
            if(-not $script:PreserveSaveVersion){$data.State.Level='Draft';$data.State.MinorVersion++;$data.State.Version="$($data.State.MajorVersion).$($data.State.MinorVersion)"}
            if($script:WrongPublication){$data.State.MajorVersion=1;$data.State.MinorVersion=0;$data.State.Level='Published';$data.State.Version='1.0'}
            $data.Fields._UIVersionString=$data.State.Version;$data.Fields.CanvasContent1='saved';$data.Fields.Modified='2026-11-04T12:01:00Z'
        }
        $page | Add-Member ScriptMethod Publish {
            param($comment);$script:Publishes++;if($script:FailPublish){throw 'Simulated publish failure'}
            $data=$script:Data[$this.SiteUrl]
            if(-not $script:PreservePublishedVersion){$data.State.MajorVersion++}
            if($script:RollbackPublication){$data.State.MajorVersion=1}
            $data.State.MinorVersion=0;$data.State.Level='Published';$data.State.Version="$($data.State.MajorVersion).0";$data.Fields._UIVersionString=$data.State.Version
        }
        return $page
    }
    function Open-HqlConnection {
        param($Url,$ClientId,$Authentication,$PersistLogin,$ForceAuthentication,[switch]$Admin)
        $script:Connects++;$script:OpenedUrls.Add($Url)
        if($Admin -and $script:DeniedStage -eq 'ConnectAdminSite'){throw [UnauthorizedAccessException]::new('Attempted to perform an unauthorized operation.')}
        [pscustomobject]@{Url=$Url;Context=$null}
    }
    function Get-PnPSite {
        param($Includes,$Connection,$ErrorAction)
        [pscustomobject]@{Id=$(if($Connection.Url -eq $script:Hub){$script:HubId}else{[guid]::NewGuid()});Url=$Connection.Url;IsHubSite=($Connection.Url -eq $script:Hub);HubSiteId=$(if($script:WrongHub -and $Connection.Url -eq $script:Target){[guid]::Empty}else{$script:HubId})}
    }
    function Get-PnPHubSite {param($Identity,$Connection,$ErrorAction);if($script:FatalDiscovery -or $script:DeniedStage -eq 'LookupRegisteredHub'){throw [UnauthorizedAccessException]::new('Attempted to perform an unauthorized operation.')};[pscustomobject]@{ID=$script:HubId;SiteUrl=$script:Hub}}
    function Get-PnPHubSiteChild {param($Identity,$Connection,$ErrorAction);if($script:DeniedStage -eq 'DiscoverHubSites'){throw [UnauthorizedAccessException]::new('Attempted to perform an unauthorized operation.')};$script:Target;$script:Reference}
    function Get-PnPProperty {param($ClientObject,$Property,$Connection,$ErrorAction)}
    function Get-PnPWeb {param($Includes,$Connection,$ErrorAction);$data=$script:Data[$Connection.Url];[pscustomobject]@{Url=$Connection.Url;RootFolder=[pscustomobject]@{WelcomePage=$data.WelcomePage};CurrentUser=[pscustomobject]@{LoginName='test@example.com'}}}
    function Get-PnPList {
        param($Identity,$Includes,$Connection,$ErrorAction)
        $script:LastListIdentity=$Identity
        # Deliberately reject string paths. The old server-relative lookup must fail.
        if($Identity -isnot [guid] -or $Identity -ne $script:Data[$Connection.Url].List.Id){throw "List '$Identity' does not exist at site with URL '$($Connection.Url)'."}
        $script:Data[$Connection.Url].List
    }
    function Get-PnPFile {
        param($Url,[switch]$AsListItem,[switch]$ThrowExceptionIfFileNotFound,$Connection,$ErrorAction)
        if($script:MissingHomepage){if($ThrowExceptionIfFileNotFound){throw "No file found with the provided Url $Url"};return}
        $item=Copy-TestItem $Connection.Url
        if($Url -ne [string]$item.FieldValues['FileRef']){throw 'Configured homepage is not a modern page at the supplied URL.'}
        if($script:BootstrapMissingHidden){foreach($field in @('CanvasContent1','LayoutWebpartsContent','_UIVersionString','CheckoutUser')){$item.FieldValues.Remove($field)}}
        $item
    }
    function Get-PnPListItem {
        param($List,$Id,$Fields,$Includes,$Connection,$ErrorAction)
        $script:ListReadCount++;$script:ListRequests.Add([pscustomobject]@{List=$List;Id=$Id;Fields=@($Fields);Includes=@($Includes)})
        $item=Copy-TestItem $Connection.Url
        if($script:ProjectedIdNeedsInclude -and $Fields -and 'Id' -notin $Includes){$item.Id=0}
        if($script:UnprojectedMissingHidden -and -not $Fields){$item.FieldValues.Remove('CanvasContent1');$item.FieldValues.Remove('LayoutWebpartsContent')}
        if($script:ChangeOnSecondRead -and $script:ListReadCount -eq 2){$item.FieldValues.CanvasContent1='real new page content'}
        if($script:ExplicitMissingField){$item.FieldValues.Remove($script:ExplicitMissingField)}
        $item
    }
    function Get-PnPPage {param($Identity,$Connection,$ErrorAction);Copy-TestPage $Connection.Url}
    function Get-HqlFileState {param($Url,$Connection);$script:Data[$Connection.Url].State}
    function Get-HqlLanding {
        param($Connection,$SiteUrl,$DiagnosticDirectory)
        if($SiteUrl -eq $script:Reference -and $script:DeniedStage -eq 'ReadReferenceHomepage'){throw [UnauthorizedAccessException]::new('Attempted to perform an unauthorized operation.')}
        $script:LandingReads++
        if($script:DriftAt -gt 0 -and $script:LandingReads -ge $script:DriftAt){$script:Data[$SiteUrl].Fields.CanvasContent1='concurrent edit'}
        $data=$script:Data[$SiteUrl];$copyState=[pscustomobject]@{};foreach($p in $data.State.PSObject.Properties){$copyState | Add-Member NoteProperty $p.Name $p.Value}
        $item=Copy-TestItem $SiteUrl
        [pscustomobject]@{Web=[pscustomobject]@{CurrentUser=[pscustomobject]@{LoginName='test@example.com'}};WelcomePage=$data.WelcomePage;FileRef=$data.FileRef;PageName='department-home.aspx';List=$data.List;Item=$item;Snapshot=(Get-HqlPageSnapshot $item);Page=(Copy-TestPage $SiteUrl);State=$copyState}
    }
    function Start-Sleep {param($Seconds);$script:Sleeps++}
    function Run([hashtable]$Extra=@{}) {
        $options=@{HubSiteUrl=$script:Hub;ReferenceSiteUrl=$script:Reference;SiteUrl=@($script:Target);ReportDirectory=$testRoot;Confirm=$false}
        foreach($key in $Extra.Keys){if($key -eq 'SiteUrl' -and $null -eq $Extra[$key]){$options.Remove($key)}else{$options[$key]=$Extra[$key]}}
        Invoke-PulseLandingQuickLinks @options
    }
    function Row($summary) { Import-Csv -LiteralPath (Join-Path $summary.ReportDirectory 'Results.csv') | Select-Object -First 1 }
    function Published([int]$Major=1,[int]$Minor=0) {
        $data=$script:Data[$script:Target];$data.State.MajorVersion=$Major;$data.State.MinorVersion=$Minor;$data.State.Level=if($Minor -eq 0){'Published'}else{'Draft'};$data.State.Version="$Major.$Minor";$data.Fields._UIVersionString="$Major.$Minor"
    }
    function Modern-Banner {
        $script:HeaderType='PageTitleWebPart';$script:Data[$script:Target].Fields.LayoutWebpartsContent='<div></div>'
        $banner=Button $false 0;$banner.InstanceId='60000000-0000-0000-0000-000000000003';$banner.WebPartId='cbe7b0a9-3504-44dd-a3a3-0e5cacd07788';$banner.Title='Banner';$banner.PropertiesJson='{"title":"Keep this title","image":"keep.png"}'
        $script:Data[$script:Target].Controls=@($banner;$script:Data[$script:Target].Controls)
    }

    Case 'Installed PnP cmdlets expose every parameter used by the script' {
        $requirements=@{
            'Connect-PnPOnline'=@('Url','ClientId','ReturnConnection','ValidateConnection','Interactive','DeviceLogin','PersistLogin','ForceAuthentication')
            'Get-PnPSite'=@('Includes','Connection');'Get-PnPWeb'=@('Includes','Connection')
            'Get-PnPProperty'=@('ClientObject','Property','Connection');'Get-PnPFile'=@('Url','AsListItem','ThrowExceptionIfFileNotFound','Connection')
            'Get-PnPList'=@('Identity','Includes','Connection');'Get-PnPListItem'=@('List','Id','Fields','Includes','Connection')
            'Get-PnPPage'=@('Identity','Connection');'Get-PnPHubSite'=@('Identity','Connection');'Get-PnPHubSiteChild'=@('Identity','Connection')
            'Invoke-PnPSPRestMethod'=@('Url','Accept','Raw','Connection')
        }
        foreach($name in $requirements.Keys){$command=Get-Command -Name ('PnP.PowerShell\'+$name) -ErrorAction Stop;foreach($parameter in $requirements[$name]){Assert ($command.Parameters.ContainsKey($parameter)) "Installed $name lacks -$parameter"}}
    }
    Case 'Default dry run plans an add with zero saves/publications' {$s=Run;Assert ($s.Planned -eq 1 -and $s.Failed -eq 0 -and $script:Saves -eq 0 -and $script:Publishes -eq 0) 'DryRun changed the server or failed'}
    Case 'Apply plus DryRun still makes no writes' {$s=Run @{Mode='Apply';DryRun=$true};Assert ($s.Mode -eq 'DryRun' -and $s.Planned -eq 1 -and $script:Saves -eq 0) 'DryRun did not override Apply'}
    Case 'Apply plus WhatIf still makes no writes' {$s=Run @{Mode='Apply';WhatIf=$true};Assert ($s.Mode -eq 'DryRun' -and $s.Planned -eq 1 -and $script:Saves -eq 0) 'WhatIf did not override Apply'}
    Case 'Never-published page stays a draft' {$s=Run @{Mode='Apply'};Assert ($s.Applied -eq 1 -and (Row $s).Status -eq 'AppliedAsDraft' -and $script:Saves -eq 1 -and $script:Publishes -eq 0) ((Row $s).Message)}
    Case 'Published page is saved and republished once' {Published;$s=Run @{Mode='Apply'};Assert ($s.Applied -eq 1 -and $script:Saves -eq 1 -and $script:Publishes -eq 1) ((Row $s).Message)}
    Case 'Published page saved by SystemUpdate can retain its original version before Publish' {Published;$script:PreserveSaveVersion=$true;$s=Run @{Mode='Apply'};Assert ($s.Applied -eq 1 -and $script:Saves -eq 1 -and $script:Publishes -eq 1) ((Row $s).Message)}
    Case 'Never-published page saved by SystemUpdate stays draft at the same version' {$script:PreserveSaveVersion=$true;$s=Run @{Mode='Apply'};Assert ($s.Applied -eq 1 -and (Row $s).Status -eq 'AppliedAsDraft' -and (Row $s).AfterVersion -eq '0.1' -and $script:Publishes -eq 0) ((Row $s).Message)}
    Case 'Exact persisted content and published state verify even if publication keeps its version label' {Published;$script:PreserveSaveVersion=$true;$script:PreservePublishedVersion=$true;$s=Run @{Mode='Apply'};Assert ($s.Applied -eq 1 -and (Row $s).AfterVersion -eq '1.0' -and $script:Publishes -eq 1) ((Row $s).Message)}
    Case 'No-op Save is rejected by persisted control checks even when version preservation is allowed' {Published;$script:NoOpSave=$true;$s=Run @{Mode='Apply'};Assert ($s.Failed -eq 1 -and $s.Applied -eq 0 -and $script:Publishes -eq 0) 'A no-op Save was accepted'}
    Case 'SystemUpdate preserves pending draft state until explicit publication' {Published 2 3;$script:PreserveSaveVersion=$true;$s=Run @{Mode='Apply'};Assert ($s.Applied -eq 1 -and $s.ExistingDraftsToRepublish -eq 1 -and $script:Publishes -eq 1) ((Row $s).Message)}
    Case 'Publication cannot silently roll back the major version' {Published 3 0;$script:RollbackPublication=$true;$s=Run @{Mode='Apply'};Assert ($s.Failed -eq 1 -and $s.Applied -eq 0 -and $script:Publishes -eq 1) 'Major version rollback was accepted'}
    Case 'Modern Banner empty legacy-header normalization is accepted after controls are preserved' {Published;Modern-Banner;$script:NormalizeEmptyHeader=$true;$s=Run @{Mode='Apply'};Assert ($s.Applied -eq 1 -and $script:Publishes -eq 1) ((Row $s).Message)}
    Case 'Real legacy header markup cannot be removed by the empty-placeholder exception' {Published;Modern-Banner;$script:Data[$script:Target].Fields.LayoutWebpartsContent='<div><img src="keep.png"></div>';$script:NormalizeEmptyHeader=$true;$s=Run @{Mode='Apply'};Assert ($s.Failed -eq 1 -and $script:Publishes -eq 0) 'Real header loss was accepted'}
    Case 'Empty-placeholder normalization cannot hide changed Banner properties' {Published;Modern-Banner;$script:NormalizeEmptyHeader=$true;$script:CorruptBanner=$true;$s=Run @{Mode='Apply'};Assert ($s.Failed -eq 1 -and $script:Publishes -eq 0) 'Changed Banner was published'}
    Case 'Empty-placeholder normalization requires an original Banner control' {Published;$script:HeaderType='PageTitleWebPart';$script:Data[$script:Target].Fields.LayoutWebpartsContent='<div></div>';$script:NormalizeEmptyHeader=$true;$s=Run @{Mode='Apply'};Assert ($s.Failed -eq 1 -and $script:Publishes -eq 0) 'Missing original Banner was ignored'}
    Case 'Empty div attributes are protected as meaningful header markup' {Published;Modern-Banner;$script:Data[$script:Target].Fields.LayoutWebpartsContent='<div style="height:100px"></div>';$script:NormalizeEmptyHeader=$true;$s=Run @{Mode='Apply'};Assert ($s.Failed -eq 1 -and $script:Publishes -eq 0) 'Styled header was treated as empty'}
    Case 'Empty-placeholder exception requires PageTitleWebPart header mode' {Published;Modern-Banner;$script:HeaderType='Custom';$script:NormalizeEmptyHeader=$true;$s=Run @{Mode='Apply'};Assert ($s.Failed -eq 1 -and $script:Publishes -eq 0) 'Custom header mode used the normalization exception'}
    Case 'Published page with later draft is explicitly reported and republished' {Published 2 3;$s=Run @{Mode='Apply'};Assert ($s.Applied -eq 1 -and $s.ExistingDraftsToRepublish -eq 1 -and $script:Publishes -eq 1) ((Row $s).Message)}
    Case 'Rerun after add does not save or publish again' {$s=Run @{Mode='Apply'};$s2=Run @{Mode='Apply'};Assert ($s.Applied -eq 1 -and $s2.AlreadyPresent -eq 1 -and $script:Saves -eq 1 -and $script:Publishes -eq 0) 'Second run was not idempotent'}
    Case 'Existing button already at top is untouched' {$d=$script:Data[$script:Target];$d.Controls=@((Button $true 0);$d.Controls);Published;$s=Run @{Mode='Apply'};Assert ($s.AlreadyPresent -eq 1 -and $script:Saves -eq 0 -and $script:Publishes -eq 0) 'Correct page was changed'}
    Case 'Existing button in main section is moved without duplication' {$d=$script:Data[$script:Target];$d.Controls=@($d.Controls;(Button $false 2));$s=Run @{Mode='Apply'};Assert ($s.Applied -eq 1 -and (Row $s).Action -eq 'MoveToTop' -and @($d.Controls | Where-Object WebPartId -EQ $script:PartId).Count -eq 1) ((Row $s).Message)}
    Case 'Existing button lower in vertical section moves to top' {$d=$script:Data[$script:Target];$d.Controls=@($d.Controls;(Button $true 5));$s=Run @{Mode='Apply'};Assert ($s.Applied -eq 1 -and (Row $s).Action -eq 'MoveToTop') ((Row $s).Message)}
    Case 'Duplicate existing buttons block changes' {$d=$script:Data[$script:Target];$d.Controls=@($d.Controls;(Button $true 0);(Button $false 2));$s=Run @{Mode='Apply'};Assert ($s.Blocked -eq 1 -and $script:Saves -eq 0) 'Duplicate not blocked'}
    Case 'Missing vertical section blocks changes' {$script:Data[$script:Target].Vertical=$false;$s=Run @{Mode='Apply'};Assert ($s.Blocked -eq 1 -and $script:Saves -eq 0) 'Missing vertical not blocked'}
    Case 'Unavailable component blocks add' {$script:MissingApp=$true;$s=Run @{Mode='Apply'};Assert ($s.Blocked -eq 1 -and $script:Saves -eq 0) 'Missing app not blocked'}
    Case 'Target component version mismatch blocks add' {$script:VersionMismatch=$true;$s=Run @{Mode='Apply'};Assert ($s.Blocked -eq 1 -and $script:Saves -eq 0) 'Wrong version not blocked'}
    Case 'Checked out homepage is blocked' {$script:Data[$script:Target].State.CheckOutType='Online';$s=Run @{Mode='Apply'};Assert ($s.Blocked -eq 1 -and $script:Saves -eq 0) 'Checkout not blocked'}
    Case 'Editor lock blocks changes' {$script:Data[$script:Target].State.Locked=$true;$s=Run @{Mode='Apply'};Assert ($s.Blocked -eq 1 -and $script:Saves -eq 0) 'Lock not blocked'}
    Case 'Scheduled homepage is blocked' {$script:Data[$script:Target].Schedule=[datetime]::UtcNow.AddDays(1);$s=Run @{Mode='Apply'};Assert ($s.Blocked -eq 1 -and $script:Saves -eq 0) 'Schedule not blocked'}
    Case 'Approval library is blocked' {$script:Data[$script:Target].List.EnableModeration=$true;$s=Run @{Mode='Apply'};Assert ($s.Blocked -eq 1 -and $script:Saves -eq 0) 'Approval not blocked'}
    Case 'Checkout-required library is blocked' {$script:Data[$script:Target].List.ForceCheckout=$true;$s=Run @{Mode='Apply'};Assert ($s.Blocked -eq 1 -and $script:Saves -eq 0) 'Required checkout not blocked'}
    Case 'Missing minor versions blocks changes' {$script:Data[$script:Target].List.EnableMinorVersions=$false;$s=Run @{Mode='Apply'};Assert ($s.Blocked -eq 1 -and $script:Saves -eq 0) 'Versioning not blocked'}
    Case 'Insufficient edit permission blocks changes' {$script:Data[$script:Target].Permission.Allowed=$false;$s=Run @{Mode='Apply'};Assert ($s.Blocked -eq 1 -and $script:Saves -eq 0) 'Permissions not blocked'}
    Case 'Changed hub association blocks target' {$script:WrongHub=$true;$s=Run @{Mode='Apply'};Assert ($s.Blocked -eq 1 -and $script:Saves -eq 0) 'Wrong hub not blocked'}
    Case 'Concurrent edit after preflight blocks save' {$script:DriftAt=3;$s=Run @{Mode='Apply'};Assert ($s.Blocked -eq 1 -and $script:Saves -eq 0) 'Drift not blocked'}
    Case 'Save failure is reported as uncertain write and never published' {Published;$script:FailSave=$true;$s=Run @{Mode='Apply'};Assert ($s.Failed -eq 1 -and (Row $s).Status -eq 'NeedsReviewAfterWrite' -and $script:Publishes -eq 0) 'Save failure not handled'}
    Case 'Publish failure retains backup and is not retried' {Published;$script:FailPublish=$true;$s=Run @{Mode='Apply'};Assert ($s.Failed -eq 1 -and $script:Publishes -eq 1 -and (Test-Path -LiteralPath (Row $s).BackupPath)) 'Publish failure not handled'}
    Case 'Lost content after save prevents publication' {Published;$script:DropControl=$true;$s=Run @{Mode='Apply'};Assert ($s.Failed -eq 1 -and $script:Publishes -eq 0) 'Corrupt content was published'}
    Case 'Unexpected publication of a draft fails verification' {$script:WrongPublication=$true;$s=Run @{Mode='Apply'};Assert ($s.Failed -eq 1 -and $script:Publishes -eq 0) 'Draft publication not detected'}
    Case 'Default hub discovery excludes hub homepage' {$s=Run @{SiteUrl=$null};Assert ($s.Sites -eq 2 -and $s.FatalError -eq '' -and $script:Saves -eq 0) $s.FatalError}
    Case 'IncludeHubSite opts hub homepage into discovery' {$s=Run @{SiteUrl=$null;IncludeHubSite=$true};Assert ($s.Sites -eq 3 -and $s.FatalError -eq '') $s.FatalError}
    Case 'Hub discovery error reports fatal and makes no writes' {$script:FatalDiscovery=$true;$s=Run @{SiteUrl=$null};Assert ($s.FatalError -ne '' -and $script:Saves -eq 0 -and (Test-Path (Join-Path $s.ReportDirectory 'Summary.json'))) 'Discovery failure not handled'}
    Case 'Admin connection denial records exact stage and endpoint' {
        $script:DeniedStage='ConnectAdminSite';$s=Run @{SiteUrl=$null}
        Assert ($s.RunStatus -eq 'Stopped' -and $s.FatalStage -eq 'ConnectAdminSite' -and $s.FatalUrl -eq 'https://example-admin.sharepoint.com' -and $s.Processed -eq 0 -and $script:Saves -eq 0) 'Admin denial was not located'
        Assert ($s.FatalHint -like '*-SiteUrl*' -and -not (Test-Path (Join-Path $s.ReportDirectory 'Results.csv'))) 'Missing actionable discovery hint or spurious results'
        $events=@(Get-Content (Join-Path $s.ReportDirectory 'Journal.jsonl') | ConvertFrom-Json)
        $failure=$events | Where-Object Event -EQ 'FatalError' | Select-Object -Last 1
        Assert ($failure.Data.Stage -eq 'ConnectAdminSite' -and $failure.Data.ExceptionType -eq 'System.UnauthorizedAccessException') 'Fatal journal lacks error context'
    }
    Case 'Registered hub lookup denial is distinguished from connection failure' {$script:DeniedStage='LookupRegisteredHub';$s=Run @{SiteUrl=$null};Assert ($s.FatalStage -eq 'LookupRegisteredHub' -and $s.RunStatus -eq 'Stopped' -and $script:Saves -eq 0) 'Wrong failed stage'}
    Case 'Hub child discovery denial is distinguished from hub lookup failure' {$script:DeniedStage='DiscoverHubSites';$s=Run @{SiteUrl=$null};Assert ($s.FatalStage -eq 'DiscoverHubSites' -and $s.FatalHint -ne '' -and $s.RunStatus -eq 'Stopped' -and $script:Saves -eq 0) 'Wrong failed stage'}
    Case 'Explicit site preview uses no tenant admin connection or discovery calls' {$script:DeniedStage='LookupRegisteredHub';$s=Run;Assert ($s.Planned -eq 1 -and $s.RunStatus -eq 'Completed' -and @($script:OpenedUrls | Where-Object {$_ -like '*-admin.sharepoint.com*'}).Count -eq 0 -and $script:Saves -eq 0) 'Explicit preview invoked tenant admin discovery'}
    Case 'Reference access denial receives its own stage without admin permission hint' {$script:DeniedStage='ReadReferenceHomepage';$s=Run;Assert ($s.FatalStage -eq 'ReadReferenceHomepage' -and $s.FatalHint -eq '' -and $s.RunStatus -eq 'Stopped' -and $script:Saves -eq 0) 'Reference denial was incorrectly labeled as admin discovery'}
    Case 'Explicit targets are deduplicated' {$s=Run @{SiteUrl=@($script:Target,$script:Target)};Assert ($s.Sites -eq 1 -and $s.Planned -eq 1) 'Target duplicate'}
    Case 'Exclusion is respected' {$s=Run @{SiteUrl=@($script:Target,$script:Reference);ExcludeSiteUrl=@($script:Target)};Assert ($s.Sites -eq 1 -and $s.AlreadyPresent -eq 1) 'Exclusion ignored'}
    Case 'Empty explicit selection cannot expand to all hub sites' {try{$null=Run @{SiteUrl=@()};throw 'Did not reject empty selection'}catch{Assert ($_.Exception.Message -like '*selection cannot be empty*') $_.Exception.Message};Assert ($script:Connects -eq 0) 'Connected for empty selection'}
    Case 'Mixed tenant target is rejected before authentication' {try{$null=Run @{SiteUrl=@('https://example.sharepoint.com/sites/sample-2d711642')};throw 'Did not reject mixed tenant'}catch{Assert ($_.Exception.Message -like '*Mixed tenant*') $_.Exception.Message};Assert ($script:Connects -eq 0) 'Connected across tenants'}
    Case 'Page URLs are rejected as site selectors' {try{$null=Run @{SiteUrl=@($script:Target+'/SitePages/home.aspx')};throw 'Did not reject page URL'}catch{Assert ($_.Exception.Message -like '*Expected a SharePoint Online site URL*') $_.Exception.Message}}
    Case 'Customized reference requires reviewed properties for new buttons' {$script:Data[$script:Reference].Controls[0].PropertiesJson='{"storage":"shared"}';$s=Run;Assert ($s.Blocked -eq 1 -and (Row $s).Message -like '*properties differ*') 'Custom properties silently copied'}
    Case 'Reviewed shared properties are used for new buttons' {$script:Data[$script:Reference].Controls[0].PropertiesJson='{"storage":"shared"}';$p=Join-Path $testRoot 'reviewed.json';Write-HqlJson $p @{storage='shared'};$s=Run @{Mode='Apply';WebPartPropertiesPath=$p};Assert ($s.Applied -eq 1) ((Row $s).Message)}
    Case 'Unknown component title fails without guesses' {$s=Run @{WebPartTitle='Wrong title'};Assert ($s.FatalError -like '*exact title*' -and $script:Saves -eq 0 -and (Test-Path (Join-Path $s.ReportDirectory 'ReferenceComponents.csv'))) 'Unknown title was accepted'}
    Case 'Unrelated controls survive add with content and relative order' {$before=$script:Data[$script:Target].Controls;$s=Run @{Mode='Apply'};Assert ($s.Applied -eq 1) ((Row $s).Message);$after=$script:Data[$script:Target].Controls;foreach($old in $before){$new=@($after | Where-Object InstanceId -EQ $old.InstanceId)[0];Assert ($old.Text -ceq $new.Text -and (Test-HqlJsonEqual $old.PropertiesJson $new.PropertiesJson)) 'Unrelated content changed'}}
    Case 'Original landing adapter resolves configured non-Home filename' {$connection=[pscustomobject]@{Url=$script:Target};$landing=& $script:OriginalLanding $connection $script:Target;Assert ($landing.PageName -eq 'department-home.aspx') 'Hardcoded Home.aspx'}
    Case 'Original landing adapter blocks a classic homepage' {$script:Data[$script:Target].Fields.ContentTypeId='0x010108';try{$null=& $script:OriginalLanding ([pscustomobject]@{Url=$script:Target}) $script:Target;throw 'Did not block classic'}catch{Assert ($_.Exception.Message -like '*not a modern Site Page*') $_.Exception.Message}}
    Case 'Original landing adapter blocks homepage outside SitePages' {$script:Data[$script:Target].WelcomePage='Pages/default.aspx';try{$null=& $script:OriginalLanding ([pscustomobject]@{Url=$script:Target}) $script:Target;throw 'Did not block external page'}catch{Assert ($_.Exception.Message -like '*not a modern page*') $_.Exception.Message}}
    Case 'Original landing adapter blocks encoded traversal' {$script:Data[$script:Target].WelcomePage='SitePages/%2e%2e/default.aspx';try{$null=& $script:OriginalLanding ([pscustomobject]@{Url=$script:Target}) $script:Target;throw 'Did not block traversal'}catch{Assert ($_.Exception.Message -like '*unsupported segments*') $_.Exception.Message}}
    Case 'Landing adapter resolves parent library by GUID instead of server-relative path' {
        $landing=& $script:OriginalLanding ([pscustomobject]@{Url=$script:Target}) $script:Target
        Assert ($script:LastListIdentity -is [guid] -and $script:LastListIdentity -eq $script:Data[$script:Target].List.Id -and $landing.List.Id -eq $script:LastListIdentity) 'Library lookup did not use the homepage parent ID'
    }
    Case 'Landing adapter supports a renamed or localized page-library URL' {
        $d=$script:Data[$script:Target];$d.WelcomePage='Pages-du-site/department-home.aspx';$d.FileRef=([uri]$script:Target).AbsolutePath+'/'+$d.WelcomePage;$d.Fields.FileRef=$d.FileRef;$d.List.RootFolder.ServerRelativeUrl=([uri]$script:Target).AbsolutePath+'/Pages-du-site'
        $landing=& $script:OriginalLanding ([pscustomobject]@{Url=$script:Target}) $script:Target
        Assert ($landing.PageName -eq 'department-home.aspx' -and $landing.FileRef -eq $d.FileRef -and $script:LastListIdentity -is [guid]) 'Library name or path was hardcoded'
    }
    Case 'Landing adapter rejects a page model from a different library' {$script:ModelListMismatch=$true;try{$null=& $script:OriginalLanding ([pscustomobject]@{Url=$script:Target}) $script:Target;throw 'Did not block mismatched model'}catch{Assert ($_.Exception.Message -like '*model does not match*') $_.Exception.Message}}
    Case 'Landing adapter rejects a non-page parent library' {$script:Data[$script:Target].List.BaseTemplate=101;try{$null=& $script:OriginalLanding ([pscustomobject]@{Url=$script:Target}) $script:Target;throw 'Did not block non-page library'}catch{Assert ($_.Exception.Message -like '*not the expected page library*') $_.Exception.Message}}
    Case 'Missing homepage fails before a library lookup' {$script:MissingHomepage=$true;try{$null=& $script:OriginalLanding ([pscustomobject]@{Url=$script:Target}) $script:Target;throw 'Did not reject missing homepage'}catch{Assert ($_.Exception.Message -like '*No file found*') $_.Exception.Message};Assert ($null -eq $script:LastListIdentity) 'Library was looked up before locating the file'}
    Case 'Landing adapter rejects a homepage outside the selected web' {$script:Data[$script:Target].WelcomePage='/sites/other/SitePages/home.aspx';try{$null=& $script:OriginalLanding ([pscustomobject]@{Url=$script:Target}) $script:Target;throw 'Did not block external web'}catch{Assert ($_.Exception.Message -like '*inside this web*') $_.Exception.Message};Assert ($null -eq $script:LastListIdentity) 'Looked up a library for an external homepage'}
    Case 'Projected reads explicitly load the numeric ID field and client Id property' {
        $script:ProjectedIdNeedsInclude=$true
        $landing=& $script:OriginalLanding ([pscustomobject]@{Url=$script:Target}) $script:Target
        Assert ($landing.Snapshot.Id -eq 1 -and $landing.Item.Id -eq 1) 'Projected read lost item identity'
        foreach($request in $script:ListRequests){Assert ('ID' -cin $request.Fields -and 'Id' -cin $request.Includes) 'Numeric ID was not explicitly requested'}
    }
    Case 'A missing PageId convenience cache does not reject the correct linked item' {
        $script:CachedPageIdMissing=$true
        $landing=& $script:OriginalLanding ([pscustomobject]@{Url=$script:Target}) $script:Target
        Assert ($null -eq $landing.Page.PageId -and $landing.Page.PageListItem.Id -eq $landing.Snapshot.Id) 'Correct linked identity was not accepted'
    }
    Case 'Wrong linked item identity is blocked with expected and actual IDs' {
        $script:ModelIdMismatch=$true;$directory=Join-Path $testRoot ('identity-change-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($directory)
        try{$null=& $script:OriginalLanding ([pscustomobject]@{Url=$script:Target}) $script:Target -DiagnosticDirectory $directory;throw 'Did not reject different linked item'}catch{Assert ($_.Exception.Message -like '*Linked item ID 2 differs from expected 1*') $_.Exception.Message}
        $file=Get-ChildItem $directory -Filter 'PageIdentity-*.json' | Select-Object -First 1;$record=Get-Content $file.FullName -Raw | ConvertFrom-Json
        Assert ($record.Status -eq 'Mismatch' -and $record.Expected.ItemId -eq 1 -and $record.Actual.LinkedItemId -eq 2) 'Identity diagnostics lack actual IDs'
    }
    Case 'Wrong linked page path is blocked even when numeric IDs agree' {$script:ModelPathMismatch=$true;try{$null=& $script:OriginalLanding ([pscustomobject]@{Url=$script:Target}) $script:Target;throw 'Did not reject different path'}catch{Assert ($_.Exception.Message -like '*Linked page path differs*') $_.Exception.Message}}
    Case 'Equivalent explicit field projections ignore missing bootstrap-only hidden fields' {
        $script:BootstrapMissingHidden=$true;$script:UnprojectedMissingHidden=$true
        $landing=& $script:OriginalLanding ([pscustomobject]@{Url=$script:Target}) $script:Target
        Assert ($script:ListRequests.Count -eq 2 -and $landing.Snapshot.FieldValues.CanvasContent1 -eq 'before') 'Did not compare two complete explicit reads'
        foreach($request in $script:ListRequests){Assert (($request.Fields -join '|') -ceq ($script:HqlPageFields -join '|')) 'Compared different field projections'}
    }
    Case 'Snapshot preserves original content when the CSOM-style field dictionary changes later' {
        $item=Copy-TestItem $script:Target;$item.FieldValues.CheckoutUser=[pscustomobject]@{LookupId=17;LookupValue='Editor'}
        $snapshot=Get-HqlPageSnapshot $item;$hash=Get-HqlPageFingerprint $snapshot
        $item.FieldValues.CanvasContent1='later body';$item.FieldValues.CheckoutUser.LookupId=99
        Assert ($snapshot.FieldValues.CanvasContent1 -eq 'before' -and $snapshot.FieldValues.CheckoutUser -eq 'UserId:17' -and (Get-HqlPageFingerprint $snapshot) -eq $hash) 'Snapshot retained mutable field references'
    }
    Case 'Equivalent date offsets GUIDs and content-type representations compare equally' {
        $left=Copy-TestItem $script:Target;$right=Copy-TestItem $script:Target
        $left.FieldValues.Modified=[datetime]::new(2026,11,4,12,0,0,[DateTimeKind]::Utc)
        $right.FieldValues.Modified=[datetimeoffset]::new(2026,11,4,5,0,0,[timespan]::FromHours(-7))
        $left.FieldValues.ContentTypeId=[pscustomobject]@{StringValue=$right.FieldValues.ContentTypeId}
        $left.FieldValues.UniqueId=[guid]$left.FieldValues.UniqueId
        Assert ((Get-HqlPageFingerprint $left) -eq (Get-HqlPageFingerprint $right)) 'Equivalent typed values have different fingerprints'
    }
    Case 'Fingerprint dates and numbers are independent of the current culture' {
        $item=Copy-TestItem $script:Target;$item.FieldValues.Modified=[datetime]::new(2026,11,4,12,0,0,[DateTimeKind]::Utc)
        $originalCulture=[Globalization.CultureInfo]::CurrentCulture
        try{[Globalization.CultureInfo]::CurrentCulture=[Globalization.CultureInfo]::GetCultureInfo('en-CA');$first=Get-HqlPageFingerprint $item;[Globalization.CultureInfo]::CurrentCulture=[Globalization.CultureInfo]::GetCultureInfo('fr-FR');$second=Get-HqlPageFingerprint $item;Assert ($first -eq $second) 'Culture changed fingerprint'}finally{[Globalization.CultureInfo]::CurrentCulture=$originalCulture}
    }
    Case 'Real canvas changes remain blocked with field names and hashed diagnostics' {
        $script:ChangeOnSecondRead=$true;$directory=Join-Path $testRoot ('read-change-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($directory)
        try{$null=& $script:OriginalLanding ([pscustomobject]@{Url=$script:Target}) $script:Target -DiagnosticDirectory $directory;throw 'Did not reject edited canvas'}catch{Assert ($_.Exception.Message -like '*reads differ in: CanvasContent1*') $_.Exception.Message}
        $reportFile=Get-ChildItem $directory -Filter 'HomepageRead-*.json' | Select-Object -First 1;$text=Get-Content $reportFile.FullName -Raw;$report=$text | ConvertFrom-Json
        Assert ($report.Status -eq 'InconsistentRead' -and $report.ChangedFields -contains 'CanvasContent1' -and $report.Before.Fields.CanvasContent1.Hash -ne $report.After.Fields.CanvasContent1.Hash) 'Changed field was not reported'
        Assert (-not $text.Contains('real new page content')) 'Diagnostic leaked page body instead of storing its hash'
    }
    Case 'Missing explicitly requested fields block with a specific diagnostic' {
        $script:ExplicitMissingField='CanvasContent1';$directory=Join-Path $testRoot ('read-missing-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($directory)
        try{$null=& $script:OriginalLanding ([pscustomobject]@{Url=$script:Target}) $script:Target -DiagnosticDirectory $directory;throw 'Did not reject missing required field'}catch{Assert ($_.Exception.Message -like '*Required page field was not loaded*CanvasContent1*') $_.Exception.Message}
        $reportFile=Get-ChildItem $directory -Filter 'HomepageRead-*.json' | Select-Object -First 1;$report=Get-Content $reportFile.FullName -Raw | ConvertFrom-Json
        Assert ($report.Status -eq 'MissingOrInvalidFields' -and -not $report.Before.Fields.CanvasContent1.Present) 'Missing field was not reported'
    }
    Case 'File-state version mismatch remains blocked and records the observed version' {
        $script:Data[$script:Target].State.Version='0.2';$directory=Join-Path $testRoot ('read-version-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($directory)
        try{$null=& $script:OriginalLanding ([pscustomobject]@{Url=$script:Target}) $script:Target -DiagnosticDirectory $directory;throw 'Did not reject file-state mismatch'}catch{Assert ($_.Exception.Message -like '*FileState.Version*') $_.Exception.Message}
        $reportFile=Get-ChildItem $directory -Filter 'HomepageRead-*.json' | Select-Object -First 1;$report=Get-Content $reportFile.FullName -Raw | ConvertFrom-Json
        Assert ($report.FileState.Version -eq '0.2' -and $report.After.Fields._UIVersionString.Value -eq '0.1') 'Observed version mismatch absent from diagnostics'
    }
    Case 'Preflight uses frozen snapshots even if both raw item references are the same' {
        $before=Get-HqlLanding ([pscustomobject]@{Url=$script:Target}) $script:Target
        $script:Data[$script:Target].Fields.CanvasContent1='concurrent edit'
        $current=Get-HqlLanding ([pscustomobject]@{Url=$script:Target}) $script:Target
        $before.Item=$current.Item
        try{Assert-HqlUnchanged $before $current;throw 'Did not detect changed frozen snapshot'}catch{Assert ($_.Exception.Message -like '*changed after preflight*') $_.Exception.Message}
    }
    Case 'Canvas whitespace remains significant to the concurrency guard' {$left=Copy-TestItem $script:Target;$right=Copy-TestItem $script:Target;$right.FieldValues.CanvasContent1='before ';Assert ((Get-HqlPageFingerprint $left) -ne (Get-HqlPageFingerprint $right)) 'Canvas was normalized too aggressively'}
    Case 'Lock reader handles JSON null expansion' {Assert (-not (Get-HqlEditorLockState @{LockedByUser=$null}).Locked) 'Null lock considered locked'}
    Case 'Lock reader handles legacy wrapper null' {Assert (-not (Get-HqlEditorLockState @{d=@{LockedByUser=$null}}).Locked) 'Wrapped null considered locked'}
    Case 'Lock reader fails closed on unresolved object' {try{$null=Get-HqlEditorLockState @{};throw 'Did not reject unresolved lock'}catch{Assert ($_.Exception.Message -like '*unresolved user*') $_.Exception.Message}}

    function New-SdkFixture {
        $assembly=[AppDomain]::CurrentDomain.GetAssemblies() | Where-Object { $_.GetName().Name -eq 'PnP.Core' } | Select-Object -First 1
        $page=$assembly.GetType('PnP.Core.Model.SharePoint.Page').GetConstructors([Reflection.BindingFlags]'Instance,Public,NonPublic')[0].Invoke(@($null,$null,$null,[Enum]::Parse($assembly.GetType('PnP.Core.Model.SharePoint.PageLayoutType'),'Home')))
        $page.AddSection([Enum]::Parse($assembly.GetType('PnP.Core.Model.SharePoint.CanvasSectionTemplate'),'ThreeColumnVerticalSection'),1)
        $component=[Activator]::CreateInstance($assembly.GetType('PnP.Core.Model.SharePoint.PageComponent'),$true)
        $component.Id=$script:PartId;$component.Name='PulseAddHomepageQuickLink'
        $manifest=ConvertFrom-Json $script:Manifest -AsHashtable -Depth 100
        $manifest.preconfiguredEntries[0].description=@{default='Button'}
        $component.Manifest=ConvertTo-Json $manifest -Depth 100 -Compress
        $column=$page.Sections[0].VerticalSectionColumn
        $page.AddControl($page.NewTextPart('<h2>Important links</h2>'),$column,1)
        $page.AddControl($page.NewTextPart('<p>Keep these links</p>'),$column,2)
        $page.AddControl($page.NewTextPart('<p>Main content</p>'),$page.Sections[0].Columns[0],1)
        [pscustomobject]@{Page=$page;Component=$component;Column=$column}
    }
    Case 'Installed PnP SDK inserts into actual vertical column and serializes it' {
        $f=New-SdkFixture;$before=@(Get-HqlControlInventory $f.Page)
        $a=[pscustomobject]@{Action='Add';Column=$f.Column;Component=$f.Component;Button=$null}
        $id=Set-HqlButtonInMemory ([pscustomobject]@{Page=$f.Page}) $a ([pscustomobject]@{PropertiesJson='{}'})
        $null=$f.Page.ToHtml()
        $after=@(Get-HqlControlInventory $f.Page)
        Assert-HqlPreservedControls $before $after $id 'Add'
        Assert ([string]@($f.Column.Controls | Sort-Object Order)[0].InstanceId -eq $id) 'SDK did not place button first'
    }
    Case 'Installed PnP SDK moves existing button and preserves other controls' {
        $f=New-SdkFixture;$button=$f.Page.NewWebPart($f.Component);$f.Page.AddControl($button,$f.Page.Sections[0].Columns[0],2)
        $before=@(Get-HqlControlInventory $f.Page)
        $a=[pscustomobject]@{Action='MoveToTop';Column=$f.Column;Component=$null;Button=$button}
        $id=Set-HqlButtonInMemory ([pscustomobject]@{Page=$f.Page}) $a ([pscustomobject]@{PropertiesJson='{}'})
        $null=$f.Page.ToHtml()
        Assert-HqlPreservedControls $before @(Get-HqlControlInventory $f.Page) $id 'MoveToTop'
        Assert ([string]@($f.Column.Controls | Sort-Object Order)[0].InstanceId -eq $id) 'SDK did not move button first'
    }
    Case 'Real installed SDK model validates linked identity with a null PageId cache' {
        $assembly=[AppDomain]::CurrentDomain.GetAssemblies() | Where-Object { $_.GetName().Name -eq 'PnP.Core' } | Select-Object -First 1
        $list=[Activator]::CreateInstance($assembly.GetType('PnP.Core.Model.SharePoint.List'),$true);$list.Id=$script:Data[$script:Target].List.Id
        $item=[Activator]::CreateInstance($assembly.GetType('PnP.Core.Model.SharePoint.ListItem'),$true);$item.Id=42
        $item.Values.Add('ID',42);$item.Values.Add('FileDirRef',([uri]$script:Target).AbsolutePath+'/SitePages');$item.Values.Add('FileLeafRef','department-home.aspx');$item.Values.Add('UniqueId',[guid]$script:Data[$script:Target].Fields.UniqueId)
        $page=$assembly.GetType('PnP.Core.Model.SharePoint.Page').GetConstructors([Reflection.BindingFlags]'Instance,Public,NonPublic')[0].Invoke(@($null,$list,$item,[Enum]::Parse($assembly.GetType('PnP.Core.Model.SharePoint.PageLayoutType'),'Home')))
        $expectedItem=Copy-TestItem $script:Target;$expectedItem.Id=42;$expectedItem.FieldValues.ID=42;$snapshot=Get-HqlPageSnapshot $expectedItem
        Assert ($null -eq $page.PageId -and $page.PageListItem.Id -eq 42) 'SDK fixture did not reproduce a null convenience cache'
        Assert-HqlPageModelIdentity $page $snapshot $list.Id $expectedItem.FieldValues.FileRef
    }
    Case 'Installed SDK writes an empty legacy header for PageTitleWebPart mode' {
        $assembly=[AppDomain]::CurrentDomain.GetAssemblies() | Where-Object {$_.GetName().Name -eq 'PnP.Core'} | Select-Object -First 1
        $method=$assembly.GetType('PnP.Core.Model.SharePoint.PageHeader').GetMethod('PageTitleWebPartHeader',[Reflection.BindingFlags]'Public,Static')
        Assert ($null -ne $method -and [string]$method.Invoke($null,@()) -ceq '') 'SDK PageTitle header placeholder differs from the expected empty value'
    }
    Case 'DeviceLogin rejects incompatible ForceAuthentication before connecting' {try{$null=Run @{Authentication='DeviceLogin';ForceAuthentication=$true};throw 'Did not reject incompatible login options'}catch{Assert ($_.Exception.Message -like '*supported with Interactive*') $_.Exception.Message};Assert ($script:Connects -eq 0) 'Unexpected authentication'}

    function Get-HqlFileState {param($Url,$Connection);$script:Data[$Connection.Url].State}
    # Rerun adapter case with the server reader replaced as well. No network is possible.
    Case 'Landing adapter uses persisted homepage path and version' {$landing=& $script:OriginalLanding ([pscustomobject]@{Url=$script:Target}) $script:Target;Assert ($landing.FileRef -eq $script:Data[$script:Target].FileRef -and $landing.State.Version -eq '0.1') 'Adapter mismatch'}
    $script:Cases
} $testRoot
$results | Export-Csv -LiteralPath (Join-Path $testRoot 'Tests.csv') -NoTypeInformation -Encoding utf8
$results | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $testRoot 'Tests.json') -Encoding utf8
$failed=@($results | Where-Object Passed -EQ $false)
$results | Format-Table Test,Passed,Message -Wrap
Write-Host "$($results.Count-$failed.Count)/$($results.Count) passed. Results: $testRoot"
if($failed.Count){throw "$($failed.Count) offline tests failed."}
