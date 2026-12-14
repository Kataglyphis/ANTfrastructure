#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

# Keeps a C++ consumer's CMakePresets.json graph and its Build-Windows.config.psd1 rows in agreement; run from the hub by any C++ consumer, never copied. NOT covered: a configure, CMakeUserPresets.json, conditions other than equals ${hostSystemName}, BuildDirEnv and PresetEnv overrides.

[CmdletBinding()]
param(
    # Repository to check; falls back to $env:GITHUB_WORKSPACE, then the cwd's top level.
    [string] $RepoRoot,

    # The psd1 whose rows are graded; empty is $env:BUILD_WINDOWS_CONFIG, then <RepoRoot>\scripts\windows\Build-Windows.config.psd1, which may be absent.
    [string] $BuildConfigPath
)

Set-StrictMode -Version Latest

# Plain `throw`, never `Should`: consumers run the incompatible Pester 3.x and 5.x+ dialects.
Describe 'CMakePresets.json integrity' {

    BeforeAll {
        # Each It rethrows a setup error: Pester 6.1 reports a throw from BeforeAll as an escaped 'break'.
        $script:PresetsSetupError = $null
        $script:PresetsIssues = @()
        $script:PresetsVisible = 0
        try {
            # Relative to this file, never a stale vendored copy; -Global so the exports reach every It body.
            $modules = Join-Path $PSScriptRoot '..\..\..\windows\scripts\modules'
            foreach ($module in 'WindowsRepoHygiene.Common', 'WindowsConfig.Common', 'WindowsCMakePresets.Common') {
                Import-Module (Join-Path $modules "$module.psm1") -Force -Global -DisableNameChecking
            }
            # Params are visible here under every Pester version, but not inside an It under Pester 5.
            $root = Resolve-ConsumerRepoRoot -RepoRoot $RepoRoot -Label 'Presets check'
            $graph = Read-CMakePresetGraph -Path (Join-Path $root 'CMakePresets.json')

            # An explicit path must exist; only the default may be absent, which a repository without Windows presets needs.
            $configPath = Get-OrDefault $BuildConfigPath (Get-OrDefault $env:BUILD_WINDOWS_CONFIG '')
            $rows = $null
            if ($configPath) {
                if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) { throw "Presets check: no Build-Windows.config.psd1 at $configPath." }
            } else {
                $configPath = Join-Path $root 'scripts\windows\Build-Windows.config.psd1'
            }
            if (Test-Path -LiteralPath $configPath -PathType Leaf) {
                $rows = Get-ConfigValue -Config (Import-PowerShellDataFile -Path $configPath) -Path 'Build.Configurations'
            }

            $script:PresetsIssues = @(Get-CMakePresetIssue -Graph $graph) + @(Get-CMakePresetBuildConfigIssue -Graph $graph -Configurations $rows)
            $script:PresetsVisible = @($graph.Presets['configure'].Values | Where-Object { $_.Preset['hidden'] -ne $true }).Count
            $rowCount = if ($rows) { $rows.Count } else { 0 }
            Write-Host "Presets files: $(@($graph.Files.Keys) -join ', '); $script:PresetsVisible visible configure presets, $rowCount rows from $configPath"
        } catch {
            $script:PresetsSetupError = $_.Exception.Message
        }
        # A scriptblock, not a function: Pester 3.4 and 5+ agree on what an It body sees of $script:.
        $script:AssertNoPresetIssue = {
            param([string[]]$Kind)
            if ($script:PresetsSetupError) { throw $script:PresetsSetupError }
            $messages = @($script:PresetsIssues | Where-Object { $Kind -contains $_.Kind } | ForEach-Object Message)
            if ($messages) { throw "Presets check: $($messages -join ' | ')" }
        }
    }

    It 'loads CMakePresets.json and every file it includes, with a visible configure preset' {
        if ($script:PresetsSetupError) { throw $script:PresetsSetupError }
        if ($script:PresetsVisible -lt 1) { throw 'Presets check: no visible configure preset, so every other check would grade nothing.' }
    }

    It 'resolves every inherits to an existing, reachable parent without a cycle' {
        & $script:AssertNoPresetIssue inherits
    }

    It 'leaves no value to the order of a preset''s parents' {
        & $script:AssertNoPresetIssue order
    }

    It 'points every visible build, test and package preset at a visible, reachable configure preset' {
        & $script:AssertNoPresetIssue reference
    }

    It 'names only visible, reachable presets of one configure preset in every workflow' {
        & $script:AssertNoPresetIssue workflow
    }

    It 'gives every visible Windows configure preset its own binaryDir' {
        & $script:AssertNoPresetIssue windows-binarydir
    }

    It 'names a visible configure preset in every Build-Windows.config.psd1 row' {
        & $script:AssertNoPresetIssue psd1-preset
    }

    It 'agrees with each row on its build directory' {
        & $script:AssertNoPresetIssue psd1-builddir
    }

    It 'gives no two rows the same BuildDir' {
        & $script:AssertNoPresetIssue psd1-duplicate
    }

    It 'finds a Windows preset behind every row, and rows behind the Windows presets' {
        & $script:AssertNoPresetIssue psd1-windows, psd1-missing
    }
}
