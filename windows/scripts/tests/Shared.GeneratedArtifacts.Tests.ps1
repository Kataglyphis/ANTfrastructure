#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# The consumers' suite run as they run it: a child pwsh, Pester 3.4.0 (run-pester-suite's pin) and 5+, GITHUB_WORKSPACE.

Import-Module (Join-Path $PSScriptRoot 'WindowsHarness.TextFixtures.psm1') -DisableNameChecking

Import-Module (Join-Path $PSScriptRoot 'WindowsHarness.GitFixtures.psm1') -DisableNameChecking

Import-Module (Join-Path $PSScriptRoot 'WindowsHarness.SharedSuite.psm1') -DisableNameChecking

$script:ArtifactsSuite = Join-Path (Get-RepoRoot) 'shared\windows\tests\Repo.GeneratedArtifacts.Tests.ps1'

# A committed repo with -Files and, unless -NoPatternFile, scripts\windows\generated-artifacts.txt holding -Patterns.
function script:New-ArtifactsRepo([string]$Dir, [string[]]$Files, [string[]]$Patterns = @(), [switch]$NoPatternFile) {
    $null = New-TestGitRepository -Path $Dir -InitialBranch '' -UserName 'Artifacts Test' -UserEmail 'test@example.invalid'
    if (-not $NoPatternFile) { $Files += 'scripts/windows/generated-artifacts.txt' }
    $tree = @{}
    foreach ($f in $Files) {
        $lines = @(if ($f -like '*generated-artifacts.txt') { $Patterns } else { 'x' })
        $tree[$f] = ConvertTo-TestFileText -Line $lines
    }
    Add-TestGitCommit -Path $Dir -Files $tree
}

function script:Invoke-ArtifactsSuite([string]$Dir, [string]$Version, [hashtable]$Data = @{}) {
    return Invoke-SharedSuite -Suite $script:ArtifactsSuite -Dir $Dir -Version $Version -Data $Data
}

# A pattern file the suite cannot grade must fail it, naming why.
function script:Assert-ArtifactsSuiteFails([string]$Dir, [string]$Version, [string]$Message) {
    $r = Invoke-ArtifactsSuite $Dir $Version
    Assert-Match '/[12]$' $r.Result "the suite must fail on /$Message/, got $($r.Result)"
    Assert-Match $Message $r.Text
}

$script:PesterVersions = @(Get-SharedSuitePesterVersion)

Describe 'shared Repo.GeneratedArtifacts.Tests.ps1' {

    It 'runs under Pester 3.4.0, which run-pester-suite pins, and under Pester 5+' {
        Assert-True ($script:PesterVersions.Count -ge 1) 'no Pester 3.4.0 or 5+ to run the suite with'
        Write-Host "    Pester versions: $($script:PesterVersions -join ', ')"
    }

    foreach ($version in $script:PesterVersions) {
        It "passes a clean repo and names a tracked artifact (Pester $version)" {
            Invoke-InTestDir { param($d)
                $patterns = @('# generated output', 'logs/   # run logs', '**/__pycache__/*')
                New-ArtifactsRepo (Join-Path $d 'repo') -Files @('src/a.py') -Patterns $patterns
                $r = Invoke-ArtifactsSuite $d $version
                Assert-Equal '2/0' $r.Result $r.Text
                New-ArtifactsRepo (Join-Path $d 'repo') -Files @('src/__pycache__/a.pyc', 'logs/run.log') -Patterns $patterns
                $r = Invoke-ArtifactsSuite $d $version
                Assert-Equal '2/1' $r.Result $r.Text
                Assert-Match '2 tracked file\(s\) in .* are generated output' $r.Text
            }
        }

        It "fails a pattern file git refuses, that matches nothing or is missing, and takes -Pattern instead (Pester $version)" {
            Invoke-InTestDir { param($d)
                New-ArtifactsRepo (Join-Path $d 'repo') -Files @('src/__pycache__/a.pyc') -Patterns @('src/', '../outside')
                Assert-ArtifactsSuiteFails $d $version 'git ls-files -- src/ \.\./outside in .* exited 128'
                New-ArtifactsRepo (Join-Path $d 'repo') -Files @('src/__pycache__/a.pyc') -Patterns @('**/__pycache__/')
                Assert-ArtifactsSuiteFails $d $version "matches no file: \*\*/__pycache__/\. Write '\*\*/__pycache__/\*'"
                $r = Invoke-ArtifactsSuite $d $version -Data @{ Pattern = 'src/' }
                Assert-Equal '2/1' $r.Result $r.Text
                Remove-Item -LiteralPath (Join-Path $d 'repo\scripts') -Recurse -Force
                Assert-ArtifactsSuiteFails $d $version 'no -Pattern and no pattern file'
            }
        }
    }
}
