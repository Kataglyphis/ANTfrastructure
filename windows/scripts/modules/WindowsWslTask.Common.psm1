#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# The SYSTEM tasks for WSL's host side: installed once from an elevated shell, started later without one.

Set-StrictMode -Version Latest
foreach ($name in 'WindowsHostElevation.Common', 'WindowsStevedoreDelegation.Security', 'WindowsStevedoreDelegation.Task') { Import-Module (Join-Path $PSScriptRoot "$name.psm1") }

$script:TaskFolder = '\ANTfrastructureWslDisk'

function New-WslHostTask {
    <# .SYNOPSIS An enabled, visible SYSTEM task whose command the caller fills in. #>
    param($Service = (Connect-DelegatedMaintenanceScheduler))
    $definition = New-DelegatedMaintenanceTask $Service ([Environment]::SystemDirectory)
    $definition.Settings.Enabled = $true
    $definition.Settings.Hidden = $false
    return $definition
}

function Register-WslHostTask {
    <# .SYNOPSIS Registers the task so that ReaderSid may start it. #>
    param([string]$Name, $Definition, [string]$ReaderSid, $Service = (Connect-DelegatedMaintenanceScheduler))
    $sddl = Get-DelegatedMaintenanceSddl $ReaderSid -Task
    $folder = Get-DelegatedMaintenanceFolder $Service $script:TaskFolder
    if ($null -eq $folder) { $folder = $Service.GetFolder('\').CreateFolder($script:TaskFolder.TrimStart('\'), $sddl) }
    return (Register-DelegatedMaintenanceTask $folder $Name $Definition $sddl -Flags 6)
}

function Get-WslHostTask {
    <# .SYNOPSIS The installed task, or an error that says how to install it. #>
    param([string]$Name, $Service = (Connect-DelegatedMaintenanceScheduler))
    $folder = Get-DelegatedMaintenanceFolder $Service $script:TaskFolder
    $task = if ($null -ne $folder) { @($folder.GetTasks(0)) | Where-Object { $_.Name -ceq $Name } | Select-Object -First 1 }
    if ($null -eq $task) { throw "The task $Name is missing: run this script once with -Install from an elevated PowerShell 7." }
    return $task
}

Export-ModuleMember -Function New-WslHostTask, Register-WslHostTask, Get-WslHostTask
