#requires -Version 5.1
# No pwsh-7 version directive and no pwsh-7 syntax: a fresh Administrator shell is Windows PowerShell 5.1.
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Compacts a WSL distro's ext4.vhdx once and leaves it sparse: see docs/rancher-desktop-linux-containers.md § Getting disk space back from WSL

[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
param(
    # Distro name as `wsl --list` prints it; empty takes the default distro.
    [string]$Distro = '',

    # Where the transcript lands.
    [string]$LogDir = (Join-Path $env:USERPROFILE 'claude-logs'),

    # Free space left on the vhdx's drive after clearing the sparse flag fills the holes.
    [ValidateRange(0, 1024)]
    [int]$ReserveGB = 5,

    # How long `wsl --shutdown` may take before the run gives up.
    [ValidateRange(1, 3600)]
    [int]$ShutdownTimeoutSeconds = 120
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# The hub's host modules need pwsh 7, so this 5.1 script carries its own small helpers.

function Get-OptionalProperty {
    param($InputObject, [string]$Name)
    $property = $InputObject.PSObject.Properties[$Name]
    if ($property) { return $property.Value }
    return $null
}

function Resolve-WslDistroVhdx {
    param(
        [object[]]$Entry,
        [string]$DefaultId = '',
        [string]$Distro = ''
    )
    $match = @(if ($Distro) {
            $Entry | Where-Object { (Get-OptionalProperty $_ 'DistributionName') -eq $Distro }
        } else {
            $Entry | Where-Object { $DefaultId -and $_.PSChildName -eq $DefaultId }
        })
    $label = if ($Distro) { "WSL distro '$Distro'" } else { 'the default WSL distro' }
    if ($match.Count -ne 1) { throw "Found $($match.Count) registry entries for $label under HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss" }
    $basePath = [string](Get-OptionalProperty $match[0] 'BasePath')
    if (-not $basePath) { throw "$label has no BasePath in the registry" }
    $fileName = [string](Get-OptionalProperty $match[0] 'VhdFileName')
    if (-not $fileName) { $fileName = 'ext4.vhdx' }
    # The registry may hold the long-path form, which Get-Item and diskpart do not take.
    $basePath = $basePath -replace '^\\\\\?\\', ''
    return [pscustomobject]@{
        Name = [string](Get-OptionalProperty $match[0] 'DistributionName')
        Vhdx = $basePath.TrimEnd('\') + '\' + $fileName
    }
}

function Get-SparseClearRoom {
    param([long]$LengthBytes, [long]$AllocatedBytes, [long]$FreeBytes, [long]$ReserveBytes)
    $holeBytes = [Math]::Max(0L, $LengthBytes - $AllocatedBytes)
    $needBytes = $holeBytes + $ReserveBytes
    return [pscustomobject]@{ HoleBytes = $holeBytes; NeedBytes = $needBytes; Ok = ($FreeBytes -ge $needBytes) }
}

function ConvertTo-NativeOutputLine {
    param([object[]]$Output)
    # wsl.exe writes UTF-16, which arrives with a NUL between the characters.
    foreach ($item in @($Output)) {
        $text = if ($item -is [Management.Automation.ErrorRecord]) { $item.Exception.Message } else { [string]$item }
        $text = $text -replace "`0", ''
        if ($text.Trim()) { $text }
    }
}

function Invoke-NativeStep {
    param([string]$Name, [scriptblock]$Command)
    Write-Host "--- $Name"
    # A native tool's stderr line is output, not an error: 5.1 with Stop and 2>&1 would throw on wsl's "experimental" note.
    $ErrorActionPreference = 'Continue'
    $output = & $Command 2>&1
    $exitCode = $LASTEXITCODE
    foreach ($line in (ConvertTo-NativeOutputLine -Output $output)) { Write-Host "    $line" }
    Write-Host "--- $Name exit code: $exitCode"
    if ($exitCode -ne 0) { throw "$Name failed with exit code $exitCode" }
}

function Get-RunningWslDistro {
    param([object[]]$Line, [string[]]$Known)
    # Compare against registered names: wsl prints a sentence, not an empty list, when nothing runs.
    return @(ConvertTo-NativeOutputLine -Output $Line | ForEach-Object { $_.Trim() } | Where-Object { $Known -contains $_ })
}

function Wait-WslStopped {
    param([scriptblock]$Probe, [string[]]$Known, [int]$TimeoutSeconds, [int]$PollMilliseconds = 1000)
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while ($true) {
        $running = @(Get-RunningWslDistro -Line @(& $Probe) -Known $Known)
        if ($running.Count -eq 0) { return }
        if ((Get-Date) -ge $deadline) { throw "WSL still runs after ${TimeoutSeconds}s: $($running -join ', ')" }
        Start-Sleep -Milliseconds $PollMilliseconds
    }
}

function Get-AllocatedBytes {
    param([string]$Path)
    if (-not ('WslDisk.NativeMethods' -as [type])) {
        Add-Type -Namespace WslDisk -Name NativeMethods -MemberDefinition @'
[DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
public static extern uint GetCompressedFileSizeW(string lpFileName, out uint lpFileSizeHigh);
'@
    }
    $high = [uint32]0
    $low = [WslDisk.NativeMethods]::GetCompressedFileSizeW($Path, [ref]$high)
    return [long]$high * 4294967296L + [long]$low
}

function Get-VhdxState {
    param([string]$Path)
    $file = Get-Item -LiteralPath $Path
    $drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($file.FullName))
    return [pscustomobject]@{
        LengthBytes = [long]$file.Length
        AllocatedBytes = Get-AllocatedBytes -Path $file.FullName
        Sparse = [bool]($file.Attributes -band [IO.FileAttributes]::SparseFile)
        Drive = $drive.Name.TrimEnd('\')
        FreeBytes = [long]$drive.AvailableFreeSpace
    }
}

function Show-VhdxState {
    param([string]$Label, [string]$Path)
    $state = Get-VhdxState -Path $Path
    Write-Host ("[{0}] {1} free {2:N1} GB | vhdx size {3:N1} GB, allocated {4:N1} GB, sparse {5}" -f
        $Label, $state.Drive, ($state.FreeBytes / 1GB), ($state.LengthBytes / 1GB), ($state.AllocatedBytes / 1GB), $state.Sparse)
    return $state
}

function Assert-Administrator {
    $principal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Run this from an Administrator shell: diskpart and fsutil need it.'
    }
}

function Get-WslRegistry {
    $root = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss'
    if (-not (Test-Path $root)) { throw "No WSL distro is registered: $root is missing" }
    return [pscustomobject]@{
        Entry = @(Get-ChildItem -Path $root | ForEach-Object { Get-ItemProperty -Path $_.PSPath })
        DefaultId = [string](Get-OptionalProperty (Get-ItemProperty -Path $root) 'DefaultDistribution')
    }
}

function Clear-SparseFlag {
    [CmdletBinding(SupportsShouldProcess)]
    param([string]$Path, [int]$ReserveGB)
    $state = Get-VhdxState -Path $Path
    if (-not $state.Sparse) { return }
    # diskpart refuses a sparse file, and clearing the flag writes zeros into every hole.
    $room = Get-SparseClearRoom -LengthBytes $state.LengthBytes -AllocatedBytes $state.AllocatedBytes -FreeBytes $state.FreeBytes -ReserveBytes ([long]$ReserveGB * 1GB)
    Write-Host ("Holes to fill: {0:N1} GB, {1} free {2:N1} GB, needed {3:N1} GB" -f ($room.HoleBytes / 1GB), $state.Drive, ($state.FreeBytes / 1GB), ($room.NeedBytes / 1GB))
    if (-not $room.Ok) { throw ("Not enough space on {0} to clear the sparse flag: need {1:N1} GB" -f $state.Drive, ($room.NeedBytes / 1GB)) }
    if ($PSCmdlet.ShouldProcess($Path, 'fsutil sparse setflag 0')) {
        Invoke-NativeStep -Name 'fsutil sparse setflag 0' -Command { fsutil.exe sparse setflag $Path 0 }
        $null = Show-VhdxState -Label 'sparse cleared' -Path $Path
    }
}

function Invoke-DiskpartCompact {
    [CmdletBinding(SupportsShouldProcess)]
    param([string]$Path)
    if (-not $PSCmdlet.ShouldProcess($Path, 'diskpart compact vdisk')) { return }
    $scriptPath = Join-Path $env:TEMP ('compact-wsl-{0}.txt' -f [guid]::NewGuid())
    @(
        "select vdisk file=`"$Path`""
        'attach vdisk readonly'
        'compact vdisk'
        'detach vdisk'
    ) | Set-Content -LiteralPath $scriptPath -Encoding ascii
    try {
        Invoke-NativeStep -Name 'diskpart compact vdisk' -Command { diskpart.exe /s $scriptPath }
    } finally {
        Remove-Item -LiteralPath $scriptPath -ErrorAction SilentlyContinue
    }
    $null = Show-VhdxState -Label 'compacted' -Path $Path
}

function Invoke-CompactWslDisk {
    [CmdletBinding(SupportsShouldProcess)]
    param([string]$Distro, [int]$ReserveGB, [int]$ShutdownTimeoutSeconds)
    $registry = Get-WslRegistry
    $target = Resolve-WslDistroVhdx -Entry $registry.Entry -DefaultId $registry.DefaultId -Distro $Distro
    $known = @($registry.Entry | ForEach-Object { [string](Get-OptionalProperty $_ 'DistributionName') })
    Write-Host "Distro $($target.Name): $($target.Vhdx)"
    if (-not (Test-Path -LiteralPath $target.Vhdx)) { throw "Not found: $($target.Vhdx)" }
    $null = Show-VhdxState -Label 'start' -Path $target.Vhdx
    if ($PSCmdlet.ShouldProcess('every WSL distro', 'wsl --shutdown')) {
        Invoke-NativeStep -Name 'wsl --shutdown' -Command { wsl.exe --shutdown }
        Wait-WslStopped -Probe { wsl.exe --list --running --quiet 2>$null } -Known $known -TimeoutSeconds $ShutdownTimeoutSeconds
    }
    Clear-SparseFlag -Path $target.Vhdx -ReserveGB $ReserveGB
    Invoke-DiskpartCompact -Path $target.Vhdx
    if ($PSCmdlet.ShouldProcess($target.Name, 'wsl --manage --set-sparse true')) {
        $name = $target.Name
        Invoke-NativeStep -Name 'wsl --manage --set-sparse true' -Command { wsl.exe --manage $name --set-sparse true }
    }
    $null = Show-VhdxState -Label 'end' -Path $target.Vhdx
}

if (-not $WhatIfPreference) { Assert-Administrator }
$null = New-Item -ItemType Directory -Force -Path $LogDir -WhatIf:$false
$log = Join-Path $LogDir ('Compact-WslDisk-{0}.log' -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
$null = Start-Transcript -Path $log -WhatIf:$false
try {
    Invoke-CompactWslDisk -Distro $Distro -ReserveGB $ReserveGB -ShutdownTimeoutSeconds $ShutdownTimeoutSeconds
    Write-Host 'DONE. Open WSL again as usual.'
} catch {
    Write-Host "FAILED: $($_.Exception.Message)"
    Write-Host 'The sparse flag may be cleared now; run the script again once the cause is fixed.'
    throw
} finally {
    $null = Stop-Transcript
    Write-Host "Log: $log"
}
