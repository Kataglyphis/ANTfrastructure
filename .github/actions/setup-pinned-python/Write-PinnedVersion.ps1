#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Writes the Python minor and the uv version that a versions.env pins as step outputs; a missing file or pin throws.

[CmdletBinding()]
param(
    # Empty: the versions.env of the hub checkout this script came with.
    [string]$VersionsEnv = '',
    [Parameter(Mandatory)][string]$OutputFile
)
$ErrorActionPreference = 'Stop'

if (-not $VersionsEnv) { $VersionsEnv = Join-Path $PSScriptRoot '../../../linux/scripts/01-core/versions.env' }
if (-not (Test-Path -LiteralPath $VersionsEnv -PathType Leaf)) {
    throw "setup-pinned-python: no file $VersionsEnv; a submodule's needs a checkout with submodules"
}
$pins = Get-Content -Raw -LiteralPath $VersionsEnv
$python = [regex]::Match($pins, '(?m)^PYTHON_VERSION=(\d+\.\d+)\.').Groups[1].Value
$uv = [regex]::Match($pins, '(?m)^UV_VERSION=(\S+)').Groups[1].Value
# With an empty version, setup-python keeps the runner's Python and setup-uv takes the newest uv.
if (-not $python -or -not $uv) { throw "setup-pinned-python: $VersionsEnv lacks PYTHON_VERSION or UV_VERSION" }
Write-Host "Python $python and uv $uv, from $VersionsEnv"
Add-Content -LiteralPath $OutputFile -Value @("version=$python", "uv-version=$uv")
