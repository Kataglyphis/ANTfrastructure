#requires -Version 7.0
# mutation-gate: runs on the Windows lane

# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Invoke-StagedTests.ps1's second run after a crash in someone else's module; NOT covered: a real driver fault.

$script:StagedTests = Join-Path (Get-RepoRoot) 'windows\scripts\build\Invoke-StagedTests.ps1'

Describe 'Invoke-StagedTests.ps1 rerun_on_fault' {

    # WARP's d3d10warp.dll and dxilconv.dll fault now and then under OxidANT's renderer tests (runs 51701609939, 52037739714).
    It 'runs a binary once more after a crash in a module on rerun_on_fault, and only then' {
        $fields = 'warp.cmd', '', '', 'd3d10warp.dll', '', '', 'c0000005', '0022ebde'
        $wer = { param($Since) @{ Properties = $fields.ForEach({ @{ Value = $_ } }) } }.GetNewClosure()
        # Crashes until it has run -Crashes times, one line in runs.txt each, then passes one test.
        $suite = { param($Dir, $Crashes, $Modules)
            $crash = 1..$Crashes | ForEach-Object { "if not exist crash$_ (echo x> crash$_ & exit /b -1073741819)" }
            $null = New-TestBatchTool -Directory $Dir -Name 'warp.cmd' -Line @('echo run>> runs.txt', $crash, 'echo test result: ok. 1 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out' | ForEach-Object { $_ })
            $entry = @{ exe = 'warp.cmd'; kind = 'cargo' }
            if ($Modules) { $entry.rerun_on_fault = @($Modules) }
            ConvertTo-Json -InputObject @($entry) | Set-Content -LiteralPath (Join-Path $Dir 'tests.json') -Encoding utf8
            & $script:StagedTests -Manifest (Join-Path $Dir 'tests.json') -CrashEventReader $wer -CrashEventWaitSeconds 0 6>&1 | ForEach-Object { "$_" } }
        $ran = { param($Dir) @(Get-Content -LiteralPath (Join-Path $Dir 'runs.txt')).Count }
        Invoke-InTestDir { param($d)
            $out = @(& $suite $d 1 'dxilconv.dll', 'd3d10warp.dll')
            Assert-Equal 'TESTS: passed=1 failed=0 skipped=0' $out[-1]
            Assert-Equal 1 @($out | Where-Object { $_ -like '::warning::warp.cmd crashed in a driver and runs once more;*d3d10warp.dll*' }).Count 'the first crash stays visible'
        }
        Invoke-InTestDir { param($d)
            Assert-Throws { & $suite $d 2 'd3d10warp.dll' } -MessagePattern 'STATUS_ACCESS_VIOLATION\); WER: faulting module d3d10warp\.dll'
            Assert-Equal 2 (& $ran $d) 'a second crash is final'
        }
        foreach ($modules in 'other.dll', $null) {
            Invoke-InTestDir { param($d)
                Assert-Throws { & $suite $d 1 $modules } -MessagePattern 'STATUS_ACCESS_VIOLATION'
                Assert-Equal 1 (& $ran $d) "no second run for a list of '$modules'"
            }
        }
    }
}
