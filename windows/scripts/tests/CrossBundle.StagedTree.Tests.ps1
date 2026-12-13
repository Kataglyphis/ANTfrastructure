#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# NOT covered: the real Copy-Arm64VsRuntime.ps1, which needs Visual Studio, and a run of the staged tree on a device.

Import-Module (Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsCrossBundle.Common.psm1') -Force -DisableNameChecking

# Two release suites, the DLL one imports, a debug suite, sources and a fake VS-runtime script; returns the tree's arguments.
function script:New-StagedTreeFixture([string]$Dir) {
    foreach ($pe in 'build/core_test.exe', 'build/perf_test.exe', 'runtime/dep.dll', 'debug/core_test.exe') {
        $imports = @(if ($pe -eq 'build/core_test.exe') { 'dep.dll' }) + 'KERNEL32.dll'
        New-OrtTestPe -Path (Join-Path $Dir $pe) -Import $imports -Machine 0xAA64
    }
    Write-TestFileTree -Root $Dir -Files @{ 'build/core_test.pdb' = 'pdb'; 'src/Resources/Shaders/a.slang' = 'a'; 'src/Resources/Models/plane.obj' = 'o' }
    $vsRuntime = Join-Path $Dir 'Copy-VsRuntime.ps1'
    Set-Content -LiteralPath $vsRuntime -Value @('param([string]$InstallDir, [switch]$Flat)',
        '$n = [string[]]@(Get-ChildItem -LiteralPath $InstallDir -Name); [Array]::Sort($n, [StringComparer]::Ordinal)',
        'Set-Content -LiteralPath (Join-Path $InstallDir vsruntime.txt) -Value "flat=$Flat; $($n -join '','')"')
    $build = Join-Path $Dir 'build'
    return @{
        Destination = (Join-Path $Dir 'tests'); SearchDirectory = @(Join-Path $Dir 'runtime'); Arch = 'arm64'; SourceRoot = (Join-Path $Dir 'src')
        Suites = @(
            @{ Source = (Join-Path $build 'core_test.exe'); Kind = 'gtest'; Args = @('--gtest_filter=-Gpu.*'); AllowedSkips = @(); Pdb = $true }
            @{ Source = (Join-Path $build 'perf_test.exe'); Kind = 'exitcode' }
        )
        DebugSuite = @{ Source = (Join-Path $Dir 'debug/core_test.exe'); Name = 'core_test-debug.exe'; Kind = 'gtest'; AllowedSkips = @('A.B'); DebugCrt = 'arm64' }
        Directories = @('Resources\Shaders'); Files = @('Resources/Models/plane.obj'); VsRuntimeScript = $vsRuntime
    }
}

Describe 'New-StagedTestTree' {

    It 'stages the suites, their DLL closure, -Extra, the debug suite and its runtimes, the sources, the runner and tests.json, in that order' {
        Invoke-InTestDir { param($dir)
            $options = New-StagedTreeFixture -Dir $dir
            $options.Extra = { param($Tests, $SearchDirectory)
                $seen = Join-Path $Tests 'extra.txt'
                Set-Content -LiteralPath $seen -Value "$(Get-TestOrdinalListing -Root $Tests) from $(@($SearchDirectory).Count) dir(s)"
                $seen
            }
            $tree = New-StagedTestTree @options
            $tests = $options.Destination
            Assert-Equal 'core_test.exe,core_test.pdb,dep.dll,perf_test.exe from 1 dir(s)' (Get-Content -LiteralPath (Join-Path $tests 'extra.txt') -Raw).Trim() '-Extra runs after the closure, before the debug suite'
            Assert-Equal 'flat=True; core_test-debug.exe,core_test.exe,core_test.pdb,dep.dll,extra.txt,perf_test.exe' (Get-Content -LiteralPath (Join-Path $tests 'vsruntime.txt') -Raw).Trim() 'the runtimes land beside the debug suite, before the sources'
            Assert-Equal 'dep.dll|extra.txt' (($tree.Closure | ForEach-Object { Split-Path $_ -Leaf }) -join '|') 'the closure, then what -Extra returned'
            Assert-Equal 'core_test.exe|perf_test.exe|core_test-debug.exe' ($tree.Staged -join '|')
            Assert-TestPathState -Root $tests -Present 'Resources/Shaders/a.slang', 'Resources/Models/plane.obj', 'tests.json'
            $runner = 'windows/scripts/build/Invoke-StagedTests.ps1'
            Assert-Equal (Get-TestRepoText $runner) ([IO.File]::ReadAllText((Join-Path $tests 'Invoke-StagedTests.ps1'))) 'the hub runner travels with its tests'
        }
    }

    It 'writes args and allowed_skips only for a row that names them, keeps an empty list as [], and marks the debug suite''s CRT' {
        Invoke-InTestDir { param($dir)
            $options = New-StagedTreeFixture -Dir $dir
            $tree = New-StagedTestTree @options
            $path = Join-Path $options.Destination 'tests.json'
            $raw = [IO.File]::ReadAllText($path)
            $entries = @(ConvertFrom-Json -InputObject $raw)
            Assert-Equal 'exe,kind,args,allowed_skips' ($entries[0].PSObject.Properties.Name -join ',') 'keys in a fixed order'
            Assert-Equal 0 @($entries[0].allowed_skips).Count 'an empty list refuses every skip'
            Assert-Equal 'exe,kind' ($entries[1].PSObject.Properties.Name -join ',') 'a row without the keys writes none'
            Assert-Equal 'core_test-debug.exe|gtest|A.B|arm64' "$($entries[2].exe)|$($entries[2].kind)|$($entries[2].allowed_skips)|$($entries[2].debug_crt)"
            Assert-Equal 'exe,kind,allowed_skips,debug_crt' ($entries[2].PSObject.Properties.Name -join ',')
            Assert-Match '"allowed_skips": \[\]' $raw 'written as [], never dropped or null'
            Assert-Equal 2 ([regex]::Matches($raw, '"allowed_skips"')).Count 'the release suite without a list carries no key'
            Assert-Equal 0x5B ([IO.File]::ReadAllBytes($path)[0]) 'UTF-8 with no byte-order mark'
            Assert-Equal 3 @($tree.Manifest).Count
        }
    }

    It 'refuses a row without a Kind before it copies anything, a missing suite, and a Pdb row without its .pdb' {
        Invoke-InTestDir { param($dir)
            $options = New-StagedTreeFixture -Dir $dir
            $options.Suites[1].Remove('Kind')
            Assert-Throws { New-StagedTestTree @options } -MessagePattern '^The staged suite perf_test\.exe names no Kind \(gtest, cargo, pytest or exitcode\)$'
            Assert-False (Test-Path -LiteralPath $options.Destination) 'nothing was staged'
            $options = New-StagedTreeFixture -Dir $dir
            $options.Suites[1].Source = Join-Path $dir 'build/gone.exe'
            Assert-Throws { New-StagedTestTree @options } -MessagePattern 'No staged suite at .*gone\.exe$'
            $options = New-StagedTreeFixture -Dir $dir
            Remove-Item -LiteralPath (Join-Path $dir 'build/core_test.pdb')
            Assert-Throws { New-StagedTestTree @options } -MessagePattern '^No .*core_test\.pdb beside .*core_test\.exe$'
        }
    }
}

Describe 'Copy-StagedTestSources' {

    It 'copies directories whole and files alone to the same relative paths, either separator, and needs a root to copy from' {
        Invoke-InTestDir { param($dir)
            Write-TestFileTree -Root (Join-Path $dir 'src') -Files @{ 'a/b/one.txt' = '1'; 'a/b/c/two.txt' = '2'; 'loose/x.obj' = 'x'; 'loose/y.obj' = 'y' }
            $out = Join-Path $dir 'out'
            Copy-StagedTestSources -SourceRoot (Join-Path $dir 'src') -Destination $out -Directories 'a\b' -Files 'loose/x.obj'
            Assert-TestPathState -Root $out -Present 'a/b/one.txt', 'a/b/c/two.txt', 'loose/x.obj' -Absent 'loose/y.obj', 'b'
            Copy-StagedTestSources -Destination $out
            Assert-Throws { Copy-StagedTestSources -Destination $out -Files 'loose/y.obj' } -MessagePattern '^Copy-StagedTestSources needs -SourceRoot to copy from$'
        }
    }
}
