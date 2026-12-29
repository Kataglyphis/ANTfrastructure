#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Flet's desktop and web client from its client/ sources on the image's Flutter, core controls and ANThology's: the Windows twin of 06-packaging/install-flet-client.sh. windows/Dockerfile's final RUN runs it, and New-PythonAppBundle.ps1 for an app with its own ANThology.
[CmdletBinding()]
param(
    [ValidateSet('amd64', 'arm64')][string]$Arch = 'amd64',
    # The app venv's interpreter in the image; the trim needs only the standard library.
    [string]$Python = 'python',
    [string]$Destination = 'C:\opt\flet-client',
    [string]$TrimScript = (Join-Path $PSScriptRoot '../../../linux/scripts/06-packaging/flet-client-trim.py'),
    [string]$LockFile = (Join-Path $PSScriptRoot '../../../linux/scripts/06-packaging/flet-client.pubspec.lock'),
    [string]$VersionsEnvPath = (Join-Path $PSScriptRoot '../../../linux/scripts/01-core/versions.env'),
    [string]$PatchDir = (Join-Path $PSScriptRoot '../patches/flet-plugins'),
    # One app's ANThology checkout: its widgets instead of the pinned commit's, and the desktop client alone.
    [string]$AnthologyTree = '',
    # That app's app.json, whose name and icon the client gets, and the directory its icon is relative to.
    [string]$AppConfig = '',
    [string]$AppRoot = '.'
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '../modules/WindowsScripts.Shared.psm1') -Force
Import-Module (Join-Path $PSScriptRoot '../modules/WindowsTargetArch.Common.psm1') -Force
. (Join-Path $PSScriptRoot 'Save-PinnedTarball.ps1')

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
        AnthologyCommit = Get-ANTfrastructurePin -Name 'ANTHOLOGY_COMMIT' -VersionsEnvPath $VersionsEnvPath
        AnthologySha256 = Get-ANTfrastructurePin -Name 'ANTHOLOGY_SOURCE_SHA256' -VersionsEnvPath $VersionsEnvPath
        FlutterBin = $env:FLUTTER_BIN
    }
}

# Read, not run: a first `flutter --version` may download the SDK's tools.
function Get-FlutterFrameworkVersion {
    param([Parameter(Mandatory)][string]$FlutterBin)
    $record = Get-Content -Raw -LiteralPath (Join-Path (Join-Path $FlutterBin 'cache') 'flutter.version.json') | ConvertFrom-Json
    return [string]$record.frameworkVersion
}

# Output goes to the host and the exit code is checked here: PSNativeCommandUseErrorActionPreference is off.
function Invoke-FletFlutter {
    param([Parameter(Mandatory)][string]$Flutter, [Parameter(Mandatory)][string]$ClientDir, [Parameter(Mandatory)][string[]]$Arguments)
    Push-Location -LiteralPath $ClientDir
    try {
        & $Flutter --suppress-analytics @Arguments | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "flutter $($Arguments -join ' ') failed (exit $LASTEXITCODE)" }
    } finally { Pop-Location }
}

# Output goes to the host, so the trim's lines never become Build-FletClient's return value.
function Invoke-FletTrim {
    param([Parameter(Mandatory)][string]$Python, [Parameter(Mandatory)][string]$TrimScript, [Parameter(Mandatory)][string]$ClientDir, [string[]]$AppArguments = @())
    & $Python -I $TrimScript --client $ClientDir @AppArguments | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "flet-client-trim.py refused $ClientDir (exit $LASTEXITCODE)" }
}

# The release's top folder goes; client/ and packages/ are what the build reads.
function Get-FletClientSource {
    param([Parameter(Mandatory)][string]$Version, [Parameter(Mandatory)][string]$Sha256, [Parameter(Mandatory)][string]$WorkDir)
    Save-PinnedTarball -Url "https://github.com/flet-dev/flet/archive/refs/tags/v$Version.tar.gz" -Sha256 $Sha256 `
        -Destination $WorkDir -StripComponents 1 -Description "flet $Version source"
}

# ANThology goes beside client/: the trim's path dependency points at its packages/anthology_flet.
function Get-AnthologySource {
    param([Parameter(Mandatory)][string]$Commit, [Parameter(Mandatory)][string]$Sha256, [Parameter(Mandatory)][string]$WorkDir)
    $destination = Join-Path $WorkDir 'ANThology'
    New-Item -ItemType Directory -Path $destination -Force | Out-Null
    Save-PinnedTarball -Url "https://github.com/Kataglyphis/ANThology/archive/$Commit.tar.gz" -Sha256 $Sha256 `
        -Destination $destination -StripComponents 1 -Description "ANThology $Commit source"
}

# An app's own checkout in the archive's place, without what no build reads.
function Copy-AnthologyTree {
    param([Parameter(Mandatory)][string]$Tree, [Parameter(Mandatory)][string]$WorkDir)
    if (-not (Test-Path -LiteralPath (Join-Path $Tree 'packages/anthology_flet/pubspec.yaml') -PathType Leaf)) { throw "no packages/anthology_flet in $Tree; is ANThology checked out there?" }
    $destination = Join-Path $WorkDir 'ANThology'
    New-Item -ItemType Directory -Path $destination -Force | Out-Null
    Get-ChildItem -LiteralPath $Tree -Force | Where-Object Name -CNotIn '.git', 'third_party', '.dart_tool', 'build' |
        Copy-Item -Destination $destination -Recurse -Force
}

# The commit the stamp names; the checkout belongs to another user in CI's container.
function Get-AnthologyTreeCommit {
    param([Parameter(Mandatory)][string]$Tree)
    $commit = & git -c safe.directory=* -C $Tree rev-parse --verify HEAD
    if ($LASTEXITCODE -ne 0) { throw "git names no commit of $Tree (exit $LASTEXITCODE)" }
    return [string]$commit
}

# Each patch is <package>-<version>.patch, so a lock bump that moves a patched plugin fails here instead of patching other sources.
function Invoke-FletPluginPatch {
    param([Parameter(Mandatory)][string]$PatchDir, [Parameter(Mandatory)][string]$Lock, [Parameter(Mandatory)][string]$PubCache)
    $lockText = [IO.File]::ReadAllText($Lock)
    foreach ($patch in @(Get-ChildItem -LiteralPath $PatchDir -Filter '*.patch' -File | Sort-Object Name)) {
        if ($patch.BaseName -notmatch '^(?<name>[a-z0-9_]+)-(?<version>\d[\w.+-]*)$') { throw "$($patch.Name): name it <package>-<version>.patch" }
        $name = $Matches.name; $version = $Matches.version
        if ($lockText -notmatch "(?m)^  ${name}:\r?\n(?:    .*\r?\n)*?    version: `"(?<pinned>[^`"]+)`"") { throw "$($patch.Name): the lock pins no $name" }
        if ($Matches.pinned -ne $version) { throw "$($patch.Name): the lock pins $name $($Matches.pinned); regenerate the patch for it" }
        $packageDir = Join-Path $PubCache "hosted\pub.dev\$name-$version"
        if (-not (Test-Path -LiteralPath $packageDir -PathType Container)) { throw "$($patch.Name): pub get left no $packageDir" }
        & git -C $packageDir apply --ignore-whitespace $patch.FullName | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "$($patch.Name) does not apply to $packageDir (exit $LASTEXITCODE)" }
        Write-Host "Patched $name $version for clang-cl: $($patch.Name)"
    }
}

# Flutter's template compiles with /WX; appended last, -Wno-error keeps clang-cl's extra warnings on upstream plugin code from failing the build.
function Get-FletClangClTargets {
    return @('<Project>', '  <ItemDefinitionGroup>', '    <ClCompile>',
        '      <AdditionalOptions>%(AdditionalOptions) -Wno-error</AdditionalOptions>', '    </ClCompile>', '  </ItemDefinitionGroup>', '</Project>')
}

# Flutter runs CMake's Visual Studio generator with no toolset; a global MSBuild property is the one a generated project cannot override.
function Invoke-FletWindowsBuild {
    param([Parameter(Mandatory)][string]$Flutter, [Parameter(Mandatory)][string]$ClientDir)
    Set-Content -LiteralPath (Join-Path $ClientDir 'Directory.Build.rsp') -Value '/p:PlatformToolset=ClangCL' -Encoding ascii
    Set-Content -LiteralPath (Join-Path $ClientDir 'Directory.Build.targets') -Value (Get-FletClangClTargets) -Encoding ascii
    Invoke-WithProcessEnvironment -Environment (Get-ClangClToolsetEnvironment -Label 'Flet client') -ScriptBlock {
        Invoke-FletFlutter -Flutter $Flutter -ClientDir $ClientDir -Arguments 'build', 'windows', '--release'
    }
}

# An app's ANThology may have a version the lock does not name, which --enforce-lockfile refuses; the check then holds pub.dev's packages to it.
function Invoke-FletPubGet {
    param([Parameter(Mandatory)][string]$ClientDir, [Parameter(Mandatory)][string]$Flutter, [Parameter(Mandatory)][string]$Python,
        [Parameter(Mandatory)][string]$TrimScript, [Parameter(Mandatory)][string]$Lock, [switch]$ForApp)
    # The committed lock carries every hosted package's sha256; pub refuses a download that differs.
    Copy-Item -LiteralPath $Lock -Destination (Join-Path $ClientDir 'pubspec.lock') -Force
    if (-not $ForApp) {
        Invoke-FletFlutter -Flutter $Flutter -ClientDir $ClientDir -Arguments 'pub', 'get', '--enforce-lockfile'
        return
    }
    Invoke-FletFlutter -Flutter $Flutter -ClientDir $ClientDir -Arguments 'pub', 'get'
    & $Python -I $TrimScript --client $ClientDir --lock $Lock | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "pub resolved packages that $Lock does not hold (exit $LASTEXITCODE)" }
}

# An app's own client carries that app's name and icon; the image's client takes none.
function Get-FletAppArgument {
    param([string]$AnthologyTree, [string]$AppConfig, [string]$AppRoot)
    if (-not $AnthologyTree) { return @() }
    if (-not $AppConfig) { throw '-AnthologyTree needs -AppConfig, the app.json whose name and icon the client gets' }
    return @('--app', $AppConfig, '--root', $AppRoot)
}

# Trims, locks and builds both clients, or for one app the desktop client alone; returns the Release folder that holds flet.exe.
function Build-FletClient {
    param([Parameter(Mandatory)][string]$ClientDir, [Parameter(Mandatory)][string]$Flutter, [Parameter(Mandatory)][string]$Python,
        [Parameter(Mandatory)][string]$TrimScript, [Parameter(Mandatory)][string]$Lock, [Parameter(Mandatory)]$Target,
        [Parameter(Mandatory)][string]$PatchDir, [Parameter(Mandatory)][string]$PubCache, [string[]]$AppArguments = @(), [switch]$ForApp)
    Invoke-FletTrim -Python $Python -TrimScript $TrimScript -ClientDir $ClientDir -AppArguments $AppArguments
    Invoke-FletPubGet -ClientDir $ClientDir -Flutter $Flutter -Python $Python -TrimScript $TrimScript -Lock $Lock -ForApp:$ForApp
    Invoke-FletPluginPatch -PatchDir $PatchDir -Lock $Lock -PubCache $PubCache
    Invoke-FletWindowsBuild -Flutter $Flutter -ClientDir $ClientDir
    if (-not $ForApp) { Invoke-FletFlutter -Flutter $Flutter -ClientDir $ClientDir -Arguments 'build', 'web', '--wasm', '--release' }
    $buildDir = Join-Path $ClientDir 'build'
    $exe = Get-ChildItem -LiteralPath (Join-Path $buildDir 'windows') -Recurse -Filter 'flet.exe' -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Directory.Name -eq 'Release' } | Select-Object -First 1
    if (-not $exe) { throw 'flutter build windows left no Release\flet.exe' }
    Assert-LldLinkedModule -BuildDir $exe.Directory.FullName -Label 'Flet client' -Include 'flet.exe', '*_plugin.dll'
    if (-not $ForApp -and -not (Test-Path -LiteralPath (Join-Path (Join-Path $buildDir 'web') 'main.dart.wasm') -PathType Leaf)) {
        throw 'flutter build web left no build/web/main.dart.wasm'
    }
    $machine = Get-PeFileMachine -Path $exe.FullName
    if ($machine -ne $Target.PeMachine) { throw ('{0} is PE machine 0x{1:X4}, not 0x{2:X4}' -f $exe.FullName, $machine, $Target.PeMachine) }
    return $exe.Directory.FullName
}

# Replaces the tree in one pass; the lock is the one Build-FletClient staged, so a reviewer reads what pub resolved.
function Publish-FletClient {
    param([Parameter(Mandatory)][string]$ReleaseDir, [Parameter(Mandatory)][string]$ClientDir,
        [Parameter(Mandatory)][string]$Destination, [Parameter(Mandatory)][string]$Stamp, [switch]$ForApp)
    Remove-Item -LiteralPath $Destination -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Path (Join-Path $Destination 'windows') -Force | Out-Null
    Copy-Item -Path (Join-Path $ReleaseDir '*') -Destination (Join-Path $Destination 'windows') -Recurse -Force
    if (-not $ForApp) { Copy-Item -LiteralPath (Join-Path (Join-Path $ClientDir 'build') 'web') -Destination (Join-Path $Destination 'web') -Recurse -Force }
    Copy-Item -LiteralPath (Join-Path $ClientDir 'pubspec.lock') -Destination (Join-Path $Destination 'pubspec.lock') -Force
    Set-Content -LiteralPath (Join-Path $Destination 'BUILD') -Value $Stamp -Encoding ascii
}

$target = Get-FletClientTarget -Arch $Arch
$inputs = Get-FletBuildInputs -VersionsEnvPath $VersionsEnvPath
$forApp = [bool]$AnthologyTree
$appArguments = @(Get-FletAppArgument -AnthologyTree $AnthologyTree -AppConfig $AppConfig -AppRoot $AppRoot)
$work = New-TemporaryDirectory -Prefix 'flet-client-'
$callersPubCache = $env:PUB_CACHE
try {
    if ($forApp -and -not $env:PUB_CACHE) { $env:PUB_CACHE = Join-Path $work 'pub-cache' }
    Get-FletClientSource -Version $inputs.Version -Sha256 $inputs.Sha256 -WorkDir $work
    if ($forApp) {
        $inputs.AnthologyCommit = Get-AnthologyTreeCommit -Tree $AnthologyTree
        Copy-AnthologyTree -Tree $AnthologyTree -WorkDir $work
    } else { Get-AnthologySource -Commit $inputs.AnthologyCommit -Sha256 $inputs.AnthologySha256 -WorkDir $work }
    $clientDir = Join-Path $work 'client'
    $releaseDir = Build-FletClient -ClientDir $clientDir -Flutter (Join-Path $inputs.FlutterBin 'flutter.bat') -Python $Python `
        -TrimScript $TrimScript -Lock $LockFile -Target $target -ForApp:$forApp -AppArguments $appArguments `
        -PatchDir $PatchDir -PubCache $(if ($env:PUB_CACHE) { $env:PUB_CACHE } else { throw 'PUB_CACHE is not set; windows/Dockerfile sets it before this script' })
    $stamp = "flet=$($inputs.Version) flutter=$(Get-FlutterFrameworkVersion -FlutterBin $inputs.FlutterBin) extensions=anthology_flet@$($inputs.AnthologyCommit.Substring(0, 12))"
    Publish-FletClient -ReleaseDir $releaseDir -ClientDir $clientDir -Destination $Destination -Stamp $stamp -ForApp:$forApp
} finally {
    $env:PUB_CACHE = $callersPubCache
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host "OK: Flet client $stamp on $Arch"
