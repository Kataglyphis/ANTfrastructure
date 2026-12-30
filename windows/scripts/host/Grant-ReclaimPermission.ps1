#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
    The owner runs this once per host, in a terminal of their own: Claude Code's agents may then free disk space here.
.DESCRIPTION
    An agent never runs it for itself. It adds one text to autoMode.allow in Claude Code's user settings, replaces an
    older version of that text and keeps a copy of the old file. Non-admin; see docs/automatic-reclaim.md § On a new host.
.PARAMETER ReportOnly
    Only say what would change.
#>
[CmdletBinding()]
param([switch]$ReportOnly)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-HostPython {
    <# .SYNOPSIS The command line of a Python that starts; the Microsoft Store's stand-in is on PATH and does not. #>
    foreach ($candidate in @('python'), @('python3'), @('py', '-3'), @('uv', 'run', '--no-project', 'python')) {
        if (-not (Get-Command $candidate[0] -CommandType Application -ErrorAction Ignore)) { continue }
        $probe = @($candidate | Select-Object -Skip 1) + '-c', 'pass'
        & $candidate[0] @probe *> $null
        if ($LASTEXITCODE -eq 0) { return $candidate }
    }
    throw 'no working Python on PATH; docs/windows-host-setup.md § B4 installs one'
}

$python = @(Get-HostPython)
# UTF-8, because redirected output in the code page of Windows cannot hold every user name.
$arguments = @($python | Select-Object -Skip 1) + '-X', 'utf8', (Join-Path $PSScriptRoot '../../../shared/python/grant_reclaim_permission.py')
if ($ReportOnly) { $arguments += '--dry-run' }
& $python[0] @arguments
exit $LASTEXITCODE
