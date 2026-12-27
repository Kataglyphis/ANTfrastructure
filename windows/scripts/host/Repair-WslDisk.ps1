#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Reports and repairs the piece list NTFS keeps for a WSL distro's ext4.vhdx: see docs/wsl-disk-repair.md

[CmdletBinding(DefaultParameterSetName = 'Report')]
param(
    # Registers the SYSTEM task once, from an elevated shell; -Apply then needs no elevation.
    [Parameter(ParameterSetName = 'Install', Mandatory)][switch]$Install,
    # Compacts the piece list only: seconds, no elevation, no data moved.
    [Parameter(ParameterSetName = 'Compact', Mandatory)][switch]$Compact,
    # Compacts whenever the list fills up, beside a build, until WSL has been idle for a while.
    [Parameter(ParameterSetName = 'Watch', Mandatory)][switch]$Watch,
    # Returns at once and leaves the watch in a hidden window; its log goes to -LogDir.
    [Parameter(ParameterSetName = 'Watch')][switch]$Detach,
    [Parameter(ParameterSetName = 'Watch')][string]$LogDir = (Join-Path $env:USERPROFILE 'claude-logs'),
    # Clears stale offsets that stop Windows from attaching the disk; WSL must be stopped. The old table is saved first.
    [Parameter(ParameterSetName = 'Table', Mandatory)][switch]$FixTable,
    [Parameter(ParameterSetName = 'Table', Mandatory)][string]$BackupPath,
    # Compacts, stops WSL and defragments for at most -BudgetMinutes.
    [Parameter(ParameterSetName = 'Apply', Mandatory)][switch]$Apply,
    # Stops WSL and rewrites the most scattered regions of the disk; works while a compaction hangs, and needs no elevation.
    [Parameter(ParameterSetName = 'Rewrite', Mandatory)][switch]$Rewrite,
    [Parameter(ParameterSetName = 'Rewrite')][ValidateRange(1, 99)][int]$TargetPercent = 74,
    # The default distro's vhdx; an elevated shell of another account must be told.
    [string]$VhdxPath = '',
    [Parameter(ParameterSetName = 'Install')][string]$ReaderSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value,
    [Parameter(ParameterSetName = 'Apply')][Parameter(ParameterSetName = 'Rewrite')][ValidateRange(1, 1440)][int]$BudgetMinutes = 120
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$moduleRoot = Join-Path (Split-Path $PSScriptRoot -Parent) 'modules'
foreach ($name in 'WindowsHostElevation.Common', 'WindowsStevedoreDelegation.Security', 'WindowsStevedoreDelegation.Task', 'WindowsVhdxTable.Common', 'WindowsWslTask.Common', 'WindowsFileRewrite.Common') { Import-Module (Join-Path $moduleRoot "$name.psm1") }

$script:TaskName = 'DefragWslDisk'
# NTFS refuses writes once a file's attribute list needs more than this; the number of pieces has no fixed limit.
$script:ListLimit = 0x40000
$script:ListWarnPercent = 75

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

function Get-VhdxListPercent {
    param([string]$Path)
    $lines = @(& fsutil.exe file queryOptimizeMetadata $Path 2>&1)
    # The labels are translated; the list size is the first hex number in every language.
    if ($LASTEXITCODE -ne 0 -or ($lines -join "`n") -notmatch '\(0x([0-9a-f]+)\)') { throw "fsutil cannot read the piece list of ${Path}: $($lines -join ' ')" }
    return [int][math]::Ceiling(100 * [Convert]::ToInt64($matches[1], 16) / $script:ListLimit)
}

function Get-VhdxVerdict {
    param([int]$ListPercent)
    if ($ListPercent -ge $script:ListWarnPercent) { return 'repair' }
    return 'ok'
}

function Show-VhdxList {
    param([string]$Label, [string]$Path)
    $percent = Get-VhdxListPercent -Path $Path
    Write-Host ("{0:HH:mm} [{1}] list {2} % full, {3:N0} pieces, {4:N1} GB on disk, verdict {5}" -f (Get-Date), $Label, $percent,
        @(Get-FilePieceLine -Path $Path).Count, ((Get-FileAllocatedBytes -Path $Path) / 1GB), (Get-VhdxVerdict -ListPercent $percent))
}

function Compress-VhdxList {
    param([string]$Path)
    $lines = @(& fsutil.exe file optimizeMetadata $Path 2>&1)
    if ($LASTEXITCODE -eq 0) { return }
    # A compaction can hang inside Windows for hours, and defrag does not need it to end.
    if (($lines -join ' ') -match '^\D*809:') { Write-Host 'Windows still counts an older compaction as running; going on without a new one.'; return }
    throw "fsutil cannot compact the piece list of ${Path}: $($lines -join ' ')"
}

function Compress-FullVhdxList {
    param([string]$Path)
    if ((Get-VhdxVerdict -ListPercent (Get-VhdxListPercent -Path $Path)) -eq 'ok') { return $false }
    Compress-VhdxList -Path $Path
    return $true
}

function Watch-VhdxList {
    param([string]$Path, [scriptblock]$Busy = { Test-WslBusy }, [scriptblock]$Sleep = { Start-Sleep -Seconds 45 }, [int]$IdleLooks = 10)
    $idle = 0
    # A chain pauses between its stages, so one idle look does not end the watch.
    while ($idle -lt $IdleLooks) {
        if (Compress-FullVhdxList -Path $Path) { Show-VhdxList -Label 'compacted' -Path $Path }
        if (& $Busy) { $idle = 0 } else { $idle++ }
        & $Sleep
    }
}

function Invoke-SingleWatch {
    # Every chain start brings a watch along, and one per session is enough.
    param([scriptblock]$Watch, [string]$Name = 'Local\KataWslDiskWatch')
    $mutex = [Threading.Mutex]::new($false, $Name)
    try {
        # A killed watch leaves its mutex abandoned, which still hands it over.
        $mine = try { $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $true }
        if (-not $mine) { Write-Host 'Another watch already runs.'; return }
        try { & $Watch } finally { $mutex.ReleaseMutex() }
    } finally { $mutex.Dispose() }
}

function Start-DetachedWatch {
    # Nobody may end the watch from outside: a killed compaction can hang for hours, so it runs apart and ends by itself.
    param([string]$ScriptPath, [string]$Path, [string]$LogDir)
    $null = New-Item -ItemType Directory -Force -Path $LogDir
    $log = Join-Path $LogDir "wsl-disk-watch-$(Get-Date -Format 'yyyyMMdd-HHmmss').log"
    Start-Process -FilePath (Join-Path $PSHOME 'pwsh.exe') -WindowStyle Hidden -WorkingDirectory $LogDir -RedirectStandardOutput $log -RedirectStandardError "$log.err" -ArgumentList @(
        '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', "`"$ScriptPath`"", '-Watch', '-VhdxPath', "`"$Path`"")
    Write-Host "The watch over the piece list runs beside the build: $log"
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
    $definition = New-WslHostTask
    # -Apply ends the defrag at its time budget, which the maintenance worker's task forbids.
    $definition.Settings.AllowHardTerminate = $true
    $definition.Settings.ExecutionTimeLimit = 'PT24H'
    $action = $definition.Actions.Item(1)
    $action.Path = Join-Path ([Environment]::SystemDirectory) 'defrag.exe'
    $action.Arguments = Get-DefragArgument -Path $Path
    $task = Register-WslHostTask -Name $script:TaskName -Definition $definition -ReaderSid $ReaderSid
    Write-Host "Installed $($task.Path): $($action.Path) $($action.Arguments)"
}

function Get-DefragTask {
    param([string]$Path)
    $task = Get-WslHostTask -Name $script:TaskName
    if ($task.Definition.Actions.Item(1).Arguments -cne (Get-DefragArgument -Path $Path)) { throw 'The installed task names another disk: run -Install again.' }
    return $task
}

function Wait-DefragTask {
    param($Task, [string]$Path, [datetime]$Deadline, [scriptblock]$Sleep = { Start-Sleep -Seconds 20 })
    while (Test-DelegatedMaintenanceTaskActive $Task) {
        # Every move splits list records again, and a full list stops the defrag without an error.
        $null = Compress-FullVhdxList -Path $Path
        if ((Get-Date) -ge $Deadline) {
            $Task.Stop(0)
            Write-Host 'The time budget is used up: defrag stopped, every piece it joined stays joined.'
            return
        }
        & $Sleep
    }
    if ($Task.LastTaskResult -ne 0) { throw ('defrag failed with 0x{0:X8}; its entry is in the Application event log.' -f $Task.LastTaskResult) }
}

function Stop-IdleWsl {
    if (Test-WslBusy) { throw 'A build or an image transfer runs in WSL, or its state is unknown. Nothing was stopped.' }
    & wsl.exe --shutdown
    if ($LASTEXITCODE -ne 0) { throw 'wsl --shutdown failed.' }
}

function Invoke-WslDiskRepair {
    param([string]$Path, [int]$BudgetMinutes, [scriptblock]$Settle = { Start-Sleep -Seconds 3 })
    $task = Get-DefragTask -Path $Path
    Show-VhdxList -Label 'before' -Path $Path
    Stop-IdleWsl
    Compress-VhdxList -Path $Path
    if (-not (Test-DelegatedMaintenanceTaskActive $task)) {
        $null = $task.Run($null)
        & $Settle
    }
    Wait-DefragTask -Task $task -Path $Path -Deadline (Get-Date).AddMinutes($BudgetMinutes)
    Compress-VhdxList -Path $Path
    Show-VhdxList -Label 'after' -Path $Path
    if ((Get-VhdxVerdict -ListPercent (Get-VhdxListPercent -Path $Path)) -ne 'ok') { throw 'The piece list is still too full after the defrag.' }
}

function Move-ReleasedFile {
    # WSL lets go of the disk some seconds after its shutdown.
    param([string]$From, [string]$To, [int]$Tries = 20, [scriptblock]$Sleep = { Start-Sleep -Seconds 3 })
    for ($i = 1; ; $i++) {
        try { [IO.File]::Move($From, $To); return } catch [IO.IOException] {
            if ($i -ge $Tries) { throw "Another program still uses ${From}: $($_.Exception.Message)" }
        }
        & $Sleep
    }
}

function Invoke-WslDiskRewrite {
    # Under its other name the disk cannot be attached while a region is open, not even after a crash.
    param([string]$Path, [int]$TargetPercent, [int]$BudgetMinutes)
    $held = "$Path.rewriting"
    if (-not (Test-Path -LiteralPath $held)) {
        Stop-IdleWsl
        Move-ReleasedFile -From $Path -To $held
    }
    $enough = {
        $percent = Get-VhdxListPercent -Path $held
        Write-Host ('{0:HH:mm:ss} list {1} % full' -f (Get-Date), $percent)
        $percent -le $TargetPercent
    }
    try { Invoke-FileRewrite -Path $held -Enough $enough -Deadline (Get-Date).AddMinutes($BudgetMinutes) }
    finally {
        if (Test-FileRegionOpen -Path $held) { Write-Host "One region is still open, so WSL cannot start: run -Rewrite again, it goes on from $held.region." }
        else { Move-ReleasedFile -From $held -To $Path }
    }
    if ((Get-VhdxListPercent -Path $Path) -gt $TargetPercent) { throw "The piece list is still over $TargetPercent % full." }
}

if (-not $VhdxPath) { $VhdxPath = Get-WslDefaultVhdx }
Assert-VhdxPath -Path $VhdxPath
if (-not (Test-Path -LiteralPath $VhdxPath) -and -not (Test-Path -LiteralPath "$VhdxPath.rewriting")) { throw "Not found: $VhdxPath" }
if (-not $Rewrite -and (Test-Path -LiteralPath "$VhdxPath.rewriting")) { throw "A rewrite of this disk was cut short: run -Rewrite again, it goes on where it stopped." }
switch ($PSCmdlet.ParameterSetName) {
    'Install' { Install-DefragTask -Path $VhdxPath -ReaderSid $ReaderSid }
    'Apply' { Invoke-WslDiskRepair -Path $VhdxPath -BudgetMinutes $BudgetMinutes }
    'Rewrite' { Invoke-WslDiskRewrite -Path $VhdxPath -TargetPercent $TargetPercent -BudgetMinutes $BudgetMinutes }
    'Table' {
        if ((wsl.exe --list --running --quiet) -join '' -replace "`0", '') { throw 'WSL runs: stop it first, nothing was changed.' }
        Write-Host "Cleared $(@(Repair-VhdxBlockTable -Path $VhdxPath -BackupPath $BackupPath).Count) stale entries."
    }
    'Watch' {
        if ($Detach) { Start-DetachedWatch -ScriptPath $PSCommandPath -Path $VhdxPath -LogDir $LogDir; break }
        Invoke-SingleWatch -Watch { Watch-VhdxList -Path $VhdxPath }
    }
    'Compact' {
        Show-VhdxList -Label 'before' -Path $VhdxPath
        Compress-VhdxList -Path $VhdxPath
        Show-VhdxList -Label 'after' -Path $VhdxPath
    }
    default { Show-VhdxList -Label 'now' -Path $VhdxPath }
}
