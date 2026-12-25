#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Restarts the Windows service WSLService when it hangs, without a restart of Windows: see docs/wsl-disk-repair.md

[CmdletBinding(DefaultParameterSetName = 'Report')]
param(
    # Registers the SYSTEM task once, from an elevated shell; -Apply then needs no elevation.
    [Parameter(ParameterSetName = 'Install', Mandatory)][switch]$Install,
    [Parameter(ParameterSetName = 'Install')][string]$ReaderSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value,
    # Restarts the service, but only when it leaves every look unanswered.
    [Parameter(ParameterSetName = 'Apply', Mandatory)][switch]$Apply
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$moduleRoot = Join-Path (Split-Path $PSScriptRoot -Parent) 'modules'
foreach ($name in 'WindowsHostElevation.Common', 'WindowsWslTask.Common') { Import-Module (Join-Path $moduleRoot "$name.psm1") }

$script:TaskName = 'RestartWslService'

function Get-RestartAction {
    # A hung service ignores a stop request, so its process is ended; the filter can match no other service.
    param([string]$System = [Environment]::SystemDirectory)
    return @(
        @{ Path = (Join-Path $System 'taskkill.exe'); Arguments = '/F /FI "SERVICES eq WSLService"' }
        @{ Path = (Join-Path $System 'sc.exe'); Arguments = 'start WSLService' }
    )
}

function Set-RestartAction {
    param($Definition)
    $wanted = @(Get-RestartAction)
    for ($i = 0; $i -lt $wanted.Count; $i++) {
        $action = if ($i -lt $Definition.Actions.Count) { $Definition.Actions.Item($i + 1) } else { $Definition.Actions.Create(0) }
        $action.Path = $wanted[$i].Path
        $action.Arguments = $wanted[$i].Arguments
        $action.WorkingDirectory = [Environment]::SystemDirectory
    }
}

function Assert-RestartTask {
    param($Definition)
    $wanted = @(Get-RestartAction)
    $same = $Definition.Actions.Count -eq $wanted.Count
    for ($i = 0; $same -and $i -lt $wanted.Count; $i++) {
        $action = $Definition.Actions.Item($i + 1)
        $same = $action.Path -ceq $wanted[$i].Path -and $action.Arguments -ceq $wanted[$i].Arguments
    }
    if (-not $same) { throw 'The installed task runs another command: run -Install again.' }
}

function Install-RestartTask {
    param([string]$ReaderSid)
    Assert-HostAdministrator -Message 'Run -Install once from an elevated PowerShell 7.'
    $definition = New-WslHostTask
    Set-RestartAction -Definition $definition
    Write-Host "Installed $((Register-WslHostTask -Name $script:TaskName -Definition $definition -ReaderSid $ReaderSid).Path)"
}

function Get-RestartTask {
    $task = Get-WslHostTask -Name $script:TaskName
    Assert-RestartTask -Definition $task.Definition
    return $task
}

function Test-WslServiceAnswer {
    # A hung service blocks every wsl.exe call for good, so the call gets a time limit and is ended.
    param([int]$Seconds = 20, [string]$Command = 'wsl.exe', [string[]]$ArgumentList = @('--list', '--quiet'))
    $start = [Diagnostics.ProcessStartInfo]::new($Command)
    foreach ($argument in $ArgumentList) { $start.ArgumentList.Add($argument) }
    $start.CreateNoWindow = $true
    $process = [Diagnostics.Process]::Start($start)
    try {
        if ($process.WaitForExit($Seconds * 1000)) { return $true }
        $process.Kill($true)
        return $false
    }
    finally { $process.Dispose() }
}

function Test-WslServiceHung {
    # A loaded host answers late, so one silent look is not a hang.
    param([scriptblock]$Answer = { Test-WslServiceAnswer }, [int]$Looks = 3)
    for ($i = 0; $i -lt $Looks; $i++) { if (& $Answer) { return $false } }
    return $true
}

function Restart-HungWslService {
    param([scriptblock]$Hung = { Test-WslServiceHung }, [scriptblock]$Settle = { Start-Sleep -Seconds 8 })
    $task = Get-RestartTask
    if (-not (& $Hung)) { Write-Host 'WSL answers. Nothing was restarted.'; return }
    Write-Host 'WSLService hangs: restarting it. Every running distro ends with it.'
    $null = $task.Run($null)
    & $Settle
    if (& $Hung) { throw 'WSLService still does not answer after its restart.' }
    Write-Host 'WSL answers again. Check the disks before the next build: docs/wsl-disk-repair.md'
}

switch ($PSCmdlet.ParameterSetName) {
    'Install' { Install-RestartTask -ReaderSid $ReaderSid }
    'Apply' { Restart-HungWslService }
    default { Write-Host $(if (Test-WslServiceHung) { 'WSLService hangs: run -Apply.' } else { 'WSL answers.' }) }
}
