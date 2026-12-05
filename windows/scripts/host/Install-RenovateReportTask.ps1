#requires -Version 7.0
<#
.SYNOPSIS
Registers the report-only Renovate fleet run, every third day, as a task that starts it in WSL.
#>
param(
    [Parameter(Mandatory)][ValidatePattern('^/[\w./-]+$')][string]$HubPath,
    [ValidatePattern('^[\w.-]+$')][string]$Distro = '',
    [ValidatePattern('^\d{2}:\d{2}$')][string]$At = '06:00',
    [switch]$Remove
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$taskName = 'ANTfrastructure Renovate report'
if ($Remove) {
    Unregister-ScheduledTask -TaskName $taskName -Confirm:$false
    Write-Host "== removed $taskName" -ForegroundColor Green
    return
}

$inner = "bash $HubPath/linux/scripts/renovate-scheduled-report.sh"
$prefix = if ($Distro) { "-d $Distro " } else { '' }
$action = New-ScheduledTaskAction -Execute 'wsl.exe' -Argument "${prefix}-- bash -lc `"$inner`""
$when = [datetime]::Today + [timespan]::Parse($At)
$trigger = New-ScheduledTaskTrigger -Daily -DaysInterval 3 -At $when
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -MultipleInstances IgnoreNew `
    -ExecutionTimeLimit (New-TimeSpan -Hours 8) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
$principal = New-ScheduledTaskPrincipal `
    -UserId ([Security.Principal.WindowsIdentity]::GetCurrent().Name) `
    -LogonType Interactive -RunLevel Limited
Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Settings $settings `
    -Principal $principal -Force | Out-Null
Write-Host "== registered $taskName" -ForegroundColor Green
Get-ScheduledTaskInfo -TaskName $taskName | Select-Object NextRunTime, LastTaskResult
