# variables configured in form:
$user = $form.gridUsers
$blnmail = ($form.blnMail -eq "true" -or $form.blnMail -eq $true)
$blnupn = ($form.blnUPN -eq "true" -or $form.blnUPN -eq $true)
$newMailAddress = $form.newMail
$newUserPrincipalName = $form.newUPN
$employeeID = $user.employeeID
$BaseUrl = $AFASBaseUrl
$ClientId = $AFASClientId
$ClientSecret = $AFASClientSecret
$getConnectorEmployees = "T4E_HelloID_Target_Employees"
$getConnectorUsers = "T4E_HelloID_Target_Users"
$updateConnectorEmployees = "KnEmployee"
$updateConnectorUsers = "KnUser"

# Set debug logging
$VerbosePreference = "SilentlyContinue"
$InformationPreference = "Continue"
$WarningPreference = "Continue"

# Enable TLS1.2
[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12

#region AFAS functions
function Resolve-AFASProfitError {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [object]
        $ErrorObject
    )
    process {
        $httpErrorObj = [PSCustomObject]@{
            ScriptLineNumber = $ErrorObject.InvocationInfo.ScriptLineNumber
            Line             = $ErrorObject.InvocationInfo.Line
            ErrorDetails     = $ErrorObject.Exception.Message
            FriendlyMessage  = $ErrorObject.Exception.Message
        }
        if (-not [string]::IsNullOrEmpty($ErrorObject.ErrorDetails.Message)) {
            $httpErrorObj.ErrorDetails = $ErrorObject.ErrorDetails.Message
        }
        elseif ($ErrorObject.Exception.GetType().FullName -eq 'System.Net.WebException') {
            if ($null -ne $ErrorObject.Exception.Response) {
                $streamReaderResponse = [System.IO.StreamReader]::new($ErrorObject.Exception.Response.GetResponseStream()).ReadToEnd()
                if (-not [string]::IsNullOrEmpty($streamReaderResponse)) {
                    $httpErrorObj.ErrorDetails = $streamReaderResponse
                }
            }
        }
        try {
            $errorDetailsObject = ($httpErrorObj.ErrorDetails | ConvertFrom-Json)
            if ($null -ne $errorDetailsObject.externalMessage) {
                $httpErrorObj.FriendlyMessage = $errorDetailsObject.externalMessage
            }
            else {
                $httpErrorObj.FriendlyMessage = $errorDetailsObject
            }
        }
        catch {
            $httpErrorObj.FriendlyMessage = "[$($httpErrorObj.ErrorDetails)]"
        }
        Write-Output $httpErrorObj
    }
}

function Write-AFASErrorLog {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [object]
        $ErrorObject,

        [Parameter(Mandatory)]
        [string]
        $System,

        [Parameter(Mandatory)]
        [string]
        $ActionMessage
    )
    if ($($ErrorObject.Exception.GetType().FullName -eq 'Microsoft.PowerShell.Commands.HttpResponseException') -or
        $($ErrorObject.Exception.GetType().FullName -eq 'System.Net.WebException')) {
        $errorObj = Resolve-AFASProfitError -ErrorObject $ErrorObject
        $warningMessage = "Error at Line '$($errorObj.ScriptLineNumber)': $($errorObj.Line). Error: $($errorObj.ErrorDetails)"
        $auditMessage = "Error $($ActionMessage). Error: $($errorObj.FriendlyMessage)"
    }
    else {
        $warningMessage = "Error at Line '$($ErrorObject.InvocationInfo.ScriptLineNumber)': $($ErrorObject.InvocationInfo.Line). Error: $($ErrorObject.Exception.Message)"
        $auditMessage = "Error $($ActionMessage). Error: $($ErrorObject.Exception.Message)"
    }
    $Log = @{
        Action            = "UpdateAccount" # optional. ENUM (undefined = default)
        System            = $System # optional (free format text)
        Message           = $auditMessage # required (free format text)
        IsError           = $true # optional. Elastic reporting purposes only. (default = $false. $true = Executed action returned an error)
        TargetDisplayName = $user.userPrincipalName # optional (free format text)
        TargetIdentifier  = $user.ObjectGuid # optional (free format text)
    }
    Write-Information -Tags "Audit" -MessageData $Log
    Write-Warning $warningMessage
    Write-Error $auditMessage
}
#endregion AFAS functions

#region AD
try {
    $actionMessage = "updating AD attributes for user [$($user.userPrincipalName)] with objectguid [$($user.ObjectGuid)]"

    $proxyAddresses = @()
    foreach ($address in $user.ProxyAddresses) {
        if ($address.StartsWith('SMTP:')) {
            $address = $address -replace 'SMTP:', 'smtp:'
        }
        if ($address -eq "smtp:" + $newMailAddress) {
        }
        else {
            $proxyAddresses += $address
        }
    }

    $newPrimary = 'SMTP:' + $newMailAddress
    $proxyAddresses += $newPrimary

    if ($blnupn -eq $true) {
        Set-ADUser -Identity $user.ObjectGuid -userprincipalname $newUserPrincipalName 

        $Log = @{
            Action            = "UpdateAccount" # optional. ENUM (undefined = default) 
            System            = "ActiveDirectory" # optional (free format text) 
            Message           = "Successfully updated AD user [$($user.userPrincipalName)] attributes [userPrincipalName] from [$($user.userPrincipalName)] to [$newUserPrincipalName]" # required (free format text) 
            IsError           = $false # optional. Elastic reporting purposes only. (default = $false. $true = Executed action returned an error) 
            TargetDisplayName = $user.userPrincipalName # optional (free format text) 
            TargetIdentifier  = $user.ObjectGuid # optional (free format text) 
        }
        #send result back  
        Write-Information -Tags "Audit" -MessageData $log     
    }

    if ($blnmail -eq $true) {
        Set-ADUser -Identity $user.ObjectGuid -emailaddress $newMailAddress -Replace @{proxyAddresses = $proxyAddresses }

        $Log = @{
            Action            = "UpdateAccount" # optional. ENUM (undefined = default) 
            System            = "ActiveDirectory" # optional (free format text) 
            Message           = "Successfully updated AD user [$($user.mail)] attributes [mail] from [$($user.mail)] to [$newMailAddress]" # required (free format text) 
            IsError           = $false # optional. Elastic reporting purposes only. (default = $false. $true = Executed action returned an error) 
            TargetDisplayName = $user.userPrincipalName # optional (free format text) 
            TargetIdentifier  = $user.ObjectGuid # optional (free format text) 
        }
        #send result back  
        Write-Information -Tags "Audit" -MessageData $log     
    }
}
catch {
    $ex = $PSItem
    $auditMessage = "Error $($actionMessage). Error: $($ex.Exception.Message)"
    $warningMessage = "Error at Line [$($ex.InvocationInfo.ScriptLineNumber)]: $($ex.InvocationInfo.Line). Error: $($ex.Exception.Message)"  

    $Log = @{
        Action            = "UpdateAccount" # optional. ENUM (undefined = default) 
        System            = "ActiveDirectory" # optional (free format text) 
        Message           = "Failed to update AD user [$($user.userPrincipalName)] attributes [userPrincipalName] from [$($user.userPrincipalName)] to [$newUserPrincipalName], [emailaddress] from [$($user.mail)] to [$newMailAddress]" # required (free format text) 
        IsError           = $true # optional. Elastic reporting purposes only. (default = $false. $true = Executed action returned an error) 
        TargetDisplayName = $user.userPrincipalName # optional (free format text) 
        TargetIdentifier  = $user.ObjectGuid # optional (free format text) 
    }
    #send result back  
    Write-Information -Tags "Audit" -MessageData $log      
    Write-Warning $warningMessage   
    Write-Error $auditMessage   
}
#endregion AD

#region AFAS
if ([string]::IsNullOrEmpty($employeeID)) {
    $Log = @{
        Action            = "UpdateAccount" # optional. ENUM (undefined = default)
        System            = "AFAS" # optional (free format text)
        Message           = "Skipped update attributes [EmAd]/[Upn] of AFAS employee and user [$($user.userPrincipalName)]: employeeID is empty" # required (free format text)
        IsError           = $false # optional. Elastic reporting purposes only. (default = $false. $true = Executed action returned an error)
        TargetDisplayName = $user.userPrincipalName # optional (free format text)
        TargetIdentifier  = $user.ObjectGuid # optional (free format text)
    }
    #send result back
    Write-Information -Tags "Audit" -MessageData $log
}
elseif (-not ($blnmail -or $blnupn)) {
    $Log = @{
        Action            = "UpdateAccount" # optional. ENUM (undefined = default)
        System            = "AFAS" # optional (free format text)
        Message           = "Skipped update attributes [EmAd]/[Upn] of AFAS employee and user [$employeeID]: no change requested" # required (free format text)
        IsError           = $false # optional. Elastic reporting purposes only. (default = $false. $true = Executed action returned an error)
        TargetDisplayName = $user.userPrincipalName # optional (free format text)
        TargetIdentifier  = $user.ObjectGuid # optional (free format text)
    }
    #send result back
    Write-Information -Tags "Audit" -MessageData $log
}
else {
    #region AFAS authentication
    $headers = $null
    try {
        $actionMessage = "validating AFAS employee number [$employeeID]"
        if ($employeeID -match '[,;]') {
            throw "Employee number [$employeeID] contains a comma or semicolon, which cannot be used in AFAS filter values"
        }

        $actionMessage = "retrieving AFAS OAuth access token"
        $splatTokenParams = @{
            Uri             = "$BaseUrl/oauth/token"
            Method          = 'POST'
            Body            = @{
                grant_type    = 'client_credentials'
                client_id     = $ClientId
                client_secret = $ClientSecret
            }
            ContentType     = 'application/x-www-form-urlencoded'
            UseBasicParsing = $true
            ErrorAction     = 'Stop'
            Verbose         = $false
        }
        $tokenResponse = Invoke-RestMethod @splatTokenParams

        if ([String]::IsNullOrWhiteSpace([String]$tokenResponse.access_token)) {
            throw 'OAuth token endpoint did not return an access_token.'
        }
        if ([String]::IsNullOrWhiteSpace([String]$tokenResponse.token_type) -or ([String]$tokenResponse.token_type).ToLowerInvariant() -ne 'bearer') {
            throw "OAuth token endpoint returned an unexpected token_type [$($tokenResponse.token_type)]. Expected [Bearer]."
        }

        $headers = @{
            Authorization = "$($tokenResponse.token_type) $($tokenResponse.access_token)"
            IntegrationId = '45963_140664' # Fixed value - Tools4ever Partner Integration ID
        }
    }
    catch {
        Write-AFASErrorLog -ErrorObject $PSItem -System "AFAS" -ActionMessage $actionMessage
    }
    #endregion AFAS authentication

    if ($null -ne $headers) {
        #region AFAS Employee
        if ($blnmail) {
            try {
                #Change mapping here
                # The field ids of the GetConnector are equal to the AFAS field codes, so each field is compared with the GetConnector field with the same name.
                # An empty value clears the field in AFAS. AFAS clears text fields with an empty string, not with JSON null.
                $afasFields = [ordered]@{
                    # E-Mail werk
                    'EmAd' = [string]$newMailAddress
                }

                $actionMessage = "querying AFAS employee [$employeeID]"
                $splatQueryParams = @{
                    Uri             = "$BaseUrl/connectors/$($getConnectorEmployees)?filterfieldids=EmId&filtervalues=$([uri]::EscapeDataString($employeeID))&operatortypes=1"
                    Headers         = $headers
                    Method          = 'GET'
                    ContentType     = 'application/json;charset=utf-8'
                    UseBasicParsing = $true
                    ErrorAction     = 'Stop'
                    Verbose         = $false
                }
                $currentAccount = @((Invoke-RestMethod @splatQueryParams).rows)

                if ($currentAccount.Count -eq 0) {
                    throw "No AFAS employee found with EmId [$employeeID]. The employee may not exist or is out of scope of GetConnector [$getConnectorEmployees]"
                }
                elseif ($currentAccount.Count -gt 1) {
                    throw "Multiple AFAS employees found with EmId [$employeeID]. GetConnector [$getConnectorEmployees] must return a single row per employee"
                }
                $currentAccount = $currentAccount[0]

                if ([string]::IsNullOrWhiteSpace([string]$currentAccount.BcCo)) {
                    throw "AFAS employee [$employeeID] is missing required person number [BcCo]. Verify the output of GetConnector [$getConnectorEmployees]"
                }

                # Compare the mapped values with the current AFAS values. Only changed fields are sent. AFAS returns empty fields as null, which compares as an empty string.
                $propertiesChanged = [System.Collections.Generic.List[object]]::new()
                foreach ($fieldName in $afasFields.Keys) {
                    $currentProperty = $currentAccount.PSObject.Properties[$fieldName]
                    if ($null -eq $currentProperty) {
                        throw "Field [$fieldName] is not available in GetConnector [$getConnectorEmployees]. Add the field with the AFAS field code as field id"
                    }
                    if ([string]$currentProperty.Value -ne $afasFields[$fieldName]) {
                        $propertiesChanged.Add([PSCustomObject]@{
                                Name     = $fieldName
                                OldValue = [string]$currentProperty.Value
                                Value    = $afasFields[$fieldName]
                            })
                    }
                }

                if ($propertiesChanged.Count -gt 0) {
                    $actionMessage = "updating AFAS employee [$employeeID]"
                    Write-Information "Account property(s) required to update: [$($propertiesChanged.Name -join ',')]"

                    $personFields = [ordered]@{
                        # Zoek op BcCo (Persoons-ID)
                        'MatchPer' = 0
                        # Nummer
                        'BcCo'     = $currentAccount.BcCo
                    }
                    foreach ($property in $propertiesChanged) {
                        $personFields[$property.Name] = $property.Value
                    }

                    $updateAccount = [PSCustomObject]@{
                        'AfasEmployee' = @{
                            'Element' = [ordered]@{
                                '@EmId'   = $currentAccount.EmId
                                'Objects' = @(
                                    @{
                                        'KnPerson' = @{
                                            'Element' = @{
                                                'Fields' = $personFields
                                            }
                                        }
                                    }
                                )
                            }
                        }
                    }

                    $body = ($updateAccount | ConvertTo-Json -Depth 10)
                    $splatUpdateParams = @{
                        Uri             = "$BaseUrl/connectors/$updateConnectorEmployees"
                        Headers         = $headers
                        Method          = 'PUT'
                        Body            = ([System.Text.Encoding]::UTF8.GetBytes($body))
                        ContentType     = 'application/json;charset=utf-8'
                        UseBasicParsing = $true
                        ErrorAction     = 'Stop'
                        Verbose         = $false
                    }
                    $null = Invoke-RestMethod @splatUpdateParams

                    $Log = @{
                        Action            = "UpdateAccount" # optional. ENUM (undefined = default)
                        System            = "AFAS Employee" # optional (free format text)
                        Message           = "Successfully updated AFAS employee [$employeeID] attributes $(($propertiesChanged | ForEach-Object { "[$($_.Name)] from [$($_.OldValue)] to [$($_.Value)]" }) -join ' and ')" # required (free format text)
                        IsError           = $false # optional. Elastic reporting purposes only. (default = $false. $true = Executed action returned an error)
                        TargetDisplayName = $user.userPrincipalName # optional (free format text)
                        TargetIdentifier  = $user.ObjectGuid # optional (free format text)
                    }
                    #send result back
                    Write-Information -Tags "Audit" -MessageData $log
                }
                else {
                    $Log = @{
                        Action            = "UpdateAccount" # optional. ENUM (undefined = default)
                        System            = "AFAS Employee" # optional (free format text)
                        Message           = "Successfully checked AFAS employee [$employeeID] attributes $(($afasFields.Keys | ForEach-Object { "[$_] [$($afasFields[$_])]" }) -join ' and '), no changes needed" # required (free format text)
                        IsError           = $false # optional. Elastic reporting purposes only. (default = $false. $true = Executed action returned an error)
                        TargetDisplayName = $user.userPrincipalName # optional (free format text)
                        TargetIdentifier  = $user.ObjectGuid # optional (free format text)
                    }
                    #send result back
                    Write-Information -Tags "Audit" -MessageData $log
                }
            }
            catch {
                Write-AFASErrorLog -ErrorObject $PSItem -System "AFAS Employee" -ActionMessage $actionMessage
            }
        }
        else {
            $Log = @{
                Action            = "UpdateAccount" # optional. ENUM (undefined = default)
                System            = "AFAS Employee" # optional (free format text)
                Message           = "Skipped update attribute [EmAd] of AFAS employee [$employeeID]: mail change not requested" # required (free format text)
                IsError           = $false # optional. Elastic reporting purposes only. (default = $false. $true = Executed action returned an error)
                TargetDisplayName = $user.userPrincipalName # optional (free format text)
                TargetIdentifier  = $user.ObjectGuid # optional (free format text)
            }
            #send result back
            Write-Information -Tags "Audit" -MessageData $log
        }
        #endregion AFAS Employee

        #region AFAS User
        try {
            #Change mapping here
            # The field ids of the GetConnector are equal to the AFAS field codes, so each field is compared with the GetConnector field with the same name.
            $afasUserFields = [ordered]@{}
            if ($blnmail) {
                # E-mail werk
                $afasUserFields['EmAd'] = [string]$newMailAddress
            }
            if ($blnupn) {
                # UPN
                $afasUserFields['Upn'] = [string]$newUserPrincipalName
            }

            $actionMessage = "querying AFAS user of employee [$employeeID]"
            $notEmptyFilterValue = [uri]::EscapeDataString('[is niet leeg]')
            $splatQueryParams = @{
                Uri             = "$BaseUrl/connectors/$($getConnectorUsers)?filterfieldids=EmId,BcCo&filtervalues=$([uri]::EscapeDataString($employeeID)),$notEmptyFilterValue&operatortypes=1,9"
                Headers         = $headers
                Method          = 'GET'
                ContentType     = 'application/json;charset=utf-8'
                UseBasicParsing = $true
                ErrorAction     = 'Stop'
                Verbose         = $false
            }
            $currentUser = @((Invoke-RestMethod @splatQueryParams).rows)

            if ($currentUser.Count -eq 0) {
                throw "No AFAS employee found with EmId [$employeeID]. The employee may not exist or is out of scope of GetConnector [$getConnectorUsers]"
            }
            elseif ($currentUser.Count -gt 1) {
                throw "Multiple AFAS users found for employee [$employeeID]: [$(@($currentUser.UsId) -join ', ')]"
            }
            $currentUser = $currentUser[0]

            if ([string]::IsNullOrWhiteSpace([string]$currentUser.UsId)) {
                $Log = @{
                    Action            = "UpdateAccount" # optional. ENUM (undefined = default)
                    System            = "AFAS User" # optional (free format text)
                    Message           = "Skipped update attributes [$($afasUserFields.Keys -join ',')] of AFAS user of employee [$employeeID]: employee has no AFAS user" # required (free format text)
                    IsError           = $false # optional. Elastic reporting purposes only. (default = $false. $true = Executed action returned an error)
                    TargetDisplayName = $user.userPrincipalName # optional (free format text)
                    TargetIdentifier  = $user.ObjectGuid # optional (free format text)
                }
                #send result back
                Write-Information -Tags "Audit" -MessageData $log
            }
            else {
                # Compare the mapped values with the current AFAS values. Only changed fields are sent. AFAS returns empty fields as null, which compares as an empty string.
                $propertiesChanged = [System.Collections.Generic.List[object]]::new()
                foreach ($fieldName in $afasUserFields.Keys) {
                    $currentProperty = $currentUser.PSObject.Properties[$fieldName]
                    if ($null -eq $currentProperty) {
                        throw "Field [$fieldName] is not available in GetConnector [$getConnectorUsers]. Add the field with the AFAS field code as field id"
                    }
                    if ([string]$currentProperty.Value -ne $afasUserFields[$fieldName]) {
                        $propertiesChanged.Add([PSCustomObject]@{
                                Name     = $fieldName
                                OldValue = [string]$currentProperty.Value
                                Value    = $afasUserFields[$fieldName]
                            })
                    }
                }

                if ($propertiesChanged.Count -gt 0) {
                    $actionMessage = "updating AFAS user [$($currentUser.UsId)]"
                    Write-Information "Account property(s) required to update: [$($propertiesChanged.Name -join ',')]"

                    $userFields = [ordered]@{
                        # Mutatie code
                        'MtCd' = 1
                        # Omschrijving, mandatory. Fall back to UsId when AFAS has no name on file.
                        'Nm'   = if ([string]::IsNullOrWhiteSpace([string]$currentUser.Nm)) { $currentUser.UsId } else { $currentUser.Nm }
                    }
                    foreach ($property in $propertiesChanged) {
                        $userFields[$property.Name] = $property.Value
                    }

                    $updateAccount = [PSCustomObject]@{
                        'KnUser' = @{
                            'Element' = [ordered]@{
                                # Gebruiker
                                '@UsId'  = $currentUser.UsId
                                'Fields' = $userFields
                            }
                        }
                    }

                    $body = ($updateAccount | ConvertTo-Json -Depth 10)
                    $splatUpdateParams = @{
                        Uri             = "$BaseUrl/connectors/$updateConnectorUsers"
                        Headers         = $headers
                        Method          = 'PUT'
                        Body            = ([System.Text.Encoding]::UTF8.GetBytes($body))
                        ContentType     = 'application/json;charset=utf-8'
                        UseBasicParsing = $true
                        ErrorAction     = 'Stop'
                        Verbose         = $false
                    }
                    $null = Invoke-RestMethod @splatUpdateParams

                    $Log = @{
                        Action            = "UpdateAccount"
                        System            = "AFAS User"
                        Message           = "Successfully updated AFAS user [$($currentUser.UsId)] attributes $(($propertiesChanged | ForEach-Object { "[$($_.Name)] from [$($_.OldValue)] to [$($_.Value)]" }) -join ' and ')"
                        IsError           = $false
                        TargetDisplayName = $user.userPrincipalName
                        TargetIdentifier  = $user.ObjectGuid
                    }
                    Write-Information -Tags "Audit" -MessageData $log
                }
                else {
                    $Log = @{
                        Action            = "UpdateAccount"
                        System            = "AFAS User"
                        Message           = "Successfully checked AFAS user [$($currentUser.UsId)] attributes $(($afasUserFields.Keys | ForEach-Object { "[$_] [$($afasUserFields[$_])]" }) -join ' and '), no changes needed"
                        IsError           = $false
                        TargetDisplayName = $user.userPrincipalName
                        TargetIdentifier  = $user.ObjectGuid
                    }
                    Write-Information -Tags "Audit" -MessageData $log
                }
            }
        }
        catch {
            Write-AFASErrorLog -ErrorObject $PSItem -System "AFAS User" -ActionMessage $actionMessage
        }
        #endregion AFAS User
    }
}
#endregion AFAS
