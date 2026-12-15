#requires -Version 7.0
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT
# NOT covered: starting the real delegated inspect task, which only an installed host has.

$script:LabelScript = Join-Path (Get-RepoRoot) 'windows\scripts\host\Get-BkImageLabel.ps1'

Describe 'Get-BkImageLabel: a graded build''s stamp from the delegated inspect case' {
    It 'reads each tag''s created stamp verbatim, reports a missing tag, and ends with the done marker' {
        Invoke-InTestDir { param($dir)
            $case = Join-Path $dir 'case'
            $null = New-Item -ItemType Directory -Path $case
            Set-Content -LiteralPath (Join-Path $case 'before-image-details-0.stdout.log') -Value (
                '[{"RepoTags":["local/kataglyphis:bk-winamd64"],"Config":{"Labels":{"org.opencontainers.image.created":"2026-12-14T00:02:50Z"}}}]')
            Set-Content -LiteralPath (Join-Path $case 'before-image-details-1.stdout.log') -Value (
                '[{"RepoTags":["local/kataglyphis:bk-windows-media"],"Config":{"Labels":{}}}]')
            $out = Join-Path $dir 'labels.txt'
            & pwsh -NoProfile -File $script:LabelScript -Tag 'bk-winamd64,bk-gone' -CaseDir $case -OutFile $out *> $null
            Assert-Equal 1 $LASTEXITCODE 'a missing tag fails the run'
            $lines = @(Get-Content -LiteralPath $out)
            Assert-Equal 3 $lines.Count "lines: $($lines -join ' | ')"
            Assert-Equal '{"tag":"bk-winamd64","created":"2026-12-14T00:02:50Z"}' $lines[0] 'the stamp a -PushOnly child repeats, unparsed'
            Assert-Match '"tag":"bk-gone","error":"0 image' $lines[1] 'a missing tag is reported, not guessed'
            Assert-Equal '=== DONE exit 1 ===' $lines[2] 'done marker'
        }
    }
}
