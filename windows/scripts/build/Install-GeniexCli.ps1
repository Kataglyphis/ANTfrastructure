#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Fetches the pinned GenieX Windows ARM64 setup and its notices, checks each SHA-256, installs the CLI silently and copies LICENSE and NOTICE beside it (CON301). The setup is an arm64 binary: it runs on an arm64 Windows device, not in an amd64 container.
param(
    [string]$PinsPath = (Join-Path $PSScriptRoot '..\..\..\linux\scripts\01-core\tool-pins.env'),
    [string]$Destination = 'C:\geniex',
    [string]$TempDir = [IO.Path]::GetTempPath()
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..\modules\WindowsGeniex.Common.psm1') -Force
$pins = Get-GeniexPins -PinsPath $PinsPath
$urls = Get-GeniexUrls -Version $pins.Version
$setup = Join-Path $TempDir "geniex-cli-setup-windows-arm64-$($pins.Version).exe"
$license = Join-Path $TempDir 'geniex-LICENSE'
$notice = Join-Path $TempDir 'geniex-NOTICE'
Invoke-WebRequest -Uri $urls.Setup -OutFile $setup -UseBasicParsing
Invoke-WebRequest -Uri $urls.License -OutFile $license -UseBasicParsing
Invoke-WebRequest -Uri $urls.Notice -OutFile $notice -UseBasicParsing
$exe = Install-GeniexCliSetup -Setup $setup -Sha256 $pins.SetupSha256 -Version $pins.Version -Destination $Destination
Copy-GeniexNotices -Destination $Destination -License $license -LicenseSha256 $pins.LicenseSha256 -Notice $notice -NoticeSha256 $pins.NoticeSha256
Remove-Item -LiteralPath $setup, $license, $notice -Force
Write-Host "OK: GenieX CLI $($pins.Version) at $exe, notices in $Destination"
