#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Tells the SSD again which blocks are free, which Windows' own weekly task misses under builds: see docs/wsl-disk-repair.md

[CmdletBinding(DefaultParameterSetName = 'Report')]
param(
    # Registers the SYSTEM task once, from an elevated shell; -Apply then needs no elevation.
    [Parameter(ParameterSetName = 'Install', Mandatory)][switch]$Install,
    [Parameter(ParameterSetName = 'Install')][string]$ReaderSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value,
    # Runs the task and waits for it; not beside a build, whose writes it slows down.
    [Parameter(ParameterSetName = 'Apply', Mandatory)][switch]$Apply,
    [Parameter(ParameterSetName = 'Apply')][ValidateRange(1, 720)][int]$BudgetMinutes = 120
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
'WindowsStevedoreDelegation.Task', 'WindowsWslTask.Common' | ForEach-Object { Import-Module (Join-Path $PSScriptRoot "../modules/$_.psm1") }

$script:TaskName = 'RetrimSystemDrive'

function Get-RetrimArgument {
    param([string]$Drive = $env:SystemDrive)
    return "$Drive /L /U /V"
}

function Get-RetrimTask {
    $task = Get-WslHostTask -Name $script:TaskName
    if ($task.Definition.Actions.Item(1).Arguments -cne (Get-RetrimArgument)) { throw 'The installed task runs another command: run -Install again.' }
    return $task
}

function Get-RetrimReport {
    param($Task)
    if ($Task.LastRunTime.Year -lt 2000) { return 'The re-TRIM has never run.' }
    $result = if ($Task.LastTaskResult -eq 0) { 'succeeded' } else { 'failed with 0x{0:X8}' -f $Task.LastTaskResult }
    return "The last re-TRIM, $($Task.LastRunTime.ToString('yyyy-MM-dd HH:mm')), $result."
}

function Invoke-Retrim {
    param($Task, [datetime]$Deadline, [scriptblock]$Active = { Test-DelegatedMaintenanceTaskActive $Task }, [scriptblock]$Sleep = { Start-Sleep -Seconds 5 })
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $null = $Task.Run($null)
    & $Sleep
    while (& $Active) {
        if ((Get-Date) -ge $Deadline) { $Task.Stop(0); throw 'The time budget is used up: the re-TRIM was stopped.' }
        & $Sleep
    }
    if ($Task.LastTaskResult -ne 0) { throw (Get-RetrimReport -Task $Task) }
    Write-Host ('The SSD knows its free blocks again, after {0:N0} s.' -f $clock.Elapsed.TotalSeconds)
}

switch ($PSCmdlet.ParameterSetName) {
    'Install' { Install-DefragExeTask -Name $script:TaskName -Arguments (Get-RetrimArgument) -ReaderSid $ReaderSid }
    'Apply' { Invoke-Retrim -Task (Get-RetrimTask) -Deadline (Get-Date).AddMinutes($BudgetMinutes) }
    default { Write-Host (Get-RetrimReport -Task (Get-RetrimTask)) }
}
