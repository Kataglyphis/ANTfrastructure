#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
    Keeps this user's native sccache server on disk -> S3, and on disk alone while the bucket is away. Non-admin and idempotent.
.DESCRIPTION
    Without a switch it starts the server, or moves it to the levels that answer now. The key comes from the
    KATAGLYPHIS_SCCACHE_S3_* settings and reaches the server process alone. docs/sccache-standard.md § Native builds on the host
.PARAMETER Install
    Writes the disk-only config and registers the check at logon and every 5 minutes.
.PARAMETER Unregister
    Removes the task, the installed copy and the config this script wrote; the cache directory stays.
#>
[CmdletBinding(DefaultParameterSetName = 'Ensure')]
param(
    [Parameter(ParameterSetName = 'Install', Mandatory)][switch]$Install,
    [Parameter(ParameterSetName = 'Unregister', Mandatory)][switch]$Unregister,
    [Parameter(ParameterSetName = 'Status', Mandatory)][switch]$Status,
    [Parameter(ParameterSetName = 'Install')][ValidateRange(1, 1024)][int]$CacheGiB = 30,
    [string]$CacheDir = (Join-Path $env:LOCALAPPDATA 'Mozilla\sccache\cache'),
    [string]$ConfigPath = (Join-Path $env:APPDATA 'Mozilla\sccache\config\config'),
    [string]$PayloadRoot = (Join-Path $env:LOCALAPPDATA 'ANTfrastructure\sccache-server')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# The installed copy keeps the module beside it, so a branch switch in the checkout cannot break the task.
$module = Join-Path (Split-Path $PSScriptRoot -Parent) 'modules\WindowsScripts.Shared.psm1'
if (-not (Test-Path -LiteralPath $module)) { $module = Join-Path $PSScriptRoot 'WindowsScripts.Shared.psm1' }
Import-Module $module -Force -DisableNameChecking

$taskName = 'ANTfrastructure-SccacheServer'
$mark = '# written by Set-SccacheHostServer.ps1'
$port = if ($env:SCCACHE_SERVER_PORT) { [int]$env:SCCACHE_SERVER_PORT } else { 4226 }

function Get-SccacheServerStat {
    # $null without a listening server: asking sccache itself would start one.
    if (-not (Test-UrlPortOpen "http://127.0.0.1:$port" -TimeoutMs 500)) { return $null }
    $json = & sccache --show-stats --stats-format json 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $json) { return $null }
    return ($json | ConvertFrom-Json).stats
}

function Get-SccacheServerLevel {
    # none, disk, s3, or other for a server on a backend this script does not set, such as WebDAV.
    $stats = Get-SccacheServerStat
    if ($null -eq $stats) { return 'none' }
    switch -Regex ("$($stats.multi_level.name)") {
        '\(s3\)' { return 's3' }
        '\(disk\)' { return 'disk' }
    }
    return 'other'
}

function Test-SccacheServerIdle {
    # No compile arrived for 2 s, so a restart interrupts nobody.
    $before = (Get-SccacheServerStat)?.compile_requests
    Start-Sleep -Seconds 2
    return $before -eq (Get-SccacheServerStat)?.compile_requests
}

function Get-WantedS3Setting {
    if ((Get-HostSettingValue 'KATAGLYPHIS_SCCACHE_S3') -in '0', 'off', 'false', 'no') { return [ordered]@{} }
    # Three tries: a WireGuard re-handshake drops a single one.
    return Get-HostSccacheS3Setting -Tries 3 -Fallback 'the server runs on disk alone'
}

function Start-SccacheHostServer([System.Collections.IDictionary]$S3 = @{}) {
    & sccache --stop-server *> $null
    # $null removes the variable for the server: a set WebDAV endpoint would add a level.
    $serverEnv = @{ SCCACHE_WEBDAV_ENDPOINT = $null }
    foreach ($name in $S3.Keys) { $serverEnv[$name] = $S3[$name] }
    $serverEnv['SCCACHE_DIR'] = $CacheDir
    $serverEnv['SCCACHE_IDLE_TIMEOUT'] = '0'
    $serverEnv['SCCACHE_MULTILEVEL_CHAIN'] = if ($S3.Count) { 'disk,s3' } else { 'disk' }
    return Invoke-WithProcessEnvironment -Environment $serverEnv -ScriptBlock { & sccache --start-server *> $null; $LASTEXITCODE -eq 0 }
}

function Invoke-SccacheServerCheck {
    if (-not (Get-Command sccache -ErrorAction Ignore)) { throw 'sccache is not on PATH; run Install-NewHost.ps1 first.' }
    $s3 = Get-WantedS3Setting
    $want = if ($s3.Count) { 's3' } else { 'disk' }
    $have = Get-SccacheServerLevel
    if ($have -eq $want) { Write-Host "sccache server: $have, unchanged"; return }
    # Gaining S3 can wait for a quiet moment; losing it cannot, since every miss then waits about 30 s for the bucket.
    if ($have -in 'disk', 'other' -and -not (Test-SccacheServerIdle)) {
        Write-Host "sccache server: $have, busy; it moves to $want at the next check"
        return
    }
    if (-not (Start-SccacheHostServer $s3)) {
        if ($want -eq 'disk') { throw 'the sccache server did not start' }
        Write-Warning 'the server did not start with the S3 level; starting it on disk alone'
        $want = 'disk'
        if (-not (Start-SccacheHostServer)) { throw 'the sccache server did not start' }
    }
    Write-Host "sccache server: $have -> $want"
}

function Test-OwnConfig { return (Test-Path -LiteralPath $ConfigPath) -and (Get-Content -LiteralPath $ConfigPath -Raw).Contains($mark) }

function Write-SccacheConfig {
    if ((Test-Path -LiteralPath $ConfigPath) -and -not (Test-OwnConfig)) {
        Write-Warning "$ConfigPath is not this script's, so it stays as it is"
        return
    }
    $null = New-Item -ItemType Directory -Force -Path (Split-Path $ConfigPath)
    # Disk alone: a client starts a server from this file, where SCCACHE_WEBDAV_ENDPOINT would win without a chain and an absent bucket fails every compile. 30 s: a busy host's start passes the 10 s default.
    Set-Content -LiteralPath $ConfigPath -Encoding utf8NoBOM -Value @(
        $mark, 'server_startup_timeout_ms = 30000', '', '[cache.multilevel]', 'chain = ["disk"]', '', '[cache.disk]', "dir = '$CacheDir'", "size = $([long]$CacheGiB * 1GB)")
}

function Register-SccacheServerTask {
    $null = New-Item -ItemType Directory -Force -Path $PayloadRoot
    Copy-Item -LiteralPath $PSCommandPath, $module -Destination $PayloadRoot -Force
    $pwsh = (Get-Command pwsh.exe -CommandType Application | Select-Object -First 1).Source
    $script = Join-Path $PayloadRoot (Split-Path $PSCommandPath -Leaf)
    # conhost --headless: -WindowStyle Hidden still flashes a console, here every 5 minutes.
    $action = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\conhost.exe" -Argument "--headless `"$pwsh`" -NoProfile -NonInteractive -File `"$script`""
    $triggers = (New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"), (New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 5))
    Register-HostUserTask -Name $taskName -Action $action -Trigger $triggers -TimeLimit (New-TimeSpan -Minutes 3) `
        -Description 'Keeps the sccache server on disk and S3; see docs/sccache-standard.md.'
}

switch ($PSCmdlet.ParameterSetName) {
    'Status' { Write-Host "server: $(Get-SccacheServerLevel)" }
    'Install' {
        Write-SccacheConfig
        Register-SccacheServerTask
        Invoke-SccacheServerCheck
        Write-Host "installed: $taskName runs at logon and every 5 minutes; the server runs on: $(Get-SccacheServerLevel)"
    }
    'Unregister' {
        if (Get-ScheduledTask -TaskName $taskName -ErrorAction Ignore) { Unregister-ScheduledTask -TaskName $taskName -Confirm:$false }
        if (Test-OwnConfig) { Remove-Item -LiteralPath $ConfigPath }
        if (Test-Path -LiteralPath $PayloadRoot) { Remove-Item -LiteralPath $PayloadRoot -Recurse -Force }
        & sccache --stop-server *> $null
        Write-Host "removed $taskName; the cache in $CacheDir stays"
    }
    default { Invoke-SccacheServerCheck }
}
