#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# The pinned GenieX CLI for the Windows ARM64 bundle (CON301): the setup's SHA-256 is checked before it runs, and the notices are checked before they are copied beside it. The Linux twin is linux/scripts/06-packaging/install-geniex-cli.sh.

Import-Module (Join-Path $PSScriptRoot 'WindowsScripts.Shared.psm1') -Force

function Get-GeniexPins {
    param([Parameter(Mandatory)][string]$PinsPath)
    $plain = Get-ANTfrastructurePin -Name GENIEX_VERSION -VersionsEnvPath $PinsPath
    if ($plain -notmatch '^\d+\.\d+\.\d+$') {
        throw "GENIEX_VERSION '$plain' is not a plain X.Y.Z version such as 0.12.2"
    }
    # The release tag carries the v that versions.env leaves off for Renovate.
    $pins = [pscustomobject]@{
        Version       = "v$plain"
        SetupSha256   = Get-ANTfrastructurePin -Name GENIEX_WINDOWS_ARM64_SETUP_SHA256 -VersionsEnvPath $PinsPath
        LicenseSha256 = Get-ANTfrastructurePin -Name GENIEX_LICENSE_SHA256 -VersionsEnvPath $PinsPath
        NoticeSha256  = Get-ANTfrastructurePin -Name GENIEX_NOTICE_SHA256 -VersionsEnvPath $PinsPath
    }
    foreach ($key in 'GENIEX_WINDOWS_ARM64_SETUP_SHA256', 'GENIEX_LICENSE_SHA256', 'GENIEX_NOTICE_SHA256') {
        $field = @{ GENIEX_WINDOWS_ARM64_SETUP_SHA256 = 'SetupSha256'; GENIEX_LICENSE_SHA256 = 'LicenseSha256'; GENIEX_NOTICE_SHA256 = 'NoticeSha256' }[$key]
        if ($pins.$field -cnotmatch '^[0-9a-f]{64}$') { throw "$key '$($pins.$field)' is not a lowercase SHA-256 digest" }
    }
    return $pins
}

function Get-GeniexUrls {
    param([Parameter(Mandatory)][string]$Version)
    [pscustomobject]@{
        Setup   = "https://github.com/qualcomm/GenieX/releases/download/$Version/geniex-cli-setup-windows-arm64-$Version.exe"
        License = "https://raw.githubusercontent.com/qualcomm/GenieX/$Version/LICENSE"
        Notice  = "https://raw.githubusercontent.com/qualcomm/GenieX/$Version/NOTICE"
    }
}

function Install-GeniexCliSetup {
    # $Setup is geniex-cli-setup-windows-arm64-<tag>.exe, already downloaded; nothing runs before its digest matches.
    param([Parameter(Mandatory)][string]$Setup, [Parameter(Mandatory)][string]$Sha256, [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string]$Destination, [string]$LogPath = (Join-Path ([IO.Path]::GetTempPath()) 'geniex-cli-setup.log'))
    Assert-FileSha256 -Path $Setup -Expected $Sha256 -Label 'GenieX setup' -PinName GENIEX_WINDOWS_ARM64_SETUP_SHA256
    # Inno Setup: no UI, no restart; /DIR pins the install folder instead of the per-user default under LOCALAPPDATA.
    $dirArg = if ($Destination -match '\s') { "/DIR=`"$Destination`"" } else { "/DIR=$Destination" }
    $process = Start-Process -FilePath $Setup -Wait -PassThru `
        -ArgumentList @('/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/SP-', $dirArg, "/LOG=$LogPath")
    if ($process.ExitCode -ne 0) { throw "GenieX setup exited $($process.ExitCode); its log is $LogPath" }
    $exe = Join-Path $Destination 'geniex.exe'
    if (-not (Test-Path -LiteralPath $exe)) { throw "GenieX setup installed no $exe" }
    # The CLI also prints the QAIRT runtime and the llama.cpp hash; only the pinned CLI version is required.
    $report = (& $exe --version 2>&1) -join "`n"
    if ($report -notmatch [regex]::Escape($Version)) { throw "geniex.exe reports '$report', the pin is $Version" }
    return $exe
}

function Copy-GeniexNotices {
    # $Texts maps LICENSE and NOTICE to @(<downloaded file>, <pinned sha256>); all are checked before any is copied.
    param([Parameter(Mandatory)][string]$Destination, [Parameter(Mandatory)][hashtable]$Texts)
    foreach ($name in 'LICENSE', 'NOTICE') {
        Assert-FileSha256 -Path $Texts[$name][0] -Expected $Texts[$name][1] -Label "GenieX $name" -PinName "GENIEX_${name}_SHA256"
    }
    New-Item -ItemType Directory -Path $Destination -Force | Out-Null
    foreach ($name in 'LICENSE', 'NOTICE') { Copy-Item -LiteralPath $Texts[$name][0] -Destination (Join-Path $Destination $name) -Force }
}

Export-ModuleMember -Function Get-GeniexPins, Get-GeniexUrls, Install-GeniexCliSetup, Copy-GeniexNotices
