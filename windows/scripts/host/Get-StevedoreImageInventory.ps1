#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

<#
.SYNOPSIS
Lists the Stevedore buildkit-namespace images read-only, so an owner can choose what Clear-DiskSpace.ps1 -ImageTag may remove.
#>

[CmdletBinding()]
param(
    [string]$Nerdctl = (Join-Path $env:ProgramFiles 'Stevedore\bin\nerdctl.exe'),
    [string]$Namespace = 'buildkit',
    [string]$ContainerdAddress = '\\.\pipe\containerd-containerd',
    [string]$LogDir = (Join-Path $PSScriptRoot '..\..\..\logs\windows-host')
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$scriptAssetRoot = if (Test-Path (Join-Path $PSScriptRoot 'modules')) { $PSScriptRoot } else { Split-Path $PSScriptRoot -Parent }
Import-Module (Join-Path $scriptAssetRoot 'modules\WindowsHostMaintenance.Common.psm1') -ErrorAction Stop

function Get-StevedoreImageLine {
    param([string]$Nerdctl, [string]$Namespace, [string]$Address)
    $store = New-StevedoreStore -Tool $Nerdctl -Namespace $Namespace -Address $Address
    $format = '{{.Repository}}:{{.Tag}}|{{.ID}}|{{.Size}}|{{.CreatedAt}}'
    $output = Invoke-StevedoreRead -Store $store -Arguments @('images', '--no-trunc', '--format', $format) -FailureMessage 'nerdctl images failed'
    return @($output | ForEach-Object { [string]$_ })
}

# The separator is '|': no image tag can contain it, and a tab would not survive the console table.
function ConvertFrom-NerdctlImageLine {
    param([Parameter(Mandatory)][string]$Line)
    if ($Line -cnotmatch '^(?<tag>[^|]*)\|(?<id>sha256:[0-9a-f]{64})\|(?<size>[^|]*)\|(?<created>(?<stamp>\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2})[^|]*)$') {
        throw "Unexpected nerdctl images line: $Line"
    }
    [pscustomobject]@{
        Tag       = $Matches['tag']
        Dangling  = ($Matches['tag'] -eq '<none>:<none>')
        Id        = $Matches['id']
        Size      = $Matches['size']
        CreatedAt = $Matches['created']
        Created   = [datetime]::ParseExact($Matches['stamp'], 'yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture)
    }
}

function ConvertFrom-NerdctlImageLines {
    param([string[]]$Lines)
    $rows = @($Lines | Where-Object { $_.Trim() } | ForEach-Object { ConvertFrom-NerdctlImageLine -Line $_ })
    return @($rows | Sort-Object -Property Created -Descending)
}

function Write-InventoryTable {
    param([object[]]$Rows, [string]$Namespace)
    $dangling = @($Rows | Where-Object Dangling).Count
    Write-Host "Stevedore namespace '$Namespace': $($Rows.Count) image(s), $dangling untagged (-ImageTag cannot name those). Newest first. Nothing was deleted."
    $Rows | Format-Table Tag, Size, CreatedAt, Id -AutoSize | Out-String -Width 400 | Write-Host
}

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$logFile = Join-Path $LogDir "stevedore-images-$stamp.txt"
$doneFile = "$logFile.done"
$status = 'interrupted'
Start-Transcript -Path $logFile -Force | Out-Null
try {
    if (-not (Test-Elevated)) { throw 'Administrator rights are required: the containerd pipe is closed to non-admins.' }
    $lines = Get-StevedoreImageLine -Nerdctl $Nerdctl -Namespace $Namespace -Address $ContainerdAddress
    $rows = ConvertFrom-NerdctlImageLines -Lines $lines
    Write-InventoryTable -Rows $rows -Namespace $Namespace
    $status = 'ok'
} catch {
    $status = "ABORTED: $($_.Exception.Message)"
    Write-Host $status -ForegroundColor Red
    throw
} finally {
    Stop-Transcript | Out-Null
    Set-Content -LiteralPath $doneFile -Value "$status $(Get-Date -Format o)"
}
