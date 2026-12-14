#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

# The presets suites' fixtures: committed trees under fixtures\cmake-presets, and trees a case writes itself.

Set-StrictMode -Version Latest
Import-Module (Join-Path (Split-Path $PSScriptRoot -Parent) 'modules\WindowsCMakePresets.Common.psm1') -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'TestHarness.psm1') -DisableNameChecking -ErrorAction Stop

$script:FixtureRoot = [IO.Path]::Combine($PSScriptRoot, 'fixtures', 'cmake-presets')

# A committed tree's root file, with the separators the reader's own paths carry.
function Get-PresetsFixturePath {
    param([Parameter(Mandatory)][string]$Case)
    return [IO.Path]::GetFullPath([IO.Path]::Combine($script:FixtureRoot, $Case, 'CMakePresets.json'))
}

# -Files maps a path under -Root to raw text or a presets object, which gets "version": 10 when it has none.
function New-PresetsFixture {
    param([Parameter(Mandatory)][string]$Root, [Parameter(Mandatory)][System.Collections.IDictionary]$Files)
    $text = [ordered]@{}
    foreach ($name in $Files.Keys) {
        $data = $Files[$name]
        if ($data -is [System.Collections.IDictionary] -and -not $data.Contains('version')) { $data['version'] = 10 }
        $text[$name] = if ($data -is [string]) { $data } else { ConvertTo-Json -InputObject $data -Depth 20 }
    }
    Write-TestFileTree -Root $Root -Files $text
    return (Join-Path $Root 'CMakePresets.json')
}

# Issues as ordinally sorted 'kind: message' lines, so one assertion shows every issue a case produced.
function Format-PresetsFixtureIssue {
    param([AllowEmptyCollection()][object[]]$Issue = @())
    $lines = [System.Collections.Generic.List[string]]::new()
    foreach ($item in $Issue) { $lines.Add("$($item.Kind): $($item.Message)") }
    $lines.Sort([StringComparer]::Ordinal)
    return ($lines -join "`n")
}

function Get-PresetsFixtureIssue {
    param([Parameter(Mandatory)][string]$Case)
    return Format-PresetsFixtureIssue @(Get-CMakePresetIssue -Graph (Read-CMakePresetGraph -Path (Get-PresetsFixturePath $Case)))
}

# The golden consumer: one visible v-<name> per hidden configure preset of the hub's base file, and v-test.
function New-PresetsGoldenConsumer {
    param([Parameter(Mandatory)][string]$Root)
    $base = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..\..\cmake\presets\KataglyphisPresets.json')).Path
    $hidden = @((Get-Content -LiteralPath $base -Raw | ConvertFrom-Json -AsHashtable)['configurePresets'] | ForEach-Object { $_['name'] })
    $consumer = @{
        include          = @($base)
        configurePresets = @($hidden | ForEach-Object { @{ name = "v-$_"; inherits = $_ } })
        testPresets      = @(@{ name = 'v-test'; inherits = 'kataglyphis-test'; configurePreset = 'v-kataglyphis-linux-debug-clang' })
    }
    return New-PresetsFixture -Root $Root -Files @{ 'CMakePresets.json' = $consumer }
}

Export-ModuleMember -Function Get-PresetsFixturePath, New-PresetsFixture, Format-PresetsFixtureIssue, Get-PresetsFixtureIssue, New-PresetsGoldenConsumer
