#requires -Version 7.0
# mutation-gate: runs on the Windows lane
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# cargo-retry.cmd against a cmd.exe copy named cargo.exe, which runs a fixture batch in place of cargo.

# The wrapper is a cmd batch, so only a Windows host can run it.
if ($IsWindows) { Describe 'cargo-retry.cmd' {
    It 'keeps stdout and stderr apart, so Corrosion can read the native-static-libs note from stderr' {
        Invoke-InTestDir { param($dir)
            Copy-Item -LiteralPath (Join-Path $env:SystemRoot 'System32\cmd.exe') -Destination (Join-Path $dir 'cargo.exe')
            $fake = New-TestBatchTool -Directory $dir -Name 'fake-cargo.cmd' -ExitCode 3 -Line @(
                'echo stdout-marker', 'echo note: native-static-libs: kernel32.lib synchronization.lib 1>&2')
            $wrapper = Join-Path (Get-RepoRoot) 'windows/scripts/cargo-retry.cmd'
            $errPath = Join-Path $dir 'stderr.txt'
            Invoke-WithEnv @{ PATH = "$dir;$env:PATH" } {
                $out = (& $wrapper /d /c $fake 2>$errPath) | Out-String
                Assert-Equal 3 $global:LASTEXITCODE 'cargo exit code passes through'
                Assert-Match 'stdout-marker' $out
                Assert-False ($out -match 'native-static-libs') 'the note must not move to stdout'
            }
            Assert-Match 'native-static-libs: kernel32\.lib synchronization\.lib' (Get-Content -Raw -LiteralPath $errPath)
        }
    }
} }
