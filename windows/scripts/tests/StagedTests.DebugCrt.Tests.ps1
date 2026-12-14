#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# NOT covered: the real Visual Studio and Windows SDK globs, and a /MDd binary loading that CRT (the arm64 run does both).

$script:StagedTestsPath = Join-Path (Get-RepoRoot) 'windows' 'scripts' 'build' 'Invoke-StagedTests.ps1'

# A one-test gtest binary that prints the PATH it ran under and leaves <exe>.ran: a .cmd on Windows, sh elsewhere.
function script:New-PathProbeTest([string]$Dir, [string]$Name) {
    if ($IsWindows) {
        $null = New-TestBatchTool -Directory $Dir -Name "$Name.cmd" -Line 'echo PATH=[%PATH%]', 'type nul > "%~f0.ran"', 'echo [  PASSED  ] 1 test.'
        return "$Name.cmd"
    }
    $path = Join-Path $Dir $Name
    [IO.File]::WriteAllText($path, "#!/bin/sh`necho `"PATH=[`$PATH]`"`n: > `"`$0.ran`"`necho '[  PASSED  ] 1 test.'`n")
    [IO.File]::SetUnixFileMode($path, [IO.UnixFileMode]'UserRead, UserWrite, UserExecute')
    return $Name
}

# One gtest probe per -Probe, 'name' or 'name=arch' for a debug_crt entry, run in that order with -Resolver; returns every line printed.
function script:Invoke-DebugCrtRun([string]$Dir, [string[]]$Probe, [scriptblock]$Resolver) {
    $entries = foreach ($spec in $Probe) {
        $name, $arch = $spec -split '='
        $entry = [ordered]@{ exe = (New-PathProbeTest $Dir $name); kind = 'gtest' }
        if ($arch) { $entry['debug_crt'] = $arch }
        $entry
    }
    $manifest = Join-Path $Dir 'tests.json'
    ConvertTo-Json -InputObject @($entries) | Set-Content -LiteralPath $manifest -Encoding utf8
    return @(& $script:StagedTestsPath -Manifest $manifest -DebugCrtResolver $Resolver 6>&1 | ForEach-Object { "$_" })
}

Describe 'Invoke-StagedTests.ps1: debug_crt' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:StagedTestsPath -FunctionName 'Resolve-StagedDebugCrt', 'Resolve-StagedDebugCrtSet', 'Get-StagedEntryPath')

    It 'resolves each distinct arch once, takes the first hit, and prefixes only an entry that names one' {
        $sep = [IO.Path]::PathSeparator
        $asked = [Collections.Generic.List[string]]::new()
        Set-Variable -Name DebugCrtResolver -Value { param($Arch) $asked.Add($Arch); @{ Crt = @("crt-$Arch", 'later'); Ucrt = @("ucrt-$Arch", 'later') } }
        $entries = @(ConvertFrom-Json -InputObject ('[{"exe":"a.exe","kind":"gtest","debug_crt":"arm64"},{"exe":"b.exe","kind":"gtest"},' +
                '{"exe":"c.exe","kind":"gtest","debug_crt":"arm64"},{"exe":"d.exe","kind":"exitcode","debug_crt":"x64"}]'))
        $set = Resolve-StagedDebugCrtSet -Entries $entries
        Assert-Equal 'arm64,x64' ($asked -join ',') 'one lookup per arch'
        Assert-Equal "crt-arm64${sep}ucrt-arm64${sep}runner" (Get-StagedEntryPath -Entry $entries[2] -CrtSet $set -Path 'runner')
        Assert-Equal 'runner' (Get-StagedEntryPath -Entry $entries[1] -CrtSet $set -Path 'runner') 'an entry without debug_crt keeps the runner PATH'
        Assert-Equal "crt-x64${sep}ucrt-x64${sep}runner" (Get-StagedEntryPath -Entry $entries[3] -CrtSet $set -Path 'runner')
    }

    It 'refuses a runner without the debug CRT or ucrtbased.dll, and a debug_crt naming no arch; asks nothing for a manifest without one' {
        $entries = @(ConvertFrom-Json -InputObject '[{"exe":"a.exe","kind":"gtest","debug_crt":"arm64"}]')
        Set-Variable -Name DebugCrtResolver -Value { param($Arch) @{ Crt = @(); Ucrt = @('ucrt') } }
        Assert-Throws { Resolve-StagedDebugCrtSet -Entries $entries } -MessagePattern '^no arm64 debug CRT under the runner VS; the staged ASan suite is a /MDd build$'
        Set-Variable -Name DebugCrtResolver -Value { param($Arch) @{ Crt = @('crt'); Ucrt = @($null) } }
        Assert-Throws { Resolve-StagedDebugCrtSet -Entries $entries } -MessagePattern '^no arm64 ucrtbased\.dll under the Windows SDK$'
        Set-Variable -Name DebugCrtResolver -Value { param($Arch) throw 'asked' }
        Assert-Equal 0 (Resolve-StagedDebugCrtSet -Entries @(ConvertFrom-Json -InputObject '[{"exe":"b.exe","kind":"gtest"}]')).Count 'no lookup'
        Assert-Throws { Resolve-StagedDebugCrtSet -Entries @(ConvertFrom-Json -InputObject '[{"exe":"e.exe","kind":"gtest","debug_crt":""}]') } `
            -MessagePattern '^e\.exe: debug_crt names no arch$'
    }

    It 'runs the debug_crt entry under that PATH, gives the next entry the runner PATH back, and restores it' {
        Invoke-InTestDir { param($dir)
            $sep = [IO.Path]::PathSeparator
            $runnerPath = $env:PATH
            $out = Invoke-DebugCrtRun -Dir $dir -Probe 'asan_test=arm64', 'plain_test' -Resolver { param($Arch) @{ Crt = @("crt-$Arch"); Ucrt = @("ucrt-$Arch") } }
            $seen = @($out | Where-Object { $_.StartsWith('PATH=[') })
            Assert-Equal 2 $seen.Count
            Assert-Equal "PATH=[crt-arm64${sep}ucrt-arm64${sep}$runnerPath]" $seen[0] 'the debug_crt entry'
            Assert-Equal "PATH=[$runnerPath]" $seen[1] 'the next entry'
            Assert-Equal $runnerPath $env:PATH 'the runner PATH after the run'
            Assert-Equal 'TESTS: passed=2 failed=0 skipped=0' $out[-1]
        }
    }

    It 'fails before the first test when the runner lacks the CRT a later entry needs' {
        Invoke-InTestDir { param($dir)
            Assert-Throws { Invoke-DebugCrtRun -Dir $dir -Probe 'plain_test', 'asan_test=arm64' -Resolver { param($Arch) @{ Crt = @(); Ucrt = @() } } } -MessagePattern '^no arm64 debug CRT'
            Assert-Equal 0 @(Get-ChildItem -LiteralPath $dir -Filter '*.ran').Count 'no test ran'
        }
    }
}
