#requires -Version 7.0
# mutation-gate: runs on the Windows lane
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Real robocopy moves between temp directories, and an sccache stand-in first on PATH that records each call.

# A -Force reload would break WindowsScripts.Shared's guarded import, so an already loaded copy stays.
if (-not (Get-Module -Name 'WindowsBuild.Common')) { Import-Module (Join-Path (Get-RepoRoot) 'windows\scripts\modules\WindowsBuild.Common.psm1') -DisableNameChecking }

# A CI cache with an sccache object and a cargo archive, and the stand-in sccache; returns the env the cases run under.
function script:New-CiCacheFixture([string]$Dir) {
    Write-TestFileTree -Root $Dir -Files @{
        'ci\sccache\a\obj' = 'ci\sccache\a\obj'
        'ci\cargo\registry\cache\x.crate' = 'ci\cargo\registry\cache\x.crate'
    }
    $null = New-TestBatchTool -Directory (Join-Path $Dir 'bin') -Name 'sccache.cmd' -Line @(
        '>>"%FAKE_SCCACHE_LOG%" echo %*', 'if "%1"=="--version" echo sccache 0.19.0')
    return @{ PATH = "$(Join-Path $Dir 'bin');$env:PATH"; FAKE_SCCACHE_LOG = (Join-Path $Dir 'sccache.log'); SCCACHE_DIR = $null; CARGO_HOME = $null
        CI_COMPILER_CACHE = (Join-Path $Dir 'ci'); GLOBAL_CACHE_DIR = (Join-Path $Dir 'local'); KATAGLYPHIS_FAST_BUILD_DIR = $null }
}

Describe 'The pinned Windows sccache' {
    It 'carries the fixes the removed workarounds waited for: nvcc quoting (#2811, 0.18.0) and clang-cl module keys (#2876, 0.19.0)' {
        $pins = Get-Content -Raw -LiteralPath (Join-Path (Get-RepoRoot) 'linux\scripts\01-core\versions.env')
        Assert-True ($pins -match '(?m)^SCCACHE_WINDOWS_VERSION=(\d+\.\d+\.\d+)\r?$') 'SCCACHE_WINDOWS_VERSION is a plain release'
        Assert-True ([version]$Matches[1] -ge [version]'0.19.0') "SCCACHE_WINDOWS_VERSION=$($Matches[1]) predates #2876: stale module importers would reach the CI cache"
        Assert-Null (Get-Command Test-SccacheModuleSafe -ErrorAction SilentlyContinue) 'the gate is gone; restore the floor instead'
    }
}

Describe 'Restore-CiCompilerCache -RequireModuleSafeSccache' {
    It 'binds for a caller that still passes it, and tells that caller to drop it (mutation)' {
        $warnings = $null
        Assert-Null (Restore-CiCompilerCache -RequireModuleSafeSccache -CacheRoot '' -WarningVariable warnings -WarningAction SilentlyContinue)
        Assert-Match 'RequireModuleSafeSccache is obsolete' (@($warnings) -join ' ') 'the caller''s -WarningVariable sees it'
    }
}

Describe 'Restore-CiCompilerCache and Save-CiCompilerCache' {
    It 'moves sccache and cargo in, points SCCACHE_DIR and CARGO_HOME there, and back without cargo''s unpacked sources' {
        Invoke-InTestDir { param($d)
            Invoke-WithEnv (New-CiCacheFixture $d) {
                $restored = Restore-CiCompilerCache -Cache sccache, cargo 6>$null
                Assert-Equal (Join-Path $d 'local\sccache') $env:SCCACHE_DIR
                Assert-Equal (Join-Path $d 'local\cargo') $env:CARGO_HOME
                Assert-True (Test-Path -LiteralPath (Join-Path $d 'local\sccache\a\obj')) 'the object moved in'
                Assert-False (Test-Path -LiteralPath (Join-Path $d 'ci\sccache\a\obj')) 'moved, not copied'
                Write-TestFileTree -Root $d -Files @{
                    'local\sccache\b\new' = 'local\sccache\b\new'
                    'local\cargo\registry\src\x\lib.rs' = 'local\cargo\registry\src\x\lib.rs'
                    'local\cargo\git\checkouts\y\f' = 'local\cargo\git\checkouts\y\f'
                }
                Assert-True (Save-CiCompilerCache $restored 6>$null)
                foreach ($f in 'ci\sccache\a\obj', 'ci\sccache\b\new', 'ci\cargo\registry\cache\x.crate') {
                    Assert-True (Test-Path -LiteralPath (Join-Path $d $f)) "$f is saved"
                }
                Assert-False (Test-Path -LiteralPath (Join-Path $d 'ci\cargo\registry\src')) 'cargo unpacks registry\src again'
                Assert-False (Test-Path -LiteralPath (Join-Path $d 'ci\cargo\git\checkouts')) 'and git\checkouts'
                Assert-Equal '--version|--stop-server|--show-stats|--stop-server' ((Get-Content -LiteralPath $env:FAKE_SCCACHE_LOG) -join '|') 'a server never outlives a move'
            }
        }
    }

    It 'does nothing without CI_COMPILER_CACHE, and restores whatever sccache reports under the obsolete switch' {
        Invoke-InTestDir { param($d)
            Invoke-WithEnv (New-CiCacheFixture $d) {
                Assert-Null (Restore-CiCompilerCache -CacheRoot '')
                Assert-Null $env:SCCACHE_DIR 'SCCACHE_DIR stays unset'
                Assert-True (Save-CiCompilerCache $null) 'nothing to save is a success'
                $warnings = $null
                $restored = Restore-CiCompilerCache -RequireModuleSafeSccache -VersionText 'sccache 0.18.0' -WarningVariable warnings -WarningAction SilentlyContinue 6>$null
                Assert-NotNull $restored 'a caller that still passes the switch keeps its cache'
                Assert-Match 'RequireModuleSafeSccache is obsolete' (@($warnings) -join ' ') 'and is told to drop it'
                Assert-Equal (Join-Path $d 'local\sccache') $env:SCCACHE_DIR
            }
        }
    }

    It 'warns and returns $false when a cache cannot move back' {
        Invoke-InTestDir { param($d)
            Invoke-WithEnv (New-CiCacheFixture $d) {
                $restored = Restore-CiCompilerCache 6>$null
                Set-Content -LiteralPath (Join-Path $d 'blocker') -Value 'a file where the cache root should be'
                $restored.CacheRoot = Join-Path $d 'blocker'
                $warnings = $null
                $ok = Save-CiCompilerCache $restored -WarningVariable warnings -WarningAction SilentlyContinue 6>$null
                Assert-False $ok
                Assert-Match 'sccache could not move back: robocopy .* failed with exit code' (@($warnings) -join ' ')
            }
        }
    }
}
