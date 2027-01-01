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
    [Parameter(ParameterSetName = 'Maintain')][Parameter(ParameterSetName = 'Watch')][string]$LogDir = (Join-Path $env:USERPROFILE 'claude-logs'),
    # Clears stale offsets that stop Windows from attaching the disk; WSL must be stopped. The old table is saved first.
    [Parameter(ParameterSetName = 'Table', Mandatory)][switch]$FixTable,
    [Parameter(ParameterSetName = 'Table', Mandatory)][string]$BackupPath,
    # Compacts, stops WSL and defragments for at most -BudgetMinutes.
    [Parameter(ParameterSetName = 'Apply', Mandatory)][switch]$Apply,
    # Stops WSL and rewrites the most scattered regions of the disk; works while a compaction hangs, and needs no elevation.
    [Parameter(ParameterSetName = 'Rewrite', Mandatory)][switch]$Rewrite,
    # Stops WSL and moves the disk into a new file, whose piece list starts empty; the cure for a compaction that hangs.
    [Parameter(ParameterSetName = 'Renew', Mandatory)][switch]$Renew,
    # Everything that is due, in turn: block table, file system check, room of freed blocks, piece list. Stops WSL.
    [Parameter(ParameterSetName = 'Maintain', Mandatory)][switch]$Maintain,
    [Parameter(ParameterSetName = 'Maintain')][Parameter(ParameterSetName = 'Rewrite')][ValidateRange(1, 99)][int]$TargetPercent = 74,
    # The default distro's vhdx; an elevated shell of another account must be told.
    [string]$VhdxPath = '',
    [Parameter(ParameterSetName = 'Install')][string]$ReaderSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value,
    [Parameter(ParameterSetName = 'Apply')][Parameter(ParameterSetName = 'Maintain')][Parameter(ParameterSetName = 'Rewrite')][ValidateRange(1, 1440)][int]$BudgetMinutes = 120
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
# From here on Windows may refuse to free single blocks (error 665), because every hole needs room in the list too.
$script:ListFullPercent = 95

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
    # The child writes its own log: a redirect here hands it the caller's pipes, and a WSL caller then waits for the watch to end.
    $quoted = $ScriptPath, $Path, $log | ForEach-Object { "'$($_ -replace "'", "''")'" }
    Start-Process -FilePath (Join-Path $PSHOME 'pwsh.exe') -WindowStyle Hidden -WorkingDirectory $LogDir -ArgumentList @(
        '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-Command', "`"& $($quoted[0]) -Watch -VhdxPath $($quoted[1]) *> $($quoted[2])`"")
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

function Use-HeldDisk {
    # Under its other name the disk cannot be attached while a region is open, not even after a crash.
    param([string]$Path, [scriptblock]$Body)
    $held = "$Path.rewriting"
    if (-not (Test-Path -LiteralPath $held)) {
        Stop-IdleWsl
        Move-ReleasedFile -From $Path -To $held
    }
    try { & $Body $held }
    finally {
        if (Test-FileMoveOpen -Path $held) { Write-Host 'The disk lies in two files, so WSL cannot start: run -Renew again, it goes on where it stopped.' }
        elseif (Test-FileRegionOpen -Path $held) { Write-Host "One region is still open, so WSL cannot start: run -Rewrite again, it goes on from $held.region." }
        else { Move-ReleasedFile -From $held -To $Path }
    }
}

function Invoke-WslDiskRewrite {
    param([string]$Path, [int]$TargetPercent, [int]$BudgetMinutes)
    $enough = {
        $percent = Get-VhdxListPercent -Path $held
        Write-Host ('{0:HH:mm:ss} list {1} % full' -f (Get-Date), $percent)
        $percent -le $TargetPercent
    }
    Use-HeldDisk -Path $Path -Body { param($held) Invoke-FileRewrite -Path $held -Enough $enough -Deadline (Get-Date).AddMinutes($BudgetMinutes) }
    if ((Get-VhdxListPercent -Path $Path) -gt $TargetPercent) { throw "The piece list is still over $TargetPercent % full." }
}

function Invoke-WslDiskRenewal {
    param([string]$Path)
    Use-HeldDisk -Path $Path -Body {
        param($held)
        Restore-FileRegion -Path $held
        Move-FileToFresh -Path $held
    }
    Compress-VhdxList -Path $Path
    Show-VhdxList -Label 'after' -Path $Path
}

function Invoke-WslRoot {
    # Runs a script of this checkout as root in the default distro; its exit code is the answer.
    param([string]$Script, [string[]]$Argument = @())
    $path = "$(& wsl.exe --cd / -u root --exec wslpath -a $Script.Replace('\', '/'))".Trim()
    if ($LASTEXITCODE -ne 0) { throw "WSL does not start: $path" }
    & wsl.exe --cd / -u root --exec bash $path @Argument | ForEach-Object { Write-Host $_ }
    return $LASTEXITCODE
}

function Repair-WslFilesystem {
    # A root with recorded errors is mended read-only, and WSL starts afresh afterwards.
    param([string]$Script)
    $state = Invoke-WslRoot -Script $Script
    if ($state -eq 0) { return }
    if ($state -ne 3) { throw "The file system check could not run (exit code $state)." }
    $rc = Invoke-WslRoot -Script $Script -Argument '--repair'
    & wsl.exe --shutdown
    if ($rc -ne 0) { throw "e2fsck found more than it may mend by itself (exit code $rc): back the data up, then decide." }
    if ((Invoke-WslRoot -Script $Script) -ne 0) { throw 'The file system still records errors after its repair.' }
}

function Clear-FreedBlock {
    param([string]$Path)
    $script:cleared = 0L
    Use-HeldDisk -Path $Path -Body { param($held) $script:cleared = Clear-FileRange -Path $held -Range @(Get-VhdxFreedRange -Path $held) }
    Write-Host ('Gave back {0:N1} GB of blocks the distro had freed.' -f ($script:cleared / 1GB))
}

function Invoke-WslDiskMaintenance {
    param([string]$Path, [int]$TargetPercent, [int]$BudgetMinutes, [string]$BackupDir, [string]$CheckScript)
    # A rewrite that was cut short comes first: until it ends, a region of the disk is missing.
    if (Test-Path -LiteralPath "$Path.rewriting") { Invoke-WslDiskRewrite -Path $Path -TargetPercent $TargetPercent -BudgetMinutes $BudgetMinutes }
    $null = New-Item -ItemType Directory -Force -Path $BackupDir
    Use-HeldDisk -Path $Path -Body {
        param($held)
        $backup = Join-Path $BackupDir "wsl-disk-table-$(Get-Date -Format 'yyyyMMdd-HHmmss').bin"
        $stale = @(Repair-VhdxBlockTable -Path $held -BackupPath $backup).Count
        if ($stale) { Write-Host "Cleared $stale stale entries; the old table is $backup." }
    }
    Repair-WslFilesystem -Script $CheckScript
    if ((Get-VhdxListPercent -Path $Path) -ge $script:ListFullPercent) { Invoke-WslDiskRewrite -Path $Path -TargetPercent $TargetPercent -BudgetMinutes $BudgetMinutes }
    Clear-FreedBlock -Path $Path
    if ((Get-VhdxVerdict -ListPercent (Get-VhdxListPercent -Path $Path)) -ne 'ok') { Invoke-WslDiskRewrite -Path $Path -TargetPercent $TargetPercent -BudgetMinutes $BudgetMinutes }
    # Through the shell: --exec does not search /usr/sbin.
    & wsl.exe -u root --cd / '--' fstrim -v /
    if ($LASTEXITCODE -ne 0) { throw 'fstrim failed; the repair before it is done.' }
    Show-VhdxList -Label 'after' -Path $Path
}

function Assert-VhdxReady {
    # A disk that was cut short: only -Renew ends a move, and only these three a rewrite.
    param([string]$Path, [string]$Mode)
    Assert-VhdxPath -Path $Path
    $cutShort = Test-Path -LiteralPath "$Path.rewriting"
    if (-not $cutShort -and -not (Test-Path -LiteralPath $Path)) { throw "Not found: $Path" }
    if ((Test-FileMoveOpen -Path "$Path.rewriting") -and $Mode -ne 'Renew') { throw 'The disk lies in two files: run -Renew again, it goes on where it stopped.' }
    if ($cutShort -and $Mode -notin 'Rewrite', 'Maintain', 'Renew') { throw 'A rewrite of this disk was cut short: run -Rewrite again, it goes on where it stopped.' }
}

if (-not $VhdxPath) { $VhdxPath = Get-WslDefaultVhdx }
Assert-VhdxReady -Path $VhdxPath -Mode $PSCmdlet.ParameterSetName
switch ($PSCmdlet.ParameterSetName) {
    'Install' { Install-DefragTask -Path $VhdxPath -ReaderSid $ReaderSid }
    'Apply' { Invoke-WslDiskRepair -Path $VhdxPath -BudgetMinutes $BudgetMinutes }
    'Maintain' {
        Invoke-WslDiskMaintenance -Path $VhdxPath -TargetPercent $TargetPercent -BudgetMinutes $BudgetMinutes -BackupDir $LogDir -CheckScript (Join-Path $PSScriptRoot '..\..\..\linux\host-config\check-wsl-root.sh' -Resolve)
    }
    'Rewrite' { Invoke-WslDiskRewrite -Path $VhdxPath -TargetPercent $TargetPercent -BudgetMinutes $BudgetMinutes }
    'Renew' { Invoke-WslDiskRenewal -Path $VhdxPath }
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
