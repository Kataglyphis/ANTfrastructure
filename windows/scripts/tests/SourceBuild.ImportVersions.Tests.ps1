# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

#requires -Version 7.0

# Import-Versions.ps1 over a stand-in environment: it writes Machine scope, which no test may touch.
Import-Module (Join-Path $PSScriptRoot 'TestHarness.psm1') -Force

# The real script text; only [Environment] becomes a class over the AppDomain's TestVersionScopes.
function New-ImportVersionsFixture {
    param([Parameter(Mandatory)][string]$Dir)
    $modules = New-Item -ItemType Directory -Path (Join-Path $Dir 'modules')
    Copy-Item (Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsScripts.Shared.psm1') $modules
    $fake = @(
        'class TestVersionEnvironment {'
        '    static [string] GetEnvironmentVariable([string]$n, [string]$s) { return [AppDomain]::CurrentDomain.GetData(''TestVersionScopes'')[$s][$n] }'
        '    static [void] SetEnvironmentVariable([string]$n, [string]$v, [string]$s) { [AppDomain]::CurrentDomain.GetData(''TestVersionScopes'')[$s][$n] = $v }'
        '}'
    ) -join "`n"
    $text = [IO.File]::ReadAllText((Join-Path (Get-RepoRoot) 'windows/scripts/build/Import-Versions.ps1'))
    $script = Join-Path $Dir 'Import-Versions.ps1'
    [IO.File]::WriteAllText($script, "$fake`n$($text.Replace('[Environment]::', '[TestVersionEnvironment]::'))")
    return $script
}

# Loads the file as often as a chain has stages, and returns the process scope.
function Invoke-ImportVersionsLoad {
    param([hashtable]$File, [hashtable]$Machine, [hashtable]$Process, [int]$Times)
    Invoke-InTestDir {
        param($dir)
        $script = New-ImportVersionsFixture -Dir $dir
        [IO.File]::WriteAllLines((Join-Path $dir 'versions.env'), @($File.Keys | ForEach-Object { "$_=$($File[$_])" }))
        [AppDomain]::CurrentDomain.SetData('TestVersionScopes', @{ Machine = $Machine; Process = $Process })
        $tempDir = $env:TEMP_DIR
        try {
            $env:TEMP_DIR = $dir
            1..$Times | ForEach-Object { & $script 6>$null }
            return $Process
        } finally {
            $env:TEMP_DIR = $tempDir
            [AppDomain]::CurrentDomain.SetData('TestVersionScopes', $null)
        }
    }
}
Describe 'Import-Versions: a build-arg against the baked file' {
    It 'keeps the build-arg on the second load, and lets a newer file replace a value that is only baked' {
        foreach ($case in @{ File = '0.20.1'; Process = '0.21.0' }, @{ File = '0.21.0'; Process = '0.20.1' }) {
            $seen = Invoke-ImportVersionsLoad -Times 2 -File @{ LM = $case.File } -Machine @{ LM = '0.20.1' } -Process @{ LM = $case.Process }
            Assert-Equal '0.21.0' $seen.LM "file $($case.File), process $($case.Process)"
        }
    }
}
