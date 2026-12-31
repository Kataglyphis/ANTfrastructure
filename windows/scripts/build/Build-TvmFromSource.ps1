# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT

#requires -Version 7.0

param(
    [string]$SourceDir = 'C:\temp\tvm-src',
    [string]$InstallDir = '',
    [string]$TvmVersion = '',
    [string]$BuildType = 'Release',
    [switch]$SkipPython
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'  # fail-fast when run standalone (Invoke-SourceBuildChain sets this in-scope for the media run)

# #108: shared assets sit beside this script in the FLAT container mount, one level up in the repo.
$scriptAssetRoot = if (Test-Path (Join-Path $PSScriptRoot 'modules')) { $PSScriptRoot } else { Split-Path $PSScriptRoot -Parent }
$modulePath = Join-Path $scriptAssetRoot 'modules\WindowsSourceBuild.Common.psm1'
if (-not (Get-Module -Name ([IO.Path]::GetFileNameWithoutExtension($modulePath)))) { Import-Module $modulePath }

$InstallDir = Initialize-SourceBuildScript -InstallDir $InstallDir -ScriptRoot $PSScriptRoot

# scikit-build-core cannot cross-package, so the cross lane assembles both python wheels itself.
$tvmLeafModule = Join-Path $scriptAssetRoot 'modules\WindowsTvm.Common.psm1'
if (-not (Test-Path $tvmLeafModule)) { throw "Required module not found: $tvmLeafModule -- the media-tvm RUN must mount the tvmmods stage (Dockerfile.media-builder)" }
if (-not (Get-Module -Name ([IO.Path]::GetFileNameWithoutExtension($tvmLeafModule)))) { Import-Module $tvmLeafModule }

# rocm lane: the OpenCL runtime always; ROCm codegen + runtime only with the TVM_ROCM=1 spike switch.
function Get-TvmRocmPlan {
    param([Parameter(Mandatory)][hashtable]$GpuEnv, [bool]$Cross, [string]$SpikeFlag)
    $onLane = [bool]($GpuEnv.HasRocm -and -not $Cross)
    $rocm = $onLane -and $SpikeFlag -eq '1'
    return [pscustomobject]@{
        OnLane       = $onLane
        Rocm         = $rocm
        RocmRoot     = if ($onLane) { $GpuEnv.RocmRoot } else { $null }
        # find_rocm reads $env:ROCM_PATH even with USE_ROCM=OFF: TheRock's include dir + HIP defines on every TU.
        HideRocmPath = $onLane -and -not $rocm
    }
}

# Off the spike this is byte-for-byte the cpu/nvidia list.
function Get-TvmLlvmTargetList {
    param([bool]$Rocm)
    if ($Rocm) { return 'X86;AArch64;NVPTX;AMDGPU' }
    return 'X86;AArch64;NVPTX'
}

# Appended after the shared list (cmake keeps the last -D), so @() leaves cpu/nvidia untouched.
function Get-TvmRocmCmakeArgs {
    param([Parameter(Mandatory)]$Plan)
    if (-not $Plan.OnLane) { return @() }
    $rocmArgs = @('-DUSE_OPENCL=ON')
    if ($Plan.Rocm) {
        $root = $Plan.RocmRoot -replace '\\', '/'
        # Pre-seeded, so FindROCM does not depend on the rocm-lane package-prefix isolation.
        $rocmArgs += "-DUSE_ROCM=$root", "-DROCM_HIPHCC_LIBRARY=$root/lib/amdhip64.lib"
    }
    return $rocmArgs
}

# The patches the ROCm spike carries: no HSA on Windows, and rocm.py's Linux-only lookups.
function Get-TvmRocmPatchSpec {
    return @(
        @{ File = 'src\backend\rocm\runtime\rocm_device_api.cc'; Description = 'TVM ROCm: drop <hsa/hsa.h> (Windows ROCm ships no HSA)'
            Pattern = '#include <hsa/hsa\.h>\r?\n'; Replacement = ''; Done = '\A(?![\s\S]*hsa/hsa\.h)'; Gone = '<hsa/hsa\.h>' }
        @{ File = 'src\backend\rocm\runtime\rocm_device_api.cc'; Description = 'TVM ROCm: kExist asks HIP, not hsa_init'
            Pattern = 'if \(hsa_init\(\) == HSA_STATUS_SUCCESS\) \{\s*int dev;\s*ROCM_CALL\(hipGetDeviceCount\(&dev\)\);\s*value = dev > device\.device_id \? 1 : 0;\s*hsa_shut_down\(\);\s*\} else \{\s*value = 0;\s*\}'
            Replacement = 'int dev = 0;  /* kataglyphis: HIP kExist */ value = (hipGetDeviceCount(&dev) == hipSuccess && dev > device.device_id) ? 1 : 0;'
            Done = 'kataglyphis: HIP kExist'; Gone = 'hsa_init|hsa_shut_down|HSA_STATUS' }
        @{ File = 'python\tvm\support\rocm.py'; Description = 'TVM rocm.py: import shutil'
            Pattern = '(?m)^import subprocess(\r?\n)'; Replacement = 'import shutil$1import subprocess$1'; Done = '(?m)^import shutil\r?$'; Gone = '' }
        @{ File = 'python\tvm\support\rocm.py'; Description = 'TVM rocm.py: ld.lld via PATHEXT, then TheRock lib\llvm\bin'
            Pattern = '(?m)^([ \t]*)valid_list = \[utils\.which\(x\) for x in lld_list\](\r?\n)'
            Replacement = '$1lld_list += [os.path.join(os.environ["ROCM_PATH"], "lib", "llvm", "bin", "ld.lld")] if os.environ.get("ROCM_PATH") else []$2$1valid_list = [utils.which(x) or shutil.which(x) for x in lld_list]$2'
            Done = 'utils\.which\(x\) or shutil\.which\(x\)'; Gone = 'valid_list = \[utils\.which\(x\) for x in lld_list\]' }
        @{ File = 'python\tvm\support\rocm.py'; Description = 'TVM rocm.py: device bitcode from HIP_DEVICE_LIB_PATH'
            Pattern = '(?m)^([ \t]*)if rocdl_dir is None:(\r?\n)([ \t]*)rocm_path = find_rocm_path\(\)'
            Replacement = '$1if rocdl_dir is None and os.path.isdir(os.environ.get("HIP_DEVICE_LIB_PATH", "")):$2$3rocdl_dir = os.environ["HIP_DEVICE_LIB_PATH"]$2$1if rocdl_dir is None:$2$3rocm_path = find_rocm_path()'
            Done = 'rocdl_dir = os\.environ\["HIP_DEVICE_LIB_PATH"\]'; Gone = '' }
        @{ File = 'python\tvm\support\rocm.py'; Description = 'TVM rocm.py: pre-2023 oclc control bitcode optional'
            Pattern = 'n not in \{"irif"\}'
            Replacement = 'n not in {"irif", "oclc_daz_opt_on", "oclc_daz_opt_off", "oclc_correctly_rounded_sqrt_on", "oclc_correctly_rounded_sqrt_off"}'
            Done = '"oclc_correctly_rounded_sqrt_off"\}'; Gone = 'n not in \{"irif"\}' }
        @{ File = 'python\tvm\support\rocm.py'; Description = 'TVM rocm.py: no rocminfo on Windows falls back to the default arch'
            Pattern = 'except subprocess\.CalledProcessError:'; Replacement = 'except (subprocess.CalledProcessError, OSError):'
            Done = 'except \(subprocess\.CalledProcessError, OSError\):'; Gone = 'except subprocess\.CalledProcessError:' }
    )
}

function Invoke-TvmRocmSourcePatch {
    param([Parameter(Mandatory)][string]$SourceDir)
    foreach ($spec in Get-TvmRocmPatchSpec) {
        $path = Join-Path $SourceDir $spec.File
        [void](Invoke-InlineRegexPatch -Path $path -Require -Pattern $spec.Pattern -Replacement $spec.Replacement `
                -SkipIfMatch $spec.Done -AssertGone $spec.Gone -Description $spec.Description)
        if ([System.IO.File]::ReadAllText($path) -notmatch $spec.Done) { throw "$($spec.Description): did not land in $path -- upstream layout changed" }
    }
}

function Assert-TvmLlvmConfigNotRocm {
    param([string]$LlvmConfig, [string]$RocmRoot)
    if (-not $LlvmConfig -or -not $RocmRoot) { return }
    if ($LlvmConfig.StartsWith($RocmRoot.TrimEnd('\') + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "TVM: llvm-config resolves into the ROCm tree ($LlvmConfig) -- AMD's LLVM fork must never reach PATH; TVM would bind to it instead of the pinned LLVM"
    }
}

function Test-TvmLlvmHasAmdgpu {
    param([AllowEmptyString()][string]$TargetsBuilt)
    return @("$TargetsBuilt".Trim() -split '[\s;]+') -ccontains 'AMDGPU'
}

function Assert-TvmLlvmHasAmdgpu {
    param([string]$TargetsBuilt, [string]$LlvmConfig)
    if (-not (Test-TvmLlvmHasAmdgpu -TargetsBuilt $TargetsBuilt)) {
        throw "TVM ROCm spike: $LlvmConfig has no AMDGPU target (targets-built: '$("$TargetsBuilt".Trim())') -- the rocm codegen cannot emit hsaco"
    }
}

# `llvm-config --targets-built` ("AArch64 X86"), trimmed.
function Get-TvmLlvmTargetsBuilt {
    param([Parameter(Mandatory)][string]$LlvmConfig)
    return ((Invoke-ShieldedNative -Label 'llvm-config --targets-built' -CommandLine """$LlvmConfig"" --targets-built" -Quiet) | Out-String).Trim()
}

# The marker's form of a --targets-built line: 'AArch64 X86' -> 'AArch64;X86'.
function ConvertTo-TvmLlvmTargetString {
    param([AllowEmptyString()][string]$TargetsBuilt)
    return (@("$TargetsBuilt".Trim() -split '[\s;]+' | Where-Object { $_ }) -join ';')
}

# PATH's llvm-config, else a minimal LLVM; on the spike the toolchain's (no AMDGPU) counts as absent.
function Get-TvmLlvmChoice {
    param([string]$PathLlvmConfig, [bool]$Rocm, [bool]$Cross, [Parameter(Mandatory)][scriptblock]$GetTargetsBuilt)
    if ($Cross) { return [pscustomobject]@{ BuildMinimal = $false; LlvmConfig = $null; Targets = ''; Why = 'cross lane: runtime-only, no LLVM' } }
    $minimal = [pscustomobject]@{ BuildMinimal = $true; LlvmConfig = $null; Targets = (Get-TvmLlvmTargetList -Rocm $Rocm); Why = 'llvm-config.exe not on PATH (scoop LLVM never ships it)' }
    if (-not $PathLlvmConfig) { return $minimal }
    if ($Rocm) {
        $built = "$(& $GetTargetsBuilt $PathLlvmConfig)".Trim()
        if (-not (Test-TvmLlvmHasAmdgpu -TargetsBuilt $built)) {
            $minimal.Why = "TVM ROCm spike: $PathLlvmConfig has no AMDGPU target (targets-built: '$built')"
            return $minimal
        }
    }
    return [pscustomobject]@{ BuildMinimal = $false; LlvmConfig = $PathLlvmConfig; Targets = ''; Why = 'llvm-config.exe on PATH' }
}

# Read by windows\scripts\build\rocm-checks\TVM.ps1: what the rocm-lane TVM build enabled.
function Get-TvmRocmFeatureMarker {
    param([Parameter(Mandatory)]$Plan, [Parameter(Mandatory)][string]$LlvmTargets)
    return @(
        '# Written by Build-TvmFromSource.ps1 on the rocm lane; read by rocm-checks\TVM.ps1.'
        "TVM_ROCM=$(if ($Plan.Rocm) { '1' } else { '0' })"
        'USE_OPENCL=ON'
        "USE_ROCM=$(if ($Plan.Rocm) { $Plan.RocmRoot -replace '\\', '/' } else { 'OFF' })"
        "LLVM_TARGETS=$LlvmTargets"
    )
}

# Cross apache-tvm-ffi: a standalone tvm-ffi build's Cython core, linked against -Python's import lib, beside tvm_ffi\ with its DLLs; the packed wheel's path.
function New-TvmFfiCrossWheel {
    param(
        [Parameter(Mandatory)][hashtable]$Python,
        [Parameter(Mandatory)][string]$TvmFfiSrc,
        [Parameter(Mandatory)][string]$BuildDir,
        [Parameter(Mandatory)][string]$StageDir,
        [Parameter(Mandatory)][string]$OutDir,
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string]$PackExe,
        [string[]]$RequiresDist = @(),
        [Parameter(Mandatory)][string]$AbiTag,
        [string]$BuildType = 'Release',
        [string]$Summary = ''
    )
    # The Cython module exists only with tvm-ffi as root; the wheel ships the tvm_ffi.dll core.pyd linked against.
    $ffiPyArgs = @(
        "-DCMAKE_BUILD_TYPE=$BuildType"
        # An explicit CMAKE_CXX_FLAGS replaces CMake's MSVC init flags, /EHsc and the ISA floor (CON265) included.
        "-DCMAKE_CXX_FLAGS:STRING=/EHsc -Wno-unknown-attributes $(Get-WarningNoiseSuppressionFlags) $(Get-WindowsTargetSimdFlags)".TrimEnd()
        '-DTVM_FFI_BUILD_PYTHON_MODULE=ON'
        '-DTVM_FFI_BUILD_TESTS=OFF'
    ) + @(Get-PythonCMakeHintArgs -Python $Python -Prefix 'Python' -ForwardSlash) + @(Get-LlvmArchiverCmakeArg)
    Invoke-CmakeConfigure -SourceDir $TvmFfiSrc -BuildDir $BuildDir -InstallPrefix (Join-Path $BuildDir 'install') -ExtraArgs $ffiPyArgs | Out-Null
    if ($Python['FreeThreaded']) { [void](Assert-NinjaFreeThreadedDefine -BuildDir $BuildDir -Label 'apache-tvm-ffi') }
    $logName = "tvm-ffi-python-build$(if ($Python['FreeThreaded']) { "-$AbiTag" }).log"
    # To the host: the packed wheel's path is this function's only output.
    Invoke-NinjaBuildWithRetry -BuildDir $BuildDir -RetryJobs 1 -MemGBPerJob 2 -LogFile (Get-PersistentBuildLogPath -Name $logName -FallbackDir $BuildDir) -Targets @('tvm_ffi_cython') | Out-Host
    $corePyd = Get-UniqueBuildArtifact -Root $BuildDir -Filter 'core*.pyd' -Description 'tvm_ffi core*.pyd' -Context 'TVM cross'
    $wantExt = Get-PythonWheelTag
    # FindPython has no SOABI on Windows, so a bare core.pyd is valid; only a host-tagged name is wrong.
    if (Test-PythonExtensionHostTag -Name $corePyd.Name -TargetTag $wantExt) { throw "TVM cross: tvm_ffi core module is named $($corePyd.Name) -- a HOST EXT_SUFFIX tag, the target interpreter would never import it (expected '$wantExt' or a bare core.pyd)" }
    # tvm_ffi_testing.dll too: core.pyd imports it, and upstream's wheel ships it.
    $tvmFfiLibs = @(Get-ChildItem -Path $BuildDir -Recurse -File | Where-Object { $_.Name -in 'tvm_ffi.dll', 'tvm_ffi.lib', 'tvm_ffi_testing.dll' } | Group-Object Name | ForEach-Object { $_.Group | Select-Object -First 1 })
    foreach ($must in 'tvm_ffi.dll', 'tvm_ffi_testing.dll') {
        if (-not ($tvmFfiLibs | Where-Object { $_.Name -eq $must })) { throw "TVM cross: $must not produced by the standalone tvm-ffi build under $BuildDir" }
    }
    [void](Assert-DirectoryTargetArch -Path $corePyd.DirectoryName -Include @('core*.pyd') -MinCount 1 -Context 'tvm_ffi core module')
    if (Test-Path $StageDir) { Remove-Item -Path $StageDir -Recurse -Force }
    Initialize-AssembledPythonPackage -SourcePackage (Join-Path $TvmFfiSrc 'python\tvm_ffi') -PackageRoot $StageDir -PackageName tvm_ffi -Library @($tvmFfiLibs.FullName)
    Copy-Item -Path $corePyd.FullName -Destination (Join-Path $StageDir 'tvm_ffi') -Force
    foreach ($inc in @(@{ Src = 'include'; Dest = 'include' }, @{ Src = '3rdparty\dlpack\include'; Dest = '3rdparty\dlpack\include' })) {
        $srcDir = Join-Path $TvmFfiSrc $inc.Src
        if (Test-Path $srcDir) {
            $dst = Join-Path $StageDir "tvm_ffi\$($inc.Dest)"
            New-Item -Path $dst -ItemType Directory -Force | Out-Null
            Copy-Item -Path (Join-Path $srcDir '*') -Destination $dst -Recurse -Force
        }
    }
    # The twin is cpXY-cpXYt: the python tag drops the ABI's 't'.
    $metadata = @{ Name = 'apache-tvm-ffi'; Version = $Version; PackageRoot = $StageDir; PythonTag = ($AbiTag -replace 't$', ''); AbiTag = $AbiTag
        PlatformTag = $wantExt; RequiresDist = $RequiresDist; RequiresPython = '>=3.9'; Summary = $Summary }
    New-AssembledPythonWheel -Metadata $metadata -PackExe $PackExe -OutDir $OutDir
}

function Invoke-TvmCrossPythonWheels {
    param([string]$SourceDir, [string]$BuildDir, [string]$TvmLibOut, [string]$WheelStore,
        [string]$TvmVersion, [hashtable]$TargetPython, [hashtable]$HostPython, [string]$BuildType)

        # Assembled in the layout each package's libinfo expects: core.pyd beside tvm_ffi\, DLLs under <pkg>\lib.
        Switch-BuildPhase '5b. runtime python wheels (cross, assembled)'
        $tvmFfiSrc = Join-Path $SourceDir '3rdparty\tvm-ffi'
        $tvmPyproject = [System.IO.File]::ReadAllText((Join-Path $SourceDir 'pyproject.toml'))
        $ffiPyproject = [System.IO.File]::ReadAllText((Join-Path $tvmFfiSrc 'pyproject.toml'))
        $ffiVersion = Get-TvmFfiSourceVersion -SourceDir $SourceDir
        $ffiDeps = Get-PyprojectDependencies -PyprojectText $ffiPyproject
        $tvmPyVersion = ($TvmVersion -replace '^v', '')
        $wantExt = Get-PythonWheelTag
        $stage = Join-Path $BuildDir 'py-stage'
        if (Test-Path $stage) { Remove-Item -Path $stage -Recurse -Force }
        $wheelOut = Join-Path $stage 'dist'
        $ffiSummary = "tvm-ffi runtime for $wantExt, assembled from the tvm-ffi submodule TVM $TvmVersion vendors (Kataglyphis cross build)"
        [void](New-TvmFfiCrossWheel -Python $TargetPython -TvmFfiSrc $tvmFfiSrc -BuildDir (Join-Path $BuildDir 'tvm-ffi-py') -StageDir (Join-Path $stage 'ffi') `
                -OutDir $wheelOut -Version $ffiVersion -PackExe $HostPython.Exe -RequiresDist $ffiDeps -AbiTag (Get-PinnedPythonVersion).AbiTag -BuildType $BuildType -Summary $ffiSummary)
        # apache-tvm (runtime-only): no CPython module of its own, so py3-none like upstream's wheel.py-api, which an X.Yt venv installs too.
        $tvmRoot = Join-Path $stage 'tvm'
        Initialize-AssembledPythonPackage -SourcePackage (Join-Path $SourceDir 'python\tvm') -PackageRoot $tvmRoot -PackageName tvm -Library @((Join-Path $TvmLibOut 'tvm_runtime.dll'))
        [System.IO.File]::WriteAllText((Join-Path $tvmRoot 'tvm\_version.py'), "__version__ = `"$tvmPyVersion`"`n__version_tuple__ = ($($tvmPyVersion -replace '\.', ', '))`n")
        $metadata = @{ Name = 'apache-tvm'; Version = $tvmPyVersion; PackageRoot = $tvmRoot; PythonTag = 'py3'; AbiTag = 'none'; PlatformTag = $wantExt
            RequiresDist = (Get-PyprojectDependencies -PyprojectText $tvmPyproject); RequiresPython = '>=3.10'
            Summary = "Apache TVM $TvmVersion RUNTIME-ONLY python package for $wantExt (no tvm_compiler; Kataglyphis cross build)" }
        [void](New-AssembledPythonWheel -Metadata $metadata -PackExe $HostPython.Exe -OutDir $wheelOut)
        $stagedWheels = @(Save-PythonWheel -SourceDir $wheelOut -WheelDir $WheelStore -Required)
        if ($stagedWheels.Count -ne 2) { throw "TVM cross: expected 2 assembled wheels staged into $WheelStore, got $($stagedWheels.Count)" }
        foreach ($w in $stagedWheels) { Assert-WheelTargetArch -WheelPath $w }
        Write-Host "TVM cross: staged $($stagedWheels.Count) runtime python wheel(s) for $wantExt into ${wheelStore}: $(($stagedWheels | ForEach-Object { Split-Path $_ -Leaf }) -join ', ')"
        # The cp3XYt twin: the same assembly from its own tvm-ffi tree, built by a free-threaded venv against the target's python3XYt.lib.
        $ffiPlan = Get-FreeThreadedTwinPlan -Distribution 'apache-tvm-ffi'
        Write-Host $ffiPlan.Reason
        if ($ffiPlan.Build) {
            $ftAbi = Get-FreeThreadedAbiTag
            $ftVenv = 'C:\temp\ft-venv-tvm-ffi'
            $ftPy = New-FreeThreadedBuildPython -GilPython $HostPython -VenvDir $ftVenv -Package cython, wheel
            $twin = New-TvmFfiCrossWheel -Python $ftPy -TvmFfiSrc $tvmFfiSrc -BuildDir (Join-Path $BuildDir "tvm-ffi-py-$ftAbi") -StageDir (Join-Path $stage "ffi-$ftAbi") `
                -OutDir (Join-Path $stage "dist-$ftAbi") -Version $ffiVersion -PackExe $HostPython.Exe -RequiresDist $ffiDeps -AbiTag $ftAbi -BuildType $BuildType -Summary $ffiSummary
            [void](Save-FreeThreadedWheel -Wheel $twin -Distribution 'apache-tvm-ffi')
            Remove-Item -LiteralPath $ftVenv -Recurse -Force -ErrorAction SilentlyContinue
        }
        # Close the phase opened above, or the next script's first phase inherits it.
        Complete-CurrentBuildPhase
}

function Install-TvmCrossRuntime {
    param([string]$SourceDir, [string]$InstallDir, [string]$TvmInstallDir, [string]$BuildDir,
        [string]$BuildLog, [string]$BuildType, [bool]$CrossPython, [hashtable]$TargetPython,
        [hashtable]$HostPython, [string]$TvmVersion)

    # Staged by hand in the amd64 layout: `cmake --install` would install the unbuilt tvm_compiler.
    Invoke-NinjaBuildWithRetry -BuildDir $BuildDir -RetryJobs 1 -MemGBPerJob 2 -LogFile $BuildLog -Targets @('tvm_runtime')
    $tvmLibOut = Join-Path $TvmInstallDir 'lib'
    $tvmIncOut = Join-Path $TvmInstallDir 'include'
    New-Item -Path $tvmLibOut, $tvmIncOut -ItemType Directory -Force | Out-Null
    $runtimeBins = @(Get-ChildItem -Path $BuildDir -Recurse -Include 'tvm_runtime*.dll', 'tvm_runtime*.lib', 'tvm_ffi*.dll', 'tvm_ffi*.lib' -File)
    if (-not ($runtimeBins | Where-Object { $_.Name -eq 'tvm_runtime.dll' })) { throw "TVM cross: tvm_runtime.dll was not produced under $BuildDir" }
    Copy-SelectedBuildArtifacts -Artifact $runtimeBins -Destination $tvmLibOut
    # TVM's and tvm-ffi's include\tvm merge: copy contents, or PowerShell nests a second tvm\.
    $dlpackHeader = Get-ChildItem -Path (Join-Path $SourceDir '3rdparty\tvm-ffi') -Recurse -Filter 'dlpack.h' -File -ErrorAction SilentlyContinue | Select-Object -First 1
    $headerTrees = @(
        @{ Src = (Join-Path $SourceDir 'include\tvm');                 Dest = 'tvm' }
        @{ Src = (Join-Path $SourceDir '3rdparty\tvm-ffi\include\tvm'); Dest = 'tvm' }
    )
    if ($dlpackHeader) { $headerTrees += @{ Src = $dlpackHeader.DirectoryName; Dest = 'dlpack' } }
    else { Write-Warning 'TVM cross: dlpack.h not found under 3rdparty\tvm-ffi (upstream layout drift?) -- the runtime headers will not compile standalone' }
    foreach ($tree in $headerTrees) {
        if (-not (Test-Path $tree.Src)) { throw "TVM cross: header tree $($tree.Src) not found (upstream layout drift?)" }
        $dest = Join-Path $tvmIncOut $tree.Dest
        New-Item -Path $dest -ItemType Directory -Force | Out-Null
        Copy-Item -Path (Join-Path $tree.Src '*') -Destination $dest -Recurse -Force
    }
    # c_runtime_api.h is GONE with the FFI split (its C surface is tvm\ffi\c_api.h now).
    foreach ($mustExist in @('tvm\runtime\c_backend_api.h', 'tvm\runtime\device_api.h', 'tvm\ffi\c_api.h', 'dlpack\dlpack.h')) {
        if (-not (Test-Path (Join-Path $tvmIncOut $mustExist))) { throw "TVM cross: staged include tree is missing $mustExist -- the header copy above did not produce a usable runtime SDK" }
    }
    # The import gate is off here, so a host-arch DLL would otherwise fail only at load time on the target.
    $tvmDlls = Assert-DirectoryTargetArch -Path $tvmLibOut -Include @('*.dll') -MinCount 2 -Context 'TVM cross'
    Write-Host ('TVM cross: staged {0} runtime binaries ({1} DLLs, all PE machine 0x{2:X4}) into {3}; compiler ABSENT by design (#116)' -f $runtimeBins.Count, $tvmDlls, (Get-PeMachineType), $tvmLibOut)
    # The merge fans in C:\runtime\wheels from this branch unconditionally.
    $wheelStore = Join-Path (Split-Path $InstallDir -Parent) 'runtime\wheels'
    New-Item -Path $wheelStore -ItemType Directory -Force | Out-Null
    if ($CrossPython) {
        Invoke-TvmCrossPythonWheels -SourceDir $SourceDir -BuildDir $BuildDir -TvmLibOut $tvmLibOut -WheelStore $wheelStore `
            -TvmVersion $TvmVersion -TargetPython $TargetPython -HostPython $HostPython -BuildType $BuildType
    }
    $absentComponent = if ($CrossPython) { 'tvm_compiler.dll (and with it every tvm codegen / relax build path)' } else { 'tvm_compiler.dll and the tvm python package' }
    [void](Write-CompilerAbsentMarker -Root $TvmInstallDir -Component $absentComponent `
        -CompilerReason 'The compiler needs TARGET-arch LLVM libraries plus a HOST llvm-config at configure time (backlog #116/#133) -- not attempted.' `
        -PythonShipped $(if ($CrossPython) { 'The tvm + tvm_ffi python packages ARE shipped as win_arm64 wheels in C:\runtime\wheels (#133), runtime-only: `import tvm` takes tvm/base.py''s _RUNTIME_ONLY path.' } else { '' }) `
        -Shipped 'tvm_runtime.dll + tvm_ffi.dll (+ import libs) in lib\ and the headers in include\ are the shipped runtime.')
}

function Install-TvmNativePythonWheel {
    param([string]$SourceDir, [string]$BuildDir, [string]$TvmVersion)

    $py = Get-SourceBuildPython
    # The wheel is EXPECTED here: only an explicit -SkipPython may drop it, never a missing interpreter.
    if (-not (Test-Path $py.Exe)) {
        throw "TVM python module expected but source-built CPython is missing at $($py.Exe) (toolchain layer incomplete? pass -SkipPython for a deliberate no-python build)"
    }
    # Parallel media branches: cannot rely on the GenAI build having installed pip first.
    Install-CpythonPip -Python $py
    # 64-bit platform tag BEFORE any pip resolution (clang-built CPython self-reports win32).
    Initialize-PythonPlatformTag | Out-Null
    # cython: tvm_ffi's core.pyx is transpiled by a CMake step shelling out to `python -m cython`.
    Install-CpythonPipPin -Python $py -Name packaging, scikit-build-core, setuptools-scm, wheel, cython
    # The clone may lack tags, so pin the scm version; restored after, since stages run in-process.
    $prevScmPretendVersion = $env:SETUPTOOLS_SCM_PRETEND_VERSION
    # A commit hash is not PEP 440, so the pretend version falls back to TVM_REF's tag.
    $scmVersion = $TvmVersion
    if ($scmVersion -match '^[0-9a-f]{7,40}$') {
        $tagFallback = Get-SourceBuildVersion -EnvironmentVariables @('TVM_REF') -DefaultValue 'v0.27.0'
        $scmVersion = $tagFallback
    }
    $env:SETUPTOOLS_SCM_PRETEND_VERSION = ($scmVersion -replace '^v', '')
    $wheelOut = Join-Path $SourceDir 'dist'
    Write-Host 'Building TVM python wheel (scikit-build-core, reusing the ninja build dir)...'
    Push-Location $SourceDir
    try {
        Invoke-CpythonPip -Python $py -Arguments @('wheel', '.', '--no-deps', '--no-build-isolation', '-w', $wheelOut, "--config-settings=build-dir=$BuildDir") -Optional
        if (-not (Test-Path (Join-Path $wheelOut '*.whl'))) {
            Write-Warning 'build-dir reuse produced no wheel -- retrying with a fresh scikit-build tree (full recompile)'
            # A fresh tree configures again, and without CC CMake takes MSVC's cl.
            Invoke-WithProcessEnvironment -Environment (Get-TvmFfiCompilerEnvironment) -ScriptBlock {
                Invoke-CpythonPip -Python $py -Arguments @('wheel', '.', '--no-deps', '--no-build-isolation', '-w', $wheelOut)
            }
        }
    } finally {
        Pop-Location
        if ($null -ne $prevScmPretendVersion) { $env:SETUPTOOLS_SCM_PRETEND_VERSION = $prevScmPretendVersion }
        else { Remove-Item Env:\SETUPTOOLS_SCM_PRETEND_VERSION -ErrorAction SilentlyContinue }
    }
    # tvm_ffi from the vendored submodule: PyPI's is ABI-skewed against our tvm_runtime.dll (WinError 127).
    $tvmFfiSrc = Join-Path $SourceDir '3rdparty\tvm-ffi'
    if (Test-Path (Join-Path $tvmFfiSrc 'pyproject.toml')) {
        # FindPython reads Include\pyconfig.h, which in-tree Windows CPython keeps only at PC\.
        Copy-CpythonPyConfigHeader
        Write-Host "Building + installing tvm_ffi from vendored source ($tvmFfiSrc)..."
        Invoke-TvmFfiPythonBuild -Python $py -SourceDir $SourceDir -Build {
            Invoke-CpythonPip -Python $py -Arguments @('install', '--no-build-isolation', '--force-reinstall', '--no-deps', $tvmFfiSrc)
        }
    } else {
        Write-Warning "vendored tvm-ffi source not at $tvmFfiSrc - falling back to the PyPI apache-tvm-ffi (import may fail 127)"
    }
    $staged = @(Save-PythonWheel -SourceDir $wheelOut -WheelDir 'C:\runtime\wheels' -Required)
    # apache-tvm declares numpy and ml_dtypes; pip's post-install check flags the --no-deps install below while they are missing.
    Install-CpythonPipPin -Python $py -Name numpy, ml_dtypes -Option '--only-binary', ':all:'
    Invoke-CpythonPip -Python $py -Arguments @('install', '--quiet', '--no-deps', '--only-binary', ':all:', $staged[0])
    # --no-deps skips the other runtime deps: typing_extensions is a hard import, cloudpickle and psutil best-effort.
    Install-CpythonPipPin -Python $py -Name typing_extensions
    Install-CpythonPipPin -Python $py -Name cloudpickle, psutil -Option '--only-binary', ':all:' -Optional
    Test-PythonImport -Python $py -ModuleName 'tvm'
    # The GIL tvm_ffi installs in place, its twin is a wheel; its own scikit-build tree, as the GIL one caches that interpreter.
    $ffiFtDist = Join-Path $SourceDir 'dist-tvm-ffi-ft'
    [void](Invoke-TvmFfiPythonBuild -Python $py -SourceDir $SourceDir -Wheel -Build {
        Invoke-FreeThreadedTwinWheel -GilPython $py -Distribution 'apache-tvm-ffi' -ModuleName 'tvm_ffi' -WorkingDir $tvmFfiSrc -DistDir $ffiFtDist `
            -Package pip, scikit-build-core, setuptools-scm, cython, wheel `
            -Arguments "-m pip wheel . --no-deps --no-build-isolation -w ""$ffiFtDist"" --config-settings=build-dir=build-$(Get-FreeThreadedAbiTag)"
    })
    return $py
}

function Get-TvmCudnnConfig {
    param([hashtable]$GpuEnv, [string]$UseCuda)

    # cuDNN is a separate install, and TVM's legacy FindCUDA reads only CUDA_CUDNN_LIBRARY, not CUDNN_*.
    $useCudnn  = 'OFF'
    $cudnnArgs = @()
    if ($useCuda -eq 'ON' -and $gpuEnv.CudnnRoot -and (Test-Path (Join-Path $gpuEnv.CudnnRoot 'include\cudnn.h'))) {
        # Shared cuDNN import-lib finder (prefers cudnn.lib over the 9.x split sub-libs); $null when absent.
        $cudnnLibPath = Get-CudnnLibrary -CudnnRoot $gpuEnv.CudnnRoot
        if ($cudnnLibPath) {
            $cudnnLibDir = Split-Path $cudnnLibPath -Parent
            $useCudnn  = 'ON'
            $cudnnArgs = @("-DCUDA_CUDNN_LIBRARY=$($cudnnLibPath -replace '\\','/')")
            $env:INCLUDE = "$(Join-Path $gpuEnv.CudnnRoot 'include');$env:INCLUDE"
            $env:LIB     = "$cudnnLibDir;$env:LIB"
            Write-Host "cuDNN detected at $($gpuEnv.CudnnRoot) - enabling TVM cuDNN (CUDA_CUDNN_LIBRARY=$(Split-Path $cudnnLibPath -Leaf))"
        }
    }
    # #47: every OFF verdict must state its consequence in the log, never pass silently.
    if ($useCudnn -eq 'OFF' -and $useCuda -eq 'ON') {
        Write-Warning "TVM: cuDNN NOT found (CudnnRoot='$($gpuEnv.CudnnRoot)') - building WITHOUT cuDNN kernels; conv workloads fall back to slower paths."
    }
    return [pscustomobject]@{ Enabled = $useCudnn; Args = $cudnnArgs }
}

function Get-TvmVulkanConfig {
    $vulkanSdk = Get-SourceBuildVersion -EnvironmentVariables @('VULKAN_SDK') -DefaultValue ''
    $useVulkan = 'OFF'
    if ($vulkanSdk -and (Test-Path $vulkanSdk)) {
        Write-Host "Vulkan SDK detected at: $vulkanSdk - enabling TVM Vulkan support"
        $useVulkan = 'ON'
    } else {
        Write-Warning "TVM: Vulkan SDK NOT found (VULKAN_SDK='$vulkanSdk') - building WITHOUT the Vulkan runtime; base images bake it via scoop, so an OFF here usually means a broken image, not a policy choice (#47)."
    }
    return [pscustomobject]@{ Sdk = $vulkanSdk; Enabled = $useVulkan }
}

function Get-TvmCudaMode {
    param([hashtable]$gpuEnv, [bool]$Cross)
    $usable = Test-CudaTargetUsable -GpuEnvironment $gpuEnv -CrossTarget $Cross
    if ($usable) { Write-Host "CUDA detected at: $($gpuEnv.CudaRoot) - enabling TVM CUDA support"; return 'ON' }
    return 'OFF'
}

function Get-TvmPythonBuildPlan {
    param([bool]$Cross, [bool]$SkipPython)

    # Python OFF on the cross lane too: the tvm package drives tvm_compiler.dll, absent there.
    $pythonModule = if ($SkipPython -or $Cross) { 'OFF' } else { 'ON' }
    # Cross: tvm-ffi's own Cython `core` builds against the target import lib instead.
    $tvmTargetPy = if ($Cross) { Get-TargetBuildPython } else { $null }
    $CrossPython = [bool]($Cross -and -not $SkipPython -and $tvmTargetPy -and $tvmTargetPy.Available)
    if ($Cross -and -not $CrossPython -and -not $SkipPython) {
        Write-Host "TVM cross: runtime python wheels OFF -- no target CPython import lib at $($tvmTargetPy.Lib) (Build-TargetCpython.ps1 did not run?)"
    }
    $py = Get-SourceBuildPython
    if ($CrossPython) {
        Install-CpythonPip -Python $py
        Initialize-PythonPlatformTag | Out-Null
        # cython transpiles core.pyx and wheel packs it; the one pinned Cython, as the fan-in refuses two versions.
        Install-CpythonPipPin -Python $py -Name cython, wheel, packaging
        # FindPython reads Include\pyconfig.h; the in-tree CPython keeps it at PC\.
        Copy-CpythonPyConfigHeader
        Write-Host "TVM cross: runtime python wheels ON (#133) -- host interpreter $($py.Exe), TARGET import lib $($tvmTargetPy.Lib); the compiler and its codegen stay ABSENT"
    }
    return [pscustomobject]@{ PythonModule = $pythonModule; TargetPython = $tvmTargetPy; CrossPython = $CrossPython; HostPython = $py }
}

function Get-TvmConfigureArgs {
    param([string]$BuildType, [hashtable]$GpuEnv, [bool]$Cross, [string]$UseCuda,
        [string]$UseCublas, [string]$UseCudnn, [string]$UseVulkan, [string]$UseLLVM,
        [string]$PythonModule, [string[]]$CudnnArgs, [string]$VulkanSdk)

    $cmakeExtra = @(
        "-DCMAKE_BUILD_TYPE=$BuildType"
        # :STRING= without embedded quotes, which would leak into the flag; Measure-BuildWarnings.ps1 counts the suppressions.
        "-DCMAKE_CXX_FLAGS:STRING=-Wno-unknown-attributes $(Get-WarningNoiseSuppressionFlags) $(Get-WindowsTargetSimdFlags)".TrimEnd()
        '-DUSE_OPENCL=OFF'
        '-DUSE_MICRO=OFF'
        "-DUSE_CUDA=$useCuda"
        "-DUSE_CUBLAS=$useCublas"
        "-DUSE_CUDNN=$useCudnn"
        "-DUSE_VULKAN=$useVulkan"
        "-DUSE_LLVM=$useLLVM"
        "-DTVM_BUILD_PYTHON_MODULE=$pythonModule"
    )

    $cmakeExtra += Get-CudaToolkitRootArg -GpuEnv $gpuEnv -ForwardSlash
    $cmakeExtra += $cudnnArgs

    if ($useCuda -eq 'ON' -and $Cross) {
        # TVM's FindCUDA searches lib/x64 on WIN32, so each arm64 lib is named; a wrong path fails the link loudly.
        $arm64Lib = Join-Path $gpuEnv.CudaRoot 'lib\arm64'
        $cmakeExtra += @(
            "-DCUDA_HOST_COMPILER=$((Get-NvccHostCompilerPath -Arch 'arm64') -replace '\\', '/')"
            '-DCUDA_NVCC_FLAGS=--use-local-env'
            "-DCUDA_ARCH_BIN=$((Get-CudaArchitectureList) -replace ';', ' ')"
            "-DCUDA_CUDART_LIBRARY=$((Join-Path $arm64Lib 'cudart.lib') -replace '\\', '/')"
            "-DCUDA_CUBLAS_LIBRARY=$((Join-Path $arm64Lib 'cublas.lib') -replace '\\', '/')"
            "-DCUDA_CUDA_LIBRARY=$((Join-Path $arm64Lib 'cuda.lib') -replace '\\', '/')"
        )
    }

    if ($useVulkan -eq 'ON') {
        $cmakeExtra += "-DVulkan_INCLUDE_DIR=$(Join-Path $vulkanSdk 'Include')"
        # Lib-ARM64 on the cross lane is an optional SDK component that Test-Toolchain.ps1 asserts.
        $vulkanLib = Join-Path $vulkanSdk (Get-VulkanLibDirName)
        if (Test-Path $vulkanLib) {
            $cmakeExtra += "-DVulkan_LIBRARY=$(Join-Path $vulkanLib 'vulkan-1.lib')"
        }
    }

    # CMAKE_AR: find llvm-lib on PATH -- use :FILEPATH (matches OpenCV/LiteRT form) for consistency.
    $cmakeExtra += Get-LlvmArchiverCmakeArg
    return $cmakeExtra
}

function Assert-TvmRocmRuntime {
    param([object]$Plan, [string]$InstallDir, [string]$PythonModule, [hashtable]$Python)

    # The sidecars install beside tvm_runtime.dll (TVM's RUNTIME_MODULE rule); a miss here is a packaging break.
    $tvmSidecars = @('tvm_runtime_opencl.dll') + @(if ($Plan.Rocm) { 'tvm_runtime_rocm.dll' })
    foreach ($sidecar in $tvmSidecars) {
        if (-not (Test-Path (Join-Path $InstallDir "lib\$sidecar"))) { throw "TVM rocm lane: $sidecar missing from $InstallDir\lib" }
    }
    if ($PythonModule -eq 'ON') {
        # The wheel must load the sidecars too. TheRock's bin stands in for the driver's System32 amdhip64_7.dll.
        $rocmGate = Join-Path $env:TEMP 'tvm-rocm-gate.py'
        @'
import os, sys
os.add_dll_directory(sys.argv[1])
import tvm
for kind in sys.argv[2].split(","):
    assert tvm.runtime.enabled(kind), kind + " runtime sidecar did not load from the tvm wheel"
print("tvm rocm-lane runtime gate OK:", sys.argv[2])
'@ | Set-Content -Path $rocmGate -Encoding ascii
        $gateKinds = if ($Plan.Rocm) { 'opencl,rocm' } else { 'opencl' }
        [void](Invoke-ShieldedNative -Label 'TVM rocm-lane runtime gate' -CommandLine """$($Python.Exe)"" ""$rocmGate"" ""$(Join-Path $Plan.RocmRoot 'bin')"" ""$gateKinds""")
        Remove-Item $rocmGate -Force -ErrorAction SilentlyContinue
    }
}

function Install-TvmMinimalLlvm {
    param([object]$Plan)

    $llvmDevVersion = Get-SourceBuildVersion -EnvironmentVariables @('LLVM_WINDOWS_VERSION') -DefaultValue '23.1.8'
    $llvmDevRoot = 'C:\temp\llvm-dev'
    # Before the fetch: this banner is the context an unpinned-version throw from Get-LlvmSourceTarball would lack.
    Write-Host "TVM: $($Plan.Why) - building a minimal LLVM $llvmDevVersion from source (backlog #47)"
    $llvmSrc = Get-LlvmSourceTarball -Version $llvmDevVersion -DestinationRoot $llvmDevRoot
    # Guarded, not -ErrorAction'd: an already-extracted tree comes back without a tarball.
    if (Test-Path $llvmSrc.Tarball) { Remove-Item $llvmSrc.Tarball -Force }
    $llvmInstall = Join-Path $llvmDevRoot 'install'
    Write-Host "Building minimal LLVM ($($Plan.Targets), Release, /MD) - ~20-40 min cold, sccache-cached after"
    # A variable: `-ExtraArgs @(...) + (...)` in argument position hands `+` to the next parameter.
    $llvmCmakeArgs = @(
            # X86 for host codegen, NVPTX for the CUDA lane, AArch64 for #116; AMDGPU on the ROCm spike only.
            "-DLLVM_TARGETS_TO_BUILD=$($Plan.Targets)"
            # No xml2/zlib/zstd: nothing here needs them, and each is another /MD-vs-/MT import risk.
            '-DLLVM_ENABLE_LIBXML2=OFF', '-DLLVM_ENABLE_ZLIB=OFF', '-DLLVM_ENABLE_ZSTD=OFF'
            '-DLLVM_INCLUDE_TESTS=OFF', '-DLLVM_INCLUDE_BENCHMARKS=OFF'
            '-DLLVM_INCLUDE_EXAMPLES=OFF', '-DLLVM_INCLUDE_DOCS=OFF'
            '-DLLVM_ENABLE_ASSERTIONS=OFF'
            # No ATL in these Build Tools: DIA-SDK support #includes atlbase.h and dies.
            '-DLLVM_ENABLE_DIA_SDK=OFF'
            # RTTI on: TVM compiles its codegen TUs with RTTI; matching avoids typeinfo mismatches.
            '-DLLVM_ENABLE_RTTI=ON'
            # Archiver appended below as a full :FILEPATH: LLVM absolutizes a bare llvm-lib to C:\llvm-lib.
        )
    $llvmCmakeArgs += Get-LlvmArchiverCmakeArg
    Invoke-CmakeConfigure `
        -SourceDir (Join-Path $llvmSrc.SourceDir 'llvm') `
        -BuildDir (Join-Path $llvmDevRoot 'build') -InstallPrefix $llvmInstall `
        -ExtraArgs $llvmCmakeArgs | Out-Null
    $llvmBuildLog = Get-PersistentBuildLogPath -Name 'llvm-minimal-build.log' -FallbackDir (Join-Path $llvmDevRoot 'build')
    # ninja's lines on the output stream would become part of the returned llvm-config path.
    Invoke-NinjaBuildWithRetry -BuildDir (Join-Path $llvmDevRoot 'build') -RetryJobs 1 -MemGBPerJob 2 `
        -LogFile $llvmBuildLog -Install -InstallConfig 'Release' | Out-Host
    $llvmConfig = Join-Path $llvmInstall 'bin\llvm-config.exe'
    if (-not (Test-Path $llvmConfig)) {
        throw ("TVM: llvm-config.exe missing after the minimal LLVM build+install ($llvmInstall). " +
            "USE_LLVM=OFF would ship a TVM with no CPU codegen - refusing (backlog #47).")
    }
    # Reclaim the ~5 GB object tree now; only the install prefix is needed below.
    Remove-Item (Join-Path $llvmDevRoot 'build') -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item $llvmSrc.SourceDir -Recurse -Force -ErrorAction SilentlyContinue
    return $llvmConfig
}

function Get-TvmLlvmBuildConfig {
    param([bool]$Cross, [object]$Plan)
    if ($Cross) {
        Write-Host 'TVM cross: RUNTIME-ONLY build (USE_LLVM=OFF, no tvm_compiler; runtime python wheels decided below, #133) -- backlog #116; see docs/windows-cross-builds.md'
        return $null
    }
    if ($Plan.BuildMinimal) { return Install-TvmMinimalLlvm -Plan $Plan }
    return $Plan.LlvmConfig
}
function Initialize-TvmRocmSource {
    param([object]$Plan, [bool]$Cross, [hashtable]$GpuEnv, [string]$SourceDir, [string]$SpikeFlag)

    if ($Plan.OnLane) {
        Write-Host "ROCm lane -> TVM OpenCL runtime ON; ROCm codegen + runtime $(if ($Plan.Rocm) { "ON (TVM_ROCM=1, $($Plan.RocmRoot))" } else { 'OFF (TVM_ROCM is not 1)' })"
        if ($Plan.Rocm) {
            if (-not (Test-Path (Join-Path $Plan.RocmRoot 'lib\amdhip64.lib'))) { throw "TVM ROCm spike: $($Plan.RocmRoot)\lib\amdhip64.lib missing -- the rocm layer is incomplete" }
            Invoke-TvmRocmSourcePatch -SourceDir $SourceDir
        }
    } elseif ($SpikeFlag -eq '1') {
        Write-Warning "TVM_ROCM=1 ignored: GPU_TYPE is '$($GpuEnv.GpuType)'$(if ($Cross) { ' on the cross lane' }) -- the TVM ROCm spike runs on the rocm lane only"
    }
    $savedRocmPath = $env:ROCM_PATH
    if ($Plan.HideRocmPath -and $env:ROCM_PATH) {
        Write-Host 'TVM: ROCM_PATH hidden for this build (TVM_ROCM is not 1) -- find_rocm would inject TheRock headers and HIP defines'
        Remove-Item Env:\ROCM_PATH
    }
    return $savedRocmPath
}

function Get-TvmRocmLlvmTargets {
    param([object]$Plan, [string]$LlvmConfig)

    $tvmLlvmTargetsBuilt = $null
    if ($Plan.OnLane) {
        # Read back, never assumed: the AMDGPU gate and the marker describe the LLVM TVM really links.
        $tvmLlvmTargetsBuilt = ConvertTo-TvmLlvmTargetString -TargetsBuilt (Get-TvmLlvmTargetsBuilt -LlvmConfig $LlvmConfig)
        Write-Host "TVM rocm lane: $LlvmConfig targets-built $tvmLlvmTargetsBuilt"
        if ($Plan.Rocm) { Assert-TvmLlvmHasAmdgpu -TargetsBuilt $tvmLlvmTargetsBuilt -LlvmConfig $LlvmConfig }
    }
    return $tvmLlvmTargetsBuilt
}

# NumPy 2.6 scalars reach TVM as tensors without it, so no model compiles; see docs/upstream-patches-ml-evidence.md § 179.
function Invoke-TvmFfiSourcePatch {
    param([Parameter(Mandatory)][string]$SourceDir, [Parameter(Mandatory)][string]$AssetRoot)

    $ffiDir = Join-Path $SourceDir '3rdparty\tvm-ffi'
    # git skips a patch without a word when the folder is no checkout of its own.
    if (-not (Test-Path (Join-Path $ffiDir '.git'))) { throw "TVM: $ffiDir is no git checkout, so its patches cannot be applied" }
    $patchDir = Join-Path $AssetRoot 'patches\tvm-ffi'
    if (-not (Test-Path $patchDir)) { $patchDir = Join-Path $AssetRoot '..\..\shared\upstream\tvm-ffi\patches' }
    Invoke-RequiredSourcePatch -PatchFile (Join-Path $patchDir '0001-numpy-2.6-scalars-are-no-tensors.patch') -SourceDir $ffiDir
}

# TVM_COMMIT wins over TVM_REF: a branch shadows the tag; see versions.env § TVM_COMMIT.
$TvmVersion = Get-SourceBuildVersion -Value $TvmVersion -EnvironmentVariables @('TVM_COMMIT', 'TVM_REF', 'TVM_VERSION') -DefaultValue 'v0.27.0'

Write-Host "=== TVM source build ($TvmVersion, Ninja+clang-cl) ==="

Invoke-GitClone -RepoUrl 'https://github.com/apache/tvm.git' -Tag $TvmVersion -SourceDir $SourceDir -Recursive | Out-Null
Invoke-TvmFfiSourcePatch -SourceDir $SourceDir -AssetRoot $scriptAssetRoot

# VsDevCmd for the MSVC STL headers; the python blocks below set up their own env.
Enter-VsDevCmdEnvironment

$buildDir = Join-Path $SourceDir 'build'
$tvmInstallDir = Join-Path $InstallDir 'lib\tvm'

$gpuEnv = Get-GpuEnvironment
$tvmCross = Test-WindowsCrossTarget
$useCuda = Get-TvmCudaMode -GpuEnv $gpuEnv -Cross $tvmCross

$tvmRocmPlan = Get-TvmRocmPlan -GpuEnv $gpuEnv -Cross $tvmCross -SpikeFlag $env:TVM_ROCM
$savedRocmPath = Initialize-TvmRocmSource -Plan $tvmRocmPlan -Cross $tvmCross -GpuEnv $gpuEnv -SourceDir $SourceDir -SpikeFlag $env:TVM_ROCM

$useCublas = $useCuda
$cudnnConfig = Get-TvmCudnnConfig -GpuEnv $gpuEnv -UseCuda $useCuda
$useCudnn = $cudnnConfig.Enabled
$cudnnArgs = $cudnnConfig.Args

$vulkanConfig = Get-TvmVulkanConfig
$vulkanSdk = $vulkanConfig.Sdk
$useVulkan = $vulkanConfig.Enabled

# amd64: PATH's llvm-config, else a minimal LLVM from pinned source (also for AMDGPU on the spike); cross: no compiler.
$tvmCross = Test-WindowsCrossTarget
$llvmCmd = if ($tvmCross) { $null } else { Get-Command llvm-config.exe -ErrorAction SilentlyContinue }
$pathLlvmConfig = if ($llvmCmd) { $llvmCmd.Source } else { $null }
if ($tvmRocmPlan.OnLane) { Assert-TvmLlvmConfigNotRocm -LlvmConfig $pathLlvmConfig -RocmRoot $tvmRocmPlan.RocmRoot }
$tvmLlvm = Get-TvmLlvmChoice -PathLlvmConfig $pathLlvmConfig -Rocm $tvmRocmPlan.Rocm -Cross $tvmCross -GetTargetsBuilt ${function:Get-TvmLlvmTargetsBuilt}
$llvmConfig = Get-TvmLlvmBuildConfig -Cross $tvmCross -Plan $tvmLlvm
$useLLVM = if ($tvmCross) { 'OFF' } else {
    Write-Host "LLVM detected via llvm-config: $llvmConfig - enabling TVM LLVM codegen"
    # A PATH (forward slashes) is TVM's USE_LLVM form; plain ON needs llvm-config already on PATH.
    $llvmConfig -replace '\\', '/'
}
$tvmLlvmTargetsBuilt = Get-TvmRocmLlvmTargets -Plan $tvmRocmPlan -LlvmConfig $llvmConfig

$pythonPlan = Get-TvmPythonBuildPlan -Cross $tvmCross -SkipPython $SkipPython
$pythonModule = $pythonPlan.PythonModule
$tvmTargetPy = $pythonPlan.TargetPython
$tvmCrossPython = $pythonPlan.CrossPython
$py = $pythonPlan.HostPython

$cmakeExtra = @(Get-TvmConfigureArgs -BuildType $BuildType -GpuEnv $gpuEnv -Cross $tvmCross -UseCuda $useCuda `
    -UseCublas $useCublas -UseCudnn $useCudnn -UseVulkan $useVulkan -UseLLVM $useLLVM `
    -PythonModule $pythonModule -CudnnArgs $cudnnArgs -VulkanSdk $vulkanSdk)
# No QNN flags: TVM's `qnn` is a quantization dialect, and the QAIRT runtime staged below serves ORT's QNN EP.
$qnnSdk = Resolve-QnnSdk -DropDir 'C:\temp\qnn-sdk' -ExpectedSha256 $env:QNN_SDK_ZIP_SHA256
# No python knobs: tvm-ffi's CMakeLists returns early as a subproject, so its Cython module is configured separately.

$cmakeExtra += @(Get-TvmRocmCmakeArgs -Plan $tvmRocmPlan)
Invoke-CmakeConfigure -SourceDir $SourceDir -BuildDir $buildDir -InstallPrefix $tvmInstallDir -ExtraArgs $cmakeExtra | Out-Null

Write-Host 'Building TVM (this may take 30-60 minutes)...'
# Persistent log (backlog #43): inside $buildDir it dies with the failed solve.
$buildLog = Get-PersistentBuildLogPath -Name 'tvm-build.log' -FallbackDir $buildDir
# MemGBPerJob 2, not 4 (backlog #74) -- LLVM-class TUs, same as the sibling build-iree.
if ($tvmCross) {
    Install-TvmCrossRuntime -SourceDir $SourceDir -InstallDir $InstallDir -TvmInstallDir $tvmInstallDir -BuildDir $buildDir `
        -BuildLog $buildLog -BuildType $BuildType -CrossPython $tvmCrossPython -TargetPython $tvmTargetPy -HostPython $py -TvmVersion $TvmVersion
} else {
    Invoke-NinjaBuildWithRetry -BuildDir $buildDir -RetryJobs 1 -MemGBPerJob 2 -LogFile $buildLog -Install -InstallConfig $BuildType
}
# Hit-rate evidence on STDERR - survives the 2MiB step-log clip (backlog #3).
Write-SccacheStatsToStderr -Advanced -RequireRemote

# `cmake --install` misses the FFI split's tvm_ffi.dll, and tvm_runtime.dll then fails with 0xC0000135.
Copy-SidecarDll -SidecarName 'tvm_ffi.dll' -SearchDir $buildDir `
    -BesidePrimary 'tvm_runtime.dll' -InstallDir $tvmInstallDir `
    -Reason 'tvm_runtime.dll may fail to load at runtime (cmake --install missed the FFI shared lib)'

# scikit-build-core at the repo root reuses the ninja dir; a fresh tree is the slow fallback.
if ($pythonModule -eq 'ON') { $py = Install-TvmNativePythonWheel -SourceDir $SourceDir -BuildDir $buildDir -TvmVersion $TvmVersion }

if ($tvmRocmPlan.OnLane) {
    Assert-TvmRocmRuntime -Plan $tvmRocmPlan -InstallDir $tvmInstallDir -PythonModule $pythonModule -Python $py
    Set-Content -Path (Join-Path $tvmInstallDir 'ROCM-FEATURES.txt') -Encoding ascii -Value (Get-TvmRocmFeatureMarker -Plan $tvmRocmPlan -LlvmTargets $tvmLlvmTargetsBuilt)
}
if ($tvmRocmPlan.HideRocmPath -and $null -ne $savedRocmPath) { $env:ROCM_PATH = $savedRocmPath }

Remove-SourceBuildTree -Path $SourceDir

# QNN runtime staging (#121): stage the backend DLLs beside the TVM install.
if ($qnnSdk) { [void](Copy-QnnRuntime -Sdk $qnnSdk -OrtInstallDir $tvmInstallDir) }

Write-Host '=== TVM source build completed ==='
Write-Host "Artifacts at: $tvmInstallDir"

# Explicit success -- see Complete-SourceBuild in WindowsSourceBuild.Common.psm1 for why.
exit 0
