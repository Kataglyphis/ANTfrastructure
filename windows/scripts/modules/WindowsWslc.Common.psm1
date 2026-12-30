#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

# Host state of WSL containers (wslc), the Linux engine on Windows; see docs/linux-containers-on-windows.md.

Set-StrictMode -Version Latest

# No -Force: see docs/windows-build-invariants.md § Import-Module -Force only at entry-script top level.
if (-not (Get-Module -Name 'WindowsScripts.Shared')) { Import-Module (Join-Path $PSScriptRoot 'WindowsScripts.Shared.psm1') }

function Get-WslcMinVersion {
    <# .SYNOPSIS The oldest wslc the hub's drivers are proven on, from tool-pins.env. #>
    param([string]$PinsPath = (Join-Path $PSScriptRoot '..\..\..\linux\scripts\01-core\tool-pins.env'))
    if (-not (Test-Path -LiteralPath $PinsPath -PathType Leaf)) { throw "tool-pins.env not found at $PinsPath." }
    $pins = ConvertFrom-VersionsEnv -Path $PinsPath
    if (-not $pins.Contains('WSLC_MIN_VERSION')) { throw "WSLC_MIN_VERSION is not pinned in $PinsPath." }
    [version]$pins['WSLC_MIN_VERSION']
}

function ConvertFrom-WslcVersionText {
    <# .SYNOPSIS The version in `wslc --version` output, or $null when no line names one. #>
    param([AllowNull()][AllowEmptyCollection()][string[]]$Text)
    foreach ($line in @($Text)) {
        if ($line -match '\bwslc\s+v?(\d+\.\d+\.\d+(?:\.\d+)?)') { return [version]$Matches[1] }
    }
    $null
}

function Join-ExistingPath {
    <# .SYNOPSIS Root joined with Child when that exists as PathType; $null for an unset root or a missing path. #>
    param([AllowEmptyString()][string]$Root, [Parameter(Mandatory)][string]$Child, [ValidateSet('Leaf', 'Container')][string]$PathType)
    if (-not $Root) { return $null }
    $path = Join-Path $Root $Child
    if (Test-Path -LiteralPath $path -PathType $PathType) { $path } else { $null }
}

function Resolve-WslcExe {
    <# .SYNOPSIS wslc.exe from PATH, else from the WSL install folder; $null when WSL ships none. #>
    param([AllowEmptyString()][string]$ProgramFiles = $env:ProgramFiles)
    $onPath = Get-Command wslc.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($onPath) { return $onPath.Source }
    # A fresh 'wsl --update' installs the folder, but this shell's PATH predates it.
    return (Join-ExistingPath -Root $ProgramFiles -Child 'WSL\wslc.exe' -PathType Leaf)
}

function Get-WslcVersion {
    <# .SYNOPSIS The version an installed wslc reports, or $null when it is missing or does not answer. #>
    param([AllowEmptyString()][string]$Exe)
    if (-not $Exe) { return $null }
    $out = @(& $Exe --version 2>$null)
    if ($LASTEXITCODE -ne 0) { return $null }
    ConvertFrom-WslcVersionText -Text $out
}

function Get-WslDistroName {
    <# .SYNOPSIS The registered WSL distros, or only the running ones; nothing when WSL is absent or has none. #>
    param([switch]$Running)
    $wsl = Get-Command wsl.exe -CommandType Application -ErrorAction Ignore | Select-Object -First 1
    if ($null -eq $wsl) { return }
    $only = @(if ($Running) { '--running' })
    $lines = @(& $wsl.Source --list --quiet @only 2>$null)
    # Windows brings a wsl.exe of its own, which explains on stdout how to install WSL and then fails.
    if ($LASTEXITCODE) { return }
    # wsl.exe writes UTF-16, which pwsh reads with a NUL after every letter.
    foreach ($line in $lines) {
        $name = ([string]$line).Replace([string][char]0, '').Trim()
        if ($name) { $name }
    }
}

# Prints folder $1 as WSL names it, every working folder, and each folder of drive $2 that is mounted alone, as a container's is; Ubuntu's readlink would stop at the first unreadable process.
$script:WslUseScript = 'dir=$(wslpath -a "$1") && drive=$(wslpath -a "$2") || exit 1; echo "$dir"; find /proc/[0-9]*/cwd -maxdepth 0 -printf "cwd %l\n"; ' +
    'cut -d" " -f4 /proc/[0-9]*/mountinfo | sort -u | sed -n "s|^/\(.\)|mount $drive\1|p"'

function Get-WslUseReason {
    <# .SYNOPSIS '' when no WSL program works in the Windows folder and no Linux container can have it mounted. Windows sees neither, and would rename the folder. #>
    param([Parameter(Mandatory)][string]$Path)
    $wslc = Resolve-WslcExe
    if ($wslc) {
        $containers = @(& $wslc list --quiet 2>$null)
        if ($LASTEXITCODE) { return 'wslc cannot say which containers run' }
        if ($containers.Count) { return 'a wslc container runs and may mount it' }
    }
    $known = @(Get-WslDistroName)
    # With none running, wsl.exe may say so in a sentence, which is no distro's name.
    foreach ($distro in @(Get-WslDistroName -Running | Where-Object { $_ -in $known })) {
        $dir, $use = @(& wsl.exe -d $distro -u root --cd / --exec sh -c $script:WslUseScript sh $Path ([IO.Path]::GetPathRoot($Path)) 2>$null)
        if ($LASTEXITCODE -or -not $dir) { return "WSL cannot say what $distro uses" }
        foreach ($line in $use) {
            $kind, $used = $line.Replace('\040', ' ') -split ' ', 2
            $inside = "$used/".StartsWith("$dir/", [StringComparison]::OrdinalIgnoreCase)
            $around = $kind -eq 'mount' -and "$dir/".StartsWith("$used/", [StringComparison]::OrdinalIgnoreCase)
            if ($inside -or $around) { return "$distro uses $used" }
        }
    }
    return ''
}

function Get-RancherDesktopLeftover {
    <# .SYNOPSIS What a retired Rancher Desktop still holds here: its WSL distros and its data folder. #>
    param(
        [AllowEmptyCollection()][string[]]$Distro = @(Get-WslDistroName),
        [AllowEmptyString()][string]$LocalAppData = $env:LOCALAPPDATA
    )
    $found = @(@($Distro) | Where-Object { $_ -like 'rancher-desktop*' } | ForEach-Object { "WSL distro $_" })
    $data = Join-ExistingPath -Root $LocalAppData -Child 'rancher-desktop' -PathType Container
    if ($data) { $found += "folder $data" }
    $found
}

function Get-WslcMaintenanceTaskName {
    <# .SYNOPSIS The scheduled task that frees this user's wslc storage. #>
    'ANTfrastructure-WslcMaintenance'
}

function Get-WslcMaintenanceTask {
    <# .SYNOPSIS The storage task's name when it is registered, else $null. #>
    $name = Get-WslcMaintenanceTaskName
    if (Get-ScheduledTask -TaskName $name -ErrorAction Ignore) { $name } else { $null }
}

function Get-WslcHostState {
    <# .SYNOPSIS One view of the wslc host state for the installer and the host check. #>
    param(
        [AllowEmptyString()][string]$Exe = (Resolve-WslcExe),
        [version]$MinVersion = (Get-WslcMinVersion),
        [AllowEmptyCollection()][string[]]$Leftover = (Get-RancherDesktopLeftover),
        [AllowEmptyString()][string]$MaintenanceTask = (Get-WslcMaintenanceTask)
    )
    $version = Get-WslcVersion -Exe $Exe
    [pscustomobject]@{
        Exe        = $Exe
        Version    = $version
        MinVersion = $MinVersion
        Current    = [bool]($version -and $version -ge $MinVersion)
        Leftover        = @($Leftover)
        MaintenanceTask = $MaintenanceTask
    }
}

Export-ModuleMember -Function Get-WslcMinVersion, ConvertFrom-WslcVersionText, Resolve-WslcExe, Get-WslcVersion,
    Get-WslDistroName, Get-WslUseReason, Get-RancherDesktopLeftover, Get-WslcMaintenanceTaskName, Get-WslcMaintenanceTask, Get-WslcHostState
