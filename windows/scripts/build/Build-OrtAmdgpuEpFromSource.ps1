# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT

#requires -Version 7.0

<#
.SYNOPSIS
    Builds AMD's ONNX Runtime plugin EP (migraphx-ep.dll) against the image's ORT and MIGraphX (rocm lane only).
.DESCRIPTION
    USE_MIGRAPHX only, every FetchContent pre-seeded from a SHA256-pinned archive; refuses off the rocm lane.
    See docs/windows-rocm.md § MIGraphX and the ORT plugin EP (rocm lane, spike).
.PARAMETER OnnxRuntimeDir
    The ORT install prefix; empty = $env:ONNX_ROOT (C:\runtime\lib\onnxruntime-source).
#>
param(
    [string]$InstallDir = 'C:\runtime\lib\onnxruntime-ep-amdgpu',
    [string]$MigraphxDir = 'C:\runtime\lib\migraphx',
    [string]$OnnxRuntimeDir = '',
    [string]$WorkDir = 'C:\temp\ort-amdgpu-ep-work',
    [string]$BuildType = 'Release',
    [string]$PatchDir = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptAssetRoot = if (Test-Path (Join-Path $PSScriptRoot 'modules')) { $PSScriptRoot } else { Split-Path $PSScriptRoot -Parent }
$modulePath = Join-Path $scriptAssetRoot 'modules\WindowsSourceBuild.Common.psm1'
if (-not (Get-Module -Name ([IO.Path]::GetFileNameWithoutExtension($modulePath)))) { Import-Module $modulePath }
$migraphxModulePath = Join-Path $scriptAssetRoot 'modules\WindowsMigraphx.Common.psm1'
if (-not (Get-Module -Name ([IO.Path]::GetFileNameWithoutExtension($migraphxModulePath)))) { Import-Module $migraphxModulePath }
# G2's gate: modules\ in the repo, a per-file mount under ortmods\ in the container (never the shared closure).
Import-Module (Resolve-SourceBuildLeafModule -AssetRoot $scriptAssetRoot -Name 'WindowsOrtProvenance.Build.psm1') -DisableNameChecking

function Get-OrtAmdgpuEpCmakeArgs {
    # USE_MIGRAPHX alone; the no-fetch pair and the seeds make every download a pinned, verified one.
    param(
        [Parameter(Mandatory)][string]$MigraphxDir,
        [Parameter(Mandatory)][string]$RocmRoot,
        [Parameter(Mandatory)][string]$OrtCmakeDir,
        [Parameter(Mandatory)][string]$GpuTargets,
        [Parameter(Mandatory)][string]$Python,
        [string[]]$SeedArgs = @()
    )
    $py = $Python -replace '\\', '/'
    return @(
        '-DUSE_MIGRAPHX=ON', '-DUSE_AMDGPU=OFF', '-DUSE_DML=OFF', '-DUSE_HIP=OFF'
        "-DCMAKE_PREFIX_PATH:STRING=$($MigraphxDir -replace '\\', '/');$($RocmRoot -replace '\\', '/')"
        "-Donnxruntime_DIR:PATH=$($OrtCmakeDir -replace '\\', '/')"
        # hip-config falls back to probing the host GPU without it; there is none at build time.
        "-DGPU_TARGETS:STRING=$GpuTargets"
        # protobuf then takes abseil from the absl seed instead of a local install or a git clone.
        '-Dprotobuf_FORCE_FETCH_DEPENDENCIES=ON', '-Dprotobuf_WITH_ZLIB=OFF'
        '-DFETCHCONTENT_FULLY_DISCONNECTED:BOOL=ON', '-DCMAKE_POLICY_DEFAULT_CMP0170:STRING=NEW'
        '-DCMAKE_POLICY_VERSION_MINIMUM:STRING=3.5'
        "-DPython3_EXECUTABLE:FILEPATH=$py", "-DPython_EXECUTABLE:FILEPATH=$py"
    ) + $SeedArgs
}

function Invoke-OrtAmdgpuEpSourcePatch {
    # The SDK's nonvirtual C base and borrowed registry cannot own their derived resources.
    param([Parameter(Mandatory)][string]$SourceDir, [Parameter(Mandatory)][string]$PatchDir)
    foreach ($name in @('001-node-compute-info-lifetime.patch', '002-kernel-registry-lifetime.patch')) {
        Invoke-RequiredSourcePatch -SourceDir $SourceDir -PatchFile (Join-Path $PatchDir $name)
    }
}

function Get-OrtAmdgpuEpStageGap {
    # What must sit beside migraphx-ep.dll for it to load; returns the missing names.
    param(
        [Parameter(Mandatory)][string]$EpDir,
        [string[]]$HipRuntimeName = @()
    )
    $required = @('migraphx-ep.dll', 'migraphx.dll', 'migraphx_c.dll', 'migraphx_gpu.dll', 'migraphx_device.dll',
        'migraphx_onnx.dll', 'migraphx-hiprtc-driver.exe') + $HipRuntimeName
    return @(Get-MigraphxFileGap -Root $EpDir -RelativePath $required)
}

# Refuses off the rocm lane (Get-GpuEnvironment.HasRocm) before anything is fetched.
$build = Initialize-MigraphxBuild -InstallDir $InstallDir -ScriptRoot $PSScriptRoot -Component 'onnxruntime-ep-amdgpu'
$InstallDir = $build.InstallDir
$rocmRoot = $build.RocmRoot
$gpuTargets = $build.GpuTargets
if (-not $OnnxRuntimeDir) { $OnnxRuntimeDir = if ($env:ONNX_ROOT) { $env:ONNX_ROOT } else { 'C:\runtime\lib\onnxruntime-source' } }
$ortCmakeDir = Join-Path $OnnxRuntimeDir 'lib\cmake\onnxruntime'
if (-not (Test-Path -LiteralPath (Join-Path $ortCmakeDir 'onnxruntimeConfig.cmake') -PathType Leaf)) {
    throw "ORT's CMake package is missing at $ortCmakeDir (the EP needs find_package(onnxruntime))"
}
if (-not (Test-Path -LiteralPath (Join-Path $MigraphxDir 'lib\cmake\migraphx\migraphx-config.cmake') -PathType Leaf)) {
    throw "MIGraphX is not installed at $MigraphxDir (Build-MigraphxFromSource.ps1 runs first)"
}
Write-Host "=== onnxruntime-ep-amdgpu source build (migraphx-ep.dll, clang-cl, ORT $OnnxRuntimeDir) ==="

$python = Start-MigraphxBuildSession -WorkDir $WorkDir

function Initialize-OrtAmdgpuEpSeeds {
    param([string]$WorkDir, [string]$PatchDir)

    $epRoot = Save-MigraphxPrimarySource -Component OrtAmdgpuEp -WorkDir $WorkDir
    Invoke-OrtAmdgpuEpSourcePatch -SourceDir $epRoot -PatchDir $PatchDir
    $specs = @(Get-MigraphxPinnedSourceSpec -Set OrtAmdgpuEp)
    $resolved = @{}
    foreach ($spec in $specs) { $resolved[$spec.Name] = Resolve-PinnedSource @spec }
    $declared = Get-FetchContentUrlMap -CMakeText ([System.IO.File]::ReadAllText((Join-Path $epRoot 'src\CMakeLists.txt')))
    $seededUrls = @{}
    foreach ($name in $resolved.Keys) { if ($name -ne 'absl') { $seededUrls[$name] = $resolved[$name].Url } }
    # eigen, d3dx12 and boost are declared under if(USE_DML), which stays OFF.
    Assert-FetchContentSeeded -Declared $declared -Seeded $seededUrls -Inactive @('eigen', 'd3dx12', 'boost')

    $seedArgs = @()
    $seedRoots = @{}
    foreach ($spec in $specs) {
        $root = Save-PinnedSource -Source $resolved[$spec.Name] -WorkDir $WorkDir
        $seedRoots[$spec.Name] = $root
        $seedArgs += Get-FetchContentSeedArg -Name $spec.Name -SourceDir $root
        if ($spec.Name -eq 'protobuf') {
            $wanted = Get-MigraphxTreeFact -Fact ProtobufAbseil -CMakeText ([System.IO.File]::ReadAllText((Join-Path $root 'cmake\dependencies.cmake')))
            if ($wanted -ne $resolved['absl'].Version) {
                throw "protobuf $($resolved['protobuf'].Version) wants abseil $wanted, ORT_AMDGPU_EP_ABSEIL_VERSION is $($resolved['absl'].Version)"
            }
        }
    }
    return [pscustomobject]@{ EpRoot = $epRoot; SeedArgs = $seedArgs; SeedRoots = $seedRoots }
}

function Install-OrtAmdgpuEpArtifacts {
    param([string]$BuildDir, [string]$EpRoot, [string]$InstallDir, [string]$RocmRoot, [hashtable]$SeedRoots)

    $epDll = Get-UniqueBuildArtifact -Root $BuildDir -Filter 'migraphx-ep.dll' -Context 'onnxruntime-ep-amdgpu stage'
    New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null
    Get-ChildItem -LiteralPath $epDll.DirectoryName -File | Where-Object { $_.Extension -in '.dll', '.exe' -or $_.Name -eq 'problem_cache.json' } |
        Copy-Item -Destination $InstallDir -Force
    $hipRuntime = @(Get-MigraphxHipRuntimeFile -RocmBin (Join-Path $RocmRoot 'bin'))
    if ($hipRuntime.Count -eq 0) { throw "no amdhip64/amd_comgr/hiprtc DLLs under $RocmRoot\bin" }
    $hipRuntime | Copy-Item -Destination $InstallDir -Force
    Copy-Item -LiteralPath (Join-Path $EpRoot 'LICENSE') -Destination (Join-Path $InstallDir 'LICENSE') -Force
    $licenses = Join-Path $EpRoot 'LICENSES'
    if (Test-Path -LiteralPath $licenses) { Copy-Item -LiteralPath $licenses -Destination $InstallDir -Recurse -Force }
    # The texts of the seeds linked in statically (/MT) must travel with the EP.
    Save-MigraphxLicense -Set OrtAmdgpuEp -SourceRoot $SeedRoots -InstallDir $InstallDir
    return $hipRuntime
}

function Save-OrtAmdgpuEpNotice {
    # The contract's notices: MIGraphX's texts for the closure copied beside the EP, and Linux's two provenance lines.
    param([Parameter(Mandatory)][string]$InstallDir, [Parameter(Mandatory)][string]$MigraphxDir,
        [AllowEmptyString()][string]$Commit, [AllowEmptyString()][string]$SourceSha256)
    if ($Commit -cnotmatch '^[0-9a-f]{40}$') { throw "ORT_AMDGPU_EP_COMMIT '$Commit' is not a 40-hex commit" }
    if ($SourceSha256 -cnotmatch '^[0-9a-f]{64}$') { throw "ORT_AMDGPU_EP_SOURCE_SHA256 '$SourceSha256' is not a 64-hex SHA256" }
    Copy-MigraphxLicenseFile -Name 'AMDMIGraphX' -SourceRoot $MigraphxDir -RelativePath @(Get-MigraphxStagedLicensePath -Set MigraphxDeps) -Destination $InstallDir
    # LF, as the Linux root's printf writes it, so one reader serves both.
    [IO.File]::WriteAllText((Join-Path $InstallDir 'provenance.txt'), "onnxruntime-ep-amdgpu $Commit`nsource-sha256 $SourceSha256`n")
}

function Get-OrtAmdgpuEpNoticeGap {
    # The Save-OrtAmdgpuEpNotice files an install lacks.
    param([Parameter(Mandatory)][string]$InstallDir)
    $rel = @('provenance.txt') + @(Get-MigraphxStagedLicensePath -Set MigraphxDeps | ForEach-Object { "licenses\AMDMIGraphX\$_" })
    return @(Get-MigraphxFileGap -Root $InstallDir -RelativePath $rel)
}

if (-not $PatchDir) { $PatchDir = Join-Path $PSScriptRoot '../../../linux/scripts/03-media/build/onnxruntime/build/patches' }

try {
    Switch-BuildPhase '1. EP source + FetchContent seeds'
    $seeds = Initialize-OrtAmdgpuEpSeeds -WorkDir $WorkDir -PatchDir $PatchDir
    $epRoot = $seeds.EpRoot
    $seedArgs = $seeds.SeedArgs

    Switch-BuildPhase '2. EP configure (clang-cl, /MT)'
    $buildDir = Join-Path $WorkDir 'ep-build'
    $epArgs = @(Get-OrtAmdgpuEpCmakeArgs -MigraphxDir $MigraphxDir -RocmRoot $rocmRoot -OrtCmakeDir $ortCmakeDir `
            -GpuTargets $gpuTargets -Python $python -SeedArgs $seedArgs) + @(Get-LlvmArchiverCmakeArg)
    # -AllowRocmPrefix: hip and migraphx's dependencies live in TheRock; G2 reads the teed log in phase 5.
    $epCfgLog = Get-PersistentBuildLogPath -Name 'ort-amdgpu-ep-configure.log' -FallbackDir $WorkDir
    Invoke-CmakeConfigure -SourceDir $epRoot -BuildDir $buildDir -InstallPrefix $InstallDir -BuildType $BuildType `
        -ExtraArgs $epArgs -AllowRocmPrefix 2>&1 | Tee-Object -FilePath $epCfgLog

    Switch-BuildPhase '3. EP build'
    # No `cmake --install`: upstream packages from the build tree, where POST_BUILD copies the MIGraphX closure.
    Invoke-NinjaBuildWithRetry -BuildDir $buildDir -Targets @('migraphx-ep') -RetryJobs 2

    Switch-BuildPhase '4. stage'
    $hipRuntime = @(Install-OrtAmdgpuEpArtifacts -BuildDir $buildDir -EpRoot $epRoot -InstallDir $InstallDir -RocmRoot $rocmRoot -SeedRoots $seeds.SeedRoots)
    Save-OrtAmdgpuEpNotice -InstallDir $InstallDir -MigraphxDir $MigraphxDir -Commit "$env:ORT_AMDGPU_EP_COMMIT".Trim() -SourceSha256 "$env:ORT_AMDGPU_EP_SOURCE_SHA256".Trim()

    Switch-BuildPhase '5. verify'
    $gap = @(Get-OrtAmdgpuEpStageGap -EpDir $InstallDir -HipRuntimeName @($hipRuntime | ForEach-Object Name)) +
        @(Get-MigraphxLicenseGap -InstallDir $InstallDir -Set OrtAmdgpuEp) + @(Get-OrtAmdgpuEpNoticeGap -InstallDir $InstallDir)
    if ($gap.Count -gt 0) { throw "onnxruntime-ep-amdgpu stage is missing: $($gap -join ', ')" }
    $epStaged = Join-Path $InstallDir 'migraphx-ep.dll'
    $static = @(Get-PeImportNames -Path $epStaged)
    if ($static -match '^amdhip64') { throw 'migraphx-ep.dll imports amdhip64 statically: /DELAYLOAD did not reach the linker' }
    if ($static -notcontains 'migraphx_c.dll') { throw "migraphx-ep.dll does not import migraphx_c.dll (imports: $($static -join ', '))" }
    # G2: the EP source, its seeds and build tree name no ORT but the chain's CMake package; a pass stamps it for G1.
    Assert-ChainOrtOnly -Consumer 'amdgpu-ep' -OrtRoot $OnnxRuntimeDir -TreeRoot $WorkDir -Log $epCfgLog -CmakeBuildDir $buildDir
    Complete-CurrentBuildPhase
} catch {
    Complete-SourceBuildFailure -Label 'onnxruntime-ep-amdgpu' -ErrorRecord $_
    throw
}

Complete-MigraphxBuildSession -Label 'onnxruntime-ep-amdgpu' -WorkDir $WorkDir -Banner "=== onnxruntime-ep-amdgpu build complete ($InstallDir) ==="
