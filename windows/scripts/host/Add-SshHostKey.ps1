#requires -Version 5.1
# No pwsh-7 version directive and no pwsh-7 syntax: a new Windows host has Windows PowerShell 5.1 only.
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Lets this machine's SSH key into another host once, so later runs need no password: see docs/ssh-host-keys.md

[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$HostName,
    # The login name; a Microsoft account's mail address works.
    [Parameter(Mandatory)][string]$User,
    [ValidateSet('windows', 'linux')][string]$System = 'windows',
    [string]$PublicKey = (Join-Path $env:USERPROFILE '.ssh\id_ed25519.pub')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-PublicKey {
    param([string]$Path)
    # The key goes into a remote command, so nothing but a plain key line may pass.
    $line = ([string](Get-Content -LiteralPath $Path -TotalCount 1)).Trim()
    if ($line -notmatch '^(ssh|ecdsa|sk)-[A-Za-z0-9@.-]+ [A-Za-z0-9+/=]+( [A-Za-z0-9@._-]+)?$') { throw "$Path is no public key" }
    return $line
}

function Get-WindowsKeyScript {
    param([string]$Key)
    # sshd reads an administrator's keys only from ProgramData, and only when nobody else may write the file.
    return @"
`$ErrorActionPreference = 'Stop'
`$key = '$Key'
`$me = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
`$admin = `$me.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
`$file = if (`$admin) { "`$env:ProgramData\ssh\administrators_authorized_keys" } else { "`$env:USERPROFILE\.ssh\authorized_keys" }
`$null = New-Item -ItemType Directory -Force -Path (Split-Path `$file)
`$known = if (Test-Path `$file) { @(Get-Content `$file) } else { @() }
if (`$known -notcontains `$key) { [IO.File]::WriteAllLines(`$file, [string[]](`$known + `$key)) }
if (`$admin) { `$null = icacls `$file /inheritance:r /grant '*S-1-5-32-544:F' '*S-1-5-18:F' }
"Key is in `$file"
"@
}

$key = Get-PublicKey -Path $PublicKey
$ssh = Join-Path $env:SystemRoot 'System32\OpenSSH\ssh.exe'
if ($System -eq 'windows') {
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes((Get-WindowsKeyScript -Key $key)))
    $command = "powershell -NoProfile -EncodedCommand $encoded"
} else {
    $command = "umask 077; mkdir -p ~/.ssh; if ! grep -qxF '$key' ~/.ssh/authorized_keys 2>/dev/null; then echo '$key' >> ~/.ssh/authorized_keys; fi"
}
Write-Host "Type the password of $User on $HostName once."
& $ssh -l $User $HostName $command
if ($LASTEXITCODE) { throw "The key was not added: ssh exit code $LASTEXITCODE" }
& $ssh -o BatchMode=yes -l $User $HostName hostname
if ($LASTEXITCODE) { throw 'The key was added, but the login without a password still fails.' }
Write-Host 'DONE. This machine now logs in without a password.'
