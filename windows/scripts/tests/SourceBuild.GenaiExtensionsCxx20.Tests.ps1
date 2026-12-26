#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Synthetic CMakeLists only; NOT covered: that the extensions compile as C++20 (only the image build proves that).

# Harness-style (no BeforeAll) so the Linux mutation shards, which carry no Pester, can run it.
Import-Module (Join-Path $PSScriptRoot 'WindowsSourceBuild.TextPatchFixture.psm1') -ErrorAction Stop
. (Get-GenaiPatchDefinition 'Install-GenaiExtensionsCxx20Patch')
$script:Upstream = "if(OCOS_USE_WINRT)`n  set(CMAKE_CXX_STANDARD 20)`nelse()`n  set(CMAKE_CXX_STANDARD 17)`nendif()`n"
$script:PatchCMakeLists = { param($root) Install-GenaiExtensionsCxx20Patch -ExtensionsDir $root }

Describe 'Install-GenaiExtensionsCxx20Patch: the extensions build as C++20' {

    It 'raises the default branch to C++20, once across two runs (mutation)' {
        $out = Invoke-TestTextFilePatch 'CMakeLists.txt' $script:Upstream $script:PatchCMakeLists -Times 2
        Assert-Equal 2 ([regex]::Matches($out, 'set\(CMAKE_CXX_STANDARD 20\)')).Count 'both branches at C++20'
        Assert-Equal 0 ([regex]::Matches($out, 'CMAKE_CXX_STANDARD 17')).Count 'no C++17 left'
    }

    It 'refuses a CMakeLists that spells the standard differently' {
        Assert-Throws { Invoke-TestTextFilePatch 'CMakeLists.txt' "set(CMAKE_CXX_STANDARD 17 CACHE STRING x)`n" $script:PatchCMakeLists } -MessagePattern 'refusing to continue'
    }

    It 'stops when CMakeLists.txt is missing' {
        Assert-Throws { Invoke-InTestDir { param($root) Install-GenaiExtensionsCxx20Patch -ExtensionsDir $root 6>$null } } -MessagePattern 'file not found'
    }
}
