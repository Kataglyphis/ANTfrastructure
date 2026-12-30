#requires -Version 7.0
<#
.SYNOPSIS
    The one command that frees disk space on a Windows host, its WSL side included. Reports by default, non-admin.
.DESCRIPTION
    Runs each reclaim this host has: Clear-DiskSpace.ps1 on temp and finished agent work, the wslc session,
    the delegated Stevedore ladder, and reclaim-build-space.sh --agent in the default WSL distribution. It deletes
    nothing itself, and what each part keeps is in docs/automatic-reclaim.md. Exits 2 while the system drive is below
    the floor, else 1 when a part did not run, else 0.
.PARAMETER Apply
    Delete what the parts list. Without it every part only reports.
.PARAMETER MinFreeGb
    The chain's preflight floor on the system drive. Lowering it is a gate change, not a fix.
.PARAMETER FilesOnly
    Only temp and finished agent work: what the daily task runs, since the other parts have tasks of their own.
.PARAMETER FamilyFolder
    The folders that hold the checkouts, ';' between several; found without it.
.PARAMETER LogDir
    Where the daily task keeps last-run.log.
#>
[CmdletBinding()]
param(
    [switch]$Apply,
    [int]$MinFreeGb = 100,
    [switch]$FilesOnly,
    [string[]]$FamilyFolder = @(),
    [string]$LogDir = ''
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$modules = Join-Path (Split-Path $PSScriptRoot -Parent) 'modules'
Import-Module (Join-Path $modules 'WindowsHostMaintenance.Common.psm1')
Import-Module (Join-Path $modules 'WindowsHostMaintenance.DiskTask.psm1')

function Get-SystemFreeGb { [math]::Round([IO.DriveInfo]::new($(if ($IsWindows) { $env:SystemDrive } else { '/' })).AvailableFreeSpace / 1GB, 1) }

function Get-HostReclaimPart {
    # What this host has beside its files; a missing engine is no failure.
    Import-Module (Join-Path $modules 'WindowsWslc.Common.psm1')
    $state = Get-HostReclaimState -RepoRoot (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
    [pscustomobject]@{
        Wslc = [bool](Resolve-WslcExe)
        Stevedore = $state.Delegated
        Wsl = if (@(Get-WslDistroName).Count) { (Get-Command wsl.exe -CommandType Application | Select-Object -First 1).Source } else { '' }
        Gaps = @(Get-HostReclaimGap -State $state)
    }
}

function Invoke-FilePart {
    $options = @{ UserScopeOnly = $true; AgentWork = $true; Apply = $Apply }
    if ($FamilyFolder.Count) { $options.FamilyFolder = $FamilyFolder }
    & (Join-Path $PSScriptRoot 'Clear-DiskSpace.ps1') @options
    if ($LASTEXITCODE) { throw "Clear-DiskSpace.ps1 ended with $LASTEXITCODE" }
}

function Invoke-WslcPart {
    Import-Module (Join-Path $modules 'WindowsWslc.Maintenance.psm1')
    $report = & (Join-Path $PSScriptRoot 'Invoke-WslcMaintenance.ps1') -Apply:$Apply | Out-String | ConvertFrom-Json
    Get-WslcMaintenanceSummary -Report $report
    $report.warnings
    if ($report.failed) { throw "$($report.failed) removal(s) refused" }
}

function Invoke-StevedorePart {
    $run = & (Join-Path $PSScriptRoot 'Invoke-StevedoreMaintenance.ps1') -Apply:$Apply -RecurringOnly:$Apply | Out-String | ConvertFrom-Json
    "delegated maintenance: $($run.state)"
    if ($LASTEXITCODE -eq 2) { return 'it still runs; read it with Invoke-StevedoreMaintenance.ps1 -Status' }
    if ($LASTEXITCODE) { throw "Invoke-StevedoreMaintenance.ps1 ended with $LASTEXITCODE" }
}

function Invoke-WslPart {
    # The Linux script leaves the Windows drive to this one, so nothing runs twice.
    param([Parameter(Mandatory)][string]$Wsl)
    $arguments = @('linux/host-config/reclaim-build-space.sh', '--agent', '--no-windows') + @(if (-not $Apply) { '--dry-run' })
    & $Wsl --cd (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).ProviderPath --exec bash @arguments
    if ($LASTEXITCODE -eq 3) { throw 'a Linux disk is still below its floor' }
    if ($LASTEXITCODE) { throw "reclaim-build-space.sh ended with $LASTEXITCODE" }
}

function Invoke-ReclaimPart {
    # Prints a part's output; returns its name when it did not finish, so one failure never costs the others their turn.
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][scriptblock]$Run)
    Write-HostMaintenanceMessage "== $Name ==" 'Cyan'
    try { & $Run | ForEach-Object { Write-Host $_ } } catch {
        Write-HostMaintenanceMessage "NOT DONE: $($_.Exception.Message)" 'Red'
        return $Name
    }
}

function Invoke-HostReclaim {
    param([AllowNull()]$Part)
    $before = Get-SystemFreeGb
    $open = @(
        Invoke-ReclaimPart 'files: temp and finished agent work' { Invoke-FilePart }
        if ($Part -and $Part.Wslc) { Invoke-ReclaimPart 'wslc session' { Invoke-WslcPart } }
        if ($Part -and $Part.Stevedore) { Invoke-ReclaimPart 'Stevedore images and cache' { Invoke-StevedorePart } }
        if ($Part -and $Part.Wsl) { Invoke-ReclaimPart 'WSL' { Invoke-WslPart -Wsl $Part.Wsl } }
    )
    $after = Get-SystemFreeGb
    foreach ($gap in @(if ($Part) { $Part.Gaps })) { Write-HostMaintenanceMessage "MISSING: $($gap.Missing); fix: $($gap.Fix)" 'Yellow' }
    $verb = if ($Apply) { 'applied' } else { 'report only, nothing deleted' }
    Write-HostMaintenanceMessage ("RESULT: $verb; system drive $before GB -> $after GB free, floor $MinFreeGb GB" + $(if ($open.Count) { '; not done: ' + ($open -join ', ') })) 'Green'
    if ($after -lt $MinFreeGb) {
        Write-HostMaintenanceMessage 'still below the floor; the rest is the owner''s: docs/windows-host-setup.md § Make space for a chain' 'Red'
        return 2
    }
    return [int]($open.Count -gt 0)
}

# Dot-sourced (by the test suite) = definitions only, nothing runs.
if ($MyInvocation.InvocationName -ne '.') {
    if ($LogDir) {
        $null = [IO.Directory]::CreateDirectory($LogDir)
        $null = Start-Transcript -LiteralPath (Join-Path $LogDir 'last-run.log') -Force
    }
    $code = Invoke-HostReclaim -Part $(if (-not $FilesOnly) { Get-HostReclaimPart })
    if ($LogDir) { $null = Stop-Transcript }
    exit $code
}
