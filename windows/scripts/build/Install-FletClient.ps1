#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Flet's desktop and web client from its client/ sources on the image's Flutter, core controls only: the Windows twin of 06-packaging/install-flet-client.sh. windows/Dockerfile's final RUN runs it.
[CmdletBinding()]
param(
    [ValidateSet('amd64', 'arm64')][string]$Arch = 'amd64',
    # The app venv's interpreter in the image; the trim needs only the standard library.
    [string]$Python = 'python',
    [string]$Destination = 'C:\opt\flet-client',
    [string]$TrimScript = (Join-Path $PSScriptRoot '../../../linux/scripts/06-packaging/flet-client-trim.py'),
    [string]$LockFile = (Join-Path $PSScriptRoot '../../../linux/scripts/06-packaging/flet-client.pubspec.lock'),
    [string]$VersionsEnvPath = (Join-Path $PSScriptRoot '../../../linux/scripts/01-core/versions.env')
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '../modules/WindowsScripts.Shared.psm1') -Force
Import-Module (Join-Path $PSScriptRoot '../modules/WindowsTargetArch.Common.psm1') -Force

function Get-FletHostArchitecture {
    return [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()
}

# Flutter cannot cross-build Windows arm64 (flutter/flutter#62597), so the client builds only on its own host.
function Get-FletClientTarget {
    param([Parameter(Mandatory)][string]$Arch)
    $hostArch = @{ amd64 = 'X64'; arm64 = 'Arm64' }[$Arch]
    if (-not $hostArch) { throw "no Windows Flet client for '$Arch'" }
    $running = Get-FletHostArchitecture
    if ($running -ne $hostArch) { throw "the $Arch client builds only on a $hostArch host; this one is $running" }
    return [pscustomobject]@{ Arch = $Arch; PeMachine = [uint16](Get-PeMachineType -Arch $Arch); HostArchitecture = $hostArch }
}

# The pins and the Flutter root the image bakes into its environment.
function Get-FletBuildInputs {
    param([Parameter(Mandatory)][string]$VersionsEnvPath)
    if (-not $env:FLUTTER_BIN) { throw 'FLUTTER_BIN is not set; the base image bakes it (windows/Dockerfile.base)' }
    return [pscustomobject]@{
        Version = Get-ANTfrastructurePin -Name 'FLET_BUILD_VERSION' -VersionsEnvPath $VersionsEnvPath
        Sha256 = Get-ANTfrastructurePin -Name 'FLET_CLIENT_SOURCE_SHA256' -VersionsEnvPath $VersionsEnvPath
        FlutterBin = $env:FLUTTER_BIN
    }
}

# Read, not run: a first `flutter --version` may download the SDK's tools.
function Get-FlutterFrameworkVersion {
    param([Parameter(Mandatory)][string]$FlutterBin)
    $record = Get-Content -Raw -LiteralPath (Join-Path (Join-Path $FlutterBin 'cache') 'flutter.version.json') | ConvertFrom-Json
    return [string]$record.frameworkVersion
}

# PSNativeCommandUseErrorActionPreference is off in the image, so the exit code is checked here.
function Invoke-FletFlutter {
    param([Parameter(Mandatory)][string]$Flutter, [Parameter(Mandatory)][string]$ClientDir, [Parameter(Mandatory)][string[]]$Arguments)
    Push-Location -LiteralPath $ClientDir
    try {
        & $Flutter --suppress-analytics @Arguments
        if ($LASTEXITCODE -ne 0) { throw "flutter $($Arguments -join ' ') failed (exit $LASTEXITCODE)" }
    } finally { Pop-Location }
}

function Invoke-FletTrim {
    param([Parameter(Mandatory)][string]$Python, [Parameter(Mandatory)][string]$TrimScript, [Parameter(Mandatory)][string]$ClientDir)
    & $Python -I $TrimScript --client $ClientDir
    if ($LASTEXITCODE -ne 0) { throw "flet-client-trim.py refused $ClientDir (exit $LASTEXITCODE)" }
}

# The archive is checked against its pin before it is unpacked; its names are all valid on Windows.
function Get-FletClientSource {
    param([Parameter(Mandatory)][string]$Version, [Parameter(Mandatory)][string]$Sha256, [Parameter(Mandatory)][string]$WorkDir)
    if ($Sha256 -notmatch '^[0-9A-Fa-f]{64}$') { throw 'FLET_CLIENT_SOURCE_SHA256 is not a 64-hex SHA256: refusing to fetch the source unverified' }
    $archive = Join-Path $WorkDir 'flet.tar.gz'
    Invoke-DownloadWithRetry -Url "https://github.com/flet-dev/flet/archive/refs/tags/v$Version.tar.gz" `
        -DestinationPath $archive -Description "flet $Version source" -ExpectedSha256 $Sha256
    Invoke-SystemTarExtract -Archive $archive -Destination $WorkDir -StripComponents 1
    Remove-Item -LiteralPath $archive -Force
}

# Trims, locks and builds both clients; returns the Release folder that holds flet.exe.
function Build-FletClient {
    param([Parameter(Mandatory)][string]$ClientDir, [Parameter(Mandatory)][string]$Flutter, [Parameter(Mandatory)][string]$Python,
        [Parameter(Mandatory)][string]$TrimScript, [Parameter(Mandatory)][string]$Lock, [Parameter(Mandatory)]$Target)
    Invoke-FletTrim -Python $Python -TrimScript $TrimScript -ClientDir $ClientDir
    # The committed lock carries every hosted package's sha256; pub refuses a download that differs.
    Copy-Item -LiteralPath $Lock -Destination (Join-Path $ClientDir 'pubspec.lock') -Force
    Invoke-FletFlutter -Flutter $Flutter -ClientDir $ClientDir -Arguments 'pub', 'get', '--enforce-lockfile'
    Invoke-FletFlutter -Flutter $Flutter -ClientDir $ClientDir -Arguments 'build', 'windows', '--release'
    Invoke-FletFlutter -Flutter $Flutter -ClientDir $ClientDir -Arguments 'build', 'web', '--wasm', '--release'
    $buildDir = Join-Path $ClientDir 'build'
    $exe = Get-ChildItem -LiteralPath (Join-Path $buildDir 'windows') -Recurse -Filter 'flet.exe' -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Directory.Name -eq 'Release' } | Select-Object -First 1
    if (-not $exe) { throw 'flutter build windows left no Release\flet.exe' }
    if (-not (Test-Path -LiteralPath (Join-Path (Join-Path $buildDir 'web') 'main.dart.wasm') -PathType Leaf)) {
        throw 'flutter build web left no build/web/main.dart.wasm'
    }
    $machine = Get-PeFileMachine -Path $exe.FullName
    if ($machine -ne $Target.PeMachine) { throw ('{0} is PE machine 0x{1:X4}, not 0x{2:X4}' -f $exe.FullName, $machine, $Target.PeMachine) }
    return $exe.Directory.FullName
}

# Replaces the tree in one pass; the lock is the one Build-FletClient staged, so a reviewer reads what pub resolved.
function Publish-FletClient {
    param([Parameter(Mandatory)][string]$ReleaseDir, [Parameter(Mandatory)][string]$ClientDir,
        [Parameter(Mandatory)][string]$Destination, [Parameter(Mandatory)][string]$Stamp)
    Remove-Item -LiteralPath $Destination -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Path (Join-Path $Destination 'windows') -Force | Out-Null
    Copy-Item -Path (Join-Path $ReleaseDir '*') -Destination (Join-Path $Destination 'windows') -Recurse -Force
    Copy-Item -LiteralPath (Join-Path (Join-Path $ClientDir 'build') 'web') -Destination (Join-Path $Destination 'web') -Recurse -Force
    Copy-Item -LiteralPath (Join-Path $ClientDir 'pubspec.lock') -Destination (Join-Path $Destination 'pubspec.lock') -Force
    Set-Content -LiteralPath (Join-Path $Destination 'BUILD') -Value $Stamp -Encoding ascii
}

$target = Get-FletClientTarget -Arch $Arch
$inputs = Get-FletBuildInputs -VersionsEnvPath $VersionsEnvPath
$work = New-TemporaryDirectory -Prefix 'flet-client-'
try {
    Get-FletClientSource -Version $inputs.Version -Sha256 $inputs.Sha256 -WorkDir $work
    $clientDir = Join-Path $work 'client'
    $releaseDir = Build-FletClient -ClientDir $clientDir -Flutter (Join-Path $inputs.FlutterBin 'flutter.bat') -Python $Python `
        -TrimScript $TrimScript -Lock $LockFile -Target $target
    $stamp = "flet=$($inputs.Version) flutter=$(Get-FlutterFrameworkVersion -FlutterBin $inputs.FlutterBin) extensions=none"
    Publish-FletClient -ReleaseDir $releaseDir -ClientDir $clientDir -Destination $Destination -Stamp $stamp
} finally {
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host "OK: Flet client $stamp on $Arch"
