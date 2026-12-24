#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Reports and defragments a WSL distro's ext4.vhdx: see docs/wsl-disk-repair.md

[CmdletBinding(DefaultParameterSetName = 'Report')]
param(
    # Registers the SYSTEM task once, from an elevated shell; -Apply then needs no elevation.
    [Parameter(ParameterSetName = 'Install', Mandatory)][switch]$Install,
    # Stops WSL, runs the installed task and reports the pieces before and after.
    [Parameter(ParameterSetName = 'Apply', Mandatory)][switch]$Apply,
    # The default distro's vhdx; an elevated shell of another account must be told.
    [string]$VhdxPath = '',
    [Parameter(ParameterSetName = 'Install')][string]$ReaderSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value,
    [Parameter(ParameterSetName = 'Apply')][ValidateRange(1, 1440)][int]$TimeoutMinutes = 480
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$moduleRoot = Join-Path (Split-Path $PSScriptRoot -Parent) 'modules'
foreach ($name in 'WindowsHostElevation.Common', 'WindowsStevedoreDelegation.Security') { Import-Module (Join-Path $moduleRoot "$name.psm1") }

$script:TaskFolder = '\ANTfrastructureWslDisk'
$script:TaskName = 'DefragWslDisk'
# NTFS refused writes to a file of about 1.27 million pieces; half of that leaves room for one more build.
$script:PieceLimit = 600000

function Get-WslDefaultVhdx {
    $root = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss'
    $id = (Get-ItemProperty -Path $root).DefaultDistribution
    return (Join-Path ((Get-ItemProperty -Path "$root\$id").BasePath -replace '^\\\\\?\\', '') 'ext4.vhdx')
}

function Assert-VhdxPath {
    param([string]$Path)
    # The path becomes part of a SYSTEM task's command line.
    if ($Path -notmatch '^[A-Za-z]:\\[^"<>|*?/]+\.vhdx$' -or $Path -match '\\\.\.?\\') { throw "Not a plain local .vhdx path: $Path" }
}

function Get-DefragArgument {
    param([string]$Path)
    return ('{0} /D /H /U /V /File "{1}"' -f $Path.Substring(0, 2), $Path)
}

function Get-VhdxPieceCount {
    param([string]$Path)
    $lines = @(& fsutil.exe file queryextents $Path 2>&1)
    if ($LASTEXITCODE -ne 0) { throw "fsutil cannot read the pieces of ${Path}: $($lines -join ' ')" }
    return @($lines -match 'VCN').Count
}

function Get-VhdxVerdict {
    param([int]$Pieces, [int]$Limit)
    if ($Pieces -ge $Limit) { return 'repair' }
    return 'ok'
}

function Show-VhdxPieces {
    param([string]$Label, [string]$Path)
    $pieces = Get-VhdxPieceCount -Path $Path
    Write-Host ("[{0}] {1:N0} pieces, {2:N1} GB on disk, verdict {3}" -f $Label, $pieces, ((Get-FileAllocatedBytes -Path $Path) / 1GB),
        (Get-VhdxVerdict -Pieces $pieces -Limit $script:PieceLimit))
    return $pieces
}

function Test-WslBusy {
    param([scriptblock]$Running = { wsl.exe --list --running --quiet 2>$null }, [scriptblock]$Probe = {
            wsl.exe --exec pgrep -f 'build-cross-|build-runtime-|reclaim-build-space|prune-safe|buildctl build|nerdctl (build|run|pull|push|save|load)' })
    if (-not (((& $Running) -join '') -replace "`0", '').Trim()) { return $false }
    $null = & $Probe
    # pgrep: 1 is no match; any other answer counts as busy.
    return $LASTEXITCODE -ne 1
}

function Install-DefragTask {
    param([string]$Path, [string]$ReaderSid)
    Assert-HostAdministrator -Message 'Run -Install once from an elevated PowerShell 7.'
    $service = Connect-DelegatedMaintenanceScheduler
    $sddl = Get-DelegatedMaintenanceSddl $ReaderSid -Task
    $folder = Get-DelegatedMaintenanceFolder $service $script:TaskFolder
    if ($null -eq $folder) { $folder = $service.GetFolder('\').CreateFolder($script:TaskFolder.TrimStart('\'), $sddl) }
    $definition = $service.NewTask(0)
    $definition.Principal.UserId = 'SYSTEM'
    $definition.Principal.LogonType = 5
    $definition.Principal.RunLevel = 1
    $definition.Settings.MultipleInstances = 2
    $definition.Settings.ExecutionTimeLimit = 'PT24H'
    $definition.Settings.DisallowStartIfOnBatteries = $false
    $action = $definition.Actions.Create(0)
    $action.Path = Join-Path ([Environment]::SystemDirectory) 'defrag.exe'
    $action.Arguments = Get-DefragArgument -Path $Path
    $task = $folder.RegisterTaskDefinition($script:TaskName, $definition, 6, 'SYSTEM', $null, 5, $sddl)
    $task.SetSecurityDescriptor($sddl, 16)
    Write-Host "Installed $($task.Path): $($action.Path) $($action.Arguments)"
}

function Get-DefragTask {
    param([string]$Path)
    $folder = Get-DelegatedMaintenanceFolder (Connect-DelegatedMaintenanceScheduler) $script:TaskFolder
    if ($null -eq $folder) { throw 'The defrag task is missing: run this script once with -Install from an elevated PowerShell 7.' }
    $task = $folder.GetTask($script:TaskName)
    if ($task.Definition.Actions.Item(1).Arguments -cne (Get-DefragArgument -Path $Path)) { throw 'The installed task names another disk: run -Install again.' }
    return $task
}

function Wait-DefragTask {
    param($Task, [datetime]$Deadline, [int]$PollSeconds = 5)
    while (Test-DelegatedMaintenanceTaskActive $Task) {
        if ((Get-Date) -ge $Deadline) { throw 'The defrag still runs after the timeout; keep WSL closed and look again later.' }
        Start-Sleep -Seconds $PollSeconds
    }
    if ($Task.LastTaskResult -ne 0) { throw ('defrag failed with 0x{0:X8}; its entry is in the Application event log.' -f $Task.LastTaskResult) }
}

function Invoke-WslDiskRepair {
    param([string]$Path, [int]$TimeoutMinutes)
    $task = Get-DefragTask -Path $Path
    if (Test-WslBusy) { throw 'A build or an image transfer runs in WSL, or its state is unknown. Nothing was stopped.' }
    $before = Show-VhdxPieces -Label 'before' -Path $Path
    & wsl.exe --shutdown
    if ($LASTEXITCODE -ne 0) { throw 'wsl --shutdown failed.' }
    $null = $task.Run($null)
    Start-Sleep -Seconds 3
    Wait-DefragTask -Task $task -Deadline (Get-Date).AddMinutes($TimeoutMinutes)
    $after = Show-VhdxPieces -Label 'after' -Path $Path
    if ((Get-VhdxVerdict -Pieces $after -Limit $script:PieceLimit) -ne 'ok') { throw "Still $after pieces after the defrag (before: $before)." }
}

if (-not $VhdxPath) { $VhdxPath = Get-WslDefaultVhdx }
Assert-VhdxPath -Path $VhdxPath
if (-not (Test-Path -LiteralPath $VhdxPath)) { throw "Not found: $VhdxPath" }
switch ($PSCmdlet.ParameterSetName) {
    'Install' { Install-DefragTask -Path $VhdxPath -ReaderSid $ReaderSid }
    'Apply' { Invoke-WslDiskRepair -Path $VhdxPath -TimeoutMinutes $TimeoutMinutes }
    default { $null = Show-VhdxPieces -Label 'now' -Path $VhdxPath }
}
