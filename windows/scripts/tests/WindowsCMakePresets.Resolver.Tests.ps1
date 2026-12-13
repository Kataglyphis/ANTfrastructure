#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Harness-style, so the Linux mutation shards run it without Pester; NOT covered: real CMake (test-cmake-presets-base.sh) and the reader's other paths (WindowsCMakePresets.Common.Tests.ps1).

Import-Module (Join-Path (Split-Path $PSScriptRoot -Parent) 'modules\WindowsCMakePresets.Common.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'WindowsCMakePresets.Fixture.psm1') -Force -DisableNameChecking

$script:GoldenCensus = Join-Path $PSScriptRoot 'fixtures\cmake-presets\kataglyphis-presets.census.txt'

# The census lines of one preset of a committed tree, joined, so an assertion shows the whole preset.
function script:Get-ResolverCensusOf([string]$Case, [string]$Prefix) {
    $lines = @(Get-CMakePresetCensus -Path (Get-PresetsFixturePath $Case) | Where-Object { $_ -ceq $Prefix -or $_.StartsWith("$Prefix ", [StringComparison]::Ordinal) })
    return ($lines -join "`n")
}

Describe 'WindowsCMakePresets.Common: CMake''s include and inheritance rules' {
    It 'resolves a nested include against the including file and names a missing one' {
        Assert-Equal "configure v`nconfigure v generator=`"Ninja`"" (Get-ResolverCensusOf 'nested-include' 'configure v')
        Assert-Throws -MessagePattern 'File not found: .*nope\.json' -Body { Read-CMakePresetGraph -Path (Get-PresetsFixturePath 'missing-include') }
    }

    It 'refuses a preset name declared twice across files, as CMake does' {
        Assert-Throws -MessagePattern 'Duplicate preset: "kataglyphis-debug"' -Body { Read-CMakePresetGraph -Path (Get-PresetsFixturePath 'duplicate-name') }
    }

    It 'lets the preset win, then its earlier parent, per field and per cache variable, and a null unsets' {
        $expected = @('configure v', 'configure v binaryDir="v"', 'configure v cacheVariables.K="A"', 'configure v cacheVariables.M="V"',
            'configure v generator="A"', 'configure v toolchainFile="b.cmake"') -join "`n"
        Assert-Equal $expected (Get-ResolverCensusOf 'parent-order' 'configure v') 'N is unset by n and stays unset'
    }

    It 'inherits the condition but neither description nor displayName, and merges test fields one by one' {
        $expected = @('configure v', 'configure v condition={"lhs":"${hostSystemName}","rhs":"Linux","type":"equals"}', 'configure v generator="Ninja"') -join "`n"
        Assert-Equal $expected (Get-ResolverCensusOf 'inherit-fields' 'configure v')
        $expected = @('test vt', 'test vt configurePreset="v"', 'test vt execution.noTestsAction="error"', 'test vt execution.stopOnFailure=false',
            'test vt output.outputOnFailure=true') -join "`n"
        Assert-Equal $expected (Get-ResolverCensusOf 'inherit-fields' 'test vt')
    }

    It 'inherits an architecture''s or toolset''s value and strategy apart, and neither cmakeExecutable nor package configFile' {
        $expected = @('configure v', 'configure v architecture.strategy="external"', 'configure v architecture.value="arm64"',
            'configure v toolset.strategy="set"', 'configure v toolset.value="v143"') -join "`n"
        Assert-Equal $expected (Get-ResolverCensusOf 'arch-toolset' 'configure v')
        Assert-Equal "package vp`npackage vp configurePreset=`"v`"`npackage vp generators=[`"TGZ`"]" (Get-ResolverCensusOf 'arch-toolset' 'package vp')
    }

    It 'reports an unreachable parent, a parent order that decides a value, and a hidden configurePreset' {
        $text = Get-PresetsFixtureIssue 'graph-issues'
        Assert-Equal 'inherits,order,reference' ((($text -split "`n") | ForEach-Object { ($_ -split ':')[0] }) -join ',') $text
        Assert-Match "'from-b' in .*b\.json inherits 'from-a' from .*a\.json, a file .*b\.json does not include" $text
        Assert-Match "'conflict': its parents 'one' and 'two' give cacheVariables\.K different values \(`"1`" and `"2`"\)" $text
        Assert-Match "build preset 'to-hidden' names configure preset 'h', which is hidden" $text
    }

    It 'wants one leading configure step in a workflow and every later step on that configure preset' {
        $text = Get-PresetsFixtureIssue 'workflows'
        Assert-Match "workflow preset 'late' step 1 is build 'b'; CMake wants one configure step, first\." $text
        Assert-Match "workflow preset 'twice' step 2 is configure 'c2'; CMake wants one configure step, first\." $text
        Assert-Match "workflow preset 'other' step 2 names build preset 'b2', which configures 'c2', not the workflow's 'c'\." $text
        Assert-False $text.Contains("workflow preset 'ok'") $text
    }

    It 'grades Windows presets by the condition they inherit, not only their own' {
        $expected = 'windows-binarydir: visible Windows configure presets share one binaryDir: w1 (${sourceDir}/out/), w2 (${sourceDir}\OUT); each needs its own.'
        Assert-Equal $expected (Get-PresetsFixtureIssue 'windows-dirs')
    }

    It 'grades each psd1 row against a visible Windows preset, and wants rows when Windows presets exist' {
        $graph = Read-CMakePresetGraph -Path (Get-PresetsFixturePath 'windows-rows')
        $rows = @{
            debug = @{ Preset = 'w-debug'; BuildDir = 'build-debug' }
            dup   = @{ Preset = 'w-debug'; BuildDir = 'build-debug' }
            gone  = @{ Preset = 'nope'; BuildDir = 'build-gone' }
            hid   = @{ Preset = 'win'; BuildDir = 'build-win' }
            lin   = @{ Preset = 'lin'; BuildDir = 'build-lin' }
            rel   = @{ Preset = 'w-rel'; BuildDir = 'build-release' }
        }
        $expected = @(
            "psd1-builddir: row 'rel' builds in 'build-release', but 'w-rel' resolves binaryDir to '`${sourceDir}/build-rel/', not '`${sourceDir}/build-release/'."
            "psd1-duplicate: rows 'debug' and 'dup' share BuildDir 'build-debug'."
            "psd1-preset: row 'gone' names configure preset 'nope', which does not exist."
            "psd1-preset: row 'hid' names configure preset 'win', which is hidden."
            "psd1-windows: row 'lin' builds 'lin', whose resolved condition is not equals `${hostSystemName} Windows, so the Windows checks cannot see it."
        ) -join "`n"
        Assert-Equal $expected (Format-PresetsFixtureIssue @(Get-CMakePresetBuildConfigIssue -Graph $graph -Configurations $rows))
        $missing = Format-PresetsFixtureIssue @(Get-CMakePresetBuildConfigIssue -Graph $graph -Configurations $null)
        Assert-Match '^psd1-missing: visible Windows configure presets w-debug, w-rel but no Build-Windows\.config\.psd1 rows' $missing
    }
}

Describe 'cmake/presets/KataglyphisPresets.json' {
    It 'resolves, through a consumer include, to the reviewed golden census and no issue' {
        Invoke-InTestDir { param($d)
            $path = New-PresetsGoldenConsumer -Root $d
            $expected = @(Get-Content -LiteralPath $script:GoldenCensus) -join "`n"
            Assert-Equal $expected (@(Get-CMakePresetCensus -Path $path) -join "`n") 'a base-file change updates fixtures\cmake-presets\kataglyphis-presets.census.txt in the same commit'
            Assert-Equal '' (Format-PresetsFixtureIssue @(Get-CMakePresetIssue -Graph (Read-CMakePresetGraph -Path $path)))
        }
    }

    It 'holds only hidden kataglyphis- configure and test presets at version 10, and no ${fileDir}' {
        $text = Get-RepoText 'cmake/presets/KataglyphisPresets.json'
        $data = $text | ConvertFrom-Json -AsHashtable
        Assert-Equal '$comment,configurePresets,testPresets,version' (([string[]]@($data.Keys) | Sort-Object) -join ',')
        Assert-Equal 10 $data['version']
        foreach ($preset in @($data['configurePresets']) + @($data['testPresets'])) {
            Assert-Match '^kataglyphis-' $preset['name']
            Assert-True ($preset['hidden'] -eq $true) "$($preset['name']) must be hidden: a visible hub preset would show in every consumer's list"
        }
        Assert-False $text.Contains('${fileDir}') '${fileDir} would point into the hub, not the consumer'
    }
}
