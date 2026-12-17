# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT

#requires -Version 7.0

<#
.SYNOPSIS
    Builds the torchvision wheel for Windows ROCm against the torch Build-TorchRocmFromSource.ps1 built (rocm lane only).
.DESCRIPTION
    The second RUN of Dockerfile.torch's torch-rocm-wheels stage. It builds in the venv the torch RUN leaves in
    -WorkDir (torch installed), so a torchvision failure or edit never re-runs the torch compile.
    Upstream vision at TORCH_ROCM_WINDOWS_TORCHVISION_COMMIT (TORCHVISION_VERSION), HIP ops for the
    ROCM_GFX_TARGETS; image IO is off. docs/windows-rocm.md § PyTorch on the rocm lane.
.PARAMETER OutputDir
    Holds the torch wheel on entry; afterwards exactly it and torchvision-<v>+rocm<r>-py3-none-win_amd64.whl.
.PARAMETER WorkDir
    The torch RUN's work dir with its build venv. Removed at the end.
#>
param(
    [string]$OutputDir = 'C:\torch-rocm-wheels',
    [string]$WorkDir = 'C:\b'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptAssetRoot = if (Test-Path (Join-Path $PSScriptRoot 'modules')) { $PSScriptRoot } else { Split-Path $PSScriptRoot -Parent }

# The torch builder's helpers and module imports; dot-sourced, it returns before its own build.
. (Join-Path $PSScriptRoot 'Build-TorchRocmFromSource.ps1') -OutputDir $OutputDir -WorkDir $WorkDir
foreach ($module in 'WindowsSccacheShim.Build.psm1', 'WindowsTargetArch.Common.psm1') {
    Import-Module (Join-Path $scriptAssetRoot "modules\$module") -DisableNameChecking
}

function Enable-TorchvisionRocmCompilerCache {
    # PyTorch skips automatic compiler wrappers on Windows/HIP; only this venv's host CXX needs one.
    param([string]$WorkDir, [System.Collections.IDictionary]$BuildEnv, [AllowEmptyString()][string]$SccachePath, [string]$PatchRoot)
    if (-not $SccachePath) { return }
    Invoke-RequiredSourcePatch -PatchFile (Join-Path $PatchRoot 'pytorch\001-torchvision-host-sccache.patch') `
        -SourceDir (Join-Path $WorkDir 'venv\Lib\site-packages')
    $BuildEnv['TORCHVISION_CXX_COMPILER_LAUNCHER'] = $SccachePath
}

function New-TorchvisionLinkerShim {
    # setuptools links torchvision with the first link.exe on PATH, MSVC's; returns the dir of shims for the image's lld-link and llvm-lib.
    param([Parameter(Mandatory)][string]$WorkDir, [string]$ClangCl = (Get-Command clang-cl.exe -ErrorAction Stop).Source)
    $dir = Join-Path $WorkDir 'llvm-linker-shim'
    New-LlvmLinkerShim -ClangCl $ClangCl -OutDir $dir
    return $dir
}

if ($MyInvocation.InvocationName -eq '.') { return }

$build = Initialize-MigraphxBuild -InstallDir $OutputDir -ScriptRoot $PSScriptRoot -Component 'torchvision'
$OutputDir = $build.InstallDir
$release = "$env:ROCM_WINDOWS_RELEASE".Trim()
$torchVersion = Get-TorchRocmBuildVersion -Version "$env:PYTORCH_VERSION".Trim() -Release $release
$visionVersion = Get-TorchRocmBuildVersion -Version "$env:TORCHVISION_VERSION".Trim() -Release $release
$venvPy = Join-Path $WorkDir 'venv\Scripts\python.exe'
if (-not (Test-Path -LiteralPath $venvPy -PathType Leaf)) { throw "no build venv at ${venvPy}: the torch RUN (Build-TorchRocmFromSource.ps1) leaves it" }
Write-Host "=== torchvision $visionVersion from source, against torch $torchVersion ==="

# Not Start-MigraphxBuildSession: it resets -WorkDir, which holds the torch RUN's venv.
Enter-VsDevCmdEnvironment
Start-SccacheServerSession
$jobs = Get-BuildJobCount -MemGBPerJob 5
try {
    Switch-BuildPhase '1. sources'
    $visionSrc = Save-TorchRocmTree -Name 'vision' -Repository 'https://github.com/pytorch/vision.git' `
        -CommitKey 'TORCH_ROCM_WINDOWS_TORCHVISION_COMMIT' -VersionKey 'TORCHVISION_VERSION' -WorkDir $WorkDir

    Switch-BuildPhase '2. torchvision'
    $env:UV_NO_CACHE = '1'; $env:UV_LINK_MODE = 'copy'
    # `import torchvision` imports PIL; torch's build requirements do not bring it.
    Invoke-TorchRocmLogged -CommandLine "uv pip install --python ""$venvPy"" pillow" -WorkingDir $WorkDir -LogName 'torchvision-rocm-deps.log'
    Set-TorchRocmBootstrapEnvironment -GpuTargets $build.GpuTargets
    $pyTag = Get-TorchRocmPythonTag -Python $venvPy
    $common = Get-TorchRocmCommonEnv -RocmRoot $build.RocmRoot -GpuTargets $build.GpuTargets
    $visionEnv = Get-TorchRocmVisionEnv -Common $common -BuildVersion $visionVersion -Jobs $jobs
    $sccache = Get-Command sccache.exe -ErrorAction SilentlyContinue
    $sccachePath = if ($sccache) { $sccache.Source } else { '' }
    Enable-TorchvisionRocmCompilerCache -WorkDir $WorkDir -BuildEnv $visionEnv -SccachePath $sccachePath -PatchRoot (Join-Path $scriptAssetRoot 'patches')
    Set-TorchRocmProcessEnv -Env $visionEnv
    $env:PATH = "$(Join-Path $build.RocmRoot 'bin');$env:PATH"
    $env:PATH = "$(New-TorchvisionLinkerShim -WorkDir $WorkDir);$env:PATH"
    Invoke-TorchRocmLogged -CommandLine """$venvPy"" setup.py bdist_wheel" -WorkingDir $visionSrc -LogName 'torchvision-rocm-wheel.log'
    Assert-LldLinkedModule -Label 'torchvision' -BuildDir (Join-Path $visionSrc 'build')
    $visionWheel = Install-TorchRocmBuiltWheel -Python $venvPy -SourceDir $visionSrc -Distribution 'torchvision' -BuildVersion $visionVersion `
        -PythonTag $pyTag -WorkDir $WorkDir -LogPrefix 'torchvision-rocm' -ImportCode ('import torchvision; from torchvision.extension import _has_ops; ' +
            "assert _has_ops(), 'torchvision C++ ops missing'; print(torchvision.__version__)")

    Switch-BuildPhase '3. stage the wheels'
    Copy-Item -LiteralPath $visionWheel -Destination $OutputDir -Force
    Assert-TorchRocmStagedWheel -OutputDir $OutputDir -Name @(
        (Get-TorchRocmWheelName -Distribution 'torch' -BuildVersion $torchVersion -PythonTag $pyTag), (Split-Path $visionWheel -Leaf))
    Complete-CurrentBuildPhase
} catch {
    Complete-SourceBuildFailure -Label 'torchvision ROCm' -ErrorRecord $_
    throw
}

Complete-MigraphxBuildSession -Label 'torchvision ROCm' -WorkDir $WorkDir -Banner "=== torch $torchVersion + torchvision $visionVersion built ($OutputDir) ==="
