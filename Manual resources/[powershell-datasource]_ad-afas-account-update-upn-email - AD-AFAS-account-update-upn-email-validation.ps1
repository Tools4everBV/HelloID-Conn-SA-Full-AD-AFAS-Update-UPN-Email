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

