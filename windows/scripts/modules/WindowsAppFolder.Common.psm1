#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# The caller also imports WindowsBuild.Common and WindowsMsix.Signing, whose commands WindowsMsix.Common finds only there; see docs/msi-packages.md
Set-StrictMode -Version Latest
foreach ($sibling in 'WindowsScripts.Shared', 'WindowsMsix.Common', 'WindowsMsix.Signing', 'WindowsCrossBundle.Common', 'WindowsMsiLicense.Common', 'WindowsMsvcRuntimeNotice.Common') {
    Import-Module (Join-Path $PSScriptRoot "$sibling.psm1") -DisableNameChecking -ErrorAction Stop
}

function New-AppInstallerPlan {
    <#
    .SYNOPSIS
        What one app's packages share: the folder they pack, their maker, arch, output and scratch paths, and the folder's licence texts.
    .PARAMETER OutBase
        The installers' path without extension: the MSI lands at OutBase.msi, the MSIX at OutBase.msix.
    .PARAMETER LicenseFile
        The project's LICENSE, which the MSI installs as License.rtf.
    #>
    param(
        [Parameter(Mandatory)][string]$AppDir,
        [Parameter(Mandatory)][string]$Manufacturer,
        [Parameter(Mandatory)][ValidateSet('x64', 'arm64')][string]$Arch,
        [Parameter(Mandatory)][string]$OutBase,
        [Parameter(Mandatory)][string]$WorkDir,
        [Parameter(Mandatory)][string]$LicenseFile
    )
    $text = Get-LicenseTextTable -Root $AppDir
    if ($text.Count -eq 0) { throw "$AppDir carries no licence text, so no package of it would" }
    return [pscustomobject]@{
        AppDir = $AppDir; Manufacturer = $Manufacturer; Arch = $Arch; WorkDir = $WorkDir; LicenseFile = $LicenseFile
        Msi = "$OutBase.msi"; Msix = "$OutBase.msix"; Fragment = Join-Path $WorkDir 'msi-payload-files.wxs'; Text = $text; MsiRoot = 'APPLICATIONFOLDER'
    }
}

function New-AppMsi {
    <#
    .SYNOPSIS
        The plan's MSI from the hub's frame: its shortcut starts -ExeName, and every other file of the app folder comes along.
    .PARAMETER WixVariables
        The product's facts, such as its UpgradeCode; docs/msi-packages.md lists them.
    #>
    param(
        [Parameter(Mandatory)]$Context,
        [Parameter(Mandatory)]$Plan,
        [Parameter(Mandatory)][string]$ExeName,
        [Parameter(Mandatory)][string]$ProductName,
        [Parameter(Mandatory)][string]$Version,
        [string[]]$Extensions = @('WixToolset.UI.wixext'),
        [hashtable]$WixVariables = @{}
    )
    $exe = Join-Path $Plan.AppDir $ExeName
    if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) { throw "no $ExeName in $($Plan.AppDir)" }
    # Assert-AppInstallerLicense looks the texts up below this folder.
    if ($WixVariables['FolderId']) { $Plan.MsiRoot = $WixVariables['FolderId'] }
    $payloadFiles = @(Get-WixPayloadFile -Root $Plan.AppDir -ExeSource $exe)
    Invoke-MsiPackage -Context $Context -LicenseFile $Plan.LicenseFile -ProductName $ProductName -Manufacturer $Plan.Manufacturer `
        -ExeSource $exe -Version $Version -OutFile $Plan.Msi -Arch $Plan.Arch -PayloadFiles $payloadFiles -FragmentPath $Plan.Fragment `
        -Extensions $Extensions -WixVariables $WixVariables | Out-Null
    Write-Host "wrote $($Plan.Msi) ($([math]::Round((Get-Item -LiteralPath $Plan.Msi).Length / 1MB)) MB, $($payloadFiles.Count + 1) files)"
}

function New-AppMsix {
    <#
    .SYNOPSIS
        The plan's MSIX, signed with -Pfx or else a throwaway test certificate whose .cer lands beside it; throws unless -Publisher signed it.
    .PARAMETER Version
        Four fields, as an MSIX version must have.
    .PARAMETER Publisher
        The subject of the signing certificate; without it, CN= and the plan's maker.
    .PARAMETER Pfx
        Its password is in MSIX_PFX_PASSWORD.
    .PARAMETER TokenMap
        Further __TOKEN__ values the manifest template reads, such as the identity name.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingConvertToSecureStringWithPlainText', '', Justification = 'a throwaway password for the per-build test certificate')]
    param(
        [Parameter(Mandatory)]$Context,
        [Parameter(Mandatory)]$Plan,
        [Parameter(Mandatory)][string]$ManifestTemplate,
        [Parameter(Mandatory)][string]$LogoPath,
        [Parameter(Mandatory)][ValidatePattern('^\d+\.\d+\.\d+\.\d+$')][string]$Version,
        [string]$Publisher = '',
        [string]$Pfx = '',
        [hashtable]$TokenMap = @{}
    )
    if (-not $Publisher) { $Publisher = "CN=$($Plan.Manufacturer)" }
    $signing = Join-Path $Plan.WorkDir 'msix-signing'
    $stage = Join-Path $Plan.WorkDir 'msix-stage'
    Initialize-BuildDirectory -Path @($signing, $stage) -Empty
    $passwordBefore = $env:MSIX_PFX_PASSWORD
    try {
        if ($Pfx) {
            Copy-Item -LiteralPath $Pfx -Destination $signing
        } else {
            $env:MSIX_PFX_PASSWORD = [Guid]::NewGuid().ToString('N')
            $null = New-TestSigningCertificate -Subject $Publisher -PfxPath (Join-Path $signing 'test.pfx') `
                -CerPath ($Plan.Msix -replace '\.msix$', '-testcert.cer') -Password (ConvertTo-SecureString $env:MSIX_PFX_PASSWORD -AsPlainText -Force)
        }
        Invoke-MsixPackage -Context $Context -StagingDir $stage -ManifestTemplatePath $ManifestTemplate `
            -TokenMap ($TokenMap + @{ '__PUBLISHER__' = $Publisher; '__VERSION__' = $Version; '__ARCH__' = $Plan.Arch }) `
            -ResourcesDir $Plan.AppDir -LogoPath $LogoPath -OutputPath $Plan.Msix -SigningRoot $signing `
            -RequireSignature -SignerSubject $Publisher | Out-Null
    } finally {
        $env:MSIX_PFX_PASSWORD = $passwordBefore
        Remove-Item -LiteralPath $signing -Recurse -Force -ErrorAction SilentlyContinue
    }
    Write-Host "wrote $($Plan.Msix) ($([math]::Round((Get-Item -LiteralPath $Plan.Msix).Length / 1MB)) MB), signed by $Publisher"
}

function Assert-AppInstallerLicense {
    <#
    .SYNOPSIS
        Fails unless a finished MSI, MSIX or ZIP carries every licence text of the app folder, and the Visual C++ runtime's when it ships that.
    .PARAMETER Prefix
        The folder a ZIP holds the app in, such as 'app-1.0/'.
    #>
    param([Parameter(Mandatory)]$Plan, [Parameter(Mandatory)][string]$Path, [string]$Prefix = '')
    Assert-PackageMsvcRuntimeNotice -Path $Path -RedistText (Join-Path $Plan.AppDir 'licenses/msvc-runtime/Redist.txt')
    Assert-PackageLicenses -Path $Path -Text $Plan.Text -Prefix $Prefix -MsiRoot $Plan.MsiRoot
}

Export-ModuleMember -Function New-AppInstallerPlan, New-AppMsi, New-AppMsix, Assert-AppInstallerLicense
