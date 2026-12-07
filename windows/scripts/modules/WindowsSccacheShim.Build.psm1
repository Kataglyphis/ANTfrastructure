#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

# A compiler exe that runs sccache on the real one, for build systems that drop or ignore a launcher; see docs/windows-build-resources.md § Persistent compile cache (sccache). Imports nothing.

Set-StrictMode -Version Latest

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
    $cPath = { param($p) $p -replace '\\', '\\' }
    $source = @"
/* "<sccache>" "<compiler>" <the caller's arguments, verbatim>; a host exe, so the arm64 cross file can use it too. */
#include <windows.h>
#include <stdio.h>
#include <wchar.h>
int wmain(void) {
const wchar_t *p = GetCommandLineW();
if (*p == L'"') { p++; while (*p && *p != L'"') p++; if (*p) p++; } else { while (*p && *p != L' ' && *p != L'\t') p++; }
while (*p == L' ' || *p == L'\t') p++;
static const wchar_t sccache[] = L"$(& $cPath $Sccache)", compiler[] = L"$(& $cPath $Compiler)";
size_t n = wcslen(sccache) + wcslen(compiler) + wcslen(p) + 8;
wchar_t *cmd = (wchar_t *)HeapAlloc(GetProcessHeap(), 0, n * sizeof(wchar_t));
if (!cmd) return 1;
swprintf(cmd, n, L"\"%ls\" \"%ls\" %ls", sccache, compiler, p);
STARTUPINFOW si; PROCESS_INFORMATION pi; DWORD code = 1;
ZeroMemory(&si, sizeof si); si.cb = sizeof si;
si.dwFlags = STARTF_USESTDHANDLES;
si.hStdInput = GetStdHandle(STD_INPUT_HANDLE); si.hStdOutput = GetStdHandle(STD_OUTPUT_HANDLE); si.hStdError = GetStdHandle(STD_ERROR_HANDLE);
if (!CreateProcessW(NULL, cmd, NULL, NULL, TRUE, 0, NULL, NULL, &si, &pi)) { fwprintf(stderr, L"sccache shim: cannot start %ls (error %lu)\n", sccache, GetLastError()); return 1; }
WaitForSingleObject(pi.hProcess, INFINITE);
GetExitCodeProcess(pi.hProcess, &code);
return (int)code;
}
"@
    $null = New-Item -ItemType Directory -Force -Path $OutDir
    $src = Join-Path $OutDir 'sccache-shim.c'
    [IO.File]::WriteAllText($src, $source)
    $exe = Join-Path $OutDir $ExeName
    # An x64 host exe on every lane: the cross lane's LIB names the target's libraries, so clang-cl finds VS and the SDK itself.
    $saved = @{ LIB = $env:LIB; INCLUDE = $env:INCLUDE }
    Remove-Item Env:LIB, Env:INCLUDE -ErrorAction SilentlyContinue
    try {
        & $Builder --target=x86_64-pc-windows-msvc -fuse-ld=lld /nologo /O2 /W3 $src "/Fe$exe" "/Fo$(Join-Path $OutDir 'sccache-shim.obj')" 2>&1 | ForEach-Object { Write-Host "  shim| $_" }
    } finally {
        foreach ($k in $saved.Keys) { if ($null -ne $saved[$k]) { Set-Item -Path "Env:$k" -Value $saved[$k] } }
    }
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $exe)) { throw "the sccache compiler shim did not build (exit $LASTEXITCODE)" }
    return $exe
}

Export-ModuleMember -Function New-SccacheCompilerShim
