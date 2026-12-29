# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT

#requires -Version 7.0

param(
    [string]$SourceDir = 'C:\temp\onnx-genai-src',
    [string]$InstallDir = '',
    [string]$OnnxGenAiVersion = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'  # fail-fast when run standalone (Invoke-SourceBuildChain sets this in-scope for the media run)

# Shared assets sit beside this script in a flat container mount, one level up in the repo.
$scriptAssetRoot = if (Test-Path (Join-Path $PSScriptRoot 'modules')) { $PSScriptRoot } else { Split-Path $PSScriptRoot -Parent }
$modulePath = Join-Path $scriptAssetRoot 'modules\WindowsSourceBuild.Common.psm1'
if (-not (Get-Module -Name ([IO.Path]::GetFileNameWithoutExtension($modulePath)))) { Import-Module $modulePath }
# G2's gate: modules\ in the repo, a per-file mount under ortmods\ in the container (never the shared closure).
Import-Module (Resolve-SourceBuildLeafModule -AssetRoot $scriptAssetRoot -Name 'WindowsOrtProvenance.Build.psm1') -DisableNameChecking

function Get-GenaiDepsCommit {
    param([Parameter(Mandatory)][AllowEmptyString()][string[]]$DepsLine, [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$RepoUrl, [Parameter(Mandatory)][string]$Label)
    $rows = @($DepsLine | Where-Object { $_.StartsWith("$Name;", [StringComparison]::Ordinal) })
    if ($rows.Count -ne 1) { throw "GenAI $Label must have exactly one dependency row." }
    if ($rows[0] -cnotmatch "^$([regex]::Escape("$Name;$RepoUrl;"))(?<Commit>[0-9a-f]{40})$") {
        throw "GenAI $Label must retain the upstream repository and a full lowercase commit."
    }
    return $Matches['Commit']
}

# GenAI's FetchContent would clone a deps.txt row itself; this copy is checked out at that row's exact commit.
function Copy-GenaiPinnedDep {
    param([Parameter(Mandatory)][string]$SourceDir, [Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$Leaf,
        [Parameter(Mandatory)][string]$RepoUrl, [Parameter(Mandatory)][string[]]$FallbackRepoUrl, [Parameter(Mandatory)][string]$Label)
    $commit = Get-GenaiDepsCommit -DepsLine @(Get-Content -LiteralPath (Join-Path $SourceDir 'cmake/deps.txt')) -Name $Name -RepoUrl $RepoUrl -Label $Label
    $dir = Join-Path $SourceDir $Leaf
    $null = Invoke-PinnedSourceClone -SourceDir $dir -RepoUrl $RepoUrl -FallbackRepoUrl $FallbackRepoUrl -Ref $commit -ExpectedCommit $commit -MaxAttempts 3 -InitialDelaySeconds 10
    return $dir
}

# The repo's shared/upstream/llguidance, or its flat mount beside this script in the container.
function Get-GenaiLlguidanceUpstreamDir {
    param([Parameter(Mandatory)][string]$AssetRoot, [Parameter(Mandatory)][string]$ScriptRoot)
    $mounted = Join-Path $AssetRoot 'llguidance'
    if (Test-Path -LiteralPath (Join-Path $mounted 'security-pins.txt') -PathType Leaf) { return $mounted }
    return (Join-Path $ScriptRoot '..\..\..\shared\upstream\llguidance')
}

# llguidance's lock pins crates with advisories, so GenAI builds the pinned copy with the hub's bumps (CON333).
function Get-GenaiLlguidanceCmakeArgs {
    param([Parameter(Mandatory)][string]$SourceDir, [Parameter(Mandatory)][string]$UpstreamDir, [Parameter(Mandatory)][string]$PythonExe)
    $llguidance = Copy-GenaiPinnedDep -SourceDir $SourceDir -Name llguidance -Leaf 'llguidance-source' -RepoUrl 'https://github.com/microsoft/llguidance.git' `
        -FallbackRepoUrl 'https://github.com/guidance-ai/llguidance.git' -Label llguidance
    Invoke-SourcePatch -PatchFile (Join-Path $UpstreamDir 'patches\0001-cargo-lock-security-bumps.patch') -SourceDir $llguidance -IgnoreWhitespace `
        -Description 'llguidance Cargo.lock: the hub security pins'
    Assert-GenaiLlguidanceLock -LlguidanceDir $llguidance -UpstreamDir $UpstreamDir -PythonExe $PythonExe
    return "-DFETCHCONTENT_SOURCE_DIR_LLGUIDANCE:PATH=$($llguidance.Replace('\', '/'))"
}

# Before and after the build, so a lock cargo rewrote cannot ship a refused version.
function Assert-GenaiLlguidanceLock {
    param([Parameter(Mandatory)][string]$LlguidanceDir, [Parameter(Mandatory)][string]$UpstreamDir, [Parameter(Mandatory)][string]$PythonExe)
    & $PythonExe -I (Join-Path $UpstreamDir 'check-cargo-lock.py') --lock (Join-Path $LlguidanceDir 'Cargo.lock') --pins (Join-Path $UpstreamDir 'security-pins.txt') | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "GenAI llguidance: $LlguidanceDir locks a crate its security pin refuses (exit $LASTEXITCODE)" }
}

# The hub's Cargo licence stager, or its flat mount beside this script in the container.
function Get-GenaiCargoLicenseStager {
    param([Parameter(Mandatory)][string]$AssetRoot, [Parameter(Mandatory)][string]$ScriptRoot)
    $mounted = Join-Path $AssetRoot (Join-Path 'cargo-licenses' 'stage-cargo-licenses.py')
    if (Test-Path -LiteralPath $mounted -PathType Leaf) { return $mounted }
    return (Join-Path $ScriptRoot '..\..\..\linux\scripts\06-packaging\stage-cargo-licenses.py')
}

# The crates llguidance links in ship their own texts too, staged from the lock and registry the build used (CON327).
function Install-GenaiLlguidanceCrateLicense {
    param([Parameter(Mandatory)][string]$LlguidanceDir, [Parameter(Mandatory)][string]$UpstreamDir, [Parameter(Mandatory)][string]$InstallDir,
        [Parameter(Mandatory)][string]$Target, [Parameter(Mandatory)][string]$PythonExe, [Parameter(Mandatory)][string]$Stager)
    $dest = Join-Path $InstallDir (Join-Path 'licenses' (Join-Path 'onnxruntime-genai' 'llguidance-crates'))
    if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Recurse -Force }
    # The build downloads only what it compiles; cargo metadata reads every locked crate, the host's too.
    & cargo fetch --locked --manifest-path (Join-Path $LlguidanceDir 'Cargo.toml') | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "GenAI llguidance: cargo cannot fetch its locked crates (exit $LASTEXITCODE)" }
    & $PythonExe $Stager --workspace $LlguidanceDir --root-package llguidance --target $Target `
        --policy (Join-Path $UpstreamDir 'crate-license-policy.json') --output-dir $dest | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "GenAI llguidance: cannot stage its crates' licence texts into $dest (exit $LASTEXITCODE)" }
}

function Get-GenaiExtensionsCmakeArgs {
    param([Parameter(Mandatory)][string]$SourceDir)
    $extensions = Copy-GenaiPinnedDep -SourceDir $SourceDir -Name onnxruntime_extensions -Leaf 'extensions-source' `
        -RepoUrl 'https://github.com/microsoft/onnxruntime-extensions.git' -FallbackRepoUrl (Get-OrtSourceFallbackRepoUrl -Name onnxruntime-extensions) -Label extensions
    Install-GenaiExtensionsCxx20Patch -ExtensionsDir $extensions
    return "-DFETCHCONTENT_SOURCE_DIR_ONNXRUNTIME_EXTENSIONS:PATH=$($extensions.Replace('\', '/'))"
}

function Install-GenaiExtensionsCxx20Patch {
    param([Parameter(Mandatory)][string]$ExtensionsDir)

    # As C++17, winrt/base.h takes <experimental/coroutine>, which the STL refuses under clang (STL1009).
    [void](Invoke-InlineRegexPatch -Path (Join-Path $ExtensionsDir 'CMakeLists.txt') -Guard 'CMAKE_CXX_STANDARD 17' `
            -SkipIfMatch 'else\(\)\r?\n  set\(CMAKE_CXX_STANDARD 20\)' `
            -Pattern 'set\(CMAKE_CXX_STANDARD 17\)' -Replacement 'set(CMAKE_CXX_STANDARD 20)' `
            -AssertGone 'CMAKE_CXX_STANDARD 17' `
            -Description 'onnxruntime-extensions: C++20 for clang-cl')
}

function Install-GenaiSourcePatches {
    param([string]$SourceDir, [string]$AssetRoot)

    Install-GenaiSnapshotCachePatch -SourceDir $SourceDir
}

function Install-GenaiSnapshotCachePatch {
    param([string]$SourceDir)

    # clang-cl rejects the zero-argument optional<SnapshotCache>::emplace() here; the assignment builds the same value.
    $genaiConfig = Join-Path $SourceDir 'src\config.cpp'
    [void](Invoke-InlineRegexPatch -Path $genaiConfig -Guard 'v_\.snapshot_cache\.emplace' `
            -SkipIfMatch 'v_\.snapshot_cache = Config::Engine::DynamicBatching::SnapshotCache\{\};' `
            -Pattern 'v_\.snapshot_cache\.emplace\(\);' `
            -Replacement 'v_.snapshot_cache = Config::Engine::DynamicBatching::SnapshotCache{};' `
            -AssertGone 'v_\.snapshot_cache\.emplace\(' `
            -Description 'genai config.cpp: optional<SnapshotCache>::emplace for clang-cl')
}

function Get-GenaiCudaArgs {
    param([bool]$Cross, [string]$TargetArch, [string]$PythonLibDir)

    # A CPU build drops GenAI's .cu kernels with no fallback to ORT's CUDA EP; GENAI_FORCE_CPU=1 is dev-only.
    $gpuEnv = Get-GpuEnvironment -ForceCpuEnvVar 'GENAI_FORCE_CPU'
    $genaiCudaUsable = Test-CudaTargetUsable -GpuEnvironment $gpuEnv -CrossTarget $Cross
    if ($genaiCudaUsable) {
        $cudaRoot  = $gpuEnv.CudaRoot
        $cudaArch  = Get-CudaArchitectureList -Decoration '-real'
        # C++20 for std::span in cuda_topk.cu; /wd4996 for CUDA 13's curand deprecation-as-error (genai #1877).
        $cudaArgs = @('-DUSE_CUDA=ON') +
            (Get-NvccCudaCmakeArgs -CudaRoot $cudaRoot -CudaStandard '20' -ExtraCudaFlags '-Xcompiler=/wd4996' -IncludeToolkitRoot)
        # The .pyd MODULE target misses the /LIBPATH below, so the CPython lib dir goes on LIB.
        $env:LIB = "$($PythonLibDir);$env:LIB"
        Write-Host "CUDA ENABLED for ONNX GenAI (arch $cudaArch; nvcc host = cl.exe; C++ = clang-cl)"
    } else {
        $cudaArgs = @('-DUSE_CUDA=OFF')
        # A cross build reaching here means the image has no arm64 CUDA payload.
        $genaiCudaWhy = if ($Cross) { "cross-compiling for $TargetArch -- no arm64 CUDA payload staged in this image (Install-Cuda.ps1 -TargetArch arm64, #176)" }
                        else { 'CPU-only lane -- no nvidia GPU detected' }
        Write-Host "CUDA disabled for ONNX GenAI build ($genaiCudaWhy)"
    }
    return $cudaArgs
}

# Corrosion would derive the target from the CMake toolchain; spelled out so the cross lane cannot build llguidance for the host.
function Get-GenaiGuidanceCmakeArgs {
    param([Parameter(Mandatory)][string]$TargetArch)
    '-DUSE_GUIDANCE=ON'
    "-DRust_CARGO_TARGET=$(Get-RustTargetTriple -Arch $TargetArch)"
}

# llguidance's cargo build through sccache with a remote backend: its cdylib is not cacheable, the crates it links are.
function Get-GenaiRustWrapper($Sccache) {
    if ($Sccache) { return $Sccache.Source }
    return ''
}

# The lane's Rust floor, target-scoped: an arm64 lane has none and sets nothing (CON265).
function Set-GenaiRustFloor($genaiRustFlagsVar, $genaiRustFloor) {
    if ($genaiRustFloor) { [Environment]::SetEnvironmentVariable($genaiRustFlagsVar, $genaiRustFloor) }
}

# Cross only: the image's rustup holds the host std, and the cached manifest names the target's; a missing target fails the stage.
function Install-GenaiRustTarget {
    param([Parameter(Mandatory)][string]$TargetArch, [Parameter(Mandatory)][string]$AssetRoot)
    if (-not (Test-WindowsCrossTarget -Arch $TargetArch)) { return }
    Import-Module (Resolve-SourceBuildLeafModule -AssetRoot $AssetRoot -Name 'WindowsRustToolchain.Common.psm1' -Directory modules, rustmods)
    Add-PinnedRustTarget -Triple (Get-RustTargetTriple -Arch $TargetArch) -Label 'GenAI llguidance'
}

# A statically linked llguidance leaves both strings: the C++ guard that exists only under USE_GUIDANCE and a Rust source path.
function Get-GenaiGuidanceFinding {
    param([Parameter(Mandatory)][AllowEmptyString()][string]$CMakeCache, [Parameter(Mandatory)][string]$GenaiDll, [Parameter(Mandatory)][string]$TargetArch)
    $cacheVars = Get-CmakeCacheMap -Text $CMakeCache
    if ($cacheVars['USE_GUIDANCE'] -ne 'ON') { "CMakeCache.txt has USE_GUIDANCE=$($cacheVars['USE_GUIDANCE']), not ON" }
    $triple = Get-RustTargetTriple -Arch $TargetArch
    if ($cacheVars['Rust_CARGO_TARGET'] -ne $triple) { "CMakeCache.txt has Rust_CARGO_TARGET=$($cacheVars['Rust_CARGO_TARGET']), not $triple" }
    if (-not (Test-Path -LiteralPath $GenaiDll -PathType Leaf)) { return "no GenAI DLL at $GenaiDll to check for llguidance" }
    $text = [System.Text.Encoding]::Latin1.GetString([System.IO.File]::ReadAllBytes($GenaiDll))
    foreach ($mark in 'Error creating llg_tokenizer', 'toktrie') {
        if (-not $text.Contains($mark)) { "$GenaiDll has no '$mark', so llguidance is not linked" }
    }
    Get-ChildItem -LiteralPath (Split-Path -Parent $GenaiDll) -Filter 'llguidance*' -File | ForEach-Object { "$($_.Name) is in the install, though GenAI links llguidance statically" }
}

function Assert-GenaiGuidance {
    param([Parameter(Mandatory)][string]$BuildDir, [Parameter(Mandatory)][string]$GenaiDll, [Parameter(Mandatory)][string]$TargetArch)
    $cache = [System.IO.File]::ReadAllText((Join-Path $BuildDir 'CMakeCache.txt'))
    $genaiGuidance = @(Get-GenaiGuidanceFinding -CMakeCache $cache -GenaiDll $GenaiDll -TargetArch $TargetArch)
    if ($genaiGuidance.Count -gt 0) { throw "GenAI llguidance gate: $($genaiGuidance -join '; ')" }
    Write-Host 'GenAI llguidance gate OK: configured on, and both the C++ guard and the Rust parser are in the DLL'
}

# Consumers ship GenAI and its static llguidance, so the install carries their original texts (CON327).
function Install-GenaiLicense {
    param([string]$SourceDir, [string]$BuildDir, [string]$InstallDir)
    $dest = [IO.Directory]::CreateDirectory((Join-Path $InstallDir 'licenses\onnxruntime-genai')).FullName
    foreach ($name in 'LICENSE', 'ThirdPartyNotices.txt') {
        $text = Join-Path $SourceDir $name
        if (-not [IO.File]::Exists($text) -or ([IO.FileInfo]$text).Length -eq 0) { throw "GenAI source has no $name at $SourceDir" }
        Copy-Item -LiteralPath $text -Destination $dest -Force
    }
    # The pinned llguidance copy is GenAI's FetchContent source since CON333; the build tree holds it when FetchContent cloned it.
    $guidance = @(Get-ChildItem -LiteralPath (Join-Path $SourceDir 'llguidance-source'), $BuildDir -Recurse -Depth 6 -File -Filter 'LICENSE' -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -match '(?i)llguidance' } | Sort-Object FullName | Select-Object -First 1)
    if ($guidance) { Copy-Item -LiteralPath $guidance[0].FullName -Destination (Join-Path $dest 'llguidance-LICENSE') -Force }
    else { Write-Warning "no llguidance LICENSE under ${BuildDir}: this GenAI was built without guidance" }
    Write-Host "GenAI licence texts in ${dest}: $((Get-ChildItem -LiteralPath $dest).Name -join ', ')"
}

# D3D12Core.dll is Microsoft's own binary: its terms travel with it, into the install and the wheel.
function Install-GenaiD3D12License {
    param([Parameter(Mandatory)][string]$BuildDir, [Parameter(Mandatory)][string]$Dll, [Parameter(Mandatory)][string]$LicenseDir)
    if (-not (Test-Path -LiteralPath $Dll)) { return }
    $terms = Get-ChildItem -LiteralPath $BuildDir -Recurse -File -Filter 'LICENSE.txt' |
        Where-Object { $_.Directory.Name -match '^microsoft[._]direct3d[._]d3d12' } | Select-Object -First 1
    if (-not $terms) { throw "D3D12Core.dll is staged, but its NuGet package under $BuildDir has no LICENSE.txt" }
    Copy-Item -LiteralPath $terms.FullName -Destination (Join-Path $LicenseDir 'D3D12Core-LICENSE.txt') -Force
}

# An app takes the wheel alone, so setuptools packs every staged licence text into its dist-info (CON327).
function Add-GenaiWheelLicense {
    param([Parameter(Mandatory)][string]$WheelDir, [Parameter(Mandatory)][string]$LicenseDir)
    $names = @(Get-ChildItem -LiteralPath $LicenseDir -ErrorAction SilentlyContinue | Sort-Object Name |
            ForEach-Object { if ($_.PSIsContainer) { "$($_.Name)/**" } else { $_.Name } })
    if ($names.Count -eq 0) { throw "no licence text in $LicenseDir for the GenAI wheel" }
    Copy-Item -Path (Join-Path $LicenseDir '*') -Destination $WheelDir -Recurse -Force
    [IO.File]::WriteAllText((Join-Path $WheelDir 'setup.cfg'), "[metadata]`nlicense_files =`n    $($names -join "`n    ")`n")
}

# setuptools only warns about a licence file it cannot find, so the built wheel is counted against the install.
function Assert-GenaiWheelLicense {
    param([string]$DistDir, [string]$LicenseDir)
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $built = @([IO.Directory]::GetFiles($DistDir, 'onnxruntime_genai*.whl'))
    if ($built.Count -ne 1) { throw "$($built.Count) GenAI wheels in $DistDir, not one" }
    $archive = [IO.Compression.ZipFile]::OpenRead($built[0])
    try { $have = @($archive.Entries.FullName -match '^[^/]+\.dist-info/licenses/.*[^/]$').Count } finally { $archive.Dispose() }
    $want = [IO.Directory]::GetFiles($LicenseDir, '*', 'AllDirectories').Count
    if ($have -ne $want) { throw "the GenAI wheel carries $have licence text(s), its install has $want" }
}

function Install-GenaiBuiltArtifacts {
    param([string]$SourceDir, [string]$BuildDir, [string]$InstallDir)

    Write-Host "Installing to $InstallDir..."
    if (Test-Path $BuildDir) {
        Copy-BuildArtifact -BuildDir $BuildDir -InstallDir $InstallDir -Map @(
            @{ Filter = '*.h'; Dest = 'include' }
            @{ Filter = @('*.lib', '*.dll', '*.pyd'); Dest = 'lib' }
        )
    } else {
        # Unreachable in principle; a silent skip would ship an empty install dir as green.
        Write-Warning "genai build dir missing at $BuildDir -- NO artifacts staged to $InstallDir"
    }
    # The top-level copy catches Corrosion's outputs too: 38 MB nothing imports, since GenAI links the static library.
    Get-ChildItem -LiteralPath (Join-Path $InstallDir 'lib') -Filter 'llguidance*' -File | Remove-Item -Force
    # Optional layout variant: absence is normal, but a FAILED copy must not be silent.
    $altOutDir = Join-Path $SourceDir 'build\Windows-ClangCL\Windows\Release'
    if (Test-Path $altOutDir) {
        try {
            Copy-Item -Path (Join-Path $altOutDir '*') -Destination "$InstallDir\lib" -Recurse -Force -ErrorAction Stop
        } catch {
            Write-Warning "copy from alternate output dir $altOutDir failed: $_"
        }
    }

    # Copy-BuildArtifact never throws, so without this floor an empty or partial install ships green.
    $genaiHdrs = @(Get-ChildItem -Path $InstallDir -Filter '*.h' -File -Recurse -ErrorAction SilentlyContinue)
    $genaiDlls = @(Get-ChildItem -Path $InstallDir -Filter 'onnxruntime-genai*.dll' -File -Recurse -ErrorAction SilentlyContinue)
    $genaiLibs = @(Get-ChildItem -Path $InstallDir -Filter 'onnxruntime-genai*.lib' -File -Recurse -ErrorAction SilentlyContinue)
    if ($genaiHdrs.Count -eq 0 -or $genaiDlls.Count -eq 0 -or $genaiLibs.Count -eq 0) {
        throw ("genai install floor: expected headers plus onnxruntime-genai*.dll/.lib under $InstallDir " +
            "(headers=$($genaiHdrs.Count), dll=$($genaiDlls.Count), lib=$($genaiLibs.Count)) -- the copy staged an incomplete payload.")
    }
    # After the floor: an empty build fails as an empty build, not as a missing licence.
    Install-GenaiLicense -SourceDir $SourceDir -BuildDir $BuildDir -InstallDir $InstallDir
}

function Invoke-GenaiWheelStage {
    param([string]$BuildDir, [string]$LicenseDir, [object]$Python, [bool]$PythonOn, [bool]$Cross, [string]$TargetArch)

    # Python wheel from what BUILD_WHEEL=ON assembled, before Remove-SourceBuildTree
    $genaiWheelDir = Join-Path $BuildDir 'wheel'
    # setup.py.in derives the ORT requirement from the package name, but our combined ORT wheel is plain `onnxruntime`.
    if (Test-Path (Join-Path $genaiWheelDir 'setup.py')) {
        # Invoke-InlineRegexPatch only warns on a miss, so its return value is the gate.
        if (-not (Invoke-InlineRegexPatch -Path (Join-Path $genaiWheelDir 'setup.py') `
                -Pattern 'dependency = "onnxruntime-(directml|gpu|trt-rtx)"' `
                -Replacement 'dependency = "onnxruntime"' -Require `
                -Description 'genai setup.py: ORT dependency -> the bundle''s combined `onnxruntime` wheel (#126)')) {
            throw "genai setup.py: the _onnxruntime_dependency() mapping was not found -- upstream layout changed; the wheel would declare a PyPI onnxruntime-<suffix> the bundle never stages (#126)"
        }
        if (Select-String -Path (Join-Path $genaiWheelDir 'setup.py') -Pattern 'dependency = "onnxruntime-' -Quiet) {
            throw "genai setup.py still names a suffixed onnxruntime package after the #126 fix-up -- upstream changed _onnxruntime_dependency(); update the pattern"
        }
        Add-GenaiWheelLicense -WheelDir $genaiWheelDir -LicenseDir $LicenseDir
    }
    if (-not $PythonOn) {
        # BUILD_WHEEL=OFF configures no setup.py, so the final else's hard gate must not fire.
        Write-Host "genai python wheel skipped (BUILD_WHEEL=OFF -- no target CPython import lib on this $TargetArch cross lane)"
    } elseif ($Cross -and (Test-Path (Join-Path $genaiWheelDir 'setup.py'))) {
        # bdist_wheel, as only it takes the --plat-name that -CrossStage appends; staged, never imported.
        Invoke-PythonWheelBuild -Python $Python -WorkingDir $genaiWheelDir `
            -Arguments 'setup.py bdist_wheel -d dist' `
            -ModuleName 'onnxruntime_genai' -CrossStage | Out-Null
    } elseif (Test-Path (Join-Path $genaiWheelDir 'setup.py')) {
        Write-Host 'Building onnxruntime-genai python wheel...'
        # -NoDeps matters: resolving genai-cuda's onnxruntime-gpu pulls PyPI's wheel over ours and loses the DML EP.
        Invoke-PythonWheelBuild -Python $Python -WorkingDir $genaiWheelDir `
            -Arguments '-m pip wheel . --no-deps --no-build-isolation -w dist' `
            -ModuleName 'onnxruntime_genai' -NoDeps | Out-Null
    } else {
        # BUILD_WHEEL=ON is set above, so a missing setup.py would silently drop the wheel.
        throw "genai wheel dir has no setup.py under $genaiWheelDir although BUILD_WHEEL=ON -- BUILD_WHEEL layout changed? Wheel would NOT be staged."
    }
    if ($PythonOn) { Assert-GenaiWheelLicense -DistDir (Join-Path $genaiWheelDir 'dist') -LicenseDir $LicenseDir }
}

$InstallDir = Initialize-SourceBuildScript -InstallDir $InstallDir -ScriptRoot $PSScriptRoot

# GenAI runs last in media-core (the Dockerfile's order), so ORT already exists with USE_DML=ON on both lanes.
$genaiTargetArch = Get-WindowsTargetArch
$genaiCross      = Test-WindowsCrossTarget -Arch $genaiTargetArch

$OnnxGenAiVersion = Get-SourceBuildVersion -Value $OnnxGenAiVersion -EnvironmentVariables @('ONNXRUNTIME_GENAI_VERSION', 'ONNX_GENAI_VERSION') -DefaultValue '0.20.0' -StripVPrefix

Write-Host "=== ONNX Runtime GenAI source build (v$OnnxGenAiVersion, Ninja+clang-cl) ==="
Write-Host "SourceDir: $SourceDir"
Write-Host "InstallDir: $InstallDir"

$genaiInstallDir = Join-Path $InstallDir 'lib\onnxruntime-genai-source'

$py = Get-SourceBuildPython
if (-not (Test-Path $py.Exe)) { throw "Python not found at $($py.Exe)" }
Write-Host "Using Python: $($py.Exe)"

# Install pip (source-built Python doesn't include it; idempotent shared helper)
Install-CpythonPip -Python $py

# No cmake/ninja here: the image ships both on PATH (scoop).
Write-Host 'Installing requests, setuptools, wheel via pip...'
Install-CpythonPipPin -Python $py -Name requests, setuptools, wheel, packaging -Option '--no-warn-script-location'

Initialize-ToolchainPythonEnvironment | Out-Null

Invoke-OrtSourceClone -SourceDir $SourceDir -Version $OnnxGenAiVersion -ExpectedCommit $env:ONNXRUNTIME_GENAI_WINDOWS_SOURCE_COMMIT `
    -RepoUrl 'https://github.com/microsoft/onnxruntime-genai.git' -FallbackRepoUrl (Get-OrtSourceFallbackRepoUrl -Name onnxruntime-genai) -VersionFile 'VERSION_INFO' | Out-Null

Set-Location $SourceDir

Install-GenaiSourcePatches -SourceDir $SourceDir -AssetRoot $scriptAssetRoot

# Build ONNX GenAI directly with cmake (bypass build.py which always builds examples)
$genaiBuildDir = Join-Path $SourceDir 'build\Windows-ClangCL\Release'
$genaiCudaArgs = @(Get-GenaiCudaArgs -Cross $genaiCross -TargetArch $genaiTargetArch -PythonLibDir $py.LibDir)

# Cross-lane switches by target arch: DML on both, as ORT's arm64 DML EP is built and the nugets ship arm64.
$genaiDmlArg = '-DUSE_DML=ON'
# Off, ENABLE_PYTHON is the switch that matters: BUILD_WHEEL=OFF alone still builds and mis-links src/python.
$tpy = Get-TargetBuildPython
$genaiPythonOn = (-not $genaiCross) -or $tpy.Available
$genaiPythonArgs = if ($genaiPythonOn) { @('-DBUILD_WHEEL=ON') } else {
    Write-Warning "GenAI: python bindings OFF -- no target CPython import lib at $($tpy.Lib)"
    @('-DENABLE_PYTHON=OFF', '-DBUILD_WHEEL=OFF')
}
# The triple rides in this CMAKE_CXX_FLAGS: defining it on the command line bypasses Get-CMakeCrossArgs' *_INIT.
$genaiTargetFlag = if ($genaiCross) { " --target=$(Get-ClangTargetTriple -Arch $genaiTargetArch)" } else { '' }
# This explicit CMAKE_CXX_FLAGS replaces Invoke-CmakeConfigure's *_INIT floor, so it names the floor itself (CON265).
$genaiIsaFlag = "$(Get-WindowsTargetSimdFlags -Arch $genaiTargetArch)"
if ($genaiIsaFlag) { $genaiTargetFlag += " $genaiIsaFlag" }
# Python link inputs name the target build: LIBPATH for shared targets, $env:LIB for the MODULE target.
$genaiPyLinkArgs = if ($genaiPythonOn) { @("-DCMAKE_SHARED_LINKER_FLAGS:STRING=/LIBPATH:$($tpy.LibDir)") } else { @() }
if ($genaiCross -and $genaiPythonOn) {
    $env:LIB = "$($tpy.LibDir);$env:LIB"
    Write-Host "GenAI: python bindings ON for the cross lane (#120 step 2) -- TARGET import lib dir $($tpy.LibDir) on LIB + LIBPATH"
}

$cmakeExtraGenAi = @(
    '-DCMAKE_POSITION_INDEPENDENT_CODE=ON'
    '-DUSE_TRT_RTX=OFF', $genaiDmlArg
    # $genaiPythonArgs is appended with + below: inline, the array would space-join into one token.
    '-DENABLE_JAVA=OFF'
    # Telemetry stays off by local policy; any bundled-zlib failure needs its own repro.
    '-DENABLE_TELEMETRY=OFF'
    '-DPUBLISH_JAVA_MAVEN_LOCAL=OFF'
    '-DBUILD_EXAMPLES=OFF', '-DBUILD_TESTING=OFF'
    # ENABLE_TESTS, not BUILD_TESTING, gates test\, and a CPU build cannot link unit_tests (unexported internals).
    '-DENABLE_TESTS=OFF'
    # No source here uses modules, and the C++20 scan does not find clang's own headers.
    '-DCMAKE_CXX_SCAN_FOR_MODULES=OFF'
    "-DCMAKE_CXX_FLAGS:STRING=/GR /EHsc $(Get-WarningNoiseSuppressionFlags)$genaiTargetFlag"
) + $genaiPythonArgs + $genaiPyLinkArgs + $genaiCudaArgs + @(Get-GenaiGuidanceCmakeArgs -TargetArch $genaiTargetArch)
# `Python_*` for genai's find_package(Python), `PYTHON_*` for its vendored pybind11's FindPythonLibsNew.
$cmakeExtraGenAi += Get-PythonCMakeHintArgs -Python $tpy -Prefix @('Python', 'PYTHON')
# ortlib.cmake wants include\ and lib\ with the DLL beside its import lib; the chain's layout differs, so this copy stands in.
function New-GenaiOrtHome {
    param([Parameter(Mandatory)][string]$OrtRoot, [Parameter(Mandatory)][string]$ShimRoot)
    $headerDir = Join-Path $OrtRoot 'include\onnxruntime'
    $linkFiles = @((Join-Path $OrtRoot 'lib\onnxruntime.lib'), (Join-Path $OrtRoot 'bin\onnxruntime.dll'))
    $required = @((Join-Path $headerDir 'onnxruntime_c_api.h'), (Join-Path $headerDir 'dml_provider_factory.h')) + $linkFiles
    foreach ($file in $required) {
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
            throw "GenAI: the chain ONNX Runtime has no $file; ORT is built before GenAI, with USE_DML=ON on every lane"
        }
    }
    Initialize-BuildDirectory -Path $ShimRoot -Empty -ChildDirectory include, lib
    Copy-Item -Path (Join-Path $headerDir '*') -Destination (Join-Path $ShimRoot 'include') -Recurse -Force
    Copy-Item -LiteralPath $linkFiles -Destination (Join-Path $ShimRoot 'lib') -Force
    ConvertTo-OrtGatePath $ShimRoot
}

# ORT_HOME is typed as ortlib.cmake reads it undeclared; both fetch fallbacks aim at an empty dir, so they fail configure.
function Get-GenaiOrtCmakeArgs {
    param([Parameter(Mandatory)][string]$OrtHome, [Parameter(Mandatory)][string]$FetchBlockDir)
    $blocked = ConvertTo-OrtGatePath $FetchBlockDir
    "-DORT_HOME:PATH=$(ConvertTo-OrtGatePath $OrtHome)"
    "-DFETCHCONTENT_SOURCE_DIR_ORTLIB:PATH=$blocked"
    "-DFETCHCONTENT_SOURCE_DIR_ONNXRUNTIME:PATH=$blocked"
}

# Gate on what configure wrote: the shim as ORT_HOME, no fetched ORT, the fetch block cached, every compile and link on the shim.
function Get-GenaiOrtConfigureFinding {
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$ConfigureLog,
        [Parameter(Mandatory)][AllowEmptyString()][string]$CMakeCache,
        [Parameter(Mandatory)][AllowEmptyString()][string]$BuildNinja,
        [Parameter(Mandatory)][string]$OrtHome,
        [Parameter(Mandatory)][string]$FetchBlockDir
    )
    $shim = ConvertTo-OrtGatePath $OrtHome
    $isPath = { param([string]$Seen, [string]$Want) (ConvertTo-OrtGatePath $Seen) -ieq $Want }
    $fetchMark = '(?i)Using ONNX Runtime package|ONNX Runtime URL:|pkgs\.dev\.azure\.com|Microsoft\.ML\.OnnxRuntime|onnxruntime/releases/download|/_deps/(ortlib|onnxruntime)-(src|subbuild|build)\b'
    $logLines = [string[]]@($ConfigureLog -split '\r?\n')
    $logLines | Where-Object { $_.Replace('\', '/') -match $fetchMark } | ForEach-Object { "configure names a downloaded ONNX Runtime: $($_.Trim())" }
    $grab = { param([string]$Pattern) foreach ($logLine in $logLines) { if ($logLine -match $Pattern) { $Matches['v'] } } }
    $homeSeen = @(& $grab 'Using ONNX Runtime from:\s*(?<v>.*?)\s*\[absolute\]')
    if ($homeSeen.Count -eq 0) { "the configure log has no 'Using ONNX Runtime from: ... [absolute]' line, so ortlib.cmake did not take ORT_HOME" }
    $homeSeen | Where-Object { -not (& $isPath $_ $shim) } | ForEach-Object { "ortlib.cmake took ORT_HOME '$_', not the chain shim $shim" }
    foreach ($dirVar in @(@{ Name = 'ORT_HEADER_DIR'; Want = "$shim/include" }, @{ Name = 'ORT_LIB_DIR'; Want = "$shim/lib" })) {
        $dirSeen = @(& $grab "(?<![\w-])$($dirVar.Name):\s*(?<v>.*?)\s*$")
        if ($dirSeen.Count -eq 0) { "the configure log has no $($dirVar.Name) line" }
        $dirSeen | Where-Object { -not (& $isPath $_ $dirVar.Want) } | ForEach-Object { "ortlib.cmake set $($dirVar.Name) to '$_', not $($dirVar.Want)" }
    }
    $cacheVars = Get-CmakeCacheMap -Text $CMakeCache
    $blocked = ConvertTo-OrtGatePath $FetchBlockDir
    $pins = [ordered]@{ ORT_HOME = $shim; FETCHCONTENT_SOURCE_DIR_ORTLIB = $blocked; FETCHCONTENT_SOURCE_DIR_ONNXRUNTIME = $blocked }
    if ($cacheVars.Count -eq 0) { 'CMakeCache.txt is missing or has no entries, so ORT_HOME and the fetch block cannot be checked' }
    else {
        foreach ($name in $pins.Keys) {
            if (-not $cacheVars.Contains($name)) { "CMakeCache.txt has no $name" }
            elseif (-not (& $isPath $cacheVars[$name] $pins[$name])) { "CMakeCache.txt has $name=$($cacheVars[$name]), not $($pins[$name])" }
        }
    }
    $cacheVars.Keys | Where-Object { $cacheVars[$_].Replace('\', '/') -match $fetchMark } |
        ForEach-Object { "CMakeCache.txt names a downloaded ONNX Runtime: $_=$($cacheVars[$_])" }
    if ([string]::IsNullOrWhiteSpace($BuildNinja)) { return 'build.ninja is missing or empty, so the compile and link lines cannot be checked' }
    Get-GenaiOrtNinjaFinding -BuildNinja $BuildNinja -Shim $shim
}

# build.ninja half of the gate: a statement is its `build` line plus the indented `name = value` lines right under it.
function Get-GenaiOrtNinjaFinding {
    param([Parameter(Mandatory)][string]$BuildNinja, [Parameter(Mandatory)][string]$Shim)
    $ninja = $BuildNinja.Replace('\', '/')
    $incFlag = "(?i)(^|\s)`"?[-/]I\s*`"?$([regex]::Escape("$Shim/include"))`"?(\s|$)"
    $libPathFlag = "(?i)[-/]LIBPATH:`"?$([regex]::Escape("$Shim/lib"))`"?(\s|$)"
    $unshimmed = [System.Collections.Generic.List[string]]::new()
    $compiles = 0
    $genaiLinks = 0
    foreach ($chunk in [regex]::Split($ninja, '(?m)^(?=build )')) {
        if ($chunk -notmatch '^build (?<out>(?:\$.|[^:$\r\n])+):') { continue }
        $outputs = $Matches['out'].Trim()
        $varBlock = [regex]::Match($chunk, '\A[^\r\n]*\r?\n(?<vars>(?:[ \t]+\w+[ \t]*=[^\r\n]*(?:\r?\n|\z))*)').Groups['vars'].Value
        $var = if ($varBlock.Trim()) { ConvertFrom-StringData -StringData $varBlock } else { @{} }
        if ($outputs -match '/onnxruntime-genai-obj\.dir/') {
            $compiles++
            if ("$($var['INCLUDES'])" -notmatch $incFlag) { $unshimmed.Add($outputs) }
        }
        $linked = "$($var['LINK_LIBRARIES'])"
        if ($linked -notmatch '(?i)(^|[\s"/])onnxruntime\.lib("|\s|$)') { continue }
        if ($outputs -match '(^|[\s/])onnxruntime-genai\.dll(\s|$)') { $genaiLinks++ }
        if ("$($var['LINK_PATH'])" -notmatch $libPathFlag) { "$outputs links onnxruntime.lib without $Shim/lib on its LINK_PATH" }
        foreach ($abs in [regex]::Matches($linked, '(?i)"?(?<p>[^\s"]*/onnxruntime\.lib)"?')) {
            if ($abs.Groups['p'].Value -ine "$Shim/lib/onnxruntime.lib") { "$outputs links $($abs.Groups['p'].Value), not the chain shim's import library" }
        }
    }
    if ($compiles -eq 0) { 'build.ninja has no compile statement for onnxruntime-genai-obj' }
    if ($unshimmed.Count -gt 0) { "$($unshimmed.Count) of $compiles GenAI compiles lack -I$Shim/include, first: $($unshimmed[0])" }
    if ($genaiLinks -eq 0) { 'build.ninja has no onnxruntime-genai.dll link that names onnxruntime.lib' }
    if ($ninja -match '(?i)/_deps/(ortlib|onnxruntime)-(src|subbuild|build)\b|Microsoft\.ML\.OnnxRuntime') { "build.ninja names a downloaded ONNX Runtime ($($Matches[0]))" }
}

# Files named like chain ORT files must carry its bytes (-ForbidCopies: none at all); a foreign ORT under a new name is not covered.
function Get-GenaiOrtTreeFinding {
    param([Parameter(Mandatory)][string]$TreeRoot, [Parameter(Mandatory)][string]$OrtRoot, [switch]$ForbidCopies)
    $walk = [System.IO.EnumerationOptions]@{ RecurseSubdirectories = $true; AttributesToSkip = [System.IO.FileAttributes]0; IgnoreInaccessible = $false }
    $chainIndex = Get-OrtGateDirectoryIndex -OrtRoot $OrtRoot -Consumer Genai
    $chainSha = $chainIndex.Sha
    foreach ($anchor in 'onnxruntime_c_api.h', 'onnxruntime.lib', 'onnxruntime.dll') {
        if (-not $chainSha.ContainsKey($anchor)) { "the chain ONNX Runtime at $OrtRoot has no $anchor to compare against" }
    }
    if (-not (Test-Path -LiteralPath $TreeRoot -PathType Container)) { return "no tree at $TreeRoot to check" }
    foreach ($dir in [System.IO.Directory]::EnumerateDirectories($TreeRoot, '*', $walk)) {
        if ([System.IO.Path]::GetFileName($dir) -match '^(ortlib|onnxruntime)-(src|subbuild|build)$') { "FetchContent populated ONNX Runtime content at $dir" }
    }
    foreach ($file in [System.IO.Directory]::EnumerateFiles($TreeRoot, '*', $walk)) {
        $leaf = [System.IO.Path]::GetFileName($file)
        if ($leaf -match '(?i)^(microsoft\.ml\.)?onnxruntime(?![_-](genai|extensions)).*\.(zip|nupkg|tgz|txz|tar|gz|xz|bz2|7z|whl|aar)$') { "an ONNX Runtime archive sits in the tree: $file" }
        if (-not $chainSha.ContainsKey($leaf)) { continue }
        if ($ForbidCopies) { "an ONNX Runtime file ships inside the GenAI install: $file"; continue }
        Get-OrtGateNameFinding -Path $file -Index $chainIndex
    }
}

Install-GenaiRustTarget -TargetArch $genaiTargetArch -AssetRoot $scriptAssetRoot
# Inside the source tree, so the fetched crates leave with it and never reach a committed layer.
$genaiCargoHomeBefore = $env:CARGO_HOME
$genaiRustWrapperBefore = $env:RUSTC_WRAPPER
$env:CARGO_HOME = Join-Path $SourceDir 'cargo-home'
$env:RUSTC_WRAPPER = Get-GenaiRustWrapper -Sccache (Get-SourceBuildSccache)
# llguidance links into the shipped GenAI DLL, so its crates take the lane's Rust floor, target-scoped as gst-plugins-rs does (CON265).
$genaiRustFlagsVar = "CARGO_TARGET_$((Get-RustTargetTriple -Arch $genaiTargetArch).ToUpperInvariant() -replace '-', '_')_RUSTFLAGS"
$genaiRustFlagsBefore = [Environment]::GetEnvironmentVariable($genaiRustFlagsVar)
$genaiRustFloor = Get-WindowsTargetRustFlags -Arch $genaiTargetArch
Set-GenaiRustFloor $genaiRustFlagsVar $genaiRustFloor

$genaiOrtRoot = Join-Path $InstallDir 'lib\onnxruntime-source'
$genaiOrtHome = New-GenaiOrtHome -OrtRoot $genaiOrtRoot -ShimRoot (Join-Path $SourceDir 'ort-home')
$genaiOrtBlock = Join-Path $SourceDir 'ort-fetch-blocked'
$null = New-Item -ItemType Directory -Force -Path $genaiOrtBlock
$genaiOrtArgs = @(Get-GenaiOrtCmakeArgs -OrtHome $genaiOrtHome -FetchBlockDir $genaiOrtBlock)
$cmakeExtraGenAi += $genaiOrtArgs
$cmakeExtraGenAi += Get-GenaiExtensionsCmakeArgs -SourceDir $SourceDir
$genaiLlguidanceUpstream = Get-GenaiLlguidanceUpstreamDir -AssetRoot $scriptAssetRoot -ScriptRoot $PSScriptRoot
$cmakeExtraGenAi += Get-GenaiLlguidanceCmakeArgs -SourceDir $SourceDir -UpstreamDir $genaiLlguidanceUpstream -PythonExe $py.Exe
Write-Host "GenAI ONNX Runtime: the chain's at $genaiOrtRoot through $genaiOrtHome; ortlib/onnxruntime FetchContent blocked at $genaiOrtBlock"
$genaiCfgLog = Get-PersistentBuildLogPath -FallbackDir $genaiBuildDir -Name 'onnx-genai-configure.log'
Invoke-CmakeConfigure -SourceDir $SourceDir -BuildDir $genaiBuildDir -ExtraArgs $cmakeExtraGenAi -InstallPrefix $genaiInstallDir 2>&1 |
    Tee-Object -FilePath $genaiCfgLog
$genaiRecord = @{}
foreach ($recordFile in @($genaiCfgLog, (Join-Path $genaiBuildDir 'CMakeCache.txt'), (Join-Path $genaiBuildDir 'build.ninja'))) {
    $genaiRecord[(Split-Path $recordFile -Leaf)] = if (Test-Path -LiteralPath $recordFile -PathType Leaf) { [System.IO.File]::ReadAllText($recordFile) } else { '' }
}
$genaiOrtCfg = @(Get-GenaiOrtConfigureFinding -ConfigureLog $genaiRecord['onnx-genai-configure.log'] -CMakeCache $genaiRecord['CMakeCache.txt'] `
        -BuildNinja $genaiRecord['build.ninja'] -OrtHome $genaiOrtHome -FetchBlockDir $genaiOrtBlock) +
    @(Get-GenaiOrtTreeFinding -TreeRoot $SourceDir -OrtRoot $genaiOrtRoot)
if ($genaiOrtCfg.Count -gt 0) { throw "GenAI ONNX Runtime configure gate ($genaiCfgLog): $($genaiOrtCfg -join '; ')" }
Write-Host "GenAI ONNX Runtime gate OK ($genaiCfgLog): ORT_HOME is the chain shim, no ORT fetched, every ORT file in the tree is the chain's"

# Patch build.ninja to strip MSVC-only flags clang-cl errors on
Update-NinjaFile -NinjaFile (Join-Path $genaiBuildDir 'build.ninja') -StripPatterns @(
    '/Qspectre',
    '(?<=\s)/WX(?=\s)'
)

# Without -LogFile this stage writes no ninja log, not even the failure tail.
$genaiLog = Get-PersistentBuildLogPath -Name 'onnx-genai-ninja.log' -FallbackDir $genaiBuildDir
# MemGBPerJob 2: this nvcc workload peaks near 1 GB per process, and the retry ladder drops to -j1 on OOM.
Invoke-NinjaBuildWithRetry -BuildDir $genaiBuildDir -RetryJobs 1 -MemGBPerJob 2 -Install -LogFile $genaiLog
# Hit-rate evidence on STDERR - survives the 2MiB step-log clip (backlog #3).
Write-SccacheStatsToStderr -Advanced -RequireRemote

Install-GenaiBuiltArtifacts -SourceDir $SourceDir -BuildDir $genaiBuildDir -InstallDir $genaiInstallDir

Assert-GenaiGuidance -BuildDir $genaiBuildDir -GenaiDll (Join-Path $genaiInstallDir 'lib/onnxruntime-genai.dll') -TargetArch $genaiTargetArch
Assert-GenaiLlguidanceLock -LlguidanceDir (Join-Path $SourceDir 'llguidance-source') -UpstreamDir $genaiLlguidanceUpstream -PythonExe $py.Exe
Install-GenaiLlguidanceCrateLicense -LlguidanceDir (Join-Path $SourceDir 'llguidance-source') -UpstreamDir $genaiLlguidanceUpstream -InstallDir $genaiInstallDir `
    -Target (Get-RustTargetTriple -Arch $genaiTargetArch) -PythonExe $py.Exe -Stager (Get-GenaiCargoLicenseStager -AssetRoot $scriptAssetRoot -ScriptRoot $PSScriptRoot)

# genai loads D3D12Core.dll from its own dir; an unpinned -Recurse finds arm64's first and breaks DML on x64.
$d3d12ArchDir = (Get-WindowsRuntimeIdentifier) -replace '^win-', ''
Copy-SidecarDll -SidecarName 'D3D12Core.dll' -SearchDir $genaiBuildDir `
    -SidecarFilter { $_.FullName -match '\\(_deps|__nuget)\\' -and $_.Directory.Name -eq $d3d12ArchDir } `
    -Destination (Join-Path $genaiInstallDir 'lib') `
    -Reason 'the DML runtime will fail to init the Agility SDK device. Verify the Microsoft.Direct3D.D3D12 NuGet restore'
$genaiLicenseDir = Join-Path $genaiInstallDir 'licenses\onnxruntime-genai'
Install-GenaiD3D12License -BuildDir $genaiBuildDir -Dll (Join-Path $genaiInstallDir 'lib\D3D12Core.dll') -LicenseDir $genaiLicenseDir

Invoke-GenaiWheelStage -BuildDir $genaiBuildDir -LicenseDir $genaiLicenseDir -Python $py -PythonOn $genaiPythonOn -Cross $genaiCross -TargetArch $genaiTargetArch

# Again after the build (a build-time fetch lands in the tree too), and the install must hold no ORT copy of its own.
$genaiOrtPost = @(Get-GenaiOrtTreeFinding -TreeRoot $SourceDir -OrtRoot $genaiOrtRoot) + @(Get-GenaiOrtTreeFinding -TreeRoot $genaiInstallDir -OrtRoot $genaiOrtRoot -ForbidCopies)
# G2 throws on those findings too (one throw point), and stamps GenAI for G1 only on a clean pass.
Assert-ChainOrtOnly -Consumer 'genai' -OrtRoot $genaiOrtRoot -TreeRoot $SourceDir -Shim $genaiOrtHome -Log $genaiCfgLog -Finding $genaiOrtPost -CmakeBuildDir $genaiBuildDir

$env:CARGO_HOME = $genaiCargoHomeBefore
$env:RUSTC_WRAPPER = $genaiRustWrapperBefore
[Environment]::SetEnvironmentVariable($genaiRustFlagsVar, $genaiRustFlagsBefore)
Remove-SourceBuildTree -Path $SourceDir

Write-Host '=== ONNX Runtime GenAI source build completed ==='
Write-Host "Artifacts at: $genaiInstallDir"

# Explicit success -- see Complete-SourceBuild in WindowsSourceBuild.Common.psm1 for why.
exit 0