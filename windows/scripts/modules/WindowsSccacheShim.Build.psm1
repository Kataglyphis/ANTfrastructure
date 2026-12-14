#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

# A tool exe that runs another with fixed arguments, such as sccache on the real compiler, for build systems that drop a launcher or take tools from PATH; see docs/windows-build-resources.md § Persistent compile cache (sccache). Imports nothing.

Set-StrictMode -Version Latest

function New-ForwardShim {
    <#
    .SYNOPSIS
        Builds <OutDir>\<ExeName>, which runs -Command, each part quoted, then the caller's arguments verbatim; returns its path.
    .PARAMETER Builder
        The clang-cl that compiles the shim.
    #>
    param([Parameter(Mandatory)][string[]]$Command, [Parameter(Mandatory)][string]$OutDir,
        [Parameter(Mandatory)][string]$ExeName, [Parameter(Mandatory)][string]$Builder)
    $prefix = (@($Command | ForEach-Object { '"' + $_ + '"' }) -join ' ') -replace '\\', '\\' -replace '"', '\"'
    $source = @"
/* <command> <the caller's arguments, verbatim>; a host exe, so the arm64 cross file can use it too. */
#include <windows.h>
#include <stdio.h>
#include <wchar.h>
int wmain(void) {
const wchar_t *p = GetCommandLineW();
if (*p == L'"') { p++; while (*p && *p != L'"') p++; if (*p) p++; } else { while (*p && *p != L' ' && *p != L'\t') p++; }
while (*p == L' ' || *p == L'\t') p++;
static const wchar_t command[] = L"$prefix";
size_t n = wcslen(command) + wcslen(p) + 4;
wchar_t *cmd = (wchar_t *)HeapAlloc(GetProcessHeap(), 0, n * sizeof(wchar_t));
if (!cmd) return 1;
swprintf(cmd, n, L"%ls %ls", command, p);
STARTUPINFOW si; PROCESS_INFORMATION pi; DWORD code = 1;
ZeroMemory(&si, sizeof si); si.cb = sizeof si;
si.dwFlags = STARTF_USESTDHANDLES;
si.hStdInput = GetStdHandle(STD_INPUT_HANDLE); si.hStdOutput = GetStdHandle(STD_OUTPUT_HANDLE); si.hStdError = GetStdHandle(STD_ERROR_HANDLE);
if (!CreateProcessW(NULL, cmd, NULL, NULL, TRUE, 0, NULL, NULL, &si, &pi)) { fwprintf(stderr, L"forward shim: cannot start %ls (error %lu)\n", command, GetLastError()); return 1; }
WaitForSingleObject(pi.hProcess, INFINITE);
GetExitCodeProcess(pi.hProcess, &code);
return (int)code;
}
"@
    $null = New-Item -ItemType Directory -Force -Path $OutDir
    $stem = Join-Path $OutDir "$([IO.Path]::GetFileNameWithoutExtension($ExeName))-shim"
    [IO.File]::WriteAllText("$stem.c", $source)
    $exe = Join-Path $OutDir $ExeName
    # An x64 host exe on every lane: the cross lane's LIB names the target's libraries, so clang-cl finds VS and the SDK itself.
    $saved = @{ LIB = $env:LIB; INCLUDE = $env:INCLUDE }
    Remove-Item Env:LIB, Env:INCLUDE -ErrorAction SilentlyContinue
    try {
        & $Builder --target=x86_64-pc-windows-msvc -fuse-ld=lld /nologo /O2 /W3 "$stem.c" "/Fe$exe" "/Fo$stem.obj" 2>&1 | ForEach-Object { Write-Host "  shim| $_" }
    } finally {
        foreach ($k in $saved.Keys) { if ($null -ne $saved[$k]) { Set-Item -Path "Env:$k" -Value $saved[$k] } }
    }
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $exe)) { throw "the $ExeName shim did not build (exit $LASTEXITCODE)" }
    return $exe
}

function New-SccacheCompilerShim {
    <#
    .SYNOPSIS
        Builds <OutDir>\<ExeName>, which runs "<Sccache>" "<Compiler>" with the caller's arguments verbatim; returns its path.
    .PARAMETER Builder
        The clang-cl that compiles the shim; defaults to -Compiler, which must then be clang-cl.
    #>
    param([Parameter(Mandatory)][string]$Sccache, [Parameter(Mandatory)][string]$Compiler, [Parameter(Mandatory)][string]$OutDir,
        [string]$ExeName = 'clang-cl.exe', [string]$Builder = '')
    if (-not $Builder) { $Builder = $Compiler }
    return New-ForwardShim -Command @($Sccache, $Compiler) -OutDir $OutDir -ExeName $ExeName -Builder $Builder
}

function New-LlvmLinkerShim {
    <#
    .SYNOPSIS
        Builds link.exe and lib.exe in -OutDir, which run lld-link and llvm-lib from -ClangCl's directory; setuptools takes both bare from PATH.
    #>
    param([Parameter(Mandatory)][string]$ClangCl, [Parameter(Mandatory)][string]$OutDir)
    $llvmBin = Split-Path -Parent $ClangCl
    foreach ($tool in ([ordered]@{ 'link.exe' = 'lld-link.exe'; 'lib.exe' = 'llvm-lib.exe' }).GetEnumerator()) {
        $llvmTool = Join-Path $llvmBin $tool.Value
        if (-not (Test-Path -LiteralPath $llvmTool -PathType Leaf)) { throw "no $($tool.Value) beside $ClangCl" }
        $null = New-ForwardShim -Command @($llvmTool) -OutDir $OutDir -ExeName $tool.Key -Builder $ClangCl
    }
}

function Assert-LldLinkedModule {
    <#
    .SYNOPSIS
        Throws when -BuildDir holds no module, or one carries MSVC's Rich header, which lld-link never writes.
    .NOTES
        Test-PeRichHeader is WindowsTargetArch.Common's; the caller imports it, as this module imports nothing.
    #>
    param([Parameter(Mandatory)][string]$BuildDir, [Parameter(Mandatory)][string]$Label, [string[]]$Include = @('*.pyd'))
    $modules = @(Get-ChildItem -LiteralPath $BuildDir -Recurse -File -Include $Include -ErrorAction SilentlyContinue)
    if ($modules.Count -eq 0) { throw "${Label}: no $($Include -join ', ') under $BuildDir to check the linker of" }
    $msvc = @($modules | Where-Object { Test-PeRichHeader -Path $_.FullName } | ForEach-Object Name)
    if ($msvc.Count) { throw "${Label}: MSVC's linker built $($msvc -join ', '), not lld-link" }
    Write-Host "${Label}: $($modules.Count) modules under $BuildDir linked by lld-link"
}

Export-ModuleMember -Function New-ForwardShim, New-SccacheCompilerShim, New-LlvmLinkerShim, Assert-LldLinkedModule
