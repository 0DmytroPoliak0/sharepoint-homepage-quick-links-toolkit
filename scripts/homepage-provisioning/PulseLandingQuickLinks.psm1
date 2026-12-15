Set-StrictMode -Version Latest
$script:HqlPageFields=@('ID','UniqueId','FileRef','Modified','_UIVersionString','CanvasContent1','LayoutWebpartsContent','Title','ContentTypeId','PromotedState','CheckoutUser')

# File-state, lock and JSON helpers adapted from PagePublishing.psm1 (2026-11-04).
function Get-HqlProperty {
    param($Object, [string]$Name, $Default = $null)
    if ($Object -is [Collections.IDictionary]) { if ($Object.Contains($Name)) { return $Object[$Name] }; return $Default }
    if ($null -ne $Object -and $null -ne $Object.PSObject.Properties[$Name]) { return $Object.$Name }
    return $Default
}

function ConvertTo-HqlSiteUrl {
    param([string]$Value, [string]$RequiredHost)
    $uri = $null
    if (-not [uri]::TryCreate($Value.Trim(), [UriKind]::Absolute, [ref]$uri) -or
        $uri.Scheme -ne 'https' -or -not $uri.IsDefaultPort -or $uri.UserInfo -or $uri.Query -or $uri.Fragment -or
        $uri.Host -notmatch '^[a-z0-9-]+\.sharepoint\.com$' -or $uri.Host -match '-admin\.sharepoint\.com$' -or
        $uri.AbsolutePath -match '(?i)/SitePages(?:/|$)|\.aspx$') {
        throw "Expected a SharePoint Online site URL: '$Value'."
    }
    if ($RequiredHost -and $uri.Host -ne $RequiredHost) { throw "Mixed tenant hosts are not supported: '$Value'." }
    return $uri.AbsoluteUri.TrimEnd('/')
}

function ConvertTo-HqlFieldValue {
    param([string]$Name,$Value)
    if ($null -eq $Value) { return $null }
    switch ($Name) {
        'Modified' {
            if ($Value -is [datetimeoffset]) { return $Value.UtcDateTime.ToString('o',[Globalization.CultureInfo]::InvariantCulture) }
            if ($Value -is [datetime]) {
                $date=if ($Value.Kind -eq [DateTimeKind]::Unspecified) { [datetime]::SpecifyKind($Value,[DateTimeKind]::Utc) } else { $Value }
                return $date.ToUniversalTime().ToString('o',[Globalization.CultureInfo]::InvariantCulture)
            }
            $date=[datetimeoffset]::Parse([string]$Value,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::AssumeUniversal)
            return $date.UtcDateTime.ToString('o',[Globalization.CultureInfo]::InvariantCulture)
        }
        'UniqueId' { return ([guid]$Value).ToString('D') }
        'ID' { return ([int]$Value).ToString([Globalization.CultureInfo]::InvariantCulture) }
        'ContentTypeId' { return [string](Get-HqlProperty $Value 'StringValue' ([string]$Value)) }
        'CheckoutUser' {
            $id=Get-HqlProperty $Value 'LookupId'
            if ($null -ne $id) { return 'UserId:'+([int]$id).ToString([Globalization.CultureInfo]::InvariantCulture) }
            return [string]$Value
        }
        'PromotedState' { return ([int]$Value).ToString([Globalization.CultureInfo]::InvariantCulture) }
        default { return [string]$Value }
    }
}

function Get-HqlPageSnapshot {
    param($Item)
    $values=[ordered]@{}
    foreach ($name in $script:HqlPageFields) {
        $present=if ($Item.FieldValues -is [Collections.Specialized.OrderedDictionary]) {$Item.FieldValues.Contains($name)} else {$Item.FieldValues.ContainsKey($name)}
        if (-not $present) {
            throw "Required page field was not loaded: '$name'."
        }
        $values[$name]=ConvertTo-HqlFieldValue $name $Item.FieldValues[$name]
    }
    # Strings, numbers and nulls only: subsequent CSOM loads cannot mutate this read.
    $id=[int]$values['ID']
    if ($id -le 0) { throw 'Required page ID field is not a positive integer.' }
    [pscustomobject]@{Id=$id;FieldValues=$values}
}

function Get-HqlPageFingerprint {
    param($Item)
    $snapshot=Get-HqlPageSnapshot $Item
    $data=[ordered]@{Id=$snapshot.Id;Fields=$snapshot.FieldValues}
    $bytes = [Text.Encoding]::UTF8.GetBytes(($data | ConvertTo-Json -Compress -Depth 5))
    return [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes))
}

function Get-HqlPageReadDiagnostic {
    param($Item)
    $fields=[ordered]@{}
    foreach ($name in $script:HqlPageFields) {
        $present=if ($Item.FieldValues -is [Collections.Specialized.OrderedDictionary]) {$Item.FieldValues.Contains($name)} else {$Item.FieldValues.ContainsKey($name)}
        $raw=if ($present) {$Item.FieldValues[$name]} else {$null}
        $value=$null;$errorText=''
        try { if ($present) { $value=ConvertTo-HqlFieldValue $name $raw } } catch { $errorText=$_.Exception.Message }
        $fields[$name]=[ordered]@{
            Present=$present;Type=$(if ($null -eq $raw) {'null'} else {$raw.GetType().FullName})
            Length=$(if ($null -eq $value) {0} else {$value.Length})
            Hash=$(if ($null -eq $value) {$null} else {[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($value)))})
            Value=$(if ($name -in @('ID','UniqueId','FileRef','Modified','_UIVersionString','ContentTypeId','PromotedState','CheckoutUser')) {$value} else {$null})
            NormalizationError=$errorText
        }
    }
    $objectId=$null;$idError=''
    try {$objectId=$Item.Id} catch {$idError=$_.Exception.Message}
    [pscustomobject]@{ItemId=$objectId;ItemIdReadError=$idError;Fields=$fields}
}

function Assert-HqlPageModelIdentity {
    param($Page,$ExpectedSnapshot,[guid]$ExpectedListId,[string]$FileRef,[string]$DiagnosticDirectory)
    $issues=[Collections.Generic.List[string]]::new()
    $actual=[ordered]@{CachedPageId=$null;LinkedItemId=$null;LinkedFieldId=$null;ListId='';FileRef='';UniqueId='';ReadErrors=@()}
    $item=Get-HqlProperty $Page 'PageListItem'
    try {$actual.CachedPageId=Get-HqlProperty $Page 'PageId'} catch {$actual.ReadErrors+=@($_.Exception.Message)}
    if ($null -eq $item) { $issues.Add('PageListItem is missing') } else {
        try {$actual.LinkedItemId=$item.Id} catch {$actual.ReadErrors+=@($_.Exception.Message)}
        try {
            $values=$item.Values
            if ($values.ContainsKey('ID')) {$actual.LinkedFieldId=$values['ID']}
            if ($values.ContainsKey('FileRef')) {$actual.FileRef=[string]$values['FileRef']}
            elseif ($values.ContainsKey('FileDirRef') -and $values.ContainsKey('FileLeafRef')) {$actual.FileRef=([string]$values['FileDirRef']).TrimEnd('/')+'/'+[string]$values['FileLeafRef']}
            if ($values.ContainsKey('UniqueId')) {$actual.UniqueId=[string]$values['UniqueId']}
        } catch {$actual.ReadErrors+=@($_.Exception.Message)}
    }
    try {$actual.ListId=[string]$Page.PagesLibrary.Id} catch {$actual.ReadErrors+=@($_.Exception.Message)}
    $linkedIds=@($actual.LinkedItemId,$actual.LinkedFieldId | Where-Object {$null -ne $_ -and [int]$_ -gt 0})
    if (-not $linkedIds.Count) {$issues.Add('Linked item ID is unavailable')}
    foreach ($id in $linkedIds) {if ([int]$id -ne $ExpectedSnapshot.Id) {$issues.Add("Linked item ID $id differs from expected $($ExpectedSnapshot.Id)")}}
    # PageId is a convenience cache. A linked list item is the identity authority;
    # if the cache has a value, it must agree too.
    if ($null -ne $actual.CachedPageId -and [int]$actual.CachedPageId -gt 0 -and [int]$actual.CachedPageId -ne $ExpectedSnapshot.Id) {$issues.Add("Cached page ID $($actual.CachedPageId) differs from expected $($ExpectedSnapshot.Id)")}
    $modelListId=[guid]::Empty
    if (-not [guid]::TryParse($actual.ListId,[ref]$modelListId) -or $modelListId -ne $ExpectedListId) {$issues.Add('Page library ID differs from expected library')}
    if ($actual.FileRef -ne $FileRef) {$issues.Add('Linked page path differs from configured homepage')}
    if ($actual.UniqueId) {
        $uniqueId=[guid]::Empty
        if (-not [guid]::TryParse($actual.UniqueId,[ref]$uniqueId) -or $uniqueId -ne [guid]$ExpectedSnapshot.FieldValues['UniqueId']) {$issues.Add('Linked page unique ID differs from configured homepage')}
    }
    if ($actual.ReadErrors.Count) {$issues.Add('Some model identity properties could not be read')}
    $path=''
    if ($DiagnosticDirectory) {
        $path=Join-Path $DiagnosticDirectory ('PageIdentity-'+[guid]::NewGuid().ToString('N')+'.json')
        Write-HqlJson $path ([ordered]@{Status=$(if($issues.Count){'Mismatch'}else{'Matched'});Expected=@{ItemId=$ExpectedSnapshot.Id;ListId=[string]$ExpectedListId;FileRef=$FileRef;UniqueId=$ExpectedSnapshot.FieldValues['UniqueId']};Actual=$actual;Issues=@($issues)})
    }
    if ($issues.Count) {throw "Loaded page model does not match the configured homepage item and library: $($issues -join '; '). Identity diagnostics: $path"}
}

function Write-HqlReadReport {
    param([string]$Directory,[string]$FileRef,[string]$Status,$Bootstrap,$Before,$After,[string[]]$ChangedFields,$FileState)
    if (-not $Directory) { return '' }
    $path=Join-Path $Directory ('HomepageRead-'+[guid]::NewGuid().ToString('N')+'.json')
    Write-HqlJson $path ([ordered]@{Utc=[datetime]::UtcNow.ToString('o');FileRef=$FileRef;Status=$Status;ChangedFields=@($ChangedFields);RequestedFields=$script:HqlPageFields;FileState=$FileState;Bootstrap=$Bootstrap;Before=$Before;After=$After})
    return $path
}

function Read-HqlRestJson {
    param([string]$Url,$Connection)
    # Preserve JSON nulls and response wrappers instead of depending on PnP's object projection.
    $raw=Invoke-PnPSPRestMethod -Url $Url -Accept 'application/json;odata=nometadata' -Raw -Connection $Connection -ErrorAction Stop
    if ([string]::IsNullOrWhiteSpace([string]$raw)) { return $null }
    return ConvertFrom-Json -InputObject $raw -AsHashtable -NoEnumerate -Depth 40 -ErrorAction Stop
}

function Get-HqlEditorLockState {
    param($Data)
    $value=Get-HqlProperty $Data 'd' $Data
    if ($value -is [Collections.IDictionary]) {
        if ($value.Contains('LockedByUser')) { $value=$value['LockedByUser'] }
        elseif ((Get-HqlProperty $value 'odata.null' $false) -eq $true -or (Get-HqlProperty $value '@odata.null' $false) -eq $true) { $value=$null }
        elseif ($value.Contains('value') -and $null -eq $value['value']) { $value=$null }
    }
    if ($null -eq $value) { return [pscustomobject]@{Locked=$false;LockedBy=''} }
    $id=0
    if (-not [int]::TryParse([string](Get-HqlProperty $value 'Id' ''),[ref]$id) -or $id -le 0) {
        throw 'Editor-lock lookup returned an unresolved user; lock state could not be established.'
    }
    return [pscustomobject]@{Locked=$true;LockedBy=[string](Get-HqlProperty $value 'LoginName' '')}
}

function Get-HqlFileState {
    param([string]$Url, $Connection)
    # Read current server state directly instead of reusing previously loaded CSOM properties.
    $path=[uri]::EscapeDataString($Url.Replace("'","''"))
    $fileApi="/_api/web/GetFileByServerRelativePath(decodedUrl='$path')"
    $api=$fileApi + '?' +
        '$select=Level,CheckOutType,MajorVersion,MinorVersion,UIVersionLabel,LockedByUser/Id,LockedByUser/LoginName&$expand=LockedByUser'
    $response=Read-HqlRestJson $api $Connection
    $file=Get-HqlProperty $response 'd' $response
    foreach ($name in @('Level','CheckOutType','MajorVersion','MinorVersion','UIVersionLabel')) {
        if ($file -isnot [Collections.IDictionary] -or -not $file.Contains($name)) { throw "File-state response is missing '$name'." }
    }
    if ($file.Contains('LockedByUser')) {
        $lockState=Get-HqlEditorLockState $file['LockedByUser']
    } else {
        # A missing optional expansion is not evidence of either a lock or no lock.
        # Resolve the navigation property explicitly; failed/unknown lookups still fail closed.
        $lockResponse=Read-HqlRestJson ($fileApi + '/LockedByUser?$select=Id,LoginName') $Connection
        $lockState=Get-HqlEditorLockState $lockResponse
    }
    [pscustomobject]@{
        Level = [string][Microsoft.SharePoint.Client.FileLevel]([int]$file.Level)
        CheckOutType = [string][Microsoft.SharePoint.Client.CheckOutType]([int]$file.CheckOutType)
        Locked = $lockState.Locked
        LockedBy = $lockState.LockedBy
        MajorVersion = [int]$file.MajorVersion
        MinorVersion = [int]$file.MinorVersion
        Version = [string]$file.UIVersionLabel
    }
}

function ConvertTo-HqlCanonicalJsonValue {
    param($Value)
    if ($null -eq $Value) { return 'null' }
    if ($Value -is [Collections.IDictionary]) {
        $keys=[string[]]@($Value.Keys)
        [Array]::Sort($keys,[StringComparer]::Ordinal)
        $parts=@(foreach ($key in $keys) { (ConvertTo-Json -InputObject $key -Compress) + ':' + (ConvertTo-HqlCanonicalJsonValue $Value[$key]) })
        return '{' + ($parts -join ',') + '}'
    }
    if ($Value -is [Collections.IEnumerable] -and $Value -isnot [string]) {
        return '[' + (@(foreach ($entry in $Value) { ConvertTo-HqlCanonicalJsonValue $entry }) -join ',') + ']'
    }
    return ConvertTo-Json -InputObject $Value -Compress -Depth 100
}

function Test-HqlJsonEqual {
    param([string]$Left,[string]$Right)
    if ($Left -ceq $Right) { return $true }
    try {
        $leftValue=ConvertFrom-Json -InputObject $Left -AsHashtable -NoEnumerate -Depth 100 -ErrorAction Stop
        $rightValue=ConvertFrom-Json -InputObject $Right -AsHashtable -NoEnumerate -Depth 100 -ErrorAction Stop
        return (ConvertTo-HqlCanonicalJsonValue $leftValue) -ceq (ConvertTo-HqlCanonicalJsonValue $rightValue)
    } catch { return $false }
}

function Write-HqlJson {
    param([string]$Path,$Value)
    [IO.File]::WriteAllText($Path, (ConvertTo-Json -InputObject $Value -Depth 100), [Text.UTF8Encoding]::new($false))
}

function Write-HqlJournal {
    param([string]$Path,[string]$Event,$Data)
    $line=ConvertTo-Json -InputObject ([ordered]@{Utc=[datetime]::UtcNow.ToString('o');Event=$Event;Data=$Data}) -Depth 30 -Compress
    [IO.File]::AppendAllText($Path,$line+[Environment]::NewLine,[Text.UTF8Encoding]::new($false))
}

function Open-HqlConnection {
    param([string]$Url,[guid]$ClientId,[string]$Authentication,[switch]$PersistLogin,[switch]$ForceAuthentication,[switch]$Admin)
    $options=@{Url=$Url;ClientId=$ClientId;ReturnConnection=$true;ValidateConnection=(-not $Admin);ErrorAction='Stop'}
    if ($Authentication -eq 'DeviceLogin') { $options.DeviceLogin=$true } else { $options.Interactive=$true }
    if ($PersistLogin) { $options.PersistLogin=$true }
    if ($ForceAuthentication) { $options.ForceAuthentication=$true }
    $connection=Connect-PnPOnline @options
    if ($null -eq $connection -or ([string]$connection.Url).TrimEnd('/') -ne $Url) { throw "Connection URL does not match '$Url'." }
    return $connection
}

function Close-HqlConnection {
    param($Connection)
    $context=Get-HqlProperty $Connection 'Context'
    if ($context -is [IDisposable]) {
        try { $context.Dispose() } catch { Write-Warning "Connection cleanup failed: $($_.Exception.Message)" }
    }
}

function Assert-HqlMembership {
    param($Connection,[string]$SiteUrl,[string]$HubUrl,[guid]$HubId)
    $site=Get-PnPSite -Includes Id,Url,HubSiteId,IsHubSite -Connection $Connection -ErrorAction Stop
    if ((ConvertTo-HqlSiteUrl ([string]$site.Url)) -ne $SiteUrl) { throw 'Connection is not at the requested site collection root.' }
    if ($SiteUrl -eq $HubUrl) {
        if ([guid]$site.Id -ne $HubId -or -not $site.IsHubSite) { throw 'Hub identity changed.' }
    } elseif ([guid]$site.HubSiteId -ne $HubId) { throw 'Target is not directly associated with the configured Pulse hub.' }
}

function Get-HqlLanding {
    param($Connection,[string]$SiteUrl,[string]$DiagnosticDirectory)
    $web=Get-PnPWeb -Includes Url,RootFolder,CurrentUser -Connection $Connection -ErrorAction Stop
    if ((ConvertTo-HqlSiteUrl ([string]$web.Url)) -ne $SiteUrl) { throw 'Web URL does not match target.' }
    $null=Get-PnPProperty -ClientObject $web.RootFolder -Property WelcomePage -Connection $Connection -ErrorAction Stop
    $welcome=[string]$web.RootFolder.WelcomePage
    if ([string]::IsNullOrWhiteSpace($welcome) -or $welcome -match '[?#\\]' -or $welcome -match '^https?:') { throw "Unsupported or missing homepage: '$welcome'." }
    $webPath=([uri]$SiteUrl).AbsolutePath.TrimEnd('/')
    $fileRef=[uri]::UnescapeDataString($(if ($welcome.StartsWith('/')) { $welcome } else { "$webPath/$welcome" }))
    if ($fileRef -match '(?:^|/)\.\.?(?:/|$)' -or $fileRef -match '[?#\\]') { throw 'Homepage path contains unsupported segments.' }
    if (-not $fileRef.StartsWith($webPath+'/',[StringComparison]::OrdinalIgnoreCase) -or $fileRef -notmatch '(?i)\.aspx$') { throw 'Configured homepage is not an ASPX page inside this web.' }
    $item=Get-PnPFile -Url $fileRef -AsListItem -ThrowExceptionIfFileNotFound -Connection $Connection -ErrorAction Stop
    if ($null -eq $item) { throw "Configured homepage file could not be read: '$fileRef'." }
    $bootstrapItemId=[int]$item.Id
    if ($bootstrapItemId -le 0 -and $item.FieldValues.ContainsKey('ID')) {$bootstrapItemId=[int]$item.FieldValues['ID']}
    if ($bootstrapItemId -le 0) {throw 'Configured homepage file did not return a positive item ID.'}
    $bootstrapDiagnostic=Get-HqlPageReadDiagnostic $item
    if ([string]$item.FieldValues['FileRef'] -ne $fileRef) { throw 'Homepage item URL does not match.' }
    if ([string]$item.FieldValues['ContentTypeId'] -notlike '0x0101009D1CB255DA76424F860D91F20E6C4118*') { throw 'Homepage is not a modern Site Page.' }
    # Get-PnPList's string URL lookup expects a web-relative URL. Resolve the
    # actual homepage item's parent library by ID instead of passing a server-
    # relative path or assuming its title or URL is SitePages.
    $null=Get-PnPProperty -ClientObject $item -Property ParentList -Connection $Connection -ErrorAction Stop
    $parentList=Get-HqlProperty $item 'ParentList'
    if ($null -eq $parentList) { throw 'Homepage parent library could not be resolved.' }
    $null=Get-PnPProperty -ClientObject $parentList -Property Id -Connection $Connection -ErrorAction Stop
    $parentListId=[guid]$parentList.Id
    if ($parentListId -eq [guid]::Empty) { throw 'Homepage parent library returned an empty ID.' }
    $list=Get-PnPList -Identity $parentListId -Includes RootFolder,BaseTemplate,ForceCheckout,EnableModeration,EnableMinorVersions,EnableVersioning -Connection $Connection -ErrorAction Stop
    if ($null -eq $list -or [guid]$list.Id -ne $parentListId -or [int]$list.BaseTemplate -ne 119) { throw 'Homepage parent library is not the expected page library.' }
    $listRoot=([string]$list.RootFolder.ServerRelativeUrl).TrimEnd('/')
    if (-not $listRoot.StartsWith($webPath+'/',[StringComparison]::OrdinalIgnoreCase) -or -not $fileRef.StartsWith($listRoot+'/',[StringComparison]::OrdinalIgnoreCase)) {
        throw 'Configured homepage is not inside the resolved page library in this web.'
    }
    $pageName=$fileRef.Substring($listRoot.Length+1)
    if ($pageName -match '(?i)(?:^|/)(templates|forms)(?:/|$)') { throw 'A template or library form is configured as the homepage; review it manually.' }
    # Bootstrap file data identifies the library only. Compare two identical,
    # explicit field projections around loading the page model and file state.
    $item=Get-PnPListItem -List $parentListId -Id $bootstrapItemId -Fields $script:HqlPageFields -Includes Id -Connection $Connection -ErrorAction Stop
    $beforeDiagnostic=Get-HqlPageReadDiagnostic $item
    try { $beforeSnapshot=Get-HqlPageSnapshot $item } catch {
        $diagnosticPath=Write-HqlReadReport $DiagnosticDirectory $fileRef 'MissingOrInvalidFields' $bootstrapDiagnostic $beforeDiagnostic $null @()
        throw "$($_.Exception.Message) Read diagnostics: $diagnosticPath"
    }
    if ([string]$beforeSnapshot.FieldValues['FileRef'] -ne $fileRef) { throw 'Explicit homepage read returned a different file.' }
    if ($beforeSnapshot.Id -ne $bootstrapItemId) {throw "Explicit homepage read returned ID $($beforeSnapshot.Id), expected $bootstrapItemId."}
    $page=Get-PnPPage -Identity $pageName -Connection $Connection -ErrorAction Stop
    Assert-HqlPageModelIdentity $page $beforeSnapshot $parentListId $fileRef $DiagnosticDirectory
    if ([string]$page.LayoutType -notin @('Home','Article')) { throw "Unsupported homepage layout: $($page.LayoutType)." }
    $state=Get-HqlFileState $fileRef $Connection
    $freshItem=Get-PnPListItem -List $parentListId -Id $beforeSnapshot.Id -Fields $script:HqlPageFields -Includes Id -Connection $Connection -ErrorAction Stop
    $afterDiagnostic=Get-HqlPageReadDiagnostic $freshItem
    try { $afterSnapshot=Get-HqlPageSnapshot $freshItem } catch {
        $diagnosticPath=Write-HqlReadReport $DiagnosticDirectory $fileRef 'MissingOrInvalidFields' $bootstrapDiagnostic $beforeDiagnostic $afterDiagnostic @()
        throw "$($_.Exception.Message) Read diagnostics: $diagnosticPath"
    }
    $changedFields=@(foreach ($name in $script:HqlPageFields) {
        if ($beforeSnapshot.FieldValues[$name] -cne $afterSnapshot.FieldValues[$name]) { $name }
    })
    if ($beforeSnapshot.Id -ne $afterSnapshot.Id) { $changedFields+=@('ItemId') }
    if ($state.Version -ne [string]$afterSnapshot.FieldValues['_UIVersionString']) { $changedFields+=@('FileState.Version') }
    $diagnosticPath=Write-HqlReadReport $DiagnosticDirectory $fileRef $(if ($changedFields.Count) {'InconsistentRead'} else {'Stable'}) $bootstrapDiagnostic $beforeDiagnostic $afterDiagnostic $changedFields $state
    if ($changedFields.Count) { throw "Homepage reads differ in: $($changedFields -join ', '). No page changes were made by this inspection. Read diagnostics: $diagnosticPath" }
    [pscustomobject]@{Web=$web;WelcomePage=$welcome;FileRef=$fileRef;PageName=$pageName;List=$list;Item=$freshItem;Snapshot=$afterSnapshot;Page=$page;State=$state}
}

function Get-HqlControlInventory {
    param($Page)
    foreach ($control in @($Page.Controls)) {
        [pscustomobject]@{
            InstanceId=[string]$control.InstanceId
            WebPartId=[string](Get-HqlProperty $control 'WebPartId' '')
            Title=[string](Get-HqlProperty $control 'Title' '')
            Text=[string](Get-HqlProperty $control 'Text' '')
            PropertiesJson=[string](Get-HqlProperty $control 'PropertiesJson' '')
            DataVersion=[string](Get-HqlProperty $control 'DataVersion' '')
            ServerProcessedContent=[string](Get-HqlProperty $control 'ServerProcessedContent' '')
            DynamicDataPaths=[string](Get-HqlProperty $control 'DynamicDataPaths' '')
            DynamicDataValues=[string](Get-HqlProperty $control 'DynamicDataValues' '')
            Section=[float]$control.Section.Order
            Column=[int]$control.Column.Order
            Vertical=[bool]$control.Column.IsVerticalSectionColumn
            Order=[int]$control.Order
        }
    }
}

function Get-HqlVerticalColumn {
    param($Page)
    $columns=@(foreach ($section in $Page.Sections) { foreach ($column in $section.Columns) { if ($column.IsVerticalSectionColumn) { $column } } })
    if ($columns.Count -ne 1) { throw "Expected one existing vertical section; found $($columns.Count). Review the layout manually." }
    return $columns[0]
}

function Get-HqlComponentDefinition {
    param($Landing,[string]$Title,[string]$PropertiesPath,[string]$RunPath)
    $available=@($Landing.Page.AvailablePageComponents())
    $inventory=[Collections.Generic.List[object]]::new()
    $matches=[Collections.Generic.List[object]]::new()
    foreach ($component in $available) {
        $manifest=ConvertFrom-Json -InputObject $component.Manifest -AsHashtable -Depth 100 -ErrorAction Stop
        foreach ($entry in @(Get-HqlProperty $manifest 'preconfiguredEntries' @())) {
            $titleMap=Get-HqlProperty $entry 'title' @{}
            $entryTitle=[string](Get-HqlProperty $titleMap 'default' '')
            $inventory.Add([pscustomobject]@{ComponentId=$component.Id;Name=$component.Name;Title=$entryTitle})
            if ($entryTitle.Trim() -eq $Title.Trim()) { $matches.Add([pscustomobject]@{Component=$component;Entry=$entry;Manifest=$manifest}) }
        }
    }
    $inventory | Export-Csv -LiteralPath (Join-Path $RunPath 'ReferenceComponents.csv') -NoTypeInformation -Encoding utf8 -WhatIf:$false
    if ($matches.Count -ne 1) { throw "Expected one available web part with exact title '$Title'; found $($matches.Count). Inspect ReferenceComponents.csv. No component ID will be guessed." }
    $match=$matches[0];$id=[guid]$match.Component.Id
    if ($id -eq [guid]::Empty -or [guid]$match.Manifest.id -ne $id -or $match.Manifest.componentType -ne 'WebPart') { throw 'Component manifest identity is inconsistent.' }
    $source=@($Landing.Page.Controls | Where-Object { (Get-HqlProperty $_ 'WebPartId' '') -eq [string]$id })
    if ($source.Count -ne 1) { throw "Reference homepage must contain exactly one instance of '$Title'; found $($source.Count)." }
    if (-not $source[0].Column.IsVerticalSectionColumn) { throw 'Reference button is not in a vertical section.' }
    $defaults=Get-HqlProperty $match.Entry 'properties' @{}
    $properties=ConvertTo-Json -InputObject $defaults -Depth 100 -Compress
    $referenceProperties=[string]$source[0].PropertiesJson
    $same=Test-HqlJsonEqual $properties $referenceProperties
    $explicit=$false
    if ($PropertiesPath) {
        $propertiesObject=Get-Content -LiteralPath $PropertiesPath -Raw -ErrorAction Stop | ConvertFrom-Json -AsHashtable -Depth 100 -NoEnumerate -ErrorAction Stop
        if ($propertiesObject -isnot [Collections.IDictionary]) { throw 'WebPartPropertiesPath must contain a JSON object of web-part properties.' }
        $properties=ConvertTo-Json -InputObject $propertiesObject -Depth 100 -Compress
        $explicit=$true
    }
    $definition=[pscustomobject]@{
        Id=[string]$id;Title=$Title;PropertiesJson=$properties;ReferencePropertiesJson=$referenceProperties
        DefaultPropertiesJson=(ConvertTo-Json -InputObject $defaults -Depth 100 -Compress)
        ReferenceMatchesDefaults=$same;ExplicitProperties=$explicit
        ConfigurationReady=($same -or $explicit)
        ReferencePage=$Landing.FileRef
        # Keep the original manifest for auditing and to detect target package differences.
        Manifest=$match.Component.Manifest
    }
    Write-HqlJson (Join-Path $RunPath 'Component.json') $definition
    return $definition
}

function Get-HqlAssessment {
    param($Landing,$Definition,$Connection)
    $state=$Landing.State
    if ($state.Level -notin @('Draft','Published') -or $state.MajorVersion -lt 0 -or $state.MinorVersion -lt 0) { throw 'Unrecognized file publication state.' }
    if ($state.CheckOutType -ne 'None' -or $null -ne $Landing.Snapshot.FieldValues['CheckoutUser']) { throw 'Homepage is checked out. Check it in before running.' }
    if ($state.Locked) { throw "Homepage is locked by an editor: $($state.LockedBy)." }
    if ($null -ne $Landing.Page.ScheduledPublishDate) { throw 'Homepage has a publishing schedule. Review it before running.' }
    if ($Landing.List.EnableModeration) { throw 'Site Pages requires approval; use its approval workflow.' }
    if ($Landing.List.ForceCheckout) { throw 'Site Pages requires checkout; review the library settings/workflow.' }
    if (-not $Landing.List.EnableVersioning -or -not $Landing.List.EnableMinorVersions) { throw 'Major and minor versions are required to preserve draft publication state.' }
    $null=Get-PnPProperty -ClientObject $Landing.Item -Property EffectiveBasePermissions -Connection $Connection -ErrorAction Stop
    if (-not $Landing.Item.EffectiveBasePermissions.Has([Microsoft.SharePoint.Client.PermissionKind]::EditListItems)) { throw 'Current account cannot edit this homepage.' }
    $column=Get-HqlVerticalColumn $Landing.Page
    $buttons=@($Landing.Page.Controls | Where-Object { (Get-HqlProperty $_ 'WebPartId' '') -eq $Definition.Id })
    if ($buttons.Count -gt 1) { throw "Homepage already contains $($buttons.Count) instances of the button. Resolve duplicates manually." }
    $action='Add'
    if ($buttons.Count -eq 1) {
        $button=$buttons[0]
        $first=@($column.Controls | Sort-Object Order | Select-Object -First 1)
        $top=$button.Column.IsVerticalSectionColumn -and $first.Count -eq 1 -and $first[0].InstanceId -eq $button.InstanceId
        $action=if ($top) { 'None' } else { 'MoveToTop' }
    }
    if ($action -eq 'Add') {
        if (-not $Definition.ConfigurationReady) { throw 'Reference button properties differ from package defaults. Review Component.json; provide a reviewed shared properties JSON with -WebPartPropertiesPath before adding buttons.' }
        $components=@($Landing.Page.AvailablePageComponents() | Where-Object { [guid]$_.Id -eq [guid]$Definition.Id })
        if ($components.Count -ne 1) { throw 'Required button component is not available on this site. Check its app deployment separately using PulseHubApps.' }
        $targetManifest=ConvertFrom-Json -InputObject $components[0].Manifest -AsHashtable -Depth 100 -ErrorAction Stop
        $referenceManifest=ConvertFrom-Json -InputObject $Definition.Manifest -AsHashtable -Depth 100 -ErrorAction Stop
        if ([string]$targetManifest.version -ne [string]$referenceManifest.version) { throw 'Target web-part version differs from the reference. Align app versions before rollout.' }
        $component=$components[0]
    } else { $component=$null }
    [pscustomobject]@{Action=$action;Column=$column;Component=$component;Button=$(if ($buttons.Count) {$buttons[0]} else {$null});WasPublished=($state.MajorVersion -gt 0);ExistingDraft=($state.MajorVersion -gt 0 -and $state.MinorVersion -gt 0)}
}

function Set-HqlButtonInMemory {
    param($Landing,$Assessment,$Definition)
    $page=$Landing.Page;$column=$Assessment.Column
    $others=@($column.Controls | Where-Object { $null -eq $Assessment.Button -or $_.InstanceId -ne $Assessment.Button.InstanceId } | Sort-Object Order)
    $order=2
    foreach ($control in $others) { $control.Order=$order;$order++ }
    if ($Assessment.Action -eq 'Add') {
        $button=$page.NewWebPart($Assessment.Component)
        $button.PropertiesJson=$Definition.PropertiesJson
        # Use the actual vertical column, not an assumed section/column number.
        $page.AddControl($button,$column,1)
    } elseif ($Assessment.Action -eq 'MoveToTop') {
        $button=$Assessment.Button
        $button.Move($column,1)
        # Move can reindex controls. Set final order explicitly.
        $order=2;foreach ($control in $others) { $control.Order=$order;$order++ }
        $button.Order=1
    } else { throw 'No change was requested.' }
    return [string]$button.InstanceId
}

function Assert-HqlPreservedControls {
    param([object[]]$Before,[object[]]$After,[string]$ButtonId,[string]$Action)
    $expected=$Before.Count + $(if ($Action -eq 'Add') {1} else {0})
    if ($After.Count -ne $expected) { throw "Unexpected page control count: expected $expected, observed $($After.Count)." }
    foreach ($old in $Before) {
        $observed=@($After | Where-Object InstanceId -EQ $old.InstanceId)
        if ($observed.Count -ne 1) { throw "Existing control missing or duplicated: $($old.InstanceId)." }
        $new=$observed[0]
        foreach ($key in @('WebPartId','Title','Text','DataVersion')) {
            if ($old.$key -cne $new.$key) { throw "Existing control content changed ($key): $($old.InstanceId)." }
        }
        foreach ($key in @('PropertiesJson','ServerProcessedContent','DynamicDataPaths','DynamicDataValues')) {
            if (-not (Test-HqlJsonEqual $old.$key $new.$key)) { throw "Existing control JSON changed ($key): $($old.InstanceId)." }
        }
        if ($old.InstanceId -ne $ButtonId -and ($old.Section -ne $new.Section -or $old.Column -ne $new.Column -or $old.Vertical -ne $new.Vertical)) {
            throw "Existing control location changed: $($old.InstanceId)."
        }
    }
    # Relative order of every other control in each original column must be preserved.
    $kept=@($Before | Where-Object InstanceId -NE $ButtonId)
    foreach ($group in @($kept | Group-Object Section,Column,Vertical)) {
        $ids=@($group.Group | Sort-Object Order | ForEach-Object InstanceId)
        $afterIds=@($After | Where-Object InstanceId -In $ids | Sort-Object Order | ForEach-Object InstanceId)
        if (($ids -join '|') -cne ($afterIds -join '|')) { throw 'Relative order of existing controls changed.' }
    }
}

function Assert-HqlUnchanged {
    param($Before,$Current)
    if ($Before.FileRef -ne $Current.FileRef -or $Before.WelcomePage -ne $Current.WelcomePage -or
        (Get-HqlPageFingerprint $Before.Snapshot) -ne (Get-HqlPageFingerprint $Current.Snapshot) -or
        (ConvertTo-HqlCanonicalJsonValue $Before.State) -cne (ConvertTo-HqlCanonicalJsonValue $Current.State)) { throw 'Homepage or publication state changed after preflight; run a new dry run.' }
}

function Get-HqlHeaderComparison {
    param([string]$BeforeHeader,[string]$AfterHeader,[object[]]$BeforeControls,$AfterPage)
    if ($BeforeHeader -ceq $AfterHeader) { return 'Exact' }
    # With a modern Banner/PageTitle web part in the canvas, PnP writes an
    # empty legacy header field. Only recognize the observed empty placeholder
    # forms here. Real markup, attributes, images and text remain protected.
    $emptyPattern='\A\s*(?:<div>\s*</div>)?\s*\z'
    $options=[Text.RegularExpressions.RegexOptions]'IgnoreCase,CultureInvariant'
    if (-not [regex]::IsMatch($BeforeHeader,$emptyPattern,$options) -or -not [regex]::IsMatch($AfterHeader,$emptyPattern,$options)) { return 'Mismatch' }
    $header=Get-HqlProperty $AfterPage 'PageHeader'
    if ([string](Get-HqlProperty $header 'Type' '') -ne 'PageTitleWebPart') { return 'Mismatch' }
    if (@($BeforeControls | Where-Object WebPartId -EQ 'cbe7b0a9-3504-44dd-a3a3-0e5cacd07788').Count -eq 0) { return 'Mismatch' }
    # Callers must first verify all original controls, including Banner data.
    return 'EmptyPlaceholderNormalization'
}

function Wait-HqlVerification {
    param($Connection,[string]$SiteUrl,$Before,[object[]]$Controls,[string]$ButtonId,$Definition,$Assessment,[string]$Journal,[Alias('SavedDraft')][switch]$SavedContent)
    $reason='';$observedVersion=''
    for ($attempt=1;$attempt -le 4;$attempt++) {
        try {
            $after=Get-HqlLanding $Connection $SiteUrl -DiagnosticDirectory (Split-Path -Parent $Journal)
            $state=$after.State;$observedVersion=$state.Version
            if ($after.FileRef -ne $Before.FileRef -or $after.WelcomePage -ne $Before.WelcomePage -or [string]$after.Snapshot.FieldValues['UniqueId'] -ne [string]$Before.Snapshot.FieldValues['UniqueId']) { throw 'Homepage identity changed.' }
            if ($state.CheckOutType -ne 'None') { throw 'Homepage remains checked out after saving.' }
            # PnP saves existing pages with SystemUpdate, which can preserve the
            # version label. The exact persisted instance/properties/content
            # checks below prove the write; a new version is not a prerequisite.
            if ($SavedContent) {
                if ($state.Level -notin @('Draft','Published') -or $state.MajorVersion -ne $Before.State.MajorVersion -or $state.MinorVersion -lt $Before.State.MinorVersion) { throw 'Save unexpectedly changed the publication state or rolled back the version.' }
                if ($Before.State.MinorVersion -gt 0 -and $state.Level -ne 'Draft') { throw 'Existing draft edits became published before the publication step.' }
            } elseif ($Assessment.WasPublished) {
                if ($state.Level -ne 'Published' -or $state.MinorVersion -ne 0 -or $state.MajorVersion -lt [math]::Max(1,$Before.State.MajorVersion)) { throw 'The expected published major version was not observed.' }
            } elseif ($state.MajorVersion -ne 0 -or $state.Level -ne 'Draft' -or $state.MinorVersion -lt [math]::Max(1,$Before.State.MinorVersion)) { throw 'Never-published homepage did not remain a draft.' }
            $matches=@($after.Page.Controls | Where-Object { (Get-HqlProperty $_ 'WebPartId' '') -eq $Definition.Id })
            $vertical=Get-HqlVerticalColumn $after.Page
            $first=@($vertical.Controls | Sort-Object Order | Select-Object -First 1)
            if ($matches.Count -ne 1 -or [string]$matches[0].InstanceId -ne $ButtonId -or -not $matches[0].Column.IsVerticalSectionColumn -or $first.Count -ne 1 -or [string]$first[0].InstanceId -ne $ButtonId) { throw 'Exactly one button at the top of the vertical section was not observed.' }
            if ($Assessment.Action -eq 'Add' -and -not (Test-HqlJsonEqual $matches[0].PropertiesJson $Definition.PropertiesJson)) { throw 'New button properties do not match the reviewed configuration.' }
            Assert-HqlPreservedControls $Controls @(Get-HqlControlInventory $after.Page) $ButtonId $Assessment.Action
            foreach ($field in @('Title','PromotedState','ContentTypeId')) {
                if ([string]$Before.Snapshot.FieldValues[$field] -cne [string]$after.Snapshot.FieldValues[$field]) { throw "Page metadata/header changed: $field." }
            }
            $headerComparison=Get-HqlHeaderComparison ([string]$Before.Snapshot.FieldValues['LayoutWebpartsContent']) ([string]$after.Snapshot.FieldValues['LayoutWebpartsContent']) $Controls $after.Page
            if ($headerComparison -eq 'Mismatch') { throw 'Page metadata/header changed: LayoutWebpartsContent.' }
            if ($headerComparison -eq 'EmptyPlaceholderNormalization') {
                Write-HqlJournal $Journal 'EmptyHeaderPlaceholderNormalized' @{SiteUrl=$SiteUrl;BeforeLength=([string]$Before.Snapshot.FieldValues['LayoutWebpartsContent']).Length;AfterLength=([string]$after.Snapshot.FieldValues['LayoutWebpartsContent']).Length;BannerControlsVerified=$true}
            }
            Write-HqlJournal $Journal 'Verified' @{SiteUrl=$SiteUrl;Version=$state.Version;Attempt=$attempt}
            return [pscustomobject]@{Verified=$true;Version=$state.Version;Message='';Landing=$after}
        } catch {
            $reason=$_.Exception.Message
            Write-HqlJournal $Journal 'VerificationReadFailed' @{SiteUrl=$SiteUrl;Version=$observedVersion;Attempt=$attempt;Reason=$reason}
            if ($attempt -lt 4) { Start-Sleep -Seconds 2 }
        }
    }
    [pscustomobject]@{Verified=$false;Version=$observedVersion;Message=$reason}
}

function Invoke-PulseLandingQuickLinks {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='Medium')]
    param(
        [ValidateSet('DryRun','Apply')][string]$Mode='DryRun',[switch]$DryRun,
        [string[]]$SiteUrl,[string]$SiteListPath,[string[]]$ExcludeSiteUrl,[switch]$IncludeHubSite,
        [string]$HubSiteUrl='https://example.sharepoint.com/sites/sample-6a32ecd0',
        [string]$ReferenceSiteUrl='https://example.sharepoint.com/sites/sample-0ccefa8c',
        [string]$WebPartTitle='Pulse add homepage quick link',[string]$WebPartPropertiesPath,
        [guid]$ClientId='ec318d33-5d9e-5cc5-931d-0962596087e7',
        [ValidateSet('Interactive','DeviceLogin')][string]$Authentication='Interactive',
        [switch]$PersistLogin,[switch]$ForceAuthentication,
        [string]$ReportDirectory=(Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'PulseLandingQuickLinks\Reports')
    )
    $ErrorActionPreference='Stop'
    if ($DryRun -or $WhatIfPreference) { $Mode='DryRun' }
    if ($SiteUrl -and $SiteListPath) { throw 'Choose SiteUrl or SiteListPath, not both.' }
    if ($ClientId -eq [guid]::Empty) { throw 'ClientId cannot be empty.' }
    if ($Authentication -eq 'DeviceLogin' -and $ForceAuthentication) { throw 'ForceAuthentication is supported with Interactive login only. Omit it for DeviceLogin.' }
    $hub=ConvertTo-HqlSiteUrl $HubSiteUrl;$tenantHost=([uri]$hub).Host
    $reference=ConvertTo-HqlSiteUrl $ReferenceSiteUrl $tenantHost
    $requested=@(foreach ($url in $SiteUrl) { ConvertTo-HqlSiteUrl $url $tenantHost })
    if ($SiteListPath) {
        $csv=@(Import-Csv -LiteralPath $SiteListPath -ErrorAction Stop)
        if (-not $csv.Count -or $null -eq $csv[0].PSObject.Properties['SiteUrl']) { throw 'Site CSV must have at least one row and a SiteUrl column.' }
        $requested=@($csv | ForEach-Object { ConvertTo-HqlSiteUrl $_.SiteUrl $tenantHost })
    }
    if (($PSBoundParameters.ContainsKey('SiteUrl') -or $SiteListPath) -and -not $requested.Count) { throw 'An explicit site selection cannot be empty.' }
    $excluded=@(foreach ($url in $ExcludeSiteUrl) { ConvertTo-HqlSiteUrl $url $tenantHost })
    if ($WebPartPropertiesPath) { $WebPartPropertiesPath=(Resolve-Path -LiteralPath $WebPartPropertiesPath -ErrorAction Stop).Path }
    $runId=[datetime]::UtcNow.ToString('yyyyMMdd-HHmmss')+'Z-'+$Mode+'-'+[guid]::NewGuid().ToString('N').Substring(0,8)
    $runPath=Join-Path ([IO.Path]::GetFullPath($ReportDirectory)) $runId
    $null=[IO.Directory]::CreateDirectory($runPath)
    $journal=Join-Path $runPath 'Journal.jsonl'
    $rows=[Collections.Generic.List[object]]::new();$connections=[Collections.Generic.List[object]]::new()
    $targets=@();$fatal='';$fatalStage='';$fatalUrl='';$fatalHint='';$hubId=[guid]::Empty
    $runStage='Start';$runUrl=$hub
    Write-Host "Mode: $Mode. Reports: $runPath"
    Write-HqlJson (Join-Path $runPath 'Selection.json') @{Mode=$Mode;HubSiteUrl=$hub;ReferenceSiteUrl=$reference;Requested=$requested;Excluded=$excluded;IncludeHubSite=[bool]$IncludeHubSite;WebPartTitle=$WebPartTitle;PropertiesPath=$WebPartPropertiesPath}
    Write-HqlJson (Join-Path $runPath 'Environment.json') @{Utc=[datetime]::UtcNow.ToString('o');Computer=[Environment]::MachineName;WindowsUser=[Environment]::UserName;PowerShell=$PSVersionTable.PSVersion.ToString();PnPVersion=[string](Get-Module PnP.PowerShell | Select-Object -First 1 -ExpandProperty Version)}
    $auth=@{ClientId=$ClientId;Authentication=$Authentication;PersistLogin=$PersistLogin;ForceAuthentication=$ForceAuthentication}
    try {
        $runStage='ConnectHubSite';$runUrl=$hub
        Write-HqlJournal $journal 'StageStarted' @{Stage=$runStage;Url=$runUrl}
        $hubConnection=Open-HqlConnection -Url $hub @auth;$connections.Add($hubConnection)
        $runStage='ValidateHubSite'
        Write-HqlJournal $journal 'StageStarted' @{Stage=$runStage;Url=$runUrl}
        $hubSite=Get-PnPSite -Includes Id,Url,IsHubSite -Connection $hubConnection -ErrorAction Stop
        $hubId=[guid]$hubSite.Id
        if (-not $hubSite.IsHubSite -or $hubId -eq [guid]::Empty -or (ConvertTo-HqlSiteUrl $hubSite.Url) -ne $hub) { throw 'Configured Pulse URL is not the expected registered hub.' }
        if ($requested.Count) { $candidates=$requested } else {
            $adminUrl='https://'+$tenantHost.Replace('.sharepoint.com','-admin.sharepoint.com')
            $runStage='ConnectAdminSite';$runUrl=$adminUrl
            Write-HqlJournal $journal 'StageStarted' @{Stage=$runStage;Url=$runUrl}
            $admin=Open-HqlConnection -Url $adminUrl -Admin @auth;$connections.Add($admin)
            $runStage='LookupRegisteredHub'
            Write-HqlJournal $journal 'StageStarted' @{Stage=$runStage;Url=$runUrl}
            $hubInfo=@(Get-PnPHubSite -Identity $hub -Connection $admin -ErrorAction Stop)
            if ($hubInfo.Count -ne 1 -or [guid]$hubInfo[0].ID -ne $hubId -or (ConvertTo-HqlSiteUrl $hubInfo[0].SiteUrl) -ne $hub) { throw 'Tenant hub discovery disagrees with the verified hub identity.' }
            $runStage='DiscoverHubSites'
            Write-HqlJournal $journal 'StageStarted' @{Stage=$runStage;Url=$runUrl}
            $candidates=@(Get-PnPHubSiteChild -Identity $hub -Connection $admin -ErrorAction Stop | ForEach-Object {
                $value=if ($_ -is [string]) { $_ } else { Get-HqlProperty $_ 'SiteUrl' (Get-HqlProperty $_ 'Url' '') }
                ConvertTo-HqlSiteUrl ([string]$value) $tenantHost
            })
        }
        $runStage='SelectTargetSites';$runUrl=$hub
        $targets=@(@($candidates; if ($IncludeHubSite) {$hub}) | Sort-Object -Unique | Where-Object { $_ -notin $excluded -and ($_ -ne $hub -or $IncludeHubSite) })
        if (-not $targets.Count) { throw 'No target sites remain. The hub homepage is opt-in with IncludeHubSite.' }
        $targets | ForEach-Object { [pscustomobject]@{SiteUrl=$_;IsHub=($_ -eq $hub)} } | Export-Csv -LiteralPath (Join-Path $runPath 'Sites.csv') -NoTypeInformation -Encoding utf8 -WhatIf:$false
        $runStage='ConnectReferenceSite';$runUrl=$reference
        Write-HqlJournal $journal 'StageStarted' @{Stage=$runStage;Url=$runUrl}
        $referenceConnection=Open-HqlConnection -Url $reference @auth;$connections.Add($referenceConnection)
        $runStage='ValidateReferenceMembership'
        Write-HqlJournal $journal 'StageStarted' @{Stage=$runStage;Url=$runUrl}
        Assert-HqlMembership $referenceConnection $reference $hub $hubId
        $runStage='ReadReferenceHomepage'
        Write-HqlJournal $journal 'StageStarted' @{Stage=$runStage;Url=$runUrl}
        $referenceLanding=Get-HqlLanding $referenceConnection $reference -DiagnosticDirectory $runPath
        $runStage='ResolveReferenceComponent'
        Write-HqlJournal $journal 'StageStarted' @{Stage=$runStage;Url=$runUrl}
        $definition=Get-HqlComponentDefinition $referenceLanding $WebPartTitle $WebPartPropertiesPath $runPath
        Write-HqlJournal $journal 'ComponentResolved' @{Id=$definition.Id;Reference=$referenceLanding.FileRef;ConfigurationReady=$definition.ConfigurationReady}
        $number=0
        foreach ($target in $targets) {
            $runStage='ProcessTargetSite';$runUrl=$target
            $number++;Write-Host "[$number/$($targets.Count)] $target"
            $connection=$null;$stage='Inspect';$writeAttempted=$false
            $row=[pscustomobject][ordered]@{SiteUrl=$target;PageUrl='';Account='';Mode=$Mode;Status='Blocked';Action='';WasPublished=$null;ExistingDraftWillBePublished=$false;BeforeVersion='';AfterVersion='';ComponentId=$definition.Id;ButtonInstanceId='';BackupPath='';Verified=$false;Message=''}
            try {
                $connection=Open-HqlConnection -Url $target @auth
                Assert-HqlMembership $connection $target $hub $hubId
                $before=Get-HqlLanding $connection $target -DiagnosticDirectory $runPath
                $row.PageUrl='https://'+$tenantHost+$before.FileRef
                $row.Account=[string]$before.Web.CurrentUser.LoginName
                $row.BeforeVersion=$before.State.Version
                $row.WasPublished=($before.State.MajorVersion -gt 0)
                $assessment=Get-HqlAssessment $before $definition $connection
                $row.Action=$assessment.Action
                $row.ExistingDraftWillBePublished=$assessment.ExistingDraft -and $assessment.Action -ne 'None'
                if ($assessment.Action -eq 'None') { $row.Status='AlreadyPresent';$row.Message='One button is already at the top of the vertical section; no save or publication.' }
                elseif ($Mode -eq 'DryRun') { $row.Status='Would'+$assessment.Action;$row.Message=if ($assessment.WasPublished) {'Would save and republish.'} else {'Would save as an unpublished draft.'} }
                elseif (-not $PSCmdlet.ShouldProcess($row.PageUrl, "$($assessment.Action) homepage quick-link button; " + $(if ($assessment.WasPublished) {'save and republish'} else {'save draft only'}))) { $row.Status='Declined' }
                else {
                    $stage='Revalidate'
                    Assert-HqlMembership $connection $target $hub $hubId
                    $current=Get-HqlLanding $connection $target -DiagnosticDirectory $runPath
                    Assert-HqlUnchanged $before $current
                    $assessment=Get-HqlAssessment $current $definition $connection
                    $before=$current
                    $controls=@(Get-HqlControlInventory $before.Page)
                    $backupPath=Join-Path $runPath ('Before-'+[guid]::NewGuid().ToString('N')+'.json')
                    $backup=[ordered]@{SiteUrl=$target;PageName=$before.PageName;FileRef=$before.FileRef;WelcomePage=$before.WelcomePage;ListId=[string]$before.List.Id;ItemId=$before.Snapshot.Id;FileState=$before.State;Controls=$controls;Fields=@{}}
                    foreach ($key in @('UniqueId','FileRef','Title','ContentTypeId','PromotedState','CanvasContent1','LayoutWebpartsContent','_UIVersionString','Modified')) { $backup.Fields[$key]=[string]$before.Snapshot.FieldValues[$key] }
                    Write-HqlJson $backupPath $backup;$row.BackupPath=$backupPath
                    Write-HqlJournal $journal 'BackupWritten' @{SiteUrl=$target;Path=$backupPath;Action=$assessment.Action;WasPublished=$assessment.WasPublished}
                    $row.ButtonInstanceId=Set-HqlButtonInMemory $before $assessment $definition
                    # One more fresh server comparison after the local edit and backup, before Save.
                    $guard=Get-HqlLanding $connection $target -DiagnosticDirectory $runPath
                    Assert-HqlUnchanged $before $guard
                    $null=Get-HqlAssessment $guard $definition $connection
                    $stage='SaveAttempted'
                    Write-HqlJournal $journal $stage @{SiteUrl=$target;ButtonId=$row.ButtonInstanceId}
                    $writeAttempted=$true
                    $null=$before.Page.Save()
                    Write-HqlJournal $journal 'SaveReturned' @{SiteUrl=$target}
                    if ($assessment.WasPublished) {
                        # Verify persisted content before explicitly republishing.
                        $stage='VerifySavedContent'
                        $saved=Wait-HqlVerification $connection $target $before $controls $row.ButtonInstanceId $definition $assessment $journal -SavedContent
                        if (-not $saved.Verified) { throw $saved.Message }
                        Assert-HqlMembership $connection $target $hub $hubId
                        $publishGuard=Get-HqlLanding $connection $target -DiagnosticDirectory $runPath
                        Assert-HqlUnchanged $saved.Landing $publishGuard
                        if ($publishGuard.State.Locked -or $publishGuard.State.CheckOutType -ne 'None' -or $null -ne $publishGuard.Page.ScheduledPublishDate -or $publishGuard.List.EnableModeration -or $publishGuard.List.ForceCheckout) { throw 'Page or publishing workflow changed after save.' }
                        $stage='PublishAttempted'
                        Write-HqlJournal $journal $stage @{SiteUrl=$target;IncludesExistingDraft=$assessment.ExistingDraft}
                        $before.Page.Publish('Pulse homepage quick-link button added or moved to the top of the vertical section.')
                        Write-HqlJournal $journal 'PublishReturned' @{SiteUrl=$target}
                    }
                    $stage='Verification'
                    $verification=Wait-HqlVerification $connection $target $before $controls $row.ButtonInstanceId $definition $assessment $journal
                    $row.AfterVersion=$verification.Version
                    if (-not $verification.Verified) { throw $verification.Message }
                    $row.Verified=$true;$row.Status=if ($assessment.WasPublished) {'AppliedAndRepublished'} else {'AppliedAsDraft'}
                    $row.Message='Verified one button at top, existing content/order, and required publication state.'
                }
            } catch {
                $row.Status=if ($writeAttempted) {'NeedsReviewAfterWrite'} elseif ($stage -eq 'Inspect' -or $stage -eq 'Revalidate') {'Blocked'} else {'Failed'}
                $row.Message="$stage : $($_.Exception.Message)"
                Write-HqlJournal $journal 'SiteError' @{SiteUrl=$target;Status=$row.Status;Message=$row.Message;WriteAttempted=$writeAttempted}
            } finally {
                $rows.Add($row)
                $row | Export-Csv -LiteralPath (Join-Path $runPath 'Results.csv') -NoTypeInformation -Encoding utf8 -Append -WhatIf:$false
                Write-Host "  $($row.Status): $($row.Message)"
                Close-HqlConnection $connection
            }
        }
    } catch {
        $fatal=$_.Exception.Message
        $fatalStage=$runStage;$fatalUrl=$runUrl
        if ($runStage -in @('ConnectAdminSite','LookupRegisteredHub','DiscoverHubSites')) {
            $fatalHint='Automatic hub discovery requires access to the SharePoint tenant administration site. Check the signed-in account and its active SharePoint admin access. To inspect known associated sites without tenant discovery, use -SiteUrl or -SiteListPath; each target still has its hub membership checked. An explicit selection does not establish full-hub coverage.'
        }
        Write-HqlJournal $journal 'FatalError' @{
            Stage=$fatalStage;Url=$fatalUrl;Message=$fatal;Hint=$fatalHint
            ExceptionType=$_.Exception.GetType().FullName;FullyQualifiedErrorId=$_.FullyQualifiedErrorId
            Category=[string]$_.CategoryInfo;Command=[string]$_.InvocationInfo.MyCommand
            ScriptStackTrace=$_.ScriptStackTrace
        }
        Write-Warning "$fatalStage ($fatalUrl): $fatal"
        if ($fatalHint) { Write-Host $fatalHint }
    } finally {
        foreach ($connection in $connections) { Close-HqlConnection $connection }
    }
    $summary=[pscustomobject][ordered]@{
        Mode=$Mode;HubSiteUrl=$hub;HubId=[string]$hubId;Sites=$targets.Count;Processed=$rows.Count
        Planned=@($rows | Where-Object Status -In @('WouldAdd','WouldMoveToTop')).Count
        Applied=@($rows | Where-Object Verified -EQ $true).Count
        AlreadyPresent=@($rows | Where-Object Status -EQ 'AlreadyPresent').Count
        ExistingDraftsToRepublish=@($rows | Where-Object ExistingDraftWillBePublished -EQ $true).Count
        Blocked=@($rows | Where-Object Status -In @('Blocked','Declined')).Count
        Failed=@($rows | Where-Object Status -In @('Failed','NeedsReviewAfterWrite')).Count
        FatalError=$fatal;FatalStage=$fatalStage;FatalUrl=$fatalUrl;FatalHint=$fatalHint
        RunStatus=$(if ($fatal) {'Stopped'} elseif (@($rows | Where-Object Status -In @('Blocked','Declined','Failed','NeedsReviewAfterWrite')).Count) {'NeedsReview'} else {'Completed'})
        ReportDirectory=$runPath
    }
    Write-HqlJson (Join-Path $runPath 'Summary.json') $summary
    return $summary
}

function Read-HqlPilotResumeSource {
    param([string]$Directory)
    $site='https://example.sharepoint.com/sites/sample-e4263878'
    $directory=(Resolve-Path -LiteralPath $Directory -ErrorAction Stop).Path
    $summary=Get-Content -LiteralPath (Join-Path $directory 'Summary.json') -Raw | ConvertFrom-Json -AsHashtable -Depth 100 -ErrorAction Stop
    $rows=@(Import-Csv -LiteralPath (Join-Path $directory 'Results.csv') -ErrorAction Stop)
    $current=Get-Content -LiteralPath (Join-Path $directory 'CurrentPage.json') -Raw | ConvertFrom-Json -AsHashtable -Depth 100 -ErrorAction Stop
    $definition=Get-Content -LiteralPath (Join-Path $directory 'Component.json') -Raw | ConvertFrom-Json -AsHashtable -Depth 100 -ErrorAction Stop
    if ($summary.Mode -ne 'Apply' -or $rows.Count -ne 1 -or $rows[0].SiteUrl -ne $site -or $current.SiteUrl -ne $site -or
        $rows[0].Status -ne 'NeedsReviewAfterWrite' -or $rows[0].Action -ne 'Add' -or $rows[0].WasPublished -ne 'True' -or
        $rows[0].Message -notmatch '^VerifySavedContent\s*:' -or $rows[0].Message -notmatch 'LayoutWebpartsContent') {
        throw 'This resume command is limited to the saved, previously published PulseTestSiteCreation09-FH pilot that stopped on header verification.'
    }
    $backups=@(Get-ChildItem -LiteralPath $directory -File -Filter 'Before-*.json')
    if ($backups.Count -ne 1) {throw 'Expected one original Before backup in the diagnostic folder.'}
    $before=Get-Content -LiteralPath $backups[0].FullName -Raw | ConvertFrom-Json -AsHashtable -Depth 100 -ErrorAction Stop
    if ($before.SiteUrl -ne $site -or $before.FileRef -ne $current.FileRef -or [guid]$before.ListId -ne [guid]$current.ListId -or
        [int]$before.ItemId -ne [int]$current.ItemId -or [int]$before.FileState.MajorVersion -lt 1) {throw 'The original backup and captured current page have different identities.'}
    $buttonId=[guid]$rows[0].ButtonInstanceId
    if ($buttonId -eq [guid]::Empty -or $rows[0].ComponentId -ne 'b2e8c4a1-3f5d-4e7b-9c2a-1d8f6e3b4c5a' -or $definition.Id -ne $rows[0].ComponentId) {throw 'Saved button identity does not match the reviewed pilot component.'}
    $events=@(Get-Content -LiteralPath (Join-Path $directory 'Journal.jsonl') | ForEach-Object {$_ | ConvertFrom-Json -AsHashtable -Depth 50 -ErrorAction Stop})
    if (@($events | Where-Object Event -EQ 'SaveReturned').Count -ne 1 -or @($events | Where-Object Event -In @('PublishAttempted','PublishReturned')).Count) {
        throw 'Expected one completed Save and no previous Publish attempt in the original pilot journal.'
    }
    $fields=@{}
    foreach ($name in $script:HqlPageFields) {
        if ($before.Fields.ContainsKey($name)) {$fields[$name]=$before.Fields[$name]}
        elseif ($name -eq 'ID') {$fields[$name]=[int]$before.ItemId}
        elseif ($name -eq 'CheckoutUser' -and $before.FileState.CheckOutType -eq 'None') {$fields[$name]=$null}
        else {throw "Original backup is missing required field '$name'."}
    }
    $baseline=[pscustomobject]@{FileRef=$before.FileRef;WelcomePage=$before.WelcomePage;State=[pscustomobject]$before.FileState;Snapshot=(Get-HqlPageSnapshot ([pscustomobject]@{FieldValues=$fields;Id=$before.ItemId}))}
    $captured=Get-HqlPageSnapshot ([pscustomobject]@{Id=$current.ItemId;FieldValues=$current.Fields})
    $signatureText=$site+'|'+$buttonId.ToString('D')+'|'+(Get-HqlPageFingerprint $baseline.Snapshot)+'|'+(Get-HqlPageFingerprint $captured)
    $signature=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($signatureText)))
    [pscustomobject]@{Directory=$directory;SiteUrl=$site;HubUrl=[string]$summary.HubSiteUrl;HubId=[guid]$summary.HubId;Before=$baseline;Controls=@($before.Controls | ForEach-Object {[pscustomobject]$_});Captured=$captured;Definition=[pscustomobject]$definition;ButtonId=$buttonId.ToString('D');Signature=$signature}
}

function Invoke-PulsePilotResume {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='Medium')]
    param(
        [string]$DiagnosticDirectory=(Join-Path $PSScriptRoot 'PilotDiagnostics-20261105-220600Z-07f9c8c3'),
        [ValidateSet('DryRun','Publish')][string]$Mode='DryRun',[switch]$DryRun,
        [guid]$ClientId='ec318d33-5d9e-5cc5-931d-0962596087e7',[switch]$ForceAuthentication,
        [string]$ReportDirectory=(Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'PulseLandingQuickLinks\ResumeReports')
    )
    $ErrorActionPreference='Stop'
    if ($DryRun -or $WhatIfPreference) {$Mode='DryRun'}
    $source=Read-HqlPilotResumeSource $DiagnosticDirectory
    $root=[IO.Path]::GetFullPath($ReportDirectory)
    $run=Join-Path $root ([datetime]::UtcNow.ToString('yyyyMMdd-HHmmss')+'Z-'+$Mode+'-'+[guid]::NewGuid().ToString('N').Substring(0,8))
    $null=[IO.Directory]::CreateDirectory($run)
    $journal=Join-Path $run 'Journal.jsonl'
    $receiptPath=Join-Path $root ('Publication-'+$source.Signature+'.json')
    $row=[pscustomobject][ordered]@{Mode=$Mode;Status='Blocked';SiteUrl=$source.SiteUrl;ButtonInstanceId=$source.ButtonId;BeforeVersion=$source.Before.State.Version;CurrentVersion='';AfterVersion='';Verified=$false;PublishCallsAttempted=0;Message='';ReportDirectory=$run}
    $connection=$null;$attempted=$false
    Write-Host "Pilot resume mode: $Mode. Reports: $run"
    try {
        if ([IO.File]::Exists($receiptPath)) {
            $receipt=Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json -AsHashtable -Depth 30 -ErrorAction Stop
            if ($receipt.Signature -ne $source.Signature -or $receipt.SiteUrl -ne $source.SiteUrl) {throw 'Publication receipt identity is inconsistent.'}
            if ($receipt.State -eq 'Completed') {
                $row.Status='AlreadyCompleted';$row.AfterVersion=[string]$receipt.Version
                $row.Message='A verified publication receipt already exists. No new SharePoint operation was performed; use the ordinary DryRun command for a fresh page inspection.'
            } else {
                $row.Status='NeedsReviewAfterWrite'
                throw 'A previous resume publication was attempted without a completed verification receipt. Inspect its journal and live page before another publication.'
            }
        } else {
            $connection=Open-HqlConnection -Url $source.SiteUrl -ClientId $ClientId -Authentication Interactive -ForceAuthentication:$ForceAuthentication
            Assert-HqlMembership $connection $source.SiteUrl $source.HubUrl $source.HubId
            $current=Get-HqlLanding $connection $source.SiteUrl -DiagnosticDirectory $run
            $row.CurrentVersion=$current.State.Version
            if ((Get-HqlPageFingerprint $current.Snapshot) -ne (Get-HqlPageFingerprint $source.Captured)) {
                throw 'The pilot changed after the diagnostic capture. Collect fresh diagnostics before resuming; no publication was attempted.'
            }
            $assessment=Get-HqlAssessment $current $source.Definition $connection
            if ($assessment.Action -ne 'None' -or -not $assessment.WasPublished -or [string]$assessment.Button.InstanceId -ne $source.ButtonId) {throw 'The recorded saved button is not the one already at the top of the vertical section.'}
            $expectedProperties=$source.Definition.PropertiesJson
            if (-not (Test-HqlJsonEqual $assessment.Button.PropertiesJson $expectedProperties)) {throw 'Saved button properties differ from the original reviewed configuration.'}
            $verification=Wait-HqlVerification $connection $source.SiteUrl $source.Before $source.Controls $source.ButtonId $source.Definition ([pscustomobject]@{Action='Add';WasPublished=$true}) $journal -SavedContent
            if (-not $verification.Verified) {throw $verification.Message}
            Assert-HqlUnchanged $current $verification.Landing
            Write-HqlJson (Join-Path $run 'BeforePublication.json') ([ordered]@{SiteUrl=$source.SiteUrl;FileState=$current.State;Fields=$current.Snapshot.FieldValues;Controls=@(Get-HqlControlInventory $current.Page);SourceSignature=$source.Signature})
            if ($Mode -eq 'DryRun') {
                $row.Status='ReadyToPublish'
                $row.Message='Recorded button, all original controls, permitted empty-header normalization, unchanged captured page and publication prerequisites verified. Would publish this saved page once; would not save, add or move a control.'
            } elseif (-not $PSCmdlet.ShouldProcess($source.SiteUrl,'Publish the existing saved pilot once, with no Save or new button')) {
                $row.Status='Declined';$row.Message='Publication was declined.'
            } else {
                Assert-HqlMembership $connection $source.SiteUrl $source.HubUrl $source.HubId
                $guard=Get-HqlLanding $connection $source.SiteUrl -DiagnosticDirectory $run
                Assert-HqlUnchanged $verification.Landing $guard
                $guardAssessment=Get-HqlAssessment $guard $source.Definition $connection
                if ($guardAssessment.Action -ne 'None' -or [string]$guardAssessment.Button.InstanceId -ne $source.ButtonId) {throw 'Saved button identity changed before publication.'}
                # CreateNew makes the attempt claim exclusive even if two
                # recovery processes passed the earlier receipt check together.
                $receiptBytes=[Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject ([ordered]@{Signature=$source.Signature;SiteUrl=$source.SiteUrl;State='Attempted';Journal=$journal;Utc=[datetime]::UtcNow.ToString('o')}) -Depth 30))
                $receiptStream=[IO.File]::Open($receiptPath,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
                try {$receiptStream.Write($receiptBytes,0,$receiptBytes.Length)} finally {$receiptStream.Dispose()}
                Write-HqlJournal $journal 'PublishAttempted' @{SiteUrl=$source.SiteUrl;ButtonId=$source.ButtonId;SourceSignature=$source.Signature}
                $attempted=$true;$row.PublishCallsAttempted=1
                # Deliberately no Save, restore, AddControl or Move in this command.
                $guard.Page.Publish('Complete verified Pulse homepage quick-link pilot publication.')
                Write-HqlJournal $journal 'PublishReturned' @{SiteUrl=$source.SiteUrl}
                $after=Wait-HqlVerification $connection $source.SiteUrl $source.Before $source.Controls $source.ButtonId $source.Definition ([pscustomobject]@{Action='Add';WasPublished=$true}) $journal
                $row.AfterVersion=$after.Version
                if (-not $after.Verified) {throw $after.Message}
                Write-HqlJson $receiptPath ([ordered]@{Signature=$source.Signature;SiteUrl=$source.SiteUrl;State='Completed';Version=$after.Version;Journal=$journal;Utc=[datetime]::UtcNow.ToString('o')})
                $row.Status='PublishedAndVerified';$row.Verified=$true
                $row.Message='Existing saved pilot explicitly published once and verified. No page Save or button addition was performed.'
            }
        }
    } catch {
        if ($attempted -or $row.Status -eq 'NeedsReviewAfterWrite') {$row.Status='NeedsReviewAfterWrite'} else {$row.Status='Blocked'}
        $row.Message=$_.Exception.Message
        Write-HqlJournal $journal 'ResumeError' @{Status=$row.Status;Message=$row.Message;PublicationAttempted=$attempted}
    } finally {Close-HqlConnection $connection}
    Write-HqlJson (Join-Path $run 'Summary.json') $row
    $row | Export-Csv -LiteralPath (Join-Path $run 'Results.csv') -NoTypeInformation -Encoding utf8 -WhatIf:$false
    return $row
}

Export-ModuleMember -Function Invoke-PulseLandingQuickLinks,Invoke-PulsePilotResume


