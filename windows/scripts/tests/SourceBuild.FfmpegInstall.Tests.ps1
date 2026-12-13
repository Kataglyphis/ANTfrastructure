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
