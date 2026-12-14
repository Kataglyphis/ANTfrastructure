#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Each build that would fall back to MSVC's cl, link or lib names the LLVM tool instead; docs/windows-cross-builds.md § clang-cl everywhere.

function Get-RoutingFunctionText([string]$Script, [string]$Name) {
    $path = Join-Path (Get-RepoRoot) $Script
    $ast = [Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$null)
    $def = $ast.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $Name }, $true)
    if (-not $def) { throw "$Name not found in $Script" }
    return $def.Extent.Text
}

Describe 'GStreamer meson archives with llvm-lib' {

    It 'sets AR to llvm-lib beside CC and CXX, so the amd64 host and the cross build machine skip lib.exe (mutation)' {
        $text = Get-RoutingFunctionText 'windows\scripts\build\Build-GstreamerFromSource.ps1' 'Initialize-GstCompiler'
        Assert-True ($text -match "(?m)^\s*\`$env:AR\s*=\s*'llvm-lib'") 'Initialize-GstCompiler sets AR=llvm-lib'
    }
}
