#Requires -Version 7.4

<#
Completes the existing production catalogue's columns and list settings.
It does not modify list entries, role assignments, or the personal JSON list.
Run with your approved production PnP application/client ID.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [guid]$ClientId,

    [string]$Tenant
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

if ($ClientId -eq [guid]::Empty) {
    throw 'Enter the approved production application/client ID.'
}

Import-Module PnP.PowerShell -ErrorAction Stop

$siteUrl = 'https://example.sharepoint.com/sites/sample-6a32ecd0'
$listPath = '/sites/pulse-FH/Lists/PulseHomepageQuickLinksCatalogue'
$listTitle = 'Pulse homepage quick links catalogue'

Write-Host "Target: $siteUrl" -ForegroundColor Cyan
Write-Host "Catalogue: $listPath" -ForegroundColor Cyan

$connectArguments = @{
    Url = $siteUrl
    ClientId = $ClientId.ToString()
    Interactive = $true
    ValidateConnection = $true
    ReturnConnection = $true
}
if (-not [string]::IsNullOrWhiteSpace($Tenant)) {
    $connectArguments.Tenant = $Tenant
}
$connection = Connect-PnPOnline @connectArguments

# Check the connection and exact list destination before making changes.
$web = Get-PnPWeb -Includes Url -Connection $connection
if ($web.Url.TrimEnd('/') -ine $siteUrl) {
    throw "Unexpected connection: $($web.Url). Expected $siteUrl."
}
$catalogue = Get-PnPList -Identity $listPath -Includes RootFolder -Connection $connection
if ($null -eq $catalogue) {
    throw 'The production catalogue must already exist. No list was created.'
}
if (
    [int]$catalogue.BaseTemplate -ne 100 -or
    $catalogue.RootFolder.ServerRelativeUrl.TrimEnd('/') -ine $listPath -or
    $catalogue.Title -cne $listTitle
) {
    throw 'The catalogue name, address, or list type does not match the application configuration.'
}

# Keep internal names, display names, and defaults aligned with the setup script.
$columns = @(
    @{ Name = 'URL'; Title = 'URL'; Type = 'Text'; Values = @{} }
    @{ Name = 'Description'; Title = 'Short Description'; Type = 'Note'; Values = @{
        RichText = $false; AppendOnly = $false; NumberOfLines = 6
    } }
    @{ Name = 'SupportPageUrl'; Title = 'Support Page Url'; Type = 'Text'; Values = @{} }
    @{ Name = 'Category'; Title = 'Category'; Type = 'Choice'; Values = @{
        Choices = [string[]]@('Clinical', 'Non-Clinical', 'Others')
        FillInChoice = $false; DefaultValue = ''
    } }
    @{ Name = 'Enabled'; Title = 'Enabled'; Type = 'Boolean'; Values = @{ DefaultValue = '1' } }
    @{ Name = 'DisplayAsNew'; Title = 'DisplayAsNew'; Type = 'Boolean'; Values = @{ DefaultValue = '1' } }
    @{ Name = 'isMobileFriendly'; Title = 'isMobileFriendly'; Type = 'Boolean'; Values = @{ DefaultValue = '1' } }
    @{ Name = 'isInternal'; Title = 'isInternal'; Type = 'Boolean'; Values = @{ DefaultValue = '0' } }
    @{ Name = 'isStarter'; Title = 'isStarter'; Type = 'Boolean'; Values = @{ DefaultValue = '0' } }
)

$existingFields = @(Get-PnPField -List $catalogue.Id -Connection $connection)
$fieldsByName = @{}
foreach ($field in $existingFields) {
    $fieldsByName[$field.InternalName] = $field
}

# Validate all existing columns first; never replace a column with a different type.
foreach ($column in $columns) {
    if ($fieldsByName.ContainsKey($column.Name)) {
        if ($fieldsByName[$column.Name].TypeAsString -ne $column.Type) {
            throw "Column '$($column.Name)' has an unexpected type. Expected $($column.Type); found $($fieldsByName[$column.Name].TypeAsString)."
        }
    }
    else {
        $conflicts = @($existingFields | Where-Object {
            $_.Title -ieq $column.Title -or $_.Title -ieq $column.Name
        })
        if ($conflicts.Count -gt 0) {
            throw "A column named '$($column.Title)' already exists with a different internal name. Review it before rerunning."
        }
    }
}

foreach ($column in $columns) {
    if (-not $fieldsByName.ContainsKey($column.Name)) {
        Write-Host "Creating column: $($column.Name)" -ForegroundColor Cyan
        $addArguments = @{
            List = $catalogue.Id
            InternalName = $column.Name
            DisplayName = $column.Title
            Type = $column.Type
            AddToDefaultView = $true
            Connection = $connection
        }
        if ($column.Type -eq 'Choice') {
            $addArguments.Choices = $column.Values.Choices
        }
        Add-PnPField @addArguments | Out-Null
    }
    else {
        Write-Host "Using existing column: $($column.Name)"
    }

    $fieldValues = @{ Title = $column.Title; Required = $false }
    foreach ($entry in $column.Values.GetEnumerator()) {
        $fieldValues[$entry.Key] = $entry.Value
    }
    Set-PnPField -List $catalogue.Id -Identity $column.Name -Values $fieldValues -Connection $connection | Out-Null
}

# The shared catalogue is readable by all readers; role assignments still control editing.
Set-PnPList -Identity $catalogue.Id -ReadSecurity AllUsersReadAccess -WriteSecurity WriteAllItems -NoCrawl -Connection $connection | Out-Null

Write-Host 'Reading back catalogue configuration...' -ForegroundColor Cyan
$verifiedFields = @(Get-PnPField -List $catalogue.Id -Includes DefaultValue -Connection $connection)
foreach ($column in $columns) {
    $matches = @($verifiedFields | Where-Object { $_.InternalName -ceq $column.Name })
    if ($matches.Count -ne 1) {
        throw "Verification failed: column '$($column.Name)' is missing or ambiguous."
    }
    $verifiedField = $matches[0]
    if ($verifiedField.TypeAsString -ne $column.Type -or $verifiedField.Title -cne $column.Title) {
        throw "Verification failed: column '$($column.Name)' does not match its expected name/type."
    }
    if ($column.Type -eq 'Boolean' -and [string]$verifiedField.DefaultValue -ne $column.Values.DefaultValue) {
        throw "Verification failed: the default for '$($column.Name)' was not applied."
    }
}
$verifiedList = Get-PnPList -Identity $catalogue.Id -Includes ReadSecurity,WriteSecurity,NoCrawl -Connection $connection
if ([int]$verifiedList.ReadSecurity -ne 1 -or [int]$verifiedList.WriteSecurity -ne 1 -or -not $verifiedList.NoCrawl) {
    throw 'Verification failed: catalogue read/edit/search settings do not match.'
}

$verifiedFields |
    Where-Object { $_.InternalName -in $columns.Name } |
    Select-Object InternalName, Title, TypeAsString, DefaultValue |
    Format-Table -AutoSize | Out-Host

Write-Host 'Catalogue columns and settings verified.' -ForegroundColor Green
Write-Host 'Next: populate approved production catalogue entries and starter flags.'
