#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
    Installs every MSI and NSIS setup in a folder, grades the installed binaries, runs a command there, and removes each.
.DESCRIPTION
    Runs on a throwaway Windows only; see docs/windows-installed-package-check.md.
.PARAMETER Path
    The folder with the finished packages. One without an installer passes, unless a -Command waits for it.
.PARAMETER Arch
    The machine every installed .exe, .dll and .pyd must be built for: amd64 or arm64.
.PARAMETER Command
    PowerShell that runs in each install folder. Assert-InstalledProgram is loaded for it.
#>
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Arch, [string]$Command = '')

$ErrorActionPreference = 'Stop'
# Every native command in -Command counts, not just the last one.
$PSNativeCommandUseErrorActionPreference = $true
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot '..\modules\WindowsPackageInstall.Common.psm1') -DisableNameChecking

$check = {
    param($root)
    & (Join-Path $PSScriptRoot 'Test-TargetArch.ps1') -Path $root -Arch $Arch
    if (-not $Command) { return }
    Push-Location -LiteralPath $root
    try { & ([scriptblock]::Create($Command)) } finally { Pop-Location }
}

$installers = @(Get-ChildItem -Path $Path -File -ErrorAction SilentlyContinue | Where-Object Extension -In '.msi', '.exe')
if ($installers.Count -eq 0) {
    if ($Command) { throw "no MSI and no setup .exe in $Path, so nothing ran: $Command" }
    Write-Host "No MSI and no setup .exe in $Path."
}
foreach ($installer in $installers) {
    if ($installer.Extension -eq '.msi') { Assert-MsiInstall -Msi $installer.FullName -Check $check }
    else { Assert-NsisInstall -Setup $installer.FullName -Check $check }
}
