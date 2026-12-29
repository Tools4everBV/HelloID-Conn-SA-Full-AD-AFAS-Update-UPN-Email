# Change Log

All notable changes to this project will be documented in this file. The format is based on [Keep a Changelog](https://keepachangelog.com), and this project adheres to [Semantic Versioning](https://semver.org).

## [4.0.0] - 2026-11-26

> [!IMPORTANT]
> Import the new GetConnector(s) in AFAS Profit and give the App Connector access before updating the task script. See the README for the required GetConnector(s).

### Added
- Added validation of the employee number: a value with a comma or semicolon is rejected, because AFAS uses these characters to separate filter values.
- Added a check on an empty `access_token` in the OAuth token response.
- Added the AFAS request header `IntegrationId`, which was missing in this task.

### Changed
- Changed the AFAS GetConnector to `T4E_HelloID_Target_Employees` of [HelloID-Conn-Prov-Target-AFAS-Profit-Employees](https://github.com/Tools4everBV/HelloID-Conn-Prov-Target-AFAS-Profit-Employees) (breaking: replaces `T4E_HelloID_Users_v2`). The employee is queried on `EmId` and the field ids are equal to the AFAS field codes.
- Changed the AFAS update to only send changed fields and to clear a field with an empty string when the new value is empty.
- Changed AFAS error handling: the task fails with a clear message when no employee or multiple employees are found, or when the person number (`BcCo`) or a mapped field is missing in the GetConnector.
- Changed the AFAS user lookup to the GetConnector `T4E_HelloID_Target_Users` of [HelloID-Conn-Prov-Target-AFAS-Profit-Users](https://github.com/Tools4everBV/HelloID-Conn-Prov-Target-AFAS-Profit-Users) (breaking). The AFAS user is skipped when the employee has no user (`UsId`).
- Changed the AFAS update so `EmAd` is only updated when the mail change is requested and `Upn` only when the UPN change is requested.
- Changed the AFAS OAuth token to be requested once for both the employee and the user update.
- Changed the task script to the structure of HelloID-Conn-SA-Full-EntraID-AFAS-Update-UPN-Mail: a header, an init region with all global and form variables, a functions region and one region per system, with the same AFAS region in all AFAS tasks.
- Changed the AD update to one `Set-ADUser` call for UPN and mail, which stops on an error.
- Changed the datasource scripts to the same structure as the task script.
- Changed the uniqueness validation to skip the AD search when nothing has to be validated.
- Changed the uniqueness validation to return Invalid when the UPN or email is not changed, is empty, or when no change is selected, like the Entra ID version. The comparison is case-sensitive, so a change of only the casing is allowed.
- Changed the comparison with the current AFAS values to be case-sensitive, so a change of only the casing is sent to AFAS.

### Fixed
- The uniqueness validation did not detect a conflicting `ProxyAddresses` value, because `ProxyAddresses` was not retrieved and an undefined variable was compared.
- The AD lookup datasource logged an undefined search query.

## [3.0.1] - 2026-11-17

### Fixed

- Boolean values (`blnMail`, `blnUPN`) are now checked for null or empty before `[System.Convert]::ToBoolean()`, so a switch that was not touched in the form no longer causes an error

## [3.0.0] - 2026-09-29

### Changed
- Changed authentication to OAuth client credentials (breaking: `AFASToken` global variable replaced by `AFASClientId` and `AFASClientSecret`)

## [2.0.3] - 2026-08-11

### Fixed
- `ProxyAddresses` were overwritten instead of updated.

## [2.0.2] - 2026-08-05

### Fixed
- Fixed error where boolean was `null` in tasks

## [2.0.1] - 2026-07-29

### Fixed
- Regex validation fixed from `^Valid:[\\s\\S]*` to `^Valid[\\s\\S]*`

## [2.0.0] - 2026-03-10

### Added

- Added Active Directory uniqueness validation for UPN and email, including checks against `ProxyAddresses`.
- Added delegated form options to independently update Email and/or User Principal Name.
- Added AFAS User update logic (`KnUser`) for `EmAd` and `Upn`.

### Changed

- Changed AD lookup filtering:
  - Search by `Name`, `DisplayName`, `UserPrincipalName`, and `mail`
  - Use semicolon-separated OU values in `ADusersSearchOU`
- Changed delegated form task to use `$form.gridUsers` object values directly and update AD by `ObjectGuid`.
- Changed AFAS update flow to:
  - Update AFAS Employee (`KnEmployee`) for `EmAd`
  - Update AFAS User (`KnUser`) for `EmAd` and `Upn`
- Changed AD email update behavior to normalize and replace primary `SMTP:` proxy address.
- Updated datasource naming to the current standardized pattern.
- Updated README to align with current connector behavior and setup requirements.

### Removed

- Removed legacy assumptions for single-field update behavior by introducing toggle-based updates for UPN and Email.

## [1.0.0] - 02-10-2023

Initial release
