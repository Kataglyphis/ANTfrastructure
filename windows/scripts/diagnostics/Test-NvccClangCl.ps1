#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
    Whether nvcc builds the same device code with clang-cl as its host compiler as with MSVC's cl.
.DESCRIPTION
    Run through Invoke-DiagnosticProbe.ps1 against the nvidia image. Each source compiles twice, -ccbin cl and
    -ccbin clang-cl -allow-unsupported-compiler; a pair is SAME when both build and cuobjdump's SASS matches, and the
    clang-cl object must also link with lld-link. It also reports whether clang's own CUDA frontend builds each source. Not covered: running a kernel, since the build has
    no GPU.
#>
[CmdletBinding()]
param([string]$Nonce = '')
$ErrorActionPreference = 'Stop'
Import-Module 'C:\bkmnt\modules\WindowsScripts.Shared.psm1' -Force -DisableNameChecking
Import-Module 'C:\bkmnt\modules\WindowsToolchainProbe.Common.psm1' -Force -DisableNameChecking
Write-Host "nvcc clang-cl probe, nonce $Nonce"

$cuda = $env:CUDA_PATH
$nvcc = Join-Path $cuda 'bin\nvcc.exe'
$clangCl = (Get-Command clang-cl.exe -ErrorAction Stop).Source
$cl = @(Get-ChildItem 'C:\Program Files*\Microsoft Visual Studio\*\*\VC\Tools\MSVC\*\bin\Hostx64\x64\cl.exe' | Sort-Object FullName)[-1].FullName
$work = New-TemporaryDirectory -Prefix 'nvcc-probe-'
Write-Host "nvcc: $((& $nvcc --version)[-2]); clang-cl: $((& $clangCl --version)[0]); cl: $cl"

$sources = [ordered]@{
    'plain.cu' = "__global__ void axpy(float a, const float* x, float* y, int n) { int i = blockIdx.x * blockDim.x + threadIdx.x; if (i < n) y[i] += a * x[i]; }`nint main() { float* d = nullptr; cudaMalloc(&d, 64); axpy<<<1, 16>>>(2.f, d, d, 16); return cudaFree(d) == cudaSuccess ? 0 : 1; }"
    'thrust.cu' = "#include <thrust/device_vector.h>`n#include <thrust/sort.h>`nint main() { thrust::device_vector<int> v(1024, 3); thrust::sort(v.begin(), v.end()); return v[0] == 3 ? 0 : 1; }"
    'cub.cu' = "#include <cub/block/block_reduce.cuh>`n__global__ void sum(const int* in, int* out) { using R = cub::BlockReduce<int, 128>; __shared__ typename R::TempStorage t; int s = R(t).Sum(in[threadIdx.x]); if (threadIdx.x == 0) *out = s; }`nint main() { int* d = nullptr; cudaMalloc(&d, 1024); sum<<<1, 128>>>(d, d); return cudaFree(d) == cudaSuccess ? 0 : 1; }"
}

function Invoke-Nvcc([string]$Source, [string]$Object, [string[]]$HostArgs) {
    return Invoke-ProbeTool -Output $Object -Command { & $nvcc -arch=sm_80 -std=c++17 -c $Source -o $Object @HostArgs }
}

function Get-Sass([string]$Object) {
    return (@(& (Join-Path $cuda 'bin\cuobjdump.exe') -sass $Object 2>&1 | Where-Object { $_ -match '^\s+/\*[0-9a-f]{4}\*/' }) -join "`n")
}

$verdicts = foreach ($name in $sources.Keys) {
    $src = Join-Path $work $name
    [IO.File]::WriteAllText($src, $sources[$name])
    $base = [IO.Path]::GetFileNameWithoutExtension($name)
    $msvc = Invoke-Nvcc $src (Join-Path $work "$base-cl.obj") @('-ccbin', $cl, '-Xcompiler', '/Zc:preprocessor')
    $llvm = Invoke-Nvcc $src (Join-Path $work "$base-clang.obj") @('-ccbin', $clangCl, '-allow-unsupported-compiler')
    $verdict = Get-ToolPairVerdict -Msvc $msvc -Llvm $llvm -Fingerprint { param($o) Get-Sass $o }
    if ($verdict -eq 'SAME') {
        $exe = Join-Path $work "$base.exe"
        $link = & lld-link /nologo "/out:$exe" $llvm.Detail "/libpath:$(Join-Path $cuda 'lib\x64')" cudart_static.lib 2>&1
        if ($LASTEXITCODE -ne 0) { $verdict = "LINK-FAILS $(@($link)[0])" }
    }
    Write-Host "NVCC $name $verdict"
    # clang's own CUDA frontend: a different device compiler, so only whether it builds is comparable.
    $clangCuda = & (Join-Path (Split-Path $clangCl -Parent) 'clang.exe') --target=x86_64-pc-windows-msvc -x cuda -std=c++17 "--cuda-path=$cuda" --cuda-gpu-arch=sm_80 -Wno-unknown-cuda-version -c $src -o (Join-Path $work "$base-clangcuda.obj") 2>&1
    Write-Host "CLANG-CUDA $name $(if ($LASTEXITCODE -eq 0) { 'BUILDS' } else { "FAILS $(@($clangCuda | Where-Object { "$_" -match 'error' })[0])" })"
    $verdict
}
Write-Host (Format-VerdictSummary -Tag 'NVCC-SUMMARY' -Group 'nvcc' -Verdict @($verdicts))
$global:LASTEXITCODE = 0
