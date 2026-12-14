#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Harness-style, so the Linux mutation shards, which carry no Pester, can run the recipes that name it.

$modDir = Join-Path (Get-RepoRoot) 'windows/scripts/modules'
Import-Module (Join-Path $modDir 'WindowsScripts.Shared.psm1') -Force -DisableNameChecking
Import-Module (Join-Path $modDir 'WindowsBuild.Common.psm1') -Force -DisableNameChecking
Import-Module (Join-Path $modDir 'WindowsWebDav.Common.psm1') -Force -DisableNameChecking

$script:WebDavNames = @('WEBDAV_HOSTNAME', 'WEB_DAV_HOSTNAME', 'WEBDAV_USERNAME', 'WEB_DAV_USERNAME', 'WEBDAV_PASSWORD',
    'WEB_DAV_PASSWORD', 'REMOTE_BASE_PATH', 'WEB_DAV_REMOTE_BASE_PATH', 'WEBDAV_LOCAL_BASE_PATH', 'WEB_DAV_LOCAL_BASE_PATH')

# Every WebDAV name is set or cleared, so a value from the runner's own environment never leaks into a case.
function script:Get-WebDavEnvironmentSummary([hashtable]$Values) {
    $vars = @{}
    foreach ($name in $script:WebDavNames) { $vars[$name] = $Values[$name] }
    return Invoke-WithEnv $vars {
        $settings = Get-WebDavEnvironmentSettings -WorkspacePath 'C:\ws'
        if ($null -eq $settings) { '<null>' } else { "$($settings.Host)|$($settings.User)|$($settings.Pass)|$($settings.Remote)|$($settings.Local)" }
    }
}

Describe 'Get-WebDavEnvironmentSettings' {
    It 'prefers each WEBDAV_* variable to its WEB_DAV_* spelling, and defaults the local folder to the workspace' {
        Assert-Equal 'h1|u2|p2|r1|C:\ws' (Get-WebDavEnvironmentSummary @{ WEBDAV_HOSTNAME = 'h1'; WEB_DAV_HOSTNAME = 'h2'; WEBDAV_USERNAME = ' '
                WEB_DAV_USERNAME = 'u2'; WEB_DAV_PASSWORD = 'p2'; REMOTE_BASE_PATH = 'r1'; WEB_DAV_REMOTE_BASE_PATH = 'r2' }) 'WEBDAV_* first, blank skipped'
        Assert-Equal 'h2|u1|p1|r2|D:\a' (Get-WebDavEnvironmentSummary @{ WEB_DAV_HOSTNAME = 'h2'; WEBDAV_USERNAME = 'u1'; WEBDAV_PASSWORD = 'p1'
                WEB_DAV_REMOTE_BASE_PATH = 'r2'; WEBDAV_LOCAL_BASE_PATH = 'D:\a'; WEB_DAV_LOCAL_BASE_PATH = 'D:\b' }) 'WEB_DAV_* as fallback'
    }

    It 'returns $null when the host, user, password or remote is blank' {
        $full = @{ WEBDAV_HOSTNAME = 'h'; WEBDAV_USERNAME = 'u'; WEBDAV_PASSWORD = 'p'; REMOTE_BASE_PATH = 'r' }
        Assert-Equal 'h|u|p|r|C:\ws' (Get-WebDavEnvironmentSummary $full) 'every value set'
        foreach ($blank in 'WEBDAV_HOSTNAME', 'WEBDAV_USERNAME', 'WEBDAV_PASSWORD', 'REMOTE_BASE_PATH') {
            $values = $full.Clone()
            $values[$blank] = ' '
            Assert-Equal '<null>' (Get-WebDavEnvironmentSummary $values) "$blank is blank"
        }
    }
}
