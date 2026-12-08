#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Downloads the pinned googletest source and installs it for consumers (CON335). Used by windows/Dockerfile's final RUN.
param(
    [string]$PinsPath = (Join-Path $PSScriptRoot '..\..\..\linux\scripts\01-core\tool-pins.env'),
    [string]$Destination = 'C:\opt\googletest',
    [string]$TempDir = [IO.Path]::GetTempPath()
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..\modules\WindowsGoogletest.Common.psm1') -Force
$pins = Get-GoogletestPins -PinsPath $PinsPath
$url = "https://github.com/google/googletest/releases/download/v$($pins.Version)/googletest-$($pins.Version).tar.gz"
$archive = Join-Path $TempDir "googletest-$($pins.Version).tar.gz"
Invoke-WebRequest -Uri $url -OutFile $archive -UseBasicParsing
$src = Install-PinnedGoogletestSource -Archive $archive -Version $pins.Version -Sha256 $pins.Sha256 -Destination $Destination
Remove-Item -LiteralPath $archive -Force
Write-Host "OK: googletest $($pins.Version) source at $src"
