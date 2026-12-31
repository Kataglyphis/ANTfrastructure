#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Proves what Invoke-ConsumerLint.ps1 installs, passes on and fails for; the analyzer and the complexity gate are stubs.

function New-ConsumerLintFixture {
    param([Parameter(Mandatory)][string]$Dir, [string]$Find = '', [string]$Replace = '')
    $scripts = Join-Path $Dir 'hub/windows/scripts'
    foreach ($folder in @((Join-Path $scripts 'modules'), (Join-Path $Dir 'hub/linux/scripts/01-core'), (Join-Path $Dir 'caller'))) {
        $null = New-Item -ItemType Directory -Force $folder
    }
    $source = [IO.File]::ReadAllText((Join-Path (Get-RepoRoot) 'windows/scripts/Invoke-ConsumerLint.ps1'))
    if ($Find) {
        Assert-True ($source.Contains($Find)) 'the mutation has a real subject'
        $source = $source.Replace($Find, $Replace)
    }
    Set-Content -LiteralPath (Join-Path $scripts 'Invoke-ConsumerLint.ps1') $source
    Set-Content -LiteralPath (Join-Path $Dir 'hub/linux/scripts/01-core/versions.env') 'PSSCRIPTANALYZER_VERSION="1.25.0"'
    Set-Content -LiteralPath (Join-Path $scripts 'modules/WindowsCi.ModuleBootstrap.psm1') `
        'function Install-PinnedPowerShellModule { param($Name, $Version) Write-Host "install $Name $Version" }'
    Copy-Item -LiteralPath (Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsScripts.Shared.psm1') (Join-Path $scripts 'modules')
    Set-Content -LiteralPath (Join-Path $scripts 'Invoke-Lint.ps1') `
        'param([string]$Path, [switch]$FailOnAnalyzer) "lint $Path analyzer=$FailOnAnalyzer"; exit [int]$env:STUB_LINT_RC'
    Set-Content -LiteralPath (Join-Path $scripts 'Invoke-CodeComplexity.ps1') @'
param([string]$Path, [string]$Root, [switch]$Strict, [string]$JsonPath)
"complexity $Path strict=$Strict"
Set-Content -LiteralPath $JsonPath '{}'
if ($env:STUB_COMPLEXITY) { throw $env:STUB_COMPLEXITY }
'@
    return Join-Path $scripts 'Invoke-ConsumerLint.ps1'
}

function Invoke-ConsumerLintFixture {
    param([Parameter(Mandatory)][string]$Script, [Parameter(Mandatory)][string]$Dir, [string[]]$Flags = @(), [int]$LintRc = 0, [string]$Complexity = '')
    $env:STUB_LINT_RC = "$LintRc"
    $env:STUB_COMPLEXITY = $Complexity
    try {
        $text = pwsh -NoProfile -File $Script -Path scripts -Root (Join-Path $Dir 'caller') @Flags 2>&1 | Out-String
        return [pscustomobject]@{ Rc = $LASTEXITCODE; Text = $text }
    } finally {
        $env:STUB_LINT_RC = $null
        $env:STUB_COMPLEXITY = $null
    }
}

function Assert-ConsumerLintRun {
    param([Parameter(Mandatory)][string]$Dir, [Parameter(Mandatory)][int]$Rc, [Parameter(Mandatory)][string[]]$Line, [hashtable]$Run = @{})
    $got = Invoke-ConsumerLintFixture -Script (New-ConsumerLintFixture -Dir $Dir) -Dir $Dir @Run
    Assert-Equal $Rc $got.Rc $got.Text
    foreach ($text in $Line) { Assert-True ($got.Text.Contains($text)) "$text in $($got.Text)" }
}

Describe 'Invoke-ConsumerLint' {
    It 'installs the pinned analyzer, passes both switches on and writes the report' {
        Invoke-InTestDir { param($d)
            Assert-ConsumerLintRun -Dir $d -Rc 0 -Run @{ Flags = '-Strict', '-FailOnAnalyzer' } `
                -Line 'install PSScriptAnalyzer 1.25.0', 'lint scripts analyzer=True', 'complexity scripts strict=True'
            Assert-True (Test-Path -LiteralPath (Join-Path $d 'caller/logs/code-quality/complexity/windows-consumer.json')) 'the lane uploads this file'
            Assert-ConsumerLintRun -Dir $d -Rc 0 -Line 'analyzer=False', 'strict=False'
        }
    }

    It 'measures complexity after a red lint, and one run names both failures' {
        Invoke-InTestDir { param($d)
            Assert-ConsumerLintRun -Dir $d -Rc 1 -Run @{ LintRc = 3; Complexity = 'Too-Deep is over the limit' } `
                -Line 'complexity scripts', 'failed with exit 3', 'Too-Deep is over the limit'
            Assert-ConsumerLintRun -Dir $d -Rc 1 -Run @{ LintRc = 3 } -Line 'failed with exit 3'
            Assert-ConsumerLintRun -Dir $d -Rc 1 -Run @{ Complexity = 'x is over' } -Line 'x is over'
        }
    }

    It 'goes red when the lint verdict is dropped' {
        Invoke-InTestDir { param($d)
            $mutant = New-ConsumerLintFixture -Dir $d -Find 'if ($LASTEXITCODE -ne 0)' -Replace 'if ($false)'
            Assert-Equal 0 (Invoke-ConsumerLintFixture -Script $mutant -Dir $d -LintRc 3).Rc 'the case above is what notices'
        }
    }
}
