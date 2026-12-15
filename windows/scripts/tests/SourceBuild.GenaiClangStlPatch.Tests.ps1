#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# A re-indented multi-line literal once changed the text this patch writes, so its own check refused it mid-chain; NOT covered: a real MSVC header.

# Harness-style (no BeforeAll) so the Linux mutation shards, which carry no Pester, can run it.
Import-Module (Join-Path $PSScriptRoot 'WindowsSourceBuild.TextPatchFixture.psm1') -ErrorAction Stop
. (Get-GenaiPatchDefinition 'Install-GenaiClangStlPatch')
$script:YvalsDefine = '#define _EMIT_STL_ERROR(NUMBER, MESSAGE)   static_assert(false, "error " #NUMBER ": " MESSAGE)'
# The patch finds the header through Get-MsvcToolsRoot, so the fixture points that at its directory.
$script:PatchYvals = { param($root) $script:MsvcRoot = $root; Install-GenaiClangStlPatch }
function script:Get-MsvcToolsRoot { $script:MsvcRoot }

Describe 'Install-GenaiClangStlPatch: the MSVC yvals_core.h clang no-op' {

    It 'wraps the define for clang with its lines unindented, once across two runs (mutation)' {
        $out = Invoke-TestTextFilePatch 'include\yvals_core.h' "// header`r`n$script:YvalsDefine`r`n// tail`r`n" $script:PatchYvals -Times 2
        Assert-Match '#ifdef __clang__\r\n#define _EMIT_STL_ERROR\(NUMBER, MESSAGE\)\r\n#else\r\n#define _EMIT_STL_ERROR' $out 'the clang branch, unindented'
        Assert-Equal 1 ([regex]::Matches($out, '#ifdef __clang__')).Count 'applied once'
    }

    It 'still refuses a header whose define changed format' {
        Assert-Throws { Invoke-TestTextFilePatch 'include\yvals_core.h' "#define _EMIT_STL_ERROR(N, M) static_assert(false, M)`r`n" $script:PatchYvals } -MessagePattern 'exact patch target did not match'
    }
}
