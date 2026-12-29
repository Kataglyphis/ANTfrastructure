#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# The bazel helpers the ai-edge-litert wheel build runs on; a real bazel run is not covered.

Describe 'WindowsBazel.Common: bazel''s trees leave the layer (hub #181)' {
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\modules\WindowsBazel.Common.psm1' -FunctionName 'Get-TreeGb', 'Remove-BazelBuildTree')

    # An empty file at $Rel under $Root, its directories made on the way.
    function New-TreeFile([string]$Root, [string]$Rel) {
        $files = @{}
        $files[$Rel] = ''
        Write-TestFileTree -Root $Root -Files $files
        return Join-Path $Root $Rel
    }

    It 'removes each tree and file it names, and a junction inside one never takes its target along (mutation)' {
        Invoke-InTestDir { param($d)
            # A JDK-like tree outside the output base, which bazel links into external\ as a junction.
            $keep = New-TreeFile $d 'outside\keep.txt'
            $null = New-TreeFile $d 'bzl\execroot\a\out.obj'
            $null = New-Item -ItemType Junction -Path (Join-Path $d 'bzl\external_local_jdk') -Target (Split-Path $keep)
            $log = New-TreeFile $d 'bazel-build.log'
            # An empty dir, like the OpenVINO stub: Get-TreeGb on it threw under StrictMode until probe LM2.
            $empty = (New-Item -ItemType Directory -Force -Path (Join-Path $d 'empty')).FullName
            Assert-Equal 0 (Get-TreeGb -Path $empty) 'an empty tree measures 0 GB'
            Remove-BazelBuildTree -Path @((Join-Path $d 'bzl'), $log, $empty, (Join-Path $d 'absent')) -ServerRoot (Join-Path $d 'no-jdk')
            Assert-False (Test-Path -LiteralPath $empty) 'the empty dir is gone'
            Assert-False (Test-Path -LiteralPath (Join-Path $d 'bzl')) 'the output base is gone'
            Assert-False (Test-Path -LiteralPath $log) 'the log is gone'
            Assert-True (Test-Path -LiteralPath $keep) 'the junction''s target survives'
            Assert-Equal 0 $global:LASTEXITCODE 'no exit code leaks into the chain'
        }
    }

    It 'streams bazel to the stage log, its progress at most once per 30 s, and the whole of it to the log file' {
        . (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\modules\WindowsBazel.Common.psm1' -FunctionName 'Invoke-BazelLogged')
        Invoke-InTestDir { param($d)
            $fake = New-TestBatchTool -Directory $d -Name 'bazel.cmd' -Line @(
                'echo [1 / 9] one', 'echo [2 / 9] two', 'echo INFO: done'
            ) -ExitCode 3
            $log = Join-Path $d 'build.log'
            $shown = @(& { $script:BazelExit = Invoke-BazelLogged -Bazel $fake -Argument @('build') -LogPath $log } 6>&1 | ForEach-Object { "$_" })
            Assert-Equal 3 $script:BazelExit 'bazel''s exit code comes back'
            Assert-Equal 3 @(Get-Content -LiteralPath $log).Count 'every line in the log file'
            Assert-Equal '[1 / 9] one|INFO: done' ($shown -join '|') 'the second progress line within 30 s stays out of the stage log'
        }
    }
}

Describe 'Get-PinnedTool: a build tool is pinned and checked (hub #185, CON92)' {
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\modules\WindowsBazel.Common.psm1' -FunctionName 'Get-PinnedTool', 'Get-BazelPin')
    # The download is a copy from -Uri, so a case controls the bytes that arrive.
    function Get-UrlWithRetry { param($Uri, $OutFile) Copy-Item -LiteralPath $Uri -Destination $OutFile -Force }

    It 'fetches once, hits the cache while the bytes match, re-fetches a corrupt entry and refuses wrong bytes or no pin (mutation)' {
        Invoke-InTestDir { param($d)
            Set-Content -LiteralPath "$d\good.bin" -Value 'tool' -NoNewline
            Set-Content -LiteralPath "$d\bad.bin" -Value 'evil' -NoNewline
            $sha = (Get-FileHash -LiteralPath "$d\good.bin" -Algorithm SHA256).Hash
            Invoke-WithEnv @{ WBT_TOOL_SHA256 = $sha } {
                Get-PinnedTool -Uri "$d\good.bin" -Path "$d\cache.bin" -PinKey WBT_TOOL_SHA256 6>$null
                Assert-Equal 'tool' (Get-Content -LiteralPath "$d\cache.bin" -Raw) 'fetched'
                Get-PinnedTool -Uri "$d\absent.bin" -Path "$d\cache.bin" -PinKey WBT_TOOL_SHA256 6>$null
                Set-Content -LiteralPath "$d\cache.bin" -Value 'rot' -NoNewline
                Get-PinnedTool -Uri "$d\good.bin" -Path "$d\cache.bin" -PinKey WBT_TOOL_SHA256 6>$null
                Assert-Equal 'tool' (Get-Content -LiteralPath "$d\cache.bin" -Raw) 'a corrupt cache entry is fetched again'
                Assert-Throws { Get-PinnedTool -Uri "$d\bad.bin" -Path "$d\other.bin" -PinKey WBT_TOOL_SHA256 6>$null } -MessagePattern 'pins'
                Assert-False (Test-Path -LiteralPath "$d\other.bin") 'wrong bytes do not stay in the cache'
            }
            Invoke-WithEnv @{ WBT_TOOL_SHA256 = $null } {
                Assert-Throws { Get-PinnedTool -Uri "$d\good.bin" -Path "$d\x.bin" -PinKey WBT_TOOL_SHA256 } -MessagePattern 'refusing an unpinned x\.bin'
            }
        }
    }
}
