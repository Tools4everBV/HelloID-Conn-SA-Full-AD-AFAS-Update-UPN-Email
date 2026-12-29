# Set TLS to accept TLS, TLS 1.1 and TLS 1.2
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls -bor [Net.SecurityProtocolType]::Tls11 -bor [Net.SecurityProtocolType]::Tls12

#HelloID variables
#Note: when running this script inside HelloID; portalUrl and API credentials are provided automatically (generate and save API credentials first in your admin panel!)
$portalUrl = "https://CUSTOMER.helloid.com"
$apiKey = "API_KEY"
$apiSecret = "API_SECRET"
$delegatedFormAccessGroupNames = @("") #Only unique names are supported. Groups must exist!
$delegatedFormCategories = @("Active Directory","User Management") #Only unique names are supported. Categories will be created if not exists
$script:debugLogging = $false #Default value: $false. If $true, the HelloID resource GUIDs will be shown in the logging
$script:duplicateForm = $false #Default value: $false. If $true, the HelloID resource names will be changed to import a duplicate Form
$script:duplicateFormSuffix = "_tmp" #the suffix will be added to all HelloID resource names to generate a duplicate form with different resource names

#The following HelloID Global variables are used by this form. No existing HelloID global variables will be overriden only new ones are created.
#NOTE: You can also update the HelloID Global variable values afterwards in the HelloID Admin Portal: https://<CUSTOMER>.helloid.com/admin/variablelibrary
$globalHelloIDVariables = [System.Collections.Generic.List[object]]@();

#Global variable #1 >> AFASClientSecret
$tmpName = @'
AFASClientSecret
'@ 
$tmpValue = "" 
$globalHelloIDVariables.Add([PSCustomObject]@{name = $tmpName; value = $tmpValue; secret = "True"});

#Global variable #2 >> AFASClientId
$tmpName = @'
AFASClientId
'@ 
$tmpValue = "" 
$globalHelloIDVariables.Add([PSCustomObject]@{name = $tmpName; value = $tmpValue; secret = "True"});

#Global variable #3 >> AFASBaseUrl
$tmpName = @'
AFASBaseUrl
'@ 
$tmpValue = "" 
$globalHelloIDVariables.Add([PSCustomObject]@{name = $tmpName; value = $tmpValue; secret = "True"});

#Global variable #4 >> AdUsersSearchOu
$tmpName = @'
AdUsersSearchOu
'@ 
$tmpValue = "" 
$globalHelloIDVariables.Add([PSCustomObject]@{name = $tmpName; value = $tmpValue; secret = "True"});


#make sure write-information logging is visual
$InformationPreference = "continue"

# Check for prefilled API Authorization header
if (-not [string]::IsNullOrEmpty($portalApiBasic)) {
    $script:headers = @{"authorization" = $portalApiBasic}
    Write-Information "Using prefilled API credentials"
} else {
    # Create authorization headers with HelloID API key
    $pair = "$apiKey" + ":" + "$apiSecret"
    $bytes = [System.Text.Encoding]::ASCII.GetBytes($pair)
    $base64 = [System.Convert]::ToBase64String($bytes)
    $key = "Basic $base64"
    $script:headers = @{"authorization" = $Key}
    Write-Information "Using manual API credentials"
}

# Check for prefilled PortalBaseURL
if (-not [string]::IsNullOrEmpty($portalBaseUrl)) {
    $script:PortalBaseUrl = $portalBaseUrl
    Write-Information "Using prefilled PortalURL: $script:PortalBaseUrl"
} else {
    $script:PortalBaseUrl = $portalUrl
    Write-Information "Using manual PortalURL: $script:PortalBaseUrl"
}

# Define specific endpoint URI
$script:PortalBaseUrl = $script:PortalBaseUrl.trim("/") + "/"  

# Make sure to reveive an empty array using PowerShell Core
function ConvertFrom-Json-WithEmptyArray([string]$jsonString) {
    # Running in PowerShell Core?
    if($IsCoreCLR -eq $true){
        $r = [Object[]]($jsonString | ConvertFrom-Json -NoEnumerate)
        return ,$r  # Force return value to be an array using a comma
    } else {
        $r = [Object[]]($jsonString | ConvertFrom-Json)
        return ,$r  # Force return value to be an array using a comma
    }
}

function Invoke-HelloIDGlobalVariable {
    param(
        [parameter(Mandatory)][String]$Name,
        [parameter(Mandatory)][String][AllowEmptyString()]$Value,
        [parameter(Mandatory)][String]$Secret
    )

    $Name = $Name + $(if ($script:duplicateForm -eq $true) { $script:duplicateFormSuffix })

    try {
        $uri = ($script:PortalBaseUrl + "api/v1/automation/variables/named/$Name")
        $response = Invoke-RestMethod -Method Get -Uri $uri -Headers $script:headers -ContentType "application/json" -Verbose:$false

        if ([string]::IsNullOrEmpty($response.automationVariableGuid)) {
            #Create Variable
            $body = @{
                name     = $Name;
                value    = $Value;
                secret   = $Secret;
                ItemType = 0;
            }    
            $body = ConvertTo-Json -InputObject $body -Depth 100

            $uri = ($script:PortalBaseUrl + "api/v1/automation/variable")
            $response = Invoke-RestMethod -Method Post -Uri $uri -Headers $script:headers -ContentType "application/json" -Verbose:$false -Body $body
            $variableGuid = $response.automationVariableGuid

            Write-Information "Variable '$Name' created$(if ($script:debugLogging -eq $true) { ": " + $variableGuid })"
        } else {
            $variableGuid = $response.automationVariableGuid
            Write-Warning "Variable '$Name' already exists$(if ($script:debugLogging -eq $true) { ": " + $variableGuid })"
        }
    } catch {
        Write-Error "Variable '$Name', message: $_"
    }
}

function Invoke-HelloIDAutomationTask {
    param(
        [parameter(Mandatory)][String]$TaskName,
        [parameter(Mandatory)][String]$UseTemplate,
        [parameter(Mandatory)][String]$AutomationContainer,
        [parameter(Mandatory)][String][AllowEmptyString()]$Variables,
        [parameter(Mandatory)][String]$PowershellScript,
        [parameter()][String][AllowEmptyString()]$ObjectGuid,
        [parameter()][String][AllowEmptyString()]$ForceCreateTask,
        [parameter(Mandatory)][Ref]$returnObject
    )

    $TaskName = $TaskName + $(if ($script:duplicateForm -eq $true) { $script:duplicateFormSuffix })

    try {
        $uri = ($script:PortalBaseUrl +"api/v1/automationtasks?search=$TaskName&container=$AutomationContainer")
        $responseRaw = (Invoke-RestMethod -Method Get -Uri $uri -Headers $script:headers -ContentType "application/json" -Verbose:$false) 
        $response = $responseRaw | Where-Object -filter {$_.name -eq $TaskName}

        if([string]::IsNullOrEmpty($response.automationTaskGuid) -or $ForceCreateTask -eq $true) {
            #Create Task

            $body = @{
                name                = $TaskName;
                useTemplate         = $UseTemplate;
                powerShellScript    = $PowershellScript;
                automationContainer = $AutomationContainer;
                objectGuid          = $ObjectGuid;
                variables           = (ConvertFrom-Json-WithEmptyArray($Variables));
            }
            $body = ConvertTo-Json -InputObject $body -Depth 100

            $uri = ($script:PortalBaseUrl +"api/v1/automationtasks/powershell")
            $response = Invoke-RestMethod -Method Post -Uri $uri -Headers $script:headers -ContentType "application/json" -Verbose:$false -Body $body
            $taskGuid = $response.automationTaskGuid

            Write-Information "Powershell task '$TaskName' created$(if ($script:debugLogging -eq $true) { ": " + $taskGuid })"
        } else {
            #Get TaskGUID
            $taskGuid = $response.automationTaskGuid
            Write-Warning "Powershell task '$TaskName' already exists$(if ($script:debugLogging -eq $true) { ": " + $taskGuid })"
        }
    } catch {
        Write-Error "Powershell task '$TaskName', message: $_"
    }

    $returnObject.Value = $taskGuid
}

function Invoke-HelloIDDatasource {
    param(
        [parameter(Mandatory)][String]$DatasourceName,
        [parameter(Mandatory)][String]$DatasourceType,
        [parameter(Mandatory)][String][AllowEmptyString()]$DatasourceModel,
        [parameter()][String][AllowEmptyString()]$DatasourceStaticValue,
        [parameter()][String][AllowEmptyString()]$DatasourcePsScript,        
        [parameter()][String][AllowEmptyString()]$DatasourceInput,
        [parameter()][String][AllowEmptyString()]$AutomationTaskGuid,
        [parameter()][String][AllowEmptyString()]$DatasourceRunInCloud,
        [parameter(Mandatory)][Ref]$returnObject
    )

    $DatasourceName = $DatasourceName + $(if ($script:duplicateForm -eq $true) { $script:duplicateFormSuffix })

    $datasourceTypeName = switch($DatasourceType) { 
        "1" { "Native data source"; break} 
        "2" { "Static data source"; break} 
        "3" { "Task data source"; break} 
        "4" { "Powershell data source"; break}
    }

    try {
        $uri = ($script:PortalBaseUrl +"api/v1/datasource/named/$DatasourceName")
        $response = Invoke-RestMethod -Method Get -Uri $uri -Headers $script:headers -ContentType "application/json" -Verbose:$false
    
        if([string]::IsNullOrEmpty($response.dataSourceGUID)) {
            #Create DataSource
            $body = @{
                name               = $DatasourceName;
                type               = $DatasourceType;
                model              = (ConvertFrom-Json-WithEmptyArray($DatasourceModel));
                automationTaskGUID = $AutomationTaskGuid;
                value              = (ConvertFrom-Json-WithEmptyArray($DatasourceStaticValue));
                script             = $DatasourcePsScript;
                input              = (ConvertFrom-Json-WithEmptyArray($DatasourceInput));
                runInCloud         = $DatasourceRunInCloud;
            }
            $body = ConvertTo-Json -InputObject $body -Depth 100
    
            $uri = ($script:PortalBaseUrl +"api/v1/datasource")
            $response = Invoke-RestMethod -Method Post -Uri $uri -Headers $script:headers -ContentType "application/json" -Verbose:$false -Body $body
            
            $datasourceGuid = $response.dataSourceGUID
            Write-Information "$datasourceTypeName '$DatasourceName' created$(if ($script:debugLogging -eq $true) { ": " + $datasourceGuid })"
        } else {
            #Get DatasourceGUID
            $datasourceGuid = $response.dataSourceGUID
            Write-Warning "$datasourceTypeName '$DatasourceName' already exists$(if ($script:debugLogging -eq $true) { ": " + $datasourceGuid })"
        }
    } catch {
        Write-Error "$datasourceTypeName '$DatasourceName', message: $_"
    }

    $returnObject.Value = $datasourceGuid
}

function Invoke-HelloIDDynamicForm {
    param(
        [parameter(Mandatory)][String]$FormName,
        [parameter(Mandatory)][String]$FormSchema,
        [parameter(Mandatory)][Ref]$returnObject
    )

    $FormName = $FormName + $(if ($script:duplicateForm -eq $true) { $script:duplicateFormSuffix })

    try {
        try {
            $uri = ($script:PortalBaseUrl +"api/v1/forms/$FormName")
            $response = Invoke-RestMethod -Method Get -Uri $uri -Headers $script:headers -ContentType "application/json" -Verbose:$false
        } catch {
            $response = $null
        }

        if(([string]::IsNullOrEmpty($response.dynamicFormGUID)) -or ($response.isUpdated -eq $true)) {
            #Create Dynamic form
            $body = @{
                Name       = $FormName;
                FormSchema = (ConvertFrom-Json-WithEmptyArray($FormSchema));
            }
            $body = ConvertTo-Json -InputObject $body -Depth 100

            $uri = ($script:PortalBaseUrl +"api/v1/forms")
            $response = Invoke-RestMethod -Method Post -Uri $uri -Headers $script:headers -ContentType "application/json" -Verbose:$false -Body $body

            $formGuid = $response.dynamicFormGUID
            Write-Information "Dynamic form '$formName' created$(if ($script:debugLogging -eq $true) { ": " + $formGuid })"
        } else {
            $formGuid = $response.dynamicFormGUID
            Write-Warning "Dynamic form '$FormName' already exists$(if ($script:debugLogging -eq $true) { ": " + $formGuid })"
        }
    } catch {
        Write-Error "Dynamic form '$FormName', message: $_"
    }

    $returnObject.Value = $formGuid
}


function Invoke-HelloIDDelegatedForm {
    param(
        [parameter(Mandatory)][String]$DelegatedFormName,
        [parameter(Mandatory)][String]$DynamicFormGuid,
        [parameter()][Array][AllowEmptyString()]$AccessGroups,
        [parameter()][String][AllowEmptyString()]$Categories,
        [parameter(Mandatory)][String]$UseFaIcon,
        [parameter()][String][AllowEmptyString()]$FaIcon,
        [parameter()][String][AllowEmptyString()]$task,
        [parameter(Mandatory)][Ref]$returnObject
    )
    $delegatedFormCreated = $false
    $DelegatedFormName = $DelegatedFormName + $(if ($script:duplicateForm -eq $true) { $script:duplicateFormSuffix })

    try {
        try {
            $uri = ($script:PortalBaseUrl +"api/v1/delegatedforms/$DelegatedFormName")
            $response = Invoke-RestMethod -Method Get -Uri $uri -Headers $script:headers -ContentType "application/json" -Verbose:$false
        } catch {
            $response = $null
        }

        if([string]::IsNullOrEmpty($response.delegatedFormGUID)) {
            #Create DelegatedForm
            $body = @{
                name            = $DelegatedFormName;
                dynamicFormGUID = $DynamicFormGuid;
                isEnabled       = "True";
                useFaIcon       = $UseFaIcon;
                faIcon          = $FaIcon;
                task            = ConvertFrom-Json -inputObject $task;
            }
            if(-not[String]::IsNullOrEmpty($AccessGroups)) { 
                $body += @{
                    accessGroups    = (ConvertFrom-Json-WithEmptyArray($AccessGroups));
                }
            }
            $body = ConvertTo-Json -InputObject $body -Depth 100

            $uri = ($script:PortalBaseUrl +"api/v1/delegatedforms")
            $response = Invoke-RestMethod -Method Post -Uri $uri -Headers $script:headers -ContentType "application/json" -Verbose:$false -Body $body

            $delegatedFormGuid = $response.delegatedFormGUID
            Write-Information "Delegated form '$DelegatedFormName' created$(if ($script:debugLogging -eq $true) { ": " + $delegatedFormGuid })"
            $delegatedFormCreated = $true

            $bodyCategories = $Categories
            $uri = ($script:PortalBaseUrl +"api/v1/delegatedforms/$delegatedFormGuid/categories")
            $response = Invoke-RestMethod -Method Post -Uri $uri -Headers $script:headers -ContentType "application/json" -Verbose:$false -Body $bodyCategories
            Write-Information "Delegated form '$DelegatedFormName' updated with categories"
        } else {
            #Get delegatedFormGUID
            $delegatedFormGuid = $response.delegatedFormGUID
            Write-Warning "Delegated form '$DelegatedFormName' already exists$(if ($script:debugLogging -eq $true) { ": " + $delegatedFormGuid })"
        }
    } catch {
        Write-Error "Delegated form '$DelegatedFormName', message: $_"
    }

    $returnObject.value.guid = $delegatedFormGuid
    $returnObject.value.created = $delegatedFormCreated
}

<# Begin: HelloID Global Variables #>
foreach ($item in $globalHelloIDVariables) {
	Invoke-HelloIDGlobalVariable -Name $item.name -Value $item.value -Secret $item.secret 
}
<# End: HelloID Global Variables #>


<# Begin: HelloID Data sources #>
<# Begin: DataSource "ad-afas-account-update-upn-email | AD-Get-Active-Users-DisplayName-Mail-Name-UserprincipalName" #>
$tmpPsScript = @'
#######################################################################
# Template: HelloID SA Powershell data source
# Name:     ad-afas-account-update-upn-email | AD-Get-Active-Users-DisplayName-Mail-Name-UserprincipalName
# Date:     04-12-2026
#######################################################################

# For basic information about powershell data sources see:
# https://docs.helloid.com/en/service-automation/dynamic-forms/data-sources/powershell-data-sources/add,-edit,-or-remove-a-powershell-data-source.html#add-a-powershell-data-source

# Service automation variables:
# https://docs.helloid.com/en/service-automation/service-automation-variables/service-automation-variable-reference.html

#region init

$VerbosePreference = "SilentlyContinue"
$InformationPreference = "Continue"
$WarningPreference = "Continue"

# global variables (Automation --> Variable library):
$searchOUs = $AdUsersSearchOu

# variables configured in form:
$searchValue = $dataSource.searchUser

# Properties to select from Active Directory
$propertiesToSelect = @(
    "SamAccountName",
    "DisplayName",
    "UserPrincipalName",
    "mail",
    "ObjectGuid",
    "EmployeeID",
    "ProxyAddresses"
)

#endregion init

#region lookup
try {
    $actionMessage = "searching AD account(s) with the value entered [$searchValue]"

    if ([string]::IsNullOrEmpty($searchValue)) {
        return
    }

    if ($searchValue -eq "*") {
        $filter = "Name -like '*'"
    }
    else {
        $filter = "Name -like '*$searchValue*' -or DisplayName -like '*$searchValue*' -or userPrincipalName -like '*$searchValue*' -or mail -like '*$searchValue*'"
    }

    Write-Information "SearchQuery: $filter"
    Write-Information "SearchBase: $searchOUs"

    $ous = $searchOUs -split ';'
    $users = foreach ($item in $ous) {
        $getAdUsersSplatParams = @{
            Filter      = $filter
            Searchbase  = $item
            Properties  = $propertiesToSelect
            Verbose     = $false
            ErrorAction = "Stop"
        }
        Get-AdUser @getAdUsersSplatParams | Select-Object -Property $propertiesToSelect
    }

    $users = $users | Sort-Object -Property DisplayName
    Write-Information "Result count: $(@($users).Count)"

    # Send results to HelloID
    foreach ($user in $users) {
        Write-Output $user
    }
}
catch {
    $ex = $PSItem
    Write-Warning "Error at Line [$($ex.InvocationInfo.ScriptLineNumber)]: $($ex.InvocationInfo.Line). Error: $($ex.Exception.Message)"
    Write-Error "Error $($actionMessage). Error: $($ex.Exception.Message)"
}
#endregion lookup

'@ 
$tmpModel = @'
[{"key":"SamAccountName","type":0},{"key":"DisplayName","type":0},{"key":"UserPrincipalName","type":0},{"key":"mail","type":0},{"key":"ObjectGuid","type":0}]
'@ 
$tmpInput = @'
[{"description":null,"translateDescription":false,"inputFieldType":1,"key":"searchUser","type":0,"options":1}]
'@ 
$dataSourceGuid_0 = [PSCustomObject]@{} 
$dataSourceGuid_0_Name = @'
ad-afas-account-update-upn-email | AD-Get-Active-Users-DisplayName-Mail-Name-UserprincipalName
'@ 
Invoke-HelloIDDatasource -DatasourceName $dataSourceGuid_0_Name -DatasourceType "4" -DatasourceInput $tmpInput -DatasourcePsScript $tmpPsScript -DatasourceModel $tmpModel -DataSourceRunInCloud "False" -returnObject ([Ref]$dataSourceGuid_0) 
<# End: DataSource "ad-afas-account-update-upn-email | AD-Get-Active-Users-DisplayName-Mail-Name-UserprincipalName" #>

<# Begin: DataSource "ad-afas-account-update-upn-email | AD-AFAS-account-update-upn-email-validation" #>
$tmpPsScript = @'
#######################################################################
# Template: HelloID SA Powershell data source
# Name:     ad-afas-account-update-upn-email | AD-AFAS-account-update-upn-email-validation
# Date:     04-12-2026
#######################################################################

# For basic information about powershell data sources see:
# https://docs.helloid.com/en/service-automation/dynamic-forms/data-sources/powershell-data-sources/add,-edit,-or-remove-a-powershell-data-source.html#add-a-powershell-data-source

# Service automation variables:
# https://docs.helloid.com/en/service-automation/service-automation-variables/service-automation-variable-reference.html

#region init

$VerbosePreference = "SilentlyContinue"
$InformationPreference = "Continue"
$WarningPreference = "Continue"

$outputText = [System.Collections.Generic.List[PSCustomObject]]::new()

# global variables (Automation --> Variable library):
$searchOUs = $AdUsersSearchOu

# variables configured in form:
$adObjectGuid = $dataSource.user.ObjectGuid
$upnCurrent = $dataSource.user.UserPrincipalName
$mailCurrent = $dataSource.user.mail

$changeUpn = if ([string]::IsNullOrWhiteSpace($dataSource.blnUPN)) { $false } else { [System.Convert]::ToBoolean($dataSource.blnUPN) }
$upnNew = $dataSource.newUPN
$changeMail = if ([string]::IsNullOrWhiteSpace($dataSource.blnMail)) { $false } else { [System.Convert]::ToBoolean($dataSource.blnMail) }
$mailNew = $dataSource.newMail

# Properties to select from Active Directory
$propertiesToSelect = @(
    "SamAccountName",
    "mail",
    "Name",
    "DisplayName",
    "UserPrincipalName",
    "ProxyAddresses",
    "Enabled",
    "ObjectGuid"
)

#endregion init

#region lookup
try {
    $actionMessage = "validating new UPN and mail values"

    if (-not ($changeMail -or $changeUpn)) {
        $outputText.Add([PSCustomObject]@{
                Message  = "Neither UPN nor mail change selected"
                IsError  = $true
                Property = "UPN/Email"
            })
    }

    # Case-sensitive, so a change of only the casing is allowed
    if ($changeUpn -and [string]::IsNullOrWhiteSpace($upnNew)) {
        $outputText.Add([PSCustomObject]@{
                Message  = "UPN [$upnCurrent] is empty"
                IsError  = $true
                Property = "UPN"
            })
    }
    elseif ($changeUpn -and $upnCurrent -ceq $upnNew) {
        $outputText.Add([PSCustomObject]@{
                Message  = "UPN [$upnCurrent] not changed"
                IsError  = $true
                Property = "UPN"
            })
    }

    if ($changeMail -and [string]::IsNullOrWhiteSpace($mailNew)) {
        $outputText.Add([PSCustomObject]@{
                Message  = "Email [$mailCurrent] is empty"
                IsError  = $true
                Property = "Email"
            })
    }
    elseif ($changeMail -and $mailCurrent -ceq $mailNew) {
        $outputText.Add([PSCustomObject]@{
                Message  = "Email [$mailCurrent] not changed"
                IsError  = $true
                Property = "Email"
            })
    }

    $actionMessage = "checking AD for uniqueness"

    $filterParts = @()
    if ($changeMail -and -not [string]::IsNullOrWhiteSpace($mailNew)) {
        $filterParts += "(mail -eq '$mailNew' -or ProxyAddresses -eq 'SMTP:$mailNew' -or ProxyAddresses -eq 'smtp:$mailNew')"
    }
    if ($changeUpn -and -not [string]::IsNullOrWhiteSpace($upnNew)) {
        $filterParts += "(UserPrincipalName -eq '$upnNew' -or ProxyAddresses -eq 'SMTP:$upnNew' -or ProxyAddresses -eq 'smtp:$upnNew')"
    }

    $users = @()
    if ($filterParts.Count -gt 0 -and -not ($outputText.IsError -contains $true)) {
        $filter = "(ObjectGuid -ne '$adObjectGuid') -and (" + ($filterParts -join ' -or ') + ")"
        Write-Information "SearchBase: $searchOUs"

        $ous = $searchOUs -split ';'
        $users = foreach ($item in $ous) {
            $getAdUsersSplatParams = @{
                Filter      = $filter
                Properties  = $propertiesToSelect
                SearchBase  = $item
                Verbose     = $false
                ErrorAction = 'Stop'
            }
            Get-AdUser @getAdUsersSplatParams | Select-Object -Property $propertiesToSelect
        }
    }
    Write-Information "Result count: $(@($users).Count)"

    foreach ($record in $users) {
        if ($changeUpn -and $record.UserPrincipalName -eq $upnNew) {
            $outputText.Add([PSCustomObject]@{
                    Message  = "UPN [$upnNew] not unique, found on [$($record.Name)]"
                    IsError  = $true
                    Property = "UPN"
                })
        }
        if ($changeMail -and $record.mail -eq $mailNew) {
            $outputText.Add([PSCustomObject]@{
                    Message  = "Email [$mailNew] not unique, found on [$($record.Name)]"
                    IsError  = $true
                    Property = "Email"
                })
        }
        # The PowerShell -eq comparison is case-insensitive, so it matches both SMTP: and smtp:
        if ($changeUpn -and $record.ProxyAddresses -eq "smtp:$upnNew") {
            $outputText.Add([PSCustomObject]@{
                    Message  = "ProxyAddress [$upnNew] not unique, found on [$($record.Name)]"
                    IsError  = $true
                    Property = "ProxyAddress"
                })
        }
        if ($changeMail -and $record.ProxyAddresses -eq "smtp:$mailNew") {
            $outputText.Add([PSCustomObject]@{
                    Message  = "ProxyAddress [$mailNew] not unique, found on [$($record.Name)]"
                    IsError  = $true
                    Property = "ProxyAddress"
                })
        }
    }

    if ($outputText.IsError -contains $true) {
        $outputMessage = "Invalid"
    }
    else {
        $outputMessage = "Valid"
        if ($changeUpn) {
            $outputText.Add([PSCustomObject]@{
                    Message  = "UPN [$upnNew] unique"
                    IsError  = $false
                    Property = "UPN"
                })
        }
        if ($changeMail) {
            $outputText.Add([PSCustomObject]@{
                    Message  = "Email [$mailNew] unique"
                    IsError  = $false
                    Property = "Email"
                })
        }
    }

    foreach ($text in $outputText) {
        $outputMessage += "`n" + $($text.Message)
    }

    Write-Output $outputMessage
}
catch {
    $ex = $PSItem
    Write-Warning "Error at Line [$($ex.InvocationInfo.ScriptLineNumber)]: $($ex.InvocationInfo.Line). Error: $($ex.Exception.Message)"
    Write-Error "Error $($actionMessage). Error: $($ex.Exception.Message)"
}
#endregion lookup

'@ 
$tmpModel = @'
[{"key":"output","type":0}]
'@ 
$tmpInput = @'
[{"description":null,"translateDescription":false,"inputFieldType":1,"key":"newUPN","type":0,"options":0},{"description":null,"translateDescription":false,"inputFieldType":1,"key":"newMail","type":0,"options":0},{"description":null,"translateDescription":false,"inputFieldType":1,"key":"blnMail","type":0,"options":0},{"description":null,"translateDescription":false,"inputFieldType":1,"key":"blnUPN","type":0,"options":0},{"description":null,"translateDescription":false,"inputFieldType":1,"key":"user","type":0,"options":0}]
'@ 
$dataSourceGuid_1 = [PSCustomObject]@{} 
$dataSourceGuid_1_Name = @'
ad-afas-account-update-upn-email | AD-AFAS-account-update-upn-email-validation
'@ 
Invoke-HelloIDDatasource -DatasourceName $dataSourceGuid_1_Name -DatasourceType "4" -DatasourceInput $tmpInput -DatasourcePsScript $tmpPsScript -DatasourceModel $tmpModel -DataSourceRunInCloud "False" -returnObject ([Ref]$dataSourceGuid_1) 
<# End: DataSource "ad-afas-account-update-upn-email | AD-AFAS-account-update-upn-email-validation" #>
<# End: HelloID Data sources #>

<# Begin: Dynamic Form "AD AFAS Account - Update UPN - Email" #>
$tmpSchema = @"
[{"label":"Select user account","fields":[{"key":"searchfield","templateOptions":{"label":"Search (wildcard search in Name, Display name, UserPrincipalName and Mail or use * to search all users)","placeholder":"Name, Display name, UserPrincipalName or Mail (use * to search all users)"},"type":"input","summaryVisibility":"Hide element","requiresTemplateOptions":true,"requiresKey":true,"requiresDataSource":false},{"key":"gridUsers","templateOptions":{"label":"Select user account","required":true,"grid":{"columns":[{"headerName":"Display Name","field":"DisplayName"},{"headerName":"UserPrincipalName","field":"UserPrincipalName"},{"headerName":"Mail","field":"mail"},{"headerName":"Object Guid","field":"ObjectGuid"}],"height":300,"rowSelection":"single"},"dataSourceConfig":{"dataSourceGuid":"$dataSourceGuid_0","input":{"propertyInputs":[{"propertyName":"searchUser","otherFieldValue":{"otherFieldKey":"searchfield"}}]}},"useFilter":false,"allowCsvDownload":true},"type":"grid","summaryVisibility":"Show","requiresTemplateOptions":true,"requiresKey":true,"requiresDataSource":true}]},{"label":"Details","fields":[{"key":"blnMail","templateOptions":{"label":"Update E-mail","useSwitch":true,"checkboxLabel":""},"type":"boolean","summaryVisibility":"Show","requiresTemplateOptions":true,"requiresKey":true,"requiresDataSource":false},{"key":"formRowMail","templateOptions":{},"fieldGroup":[{"key":"currentMail","templateOptions":{"label":"Current E-mail Address","useDataSource":false,"useDependOn":true,"dependOn":"gridUsers","dependOnProperty":"mail","readonly":true},"hideExpression":"!model[\"blnMail\"]","type":"input","summaryVisibility":"Show","requiresTemplateOptions":true,"requiresKey":true,"requiresDataSource":false},{"key":"newMail","templateOptions":{"label":"New E-mail Address","useDependOn":true,"dependOn":"gridUsers","dependOnProperty":"mail"},"hideExpression":"!model[\"blnMail\"]","type":"input","summaryVisibility":"Show","requiresTemplateOptions":true,"requiresKey":true,"requiresDataSource":false}],"type":"formrow","requiresTemplateOptions":true,"requiresKey":true,"requiresDataSource":false},{"key":"blnUPN","templateOptions":{"label":"Update user principal name","useSwitch":true,"checkboxLabel":""},"type":"boolean","summaryVisibility":"Show","requiresTemplateOptions":true,"requiresKey":true,"requiresDataSource":false},{"key":"formRowUPN","templateOptions":{},"fieldGroup":[{"key":"currentUPN","templateOptions":{"label":"Current user principal name","useDependOn":true,"dependOn":"gridUsers","dependOnProperty":"UserPrincipalName","readonly":true},"hideExpression":"!model[\"blnUPN\"]","type":"input","summaryVisibility":"Show","requiresTemplateOptions":true,"requiresKey":true,"requiresDataSource":false},{"key":"newUPN","templateOptions":{"label":"New user principal name","useDependOn":true,"dependOn":"gridUsers","dependOnProperty":"UserPrincipalName"},"hideExpression":"!model[\"blnUPN\"]","type":"input","summaryVisibility":"Show","requiresTemplateOptions":true,"requiresKey":true,"requiresDataSource":false}],"type":"formrow","requiresTemplateOptions":true,"requiresKey":true,"requiresDataSource":false},{"key":"Validation","templateOptions":{"label":"Validation","readonly":true,"useDataSource":true,"dataSourceConfig":{"dataSourceGuid":"$dataSourceGuid_1","input":{"propertyInputs":[{"propertyName":"newUPN","otherFieldValue":{"otherFieldKey":"newUPN"}},{"propertyName":"newMail","otherFieldValue":{"otherFieldKey":"newMail"}},{"propertyName":"blnMail","otherFieldValue":{"otherFieldKey":"blnMail"}},{"propertyName":"blnUPN","otherFieldValue":{"otherFieldKey":"blnUPN"}},{"propertyName":"user","otherFieldValue":{"otherFieldKey":"gridUsers"}}]}},"displayField":"output","pattern":"^Valid[\\s\\S]*","required":true},"validation":{"messages":{"pattern":"No valid value"}},"type":"input","summaryVisibility":"Show","requiresTemplateOptions":true,"requiresKey":true,"requiresDataSource":false}]}]
"@ 

$dynamicFormGuid = [PSCustomObject]@{} 
$dynamicFormName = @'
AD AFAS Account - Update UPN - Email
'@ 
Invoke-HelloIDDynamicForm -FormName $dynamicFormName -FormSchema $tmpSchema  -returnObject ([Ref]$dynamicFormGuid) 
<# END: Dynamic Form #>

<# Begin: Delegated Form Access Groups and Categories #>
$delegatedFormAccessGroupGuids = @()
if(-not[String]::IsNullOrEmpty($delegatedFormAccessGroupNames)){
    foreach($group in $delegatedFormAccessGroupNames) {
        try {
            $uri = ($script:PortalBaseUrl +"api/v1/groups/$group")
            $response = Invoke-RestMethod -Method Get -Uri $uri -Headers $script:headers -ContentType "application/json" -Verbose:$false
            $delegatedFormAccessGroupGuid = $response.groupGuid
            $delegatedFormAccessGroupGuids += $delegatedFormAccessGroupGuid
        
            Write-Information "HelloID (access)group '$group' successfully found$(if ($script:debugLogging -eq $true) { ": " + $delegatedFormAccessGroupGuid })"
        } catch {
            Write-Error "HelloID (access)group '$group', message: $_"
        }
    }
    if($null -ne $delegatedFormAccessGroupGuids){
        $delegatedFormAccessGroupGuids = ($delegatedFormAccessGroupGuids | Select-Object -Unique | ConvertTo-Json -Depth 100 -Compress)
    }
}

$delegatedFormCategoryGuids = @()
foreach($category in $delegatedFormCategories) {
    try {
        $uri = ($script:PortalBaseUrl +"api/v1/delegatedformcategories/$category")
        $response = Invoke-RestMethod -Method Get -Uri $uri -Headers $script:headers -ContentType "application/json" -Verbose:$false
        $response = $response | Where-Object {$_.name.en -eq $category}
    
        $tmpGuid = $response.delegatedFormCategoryGuid
        $delegatedFormCategoryGuids += $tmpGuid
    
        Write-Information "HelloID Delegated Form category '$category' successfully found$(if ($script:debugLogging -eq $true) { ": " + $tmpGuid })"
    } catch {
        Write-Warning "HelloID Delegated Form category '$category' not found"
        $body = @{
            name = @{"en" = $category};
        }
        $body = ConvertTo-Json -InputObject $body -Depth 100

        $uri = ($script:PortalBaseUrl +"api/v1/delegatedformcategories")
        $response = Invoke-RestMethod -Method Post -Uri $uri -Headers $script:headers -ContentType "application/json" -Verbose:$false -Body $body
        $tmpGuid = $response.delegatedFormCategoryGuid
        $delegatedFormCategoryGuids += $tmpGuid

        Write-Information "HelloID Delegated Form category '$category' successfully created$(if ($script:debugLogging -eq $true) { ": " + $tmpGuid })"
    }
}
$delegatedFormCategoryGuids = (ConvertTo-Json -InputObject $delegatedFormCategoryGuids -Depth 100 -Compress)
<# End: Delegated Form Access Groups and Categories #>

<# Begin: Delegated Form #>
$delegatedFormRef = [PSCustomObject]@{guid = $null; created = $null} 
$delegatedFormName = @'
AD AFAS Account - Update UPN - Email
'@
$tmpTask = @'
{"name":"AD AFAS Account - Update UPN - Email","script":"#######################################################################\r\n# Template: HelloID SA Delegated form task\r\n# Name:     AD AFAS Account - Update UPN - Email\r\n# Date:     04-12-2026\r\n#######################################################################\r\n\r\n# For basic information about delegated form tasks see:\r\n# https://docs.helloid.com/en/service-automation/delegated-forms/delegated-form-powershell-scripts/add-a-powershell-script-to-a-delegated-form.html\r\n\r\n# Service automation variables:\r\n# https://docs.helloid.com/en/service-automation/service-automation-variables/service-automation-variable-reference.html\r\n\r\n#region init\r\n\r\n$VerbosePreference = \"SilentlyContinue\"\r\n$InformationPreference = \"Continue\"\r\n$WarningPreference = \"Continue\"\r\n\r\n# Enable TLS1.2\r\n[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12\r\n\r\n# global variables (Automation --> Variable library):\r\n# AFAS\r\n$BaseUrl = $AFASBaseUrl\r\n$ClientId = $AFASClientId\r\n$ClientSecret = $AFASClientSecret\r\n$getConnectorEmployees = \"T4E_HelloID_Target_Employees\"\r\n$getConnectorUsers = \"T4E_HelloID_Target_Users\"\r\n$updateConnectorEmployees = \"KnEmployee\"\r\n$updateConnectorUsers = \"KnUser\"\r\n\r\n# variables configured in form:\r\n$adObjectGuid = $form.gridUsers.ObjectGuid\r\n$displayName = $form.gridUsers.DisplayName\r\n$employeeID = $form.gridUsers.EmployeeID\r\n\r\n$userPrincipalName = $form.gridUsers.UserPrincipalName\r\n$changeUpn = ($form.blnUPN -eq \"true\" -or $form.blnUPN -eq $true)\r\n$newUPN = $form.newUPN\r\n\r\n$currentMail = $form.gridUsers.mail\r\n$currentProxyAddresses = $form.gridUsers.ProxyAddresses\r\n$changeMail = ($form.blnMail -eq \"true\" -or $form.blnMail -eq $true)\r\n$newMail = $form.newMail\r\n\r\n#endregion init\r\n\r\n#region AD\r\ntry {\r\n    $actionMessage = \"updating AD user\"\r\n\r\n    # Build the update dynamically based on what should be changed\r\n    $splatSetADUser = @{\r\n        Identity    = $adObjectGuid\r\n        ErrorAction = 'Stop'\r\n    }\r\n\r\n    if ($changeUpn) {\r\n        $splatSetADUser['UserPrincipalName'] = $newUPN\r\n    }\r\n\r\n    if ($changeMail) {\r\n        # The new mail address becomes the primary SMTP address, the other addresses are kept as secondary\r\n        $proxyAddresses = @($currentProxyAddresses | Where-Object { $_ -ne \"smtp:$newMail\" } | ForEach-Object { $_ -creplace '^SMTP:', 'smtp:' }) + \"SMTP:$newMail\"\r\n        $splatSetADUser['EmailAddress'] = $newMail\r\n        $splatSetADUser['Replace'] = @{ proxyAddresses = [string[]]$proxyAddresses }\r\n    }\r\n\r\n    Set-ADUser @splatSetADUser\r\n\r\n    # Build success message based on what was changed\r\n    $changedAttributes = @()\r\n    if ($changeUpn) {\r\n        $changedAttributes += \"[userPrincipalName] from [$userPrincipalName] to [$newUPN]\"\r\n    }\r\n    if ($changeMail) {\r\n        $changedAttributes += \"[mail] from [$currentMail] to [$newMail]\"\r\n    }\r\n    $auditMessage = \"Successfully updated AD user [$userPrincipalName] attributes $($changedAttributes -join ' and ')\"\r\n    Write-Information $auditMessage\r\n    $Log = @{\r\n        Action            = \"UpdateAccount\" # optional. ENUM (undefined = default)\r\n        System            = \"ActiveDirectory\" # optional (free format text)\r\n        Message           = $auditMessage # required (free format text)\r\n        IsError           = $false # optional. Elastic reporting purposes only. (default = $false. $true = Executed action returned an error)\r\n        TargetDisplayName = $displayName # optional (free format text)\r\n        TargetIdentifier  = $([string]$adObjectGuid) # optional (free format text)\r\n    }\r\n    #send result back\r\n    Write-Information -Tags \"Audit\" -MessageData $log\r\n}\r\ncatch {\r\n    $ex = $PSItem\r\n    $auditMessage = \"Error $($actionMessage). Error: $($ex.Exception.Message)\"\r\n    $warningMessage = \"Error at Line [$($ex.InvocationInfo.ScriptLineNumber)]: $($ex.InvocationInfo.Line). Error: $($ex.Exception.Message)\"\r\n    $Log = @{\r\n        Action            = \"UpdateAccount\" # optional. ENUM (undefined = default)\r\n        System            = \"ActiveDirectory\" # optional (free format text)\r\n        Message           = $auditMessage # required (free format text)\r\n        IsError           = $true # optional. Elastic reporting purposes only. (default = $false. $true = Executed action returned an error)\r\n        TargetDisplayName = $displayName # optional (free format text)\r\n        TargetIdentifier  = $([string]$adObjectGuid) # optional (free format text)\r\n    }\r\n    Write-Information -Tags \"Audit\" -MessageData $log\r\n    Write-Warning $warningMessage\r\n    Write-Error $auditMessage\r\n}\r\n#endregion AD\r\n\r\n#region AFAS functions\r\nfunction Resolve-AFASProfitError {\r\n    [CmdletBinding()]\r\n    param (\r\n        [Parameter(Mandatory)]\r\n        [object]\r\n        $ErrorObject\r\n    )\r\n    process {\r\n        $httpErrorObj = [PSCustomObject]@{\r\n            ScriptLineNumber = $ErrorObject.InvocationInfo.ScriptLineNumber\r\n            Line             = $ErrorObject.InvocationInfo.Line\r\n            ErrorDetails     = $ErrorObject.Exception.Message\r\n            FriendlyMessage  = $ErrorObject.Exception.Message\r\n        }\r\n        if (-not [string]::IsNullOrEmpty($ErrorObject.ErrorDetails.Message)) {\r\n            $httpErrorObj.ErrorDetails = $ErrorObject.ErrorDetails.Message\r\n        }\r\n        elseif ($ErrorObject.Exception.GetType().FullName -eq 'System.Net.WebException') {\r\n            if ($null -ne $ErrorObject.Exception.Response) {\r\n                $streamReaderResponse = [System.IO.StreamReader]::new($ErrorObject.Exception.Response.GetResponseStream()).ReadToEnd()\r\n                if (-not [string]::IsNullOrEmpty($streamReaderResponse)) {\r\n                    $httpErrorObj.ErrorDetails = $streamReaderResponse\r\n                }\r\n            }\r\n        }\r\n        try {\r\n            $errorDetailsObject = ($httpErrorObj.ErrorDetails | ConvertFrom-Json)\r\n            if ($null -ne $errorDetailsObject.externalMessage) {\r\n                $httpErrorObj.FriendlyMessage = $errorDetailsObject.externalMessage\r\n            }\r\n            else {\r\n                $httpErrorObj.FriendlyMessage = $errorDetailsObject\r\n            }\r\n        }\r\n        catch {\r\n            $httpErrorObj.FriendlyMessage = \"[$($httpErrorObj.ErrorDetails)]\"\r\n        }\r\n        Write-Output $httpErrorObj\r\n    }\r\n}\r\n\r\nfunction Write-AFASErrorLog {\r\n    [CmdletBinding()]\r\n    param (\r\n        [Parameter(Mandatory)]\r\n        [object]\r\n        $ErrorObject,\r\n\r\n        [Parameter(Mandatory)]\r\n        [string]\r\n        $System,\r\n\r\n        [Parameter(Mandatory)]\r\n        [string]\r\n        $ActionMessage\r\n    )\r\n    if ($($ErrorObject.Exception.GetType().FullName -eq 'Microsoft.PowerShell.Commands.HttpResponseException') -or\r\n        $($ErrorObject.Exception.GetType().FullName -eq 'System.Net.WebException')) {\r\n        $errorObj = Resolve-AFASProfitError -ErrorObject $ErrorObject\r\n        $warningMessage = \"Error at Line '$($errorObj.ScriptLineNumber)': $($errorObj.Line). Error: $($errorObj.ErrorDetails)\"\r\n        $auditMessage = \"Error $($ActionMessage). Error: $($errorObj.FriendlyMessage)\"\r\n    }\r\n    else {\r\n        $warningMessage = \"Error at Line '$($ErrorObject.InvocationInfo.ScriptLineNumber)': $($ErrorObject.InvocationInfo.Line). Error: $($ErrorObject.Exception.Message)\"\r\n        $auditMessage = \"Error $($ActionMessage). Error: $($ErrorObject.Exception.Message)\"\r\n    }\r\n    $Log = @{\r\n        Action            = \"UpdateAccount\" # optional. ENUM (undefined = default)\r\n        System            = $System # optional (free format text)\r\n        Message           = $auditMessage # required (free format text)\r\n        IsError           = $true # optional. Elastic reporting purposes only. (default = $false. $true = Executed action returned an error)\r\n        TargetDisplayName = $displayName # optional (free format text)\r\n        TargetIdentifier  = $([string]$employeeID) # optional (free format text)\r\n    }\r\n    Write-Information -Tags \"Audit\" -MessageData $Log\r\n    Write-Warning $warningMessage\r\n    Write-Error $auditMessage\r\n}\r\n#endregion AFAS functions\r\n\r\n#region AFAS\r\nif ([string]::IsNullOrEmpty($employeeID)) {\r\n    $Log = @{\r\n        Action            = \"UpdateAccount\" # optional. ENUM (undefined = default)\r\n        System            = \"AFAS\" # optional (free format text)\r\n        Message           = \"Skipped update attributes [EmAd]/[Upn] of AFAS employee and user [$displayName]: employeeID is empty\" # required (free format text)\r\n        IsError           = $false # optional. Elastic reporting purposes only. (default = $false. $true = Executed action returned an error)\r\n        TargetDisplayName = $displayName # optional (free format text)\r\n        TargetIdentifier  = $([string]$employeeID) # optional (free format text)\r\n    }\r\n    #send result back\r\n    Write-Information -Tags \"Audit\" -MessageData $log\r\n}\r\nelseif (-not ($changeMail -or $changeUpn)) {\r\n    $Log = @{\r\n        Action            = \"UpdateAccount\" # optional. ENUM (undefined = default)\r\n        System            = \"AFAS\" # optional (free format text)\r\n        Message           = \"Skipped update attributes [EmAd]/[Upn] of AFAS employee and user [$employeeID]: no change requested\" # required (free format text)\r\n        IsError           = $false # optional. Elastic reporting purposes only. (default = $false. $true = Executed action returned an error)\r\n        TargetDisplayName = $displayName # optional (free format text)\r\n        TargetIdentifier  = $([string]$employeeID) # optional (free format text)\r\n    }\r\n    #send result back\r\n    Write-Information -Tags \"Audit\" -MessageData $log\r\n}\r\nelse {\r\n    #region AFAS authentication\r\n    $headers = $null\r\n    try {\r\n        $actionMessage = \"validating AFAS employee number [$employeeID]\"\r\n        if ($employeeID -match '[,;]') {\r\n            throw \"Employee number [$employeeID] contains a comma or semicolon, which cannot be used in AFAS filter values\"\r\n        }\r\n\r\n        $actionMessage = \"retrieving AFAS OAuth access token\"\r\n        $splatTokenParams = @{\r\n            Uri             = \"$BaseUrl/oauth/token\"\r\n            Method          = 'POST'\r\n            Body            = @{\r\n                grant_type    = 'client_credentials'\r\n                client_id     = $ClientId\r\n                client_secret = $ClientSecret\r\n            }\r\n            ContentType     = 'application/x-www-form-urlencoded'\r\n            UseBasicParsing = $true\r\n            ErrorAction     = 'Stop'\r\n            Verbose         = $false\r\n        }\r\n        $tokenResponse = Invoke-RestMethod @splatTokenParams\r\n\r\n        if ([String]::IsNullOrWhiteSpace([String]$tokenResponse.access_token)) {\r\n            throw 'OAuth token endpoint did not return an access_token.'\r\n        }\r\n        if ([String]::IsNullOrWhiteSpace([String]$tokenResponse.token_type) -or ([String]$tokenResponse.token_type).ToLowerInvariant() -ne 'bearer') {\r\n            throw \"OAuth token endpoint returned an unexpected token_type [$($tokenResponse.token_type)]. Expected [Bearer].\"\r\n        }\r\n\r\n        $headers = @{\r\n            Authorization = \"$($tokenResponse.token_type) $($tokenResponse.access_token)\"\r\n            IntegrationId = '45963_140664' # Fixed value - Tools4ever Partner Integration ID\r\n        }\r\n    }\r\n    catch {\r\n        Write-AFASErrorLog -ErrorObject $PSItem -System \"AFAS\" -ActionMessage $actionMessage\r\n    }\r\n    #endregion AFAS authentication\r\n\r\n    if ($null -ne $headers) {\r\n        #region AFAS Employee\r\n        if ($changeMail) {\r\n            try {\r\n                #Change mapping here\r\n                # The field ids of the GetConnector are equal to the AFAS field codes, so each field is compared with the GetConnector field with the same name.\r\n                # An empty value clears the field in AFAS. AFAS clears text fields with an empty string, not with JSON null.\r\n                $afasFields = [ordered]@{\r\n                    # E-Mail werk\r\n                    'EmAd' = [string]$newMail\r\n                }\r\n\r\n                $actionMessage = \"querying AFAS employee [$employeeID]\"\r\n                $splatQueryParams = @{\r\n                    Uri             = \"$BaseUrl/connectors/$($getConnectorEmployees)?filterfieldids=EmId&filtervalues=$([uri]::EscapeDataString($employeeID))&operatortypes=1\"\r\n                    Headers         = $headers\r\n                    Method          = 'GET'\r\n                    ContentType     = 'application/json;charset=utf-8'\r\n                    UseBasicParsing = $true\r\n                    ErrorAction     = 'Stop'\r\n                    Verbose         = $false\r\n                }\r\n                $currentAccount = @((Invoke-RestMethod @splatQueryParams).rows)\r\n\r\n                if ($currentAccount.Count -eq 0) {\r\n                    throw \"No AFAS employee found with EmId [$employeeID]. The employee may not exist or is out of scope of GetConnector [$getConnectorEmployees]\"\r\n                }\r\n                elseif ($currentAccount.Count -gt 1) {\r\n                    throw \"Multiple AFAS employees found with EmId [$employeeID]. GetConnector [$getConnectorEmployees] must return a single row per employee\"\r\n                }\r\n                $currentAccount = $currentAccount[0]\r\n\r\n                if ([string]::IsNullOrWhiteSpace([string]$currentAccount.BcCo)) {\r\n                    throw \"AFAS employee [$employeeID] is missing required person number [BcCo]. Verify the output of GetConnector [$getConnectorEmployees]\"\r\n                }\r\n\r\n                # Compare the mapped values with the current AFAS values. Only changed fields are sent; the comparison is case-sensitive, so a change of only the casing is sent too. AFAS returns empty fields as null, which compares as an empty string.\r\n                $propertiesChanged = [System.Collections.Generic.List[object]]::new()\r\n                foreach ($fieldName in $afasFields.Keys) {\r\n                    $currentProperty = $currentAccount.PSObject.Properties[$fieldName]\r\n                    if ($null -eq $currentProperty) {\r\n                        throw \"Field [$fieldName] is not available in GetConnector [$getConnectorEmployees]. Add the field with the AFAS field code as field id\"\r\n                    }\r\n                    if ([string]$currentProperty.Value -cne $afasFields[$fieldName]) {\r\n                        $propertiesChanged.Add([PSCustomObject]@{\r\n                                Name     = $fieldName\r\n                                OldValue = [string]$currentProperty.Value\r\n                                Value    = $afasFields[$fieldName]\r\n                            })\r\n                    }\r\n                }\r\n\r\n                if ($propertiesChanged.Count -gt 0) {\r\n                    $actionMessage = \"updating AFAS employee [$employeeID]\"\r\n                    Write-Information \"Account property(s) required to update: [$($propertiesChanged.Name -join ',')]\"\r\n\r\n                    $personFields = [ordered]@{\r\n                        # Zoek op BcCo (Persoons-ID)\r\n                        'MatchPer' = 0\r\n                        # Nummer\r\n                        'BcCo'     = $currentAccount.BcCo\r\n                    }\r\n                    foreach ($property in $propertiesChanged) {\r\n                        $personFields[$property.Name] = $property.Value\r\n                    }\r\n\r\n                    $updateAccount = [PSCustomObject]@{\r\n                        'AfasEmployee' = @{\r\n                            'Element' = [ordered]@{\r\n                                '@EmId'   = $currentAccount.EmId\r\n                                'Objects' = @(\r\n                                    @{\r\n                                        'KnPerson' = @{\r\n                                            'Element' = @{\r\n                                                'Fields' = $personFields\r\n                                            }\r\n                                        }\r\n                                    }\r\n                                )\r\n                            }\r\n                        }\r\n                    }\r\n\r\n                    $body = ($updateAccount | ConvertTo-Json -Depth 10)\r\n                    $splatUpdateParams = @{\r\n                        Uri             = \"$BaseUrl/connectors/$updateConnectorEmployees\"\r\n                        Headers         = $headers\r\n                        Method          = 'PUT'\r\n                        Body            = ([System.Text.Encoding]::UTF8.GetBytes($body))\r\n                        ContentType     = 'application/json;charset=utf-8'\r\n                        UseBasicParsing = $true\r\n                        ErrorAction     = 'Stop'\r\n                        Verbose         = $false\r\n                    }\r\n                    $null = Invoke-RestMethod @splatUpdateParams\r\n\r\n                    $Log = @{\r\n                        Action            = \"UpdateAccount\" # optional. ENUM (undefined = default)\r\n                        System            = \"AFAS Employee\" # optional (free format text)\r\n                        Message           = \"Successfully updated AFAS employee [$employeeID] attributes $(($propertiesChanged | ForEach-Object { \"[$($_.Name)] from [$($_.OldValue)] to [$($_.Value)]\" }) -join ' and ')\" # required (free format text)\r\n                        IsError           = $false # optional. Elastic reporting purposes only. (default = $false. $true = Executed action returned an error)\r\n                        TargetDisplayName = $displayName # optional (free format text)\r\n                        TargetIdentifier  = $([string]$employeeID) # optional (free format text)\r\n                    }\r\n                    #send result back\r\n                    Write-Information -Tags \"Audit\" -MessageData $log\r\n                }\r\n                else {\r\n                    $Log = @{\r\n                        Action            = \"UpdateAccount\" # optional. ENUM (undefined = default)\r\n                        System            = \"AFAS Employee\" # optional (free format text)\r\n                        Message           = \"Successfully checked AFAS employee [$employeeID] attributes $(($afasFields.Keys | ForEach-Object { \"[$_] [$($afasFields[$_])]\" }) -join ' and '), no changes needed\" # required (free format text)\r\n                        IsError           = $false # optional. Elastic reporting purposes only. (default = $false. $true = Executed action returned an error)\r\n                        TargetDisplayName = $displayName # optional (free format text)\r\n                        TargetIdentifier  = $([string]$employeeID) # optional (free format text)\r\n                    }\r\n                    #send result back\r\n                    Write-Information -Tags \"Audit\" -MessageData $log\r\n                }\r\n            }\r\n            catch {\r\n                Write-AFASErrorLog -ErrorObject $PSItem -System \"AFAS Employee\" -ActionMessage $actionMessage\r\n            }\r\n        }\r\n        else {\r\n            $Log = @{\r\n                Action            = \"UpdateAccount\" # optional. ENUM (undefined = default)\r\n                System            = \"AFAS Employee\" # optional (free format text)\r\n                Message           = \"Skipped update attribute [EmAd] of AFAS employee [$employeeID]: mail change not requested\" # required (free format text)\r\n                IsError           = $false # optional. Elastic reporting purposes only. (default = $false. $true = Executed action returned an error)\r\n                TargetDisplayName = $displayName # optional (free format text)\r\n                TargetIdentifier  = $([string]$employeeID) # optional (free format text)\r\n            }\r\n            #send result back\r\n            Write-Information -Tags \"Audit\" -MessageData $log\r\n        }\r\n        #endregion AFAS Employee\r\n\r\n        #region AFAS User\r\n        try {\r\n            #Change mapping here\r\n            # The field ids of the GetConnector are equal to the AFAS field codes, so each field is compared with the GetConnector field with the same name.\r\n            $afasUserFields = [ordered]@{}\r\n            if ($changeMail) {\r\n                # E-mail werk\r\n                $afasUserFields['EmAd'] = [string]$newMail\r\n            }\r\n            if ($changeUpn) {\r\n                # UPN\r\n                $afasUserFields['Upn'] = [string]$newUPN\r\n            }\r\n\r\n            $actionMessage = \"querying AFAS user of employee [$employeeID]\"\r\n            $notEmptyFilterValue = [uri]::EscapeDataString('[is niet leeg]')\r\n            $splatQueryParams = @{\r\n                Uri             = \"$BaseUrl/connectors/$($getConnectorUsers)?filterfieldids=EmId,BcCo&filtervalues=$([uri]::EscapeDataString($employeeID)),$notEmptyFilterValue&operatortypes=1,9\"\r\n                Headers         = $headers\r\n                Method          = 'GET'\r\n                ContentType     = 'application/json;charset=utf-8'\r\n                UseBasicParsing = $true\r\n                ErrorAction     = 'Stop'\r\n                Verbose         = $false\r\n            }\r\n            $currentUser = @((Invoke-RestMethod @splatQueryParams).rows)\r\n\r\n            if ($currentUser.Count -eq 0) {\r\n                throw \"No AFAS employee found with EmId [$employeeID]. The employee may not exist or is out of scope of GetConnector [$getConnectorUsers]\"\r\n            }\r\n            elseif ($currentUser.Count -gt 1) {\r\n                throw \"Multiple AFAS users found for employee [$employeeID]: [$(@($currentUser.UsId) -join ', ')]\"\r\n            }\r\n            $currentUser = $currentUser[0]\r\n\r\n            if ([string]::IsNullOrWhiteSpace([string]$currentUser.UsId)) {\r\n                $Log = @{\r\n                    Action            = \"UpdateAccount\" # optional. ENUM (undefined = default)\r\n                    System            = \"AFAS User\" # optional (free format text)\r\n                    Message           = \"Skipped update attributes [$($afasUserFields.Keys -join ',')] of AFAS user of employee [$employeeID]: employee has no AFAS user\" # required (free format text)\r\n                    IsError           = $false # optional. Elastic reporting purposes only. (default = $false. $true = Executed action returned an error)\r\n                    TargetDisplayName = $displayName # optional (free format text)\r\n                    TargetIdentifier  = $([string]$employeeID) # optional (free format text)\r\n                }\r\n                #send result back\r\n                Write-Information -Tags \"Audit\" -MessageData $log\r\n            }\r\n            else {\r\n                # Compare the mapped values with the current AFAS values. Only changed fields are sent; the comparison is case-sensitive, so a change of only the casing is sent too. AFAS returns empty fields as null, which compares as an empty string.\r\n                $propertiesChanged = [System.Collections.Generic.List[object]]::new()\r\n                foreach ($fieldName in $afasUserFields.Keys) {\r\n                    $currentProperty = $currentUser.PSObject.Properties[$fieldName]\r\n                    if ($null -eq $currentProperty) {\r\n                        throw \"Field [$fieldName] is not available in GetConnector [$getConnectorUsers]. Add the field with the AFAS field code as field id\"\r\n                    }\r\n                    if ([string]$currentProperty.Value -cne $afasUserFields[$fieldName]) {\r\n                        $propertiesChanged.Add([PSCustomObject]@{\r\n                                Name     = $fieldName\r\n                                OldValue = [string]$currentProperty.Value\r\n                                Value    = $afasUserFields[$fieldName]\r\n                            })\r\n                    }\r\n                }\r\n\r\n                if ($propertiesChanged.Count -gt 0) {\r\n                    $actionMessage = \"updating AFAS user [$($currentUser.UsId)]\"\r\n                    Write-Information \"Account property(s) required to update: [$($propertiesChanged.Name -join ',')]\"\r\n\r\n                    $userFields = [ordered]@{\r\n                        # Mutatie code\r\n                        'MtCd' = 1\r\n                        # Omschrijving, mandatory. Fall back to UsId when AFAS has no name on file.\r\n                        'Nm'   = if ([string]::IsNullOrWhiteSpace([string]$currentUser.Nm)) { $currentUser.UsId } else { $currentUser.Nm }\r\n                    }\r\n                    foreach ($property in $propertiesChanged) {\r\n                        $userFields[$property.Name] = $property.Value\r\n                    }\r\n\r\n                    $updateAccount = [PSCustomObject]@{\r\n                        'KnUser' = @{\r\n                            'Element' = [ordered]@{\r\n                                # Gebruiker\r\n                                '@UsId'  = $currentUser.UsId\r\n                                'Fields' = $userFields\r\n                            }\r\n                        }\r\n                    }\r\n\r\n                    $body = ($updateAccount | ConvertTo-Json -Depth 10)\r\n                    $splatUpdateParams = @{\r\n                        Uri             = \"$BaseUrl/connectors/$updateConnectorUsers\"\r\n                        Headers         = $headers\r\n                        Method          = 'PUT'\r\n                        Body            = ([System.Text.Encoding]::UTF8.GetBytes($body))\r\n                        ContentType     = 'application/json;charset=utf-8'\r\n                        UseBasicParsing = $true\r\n                        ErrorAction     = 'Stop'\r\n                        Verbose         = $false\r\n                    }\r\n                    $null = Invoke-RestMethod @splatUpdateParams\r\n\r\n                    $Log = @{\r\n                        Action            = \"UpdateAccount\"\r\n                        System            = \"AFAS User\"\r\n                        Message           = \"Successfully updated AFAS user [$($currentUser.UsId)] attributes $(($propertiesChanged | ForEach-Object { \"[$($_.Name)] from [$($_.OldValue)] to [$($_.Value)]\" }) -join ' and ')\"\r\n                        IsError           = $false\r\n                        TargetDisplayName = $displayName\r\n                        TargetIdentifier  = $([string]$employeeID)\r\n                    }\r\n                    Write-Information -Tags \"Audit\" -MessageData $log\r\n                }\r\n                else {\r\n                    $Log = @{\r\n                        Action            = \"UpdateAccount\"\r\n                        System            = \"AFAS User\"\r\n                        Message           = \"Successfully checked AFAS user [$($currentUser.UsId)] attributes $(($afasUserFields.Keys | ForEach-Object { \"[$_] [$($afasUserFields[$_])]\" }) -join ' and '), no changes needed\"\r\n                        IsError           = $false\r\n                        TargetDisplayName = $displayName\r\n                        TargetIdentifier  = $([string]$employeeID)\r\n                    }\r\n                    Write-Information -Tags \"Audit\" -MessageData $log\r\n                }\r\n            }\r\n        }\r\n        catch {\r\n            Write-AFASErrorLog -ErrorObject $PSItem -System \"AFAS User\" -ActionMessage $actionMessage\r\n        }\r\n        #endregion AFAS User\r\n    }\r\n}\r\n#endregion AFAS\r\n","runInCloud":false}
'@ 

Invoke-HelloIDDelegatedForm -DelegatedFormName $delegatedFormName -DynamicFormGuid $dynamicFormGuid -AccessGroups $delegatedFormAccessGroupGuids -Categories $delegatedFormCategoryGuids -UseFaIcon "True" -FaIcon "fa fa-envelope" -task $tmpTask -returnObject ([Ref]$delegatedFormRef) 
<# End: Delegated Form #>

