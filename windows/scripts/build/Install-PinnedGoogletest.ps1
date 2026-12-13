#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Downloads the pinned googletest source and installs it for consumers (CON335). Used by windows/Dockerfile's final RUN.
param(
    [string]$PinsPath = (Join-Path $PSScriptRoot '../../../linux/scripts/01-core/tool-pins.env'),
    [string]$Destination = 'C:\opt\googletest',
    [string]$TempDir = [IO.Path]::GetTempPath()
)
$ErrorActionPreference = 'Stop'
# The image mounts this script at the root of C:\temp\googletest with its modules under modules\; the repo keeps it in build\, beside ..\modules (NSIS's installer does the same).
$assetRoot = if (Test-Path (Join-Path $PSScriptRoot 'modules')) { $PSScriptRoot } else { Split-Path $PSScriptRoot -Parent }
Import-Module (Join-Path $assetRoot 'modules/WindowsGoogletest.Common.psm1') -Force
$pins = Get-GoogletestPins -PinsPath $PinsPath
$url = "https://github.com/google/googletest/releases/download/v$($pins.Version)/googletest-$($pins.Version).tar.gz"
$archive = Join-Path $TempDir "googletest-$($pins.Version).tar.gz"
# A transient release-CDN error (HTTP 618 in CON335's CI runs) gets two more tries; the SHA-256 check below stays the gate.
for ($attempt = 1; $attempt -le 3; $attempt++) {
    try {
        Invoke-WebRequest -Uri $url -OutFile $archive -UseBasicParsing
        break
    } catch {
        if ($attempt -eq 3) { throw }
        Write-Host "googletest download try $attempt failed ($($_.Exception.Message)); retrying"
        Start-Sleep -Seconds (10 * $attempt)
    }
}
$src = Install-PinnedGoogletestSource -Archive $archive -Version $pins.Version -Sha256 $pins.Sha256 -Destination $Destination
Remove-Item -LiteralPath $archive -Force
Write-Host "OK: googletest $($pins.Version) source at $src"
