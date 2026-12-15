#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Synthetic config.cpp only; NOT covered: the real upstream file under clang-cl 23.1.7 (only the image build proves that).

# Harness-style (no BeforeAll) so the Linux mutation shards, which carry no Pester, can run it.
Import-Module (Join-Path $PSScriptRoot 'WindowsSourceBuild.TextPatchFixture.psm1') -ErrorAction Stop
. (Get-GenaiPatchDefinition 'Install-GenaiSnapshotCachePatch')
$script:EmplaceLine = '    v_.snapshot_cache.emplace();'
$script:AssignLine = '    v_.snapshot_cache = Config::Engine::DynamicBatching::SnapshotCache{};'
$script:PatchConfigCpp = { param($root) Install-GenaiSnapshotCachePatch -SourceDir $root }

Describe 'Install-GenaiSnapshotCachePatch: optional<SnapshotCache>::emplace() in config.cpp' {

    It 'replaces the zero-argument emplace with the assignment, once across two runs (mutation)' {
        $out = Invoke-TestTextFilePatch 'src\config.cpp' "void f() {`r`n$script:EmplaceLine`r`n}`r`n" $script:PatchConfigCpp -Times 2
        Assert-Match ([regex]::Escape($script:AssignLine)) $out 'the assignment'
        Assert-Equal 0 ([regex]::Matches($out, 'snapshot_cache\.emplace\(')).Count 'no emplace left'
    }

    It 'refuses a config.cpp whose emplace is spelled differently' {
        Assert-Throws { Invoke-TestTextFilePatch 'src\config.cpp' "void f() {`r`n    v_.snapshot_cache.emplace( );`r`n}`r`n" $script:PatchConfigCpp } -MessagePattern 'refusing to continue'
    }

    It 'stops when config.cpp is missing' {
        Assert-Throws { Invoke-InTestDir { param($root) Install-GenaiSnapshotCachePatch -SourceDir $root 6>$null } } -MessagePattern 'file not found'
    }
}
