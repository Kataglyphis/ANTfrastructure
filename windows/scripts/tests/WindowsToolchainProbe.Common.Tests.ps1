#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

Describe 'WindowsToolchainProbe.Common' {
    Import-Module (Join-Path (Split-Path $PSScriptRoot -Parent) 'modules\WindowsToolchainProbe.Common.psm1') -Force
    $script:pwshExe = (Get-Process -Id $PID).Path

    It 'returns the output path when the tool exits 0 and wrote it' {
        Invoke-InTestDir -Body { param($dir)
            $out = Join-Path $dir 'a.obj'
            $r = Invoke-ProbeTool -Output $out -Command { Set-Content -LiteralPath $out -Value x; & $script:pwshExe -NoProfile -Command 'exit 0' }
            Assert-True $r.Ok
            Assert-Equal $out $r.Detail
        }
    }

    It 'fails a zero exit that wrote nothing, and a nonzero exit, with the exit code and the last three lines (mutation)' {
        Invoke-InTestDir -Body { param($dir)
            $out = Join-Path $dir 'a.obj'
            $r = Invoke-ProbeTool -Output $out -Command { & $script:pwshExe -NoProfile -Command 'exit 0' }
            Assert-False $r.Ok 'an exit 0 with no output file is no success'
            Assert-Equal 'exit 0: ' $r.Detail
            Set-Content -LiteralPath $out -Value stale
            $r = Invoke-ProbeTool -Output $out -Command { & $script:pwshExe -NoProfile -Command "'one'; ''; 'two'; 'three'; 'four'; exit 3" }
            Assert-False $r.Ok 'a stale output does not hide a failed run'
            Assert-Equal 'exit 3: two | three | four' $r.Detail
        }
    }

    It 'grades the MSVC side first, then the LLVM side, then the fingerprints (mutation)' {
        $ok = { param($d) [pscustomobject]@{ Ok = $true; Detail = $d } }
        $bad = [pscustomobject]@{ Ok = $false; Detail = 'exit 1: boom' }
        $len = { param($p) $p.Length }
        Assert-Equal 'MSVC-FAILS exit 1: boom' (Get-ToolPairVerdict -Msvc $bad -Llvm $bad -Fingerprint $len)
        Assert-Equal 'LLVM-FAILS exit 1: boom' (Get-ToolPairVerdict -Msvc (& $ok 'aa') -Llvm $bad -Fingerprint $len)
        Assert-Equal 'SAME' (Get-ToolPairVerdict -Msvc (& $ok 'aa') -Llvm (& $ok 'bb') -Fingerprint $len)
        Assert-Equal 'DIFFERENT' (Get-ToolPairVerdict -Msvc (& $ok 'aa') -Llvm (& $ok 'bbb') -Fingerprint $len)
        Assert-Equal 'DIFFERENT' (Get-ToolPairVerdict -Msvc (& $ok 'a') -Llvm (& $ok 'A') -Fingerprint { param($p) $p }) 'disassembly compares case-sensitively'
    }

    It 'counts each verdict word, sorted, and keeps an empty group readable' {
        Assert-Equal 'ASM g files=4 LLVM-FAILS=2 SAME=2' (Format-VerdictSummary -Tag 'ASM' -Group 'g' -Verdict @('SAME', 'LLVM-FAILS x: y', 'SAME', 'LLVM-FAILS z'))
        Assert-Equal 'ASM g files=0' (Format-VerdictSummary -Tag 'ASM' -Group 'g' -Verdict @())
    }
}
