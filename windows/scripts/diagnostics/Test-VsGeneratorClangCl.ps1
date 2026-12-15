#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
    Whether a Directory.Build.rsp moves a CMake Visual Studio generator build, one that names no toolset, to ClangCL and lld-link.
.DESCRIPTION
    Run through Invoke-DiagnosticProbe.ps1 against a finished image. Configures and builds an exe and a DLL twice: once
    plain, once under a Directory.Build.rsp with /p:PlatformToolset=ClangCL, and prints the Rich header of each output.
    Not covered: Flutter's own CMake files, which the image build proves.
#>
[CmdletBinding()]
param([string]$Nonce = '')
$ErrorActionPreference = 'Stop'
Import-Module 'C:\bkmnt\modules\WindowsTargetArch.Common.psm1' -Force -DisableNameChecking
Import-Module 'C:\bkmnt\modules\WindowsScripts.Shared.psm1' -Force -DisableNameChecking
Write-Host "VS generator ClangCL probe, nonce $Nonce"

$clang = (Get-Command clang-cl.exe -ErrorAction Stop).Source
$root = Split-Path (Split-Path $clang -Parent) -Parent
$env:LLVMInstallDir = $root
$env:LLVMToolsVersion = @(Get-ChildItem -LiteralPath (Join-Path $root 'lib\clang') -Directory)[0].Name
$generator = (& cmake --help | Select-String -Pattern '^\*?\s*(Visual Studio \d+ \d{4})' | Select-Object -First 1).Matches[0].Groups[1].Value
Write-Host "cmake: $((& cmake --version)[0]); generator: $generator; LLVM: $root ($env:LLVMToolsVersion)"

$project = [ordered]@{
    'CMakeLists.txt' = "cmake_minimum_required(VERSION 3.20)`nproject(p CXX)`nadd_executable(hello main.cpp)`nadd_library(lib SHARED lib.cpp)"
    'main.cpp' = 'int main() { return 0; }'
    'lib.cpp' = '__declspec(dllexport) int f() { return 1; }'
}
foreach ($case in 'plain', 'rsp') {
    $dir = New-TemporaryDirectory -Prefix "vsgen-$case-"
    $files = [ordered]@{} + $project
    if ($case -eq 'rsp') { $files['Directory.Build.rsp'] = '/p:PlatformToolset=ClangCL' }
    foreach ($name in $files.Keys) { [IO.File]::WriteAllText((Join-Path $dir $name), $files[$name]) }
    & cmake -S $dir -B (Join-Path $dir 'build') -G $generator -A x64 2>&1 | Select-String -Pattern 'compiler identification|Error' | ForEach-Object { Write-Host "  $case configure: $_" }
    & cmake --build (Join-Path $dir 'build') --config Release -- /v:n 2>&1 | Select-String -Pattern 'clang-cl\.exe|lld-link\.exe|link\.exe|CL\.exe|error' |
        Select-Object -First 6 | ForEach-Object { Write-Host "  $case build: $(([string]$_).Trim().Substring(0, [Math]::Min(160, ([string]$_).Trim().Length)))" }
    foreach ($out in @(Get-ChildItem (Join-Path $dir 'build\Release') -Include '*.exe', '*.dll' -Recurse -ErrorAction SilentlyContinue)) {
        $verdict = if (Test-PeRichHeader -Path $out.FullName) { 'RICH' } else { 'NO-RICH' }
        Write-Host "VSGEN $case $($out.Name) $verdict"
    }
}
