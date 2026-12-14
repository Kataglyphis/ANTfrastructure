# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT

#requires -Version 7.0

<#
.SYNOPSIS
    Builds the torch wheel for Windows ROCm from upstream source against TheRock (rocm lane only).
.DESCRIPTION
    Follows TheRock's build_prod_wheels.py; Build-TorchvisionRocmFromSource.ps1 dot-sources this file for its helpers.
    See docs/windows-rocm.md § PyTorch on the rocm lane (torch stage).
.PARAMETER OutputDir
    Receives exactly torch-<v>+rocm<r>-<cpXY>-<cpXY>-win_amd64.whl.
.PARAMETER WorkDir
    Sources, build venv and tree, short for Windows path limits; the venv stays for the torchvision RUN.
.PARAMETER FreeThreadedOutputDir
    Receives exactly torch-<v>+rocm<r>-<cpXY>-<cpXY>t-win_amd64.whl while the twin table builds the twin; else stays empty.
#>
param(
    [string]$OutputDir = 'C:\torch-rocm-wheels',
    [string]$WorkDir = 'C:\b',
    [string]$FreeThreadedOutputDir = 'C:\torch-rocm-wheels-free-threaded'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptAssetRoot = if (Test-Path (Join-Path $PSScriptRoot 'modules')) { $PSScriptRoot } else { Split-Path $PSScriptRoot -Parent }
foreach ($module in 'WindowsScripts.Shared.psm1', 'WindowsNative.Common.psm1', 'WindowsSourceBuild.Common.psm1', 'WindowsMigraphx.Common.psm1',
    'WindowsPythonWheel.Common.psm1') {
    $modulePath = Join-Path $scriptAssetRoot "modules\$module"
    if (-not (Get-Module -Name ([IO.Path]::GetFileNameWithoutExtension($modulePath)))) { Import-Module $modulePath }
}

function Get-TorchRocmBuildVersion {
    # PYTORCH_VERSION-style tag (v2.14.0) + ROCM_WINDOWS_RELEASE -> the wheel's local version, AMD's shape.
    param([Parameter(Mandatory)][string]$Version, [Parameter(Mandatory)][string]$Release)
    $m = [regex]::Match($Version, '^v?(?<v>\d+\.\d+\.\d+)$')
    if (-not $m.Success) { throw "version pin '$Version' is not [v]x.y.z" }
    if ($Release -notmatch '^\d+\.\d+\.\d+$') { throw "ROCM_WINDOWS_RELEASE '$Release' is not x.y.z" }
    return "$($m.Groups['v'].Value)+rocm$Release"
}

function Assert-TorchRocmTreeVersion {
    # Upstream release tags keep an alpha version.txt (2.14.0a0); its x.y.z must still be the pinned one.
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$VersionText, [Parameter(Mandatory)][string]$Version)
    $tree = [regex]::Match($VersionText.Trim(), '^\d+\.\d+\.\d+')
    $want = $Version -replace '^v', ''
    if (-not $tree.Success) { throw "$Name version.txt holds '$($VersionText.Trim())', not x.y.z[...]" }
    if ($tree.Value -ne $want) { throw "$Name commit is $($tree.Value) (version.txt), the version pin is $want" }
}

function Get-TorchRocmInitSource {
    # torch/_rocm_init.py as AMD's wheels carry it: torch imports it first and preloads ROCm from rocm_sdk.
    param([Parameter(Mandatory)][string]$Release)
    $names = "'amd_comgr', 'amdhip64', 'hiprtc', 'hipblas', 'hipfft', 'hiprand', 'hipsparse', 'hipsparselt', " +
        "'hipsolver', 'hipblaslt', 'miopen', 'hipdnn', 'rocm-openblas'"
    return @(
        'def initialize():'
        '    import rocm_sdk'
        '    rocm_sdk.initialize_process('
        "        preload_shortnames=[$names],"
        "        check_version='$Release')"
    ) -join "`n"
}

function Get-TorchRocmCommonEnv {
    # _setup_common_build_env on Windows, with the SDK root TheRock's rocm_sdk paths resolve to.
    param([Parameter(Mandatory)][string]$RocmRoot, [Parameter(Mandatory)][string]$GpuTargets)
    $llvmBin = Join-Path $RocmRoot 'lib\llvm\bin'
    $vars = [ordered]@{
        PYTHONUTF8        = '1'
        CMAKE_PREFIX_PATH = Join-Path $RocmRoot 'lib\cmake'
        ROCM_HOME         = $RocmRoot
        ROCM_PATH         = $RocmRoot
        PYTORCH_ROCM_ARCH = $GpuTargets
        USE_KINETO        = 'OFF'
        HIP_CLANG_PATH    = $llvmBin -replace '\\', '/'
        CC                = Join-Path $llvmBin 'clang-cl.exe'
        CXX               = Join-Path $llvmBin 'clang-cl.exe'
        DISTUTILS_USE_SDK = '1'
    }
    $bitcode = Join-Path $RocmRoot 'lib\llvm\amdgcn\bitcode'
    if (Test-Path -LiteralPath $bitcode) { $vars['HIP_DEVICE_LIB_PATH'] = $bitcode }
    $hostMath = Join-Path $RocmRoot 'lib\host-math'
    if (Test-Path -LiteralPath $hostMath) {
        $vars['BLAS'] = 'OpenBLAS'; $vars['OpenBLAS_HOME'] = $hostMath; $vars['OpenBLAS_LIB_NAME'] = 'rocm-openblas'
    }
    return $vars
}

function Get-TorchRocmTorchEnv {
    # The torch-only half of do_build_pytorch; AOTriton and torch.distributed off (docs say why).
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Common,
        [Parameter(Mandatory)][string]$BuildVersion,
        [Parameter(Mandatory)][string]$Release,
        [Parameter(Mandatory)][int]$Jobs,
        [switch]$Sccache
    )
    $vars = Copy-TorchRocmEnv -Common $Common -Jobs $Jobs
    $vars['USE_ROCM'] = 'ON'; $vars['USE_CUDA'] = 'OFF'; $vars['USE_MPI'] = 'OFF'; $vars['USE_NUMA'] = 'OFF'
    $vars['USE_FLASH_ATTENTION'] = 'OFF'; $vars['USE_MEM_EFF_ATTENTION'] = 'OFF'
    $vars['USE_DISTRIBUTED'] = '0'; $vars['USE_GLOO'] = 'OFF'
    $vars['BUILD_TEST'] = '0'
    $vars['PYTORCH_BUILD_VERSION'] = $BuildVersion; $vars['PYTORCH_BUILD_NUMBER'] = '1'
    $vars['PYTORCH_EXTRA_INSTALL_REQUIREMENTS'] = "rocm[libraries]==$Release"
    # ATen's kernels build as CMake's HIP language, which takes neither the C nor the CXX launcher.
    if ($Sccache) { foreach ($lang in 'C', 'CXX', 'HIP') { $vars["CMAKE_${lang}_COMPILER_LAUNCHER"] = 'sccache' } }
    return $vars
}

function Get-TorchRocmVisionEnv {
    # do_build_pytorch_vision: a fresh copy of the common env, HIP forced on a GPU-less host.
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Common, [Parameter(Mandatory)][string]$BuildVersion, [Parameter(Mandatory)][int]$Jobs)
    $vars = Copy-TorchRocmEnv -Common $Common -Jobs $Jobs
    $vars['BUILD_VERSION'] = $BuildVersion; $vars['FORCE_CUDA'] = '1'
    $vars['TORCHVISION_USE_NVJPEG'] = '0'; $vars['TORCHVISION_USE_VIDEO_CODEC'] = '0'
    return $vars
}

function Copy-TorchRocmEnv {
    # Each build's env starts as its own copy of the common env, with the job count.
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Common, [Parameter(Mandatory)][int]$Jobs)
    $vars = [ordered]@{}
    foreach ($k in $Common.Keys) { $vars[$k] = $Common[$k] }
    $vars['MAX_JOBS'] = "$Jobs"
    return $vars
}

function Get-TorchRocmWheelName {
    # The one wheel a build must leave, by its exact PEP 427 name; torchvision's setup.py tags py3-none since 0.29.2.
    param([Parameter(Mandatory)][string]$Distribution, [Parameter(Mandatory)][string]$BuildVersion, [Parameter(Mandatory)][string]$PythonTag,
        [string]$AbiTag = '')
    if (-not $AbiTag) { $AbiTag = $PythonTag }
    $tags = if ($Distribution -eq 'torchvision') { 'py3-none' } else { "$PythonTag-$AbiTag" }
    return "$Distribution-$BuildVersion-$tags-win_amd64.whl"
}

function Assert-TorchRocmSystemLibomp {
    # VS 18 ships libomp140 only under debug_nonredist, so the wheel relies on System32's; see docs/windows-rocm.md § PyTorch on the rocm lane (torch stage).
    param([Parameter(Mandatory)][string]$System32)
    $dll = Join-Path $System32 'libomp140.x86_64.dll'
    if (-not (Test-Path -LiteralPath $dll -PathType Leaf)) { throw "$dll is missing: torch_cpu.dll imports it (USE_OPENMP), so import torch would fail" }
    return $dll
}

function Assert-TorchRocmStagedWheel {
    # The output holds exactly the named wheels: the torch RUN leaves torch, the torchvision RUN adds its own.
    param([Parameter(Mandatory)][string]$OutputDir, [Parameter(Mandatory)][string[]]$Name)
    $staged = @(Get-ChildItem -LiteralPath $OutputDir -Filter '*.whl' -File | ForEach-Object Name | Sort-Object)
    $want = @($Name | Sort-Object)
    if (($staged -join '|') -ne ($want -join '|')) { throw "$OutputDir holds [$($staged -join ', ')], expected exactly [$($want -join ', ')]" }
}

function Set-TorchRocmProcessEnv {
    # One build's env into THIS process (the RUN ends with it); values print for the log.
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Env)
    foreach ($k in $Env.Keys) {
        [Environment]::SetEnvironmentVariable($k, "$($Env[$k])", 'Process')
        Write-Host "  $k=$($Env[$k])"
    }
}

function Set-TorchRocmBootstrapEnvironment {
    param([Parameter(Mandatory)][string]$GpuTargets)
    $env:ROCM_SDK_TARGET_FAMILY = ($GpuTargets -split ';')[-1]
    $env:ROCM_BOOTSTRAP_DISABLE_DETECTION = '1'
}

function Copy-TorchRocmVenvShim {
    # Without the base sitecustomize.py the clang-built CPython reports win32 and uv resolves 32-bit wheels.
    param([Parameter(Mandatory)][string]$BaseSitePackages, [Parameter(Mandatory)][string]$BasePythonDir, [Parameter(Mandatory)][string]$Venv)
    $shim = Join-Path $BaseSitePackages 'sitecustomize.py'
    if (-not (Test-Path -LiteralPath $shim -PathType Leaf)) { throw "$shim not found: the build venv would report win32 and resolve 32-bit wheels" }
    Copy-Item -LiteralPath $shim -Destination (Join-Path $Venv 'Lib\site-packages') -Force
    $py3 = Join-Path $BasePythonDir 'python3.dll'
    if (Test-Path -LiteralPath $py3 -PathType Leaf) { Copy-Item -LiteralPath $py3 -Destination (Join-Path $Venv 'Scripts') -Force }
}

function Invoke-TorchRocmLogged {
    # Streams a long native build and keeps the whole of it on the persistent log mount.
    param([Parameter(Mandatory)][string]$CommandLine, [Parameter(Mandatory)][string]$WorkingDir, [Parameter(Mandatory)][string]$LogName)
    $log = Get-PersistentBuildLogPath -Name $LogName -FallbackDir $WorkDir
    Write-Host "  log: $log"
    Push-Location $WorkingDir
    try {
        # Out-Host: the stream belongs to the console, never to a caller's return value.
        & cmd.exe /s /c " $CommandLine 2>&1" | Tee-Object -FilePath $log | Out-Host
        $code = $LASTEXITCODE
    } finally { Pop-Location }
    if ($code -ne 0) { throw "$LogName failed (exit $code); full log: $log" }
    $global:LASTEXITCODE = 0
}

function Save-TorchRocmTree {
    # One upstream tree at its pinned commit, held to its version pin; both RUNs start with it.
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$Repository, [Parameter(Mandatory)][string]$CommitKey,
        [Parameter(Mandatory)][string]$VersionKey, [Parameter(Mandatory)][string]$WorkDir)
    & git config --global core.longpaths true
    $src = Save-GitCommitSource -Name $Name -Repository $Repository -Commit "$([Environment]::GetEnvironmentVariable($CommitKey))".Trim() -WorkDir $WorkDir
    Assert-TorchRocmTreeVersion -Name $CommitKey -Version "$([Environment]::GetEnvironmentVariable($VersionKey))".Trim() `
        -VersionText ([System.IO.File]::ReadAllText((Join-Path $src 'version.txt')))
    return $src
}

function Get-TorchRocmPythonTag {
    # The build venv's cpXY tag, which names the wheel a build must leave.
    param([Parameter(Mandatory)][string]$Python)
    $tag = "$(& $Python -c "import sys; print('cp' + str(sys.version_info[0]) + str(sys.version_info[1]))")".Trim()
    if ($tag -notmatch '^cp3\d+$') { throw "build venv python reports tag '$tag'" }
    return $tag
}

function Install-TorchRocmBuiltWheel {
    # The wheel a build left, by its exact name, installed into the build venv and imported there.
    param([Parameter(Mandatory)][string]$Python, [Parameter(Mandatory)][string]$SourceDir, [Parameter(Mandatory)][string]$Distribution,
        [Parameter(Mandatory)][string]$BuildVersion, [Parameter(Mandatory)][string]$PythonTag, [Parameter(Mandatory)][string]$WorkDir,
        [Parameter(Mandatory)][string]$LogPrefix, [Parameter(Mandatory)][string]$ImportCode, [string]$AbiTag = '')
    $wheel = Join-Path $SourceDir "dist\$(Get-TorchRocmWheelName -Distribution $Distribution -BuildVersion $BuildVersion -PythonTag $PythonTag -AbiTag $AbiTag)"
    if (-not (Test-Path -LiteralPath $wheel -PathType Leaf)) { throw "$Distribution build left no $wheel" }
    Invoke-TorchRocmLogged -CommandLine "uv pip install --python ""$Python"" --no-deps ""$wheel""" -WorkingDir $WorkDir -LogName "$LogPrefix-install.log"
    Invoke-TorchRocmLogged -CommandLine """$Python"" -c ""$ImportCode""" -WorkingDir $WorkDir -LogName "$LogPrefix-import.log"
    return $wheel
}

function Get-TorchRocmRuntimePin {
    # The pinned rocm sdist + core + libraries (TORCH_ROCM_WINDOWS_*), as rocm-1 installs them at run time.
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Pins)
    $dists = [ordered]@{ ROCM = 'rocm'; SDK_CORE = 'rocm-sdk-core'; SDK_LIBRARIES = 'rocm-sdk-libraries' }
    foreach ($name in $dists.Keys) {
        $url = "$($Pins["TORCH_ROCM_WINDOWS_${name}_URL"])".Trim()
        $sha = "$($Pins["TORCH_ROCM_WINDOWS_${name}_SHA256"])".Trim().ToLowerInvariant()
        if (-not $url.StartsWith('https://stable.repo.amd.com/rocm/')) { throw "TORCH_ROCM_WINDOWS_${name}_URL must be an AMD stable-repo URL, got '$url'" }
        if ($sha -notmatch '^[0-9a-f]{64}$') { throw "TORCH_ROCM_WINDOWS_${name}_SHA256 must be a 64-hex SHA256, got '$sha'" }
        [pscustomobject]@{ Distribution = $dists[$name]; Url = $url; Sha256 = $sha; FileName = (Get-UrlFileName -Url $url) }
    }
}

function Save-TorchRocmRuntimeWheel {
    # The build venv needs rocm_sdk: torch/_rocm_init.py runs on the `import torch` torchvision's setup does.
    param([Parameter(Mandatory)][string]$Dir, [Parameter(Mandatory)][object[]]$Pin)
    New-Item -ItemType Directory -Force -Path $Dir | Out-Null
    foreach ($p in $Pin) {
        $file = Join-Path $Dir $p.FileName
        Invoke-DownloadWithRetry -Url $p.Url -DestinationPath $file -ExpectedSha256 $p.Sha256 -Description $p.FileName
        "$($p.Distribution) @ $(([uri]$file).AbsoluteUri) --hash=sha256:$($p.Sha256)"
    }
}

function Get-TorchRocmBuildDepsCommand {
    # torch's build requirements with cmake held at its pin; see docs/windows-rocm.md § The build venv's cmake.
    param([Parameter(Mandatory)][string]$VenvPython, [string]$CmakeVersion)
    if ("$CmakeVersion".Trim() -notmatch '^\d+\.\d+\.\d+$') { throw "TORCH_ROCM_CMAKE_VERSION is '$CmakeVersion', not x.y.z: the build venv's cmake must be pinned" }
    return "uv pip install --python ""$VenvPython"" -r requirements.txt -r requirements-build.txt build cmake==$("$CmakeVersion".Trim())"
}

function New-TorchRocmBuildVenv {
    # A uv venv with torch's build requirements on the system ninja; stops unless it reports win-amd64, and the GIL off for the twin.
    param([Parameter(Mandatory)][string]$Python, [Parameter(Mandatory)][string]$Venv, [Parameter(Mandatory)][string]$TorchSrc,
        [Parameter(Mandatory)][string]$WorkDir, [Parameter(Mandatory)][string]$LogPrefix, [switch]$FreeThreaded)
    $venvPy = Join-Path $Venv 'Scripts\python.exe'
    Invoke-TorchRocmLogged -CommandLine "uv venv --python ""$Python"" ""$Venv""" -WorkingDir $WorkDir -LogName "$LogPrefix-venv.log"
    if (-not $FreeThreaded) {
        $baseSite = "$(& $Python -c "import sysconfig; print(sysconfig.get_paths()['purelib'])")".Trim()
        Copy-TorchRocmVenvShim -BaseSitePackages $baseSite -BasePythonDir (Split-Path $Python -Parent) -Venv $Venv
    }
    $probe = if ($FreeThreaded) { "sysconfig.get_platform(), sysconfig.get_config_var('Py_GIL_DISABLED')" } else { 'sysconfig.get_platform()' }
    $want = if ($FreeThreaded) { 'win-amd64 1' } else { 'win-amd64' }
    $got = "$(& $venvPy -c "import sysconfig; print($probe)")".Trim()
    if ($got -ne $want) { throw "build venv $Venv reports platform '$got', not $want" }
    Invoke-TorchRocmLogged -CommandLine (Get-TorchRocmBuildDepsCommand -VenvPython $venvPy -CmakeVersion "$env:TORCH_ROCM_CMAKE_VERSION") `
        -WorkingDir $TorchSrc -LogName "$LogPrefix-deps.log"
    # The system ninja (>= 1.13.1): PyPI's hangs (1.11.1) or breaks link.exe response files (1.13.0).
    [void](Invoke-ShieldedNative -Label "uv pip uninstall ninja ($LogPrefix)" -Optional -CommandLine "uv pip uninstall --python ""$venvPy"" ninja")
    return $venvPy
}

function Install-TorchRocmRuntimeRequirement {
    # The pinned rocm runtime trio, offline and hash-checked, so import torch can run _rocm_init.py.
    param([Parameter(Mandatory)][string]$Python, [Parameter(Mandatory)][string]$Requirement, [Parameter(Mandatory)][string]$WorkDir,
        [Parameter(Mandatory)][string]$LogName)
    Invoke-TorchRocmLogged -CommandLine ("uv pip install --python ""$Python"" --no-deps --no-index --no-build-isolation --require-hashes -r ""$Requirement""") `
        -WorkingDir $WorkDir -LogName $LogName
}

function Invoke-TorchRocmWheelBuild {
    # Builds, installs and imports the torch wheel; scikit-build-core drops files .gitignore names, so _rocm_init.py is forced in.
    param([Parameter(Mandatory)][string]$Python, [Parameter(Mandatory)][string]$TorchSrc, [Parameter(Mandatory)][string]$WorkDir,
        [Parameter(Mandatory)][string]$BuildVersion, [Parameter(Mandatory)][string]$PythonTag, [string]$AbiTag = '',
        [Parameter(Mandatory)][string]$LogPrefix, [Parameter(Mandatory)][string]$ImportCode)
    Invoke-TorchRocmLogged -WorkingDir $TorchSrc -LogName "$LogPrefix-wheel.log" -CommandLine ("""$Python"" -m build --wheel --no-isolation --skip-dependency-check " +
        '-Cwheel.force-include.torch/_rocm_init.py=torch/_rocm_init.py')
    return Install-TorchRocmBuiltWheel -Python $Python -SourceDir $TorchSrc -Distribution 'torch' -BuildVersion $BuildVersion -PythonTag $PythonTag `
        -AbiTag $AbiTag -WorkDir $WorkDir -LogPrefix $LogPrefix -ImportCode $ImportCode
}

function Get-TorchRocmTwinPlan {
    # The twin table's torch verdict: twin builds, twin:<KNOB> only while that knob is 1 (ft_twin_expected's rule), gil and none skip.
    param([AllowEmptyString()][string]$Verdict, [AllowEmptyString()][string]$Evidence = '',
        [scriptblock]$ReadKnob = { param([string]$Name) [Environment]::GetEnvironmentVariable($Name) })
    $build = $Verdict -ceq 'twin'
    $why = "$Verdict, $Evidence"
    if ($Verdict -cmatch '^twin:([A-Z][A-Z0-9_]*)$') {
        $knob = $Matches[1]
        $value = "$(& $ReadKnob $knob)".Trim()
        if ($value -notin '', '0', '1') { throw "free-threaded: $knob is '$value', not 0 or 1" }
        $build = $value -eq '1'
        $why = if ($build) { "$knob=1, $Evidence" } else { "the $knob knob is off" }
    } elseif (-not $build -and $Verdict -cnotin 'gil', 'none') { throw "free-threaded: the twin table gives torch the verdict '$Verdict'" }
    return [pscustomobject]@{ Build = $build; Reason = "free-threaded torch twin $(if ($build) { 'built' } else { 'skipped' }): $why" }
}

function Get-TorchRocmTwinCmakeArgs {
    # CMAKE_ARGS for the warm tree's second configure: the GIL pass's cached Python goes, the free-threaded headers and import library come in.
    param([Parameter(Mandatory)][string]$Include, [Parameter(Mandatory)][string]$Library, [Parameter(Mandatory)][string]$ProjectInclude)
    # scikit-build-core splits CMAKE_ARGS the POSIX way, which eats backslashes and breaks a path at a space.
    $paths = @($Include, $Library, $ProjectInclude) | ForEach-Object { $_ -replace '\\', '/' }
    if (@($paths | Where-Object { $_ -match '\s' }).Count -gt 0) { throw "free-threaded: a twin path holds whitespace: $($paths -join ', ')" }
    return @('-U', '_Python*', '-U', 'Python_NumPy*', '-U', 'Python3_NumPy*',
        "-DPython_INCLUDE_DIR=$($paths[0])", "-DPython_LIBRARY=$($paths[1])", "-DCMAKE_PROJECT_INCLUDE=$($paths[2])") -join ' '
}

function Get-TorchRocmTwinProjectInclude {
    # PC\pyconfig.h picks python3XYt.lib and the free-threaded ABI only under Py_GIL_DISABLED; Python::Module carries it to every Python target and no other.
    return @(
        '# Written by Build-TorchRocmFromSource.ps1: docs/windows-rocm.md#the-free-threaded-torch-twin'
        'include_guard(GLOBAL)'
        'cmake_language(DEFER DIRECTORY "${CMAKE_SOURCE_DIR}" CALL _kg_torch_free_threaded)'
        'function(_kg_torch_free_threaded)'
        '  if(NOT TARGET Python::Module)'
        '    message(FATAL_ERROR "free-threaded: no Python::Module, so BUILD_PYTHON is off and the twin would ship without _C")'
        '  endif()'
        '  get_target_property(_kg_defs Python::Module INTERFACE_COMPILE_DEFINITIONS)'
        '  if(NOT "Py_GIL_DISABLED=1" IN_LIST _kg_defs)'
        '    set_property(TARGET Python::Module APPEND PROPERTY INTERFACE_COMPILE_DEFINITIONS Py_GIL_DISABLED=1)'
        '  endif()'
        'endfunction()'
    ) -join "`n"
}

function Assert-TorchRocmTwinBuildTree {
    # The configure kept torch_python and _C, and their compile lines carry the define; torch only warns before shipping a wheel without them.
    param([Parameter(Mandatory)][string]$BuildDir)
    $cache = Join-Path $BuildDir 'CMakeCache.txt'
    if (-not (Select-String -LiteralPath $cache -Pattern '^BUILD_PYTHON:BOOL=ON$' -Quiet)) {
        throw "free-threaded torch: $cache has no BUILD_PYTHON:BOOL=ON (FindPython found no Development.Module for the free-threaded install), so the twin has no _C"
    }
    return Assert-NinjaFreeThreadedDefine -BuildDir $BuildDir -Label 'torch'
}

function Get-TorchRocmTwinWheelFinding {
    # The static gates a cp3XYt wheel passes before any store takes it: its tags, and every module importing python3XYt.dll alone.
    param([Parameter(Mandatory)][string]$Wheel, [Parameter(Mandatory)][string]$AbiTag, [Parameter(Mandatory)][string]$TorchPythonDll)
    $want = "python$($AbiTag -replace '^cp', '').dll"
    $none = "no module of $(Split-Path $Wheel -Leaf) imports $want"
    $imports = @(Get-FreeThreadedWheelImportFinding -Path $Wheel -AbiTag $AbiTag)
    # _C.pyd is a stub that calls no Python API, so the installed torch_python.dll is the module that imports the runtime.
    if ($imports -contains $none -and @(Get-PeImportNames -Path $TorchPythonDll -IncludeDelayLoad) -contains $want) { $imports = @($imports | Where-Object { $_ -ne $none }) }
    return @(@(Get-FreeThreadedWheelFinding -Path $Wheel -PlatformTag 'win_amd64') + $imports)
}

function Write-TorchRocmScratchFree {
    # The RUN's sandbox holds about 20 GB whatever the host has free; see docs/windows-build-resources.md § The 20 GB RUN scratch.
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Step)
    $gb = [math]::Round([IO.DriveInfo]::new([IO.Path]::GetPathRoot($Path)).AvailableFreeSpace / 1GB, 1)
    Write-Host "  scratch free: $gb GB ($Step)"
}

function Clear-TorchRocmTwinRoom {
    # The twin needs a second rocm trio and wheel in the same scratch, so the GIL wheel's build copy goes once its staged copy matches.
    param([Parameter(Mandatory)][string]$BuiltWheel, [Parameter(Mandatory)][string]$StagedDir)
    $built = [IO.FileInfo]::new($BuiltWheel)
    $staged = [IO.FileInfo]::new((Join-Path $StagedDir $built.Name))
    if (-not $staged.Exists -or $staged.Length -ne $built.Length) { throw "free-threaded torch: the staged $($staged.FullName) does not match $BuiltWheel, so the build copy stays" }
    $built.Delete()
}

function Invoke-TorchRocmHardlinked {
    # The twin venv dies in this RUN, so uv hardlinks its unpack instead of copying it, which halves the twin's peak scratch.
    param([Parameter(Mandatory)][scriptblock]$Action)
    $was = $env:UV_LINK_MODE
    $env:UV_LINK_MODE = 'hardlink'
    try { & $Action } finally { $env:UV_LINK_MODE = $was }
}

function Invoke-TorchRocmFreeThreadedTwin {
    # The warm tree again on a venv of the free-threaded install, so only what includes Python.h rebuilds; returns the twin's path.
    param([Parameter(Mandatory)][string]$TorchSrc, [Parameter(Mandatory)][string]$WorkDir, [Parameter(Mandatory)][string]$RuntimeRequirement,
        [Parameter(Mandatory)][string]$RuntimeDir, [Parameter(Mandatory)][string]$BuildVersion, [Parameter(Mandatory)][string]$OutputDir)
    $ft = Get-SourceBuildPython -FreeThreaded
    foreach ($need in @($ft.Exe, $ft.Lib)) { if (-not (Test-Path -LiteralPath $need -PathType Leaf)) { throw "free-threaded torch: this image has no $need to build the twin with" } }
    $venv = Join-Path $WorkDir 'venv-ft'
    Write-TorchRocmScratchFree -Path $WorkDir -Step 'twin start'
    $venvPy = New-TorchRocmBuildVenv -Python $ft.Exe -Venv $venv -TorchSrc $TorchSrc -WorkDir $WorkDir -LogPrefix 'torch-rocm-ft' -FreeThreaded
    Install-TorchRocmRuntimeRequirement -Python $venvPy -Requirement $RuntimeRequirement -WorkDir $WorkDir -LogName 'torch-rocm-ft-runtime.log'
    Remove-Item -LiteralPath $RuntimeDir -Recurse -Force
    Write-TorchRocmScratchFree -Path $WorkDir -Step 'twin venv ready'
    $pyTag = Get-TorchRocmPythonTag -Python $venvPy
    $include = Join-Path $WorkDir 'torch-free-threaded.cmake'
    [IO.File]::WriteAllText($include, (Get-TorchRocmTwinProjectInclude) + "`n")
    # The GIL pass's _C would otherwise ride into the twin, as IREE's did on Linux.
    Get-ChildItem -LiteralPath (Join-Path $TorchSrc 'torch') -Filter '_C.*.pyd' -File -ErrorAction SilentlyContinue | Remove-Item -Force
    $env:CMAKE_ARGS = Get-TorchRocmTwinCmakeArgs -Include $ft.Include -Library $ft.Lib -ProjectInclude $include
    try {
        $wheel = Invoke-TorchRocmWheelBuild -Python $venvPy -TorchSrc $TorchSrc -WorkDir $WorkDir -BuildVersion $BuildVersion -PythonTag $pyTag `
            -AbiTag "${pyTag}t" -LogPrefix 'torch-rocm-ft' `
            -ImportCode "import sys, torch; assert not sys._is_gil_enabled(), 'import torch enabled the GIL'; print(torch.__version__, torch.version.hip, 'GIL off')"
    } finally { Remove-Item -LiteralPath 'Env:\CMAKE_ARGS' -ErrorAction SilentlyContinue }
    Write-TorchRocmScratchFree -Path $WorkDir -Step 'twin wheel installed'
    $lines = Assert-TorchRocmTwinBuildTree -BuildDir (Join-Path $TorchSrc 'build')
    Write-Host "free-threaded torch: Py_GIL_DISABLED=1 on $lines compile line(s)"
    $findings = @(Get-TorchRocmTwinWheelFinding -Wheel $wheel -AbiTag "${pyTag}t" -TorchPythonDll (Join-Path $venv 'Lib\site-packages\torch\lib\torch_python.dll'))
    if ($findings.Count -gt 0) { throw "free-threaded torch: $(Split-Path $wheel -Leaf) fails the cp3XYt gates:`n  $($findings -join "`n  ")" }
    # A move is a rename on the one scratch volume; a copy needs a wheel's room the twin no longer has.
    Move-Item -LiteralPath $wheel -Destination $OutputDir -Force
    Assert-TorchRocmStagedWheel -OutputDir $OutputDir -Name (Split-Path $wheel -Leaf)
    Remove-Item -LiteralPath $venv -Recurse -Force
    return (Join-Path $OutputDir (Split-Path $wheel -Leaf))
}

if ($MyInvocation.InvocationName -eq '.') { return }

# Refuses off the rocm lane (Get-GpuEnvironment.HasRocm) and off amd64, before anything is fetched.
$build = Initialize-MigraphxBuild -InstallDir $OutputDir -ScriptRoot $PSScriptRoot -Component 'PyTorch'
$OutputDir = $build.InstallDir
$rocmRoot = $build.RocmRoot
$release = "$env:ROCM_WINDOWS_RELEASE".Trim()
$torchVersion = Get-TorchRocmBuildVersion -Version "$env:PYTORCH_VERSION".Trim() -Release $release
Write-Host "=== torch $torchVersion from source (TheRock $rocmRoot, $($build.GpuTargets)) ==="

$python = Start-MigraphxBuildSession -WorkDir $WorkDir
$jobs = Get-BuildJobCount -MemGBPerJob 5
try {
    Switch-BuildPhase '1. sources'
    $torchSrc = Save-TorchRocmTree -Name 'pytorch' -Repository 'https://github.com/pytorch/pytorch.git' `
        -CommitKey 'TORCH_ROCM_WINDOWS_PYTORCH_COMMIT' -VersionKey 'PYTORCH_VERSION' -WorkDir $WorkDir
    # Submodule commits are the superproject's gitlinks: git verifies every object against them.
    Invoke-TorchRocmLogged -CommandLine 'git submodule update --init --recursive --depth 1 --jobs 8' -WorkingDir $torchSrc -LogName 'torch-rocm-submodules.log'

    Switch-BuildPhase '2. build venv'
    $env:UV_NO_CACHE = '1'; $env:UV_LINK_MODE = 'copy'
    $venvPy = New-TorchRocmBuildVenv -Python $python -Venv (Join-Path $WorkDir 'venv') -TorchSrc $torchSrc -WorkDir $WorkDir -LogPrefix 'torch-rocm'
    $pins = @{}
    foreach ($k in @([Environment]::GetEnvironmentVariables().Keys | Where-Object { "$_" -like 'TORCH_ROCM_WINDOWS_*' })) { $pins["$k"] = [Environment]::GetEnvironmentVariable("$k") }
    $req = Join-Path $WorkDir 'rocm-runtime.txt'
    $runtimeDir = Join-Path $WorkDir 'rocm-runtime'
    Set-Content -LiteralPath $req -Encoding utf8 -Value @(Save-TorchRocmRuntimeWheel -Dir $runtimeDir -Pin @(Get-TorchRocmRuntimePin -Pins $pins))
    Set-TorchRocmBootstrapEnvironment -GpuTargets $build.GpuTargets
    Install-TorchRocmRuntimeRequirement -Python $venvPy -Requirement $req -WorkDir $WorkDir -LogName 'torch-rocm-runtime.log'
    $pyTag = Get-TorchRocmPythonTag -Python $venvPy

    Switch-BuildPhase '3. torch (HIPIFY + wheel)'
    Invoke-TorchRocmLogged -CommandLine """$venvPy"" tools/amd_build/build_amd.py" -WorkingDir $torchSrc -LogName 'torch-rocm-hipify.log'
    Set-Content -LiteralPath (Join-Path $torchSrc 'torch\_rocm_init.py') -Encoding ascii -Value (Get-TorchRocmInitSource -Release $release)
    Write-Host "  OpenMP runtime: $(Assert-TorchRocmSystemLibomp -System32 ([Environment]::SystemDirectory))"
    $common = Get-TorchRocmCommonEnv -RocmRoot $rocmRoot -GpuTargets $build.GpuTargets
    Set-TorchRocmProcessEnv -Env (Get-TorchRocmTorchEnv -Common $common -BuildVersion $torchVersion -Release $release -Jobs $jobs `
            -Sccache:(Test-SccacheRemoteConfigured))
    $env:PATH = "$(Join-Path $rocmRoot 'bin');$env:PATH"
    $torchWheel = Invoke-TorchRocmWheelBuild -Python $venvPy -TorchSrc $torchSrc -WorkDir $WorkDir -BuildVersion $torchVersion `
        -PythonTag $pyTag -LogPrefix 'torch-rocm' `
        -ImportCode 'import torch; print(torch.__version__, torch.version.hip, torch.version.rocm, torch._C._cuda_getArchFlags())'

    Switch-BuildPhase '4. stage the torch wheel'
    New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null
    Copy-Item -LiteralPath $torchWheel -Destination $OutputDir -Force
    Assert-TorchRocmStagedWheel -OutputDir $OutputDir -Name (Split-Path $torchWheel -Leaf)

    Switch-BuildPhase '5. free-threaded twin'
    New-Item -ItemType Directory -Force -Path $FreeThreadedOutputDir | Out-Null
    $twinRow = Get-FreeThreadedTwinRow -Distribution 'torch'
    if (-not $twinRow) { throw 'free-threaded: torch has no row in the twin table (linux/scripts/03-media/free-threaded-twins.txt)' }
    $twinPlan = Get-TorchRocmTwinPlan -Verdict $twinRow.Verdict -Evidence $twinRow.Evidence
    Write-Host $twinPlan.Reason
    if ($twinPlan.Build) {
        Clear-TorchRocmTwinRoom -BuiltWheel $torchWheel -StagedDir $OutputDir
        $twin = Invoke-TorchRocmHardlinked {
            Invoke-TorchRocmFreeThreadedTwin -TorchSrc $torchSrc -WorkDir $WorkDir -RuntimeRequirement $req -RuntimeDir $runtimeDir `
                -BuildVersion $torchVersion -OutputDir $FreeThreadedOutputDir
        }
        Write-Host "free-threaded: staged $twin"
    }
    if (Test-Path -LiteralPath $runtimeDir) { Remove-Item -LiteralPath $runtimeDir -Recurse -Force }
    Complete-CurrentBuildPhase
} catch {
    Complete-SourceBuildFailure -Label 'PyTorch ROCm' -ErrorRecord $_
    throw
}

# Only the torch tree goes: the torchvision RUN (Build-TorchvisionRocmFromSource.ps1) builds in this venv.
Complete-MigraphxBuildSession -Label 'PyTorch ROCm' -WorkDir $torchSrc -Banner "=== torch $torchVersion built ($OutputDir); build venv kept in $WorkDir ==="
