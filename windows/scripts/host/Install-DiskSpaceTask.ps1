#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
    Installs this user's daily disk-space task: temp and finished agent work, never images or caches. Non-admin and idempotent.
.PARAMETER At
    The daily start time; the task also runs 30 minutes after logon and catches up a missed start.
.PARAMETER FamilyFolder
    The folders that hold the checkouts; found without it.
#>
[CmdletBinding()]
param([switch]$ReportOnly, [switch]$Unregister, [string]$At = '05:00', [string[]]$FamilyFolder = @())
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$moduleRoot = Join-Path (Split-Path $PSScriptRoot -Parent) 'modules'
foreach ($name in 'WindowsHostMaintenance.Common', 'WindowsHostMaintenance.AgentWork', 'WindowsHostMaintenance.DiskTask') { Import-Module (Join-Path $moduleRoot "$name.psm1") -Force }
$taskName = Get-DiskSpaceTaskName
if ($Unregister) { Write-HostMaintenanceMessage (Unregister-HostDailyTask -Name $taskName -ReportOnly:$ReportOnly); return }

$payloadRoot = Get-DiskSpaceTaskRoot
$families = @(Get-FamilyFolder -Given $FamilyFolder -StartPath $PSScriptRoot)
$argument = Get-DiskSpaceTaskArgument -PayloadRoot $payloadRoot -FamilyFolder $families
if ($ReportOnly) {
    Write-HostMaintenanceMessage "would copy $((Get-DiskSpaceTaskPayload).Count) files to $payloadRoot and register $taskName daily at ${At}: pwsh $argument"
    return
}
$null = Copy-HostTaskPayload -PayloadRoot $payloadRoot -Payload (Get-DiskSpaceTaskPayload)
Register-HostDailyTask -Name $taskName -Argument $argument -At $At -Description 'Removes temp and finished agent work; see docs/automatic-reclaim.md.'
Write-HostMaintenanceMessage "$taskName runs daily at $At and 30 minutes after logon, on $($families -join ', '); log in $payloadRoot\logs" 'Green'
