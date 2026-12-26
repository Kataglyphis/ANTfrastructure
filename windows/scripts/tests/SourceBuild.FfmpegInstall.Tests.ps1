#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# A failed make install must stop the stage; not covered: a real FFmpeg install, or make's own parse error.

$script:FfmpegDriverText = [IO.File]::ReadAllText((Join-Path (Get-RepoRoot) 'windows/scripts/build/Build-FfmpegFromSource.ps1'))

Describe 'ffmpeg make install: a failure stops the stage' {
    It 'runs make install without -Optional and dry-runs the recipe when it fails (mutation)' {
        Assert-False ($script:FfmpegDriverText -match "-Optional -Label 'ffmpeg make install") 'make install is -Optional, so a failed install only warns and the stage ends on the next gate'
        Assert-Match "'ffmpeg make -n install'" $script:FfmpegDriverText 'the failure names the recipe the shell could not parse'
        Assert-Match 'make install V=1' $script:FfmpegDriverText 'quiet make builds one header line past the shell limit (mutation)'
    }
}

Describe 'ffmpeg version files: Git Bash writes them empty, so the build writes them' {
    It 'writes VERSION and lib*.version, and the build calls it (mutation)' {
        . (Get-ScriptFunctionDefinition -ScriptPath 'windows/scripts/build/Build-FfmpegFromSource.ps1' -FunctionName 'Set-FfmpegVersionFiles')
        function Switch-BuildPhase { }
        Invoke-InTestDir -Files @{
            'libavcodec/version_major.h' = "#define LIBAVCODEC_VERSION_MAJOR  63`n"
            'libavcodec/version.h'       = "#define LIBAVCODEC_VERSION_MINOR  2`n#define LIBAVCODEC_VERSION_MICRO 101`n"
        } -Body { param($dir)
            Set-FfmpegVersionFiles -FfmpegVersion 'n9.1' -srcDir $dir
            Assert-Equal '9.1' (Get-Content (Join-Path $dir VERSION) -Raw)
            $made = Get-Content (Join-Path $dir libavcodec/libavcodec.version) -Raw
            Assert-Equal "libavcodec_VERSION=63.2.101`nlibavcodec_VERSION_MAJOR=63`nlibavcodec_VERSION_MINOR=2`n" $made
            Set-Content (Join-Path $dir libavcodec/version.h) '#define LIBAVCODEC_VERSION_MINOR 2'
            Assert-Throws { Set-FfmpegVersionFiles -FfmpegVersion 'n9.1' -srcDir $dir } -MessagePattern 'libavcodec version macros not found'
        }
        Assert-Equal 1 @(Get-TestScriptCommands -ScriptPath 'windows/scripts/build/Build-FfmpegFromSource.ps1' -Name Set-FfmpegVersionFiles).Count 'the build no longer calls it'
    }
}
