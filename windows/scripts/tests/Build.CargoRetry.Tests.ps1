#requires -Version 7.0
# mutation-gate: runs on the Windows lane
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# cargo-retry.cmd against a cmd.exe copy named cargo.exe, which runs a fixture batch in place of cargo.

# Fails once with a transient file lock, then succeeds; each attempt leaves its marker.
function New-TransientLockCargo {
    param([Parameter(Mandatory)][string]$Directory)
    return New-TestBatchTool -Directory $Directory -Name 'fake-cargo-retry.cmd' -Line @(
        'if exist "%~dp0attempt.marker" goto recovered',
        'echo first > "%~dp0attempt.marker"',
        'echo failed to remove temporary directory (os error 32) 1>&2',
        'exit /b 1',
        ':recovered',
        'echo second > "%~dp0recovery.marker"',
        'echo recovered-stdout')
}

function Invoke-CargoWrapper {
    param([string]$Wrapper = (Join-Path (Get-RepoRoot) 'windows/scripts/cargo-retry.cmd'), [string]$Fake, [string]$Directory)
    Copy-Item -LiteralPath (Join-Path $env:SystemRoot 'System32\cmd.exe') -Destination (Join-Path $Directory 'cargo.exe') -Force
    $stderr = Join-Path $Directory 'stderr.txt'
    Invoke-WithEnv @{ PATH = "$Directory;$env:PATH" } {
        $out = (& $Wrapper /d /c $Fake 2>$stderr) | Out-String
        [pscustomobject]@{ Output = $out; ExitCode = $global:LASTEXITCODE; Errors = Get-Content -Raw -LiteralPath $stderr }
    }
}

function Assert-CargoRetryRecovery {
    param([Parameter(Mandatory)]$Run, [Parameter(Mandatory)][string]$Directory)
    Assert-Equal 0 $Run.ExitCode 'the second attempt succeeds'
    Assert-Match 'detected transient Windows file lock.*retrying attempt 1 of 4' $Run.Output
    Assert-Match 'recovered-stdout' $Run.Output
    Assert-Equal 'first' ((Get-Content -LiteralPath (Join-Path $Directory 'attempt.marker') -Raw).Trim())
    Assert-Equal 'second' ((Get-Content -LiteralPath (Join-Path $Directory 'recovery.marker') -Raw).Trim())
    Assert-Match 'os error 32' $Run.Errors
}

# The wrapper is a cmd batch, so only a Windows host can run it.
if ($IsWindows) { Describe 'cargo-retry.cmd' {
    It 'keeps stdout and stderr apart, so Corrosion can read the native-static-libs note from stderr' {
        Invoke-InTestDir { param($dir)
            $fake = New-TestBatchTool -Directory $dir -Name 'fake-cargo.cmd' -ExitCode 3 -Line @(
                'echo stdout-marker', 'echo note: native-static-libs: kernel32.lib synchronization.lib 1>&2')
            $run = Invoke-CargoWrapper -Fake $fake -Directory $dir
            Assert-Equal 3 $run.ExitCode 'cargo exit code passes through'
            Assert-Match 'stdout-marker' $run.Output
            Assert-False ($run.Output -match 'native-static-libs') 'the note must not move to stdout'
            Assert-Match 'native-static-libs: kernel32\.lib synchronization\.lib' $run.Errors
        }
    }

    It 'retries a transient file lock and recovers on the next attempt' {
        Invoke-InTestDir { param($dir)
            $fake = New-TransientLockCargo -Directory $dir
            Assert-CargoRetryRecovery -Run (Invoke-CargoWrapper -Fake $fake -Directory $dir) -Directory $dir
        }
    }

    It 'fails the same recovery assertions when the retry guard is disabled (mutation)' {
        Invoke-InTestDir { param($dir)
            $fake = New-TransientLockCargo -Directory $dir
            $sourcePath = Join-Path (Get-RepoRoot) 'windows/scripts/cargo-retry.cmd'
            $source = [IO.File]::ReadAllText($sourcePath)
            $find = 'if !ATTEMPT! GEQ %MAX_RETRIES% goto done'
            Assert-MatchCount -Expected 1 -Actual $source -Pattern ([regex]::Escape($find)) -Message 'the mutation anchor must be unique'
            $mutant = Join-Path $dir 'cargo-retry-disabled.cmd'
            [IO.File]::WriteAllText($mutant, $source.Replace($find, 'if !ATTEMPT! GEQ 1 goto done'), [Text.Encoding]::ASCII)
            Assert-Throws {
                Assert-CargoRetryRecovery -Run (Invoke-CargoWrapper -Wrapper $mutant -Fake $fake -Directory $dir) -Directory $dir
            } -MessagePattern 'expected \[0\] but got \[1\].*the second attempt succeeds'
            Assert-False (Test-Path -LiteralPath (Join-Path $dir 'recovery.marker')) 'the disabled wrapper must not reach the second attempt'
        }
    }
} }
