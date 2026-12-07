#requires -Version 7.0
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT
# The part of a staged TensorRT tree the image ships; see docs/windows-builds.md § TensorRT setup.
[CmdletBinding()]
param(
    # Set-TensorrtTree.ps1's root, holding current\.
    [string]$SdkRoot = 'C:\tensorrt',
    [string]$Destination = 'C:\tensorrt-runtime',
    # An x64 image cannot load the arm64 DLLs, so on arm64 they go only to the bundle the plugin EP stages beside itself.
    [ValidateSet('amd64', 'arm64')][string]$TargetArch = 'amd64',
    [string]$BundleDestination = 'C:\tensorrt-bundle'
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# The SLA's distributable "runtime files .dll" that ORT's TensorRT EP links (nvinfer, nvonnxparser) or LoadLibrary()s (the rest).
$runtimeNames = @('^nvinfer_{0}\.dll$', '^nvinfer_plugin_{0}\.dll$', '^nvonnxparser_{0}\.dll$', '^nvinfer_builder_resource.*_{0}\.dll$')
# The notices travel with the DLLs; every other document stays behind with the SDK.
$licenseName = '(?i)(licen[cs]e|sla|acknowledg|notice|copyright)'

# Both exist on every lane: the image COPYs one, the ORT build mounts the other.
$null = New-Item -ItemType Directory -Force -Path $Destination, $BundleDestination
$shipRoot = if ($TargetArch -eq 'arm64') { $BundleDestination } else { Join-Path $Destination 'current' }
$sdk = Join-Path $SdkRoot 'current'
$dlls = @(foreach ($dir in 'bin', 'lib') {
        Get-ChildItem -LiteralPath (Join-Path $sdk $dir) -Filter '*.dll' -File -ErrorAction SilentlyContinue
    })
if ($dlls.Count -eq 0) {
    Write-Host "TensorRT: no runtime DLLs under '$sdk' -> nothing ships (no zip staged)."
    return
}
$major = @($dlls | ForEach-Object { if ($_.Name -match '^nvinfer_(\d+)\.dll$') { [int]$Matches[1] } } | Sort-Object -Descending)
if ($major.Count -eq 0) { throw "TensorRT tree '$sdk' has no nvinfer_<major>.dll; ORT's TensorRT EP cannot load it." }
$patterns = $runtimeNames | ForEach-Object { $_ -f $major[0] }
$keep = @($dlls | Where-Object { $n = $_.Name; @($patterns | Where-Object { $n -match $_ }).Count -gt 0 })
foreach ($p in $patterns) {
    if (-not @($keep | Where-Object Name -Match $p)) { throw "TensorRT tree '$sdk' has no DLL matching $p, which ORT's TensorRT EP loads." }
}

$bin = Join-Path $shipRoot 'bin'
$null = New-Item -ItemType Directory -Force -Path $bin
foreach ($f in $keep) { Copy-Item -LiteralPath $f.FullName -Destination $bin -Force }
$notices = @(Get-ChildItem -LiteralPath $sdk -File | Where-Object Name -Match $licenseName) +
    @(Get-ChildItem -LiteralPath (Join-Path $sdk 'doc') -Recurse -File -ErrorAction SilentlyContinue | Where-Object Name -Match $licenseName)
# The image keeps the notice on arm64 too, so its TENSORRT_ROOT still says TensorRT is staged.
$licenseDirs = @(@((Join-Path $shipRoot 'licenses'), (Join-Path $Destination 'current\licenses')) | Select-Object -Unique)
foreach ($licenses in @(if ($notices.Count -gt 0) { $licenseDirs })) {
    $null = New-Item -ItemType Directory -Force -Path $licenses
    foreach ($f in $notices) { Copy-Item -LiteralPath $f.FullName -Destination $licenses -Force }
}

$left = @(Get-ChildItem -LiteralPath $sdk -Recurse -File).Count - $keep.Count - $notices.Count
Write-Host ("TensorRT {0} ({1}): ships {2} runtime DLLs ({3:N1} MB) to {4} and {5} licence texts; {6} SDK files stay in the build stage." -f
    $major[0], $TargetArch, $keep.Count, (($keep | Measure-Object Length -Sum).Sum / 1MB), $bin, $notices.Count, $left)
$keep | ForEach-Object { Write-Host "  $($_.Name)" }
