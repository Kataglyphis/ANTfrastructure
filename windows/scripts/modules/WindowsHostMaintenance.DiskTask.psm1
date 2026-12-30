#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis. SPDX-License-Identifier: MIT
# The daily, unelevated reclaim task and what a host still lacks for it; see docs/automatic-reclaim.md § On a new host.
Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'WindowsScripts.Shared.psm1')
Import-Module (Join-Path $PSScriptRoot 'WindowsHostMaintenance.Common.psm1')

function Get-DiskSpaceTaskName {
    <# .SYNOPSIS The scheduled task that removes this user's finished agent work. #>
    'ANTfrastructure-DiskSpace'
}

function Get-DiskSpaceTaskPayload {
    <# .SYNOPSIS The repo files the task runs from its own copy, as repo-relative paths. #>
    @(
        'windows\scripts\host\Free-BuildDiskSpace.ps1'
        'windows\scripts\host\Clear-DiskSpace.ps1'
        'windows\scripts\modules\WindowsScripts.Shared.psm1'
        'windows\scripts\modules\WindowsHostElevation.Common.psm1'
        'windows\scripts\modules\WindowsHostMaintenance.Common.psm1'
        'windows\scripts\modules\WindowsHostMaintenance.TreeDelete.psm1'
        'windows\scripts\modules\WindowsHostMaintenance.AgentWork.psm1'
        'windows\scripts\modules\WindowsHostMaintenance.DiskTask.psm1'
        'windows\scripts\modules\WindowsWslc.Common.psm1'
    )
}

function Get-DiskSpaceTaskRoot {
    <# .SYNOPSIS Where the task's copy and its log live. #>
    [IO.Path]::Combine([Environment]::GetFolderPath('LocalApplicationData'), 'ANTfrastructure\disk-space')
}

function Get-DiskSpaceTaskArgument {
    <# .SYNOPSIS The pwsh arguments the task runs its copy with; the family folders are given, since the copy lies in no checkout. #>
    param([Parameter(Mandatory)][string]$PayloadRoot, [AllowEmptyCollection()][string[]]$FamilyFolder = @())
    $script = [IO.Path]::Combine($PayloadRoot, 'host\Free-BuildDiskSpace.ps1')
    $family = if ($FamilyFolder.Count) { " -FamilyFolder `"$($FamilyFolder -join ';')`"" }
    "-NoProfile -NonInteractive -WindowStyle Hidden -File `"$script`" -Apply -FilesOnly$family -LogDir `"$([IO.Path]::Combine($PayloadRoot, 'logs'))`""
}

function Copy-HostTaskPayload {
    <# .SYNOPSIS Copies repo files under PayloadRoot, so a branch switch in the checkout cannot break the task. #>
    param([string]$RepoRoot = (Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent), [Parameter(Mandatory)][string]$PayloadRoot, [Parameter(Mandatory)][string[]]$Payload)
    foreach ($rel in $Payload) {
        $dest = Join-Path $PayloadRoot ($rel -replace '^windows\\scripts\\', '')
        $null = [IO.Directory]::CreateDirectory((Split-Path $dest -Parent))
        Copy-Item -LiteralPath (Join-Path $RepoRoot $rel) -Destination $dest -Force
        $dest
    }
}

function Test-HostTaskPayload {
    <# .SYNOPSIS True when every file of a task's copy is the one in this checkout. #>
    param([Parameter(Mandatory)][string]$RepoRoot, [Parameter(Mandatory)][string]$PayloadRoot, [Parameter(Mandatory)][string[]]$Payload)
    foreach ($rel in $Payload) {
        $copy = Join-Path $PayloadRoot ($rel -replace '^windows\\scripts\\', '')
        if (-not (Test-Path -LiteralPath $copy)) { return $false }
        if ((Get-FileHash -LiteralPath $copy).Hash -ne (Get-FileHash -LiteralPath (Join-Path $RepoRoot $rel)).Hash) { return $false }
    }
    return $true
}

function Register-HostDailyTask {
    <# .SYNOPSIS A user task that runs pwsh daily and 30 minutes after logon, unelevated, and catches up a missed start. #>
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$Argument, [Parameter(Mandatory)][string]$At, [Parameter(Mandatory)][string]$Description)
    $pwsh = (Get-Command pwsh.exe -CommandType Application | Select-Object -First 1).Source
    $logon = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
    $logon.Delay = 'PT30M'
    Register-HostUserTask -Name $Name -Action (New-ScheduledTaskAction -Execute $pwsh -Argument $Argument) `
        -Trigger @((New-ScheduledTaskTrigger -Daily -At $At), $logon) -TimeLimit (New-TimeSpan -Hours 2) -Description $Description
}

function Unregister-HostDailyTask {
    <# .SYNOPSIS Takes a user task off, or says that it would; its copy stays. #>
    param([Parameter(Mandatory)][string]$Name, [switch]$ReportOnly)
    if (-not (Get-ScheduledTask -TaskName $Name -ErrorAction Ignore)) { return "$Name is not registered" }
    if ($ReportOnly) { return "would unregister $Name" }
    Unregister-ScheduledTask -TaskName $Name -Confirm:$false
    "unregistered $Name; its copy stays"
}

function Get-ReclaimPermissionState {
    <# .SYNOPSIS 'granted', 'older' or 'missing' in Claude Code's user settings, '' on a host without Claude Code. The settings are never printed. #>
    $folder = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $env:USERPROFILE '.claude' }
    if (-not (Test-Path -LiteralPath $folder -PathType Container)) { return '' }
    $contract = Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot '../../../shared/contracts/reclaim-permission.json') | ConvertFrom-Json
    # A hashtable, because an object refuses names that differ only in case, such as Path and PATH in env.
    $allow = try { @((Get-Content -Raw -LiteralPath (Join-Path $folder 'settings.json') -ErrorAction Stop | ConvertFrom-Json -AsHashtable).autoMode.allow) } catch { @() }
    if (@($allow | Where-Object { $_ -cin $contract.replaces }).Count) { return 'older' }
    if ($contract.text -cin $allow) { 'granted' } else { 'missing' }
}

function Get-HostReclaimState {
    <# .SYNOPSIS What this host has of the daily reclaim, for Get-HostReclaimGap. #>
    param([Parameter(Mandatory)][string]$RepoRoot)
    $name = Get-DiskSpaceTaskName
    $task = Get-ScheduledTask -TaskName $name -ErrorAction Ignore
    Import-Module (Join-Path $PSScriptRoot 'WindowsStevedoreDelegation.Security.psm1')
    $delegated = Get-DelegatedMaintenanceLayout
    [pscustomobject]@{
        Task       = [bool]$task
        LastResult = if ($task) { (Get-ScheduledTaskInfo -TaskName $name).LastTaskResult } else { 0 }
        Current    = Test-HostTaskPayload -RepoRoot $RepoRoot -PayloadRoot (Get-DiskSpaceTaskRoot) -Payload (Get-DiskSpaceTaskPayload)
        Stevedore  = Test-Path -LiteralPath $delegated.Tools
        Delegated  = Test-Path -LiteralPath $delegated.Root
        Permission = Get-ReclaimPermissionState
    }
}

function Get-HostReclaimGap {
    <# .SYNOPSIS One object per missing part: what is missing, and the command or text that adds it. #>
    param([Parameter(Mandatory)]$State)
    $install = 'pwsh -File windows\scripts\host\Install-DiskSpaceTask.ps1  (non-admin)'
    if (-not $State.Task) { [pscustomobject]@{ Missing = 'no daily disk-space task: finished agent work stays until a session cleans up'; Fix = $install } }
    elseif (-not $State.Current) { [pscustomobject]@{ Missing = 'the daily disk-space task runs an older copy of the reclaim'; Fix = $install } }
    # 0x41301 is a run in progress, 0x41303 a task that has not run yet.
    if ($State.Task -and $State.LastResult -notin 0, 0x41301, 0x41303) {
        [pscustomobject]@{ Missing = "the last daily disk-space run ended with $($State.LastResult)"; Fix = "read $(Join-Path (Get-DiskSpaceTaskRoot) 'logs\last-run.log')" }
    }
    if ($State.Stevedore -and -not $State.Delegated) {
        [pscustomobject]@{ Missing = 'no delegated Stevedore tasks: container images and cache only grow'; Fix = 'pwsh -File windows\scripts\host\Install-StevedoreMaintenance.ps1  (admin)' }
    }
    if ($State.Permission -in 'missing', 'older') {
        $held = if ($State.Permission -eq 'older') { 'an older' } else { 'no' }
        [pscustomobject]@{ Missing = "agents have $held permission to free disk space here"; Fix = 'the owner runs  pwsh -File windows\scripts\host\Grant-ReclaimPermission.ps1' }
    }
}

Export-ModuleMember -Function Get-DiskSpaceTaskName, Get-DiskSpaceTaskPayload, Get-DiskSpaceTaskRoot, Get-DiskSpaceTaskArgument, Copy-HostTaskPayload,
    Test-HostTaskPayload, Register-HostDailyTask, Unregister-HostDailyTask, Get-ReclaimPermissionState, Get-HostReclaimState, Get-HostReclaimGap
