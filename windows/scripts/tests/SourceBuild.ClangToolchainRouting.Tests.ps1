#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Each build that would fall back to MSVC's cl, link or lib names the LLVM tool instead; docs/windows-cross-builds.md § clang-cl everywhere.

Describe 'GStreamer meson archives with llvm-lib' {

    It 'sets AR to llvm-lib beside CC and CXX, so the amd64 host and the cross build machine skip lib.exe (mutation)' {
        $text = (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\build\Build-GstreamerFromSource.ps1' -FunctionName 'Initialize-GstCompiler').ToString()
        Assert-True ($text -match "(?m)^\s*\`$env:AR\s*=\s*'llvm-lib'") 'Initialize-GstCompiler sets AR=llvm-lib'
    }
}
