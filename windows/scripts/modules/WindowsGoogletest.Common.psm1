#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# googletest's pinned source for a consumer's offline FetchContent (CON335): the Windows twin of install-pinned-dev-tools.sh.

Import-Module (Join-Path $PSScriptRoot 'WindowsScripts.Shared.psm1') -Force

function Get-GoogletestPins {
    param([Parameter(Mandatory)][string]$PinsPath)
    [pscustomobject]@{
        Version = Get-ANTfrastructurePin -Name GOOGLETEST_VERSION -VersionsEnvPath $PinsPath
        Sha256  = Get-ANTfrastructurePin -Name GOOGLETEST_SHA256 -VersionsEnvPath $PinsPath
    }
}

function Install-PinnedGoogletestSource {
    param(
        # googletest-<version>.tar.gz, already downloaded.
        [Parameter(Mandatory)][string]$Archive,
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string]$Sha256,
        # <Destination>\src holds the project, <Destination>\VERSION its version, as on Linux.
        [Parameter(Mandatory)][string]$Destination
    )
    if (-not (Test-FileSha256 -Path $Archive -Expected $Sha256)) {
        $actual = (Get-FileHash -Algorithm SHA256 -LiteralPath $Archive).Hash
        throw "googletest archive $Archive has SHA-256 $actual, the pin is $Sha256"
    }
    if (Test-Path -LiteralPath $Destination) { Remove-Item -LiteralPath $Destination -Recurse -Force }
    $src = Join-Path $Destination 'src'
    New-Item -ItemType Directory -Path $src -Force | Out-Null
    Invoke-SystemTarExtract -Archive $Archive -Destination $src -StripComponents 1
    $cmake = Join-Path $src 'CMakeLists.txt'
    $header = Join-Path $src 'googletest/include/gtest/gtest.h'
    if (-not (Test-Path -LiteralPath $cmake) -or -not (Test-Path -LiteralPath $header)) {
        throw "googletest-$Version holds no CMake project with gtest/gtest.h"
    }
    Set-Content -LiteralPath (Join-Path $Destination 'VERSION') -Value $Version
    return $src
}

Export-ModuleMember -Function Get-GoogletestPins, Install-PinnedGoogletestSource
