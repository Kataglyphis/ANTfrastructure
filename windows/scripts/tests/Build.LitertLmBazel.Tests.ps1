#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Hub #181: the LiteRT layer exported bazel's output base, checkout and JDK, 25 to 44 min per rebuild.

Describe 'Build-LitertLmBazel: bazel''s trees leave the layer (hub #181)' {
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\modules\WindowsBazel.Common.psm1' -FunctionName 'Get-TreeGb', 'Remove-BazelBuildTree')
    $script:LlmBazelText = [IO.File]::ReadAllText((Join-Path (Get-RepoRoot) 'windows\scripts\build\Build-LitertLmBazel.ps1'))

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

    It 'runs after the install and its contract check, outside the checkout it deletes' {
        Assert-Match '(?s)throw \("LiteRT-LM install does not satisfy.*\} finally \{.*Pop-Location\s*\r?\n\}\s*\r?\n#[^\n]*\r?\nRemove-BazelBuildTree ' $script:LlmBazelText 'after the finally that leaves C:\llm'
        Assert-Match "Remove-BazelBuildTree -Path @\('C:\\bzl', 'C:\\bzl-user', 'C:\\llm', 'C:\\bzl-tools', 'C:\\bzl-openvino-absent', 'C:\\bazel-build\.log'\) ``\r?\n\s+-ServerRoot @\('C:\\bzl-user', 'C:\\bzl-tools\\jdk'\)" $script:LlmBazelText 'every tree it wrote, and both roots a bazel server can run from'
        Assert-Match "\`$bazelArgs = @\('--output_user_root=C:\\bzl-user', `"--output_base=\`$outputBase`"\)" $script:LlmBazelText 'the user root is one of those trees'
    }

    It 'streams bazel to the stage log, its progress at most once per 30 s, and the whole of it to the log file' {
        . (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\modules\WindowsBazel.Common.psm1' -FunctionName 'Invoke-BazelLogged')
        Assert-Match 'Invoke-BazelLogged -Bazel C:\\bzl-tools\\bazel\.exe -Argument .* -LogPath C:\\bazel-build\.log' $script:LlmBazelText 'the driver streams through it'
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

Describe 'Build-LitertLmBazel: bazel, the JDK and git-lfs are pinned and checked (hub #185, CON92)' {
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\modules\WindowsBazel.Common.psm1' -FunctionName 'Get-PinnedTool', 'Get-BazelPin')
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\build\Build-LitertLmBazel.ps1' -FunctionName 'Get-LitertLmToolPin')
    # The download is a copy from -Uri, so a case controls the bytes that arrive.
    function Get-UrlWithRetry { param($Uri, $OutFile) Copy-Item -LiteralPath $Uri -Destination $OutFile -Force }
    $pins = ConvertFrom-VersionsEnv -Path (Join-Path (Get-RepoRoot) 'linux\scripts\01-core\versions.env')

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

    It 'builds the three release URLs from the versions.env pins, and every pin key is set' {
        $env = @{}
        foreach ($k in 'LITERT_LM_BAZEL_WINDOWS_VERSION', 'TEMURIN_JDK_WINDOWS_VERSION', 'GIT_LFS_WINDOWS_VERSION') { $env[$k] = $pins[$k] }
        $tools = Invoke-WithEnv $env { Get-LitertLmToolPin }
        Assert-Equal 3 $tools.Count 'bazel, JDK, git-lfs'
        Assert-Match '^https://github\.com/bazelbuild/bazel/releases/download/(\d+\.\d+\.\d+)/bazel-\1-windows-x86_64\.exe$' $tools[0].Uri 'bazel itself at its release tag, never bazelisk'
        Assert-Match '^https://github\.com/adoptium/temurin21-binaries/releases/download/jdk-21\.[\d.]+%2B\d+/OpenJDK21U-jdk_x64_windows_hotspot_21\.[\d.]+_\d+\.zip$' $tools[1].Uri 'the Temurin release asset'
        Assert-Match '^https://github\.com/git-lfs/git-lfs/releases/download/v[\d.]+/git-lfs-windows-amd64-v[\d.]+\.zip$' $tools[2].Uri 'git-lfs'
        foreach ($t in $tools) { Assert-Match '^[0-9a-f]{64}$' $pins[$t.PinKey] $t.PinKey }
        Invoke-WithEnv @{ LITERT_LM_BAZEL_WINDOWS_VERSION = $null } { Assert-Throws { Get-LitertLmToolPin } -MessagePattern 'LITERT_LM_BAZEL_WINDOWS_VERSION is unset' }
    }

    It 'has no floating fetch left: no releases/latest, no Adoptium latest API, no scoop install' {
        $text = [IO.File]::ReadAllText((Join-Path (Get-RepoRoot) 'windows\scripts\build\Build-LitertLmBazel.ps1'))
        foreach ($floating in 'releases/latest', 'api.adoptium.net', 'scoop install', 'bazelisk') { Assert-False ($text.Contains($floating)) $floating }
    }
}

Describe 'Build-LitertLmBazel: genrules get a python3 (LiteRT''s BUILD runs a bare python3)' {
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\build\Build-LitertLmBazel.ps1' -FunctionName 'Write-BazelPython3Shim')

    It 'writes an extensionless sh shim that execs the stage CPython, with LF endings (mutation)' {
        Invoke-InTestDir { param($d)
            $python = Join-Path $d 'cpython\PCbuild\amd64\python.exe'
            $null = New-Item -ItemType Directory -Force -Path (Split-Path $python)
            [IO.File]::WriteAllText($python, '')
            $shim = Write-BazelPython3Shim -ToolDir $d -Python $python
            Assert-Equal 'python3' (Split-Path $shim -Leaf) 'the name bash resolves'
            $posix = $python -replace '\\', '/'
            Assert-Equal "#!/bin/sh`nexec `"$posix`" `"`$@`"`n" ([IO.File]::ReadAllText($shim)) 'shebang, exec of the CPython, forwarded args, LF endings'
        }
    }

    It 'refuses to write the shim when the CPython is missing' {
        Invoke-InTestDir { param($d)
            Assert-Throws { Write-BazelPython3Shim -ToolDir $d -Python (Join-Path $d 'absent\python.exe') } -MessagePattern 'is missing'
        }
    }

    It 'writes the shim before bazel starts' {
        $text = [IO.File]::ReadAllText((Join-Path (Get-RepoRoot) 'windows\scripts\build\Build-LitertLmBazel.ps1'))
        Assert-Match '(?s)Write-BazelPython3Shim -ToolDir ''C:\\bzl-tools'' -Python "\$py\\python\.exe".*Invoke-BazelLogged -Bazel C:\\bzl-tools\\bazel\.exe' $text 'the shim precedes the bazel call'
    }
}
