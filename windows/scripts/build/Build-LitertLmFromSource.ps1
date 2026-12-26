# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

#requires -Version 7.0
# LiteRT-LM's CMake superbuild with clang-cl and sccache, on both Windows lanes; see docs/windows-build-matrix.md § LiteRT-LM

param(
    # Short on purpose: the superbuild nests ExternalProject trees up to MAX_PATH.
    [string]$SourceDir = 'C:\llm',
    [string]$InstallDir = '',
    [string]$LitertLmVersion = '',
    # A mounted cache dir for the pinned JDK.
    [string]$ToolCache = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Shared assets sit beside this script in the flat container mount, one level up in the repo.
$scriptAssetRoot = if (Test-Path (Join-Path $PSScriptRoot 'modules')) { $PSScriptRoot } else { Split-Path $PSScriptRoot -Parent }
$modulePath = Join-Path $scriptAssetRoot 'modules\WindowsSourceBuild.Common.psm1'
if (-not (Get-Module -Name ([IO.Path]::GetFileNameWithoutExtension($modulePath)))) { Import-Module $modulePath }
foreach ($leaf in 'WindowsXnnpack.Common.psm1', 'WindowsBazel.Common.psm1', 'WindowsRustToolchain.Common.psm1') {
    Import-Module (Resolve-SourceBuildLeafModule -AssetRoot $scriptAssetRoot -Name $leaf -Directory modules, xnnmods, bazelmods, rustmods) -DisableNameChecking
}

$installRoot = Initialize-SourceBuildScript -InstallDir $InstallDir -ScriptRoot $PSScriptRoot
if (-not $ToolCache) { $ToolCache = [string]$env:LITERT_LM_TOOL_CACHE }
$LitertLmVersion = Get-SourceBuildVersion -Value $LitertLmVersion -EnvironmentVariables @('LITERT_LM_VERSION') -DefaultValue '0.21.0'

# ANTLR's code generator is a jar, so the build needs a java.exe.
function Get-LitertLmJdk {
    $version = [string]$env:TEMURIN_JDK_WINDOWS_VERSION
    if ($version -notmatch '^(\d+)[.\d]*\+\d+$') { throw "TEMURIN_JDK_WINDOWS_VERSION '$version' is not <major>.<minor>.<patch>+<build>" }
    $file = $version -replace '\+', '_'
    return [pscustomobject]@{ File = "jdk-$file.zip"; PinKey = 'TEMURIN_JDK_WINDOWS_X64_SHA256'
        Uri = "https://github.com/adoptium/temurin$($Matches[1])-binaries/releases/download/jdk-$($version -replace '\+', '%2B')/OpenJDK$($Matches[1])U-jdk_x64_windows_hotspot_$file.zip" }
}

function Install-LitertLmJdk {
    param([Parameter(Mandatory)][string]$Destination, [string]$Cache)
    $jdk = Get-LitertLmJdk
    $folder = if ($Cache) { $Cache } else { $Destination }
    $null = New-Item -ItemType Directory -Force -Path $Destination, $folder
    $zip = Join-Path $folder $jdk.File
    Get-PinnedTool -Uri $jdk.Uri -Path $zip -PinKey $jdk.PinKey
    Expand-Archive -LiteralPath $zip -DestinationPath $Destination -Force
    $java = @(Get-ChildItem -LiteralPath $Destination -Recurse -Filter 'java.exe' -File | Where-Object { $_.Directory.Name -eq 'bin' })
    if ($java.Count -ne 1) { throw "LiteRT-LM: $($jdk.File) holds $($java.Count) bin\java.exe, not one" }
    return $java[0].Directory.Parent.FullName
}

# --target reaches every nested project through these flags; the arm64 toolchain file sets none.
function Get-LitertLmCompileFlag {
    param([Parameter(Mandatory)][string]$Arch)
    $target = if (Test-WindowsCrossTarget -Arch $Arch) { "--target=$(Get-ClangTargetTriple -Arch $Arch)" }
    return (@($target, (Get-WindowsTargetSimdFlags -Arch $Arch)) | Where-Object { $_ }) -join ' '
}

function Get-LitertLmConfigureArg {
    param([Parameter(Mandatory)][string]$Arch, [Parameter(Mandatory)][string]$Source, [Parameter(Mandatory)][string]$Build,
        [Parameter(Mandatory)][string]$Compiler, [Parameter(Mandatory)][int]$Jobs, [bool]$Sccache, [string]$HostToolRoot)
    $clang = $Compiler.Replace('\', '/')
    $flags = Get-LitertLmCompileFlag -Arch $Arch
    # Stops an alignment in protobuf's arm64 assembly that clang cannot unwind (WL44).
    $cFlags = if ($Arch -eq 'arm64') { "$flags /D__SEH__" } else { $flags }
    $cacheSwitch = if ($Sccache) { 'ON' } else { 'OFF' }
    @('-S', $Source, '-B', $Build, '--preset', "windows-$(if ($Arch -eq 'arm64') { 'arm64' } else { 'x64' })"
        "-DLITERTLM_CC=$clang", "-DLITERTLM_CXX=$clang", "-DCMAKE_C_COMPILER=$clang", "-DCMAKE_CXX_COMPILER=$clang"
        "-DCMAKE_C_FLAGS=$cFlags", "-DCMAKE_CXX_FLAGS=$flags", "-DENABLE_CCACHE=$cacheSwitch", "-DCMAKE_BUILD_PARALLEL_LEVEL=$Jobs")
    if (Test-WindowsCrossTarget -Arch $Arch) {
        $ext = "$($HostToolRoot.Replace('\', '/'))/ext"
        "-DLITERTLM_HOST_PROTOC=$ext/protobuf/install/bin/protoc.exe"
        "-DLITERTLM_HOST_FLATC=$ext/flatbuffers/install/bin/flatc.exe"
    }
}

# cc-rs and cargo take the LLVM tools from names that carry the triple; cc-rs would otherwise pick cl.exe.
function Add-LitertLmCrateEnvironment {
    param([Parameter(Mandatory)][hashtable]$Environment, [Parameter(Mandatory)][string]$Machine, [Parameter(Mandatory)][string]$Compiler)
    $name = (Get-RustTargetTriple -Arch $Machine).Replace('-', '_')
    $simd = Get-WindowsTargetSimdFlags -Arch $Machine
    # cc-rs gives clang-cl no exception flag, and the cxx crate throws.
    $values = @{ "CC_$name" = $Compiler; "CXX_$name" = $Compiler; "AR_$name" = 'llvm-lib'; "CFLAGS_$name" = $simd; "CXXFLAGS_$name" = "/EHsc $simd".Trim()
        "CARGO_TARGET_$($name.ToUpperInvariant())_LINKER" = 'lld-link'; "CARGO_TARGET_$($name.ToUpperInvariant())_RUSTFLAGS" = Get-WindowsTargetRustFlags -Arch $Machine }
    foreach ($key in $values.Keys) { if ($values[$key]) { $Environment[$key] = [string]$values[$key] } }
}

# The nested projects read their launcher, compilers and flags from the environment.
function Get-LitertLmBuildEnvironment {
    param([Parameter(Mandatory)][string]$Arch, [Parameter(Mandatory)][string]$Compiler, [Parameter(Mandatory)][string]$Jdk,
        [Parameter(Mandatory)][string]$CargoHome, [string]$Launcher)
    $environment = @{
        VSCMD_ARG_TGT_ARCH = if ($Arch -eq 'arm64') { 'arm64' } else { 'x64' }
        JAVA_HOME = $Jdk; PATH = "$Jdk\bin;$env:PATH"; CARGO_HOME = $CargoHome
        GIT_CONFIG_COUNT = '1'; GIT_CONFIG_KEY_0 = 'core.longpaths'; GIT_CONFIG_VALUE_0 = 'true'
    }
    foreach ($machine in @((Get-WindowsHostArch), $Arch) | Select-Object -Unique) {
        Add-LitertLmCrateEnvironment -Environment $environment -Machine $machine -Compiler $Compiler
    }
    if (Test-WindowsCrossTarget -Arch $Arch) { $environment['ASMFLAGS'] = "--target=$(Get-ClangTargetTriple -Arch $Arch)" }
    if ($Launcher) {
        foreach ($name in 'CMAKE_C_COMPILER_LAUNCHER', 'CMAKE_CXX_COMPILER_LAUNCHER', 'RUSTC_WRAPPER') { $environment[$name] = $Launcher }
    }
    return $environment
}

# tokenizers-cpp ships no Cargo.lock, so cargo would take whatever crates are newest on the build day.
function Add-LitertLmCargoLock {
    param([Parameter(Mandatory)][string]$Source, [Parameter(Mandatory)][string]$UpstreamDir)
    $patcher = Join-Path $Source 'cmake\packages\tokenizers\tokenizers_patcher.cmake'
    if (-not (Test-Path -LiteralPath $patcher -PathType Leaf)) { throw "LiteRT-LM: $patcher is missing -- tokenizers-cpp's crates cannot be locked" }
    $lock = (Join-Path $UpstreamDir 'tokenizers-cpp.Cargo.lock').Replace('\', '/')
    Add-Content -LiteralPath $patcher -Value "`nfile(COPY_FILE `"$lock`" `"`${LITERTLM_TOKENIZERS_SRC_DIR}/rust/Cargo.lock`")"
}

function Get-LitertLmLock {
    param([Parameter(Mandatory)][string]$UpstreamDir)
    return @(Get-Content -LiteralPath (Join-Path $UpstreamDir 'sources.lock') | Where-Object { $_ -and $_ -notmatch '^#' })
}

# Upstream names many sources by a movable tag, so every checkout's commit has to be one the lock lists.
function Get-LitertLmSourceFinding {
    param([Parameter(Mandatory)][string]$Build, [Parameter(Mandatory)][string]$UpstreamDir, [int]$Floor = 0)
    $lock = Get-LitertLmLock -UpstreamDir $UpstreamDir
    $seen = 0
    foreach ($git in Get-ChildItem -LiteralPath $Build -Recurse -Force -Filter '.git') {
        $tree = Split-Path -Parent $git.FullName
        $commit = & git -C $tree rev-parse --verify --quiet HEAD
        $url = "$(& git -C $tree remote get-url origin)" -replace '/$' -replace '\.git$'
        $seen++
        if ($lock -cnotcontains "$url $commit") { "$tree is '$url $commit', which sources.lock does not list" }
    }
    if ($seen -lt $Floor) { "only $seen git checkouts under $Build, expected at least $Floor" }
    foreach ($jar in Get-ChildItem -LiteralPath $Build -Recurse -Filter 'antlr-*-complete.jar') {
        $hash = (Get-FileHash -LiteralPath $jar.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($lock -cnotcontains "$($jar.Name) $hash") { "$($jar.Name) has SHA256 $hash, which sources.lock does not list" }
    }
    $global:LASTEXITCODE = 0
}

# clang-cl, lld-link and llvm-lib in every nested project, through sccache where the lane has one.
function Get-LitertLmToolchainFinding {
    param([Parameter(Mandatory)][string]$Build, [bool]$Sccache, [int]$Floor = 0)
    $want = [ordered]@{ CMAKE_C_COMPILER = 'clang-cl'; CMAKE_CXX_COMPILER = 'clang-cl'; CMAKE_LINKER = 'lld-link'; CMAKE_AR = 'llvm-lib' }
    if ($Sccache) { $want['CMAKE_C_COMPILER_LAUNCHER'] = 'sccache'; $want['CMAKE_CXX_COMPILER_LAUNCHER'] = 'sccache' }
    $seen = 0
    foreach ($cache in Get-ChildItem -LiteralPath $Build -Recurse -Filter 'CMakeCache.txt' -File) {
        $value = Get-CmakeCacheMap -Text ([IO.File]::ReadAllText($cache.FullName))
        # The superbuild's own project has no language.
        if (-not $value['CMAKE_CXX_COMPILER_AR']) { continue }
        $seen++
        foreach ($name in $want.Keys) {
            if (-not $value.Contains($name)) { continue }
            $got = [IO.Path]::GetFileNameWithoutExtension($value[$name])
            if ($got -ne $want[$name]) { "$($cache.FullName) has $name=$($value[$name]), not $($want[$name])" }
        }
        if ($Sccache -and -not $value['CMAKE_CXX_COMPILER_LAUNCHER']) { "$($cache.FullName) compiles without sccache" }
    }
    if ($seen -lt $Floor) { "only $seen CMake projects under $Build, expected at least $Floor" }
}

function Assert-LitertLmFinding {
    param([Parameter(Mandatory)][string]$Gate, [AllowEmptyCollection()][object[]]$Finding)
    if ($Finding.Count) { throw "LiteRT-LM $Gate gate: $($Finding -join '; ')" }
    Write-Host "LiteRT-LM $Gate gate OK"
}

# Configure one tree, then run the steps in the environment its nested projects inherit.
function Invoke-LitertLmPass {
    param([Parameter(Mandatory)][hashtable]$Configure, [Parameter(Mandatory)][hashtable]$Environment, [Parameter(Mandatory)][scriptblock]$Step)
    $argument = @(Get-LitertLmConfigureArg @Configure)
    Invoke-WithProcessEnvironment -Environment $Environment -ScriptBlock {
        Write-Host "CMake configure: $($argument -join ' ')"
        Push-Location $Configure.Source
        try { & cmake @argument | Out-Host } finally { Pop-Location }
        if ($LASTEXITCODE -ne 0) { throw "LiteRT-LM: cmake configure failed (exit $LASTEXITCODE)" }
        & $Step
    }
}

function Invoke-LitertLmNinja {
    param([Parameter(Mandatory)][string]$BuildDir, [Parameter(Mandatory)][string]$Log, [string[]]$Target = @())
    Invoke-NinjaBuildWithRetry -BuildDir $BuildDir -Targets $Target -LogFile (Get-PersistentBuildLogPath -Name "litert-lm-$Log.log" -FallbackDir $BuildDir)
}

# ExternalProject names each step's stamp, which is also its Ninja target.
function Get-LitertLmStepTarget {
    param([Parameter(Mandatory)][string]$BuildDir, [Parameter(Mandatory)][string]$Step)
    # Ninja lists a step by its relative and its absolute path.
    $hit = @(& ninja -C $BuildDir -t targets all | ForEach-Object { if ($_ -match "^(\S*stamps?/$([regex]::Escape($Step))): (?!phony)") { $Matches[1] } } |
            Sort-Object -Unique { [IO.Path]::GetFullPath($_, $BuildDir) })
    if ($hit.Count -ne 1) { throw "LiteRT-LM: $BuildDir has $($hit.Count) '$Step' steps, not one" }
    return $hit[0]
}

function Copy-LitertLmHeader {
    param([Parameter(Mandatory)][string]$Source, [Parameter(Mandatory)][string]$Destination)
    $null = New-Item -ItemType Directory -Force -Path $Destination
    $headers = @(Get-ChildItem -LiteralPath (Join-Path $Source 'runtime\engine') -Filter '*.h' -File)
    if ($headers.Count -eq 0) { throw "LiteRT-LM: no public header under $Source\runtime\engine" }
    $headers | Copy-Item -Destination $Destination -Force
}

# Reaching the flag parser is success: abseil's --help exits 1.
function Test-LitertLmExecutable {
    param([Parameter(Mandatory)][string]$Path)
    $help = & cmd /c "`"$Path`" --help 2>&1" | Out-String
    $global:LASTEXITCODE = 0
    if ($help -notmatch 'model_path|input_prompt|Flags from') {
        throw "installed litert_lm_main.exe did not reach its flag parser (missing DLL?). Output: $($help.Substring(0, [Math]::Min(300, $help.Length)))"
    }
}

$arch = Get-WindowsTargetArch
$cross = Test-WindowsCrossTarget
$buildDir = "$SourceDir-b"
$hostDir = "$SourceDir-h"
# A flat mount beside this script in the container, shared/upstream in the repo.
$upstreamDir = Split-Path (Resolve-Path (Resolve-SourceBuildLeafModule -AssetRoot $scriptAssetRoot -Name 'sources.lock' `
            -Directory 'litert-lm', '..\..\shared\upstream\litert-lm')).Path
$jobs = Get-BuildJobCount -MemGBPerJob 2

Write-Host "=== LiteRT-LM v$LitertLmVersion ($arch, CMake + clang-cl) ==="
$jdk = Install-LitertLmJdk -Destination "$SourceDir-jdk" -Cache $ToolCache
Invoke-WithProcessEnvironment -Environment @{ GIT_LFS_SKIP_SMUDGE = '1' } -ScriptBlock {
    Invoke-GitClone -RepoUrl 'https://github.com/google-ai-edge/LiteRT-LM.git' -Tag "v$LitertLmVersion" -SourceDir $SourceDir | Out-Null
}
Add-LitertLmCargoLock -Source $SourceDir -UpstreamDir $upstreamDir

$compiler = (Get-Command clang-cl.exe -ErrorAction Stop).Source
$sccache = Get-SourceBuildSccache
$launcher = if ($sccache) { $sccache.Source } else { '' }
$configure = @{ Source = $SourceDir; Compiler = $compiler; Jobs = $jobs; Sccache = [bool]$sccache }
$environment = @{ Compiler = $compiler; Jdk = $jdk; CargoHome = "$SourceDir-cargo"; Launcher = $launcher }

if ($cross) {
    Add-PinnedRustTarget -Triple (Get-RustTargetTriple -Arch $arch) -Label 'LiteRT-LM'

    Write-Host '=== LiteRT-LM: host protoc and flatc ==='
    $hostArch = Get-WindowsHostArch
    Invoke-WithHostArchLibraryEnvironment {
        Invoke-LitertLmPass -Configure ($configure + @{ Arch = $hostArch; Build = $hostDir }) -Environment (Get-LitertLmBuildEnvironment -Arch $hostArch @environment) -Step {
            Invoke-LitertLmNinja -BuildDir $hostDir -Log host -Target prebuild
        }
    }
}

$main = $configure + @{ Arch = $arch; Build = $buildDir; HostToolRoot = $hostDir }
Invoke-LitertLmPass -Configure $main -Environment (Get-LitertLmBuildEnvironment -Arch $arch @environment) -Step {
    # The inner configure fetches the ANTLR jar, which the build then runs: check it in between.
    Invoke-LitertLmNinja -BuildDir $buildDir -Log configure -Target (Get-LitertLmStepTarget -BuildDir $buildDir -Step 'litert_lm-configure')
    Assert-LitertLmFinding -Gate 'fetched sources' -Finding @(Get-LitertLmSourceFinding -Build $buildDir -UpstreamDir $upstreamDir -Floor 10)

    if ($cross) {
        $inner = Join-Path $buildDir 'litert_lm\build'
        Invoke-LitertLmNinja -BuildDir $inner -Log tflite -Target (Get-LitertLmStepTarget -BuildDir $inner -Step 'tflite_external-configure')
        $tflite = @(Get-ChildItem -LiteralPath $buildDir -Recurse -Directory -Filter 'tflite_external-build')
        if ($tflite.Count -ne 1) { throw "LiteRT-LM: $($tflite.Count) tflite_external-build trees, not one" }
        Add-XnnpackArmFeature -BuildDir $tflite[0].FullName -SourceDir $tflite[0].FullName
    }
    Invoke-LitertLmNinja -BuildDir $buildDir -Log build
}
Write-SccacheStatsToStderr -Advanced -RequireRemote

# A cross build's host tree only makes protoc and flatc.
$trees = @(@{ Path = $buildDir; Sources = 25; Projects = 8 }) + @(if ($cross) { @{ Path = $hostDir; Sources = 3; Projects = 2 } })
Assert-LitertLmFinding -Gate 'source lock' -Finding @($trees | ForEach-Object { Get-LitertLmSourceFinding -Build $_.Path -UpstreamDir $upstreamDir -Floor $_.Sources })
Assert-LitertLmFinding -Gate 'toolchain' -Finding @($trees | ForEach-Object { Get-LitertLmToolchainFinding -Build $_.Path -Sccache ([bool]$sccache) -Floor $_.Projects })

$root = Join-Path $installRoot 'lib\litert-lm'
$bin = (New-Item -ItemType Directory -Force -Path (Join-Path $root 'bin')).FullName
$built = Join-Path $buildDir 'litert_lm\build\litert_lm_main.exe'
if (-not (Test-Path -LiteralPath $built -PathType Leaf)) { throw "LiteRT-LM: the build is green but $built is missing" }
Copy-Item -LiteralPath $built -Destination $bin -Force
Copy-LitertLmHeader -Source $SourceDir -Destination (Join-Path $root 'include')
$installed = Join-Path $bin 'litert_lm_main.exe'
Assert-PeTargetMachine -Path $installed
if (-not $cross) { Test-LitertLmExecutable -Path $installed }

Remove-SourceBuildTree -Path $SourceDir, $buildDir, $hostDir, "$SourceDir-jdk", "$SourceDir-cargo"
Write-Host "=== LiteRT-LM $LitertLmVersion ($arch) installed at $root ==="
$global:LASTEXITCODE = 0
