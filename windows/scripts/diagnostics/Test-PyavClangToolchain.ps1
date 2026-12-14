#requires -Version 7.0
<#
.SYNOPSIS
    Runs the FFmpeg script's PyAV compiler environment on this host: a setuptools extension built with clang-cl and lld-link.
.DESCRIPTION
    amd64: builds, imports and passes Assert-PyavClangLinked. arm64: compiles an 0xAA64 object and, where the ARM64 MSVC libs
    exist, links an 0xAA64 module that passes the same gate. Not covered: sccache, Cython output, FFmpeg's headers.
#>
[CmdletBinding()]
param(
    [string]$LlvmBin = 'C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools\VC\Tools\Llvm\x64\bin',
    [string]$Python = (Get-Command python -ErrorAction Stop).Source,
    [string]$WorkDir = (Join-Path ([IO.Path]::GetTempPath()) "pyav-clang-probe-$PID")
)
$ErrorActionPreference = 'Stop'
$repo = Resolve-Path (Join-Path $PSScriptRoot '..\..\..')
foreach ($m in 'WindowsSourceBuild.Common', 'WindowsTargetArch.Common', 'WindowsSccacheShim.Build') {
    Import-Module (Join-Path $repo "windows\scripts\modules\$m.psm1") -DisableNameChecking
}
$ffmpeg = Join-Path $repo 'windows\scripts\build\Build-FfmpegFromSource.ps1'
$ast = [Management.Automation.Language.Parser]::ParseFile($ffmpeg, [ref]$null, [ref]$null)
foreach ($name in 'Get-PyavCompilerEnvironment', 'Assert-PyavClangLinked') {
    $def = $ast.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name }, $true)
    . ([scriptblock]::Create($def.Extent.Text))
}
$env:PATH = "$LlvmBin;$env:PATH"
New-Item -ItemType Directory -Force -Path $WorkDir | Out-Null
$verdict = [ordered]@{}

Enter-VsDevCmdEnvironment -Arch amd64
Write-Host ('clang-cl: ' + (& (Join-Path $LlvmBin 'clang-cl.exe') --version | Select-Object -First 1))
$ext = Join-Path $WorkDir 'ext'
New-Item -ItemType Directory -Force -Path $ext | Out-Null
"#include <Python.h>`nstatic PyObject *answer(PyObject *s, PyObject *a) { return PyLong_FromLong(42); }`nstatic PyMethodDef m[] = {{`"answer`", answer, METH_NOARGS, NULL}, {NULL}};`nstatic struct PyModuleDef d = {PyModuleDef_HEAD_INIT, `"probe`", NULL, -1, m};`nPyMODINIT_FUNC PyInit_probe(void) { return PyModule_Create(&d); }`n" |
    Set-Content -LiteralPath (Join-Path $ext 'probe.c') -Encoding ascii
"from setuptools import setup, Extension`nsetup(name='probe', version='0', ext_modules=[Extension('probe', ['probe.c'])])`n" |
    Set-Content -LiteralPath (Join-Path $ext 'setup.py') -Encoding ascii
$venv = Join-Path $WorkDir 'venv'
& uv venv --quiet --python $Python $venv | Out-Host
$Python = Join-Path $venv 'Scripts\python.exe'
& uv pip install --quiet --python $Python setuptools wheel | Out-Host
if ($LASTEXITCODE) { throw "uv pip install failed (exit $LASTEXITCODE)" }
$amdEnv = Get-PyavCompilerEnvironment -Sccache $null -ShimDir (Join-Path $WorkDir 'shims-amd64')
Invoke-WithProcessEnvironment -Environment $amdEnv -ScriptBlock {
    Push-Location $ext
    try { & $Python setup.py build_ext 2>&1 | Out-Host; $verdict.amd64Build = $LASTEXITCODE -eq 0 } finally { Pop-Location }
}
$verdict.amd64Gate = $(try { Assert-PyavClangLinked -BuildDir (Join-Path $ext 'build'); $true } catch { Write-Host $_; $false })
$libDir = (Get-ChildItem -LiteralPath (Join-Path $ext 'build') -Directory -Filter 'lib.*' | Select-Object -First 1).FullName
$out = & $Python -I -c "import sys; sys.path.insert(0, r'$libDir'); import probe; print(probe.answer())"
$verdict.amd64Import = $LASTEXITCODE -eq 0 -and "$out".Trim() -eq '42'

Enter-VsDevCmdEnvironment -Arch arm64
$armEnv = Get-PyavCompilerEnvironment -Sccache $null -ShimDir (Join-Path $WorkDir 'shims-arm64') -TargetTriple (Get-ClangTargetTriple -Arch arm64)
$arm = Join-Path $WorkDir 'arm64\build'
New-Item -ItemType Directory -Force -Path $arm | Out-Null
"__declspec(dllexport) int answer(void) { return 42; }`n" | Set-Content -LiteralPath (Join-Path $arm 'a.c') -Encoding ascii
$sdkLib = Join-Path $env:WindowsSdkDir "lib\$($env:WindowsSDKVersion.TrimEnd('\'))"
$vcArm = Join-Path $env:VCToolsInstallDir 'lib\ARM64'
$verdict.arm64Link = 'skipped: this host has no ARM64 MSVC libs'
Invoke-WithProcessEnvironment -Environment $armEnv -ScriptBlock {
    & cl.exe /c /nologo /O2 /GL /MD (Join-Path $arm 'a.c') "/Fo$arm\a.obj" | Out-Host
    $verdict.arm64Obj = '0x{0:X4}' -f [BitConverter]::ToUInt16([IO.File]::ReadAllBytes("$arm\a.obj"), 0)
    if (Test-Path -LiteralPath $vcArm) {
        # setuptools passes the target's lib dirs as /LIBPATH ahead of LIB, which a second VsDevCmd entry leaves holding x64 first.
        $libPaths = @($vcArm, (Join-Path $sdkLib 'ucrt\arm64'), (Join-Path $sdkLib 'um\arm64')) | ForEach-Object { "/LIBPATH:$_" }
        & link.exe /nologo /INCREMENTAL:NO /LTCG /DLL /MANIFEST:EMBED,ID=2 /MANIFESTUAC:NO @libPaths "$arm\a.obj" "/OUT:$arm\a.pyd" | Out-Host
        $verdict.arm64Link = if (Test-Path "$arm\a.pyd") { '0x{0:X4}' -f (Get-PeFileMachine -Path "$arm\a.pyd") } else { 'none' }
        $verdict.arm64Gate = $(try { Assert-PyavClangLinked -BuildDir $arm; $true } catch { Write-Host $_; $false })
    }
}

$verdict.GetEnumerator() | ForEach-Object { Write-Host ("{0} = {1}" -f $_.Key, $_.Value) }
$linkSkipped = $verdict.arm64Link -like 'skipped:*'
$armOk = $verdict.arm64Obj -eq '0xAA64' -and ($linkSkipped -or ($verdict.arm64Link -eq '0xAA64' -and $verdict.arm64Gate))
$ok = $verdict.amd64Build -and $verdict.amd64Gate -and $verdict.amd64Import -and $armOk
$scope = if ($linkSkipped) { 'amd64 end to end, arm64 compile only' } else { 'amd64 end to end, arm64 compile and link' }
Write-Host ("VERDICT: " + $(if ($ok) { "PyAV's compiler environment builds with clang-cl and lld-link ($scope)" } else { 'FAILED' }))
if (-not $ok) { exit 1 }
