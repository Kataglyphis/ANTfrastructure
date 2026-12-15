#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
Prunes unused regular BuildKit cache to a free-space target; report-only unless -Apply.
#>

[CmdletBinding()]
param(
    # Required: a target is a decision; Clear-DiskSpace's 100 GiB default must not be taken by accident.
    [Parameter(Mandatory)]
    [int]$TargetGiB,

    # Actually prune. Without it this script only reports.
    [switch]$Apply,

    # Transcript and .done marker go here; the default is the ignored repo logs folder.
    [string]$LogDir = (Join-Path $PSScriptRoot '..\..\..\logs\windows-host')
)

$ErrorActionPreference = 'Stop'
$scriptAssetRoot = if (Test-Path (Join-Path $PSScriptRoot 'modules')) { $PSScriptRoot } else { Split-Path $PSScriptRoot -Parent }
Import-Module (Join-Path $scriptAssetRoot 'modules\WindowsHostMaintenance.Common.psm1') -ErrorAction Stop

function Get-BuildCachePruneArgs {
    # Explicit addresses: a default changed in Clear-DiskSpace must not retarget this prune.
    param([int]$TargetGiB, [switch]$Apply)
    if ($TargetGiB -lt 1 -or $TargetGiB -gt 2097151) { throw "TargetGiB must be 1..2097151, got $TargetGiB" }
    return @{
        StevedoreOnly     = $true
        RegularCache      = $true
        KeepGB            = $TargetGiB
        Apply             = [bool]$Apply
        BuildkitAddress   = 'npipe:////./pipe/buildkitd'
        ContainerdAddress = '\\.\pipe\containerd-containerd'
    }
}

function Get-BuildCachePrunePlan {
    # Least-recently-used first: an estimate, because buildctl makes the final choice.
    param([AllowEmptyCollection()][object[]]$Records, [long]$FreeBytes, [int]$TargetGiB)
    $gapBytes = [math]::Max([long]0, ([long]$TargetGiB * 1GB) - $FreeBytes)
    $candidates = @($Records | Where-Object {
            $_.recordType -eq 'regular' -and $_.shared -eq $false -and $_.inUse -eq $false
        } | Sort-Object { if ($_.lastUsedAt) { [datetimeoffset]$_.lastUsedAt } else { [datetimeoffset]::MinValue } })
    $selected = @()
    $sumBytes = [long]0
    foreach ($candidate in $candidates) {
        if ($sumBytes -ge $gapBytes) { break }
        $selected += $candidate
        $sumBytes += [long]$candidate.size
    }
    return [pscustomobject]@{ GapBytes = $gapBytes; Selected = $selected; SelectedBytes = $sumBytes; Enough = ($sumBytes -ge $gapBytes) }
}

function Write-BuildCachePrunePlan {
    param($Plan, [long]$FreeBytes, [int]$TargetGiB)
    Write-Host ('free on C: {0} GiB; target {1} GiB; gap {2} GiB' -f ([math]::Round($FreeBytes / 1GB, 2)), $TargetGiB, ([math]::Round($Plan.GapBytes / 1GB, 2)))
    Write-Host ('estimate: {0} unused regular record(s), {1} GiB; closes the gap: {2}' -f $Plan.Selected.Count, ([math]::Round($Plan.SelectedBytes / 1GB, 2)), $Plan.Enough)
    $Plan.Selected | Select-Object @{ n = 'GiB'; e = { [math]::Round($_.size / 1GB, 2) } }, lastUsedAt, usageCount, id, description |
        Format-Table -AutoSize | Out-String | Write-Host
    Write-Host 'buildctl makes the final choice; Clear-DiskSpace runs next, and only -Apply deletes.'
}

$splat = Get-BuildCachePruneArgs -TargetGiB $TargetGiB -Apply:$Apply
$mode = if ($Apply) { 'apply' } else { 'preview' }
$logFile = Join-Path $LogDir "build-cache-prune-$mode.txt"
$doneFile = "$logFile.done"
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
Remove-Item -LiteralPath $doneFile -ErrorAction SilentlyContinue
$status = 'interrupted'
Start-Transcript -Path $logFile -Force | Out-Null
try {
    $buildctl = Join-Path $env:ProgramFiles 'Stevedore\bin\buildctl.exe'
    $records = Get-BuildkitUsageRecords -Buildctl $buildctl -Address $splat.BuildkitAddress
    $freeBytes = [long](Get-PSDrive -Name C).Free
    $plan = Get-BuildCachePrunePlan -Records $records -FreeBytes $freeBytes -TargetGiB $TargetGiB
    Write-BuildCachePrunePlan -Plan $plan -FreeBytes $freeBytes -TargetGiB $TargetGiB
    & (Join-Path $PSScriptRoot 'Clear-DiskSpace.ps1') @splat
    $status = 'ok'
} catch {
    $status = "ABORTED: $($_.Exception.Message)"
    Write-Host $status
    throw
} finally {
    Stop-Transcript | Out-Null
    Set-Content -LiteralPath $doneFile -Value "$mode $status $(Get-Date -Format o)"
}
