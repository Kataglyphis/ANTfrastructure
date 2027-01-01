#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Lints a consumer's PowerShell with the pinned analyzer and measures its complexity; both run before either fails the step.

[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Path,
    [Parameter(Mandatory)][string]$Root,
    # Fail when complexity exceeds the shared limits.
    [switch]$Strict,
    # Fail on PSScriptAnalyzer findings too; a parse failure always fails.
    [switch]$FailOnAnalyzer
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
foreach ($module in 'WindowsCi.ModuleBootstrap', 'WindowsScripts.Shared') {
    Import-Module (Join-Path $PSScriptRoot "modules/$module.psm1") -ErrorAction Stop
}

$pin = Get-ANTfrastructurePin -Name PSSCRIPTANALYZER_VERSION -VersionsEnvPath (Join-Path $PSScriptRoot '../../linux/scripts/01-core/versions.env')
$null = Install-PinnedPowerShellModule -Name PSScriptAnalyzer -Version $pin

$failures = @()
$lintArgs = @('-NoProfile', '-File', (Join-Path $PSScriptRoot 'Invoke-Lint.ps1'), '-Path', $Path)
if ($FailOnAnalyzer) { $lintArgs += '-FailOnAnalyzer' }
pwsh @lintArgs
if ($LASTEXITCODE -ne 0) { $failures += "PowerShell lint failed with exit $LASTEXITCODE" }

$reports = Join-Path $Root 'logs/code-quality/complexity'
$null = New-Item -ItemType Directory -Force $reports
try {
    & (Join-Path $PSScriptRoot 'Invoke-CodeComplexity.ps1') -Path $Path -Root $Root -Strict:$Strict -JsonPath (Join-Path $reports 'windows-consumer.json')
} catch {
    $failures += "PowerShell complexity failed: $($_.Exception.Message)"
}
if ($failures) { throw ($failures -join "`n") }
