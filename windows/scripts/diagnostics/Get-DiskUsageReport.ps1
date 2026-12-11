# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT

#requires -Version 7.0

<#
.SYNOPSIS
    Read-only report of where the space on a Windows system drive goes. Deletes nothing.

.DESCRIPTION
    Answers "where is the space" in one pass: drive totals (used vs. the sum of what can be seen),
    the top folders of the system drive, the user profile and the build/container stores, the
    containerd and Docker store sizes, shadow-copy usage and the WinSxS analysis. Run it as
    Administrator to see the protected trees (ProgramData, System Volume Information, WinSxS);
    without elevation those rows print as 0 or as an access hint.

    Reclaiming is a separate, sanctioned step: windows/scripts/host/Clear-DiskSpace.ps1, dry by
    default. See docs/windows-disk-usage.md for the procedure and the protected roots.

    The DISM WinSxS analysis is the only slow step (several minutes). Skip it with -SkipDism.
.PARAMETER OutFile
    Also write the report to this file (UTF-8). Default: print to the console only.
.PARAMETER Top
    Rows per table (default 15).
.PARAMETER SkipDism
    Skip the WinSxS analysis (DISM), which can take 15 to 30 minutes on a full component store.
#>

param(
    [string]$OutFile,
    [int]$Top = 15,
    [switch]$SkipDism
)

$ErrorActionPreference = 'Continue'
$script:lines = [System.Collections.Generic.List[string]]::new()

function Add-Line([string]$text) {
    $script:lines.Add($text)
    Write-Host $text
}

function Get-FolderGB([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    $sum = (Get-ChildItem -LiteralPath $path -Recurse -File -Force -ErrorAction SilentlyContinue |
        Measure-Object Length -Sum).Sum
    return [math]::Round(([double]$sum) / 1GB, 1)
}

function Show-Children([string]$path, [string]$title) {
    Add-Line ""
    Add-Line "== $title"
    if (-not (Test-Path -LiteralPath $path)) { Add-Line "  (nicht vorhanden: $path)"; return }
    $rows = Get-ChildItem -LiteralPath $path -Force -ErrorAction SilentlyContinue | ForEach-Object {
        [pscustomobject]@{ GB = Get-FolderGB $_.FullName; Path = $_.FullName }
    } | Where-Object { $null -ne $_.GB } | Sort-Object GB -Descending | Select-Object -First $Top
    if (-not $rows) { Add-Line "  (keine Daten lesbar)"; return }
    foreach ($r in $rows) { Add-Line ("  {0,9:N1} GB  {1}" -f $r.GB, $r.Path) }
}

$elevated = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)

Add-Line "Speicherbericht $(Get-Date -Format s)  (Administrator: $elevated)"

# 1. Drive totals and how much of "used" the folder walk below can explain
$drive = Get-PSDrive C
$usedGB = [math]::Round($drive.Used / 1GB, 1)
Add-Line ""
Add-Line ("== Laufwerk C: gesamt {0:N1} GB, belegt {1:N1} GB, frei {2:N1} GB" -f (($drive.Used + $drive.Free) / 1GB), $usedGB, ($drive.Free / 1GB))

# 2. Top-level folders of the system drive
Show-Children 'C:\' 'Hauptordner auf C:'

# 3. User profile, per folder, and the two big app stores in AppData
Show-Children "$env:USERPROFILE" 'Benutzerprofil'
Show-Children "$env:USERPROFILE\AppData\Local" 'AppData\Local'

# 4. Container stores: the usual suspects for silent growth on a build host
Show-Children 'C:\ProgramData' 'ProgramData'
if (Test-Path 'C:\ProgramData\containerd') { Show-Children 'C:\ProgramData\containerd\root' 'containerd\root (Snapshotter, Content)' }
if (Test-Path 'C:\ProgramData\docker') { Add-Line ""; Add-Line ("== C:\ProgramData\docker: {0} GB" -f (Get-FolderGB 'C:\ProgramData\docker')) }

# 5. Virtual disks: a VHDX never shrinks by itself after files are deleted
Add-Line ""
Add-Line "== VHDX-Dateien (WSL, Rancher, wslc)"
Get-ChildItem "$env:USERPROFILE\AppData\Local\wsl", "$env:USERPROFILE\AppData\Local\wslc",
    "$env:USERPROFILE\AppData\Local\rancher-desktop" -Recurse -File -Filter *.vhdx -ErrorAction SilentlyContinue |
    ForEach-Object { Add-Line ("  {0,9:N1} GB  {1}" -f ($_.Length / 1GB), $_.FullName) }

# 6. Shadow copies and restore points (the storage limit is not the usage)
Add-Line ""
Add-Line "== Schattenkopien (belegt vs. Limit)"
if ($elevated) { (vssadmin list shadowstorage 2>&1) | ForEach-Object { Add-Line "  $_" } }
else { Add-Line "  nur mit Administrator lesbar" }

# 7. WinSxS: the actual size and how much DISM says is reclaimable (analysis only)
Add-Line ""
Add-Line "== WinSxS (DISM-Analyse, nur lesend)"
if ($SkipDism) { Add-Line "  uebersprungen (-SkipDism)" }
elseif (-not $elevated) { Add-Line "  nur mit Administrator moeglich" }
else {
    Dism /Online /Cleanup-Image /AnalyzeComponentStore 2>&1 |
        Where-Object { $_ -match 'Gr|Komponentenspeicher|Freigegeben|Sicherungen|Empfohlen|empfohlen|Anzahl|Size|Shared|Backup|Recommended' } |
        ForEach-Object { Add-Line "  $_" }
}

# 8. Docker: a broken build-cache entry makes `docker system df` fail; say so instead of hiding it
Add-Line ""
Add-Line "== Docker"
if (Get-Command docker -ErrorAction SilentlyContinue) {
    $df = docker system df 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0 -or $df -match 'Error') { Add-Line "  docker system df fehlgeschlagen: $($df.Trim())" }
    else { Add-Line $df.TrimEnd() }
} else { Add-Line "  docker nicht im PATH" }

Add-Line ""
Add-Line "Fertig. Nichts wurde veraendert."

if ($OutFile) {
    $script:lines | Set-Content -LiteralPath $OutFile -Encoding UTF8
    Write-Host "Geschrieben: $OutFile" -ForegroundColor Green
}
