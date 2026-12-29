#requires -Version 7.0
<#
.SYNOPSIS
    Frees C: for the Windows chain through the sanctioned reclaim script, then checks the preflight floor.
.DESCRIPTION
    Calls Clear-DiskSpace.ps1 (report by default, -Apply to delete) and prints C: free space before and
    after. It deletes nothing itself. Exits 2 when C: is still below the floor, which is the chain's preflight
    gate (100 GB). Not covered: Docker husk folders that Clear-DiskSpace.ps1 skips as junctions; those stay an
    owner action (windows-host-setup.md § Make space for a chain).
.PARAMETER Apply
    Delete what Clear-DiskSpace.ps1 lists. Needs an elevated shell.
.PARAMETER MinFreeGb
    The chain's preflight floor on C:. Lowering it is a gate change, not a fix.
#>
[CmdletBinding()]
param(
    [switch]$Apply,
    [int]$MinFreeGb = 100
)

$ErrorActionPreference = 'Stop'
$principal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
$elevated = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if ($Apply -and -not $elevated) {
    throw 'Free-BuildDiskSpace: -Apply needs an elevated shell (the daemon levers need admin).'
}

function Get-CFreeGb { [math]::Round((Get-PSDrive -Name C).Free / 1GB, 1) }

Write-Host "C: free before: $(Get-CFreeGb) GB (floor $MinFreeGb GB, elevated: $elevated)"
$reclaim = Join-Path $PSScriptRoot 'Clear-DiskSpace.ps1'
if ($Apply) { & $reclaim -Apply } else { & $reclaim }
$after = Get-CFreeGb
Write-Host "C: free after: $after GB"
if ($after -lt $MinFreeGb) {
    Write-Host "C: still below $MinFreeGb GB; the chain preflight will refuse. Owner action needed: windows-host-setup.md § Make space for a chain."
    exit 2
}
Write-Host "C: at or above $MinFreeGb GB; the chain can start."
