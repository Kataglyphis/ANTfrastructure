#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
    Counts the PE files of an image by tree and linker: MSVC's link.exe writes a Rich header, lld-link none.
.DESCRIPTION
    Run through Invoke-DiagnosticProbe.ps1 against a finished image. Prints one CENSUS line per tree, then the
    Rich-header files under -ListUnder. Not covered: static libraries and object files, which carry no Rich header.
#>
[CmdletBinding()]
param(
    [string[]]$Root = @('C:\'),
    [string[]]$Skip = @('C:\Windows'),
    [int]$Depth = 3,
    [string[]]$ListUnder = @('C:'),
    [string]$Nonce = ''
)
$ErrorActionPreference = 'Stop'
Write-Host "=== Rich-header census nonce=$Nonce ==="
$modules = if (Test-Path 'C:\bkmnt\modules') { 'C:\bkmnt\modules' } else { Join-Path $PSScriptRoot '..\modules' }
Import-Module (Join-Path $modules 'WindowsTargetArch.Common.psm1') -Force -DisableNameChecking

$trees = @{}
$listed = [Collections.Generic.List[string]]::new()
$unreadable = 0
$files = foreach ($r in $Root) {
    Get-ChildItem -LiteralPath $r -Recurse -File -Force -Include '*.exe', '*.dll', '*.pyd' -ErrorAction SilentlyContinue |
        Where-Object { $f = $_.FullName; -not ($Skip | Where-Object { $f.StartsWith("$_\", [StringComparison]::OrdinalIgnoreCase) }) }
}
foreach ($file in $files) {
    $parts = $file.FullName.Split('\')
    $tree = ($parts[0..([Math]::Min($Depth, $parts.Count - 2))]) -join '\'
    if (-not $trees.ContainsKey($tree)) { $trees[$tree] = [ordered]@{ Rich = 0; None = 0 } }
    try { $rich = Test-PeRichHeader -Path $file.FullName } catch { $unreadable++; continue }
    if ($rich) {
        $trees[$tree].Rich++
        if ($ListUnder | Where-Object { $file.FullName.StartsWith("$_\", [StringComparison]::OrdinalIgnoreCase) }) { $listed.Add($file.FullName) }
    } else {
        $trees[$tree].None++
    }
}
foreach ($tree in ($trees.Keys | Sort-Object)) {
    Write-Host ("CENSUS rich={0,6} none={1,6} {2}" -f $trees[$tree].Rich, $trees[$tree].None, $tree)
}
Write-Host "CENSUS unreadable=$unreadable"
foreach ($path in ($listed | Sort-Object)) { Write-Host "RICH $path" }
Write-Host "CENSUS done: $(@($files).Count) PE files, $($listed.Count) with a Rich header under $($ListUnder -join ', ')"
