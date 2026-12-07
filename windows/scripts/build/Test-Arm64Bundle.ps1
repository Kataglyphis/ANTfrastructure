#requires -Version 7.0
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
    Runs the shipped Windows arm64 bundle's tools and Python on an arm64 device.
.DESCRIPTION
    The cross lane proves the bundle statically (PE machine, import walk); this is the device
    half and the only check that says the bundle EXECUTES. Every step checks its exit code and
    the run must pass -MinPassed, so a device that ran nothing cannot look green.
    See docs/windows-cross-builds.md § Verification.
.PARAMETER BundleRoot
    The bundle root whose BUNDLE-ENV.ps1 is sourced. Defaults to C:\runtime.
.PARAMETER ZipPath
    Optional bundle zip; extracted into the root when it has no python.exe yet.
.PARAMETER MinPassed
    Minimum passing steps for the run to count, every step by default; 0 needs -AllowEmptyRun.
.PARAMETER AllowEmptyRun
    Permits -MinPassed 0, for probing a partial tree.
.EXAMPLE
    .\Test-Arm64Bundle.ps1 -ZipPath C:\temp\winarm64-bundle.zip
#>
[CmdletBinding()]
param(
    [string]$BundleRoot = 'C:\runtime',
    [string]$ZipPath = '',
    [int]$MinPassed = 23,
    [switch]$AllowEmptyRun
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$ProgressPreference = 'SilentlyContinue'

function Get-BundleVerdict {
    # The floor and the failures decide together; printed output never does.
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Results,
        [Parameter(Mandatory)][int]$MinPassed,
        [switch]$AllowEmptyRun
    )
    $passed = @($Results | Where-Object { $_.Ok }).Count
    $failed = @($Results | Where-Object { -not $_.Ok }).Count
    if ($MinPassed -le 0 -and -not $AllowEmptyRun) { throw 'MinPassed 0 needs -AllowEmptyRun' }
    if ($failed -gt 0) { return @{ Ok = $false; Passed = $passed; Failed = $failed; Reason = "$failed step(s) failed" } }
    if ($passed -lt $MinPassed) { return @{ Ok = $false; Passed = $passed; Failed = $failed; Reason = "passed $passed, floor $MinPassed" } }
    return @{ Ok = $true; Passed = $passed; Failed = $failed; Reason = '' }
}

function Invoke-BundleStep {
    # Records one step by exit code; a throw is a failure too, never a crash of the run.
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][scriptblock]$Body,
        [Parameter(Mandatory)][AllowEmptyCollection()][System.Collections.Generic.List[object]]$Results
    )
    Write-Host "`n== $Name"
    $global:LASTEXITCODE = 0
    $detail = ''
    try { & $Body } catch { $detail = $_.Exception.Message }
    if (-not $detail -and $LASTEXITCODE -ne 0) { $detail = "exit $LASTEXITCODE" }
    $ok = -not $detail
    Write-Host ("   {0}{1}" -f $(if ($ok) { 'ok' } else { 'FAIL' }), $(if ($detail) { ": $detail" } else { '' }))
    $Results.Add([pscustomobject]@{ Name = $Name; Ok = $ok; Detail = $detail })
}

# The first of -Name under -Root that exists, else $null.
function Find-FirstPath {
    param([Parameter(Mandatory)][string]$Root, [Parameter(Mandatory)][string[]]$Name)
    return @($Name | ForEach-Object { Join-Path $Root $_ } | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1)[0]
}

function Import-GateModule {
    # A hub module the packing step put beside this gate (..\modules in a hub checkout).
    param([Parameter(Mandatory)][string]$Name)
    $path = Find-FirstPath -Root $PSScriptRoot -Name $Name, "..\modules\$Name"
    if (-not $path) { throw "no $Name beside $PSCommandPath" }
    Import-Module $path -Force -DisableNameChecking
}

function Assert-VulkanInfoSummary {
    # The loader ignores VK_DRIVER_FILES and VK_ADD_LAYER_PATH in an elevated process; HKLM is what it reads then.
    param(
        [Parameter(Mandatory)][ValidateSet('Drivers', 'ExplicitLayers')][string]$Kind,
        [Parameter(Mandatory)][string]$Manifest,
        [Parameter(Mandatory)][string]$Expect
    )
    if (([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        $key = "HKLM:\SOFTWARE\Khronos\Vulkan\$Kind"
        if (-not (Test-Path -LiteralPath $key)) { New-Item -Path $key -Force | Out-Null }
        New-ItemProperty -LiteralPath $key -Name $Manifest -Value 0 -PropertyType DWord -Force | Out-Null
    }
    $summary = @(& (Join-Path $BundleRoot 'lavapipe\vulkaninfo.exe') --summary 2>&1 | ForEach-Object { "$_" })
    if (-not ($summary -match $Expect)) { throw "vulkaninfo --summary names no '$Expect' (registered $Manifest under $Kind)" }
}

function Assert-BundleTorchWheelStack {
    param([Parameter(Mandatory)][string]$BundleRoot)

    $expected = @(
        'torch-*-cp313-cp313-win_arm64.whl'
        # torchvision tags py3-none from 0.29.2 on: one wheel serves every CPython.
        , @('torchvision-*-cp313-cp313-win_arm64.whl', 'torchvision-*-py3-none-win_arm64.whl')
        'markupsafe-*-cp313-cp313-win_arm64.whl'
        'pillow-*-cp313-cp313-win_arm64.whl'
        'filelock-*.whl'
        'setuptools-*.whl'
        'sympy-*.whl'
        'mpmath-*.whl'
        'networkx-*.whl'
        'jinja2-*.whl'
        'fsspec-*.whl'
    )
    $wheelDir = Join-Path $BundleRoot 'wheels'
    $missing = @($expected | Where-Object { -not @(@($_) | Where-Object { @(Get-ChildItem $wheelDir -Filter $_ -File).Count -ge 1 }) } |
        ForEach-Object { @($_) -join ' or ' })
    if ($missing.Count -gt 0) { throw "wheel store misses $($missing.Count) torch-stack wheel(s): $($missing -join ', ')" }
}

function Assert-BundleVsRuntime {
    param([Parameter(Mandatory)][string]$BundleRoot)

    foreach ($name in 'clang_rt.asan_dynamic-aarch64.dll', 'vcomp140.dll') {
        $dll = Join-Path $BundleRoot "bin\$name"
        if (-not (Test-Path $dll)) { throw "missing $dll" }
        $bytes = [IO.File]::ReadAllBytes($dll)
        $peOff = [BitConverter]::ToInt32($bytes, 0x3C)
        if ($bytes[$peOff] -ne 0x50 -or $bytes[$peOff + 1] -ne 0x45) { throw "$name is not a PE file" }
        $machine = [BitConverter]::ToUInt16($bytes, $peOff + 4)
        if ($machine -ne 0xAA64) { throw ('{0}: machine 0x{1:X4}, expected 0xAA64' -f $name, $machine) }
    }
}

if ($MyInvocation.InvocationName -eq '.') { return }

if ($ZipPath -and -not (Test-Path (Join-Path $BundleRoot 'python\python.exe'))) {
    Write-Host "== extracting $ZipPath"
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('arm64bundle-' + [guid]::NewGuid().ToString('N'))
    Expand-Archive -Path $ZipPath -DestinationPath $tmp -Force
    New-Item -ItemType Directory -Force -Path $BundleRoot | Out-Null
    # Contents, never the directory: Move-Item onto an existing directory nests it one level deep.
    $children = @(Get-ChildItem $tmp)
    $source = if ($children.Count -eq 1 -and $children[0].PSIsContainer) { $children[0].FullName } else { $tmp }
    Move-Item (Join-Path $source '*') $BundleRoot -Force
    Remove-Item $tmp -Recurse -Force
}

$py = Join-Path $BundleRoot 'python\python.exe'
# The wheel store only: a device step that reached PyPI would prove nothing about the bundle.
$offlinePip = @('-m', 'pip', 'install', '--quiet', '--disable-pip-version-check', '--no-index', '--find-links', (Join-Path $BundleRoot 'wheels'))
if (-not (Test-Path $py)) { throw "no bundle python at $py - pass -ZipPath or point -BundleRoot at the bundle" }
. (Join-Path $BundleRoot 'BUNDLE-ENV.ps1')

$results = [System.Collections.Generic.List[object]]::new()
Invoke-BundleStep 'gio-querymodules (GIO module cache)' { & (Join-Path $BundleRoot 'bin\gio-querymodules.exe') (Join-Path $BundleRoot 'lib\gio\modules') } $results
Invoke-BundleStep 'hailortcli --version' { & (Join-Path $BundleRoot 'hailo\bin\hailortcli.exe') --version } $results
Invoke-BundleStep 'gst-inspect-1.0 --version' { & (Join-Path $BundleRoot 'bin\gst-inspect-1.0.exe') --version } $results
Invoke-BundleStep 'gst-launch pipeline (videotestsrc -> fakesink)' { & (Join-Path $BundleRoot 'bin\gst-launch-1.0.exe') -q videotestsrc num-buffers=1 '!' fakesink } $results
Invoke-BundleStep 'iree-run-module --help' { & (Join-Path $BundleRoot 'iree\bin\iree-run-module.exe') --help | Out-Null } $results
Invoke-BundleStep 'python ensurepip' { & $py -m ensurepip | Out-Null } $results
# Spelled out: verify-critical-fixes.sh (fix11) reads --no-index on every line that installs onnxruntime.
Invoke-BundleStep 'pip install from the wheel store (offline)' { & $py -m pip install --quiet --disable-pip-version-check --no-index --find-links (Join-Path $BundleRoot 'wheels') onnxruntime onnxruntime-genai-directml av } $results
Invoke-BundleStep 'python imports + ORT providers' {
    & $py -c "import sys, numpy, onnxruntime, av; print('PY', sys.version.split()[0], '| numpy', numpy.__version__, '| ort', onnxruntime.__version__, '| av', av.__version__); print('providers:', onnxruntime.get_available_providers()); assert 'CPUExecutionProvider' in onnxruntime.get_available_providers()"
} $results
# BACKLOG CON30: an import proves the DLLs load, only a session proves ORT computes. Test-Container.ps1's 63-byte Identity model.
$identityOnnxHex = '08083a370a100a017812017922084964656e746974791201675a0f0a0178120a0a08080112040a020801620f0a0179120a0a08080112040a0208014202100d'
Invoke-BundleStep 'ORT inference: the Identity model returns its input (CPU EP)' {
    $session = "import sys, numpy, onnxruntime as ort; s = ort.InferenceSession(bytes.fromhex('$identityOnnxHex'), providers=[sys.argv[1]]); y = float(s.run(['y'], {'x': numpy.array([42.0], numpy.float32)})[0][0]); print('ort', ort.__version__, '|', s.get_providers()[0], '| Identity(42.0) =', y); assert y == 42.0, y"
    # DirectML needs a GPU or WARP that a runner may lack, so its outcome is printed and never graded.
    $PSNativeCommandUseErrorActionPreference = $false
    Write-Host '   DirectML, printed only:'
    & $py -c $session DmlExecutionProvider 2>&1 | ForEach-Object { Write-Host "     $_" }
    & $py -c $session CPUExecutionProvider
} $results
# LAI-H2: the chain GenAI's arm64 wheel honours a JSON schema through llguidance; the tiny model never predicts the
# schema's one answer, so only a live mask prints 7. Export-Arm64Bundle.ps1 puts both scripts beside this gate.
Invoke-BundleStep 'GenAI llguidance: schema-constrained generate() on the device' {
    $out = & $py (Join-Path $PSScriptRoot 'genai-guidance-smoke.py') --fixture (Join-Path $PSScriptRoot 'tiny-genai-model.py') 2>&1
    $out | ForEach-Object { Write-Host "   $_" }
    if ($LASTEXITCODE -ne 0 -or -not ($out -match '^genai-guidance-schema-ok 7$')) {
        throw "GenAI did not honour the schema on the device (exit $LASTEXITCODE): built without USE_GUIDANCE, or the mask or the model load failed"
    }
} $results
Invoke-BundleStep 'cv2 import' { & $py -c "import cv2; print('cv2', cv2.__version__)" } $results
$ftPython = Join-Path $BundleRoot 'python-freethreaded\python3.*t.exe'
# BACKLOG CON74 added the free-threaded tree.
Invoke-BundleStep 'free-threaded interpreter: GIL off, stdlib extensions import' {
    $exe = @(Resolve-Path -Path $ftPython)[0].Path
    # -I keeps PYTHON_GIL out: it could re-enable the GIL and hide a build that never disabled it.
    & $exe -I -c "import sys, sysconfig, ssl, sqlite3, zlib, ctypes, bz2, lzma, hashlib, socket; g = sys._is_gil_enabled(); d = sysconfig.get_config_var('Py_GIL_DISABLED'); print('PY', sys.version.split()[0], '| sys._is_gil_enabled()', g, '| Py_GIL_DISABLED', d); assert not g and d == 1 and 'ARM64' in sys.version, sys.version"
} $results
# BACKLOG CON79 added the twins; the cross build could check only their tags, imports and PE machine.
Invoke-BundleStep 'free-threaded wheels: every twin loads with the GIL off' {
    $homes = @($env:PATH -split ';' | Where-Object { $_ -and $_.StartsWith($BundleRoot, [StringComparison]::OrdinalIgnoreCase) } | Select-Object -Unique)
    Import-GateModule 'WindowsPythonWheel.Common.psm1'
    # A bundle exported before CON91 names the store wheels-cp314t.
    $store = Find-FirstPath -Root $BundleRoot -Name 'wheels-free-threaded', 'wheels-cp314t'
    if (-not $store) { throw "$BundleRoot has no free-threaded wheel store" }
    Invoke-TwinDeviceProof -Interpreter (@(Resolve-Path -Path $ftPython)[0].Path) -Store $store `
        -Helper (Join-Path $PSScriptRoot 'free-threaded-wheel.py') -DllDirectory $homes
} $results
Invoke-BundleStep 'torch win-arm64 wheel stack present (cp313)' {
    Assert-BundleTorchWheelStack -BundleRoot $BundleRoot
} $results
Invoke-BundleStep 'VS runtimes present (aarch64: ASan + OpenMP)' {
    Assert-BundleVsRuntime -BundleRoot $BundleRoot
} $results

Invoke-BundleStep 'vulkaninfo lists llvmpipe (lavapipe ICD + loader run)' {
    $lavapipe = Join-Path $BundleRoot 'lavapipe'
    $icd = Join-Path $lavapipe 'lvp_icd.aarch64.json'
    if (-not (Test-Path $icd)) { throw "missing $icd" }
    $env:VK_DRIVER_FILES = $icd
    $env:VK_LOADER_DRIVERS_SELECT = '*lvp_icd*'
    Assert-VulkanInfoSummary -Kind Drivers -Manifest $icd -Expect 'llvmpipe'
} $results

# A store published before CON238 has no pytest-timeout; once the store carries it, it is installed and imported.
function Get-BundlePytestStack {
    param([Parameter(Mandatory)][string]$WheelDir)
    $packages = @('pytest', 'pytest-cov', 'pytest-benchmark', 'pytest-html', 'pytest-md', 'pytest-md-report', 'requests')
    $imports = @('pytest', 'pytest_cov', 'pytest_benchmark', 'pytest_html', 'pytest_md_report', 'requests', 'coverage')
    if (@(Get-ChildItem -LiteralPath $WheelDir -Filter 'pytest_timeout-*.whl' -ErrorAction SilentlyContinue).Count -gt 0) {
        $packages += 'pytest-timeout'; $imports += 'pytest_timeout'
    } else { Write-Host '  pytest-timeout: not in this store yet (CON238)' }
    return [pscustomobject]@{ Packages = $packages; Imports = $imports -join ', ' }
}

# BACKLOG CON67 added the pytest stack.
Invoke-BundleStep 'pytest stack from the wheel store (offline, the bundle interpreter''s tag)' {
    $stack = Get-BundlePytestStack -WheelDir (Join-Path $BundleRoot 'wheels')
    & $py @offlinePip @($stack.Packages)
    if ($LASTEXITCODE -ne 0) { throw "pip could not install the pytest stack offline (exit $LASTEXITCODE)" }
    & $py -c "import $($stack.Imports); print('pytest', pytest.__version__, '| coverage', coverage.__version__)"
} $results

$layerJson = Join-Path $BundleRoot 'vulkan-layers\VkLayer_khronos_validation.json'
# BACKLOG CON64 added the validation layer.
Invoke-BundleStep 'vulkaninfo loads the validation layer' {
    # Forcing the layer makes vkCreateInstance load the DLL; listing it alone would only read the JSON.
    $env:VK_INSTANCE_LAYERS = 'VK_LAYER_KHRONOS_validation'
    $env:VK_ADD_LAYER_PATH = Split-Path $layerJson
    try { Assert-VulkanInfoSummary -Kind ExplicitLayers -Manifest $layerJson -Expect 'VK_LAYER_KHRONOS_validation' }
    finally { Remove-Item Env:VK_INSTANCE_LAYERS, Env:VK_ADD_LAYER_PATH -ErrorAction SilentlyContinue }
} $results

# BACKLOG CON63: signalling, DTLS, SRTP and H.264 in one pipeline pair, as the amd64 smoke gate runs them.
Invoke-BundleStep 'WebRTC loopback: webrtcsink -> webrtcsrc decodes 60 frames over DTLS-SRTP' {
    Import-GateModule 'WindowsGstPlugins.Common.psm1'
    $note = Assert-GstWebRtcLoopback -GstLaunch (Join-Path $BundleRoot 'bin\gst-launch-1.0.exe') -Frames 60 -TimeoutSeconds 90 -LogDir (Join-Path ($env:RUNNER_TEMP ?? $env:TEMP) 'bundle-webrtc')
    if ($note) { Write-Host "   $note" }
} $results

function Test-BundleVpxRoundTrip {
    foreach ($codec in 'vp8', 'vp9') {
        & (Join-Path $BundleRoot 'bin\gst-launch-1.0.exe') videotestsrc num-buffers=10 ! 'video/x-raw,format=I420,width=64,height=64' ! "${codec}enc" ! "${codec}dec" ! fakesink | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "$codec round trip exited $LASTEXITCODE" }
    }
}

# A desktop Windows has Media Foundation unless it is an N edition; absent, the plugin cannot load and that is the host's fact.
function Test-BundleOnnxInference {
    Import-GateModule 'WindowsGstPlugins.Common.psm1'
    Assert-GstOnnxInferenceRun -GstLaunch (Join-Path $BundleRoot 'bin\gst-launch-1.0.exe') -WorkDir (Join-Path ($env:RUNNER_TEMP ?? $env:TEMP) 'bundle-onnxinference')
}

function Test-BundleMfVideoSource {
    if (Test-Path -LiteralPath (Join-Path $env:SystemRoot 'System32\MFPlat.dll')) {
        & (Join-Path $BundleRoot 'bin\gst-inspect-1.0.exe') mfvideosrc | Out-Null
    } else {
        Write-Host '   no MFPlat.dll on this device: not checked'
    }
}

# A wrong answer on a real adapter fails; no adapter is printed and proves nothing.
function Test-BundleDmlMatMul {
    Import-GateModule 'WindowsOrtDmlCheck.Common.psm1'
    $probe = Invoke-OrtDmlMatMulProbe -Python $py
    Write-Host "   $($probe.Status): $($probe.Detail)"
    if ($probe.Status -notin @('Pass', 'NoAdapter')) { throw $probe.Detail }
}

Invoke-BundleStep 'VP8 and VP9 encode and decode real frames' { Test-BundleVpxRoundTrip } $results
Invoke-BundleStep 'onnxinference runs real frames through a model' { Test-BundleOnnxInference } $results
Invoke-BundleStep 'mfvideosrc registers wherever Media Foundation exists' { Test-BundleMfVideoSource } $results
Invoke-BundleStep 'DirectML MatMul(matrix, 1-D vector) matches the CPU wherever an adapter exists' { Test-BundleDmlMatMul } $results

$verdict = Get-BundleVerdict -Results $results -MinPassed $MinPassed -AllowEmptyRun:$AllowEmptyRun
Write-Host "`n==== SUMMARY ===="
$results | ForEach-Object { Write-Host ("  {0} {1}" -f $(if ($_.Ok) { 'PASS' } else { 'FAIL' }), $_.Name) }
Write-Host ("  {0} passed, {1} failed (floor {2})" -f $verdict.Passed, $verdict.Failed, $MinPassed)
if (-not $verdict.Ok) { Write-Host "ARM64 BUNDLE SMOKE FAIL: $($verdict.Reason)"; exit 1 }
Write-Host 'ARM64 BUNDLE SMOKE PASS'
