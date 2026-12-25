#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
    Installs this user's daily GitHub cleanup task, which deletes with the login of the GitHub CLI. Non-admin and idempotent.
.PARAMETER At
    The daily start time; a missed start is caught up.
#>
[CmdletBinding()]
param(
    [ValidatePattern('^\d{2}:\d{2}$')][string]$At = '05:15',
    [string]$PayloadRoot = (Join-Path $env:LOCALAPPDATA 'ANTfrastructure\github-cleanup')
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Assert-GithubLogin {
    & gh auth token *> $null
    if ($LASTEXITCODE -ne 0) { throw 'The GitHub CLI has no login; run: gh auth login' }
}

function Copy-CleanupPayload {
    # A copy, so the task does not depend on the branch this checkout is on.
    param([string]$Source, [string]$Root)
    $null = New-Item -ItemType Directory -Force -Path $Root
    foreach ($name in 'github_cleanup.py', 'develop_red.py') {
        Copy-Item -LiteralPath (Join-Path $Source $name) -Destination $Root -Force
    }
}

function Get-CleanupTaskArgument {
    param([string]$Python, [string]$Root)
    $run = "& '$Python' '$Root\github_cleanup.py' --apply *> '$Root\last-run.log'; exit `$LASTEXITCODE"
    return "-NoProfile -NonInteractive -WindowStyle Hidden -Command `"$run`""
}

Import-Module (Join-Path $PSScriptRoot '..\modules\WindowsScripts.Shared.psm1') -Force
Assert-GithubLogin
Copy-CleanupPayload -Source (Join-Path $PSScriptRoot '..\..\..\linux\scripts') -Root $PayloadRoot
$program = @{}
foreach ($name in 'python', 'pwsh') { $program[$name] = (Get-Command "$name.exe" -CommandType Application | Select-Object -First 1).Source }
$taskName = 'ANTfrastructure GitHub cleanup'
$action = New-ScheduledTaskAction -Execute $program.pwsh -Argument (Get-CleanupTaskArgument -Python $program.python -Root $PayloadRoot)
Register-HostUserTask -Name $taskName -Action $action -Trigger (New-ScheduledTaskTrigger -Daily -At $At) `
    -TimeLimit (New-TimeSpan -Hours 3) -Description 'Deletes old runs, artifacts, caches and merged branches; see docs/github-cleanup.md.'
Write-Host "== $taskName runs daily at $At; its log is $PayloadRoot\last-run.log" -ForegroundColor Green
