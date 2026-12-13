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
    param(
        # geniex-cli-setup-windows-arm64-<version>.exe, already downloaded.
        [Parameter(Mandatory)][string]$Setup,
        [Parameter(Mandatory)][string]$Sha256,
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string]$Destination,
        [string]$LogPath = (Join-Path ([IO.Path]::GetTempPath()) 'geniex-cli-setup.log')
    )
    if (-not (Test-FileSha256 -Path $Setup -Expected $Sha256)) {
        $actual = (Get-FileHash -Algorithm SHA256 -LiteralPath $Setup).Hash
        throw "GenieX setup $Setup has SHA-256 $actual, the pin is $Sha256"
    }
    # Inno Setup: no UI, no restart; /DIR pins the install folder instead of the per-user default under LOCALAPPDATA.
    $dirArg = if ($Destination -match '\s') { "/DIR=`"$Destination`"" } else { "/DIR=$Destination" }
    $arguments = @('/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/SP-', $dirArg, "/LOG=$LogPath")
    $process = Start-Process -FilePath $Setup -ArgumentList $arguments -Wait -PassThru
    if ($process.ExitCode -ne 0) { throw "GenieX setup exited $($process.ExitCode); its log is $LogPath" }
    $exe = Join-Path $Destination 'geniex.exe'
    if (-not (Test-Path -LiteralPath $exe)) { throw "GenieX setup installed no $exe" }
    # The release's own check: the CLI, the QAIRT runtime and the llama.cpp hash print here. Only the pinned CLI version is required.
    $report = (& $exe --version 2>&1) -join "`n"
    if ($report -notmatch [regex]::Escape($Version)) { throw "geniex.exe reports '$report', the pin is $Version" }
    return $exe
}

function Copy-GeniexNotices {
    param(
        [Parameter(Mandatory)][string]$Destination,
        [Parameter(Mandatory)][string]$License,
        [Parameter(Mandatory)][string]$LicenseSha256,
        [Parameter(Mandatory)][string]$Notice,
        [Parameter(Mandatory)][string]$NoticeSha256
    )
    if (-not (Test-FileSha256 -Path $License -Expected $LicenseSha256)) { throw "GenieX LICENSE $License is not the pinned file" }
    if (-not (Test-FileSha256 -Path $Notice -Expected $NoticeSha256)) { throw "GenieX NOTICE $Notice is not the pinned file" }
    New-Item -ItemType Directory -Path $Destination -Force | Out-Null
    Copy-Item -LiteralPath $License -Destination (Join-Path $Destination 'LICENSE') -Force
    Copy-Item -LiteralPath $Notice -Destination (Join-Path $Destination 'NOTICE') -Force
}

Export-ModuleMember -Function Get-GeniexPins, Get-GeniexUrls, Install-GeniexCliSetup, Copy-GeniexNotices
