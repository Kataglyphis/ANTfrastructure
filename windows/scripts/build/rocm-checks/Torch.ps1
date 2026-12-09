# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT

#requires -Version 7.0

<#
.SYNOPSIS
    rocm image: the app venv runs the ROCm torch/torchvision built from source (kernels for every rocBLAS GPU) and ai-edge-litert.
.DESCRIPTION
    One finding per gap, GPU-less (imports, dist metadata, the LiteRT accelerator load); NOT covered: a kernel
    running. The chain ORT's WebGPU EP is OrtWebGpu.ps1's. docs/windows-rocm.md § PyTorch on the rocm lane.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$nativeRoot = Split-Path $PSScriptRoot -Parent
if (-not (Test-Path (Join-Path $nativeRoot 'modules'))) { $nativeRoot = Split-Path $nativeRoot -Parent }
Import-Module (Join-Path $nativeRoot 'modules\WindowsNative.Common.psm1')


# Import errors go into the JSON line, never raised; "venv" is read first because Install-TorchRocm.ps1 checks pins on it.
function Get-TorchRocmProbeSource {
    return @'
import contextlib, ctypes, hashlib, importlib.metadata as md, io, json, os, re, sys, sysconfig
def version(dist):
    try:
        return md.version(dist)
    except md.PackageNotFoundError:
        return ""
def record_digest(dist):
    try:
        text = md.distribution(dist).read_text("RECORD") or ""
    except md.PackageNotFoundError:
        return ""
    return hashlib.sha256(text.encode()).hexdigest() if text else ""
def unmet(dist):
    names = [re.match(r"\s*([A-Za-z0-9._-]+)", r).group(1) for r in (md.requires(dist) or []) if ";" not in r]
    return [n for n in names if not version(n)]
gil = "t" if sysconfig.get_config_var("Py_GIL_DISABLED") else ""
report = {"venv": {"tag": "cp%d%d%s" % (sys.version_info[0], sys.version_info[1], gil),
                   "torch": version("torch"), "torchvision": version("torchvision"),
                   "setuptools": version("setuptools"), "onnxruntime": version("onnxruntime"),
                   "onnxruntime_record": record_digest("onnxruntime")}}
err = io.StringIO()
try:
    with contextlib.redirect_stderr(err):
        import torch, torchvision, rocm_sdk
    report.update(torch=torch.__version__, hip=torch.version.hip, rocm=torch.version.rocm,
                  torchvision=torchvision.__version__, rocm_sdk=rocm_sdk.__version__,
                  arch=str(torch._C._cuda_getArchFlags() or ""))
except Exception as exc:
    report["error"] = "%s: %s" % (type(exc).__name__, exc)
ort_facts = {}
try:
    with contextlib.redirect_stderr(err):
        import onnxruntime as ort
        ort_facts["dml"] = "DmlExecutionProvider" in ort.get_available_providers()
except Exception as exc:
    ort_facts["error"] = "import onnxruntime: %s: %s" % (type(exc).__name__, exc)
report["ort"] = ort_facts
lite, step = {}, "import ai_edge_litert.interpreter"
try:
    with contextlib.redirect_stderr(err):
        import ai_edge_litert, ai_edge_litert.interpreter as tfl
        lite.update(version=version("ai-edge-litert"), unmet=unmet("ai-edge-litert"), interpreter=hasattr(tfl, "Interpreter"))
        step = "import ai_edge_litert.compiled_model and create its Environment"
        import ai_edge_litert.compiled_model as lite_cm, ai_edge_litert.environment as lite_env
        lite.update(compiled_model=hasattr(lite_cm, "CompiledModel"), environment=lite_env.Environment.create() is not None)
        step = "load libLiteRtWebGpuAccelerator.dll"
        path = os.path.join(os.path.dirname(ai_edge_litert.__file__), "libLiteRtWebGpuAccelerator.dll")
        lite["accelerator"] = path if os.path.isfile(path) else ""
        if lite["accelerator"]:
            lite["accelerator_entry"] = hasattr(ctypes.WinDLL(path), "LiteRtAcceleratorImpl")
except Exception as exc:
    lite["error"] = "%s: %s: %s" % (step, type(exc).__name__, exc)
report["litert"] = lite
report["dists"] = {(d.metadata["Name"] or "").lower(): d.version for d in md.distributions()
                   if (d.metadata["Name"] or "").lower().startswith(("amd-torch", "rocm"))}
report["stderr"] = err.getvalue()[-2000:]
print(json.dumps(report))
'@
}

# The GPUs ROCm's rocBLAS ships kernels for; rocm-checks\LlamaCpp.ps1 grades ggml-hip against the same files.
function Get-TorchRocmRocblasGpu {
    param([Parameter(Mandatory)][string]$RocblasLibraryDir)
    try { $paths = [System.IO.Directory]::GetFiles($RocblasLibraryDir, 'TensileLibrary_lazy_*') }
    catch [System.IO.DirectoryNotFoundException] { return @() }
    $gpu = foreach ($path in $paths) {
        $lazy = [regex]::Match([System.IO.Path]::GetFileName($path), '^TensileLibrary_lazy_(gfx[0-9a-z]+)\.dat$')
        if ($lazy.Success) { $lazy.Groups[1].Value }
    }
    return @($gpu | Sort-Object -Unique)
}

# One section of the probe's report; a missing or malformed one reads as empty.
function Get-TorchRocmReportSection {
    param([Parameter(Mandatory)][hashtable]$Report, [Parameter(Mandatory)][string]$Name)
    $section = $Report[$Name]
    if ($section -is [System.Collections.IDictionary]) { return $section }
    return @{}
}

# The venv's extras: the chain ORT (its DML EP is what PyPI's wheels lack) and the --no-deps ai-edge-litert.
function Get-TorchRocmExtraFinding {
    param([Parameter(Mandatory)][hashtable]$Report)
    $ort = Get-TorchRocmReportSection -Report $Report -Name 'ort'
    $lite = Get-TorchRocmReportSection -Report $Report -Name 'litert'
    if ($ort['error']) { "Torch: the venv's onnxruntime: $($ort['error'])" }
    elseif (-not $ort['dml']) { "Torch: the venv's onnxruntime lists no DmlExecutionProvider: it is not the chain's CPU+DML wheel" }
    if ($lite['error']) { "Torch: ai-edge-litert: $($lite['error'])" }
    elseif (-not $lite['interpreter']) { 'Torch: ai-edge-litert: ai_edge_litert.interpreter has no Interpreter' }
    # An interpreter-only wheel with the DLL copied in would pass the checks below without any code that loads it (CON91).
    elseif (-not $lite['compiled_model'] -or -not $lite['environment']) { 'Torch: ai-edge-litert has no CompiledModel or no Environment, so nothing in it can load the WebGPU accelerator' }
    elseif (-not $lite['accelerator']) { 'Torch: ai-edge-litert ships no libLiteRtWebGpuAccelerator.dll: its WebGPU path is gone' }
    elseif (-not $lite['accelerator_entry']) { 'Torch: libLiteRtWebGpuAccelerator.dll loaded without its LiteRtAcceleratorImpl export' }
    foreach ($name in @($lite['unmet'] | Where-Object { $_ })) { "Torch: ai-edge-litert is installed --no-deps and the venv lacks its requirement $name" }
}

function Get-TorchRocmKernelFinding {
    param(
        [AllowEmptyString()][string]$ArchText,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Dists,
        [Parameter(Mandatory)][string]$Release,
        [AllowEmptyCollection()][string[]]$RocmGpu = @()
    )
    # rocBLAS may serve more GPUs than torch targets (multiarch); every GPU torch was built for needs rocBLAS and device kernels.
    $arch = @(ConvertFrom-DelimitedTargetList -Text $ArchText -SeparatorPattern '[\s;,]+')
    if ($arch.Count -eq 0) { 'Torch: torch reports no compiled GPU arch (torch._C._cuda_getArchFlags): it carries no kernels' }
    $sdkDevice = @($Dists.Keys | Where-Object { $_.StartsWith('rocm-sdk-device-') })
    if ($sdkDevice.Count -eq 0) { "Torch: no rocm-sdk-device-* dist: ROCm's libraries have no GPU kernels" }
    foreach ($name in $sdkDevice) {
        if ("$($Dists[$name])" -ne $Release) { "Torch: dist $name is '$($Dists[$name])', expected '$Release'" }
    }
    foreach ($gfx in $arch) {
        if ($RocmGpu -and $RocmGpu -notcontains $gfx) { "Torch: torch was built for $gfx, which ROCm's rocBLAS has no kernels for (it serves $($RocmGpu -join ', '))" }
        if (-not $Dists.Contains("rocm-sdk-device-$gfx")) { "Torch: no rocm-sdk-device-$gfx dist: torch was built for $gfx, the venv has no library kernels for it" }
    }
    # A null GPU set must not use .Count under StrictMode.
    if (-not $RocmGpu) { "Torch: ROCm's rocBLAS names no GPU (no TensileLibrary_lazy_gfx*.dat): cannot tell which device wheels the venv needs" }
}

# $Report is the probe's JSON as a hashtable (ConvertFrom-Json -AsHashtable).
function Get-TorchRocmFinding {
    param(
        [AllowNull()][hashtable]$Report,
        [AllowEmptyString()][string]$Release,
        # Get-TorchRocmRocblasGpu's set: each GPU needs its rocm-sdk, torch and torchvision device dists.
        [AllowEmptyCollection()][string[]]$RocmGpu = @()
    )
    if (-not $Release) { return 'Torch: ROCM_WINDOWS_RELEASE is not set - cannot tell which ROCm torch to expect' }
    if ($null -eq $Report) { return 'Torch: the app venv python printed no report' }
    Get-TorchRocmExtraFinding -Report $Report
    if ($Report['error']) { return "Torch: importing torch/torchvision/rocm_sdk failed: $($Report['error'])" }
    $suffix = "+rocm$Release"
    foreach ($pkg in 'torch', 'torchvision') {
        if (-not "$($Report[$pkg])".EndsWith($suffix)) { "Torch: $pkg is '$($Report[$pkg])', expected a '$suffix' build" }
    }
    if (-not $Report['hip']) { 'Torch: torch.version.hip is empty - this is not a HIP build of torch' }
    if ("$($Report['rocm'])" -ne $Release) { "Torch: torch.version.rocm is '$($Report['rocm'])', ROCM_WINDOWS_RELEASE is '$Release'" }
    if ("$($Report['rocm_sdk'])" -ne $Release) { "Torch: rocm_sdk is '$($Report['rocm_sdk'])', ROCM_WINDOWS_RELEASE is '$Release'" }
    $dists = Get-TorchRocmReportSection -Report $Report -Name 'dists'
    foreach ($dist in 'rocm', 'rocm-sdk-core', 'rocm-sdk-libraries') {
        if ("$($dists[$dist])" -ne $Release) { "Torch: dist $dist is '$($dists[$dist])', expected $Release" }
    }
    Get-TorchRocmKernelFinding -ArchText "$($Report['arch'])" -Dists $dists -Release $Release -RocmGpu $RocmGpu
}

# The check past the probe: the rocBLAS GPU set under $RocmRoot (none when unset or missing), then the findings.
function Get-TorchRocmImageFinding {
    param([Parameter(Mandatory)][hashtable]$Report, [AllowEmptyString()][string]$Release, [AllowEmptyString()][string]$RocmRoot)
    $rocmGpu = @(if ($RocmRoot) { Get-TorchRocmRocblasGpu -RocblasLibraryDir (Join-Path $RocmRoot 'bin\rocblas\library') })
    Write-Host "  torch $($Report['torch']) hip $($Report['hip']) torchvision $($Report['torchvision']) ($(if ($Report['venv']) { $Report['venv']['tag'] })); rocBLAS GPUs: $($rocmGpu -join ', ')"
    Get-TorchRocmFinding -Report $Report -Release $Release -RocmGpu $rocmGpu
}

# The one runner of the probe (Install-TorchRocm.ps1 dot-sources this file for it); throws without a report.
function Get-TorchRocmVenvReport {
    param([Parameter(Mandatory)][string]$Python)
    Invoke-PythonJsonProbe -Python $Python -Source (Get-TorchRocmProbeSource) -Prefix rocm-check-torch -DiscardStandardError -FailurePrefix 'the venv probe exited'
}

# Dot-sourced = definitions only; Test-RocmImage.ps1 runs it with &.
if ($MyInvocation.InvocationName -eq '.') { return }

$appDir = if ($env:TORCH_APP_DIR) { $env:TORCH_APP_DIR } else { 'C:\opt\OrchestrANT' }
$python = Join-Path $appDir '.venv\Scripts\python.exe'
if (-not (Test-Path -LiteralPath $python -PathType Leaf)) {
    "Torch: app venv python not found at $python"
    return
}
try {
    $report = Get-TorchRocmVenvReport -Python $python
} catch {
    "Torch: $($_.Exception.Message)"
    return
}
$rocmRoot = if ($env:HIP_PATH) { $env:HIP_PATH } else { "$env:ROCM_PATH" }
Get-TorchRocmImageFinding -Report $report -Release "$env:ROCM_WINDOWS_RELEASE" -RocmRoot $rocmRoot
