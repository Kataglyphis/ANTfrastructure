#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
# Non-admin and idempotent; docs/windows-host-setup.md § B8 is this script as prose, so change both together.

[CmdletBinding()]
param(
    # Also pull the family's Linux CI image, about 30 GB on C:.
    [switch]$PullImage,
    # Only print what would change.
    [switch]$ReportOnly
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$moduleRoot = Join-Path (Split-Path $PSScriptRoot -Parent) 'modules'
Import-Module (Join-Path $moduleRoot 'WindowsScripts.Shared.psm1') -Force
Import-Module (Join-Path $moduleRoot 'WindowsWslc.Common.psm1') -Force
Import-Module (Join-Path $moduleRoot 'WindowsBuildSweep.Common.psm1') -Force
Import-Module (Join-Path $moduleRoot 'WindowsContainerImage.Common.psm1') -Force

function Write-Step {
    param([string]$Text, [string]$Color = 'Gray')
    Write-Host $Text -ForegroundColor $Color
}

function Update-Wsl {
    # 'wsl --update' installs wslc too; Windows asks for elevation itself when it needs it.
    param([Parameter(Mandatory)][pscustomobject]$State)
    $have = if ($State.Version) { "wslc $($State.Version)" } else { 'no wslc' }
    if ($State.Current) { Write-Step "wslc       : $have (floor $($State.MinVersion))" 'Green'; return $State }
    if ($ReportOnly) { Write-Step "wslc       : $have, below the floor $($State.MinVersion) - would run 'wsl --update'" 'Yellow'; return $State }
    Write-Step "wslc       : $have, below the floor $($State.MinVersion) - running 'wsl --update'" 'Yellow'
    & wsl.exe --update
    if ($LASTEXITCODE -ne 0) { throw "wsl --update failed (exit $LASTEXITCODE)." }
    $after = Get-WslcHostState -Leftover $State.Leftover
    if (-not $after.Current) {
        throw "wslc is still below $($State.MinVersion) after 'wsl --update'; install the newest WSL from https://github.com/microsoft/WSL/releases."
    }
    Write-Step "wslc       : updated to $($after.Version)" 'Green'
    $after
}

function Test-WslcRun {
    param([Parameter(Mandatory)][pscustomobject]$State)
    if ($ReportOnly -or -not $State.Current) { Write-Step 'linux      : would run a Linux container through wslc'; return }
    if (-not (Test-LinuxContainerSupport -DockerExe $State.Exe)) {
        throw "wslc runs no Linux container: try '$($State.Exe) run --rm alpine uname -a' for the engine's own error."
    }
    Write-Step 'linux      : a Linux container runs through wslc' 'Green'
}

function Invoke-ImagePull {
    param([Parameter(Mandatory)][pscustomobject]$State)
    if (-not $PullImage) { return }
    $image = Get-CiImageReference
    if ($ReportOnly -or -not $State.Current) { Write-Step "image      : would pull $image"; return }
    Write-Step "image      : pulling $image (about 30 GB on C:)"
    & $State.Exe pull $image
    if ($LASTEXITCODE -ne 0) { throw "wslc pull $image failed (exit $LASTEXITCODE)." }
    Write-Step "image      : $image is local" 'Green'
}

function Write-LeftoverReport {
    param([Parameter(Mandatory)][pscustomobject]$State)
    if ($State.Leftover.Count -eq 0) { Write-Step 'rancher    : nothing left of Rancher Desktop' 'Green'; return }
    foreach ($item in $State.Leftover) { Write-Step "rancher    : $item is still here" 'Yellow' }
    Write-Step '             see Moving off Rancher Desktop in docs/linux-containers-on-windows.md: the uninstaller keeps its distros' 'Cyan'
}

function Install-StorageTask {
    param([Parameter(Mandatory)][pscustomobject]$State)
    if (-not $State.Current) { Write-Step 'storage    : would install the wslc storage task once wslc is current'; return }
    & (Join-Path $PSScriptRoot 'Install-WslcMaintenance.ps1') -ReportOnly:$ReportOnly
}

Write-Step ('install-wslc {0}' -f $(if ($ReportOnly) { 'REPORT ONLY' } else { 'APPLY' })) 'Cyan'
# First, since it needs no wslc and the steps below may stop the run.
& (Join-Path $PSScriptRoot 'Install-DiskSpaceTask.ps1') -ReportOnly:$ReportOnly
$state = Update-Wsl -State (Get-WslcHostState)
Test-WslcRun -State $state
Invoke-ImagePull -State $state
Install-StorageTask -State $state
Write-LeftoverReport -State $state
Write-Step 'DONE. Verify with:  pwsh -File windows\scripts\host\Test-HostSetup.ps1' 'Cyan'
