#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
    Installs this user's daily wslc storage task and marks the session disk sparse. Non-admin and idempotent.
.PARAMETER At
    The daily start time; the task also runs 30 minutes after logon and catches up a missed start.
#>
[CmdletBinding()]
param(
    [switch]$ReportOnly,
    [switch]$Unregister,
    [string]$At = '04:30',
    [string]$PayloadRoot = (Join-Path $env:LOCALAPPDATA 'ANTfrastructure\wslc-maintenance')
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$moduleRoot = Join-Path (Split-Path $PSScriptRoot -Parent) 'modules'
Import-Module (Join-Path $moduleRoot 'WindowsScripts.Shared.psm1') -Force
Import-Module (Join-Path $moduleRoot 'WindowsWslc.Common.psm1') -Force
Import-Module (Join-Path $moduleRoot 'WindowsWslc.Maintenance.psm1') -Force
Import-Module (Join-Path $moduleRoot 'WindowsHostMaintenance.DiskTask.psm1') -Force
$taskName = Get-WslcMaintenanceTaskName

function Write-Step {
    param([string]$Text, [string]$Color = 'Gray')
    Write-Host $Text -ForegroundColor $Color
}

function Install-MaintenanceTask {
    $exe = Resolve-WslcExe
    if (-not $exe) { throw 'wslc.exe not found; run windows\scripts\host\Install-Wslc.ps1 first.' }
    if ($ReportOnly) {
        Write-Step "payload    : would copy $((Get-WslcMaintenancePayload).Count) files to $PayloadRoot"
        Write-Step "task       : would register $taskName daily at $At and 30 minutes after logon, as $env:USERNAME"
        return
    }
    $null = Copy-HostTaskPayload -PayloadRoot $PayloadRoot -Payload (Get-WslcMaintenancePayload)
    Write-Step "payload    : copied to $PayloadRoot" 'Green'
    $null = & $exe list --format json
    $disk = Get-WslcSessionDisk | Where-Object own | Select-Object -First 1
    if (-not $disk) { throw "No wslc session disk for $env:USERNAME; wslc list ran, so check the session's storagePath." }
    Write-Step "disk       : $(Enable-WslcSparseDisk -Exe $exe -Disk $disk)" 'Green'
    Register-HostDailyTask -Name $taskName -Argument (Get-WslcMaintenanceTaskArgument -PayloadRoot $PayloadRoot) -At $At `
        -Description 'Frees wslc session storage; see docs/linux-containers-on-windows.md.'
    Write-Step "task       : $taskName runs daily at $At and 30 minutes after logon; logs in $PayloadRoot\logs" 'Green'
}

Write-Step ('install-wslc-maintenance {0}' -f $(if ($ReportOnly) { 'REPORT ONLY' } else { 'APPLY' })) 'Cyan'
if ($Unregister) { Write-Step "task       : $(Unregister-HostDailyTask -Name $taskName -ReportOnly:$ReportOnly)" 'Green' } else { Install-MaintenanceTask }
Write-Step 'Preview a pass with:  pwsh -File windows\scripts\host\Invoke-WslcMaintenance.ps1' 'Cyan'
