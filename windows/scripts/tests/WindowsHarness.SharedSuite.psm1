#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

# A shared/windows/tests suite run as a consumer runs it: a child pwsh under one Pester version, the repo in GITHUB_WORKSPACE.

Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'TestHarness.psm1') -DisableNameChecking -ErrorAction Stop

# Pester 3.4.0, which run-pester-suite pins, and the newest 5+; whichever of the two is installed.
function Get-SharedSuitePesterVersion {
    return @(@(Get-Module -ListAvailable -Name Pester | Where-Object { $_.Version -eq [version]'3.4.0' -or $_.Version -ge [version]'5.0' } |
                Sort-Object Version -Unique | ForEach-Object { "$($_.Version)" }) | Select-Object -First 1 -Last 1 | Sort-Object -Unique)
}

# Result is "<total>/<failed>" and Text the failure messages, a suite that fails to load among them; GITHUB_WORKSPACE is <Dir>\repo unless -Environment names it.
function Invoke-SharedSuite {
    param(
        [Parameter(Mandatory)][string]$Suite,
        [Parameter(Mandatory)][string]$Dir,
        [Parameter(Mandatory)][string]$Version,
        [hashtable]$Data = @{},
        [hashtable]$Environment = @{}
    )
    $runner = Join-Path $Dir 'run-suite.ps1'
    Set-Content -LiteralPath $runner -Value @(
        'param($Suite, $Version, $DataJson)'
        '$data = @{}; ($DataJson | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $data[$_.Name] = $_.Value }'
        'Import-Module Pester -RequiredVersion $Version -DisableNameChecking 3>$null'
        'if ($Version -like "3.*") { $r = Invoke-Pester -Script @{ Path = $Suite; Parameters = $data } -PassThru -Quiet; $msg = @($r.TestResult | Where-Object { -not $_.Passed } | ForEach-Object FailureMessage) }'
        'else { $c = New-PesterConfiguration; $c.Run.Container = New-PesterContainer -Path $Suite -Data $data; $c.Run.PassThru = $true; $c.Output.Verbosity = "None"; $r = Invoke-Pester -Configuration $c; $msg = @(@($r.Failed) + @($r.FailedBlocks) + @($r.FailedContainers) | ForEach-Object { $_.ErrorRecord.Exception.Message }) }'
        '"RESULT $($r.TotalCount)/$($r.FailedCount)"; $msg | ForEach-Object { "FAIL $_" }'
    )
    $vars = @{ GITHUB_WORKSPACE = (Join-Path $Dir 'repo') }
    foreach ($name in $Environment.Keys) { $vars[$name] = $Environment[$name] }
    $out = Invoke-WithEnv $vars {
        @(& pwsh -NoProfile -File $runner -Suite $Suite -Version $Version -DataJson ($Data | ConvertTo-Json -Compress) 2>&1 | ForEach-Object { "$_" })
    }
    return [pscustomobject]@{
        Result = "$(@($out | Where-Object { $_ -like 'RESULT *' }) | Select-Object -Last 1)".Replace('RESULT ', '')
        Text   = (@($out | Where-Object { $_ -like 'FAIL *' }) -join "`n")
    }
}

Export-ModuleMember -Function Get-SharedSuitePesterVersion, Invoke-SharedSuite
