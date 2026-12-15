#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
    Frees wslc session storage: previews by default, removes and trims with -Apply. Non-admin.
.PARAMETER LogDir
    Where the scheduled task keeps last-run.json and history.log.
#>
[CmdletBinding()]
param([switch]$Apply, [string]$LogDir)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

try {
    $modules = Join-Path (Split-Path $PSScriptRoot -Parent) 'modules'
    Import-Module (Join-Path $modules 'WindowsWslc.Common.psm1') -Force
    Import-Module (Join-Path $modules 'WindowsWslc.Maintenance.psm1') -Force
    $exe = Resolve-WslcExe
    if (-not $exe) { throw 'wslc.exe not found; run windows\scripts\host\Install-Wslc.ps1 first.' }
    $report = Invoke-WslcMaintenancePass -Exe $exe -Apply:$Apply
    $json = $report | ConvertTo-Json -Depth 6
    if ($LogDir) { Write-WslcMaintenanceLog -LogDir $LogDir -Json $json -Summary (Get-WslcMaintenanceSummary -Report $report) }
    $json
    exit ([int]($report.failed -gt 0))
} catch {
    if ($LogDir -and (Get-Command Write-WslcMaintenanceLog -ErrorAction Ignore)) {
        Write-WslcMaintenanceLog -LogDir $LogDir -Json ($_ | Out-String) -Summary "$([DateTimeOffset]::Now.ToString('o')) error: $($_.Exception.Message)"
    }
    Write-Error ($_ | Out-String)
    exit 1
}
