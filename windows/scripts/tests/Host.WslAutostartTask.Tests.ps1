#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

# NOT covered: a real Task Scheduler registration, a real logon or WSL keeping the distro up.

$script:autostartScript = 'windows/scripts/host/Install-WslAutostartTask.ps1'
$script:idleOff = "[wsl2]`nmemory=64GB`n[general]`ninstanceIdleTimeout=-1`n"

Describe 'Install-WslAutostartTask reads the idle timeout from [general] only' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:autostartScript -FunctionName 'Test-WslIdleTimeoutDisabled')

    It 'accepts -1 under [general], with spaces and a trailing comment' {
        Assert-True (Test-WslIdleTimeoutDisabled -ConfigText $script:idleOff)
        Assert-True (Test-WslIdleTimeoutDisabled -ConfigText "[ General ]`r`ninstanceIdleTimeout = -1 # keep it up`r`n")
    }

    It 'refuses a missing key, a positive timeout and the key under another section' {
        Assert-False (Test-WslIdleTimeoutDisabled -ConfigText '')
        Assert-False (Test-WslIdleTimeoutDisabled -ConfigText "[general]`ninstanceIdleTimeout=60000`n")
        Assert-False (Test-WslIdleTimeoutDisabled -ConfigText "[wsl2]`ninstanceIdleTimeout=-1`n")
    }
}

Describe 'Install-WslAutostartTask registers one logon task, or explains why not' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:autostartScript -FunctionName @(
            'Get-WslAutostartArgument', 'Test-WslIdleTimeoutDisabled', 'Get-WslAutostartBlocker',
            'New-WslAutostartTaskSpec', 'Invoke-WslAutostartTask'))
    $calls = [System.Collections.Generic.List[object]]::new()
    $existing = [System.Collections.Generic.List[object]]::new()
    function New-ScheduledTaskAction {
        param($Execute, $Argument)
        return [pscustomobject]@{ Execute = $Execute; Argument = $Argument }
    }
    function New-ScheduledTaskTrigger {
        param([switch]$AtLogOn, $User)
        return [pscustomobject]@{ AtLogOn = [bool]$AtLogOn; User = $User }
    }
    function New-ScheduledTaskSettingsSet {
        param($MultipleInstances, $ExecutionTimeLimit, [switch]$AllowStartIfOnBatteries, [switch]$DontStopIfGoingOnBatteries)
        return [pscustomobject]@{ MultipleInstances = $MultipleInstances; Limit = $ExecutionTimeLimit }
    }
    function New-ScheduledTaskPrincipal {
        param($UserId, $LogonType, $RunLevel)
        return [pscustomobject]@{ UserId = $UserId; LogonType = $LogonType; RunLevel = $RunLevel }
    }
    function Get-ScheduledTask {
        param($TaskName, $ErrorAction)
        if ($existing.Count) { return $existing[0] }
    }
    function Register-ScheduledTask {
        param($TaskName, $Action, $Trigger, $Settings, $Principal, [switch]$Force)
        $calls.Add([pscustomobject]@{ Verb = 'Register'; TaskName = $TaskName; Action = $Action; Trigger = $Trigger; Principal = $Principal; Settings = $Settings })
    }
    function Unregister-ScheduledTask {
        [CmdletBinding(SupportsShouldProcess)]
        param($TaskName)
        if ($PSCmdlet.ShouldProcess($TaskName)) { $calls.Add([pscustomobject]@{ Verb = 'Unregister'; TaskName = $TaskName }) }
    }
    $base = @{ Distro = 'Ubuntu-26.04'; TaskName = 'WSL autostart'; UserId = 'HOST\owner'; Registered = @('Ubuntu-26.04', 'docker-desktop') }

    It 'starts the distro at the owner''s logon, without elevation' {
        $calls.Clear()
        Invoke-WslAutostartTask @base -ConfigText $script:idleOff 3>$null 6>$null
        Assert-Equal 1 $calls.Count
        $task = $calls[0]
        Assert-Equal 'Register' $task.Verb
        Assert-Equal 'wsl.exe' $task.Action.Execute
        Assert-Equal '-d Ubuntu-26.04 --exec /bin/true' $task.Action.Argument
        Assert-True $task.Trigger.AtLogOn
        Assert-Equal 'HOST\owner' $task.Trigger.User
        Assert-Equal 'HOST\owner' $task.Principal.UserId
        Assert-Equal 'Interactive' $task.Principal.LogonType
        Assert-Equal 'Limited' $task.Principal.RunLevel
        Assert-Equal 'IgnoreNew' $task.Settings.MultipleInstances
    }

    It 'refuses an unknown distro and a distro WSL would stop when idle' {
        $calls.Clear()
        $arch = $base.Clone(); $arch.Distro = 'Arch'
        Assert-Throws { Invoke-WslAutostartTask @arch -ConfigText $script:idleOff 3>$null 6>$null } -MessagePattern "'Arch' is not registered"
        Assert-Throws { Invoke-WslAutostartTask @base -ConfigText "[general]`n" 3>$null 6>$null } -MessagePattern 'instanceIdleTimeout=-1'
        Assert-Equal 0 $calls.Count 'nothing registered after a refusal'
    }

    It 'only reports with -ReportOnly, blockers included' {
        $calls.Clear()
        Invoke-WslAutostartTask @base -ConfigText '' -ReportOnly 3>$null 6>$null
        Invoke-WslAutostartTask @base -ConfigText $script:idleOff -ReportOnly -Uninstall 3>$null 6>$null
        Assert-Equal 0 $calls.Count
    }

    It 'removes the task with -Uninstall, and only when it exists' {
        $calls.Clear()
        Invoke-WslAutostartTask @base -Uninstall 3>$null 6>$null
        Assert-Equal 0 $calls.Count 'no task, nothing to remove'
        $existing.Add([pscustomobject]@{ TaskName = 'WSL autostart' })
        Invoke-WslAutostartTask @base -Uninstall 3>$null 6>$null
        $existing.Clear()
        Assert-Equal 1 $calls.Count
        Assert-Equal 'Unregister' $calls[0].Verb
        Assert-Equal 'WSL autostart' $calls[0].TaskName
    }
}
