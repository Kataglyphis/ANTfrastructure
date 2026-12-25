#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
    Builds one stand-in for each kind of product from the hub's MSI frame with the real WiX, and checks the rows of its tables.
.DESCRIPTION
    The kinds are an app with extras, a tool whose first MSI had other names, and a Python app. See docs/msi-packages.md.
.PARAMETER Install
    Also installs each stand-in over an older build and over one of its own version, on a throwaway Windows only.
.PARAMETER WixPath
    The wix to build with; default: the one in WIX or on PATH.
#>
[CmdletBinding()]
param([switch]$Install, [string]$WixPath = '')

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
foreach ($name in 'WindowsBuild.Common', 'WindowsMsix.Common', 'WindowsPythonApp.Common', 'WindowsMsiLicense.Common', 'WindowsPackageInstall.Common') {
    Import-Module (Join-Path $PSScriptRoot "..\modules\$name.psm1") -DisableNameChecking
}
Import-Module (Join-Path $PSScriptRoot 'TestHarness.psm1') -Function Invoke-InTestDir, Write-TestFileTree -DisableNameChecking

$script:Maker = 'Kataglyphis'
# A Windows without the firewall service, such as a container, installs too and gets no rule.
$script:FirewallTrace = @(if ((Get-Service -Name MpsSvc -ErrorAction SilentlyContinue)?.Status -eq 'Running') { 'firewall' })
# An installed copy is replaced, and keeps the features its user chose, only while the ids and names in these rows stay.
$script:Products = @(
    @{
        Name = 'Frame App'; Trace = @('menu folder', 'logon', 'HKLM') + $script:FirewallTrace
        Extensions = 'WixToolset.UI.wixext', 'WixToolset.Firewall.wixext'
        Facts = @{
            UpgradeCode = '{0B0F4F6E-7C5D-4B0E-9A53-6C1E5B1B7A11}'; HelpLink = 'https://example.invalid/help'
            PageUrl = 'http://localhost:8080/'; Extras = (Join-Path $PSScriptRoot 'msi-frame-extras.wxi')
        }
        Rows = @(
            'Component Exe | {211C8721-FDD9-50DC-A00F-FFB93722388B} | APPLICATIONFOLDER'
            'Component License | {CFA1BDC8-683B-5FDD-AD96-A83DAA0CFB19} | APPLICATIONFOLDER'
            'Component StartAtLogon | {63C53B91-39B1-5271-9E1C-C1796036589F} | StartupFolder'
            'Component StartMenu | {FE314C36-5A39-5413-A288-A4FB7EA7D874} | ApplicationProgramsFolder'
            'CustomAction SetARPINSTALLLOCATION | [APPLICATIONFOLDER]'
            'Feature Main |  | APPLICATIONFOLDER | 24'
            'Feature StartAtLogonFeature | Main |  | 0'
            'Feature StartMenuFeature | Main |  | 0'
            'File app.exe'
            'File LICENSE'
            'File License.rtf'
            'File xzd89alo.dll|a & b.dll'
            'InstallExecuteSequence RemoveExistingProducts | 1401'
            'InstallExecuteSequence SetARPINSTALLLOCATION | 1001'
            'Media #cab1.cab'
            'Property ALLUSERS | 1'
            'Property ARPHELPLINK | https://example.invalid/help'
            'Property ARPPRODUCTICON | Product.ico'
            'Property ProductLanguage | 1033'
            'Registry 2 | Software\Kataglyphis\Frame App | StartAtLogon | StartAtLogon'
            'Registry 2 | Software\Kataglyphis\Frame App | StartMenu | StartMenu'
            'RemoveFile StartMenu | ApplicationProgramsFolder | 2'
            'Shortcut AppShortcut | ApplicationProgramsFolder | StartMenu | [!exe0] |  | 1 | APPLICATIONFOLDER | Product.ico'
            'Shortcut StartMenuPage | ApplicationProgramsFolder | StartMenu | [WindowsFolder]explorer.exe | http://localhost:8080/ |  |  | Product.ico'
            'Shortcut StartupApp | StartupFolder | StartAtLogon | [!exe0] |  | 7 | APPLICATIONFOLDER | Product.ico'
            'Upgrade {0B0F4F6E-7C5D-4B0E-9A53-6C1E5B1B7A11} | 1033 | 2 | WIX_DOWNGRADE_DETECTED'
            'Upgrade {0B0F4F6E-7C5D-4B0E-9A53-6C1E5B1B7A11} | 1033 | 513 | WIX_UPGRADE_DETECTED'
            'Wix5FirewallException Frame App (private networks) | [#exe0] | Exe'
        )
    }
    @{
        Name = 'Frame Tool'; Trace = 'menu folder', 'HKCU'
        Extensions = @('WixToolset.UI.wixext')
        Facts = @{
            UpgradeCode = '{3C8B0E1D-52A7-4E0C-8E0B-0D3A5B8E2F22}'; UpgradeSchedule = 'afterInstallInitialize'; KeyRoot = 'HKCU'; KeyValue = 'installed'
            FeatureId = 'Binaries'; MenuFeatureId = 'StartMenu'; ExeComponent = 'binary0'; MenuComponent = 'ApplicationShortcut'; ShortcutId = 'ApplicationStartMenuShortcut'
            ShortcutArguments = 'gui'; ShortcutShow = 'maximized'
        }
        Rows = @(
            'Component ApplicationShortcut | {D6E77C18-AF53-509B-BF22-9E00610B829E} | ApplicationProgramsFolder'
            'Component binary0 | {4989E883-7A33-5780-B562-69ED93DED848} | APPLICATIONFOLDER'
            'Component License | {56EF8EEC-FC36-5617-B1BA-EC734A5A79EF} | APPLICATIONFOLDER'
            'CustomAction SetARPINSTALLLOCATION | [APPLICATIONFOLDER]'
            'Feature Binaries |  | APPLICATIONFOLDER | 24'
            'Feature StartMenu | Binaries |  | 0'
            'File app.exe'
            'File LICENSE'
            'File License.rtf'
            'File xzd89alo.dll|a & b.dll'
            'InstallExecuteSequence RemoveExistingProducts | 1501'
            'InstallExecuteSequence SetARPINSTALLLOCATION | 1001'
            'Media #cab1.cab'
            'Property ALLUSERS | 1'
            'Property ARPPRODUCTICON | AppIcon.exe'
            'Property ProductLanguage | 1033'
            'Registry 1 | Software\Kataglyphis\Frame Tool | installed | ApplicationShortcut'
            'RemoveFile ApplicationShortcut | ApplicationProgramsFolder | 2'
            'Shortcut ApplicationStartMenuShortcut | ApplicationProgramsFolder | ApplicationShortcut | [!exe0] | gui | 3 | APPLICATIONFOLDER | '
            'Upgrade {3C8B0E1D-52A7-4E0C-8E0B-0D3A5B8E2F22} | 1033 | 2 | WIX_DOWNGRADE_DETECTED'
            'Upgrade {3C8B0E1D-52A7-4E0C-8E0B-0D3A5B8E2F22} | 1033 | 513 | WIX_UPGRADE_DETECTED'
        )
    }
    @{
        Name = 'Frame Python'; Trace = 'menu', 'HKLM', 'PATH'
        App = @{
            name = 'Frame Python'; publisher = $script:Maker; scripts = @('app'); homepage = 'https://example.invalid/app'
            msi_upgrade_code = '{8F1D2A64-0B3E-4C59-B7A8-2E6C9D4F1C33}'
        }
        Rows = @(
            'Component Exe | {4B99BF01-7C8F-563F-B943-DCBA8F509539} | INSTALLFOLDER'
            'Component PathEntry | {AED74C22-D9EB-5C10-B72B-F1050D645F1A} | INSTALLFOLDER'
            'Component StartMenuShortcut | {E39B2A56-C874-5178-9D21-3F5A5C625672} | ProgramMenuFolder'
            'CustomAction SetARPINSTALLLOCATION | [INSTALLFOLDER]'
            'Environment =-*PATH | [~];[INSTALLFOLDER] | PathEntry'
            'Feature Main |  | INSTALLFOLDER | 24'
            'File app.exe'
            'File LICENSE'
            'File oy0vvvdo.dll|a & b.dll'
            'InstallExecuteSequence RemoveExistingProducts | 1401'
            'InstallExecuteSequence SetARPINSTALLLOCATION | 1001'
            'Media #cab1.cab'
            'Property ALLUSERS | 1'
            'Property ARPPRODUCTICON | Product.ico'
            'Property ARPURLINFOABOUT | https://example.invalid/app'
            'Property ProductLanguage | 0'
            'Registry 2 | Software\Kataglyphis\Frame Python | PathEntry | PathEntry'
            'Registry 2 | Software\Kataglyphis\Frame Python | StartMenuShortcut | StartMenuShortcut'
            'Shortcut AppShortcut | ProgramMenuFolder | StartMenuShortcut | [INSTALLFOLDER]app.exe |  | 1 | INSTALLFOLDER | Product.ico'
            'Upgrade {8F1D2A64-0B3E-4C59-B7A8-2E6C9D4F1C33} |  | 2 | WIX_DOWNGRADE_DETECTED'
            'Upgrade {8F1D2A64-0B3E-4C59-B7A8-2E6C9D4F1C33} |  | 513 | WIX_UPGRADE_DETECTED'
        )
    }
)

function New-StandInMsi([string]$Folder, [hashtable]$Product, [string]$Version, [string]$Name) {
    $common = @{
        Context = New-BuildContext -Workspace $Folder -LogDir "$Folder\logs"; Version = $Version; Arch = 'x64'
        FragmentPath = "$Folder\payload.wxs"; OutFile = "$Folder\$Name.msi"; WixPath = $WixPath
    }
    if ($Product.ContainsKey('App')) { return New-PythonAppMsi @common -Bundle "$Folder\app" -App $Product.App -IconPath "$Folder\app.ico" }
    $facts = $Product.Facts + $(if ($Product.Facts.ContainsKey('Extras')) { @{ IconFile = "$Folder\app.ico" } } else { @{} })
    $exe = "$Folder\app\app.exe"
    return Invoke-MsiPackage @common -ProductName $Product.Name -Manufacturer $script:Maker -ExeSource $exe -LicenseFile "$Folder\app\LICENSE" `
        -PayloadFiles @(Get-WixPayloadFile -Root "$Folder\app" -ExeSource $exe) -Extensions $Product.Extensions -WixVariables $facts
}

# What identifies the product and its features to Windows Installer, and what an install writes.
function Get-MsiFrameRow([string]$Msi) {
    $tables = [ordered]@{
        Upgrade = '`UpgradeCode`, `Language`, `Attributes`, `ActionProperty`'; Feature = '`Feature`, `Feature_Parent`, `Directory_`, `Attributes`'
        Component = '`Component`, `ComponentId`, `Directory_`'; Registry = '`Root`, `Key`, `Name`, `Component_`'; RemoveFile = '`Component_`, `DirProperty`, `InstallMode`'
        Shortcut = '`Shortcut`, `Directory_`, `Component_`, `Target`, `Arguments`, `ShowCmd`, `WkDir`, `Icon_`'; Environment = '`Name`, `Value`, `Component_`'
        Property = '`Property`, `Value`'; CustomAction = '`Action`, `Target`'; InstallExecuteSequence = '`Action`, `Sequence`'
        Wix5FirewallException = '`Name`, `Program`, `Component_`'; File = '`FileName`'; Media = '`Cabinet`'
    }
    # Payload components are named by a running number, and WiX adds properties and actions of its own.
    $other = '^(Component payload|(Property|CustomAction|InstallExecuteSequence) (?!ALLUSERS|ProductLanguage|(Set)?ARP|RemoveExistingProducts))'
    $present = @(Get-MsiRow -Path $Msi -Query 'SELECT `Name` FROM `_Tables`' | ForEach-Object { $_[0] })
    foreach ($table in $tables.Keys | Where-Object { $_ -cin $present }) {
        Get-MsiRow -Path $Msi -Query "SELECT $($tables[$table]) FROM ``$table``" | ForEach-Object { "$table $($_ -join ' | ')" } | Where-Object { $_ -cnotmatch $other }
    }
}

function Assert-MsiFrameRow([string]$Msi, [hashtable]$Product) {
    $difference = @(Compare-Object -CaseSensitive -ReferenceObject $Product.Rows -DifferenceObject @(Get-MsiFrameRow $Msi) |
            ForEach-Object { "$($_.SideIndicator -replace '<=', 'gone:' -replace '=>', 'new: ') $($_.InputObject)" })
    if ($difference) { throw "The frame changed the MSI of $($Product.Name):`n$($difference -join "`n")" }
    Write-Host "$($Product.Name): its MSI has every row it should"
}

# The entries of the machine's PATH: those of an installed stand-in, whose folder Assert-MsiInstall names so, and all others.
function Get-MachinePath {
    return ([Environment]::GetEnvironmentVariable('Path', 'Machine') -split ';').Where({ $_ }).Where({ $_ -like '*\msi install *' }, 'Split')
}

# What an installed stand-in shows outside its folder, under the names of $Product.Trace.
function Get-StandInTrace([string]$Name) {
    $programs = "$env:ProgramData\Microsoft\Windows\Start Menu\Programs"
    $places = [ordered]@{
        'menu folder' = "$programs\$Name\$Name.lnk"; menu = "$programs\$Name.lnk"; logon = "$programs\StartUp\$Name.lnk"
        HKLM = "HKLM:\Software\$script:Maker\$Name"; HKCU = "HKCU:\Software\$script:Maker\$Name"
    }
    foreach ($place in $places.Keys) { if (Test-Path -LiteralPath $places[$place]) { $place } }
    $own, $others = Get-MachinePath
    $own | ForEach-Object { 'PATH' }
    if (($others -join ';') -cne $script:OtherPath) { 'other changes to PATH' }
    if ($script:FirewallTrace -and (Get-NetFirewallRule -DisplayName "$Name (*" -ErrorAction SilentlyContinue)) { 'firewall' }
}

function Assert-StandInTrace([string]$Name, [string[]]$Trace, [string]$When) {
    $found = @(Get-StandInTrace $Name)
    if (($found | Sort-Object) -join ', ' -ne (($Trace | Sort-Object) -join ', ')) { throw "$Name $When shows '$($found -join ', ')', not '$($Trace -join ', ')'" }
}

function Assert-DowngradeRefused([string]$Msi, [string]$Name) {
    $log = "$Msi.log"
    $answer = try { Invoke-Msiexec -ArgumentList '/i', "`"$Msi`"" -Log $log 6>$null; 'installed it' } catch { $_.Exception.Message }
    if ($answer -notmatch ' exited 1603; ' -or -not (Select-String -LiteralPath $log -SimpleMatch "A newer version of $Name is already installed." -Quiet)) {
        throw "An older $Name was not refused as one: msiexec $answer"
    }
}

function Test-StandInUpgrade([hashtable]$Product, [string]$Old, [string]$New, [string]$Rebuilt) {
    $script:OtherPath = (Get-MachinePath)[1] -join ';'
    Assert-StandInTrace -Name $Product.Name -Trace @() -When 'before its install'
    Assert-MsiInstall -Msi $New -PreviousMsi $Old -Check {
        Assert-StandInTrace -Name $Product.Name -Trace $Product.Trace -When 'after an upgrade'
        Assert-DowngradeRefused -Msi $Old -Name $Product.Name
    }
    Assert-MsiInstall -Msi $Rebuilt -PreviousMsi $New -Check { Assert-StandInTrace -Name $Product.Name -Trace $Product.Trace -When 'after another build of its version' }
    Assert-StandInTrace -Name $Product.Name -Trace @() -When 'after its removal'
}

foreach ($product in $script:Products) {
    Invoke-InTestDir -Prefix 'msi-frame-' -Body {
        param($folder)
        Write-TestFileTree -Root $folder -Files @{ 'app.ico' = 'icon'; 'app/app.exe' = 'program'; 'app/LICENSE' = "MIT License`n"; 'app/lib/a & b.dll' = 'library' }
        $old = New-StandInMsi -Folder $folder -Product $product -Version '1.0.0' -Name 'old'
        $new = New-StandInMsi -Folder $folder -Product $product -Version '1.1.0' -Name 'new'
        Assert-MsiFrameRow -Msi $new -Product $product
        if ($Install) { Test-StandInUpgrade -Product $product -Old $old -New $new -Rebuilt (New-StandInMsi -Folder $folder -Product $product -Version '1.1.0' -Name 'rebuilt') }
    }
}
Write-Host "The hub's MSI frame passed for $($script:Products.Count) kinds of product$(if ($Install) { ', upgrades included' })."
