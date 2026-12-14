#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

# Frees wslc session storage on a schedule; see docs/linux-containers-on-windows.md § Freeing wslc storage.

Set-StrictMode -Version Latest

# No -Force: see docs/windows-build-invariants.md § Import-Module -Force only at entry-script top level.
if (-not (Get-Command Invoke-ContainerClientCommand -ErrorAction SilentlyContinue)) {
    Import-Module (Join-Path $PSScriptRoot 'WindowsContainerBuild.Reuse.psm1') -DisableNameChecking
}

$script:FamilyPrefix = 'ghcr.io/kataglyphis/'
$script:Stderr = [Collections.Generic.List[string]]::new()

function Invoke-WslcCommand {
    <# .SYNOPSIS wslc's stdout lines; throws on a nonzero exit, and keeps stderr for the pass report. #>
    param([Parameter(Mandatory)][string]$Exe, [Parameter(Mandatory)][string[]]$Arguments)
    $result = Invoke-ContainerClientCommand -DockerExe $Exe -Arguments $Arguments -CaptureStderr
    # wslc warns on stderr about a bad settings.yaml and carries on; the exit code is its verdict, not stderr.
    $said = @($result.Error | ForEach-Object { "wslc $($Arguments[0]): $_" })
    foreach ($line in $said) { $script:Stderr.Add($line) }
    if ($result.ExitCode -ne 0) { throw "wslc $($Arguments -join ' ') failed (exit $($result.ExitCode)): $($said -join ' ')" }
    $result.Output | ForEach-Object { [string]$_ }
}

function Get-WslcStderr {
    <# .SYNOPSIS Every stderr line wslc wrote since the last Clear. #>
    param([switch]$Clear)
    $lines = @($script:Stderr)
    if ($Clear) { $script:Stderr.Clear() }
    $lines
}

function Get-WslcJson {
    <# .SYNOPSIS One object per line of a wslc listing in JSON format. #>
    param([Parameter(Mandatory)][string]$Exe, [Parameter(Mandatory)][string[]]$Arguments)
    foreach ($line in @(Invoke-WslcCommand -Exe $Exe -Arguments ($Arguments + @('--format', 'json')))) {
        if ($line.Trim()) { $line | ConvertFrom-Json }
    }
}

function ConvertFrom-WslcTimestamp {
    <# .SYNOPSIS The time in a wslc CreatedAt field such as '2026-12-14 13:01:14 +0100 MEZ'. #>
    param([Parameter(Mandatory)][string]$Text)
    if ($Text -notmatch '^(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d) ([+-]\d\d)(\d\d)\b') { throw "Unreadable wslc timestamp '$Text'." }
    [DateTimeOffset]::ParseExact("$($Matches[1]) $($Matches[2]):$($Matches[3])", 'yyyy-MM-dd HH:mm:ss zzz',
        [cultureinfo]::InvariantCulture)
}

function Get-WslcSnapshot {
    <# .SYNOPSIS The containers, images and volumes of the caller's wslc session. #>
    param([Parameter(Mandatory)][string]$Exe)
    [pscustomobject]@{
        Containers = @(Get-WslcJson -Exe $Exe -Arguments @('list', '--all', '--no-trunc'))
        Images     = @(Get-WslcJson -Exe $Exe -Arguments @('images', '--no-trunc'))
        Volumes    = @(Get-WslcJson -Exe $Exe -Arguments @('volume', 'list'))
    }
}

function New-WslcStep {
    <# .SYNOPSIS One planned removal: what goes, why, and the exact wslc arguments. #>
    param([string]$Kind, [string]$Target, [string]$Reason, [string[]]$Arguments)
    [pscustomobject]@{ kind = $Kind; target = $Target; reason = $Reason; arguments = $Arguments; outcome = 'planned' }
}

function Get-WslcContainerRetirement {
    <# .SYNOPSIS Containers that are not running and were created at least MaxAge ago. #>
    param([AllowEmptyCollection()][object[]]$Containers, [DateTimeOffset]$Now, [TimeSpan]$MaxAge)
    foreach ($c in @($Containers)) {
        if ($c.State -notin 'exited', 'created', 'dead') { continue }
        $age = $Now - (ConvertFrom-WslcTimestamp -Text $c.CreatedAt)
        if ($age -lt $MaxAge) { continue }
        New-WslcStep -Kind 'container' -Target $c.Names -Reason "$($c.State), created $([int]$age.TotalDays) days ago" `
            -Arguments @('remove', $c.ID)
    }
}

function Get-WslcImageReason {
    <# .SYNOPSIS Why an unused image may go at this free space, or $null when it stays. #>
    param([Parameter(Mandatory)]$Image, [long]$FreeBytes, [long]$TaggedFloorBytes, [long]$FamilyFloorBytes)
    if ($Image.Repository -eq '<none>') { return 'dangling' }
    $family = ([string]$Image.Repository).StartsWith($script:FamilyPrefix, [StringComparison]::OrdinalIgnoreCase)
    if (-not $family -and $FreeBytes -lt $TaggedFloorBytes) { return 'unused, free space below the tagged-image floor' }
    if ($family -and $FreeBytes -lt $FamilyFloorBytes) { return 'unused family image, free space below the family floor' }
    $null
}

function Get-WslcImageRetirement {
    <# .SYNOPSIS Images no container uses that the free-space ladder lets go. #>
    param(
        [AllowEmptyCollection()][object[]]$Images, [AllowEmptyCollection()][object[]]$Containers,
        [long]$FreeBytes, [long]$TaggedFloorBytes, [long]$FamilyFloorBytes
    )
    $used = @(@($Containers) | ForEach-Object { [string]$_.Image })
    foreach ($i in @($Images)) {
        $ref = "$($i.Repository):$($i.Tag)"
        if ($ref -in $used -or $i.ID -in $used -or [string]$i.Containers -notin '0', 'N/A') { continue }
        $reason = Get-WslcImageReason -Image $i -FreeBytes $FreeBytes -TaggedFloorBytes $TaggedFloorBytes -FamilyFloorBytes $FamilyFloorBytes
        if (-not $reason) { continue }
        # rmi by ID refuses an image with several tags, so a tagged image goes by its reference.
        $target = if ($i.Repository -eq '<none>') { [string]$i.ID } else { $ref }
        New-WslcStep -Kind 'image' -Target "$target ($($i.Size))" -Reason $reason -Arguments @('rmi', $target)
    }
}

function Get-WslcVolumeRetirement {
    <# .SYNOPSIS Anonymous volumes no container mounts; a named volume is a cache and always stays. #>
    param([AllowEmptyCollection()][object[]]$Volumes, [AllowEmptyCollection()][object[]]$Containers)
    $mounted = @(@($Containers) | ForEach-Object { ([string]$_.Mounts) -split ',' } | ForEach-Object { $_.Trim() })
    foreach ($v in @($Volumes)) {
        if ([string]$v.Labels -notmatch '(^|,)com\.docker\.volume\.anonymous=') { continue }
        if ($v.Name -in $mounted) { continue }
        New-WslcStep -Kind 'volume' -Target $v.Name -Reason 'anonymous, mounted by no container' -Arguments @('volume', 'remove', $v.Name)
    }
}

function Get-WslcReclaimPlan {
    <# .SYNOPSIS Every removal one snapshot allows, containers first. #>
    param(
        [Parameter(Mandatory)]$Snapshot, [Parameter(Mandatory)][DateTimeOffset]$Now, [long]$FreeBytes,
        [TimeSpan]$ContainerMaxAge = [TimeSpan]::FromDays(7), [long]$TaggedFloorBytes = 150GB, [long]$FamilyFloorBytes = 60GB
    )
    Get-WslcContainerRetirement -Containers $Snapshot.Containers -Now $Now -MaxAge $ContainerMaxAge
    Get-WslcImageRetirement -Images $Snapshot.Images -Containers $Snapshot.Containers -FreeBytes $FreeBytes `
        -TaggedFloorBytes $TaggedFloorBytes -FamilyFloorBytes $FamilyFloorBytes
    Get-WslcVolumeRetirement -Volumes $Snapshot.Volumes -Containers $Snapshot.Containers
}

function Get-FileAllocatedBytes {
    <# .SYNOPSIS The bytes a file holds on disk; less than its length once a sparse file has holes. #>
    param([Parameter(Mandatory)][string]$Path)
    if (-not ('WslcMaintenance.NativeFile' -as [type])) {
        Add-Type -Namespace WslcMaintenance -Name NativeFile -MemberDefinition @'
[DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
public static extern uint GetCompressedFileSizeW(string lpFileName, out uint lpFileSizeHigh);
'@
    }
    $high = [uint32]0
    $low = [WslcMaintenance.NativeFile]::GetCompressedFileSizeW($Path, [ref]$high)
    if ($low -eq [uint32]::MaxValue -and [Runtime.InteropServices.Marshal]::GetLastWin32Error() -ne 0) {
        throw "Cannot read the allocated size of $Path."
    }
    ([long]$high -shl 32) + $low
}

function Get-WslcSessionDisk {
    <# .SYNOPSIS Every wslc session disk under SessionsRoot, the caller's own marked. #>
    param([string]$SessionsRoot = (Join-Path $env:LOCALAPPDATA 'wslc\sessions'), [string]$UserName = $env:USERNAME)
    if (-not (Test-Path -LiteralPath $SessionsRoot -PathType Container)) { return }
    foreach ($dir in Get-ChildItem -LiteralPath $SessionsRoot -Directory) {
        $vhdx = Join-Path $dir.FullName 'storage.vhdx'
        if (-not (Test-Path -LiteralPath $vhdx -PathType Leaf)) { continue }
        $file = Get-Item -LiteralPath $vhdx
        [pscustomobject]@{
            session         = $dir.Name
            path            = $vhdx
            own             = $dir.Name -eq "wslc-cli-$UserName"
            sparse          = $file.Attributes.HasFlag([IO.FileAttributes]::SparseFile)
            allocated_bytes = Get-FileAllocatedBytes -Path $vhdx
            length_bytes    = $file.Length
        }
    }
}

function Get-DriveFreeByte {
    <# .SYNOPSIS Free bytes on the drive that holds Path. #>
    param([Parameter(Mandatory)][string]$Path)
    [IO.DriveInfo]::new([IO.Path]::GetPathRoot($Path)).AvailableFreeSpace
}

function Invoke-WslcReclaimStep {
    <# .SYNOPSIS Runs each planned removal; a refusal is recorded and the next step still runs. #>
    param([Parameter(Mandatory)][string]$Exe, [AllowEmptyCollection()][object[]]$Step)
    foreach ($s in @($Step)) {
        try {
            $null = Invoke-WslcCommand -Exe $Exe -Arguments $s.arguments
            $s.outcome = 'removed'
        } catch {
            $s.outcome = "failed: $($_.Exception.Message)"
        }
        $s
    }
}

function Get-WslcDiskWarning {
    <# .SYNOPSIS What keeps freed space from reaching Windows, and sessions this user task cannot reach. #>
    param([Parameter(Mandatory)]$Own, [AllowEmptyCollection()][object[]]$Other)
    if (-not $Own.sparse) { "$($Own.path) is not sparse: freed space stays inside it. Run Install-WslcMaintenance.ps1 -Apply." }
    foreach ($o in @($Other)) {
        "Session $($o.session) holds $([math]::Round($o.allocated_bytes / 1GB, 1)) GiB this task cannot reach; see the docs."
    }
}

function Invoke-WslcMaintenancePass {
    <# .SYNOPSIS One maintenance pass: plan from a fresh snapshot, and with Apply remove, then trim the disk. #>
    param(
        [Parameter(Mandatory)][string]$Exe, [switch]$Apply, [DateTimeOffset]$Now = [DateTimeOffset]::Now,
        [string]$SessionsRoot = (Join-Path $env:LOCALAPPDATA 'wslc\sessions'), [string]$UserName = $env:USERNAME,
        [long]$FreeBytes = -1
    )
    $disks = @(Get-WslcSessionDisk -SessionsRoot $SessionsRoot -UserName $UserName)
    $own = $disks | Where-Object own | Select-Object -First 1
    if (-not $own) { throw "No wslc session disk for $UserName under $SessionsRoot; run any wslc command once." }
    if ($FreeBytes -lt 0) { $FreeBytes = Get-DriveFreeByte -Path $own.path }
    $null = Get-WslcStderr -Clear
    $plan = @(Get-WslcReclaimPlan -Snapshot (Get-WslcSnapshot -Exe $Exe) -Now $Now -FreeBytes $FreeBytes)
    $report = [ordered]@{
        mode = if ($Apply) { 'apply' } else { 'preview' }; at = $Now.ToString('o'); free_bytes = $FreeBytes
        disk = $own; warnings = @(Get-WslcDiskWarning -Own $own -Other @($disks | Where-Object { -not $_.own }))
        steps = $plan; failed = 0; trim = $null; stderr = @()
    }
    if (-not $Apply) { $report.stderr = @(Get-WslcStderr); return [pscustomobject]$report }
    $report.steps = @(Invoke-WslcReclaimStep -Exe $Exe -Step $plan)
    $report.failed = @($report.steps | Where-Object { $_.outcome -like 'failed*' }).Count
    $report.trim = (@(Invoke-WslcCommand -Exe $Exe -Arguments @('system', 'session', 'run', '/usr/sbin/fstrim', '-v', '/var/lib/docker')) -join ' ').Trim()
    $report.stderr = @(Get-WslcStderr)
    [pscustomobject]$report
}

function Write-WslcMaintenanceLog {
    <# .SYNOPSIS Keeps the last run's report and a bounded one-line-per-run history. #>
    param([Parameter(Mandatory)][string]$LogDir, [Parameter(Mandatory)][string]$Json, [string]$Summary, [int]$MaxLines = 500)
    $null = [IO.Directory]::CreateDirectory($LogDir)
    Set-Content -LiteralPath (Join-Path $LogDir 'last-run.json') -Value $Json -Encoding utf8
    $history = Join-Path $LogDir 'history.log'
    $lines = @(if (Test-Path -LiteralPath $history) { Get-Content -LiteralPath $history }) + @($Summary)
    Set-Content -LiteralPath $history -Value @($lines | Select-Object -Last $MaxLines) -Encoding utf8
}

function Get-WslcMaintenanceSummary {
    <# .SYNOPSIS One history line for a pass report. #>
    param([Parameter(Mandatory)]$Report)
    $done = @($Report.steps | Where-Object outcome -EQ 'removed').Count
    '{0} {1}: {2} planned, {3} removed, {4} failed, {5:N1} GiB free, {6} wslc stderr line(s)' -f $Report.at, $Report.mode,
        @($Report.steps).Count, $done, $Report.failed, ($Report.free_bytes / 1GB), @($Report.stderr).Count
}

function Get-WslcMaintenancePayload {
    <# .SYNOPSIS The repo files the scheduled task runs from its own copy, as repo-relative paths. #>
    @(
        'windows\scripts\host\Invoke-WslcMaintenance.ps1'
        'windows\scripts\modules\WindowsScripts.Shared.psm1'
        'windows\scripts\modules\WindowsContainerBuild.Reuse.psm1'
        'windows\scripts\modules\WindowsWslc.Common.psm1'
        'windows\scripts\modules\WindowsWslc.Maintenance.psm1'
    )
}

function Get-WslcMaintenanceTaskArgument {
    <# .SYNOPSIS The pwsh arguments the scheduled task runs the payload copy with. #>
    param([Parameter(Mandatory)][string]$PayloadRoot)
    $script = Join-Path $PayloadRoot 'host\Invoke-WslcMaintenance.ps1'
    $logs = Join-Path $PayloadRoot 'logs'
    "-NoProfile -NonInteractive -WindowStyle Hidden -File `"$script`" -Apply -LogDir `"$logs`""
}

function Copy-WslcMaintenancePayload {
    <# .SYNOPSIS Copies the payload under PayloadRoot so a branch switch in the checkout cannot break the task. #>
    param([Parameter(Mandatory)][string]$RepoRoot, [Parameter(Mandatory)][string]$PayloadRoot)
    foreach ($rel in Get-WslcMaintenancePayload) {
        $dest = Join-Path $PayloadRoot ($rel -replace '^windows\\scripts\\', '')
        $null = [IO.Directory]::CreateDirectory((Split-Path $dest -Parent))
        Copy-Item -LiteralPath (Join-Path $RepoRoot $rel) -Destination $dest -Force
        $dest
    }
}

function Enable-WslcSparseDisk {
    <# .SYNOPSIS Marks the session disk sparse, so trimmed space returns to Windows; only while no container runs. #>
    param([Parameter(Mandatory)][string]$Exe, [Parameter(Mandatory)]$Disk)
    if ($Disk.sparse) { return 'already sparse' }
    $running = @(Get-WslcJson -Exe $Exe -Arguments @('list', '--no-trunc'))
    if ($running.Count -gt 0) { return "not sparse yet: $($running.Count) container(s) running; rerun when none runs" }
    # The flag is set while the session has the disk detached; the next wslc command attaches it again.
    $null = Invoke-WslcCommand -Exe $Exe -Arguments @('system', 'session', 'terminate')
    $out = @(& fsutil.exe sparse setflag $Disk.path 1 2>&1)
    if ($LASTEXITCODE -ne 0) { throw "fsutil could not mark $($Disk.path) sparse: $($out -join ' ')" }
    'marked sparse'
}

Export-ModuleMember -Function Invoke-WslcCommand, Get-WslcStderr, Get-WslcJson, ConvertFrom-WslcTimestamp, Get-WslcSnapshot,
    Get-WslcContainerRetirement, Get-WslcImageRetirement, Get-WslcVolumeRetirement, Get-WslcReclaimPlan,
    Get-FileAllocatedBytes, Get-WslcSessionDisk, Invoke-WslcReclaimStep, Get-WslcDiskWarning, Invoke-WslcMaintenancePass,
    Write-WslcMaintenanceLog, Get-WslcMaintenanceSummary, Get-WslcMaintenancePayload, Get-WslcMaintenanceTaskArgument,
    Copy-WslcMaintenancePayload, Enable-WslcSparseDisk
