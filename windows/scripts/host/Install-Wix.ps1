#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
    Installs the WiX that versions.env pins, with its UI and firewall extensions, and names it in WIX for a job's next steps.
.DESCRIPTION
    For a Windows runner; the family image has the same WiX. It needs a .NET SDK.
.PARAMETER Destination
    The folder for the tool, which holds no WiX yet.
#>
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Destination)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot '..\modules\WindowsScripts.Shared.psm1') -DisableNameChecking

$version = Get-ANTfrastructurePin -Name 'WIX_VERSION'
# Each major has an EULA of its own, and accepting one is the owner's decision (docs/dependency-fleet-and-sources.md).
if ($version -notmatch '^7\.') { throw "WiX $version needs the owner's decision on its EULA; only wix7's was accepted" }

dotnet tool install --tool-path $Destination wix --version $version
$wix = Join-Path $Destination 'wix'
& $wix eula accept wix7
& $wix extension add --global "WixToolset.UI.wixext/$(Get-ANTfrastructurePin -Name 'WIX_UI_EXT_VERSION')"
& $wix extension add --global "WixToolset.Firewall.wixext/$(Get-ANTfrastructurePin -Name 'WIX_FIREWALL_EXT_VERSION')"
if ($env:GITHUB_ENV) { Add-Content -LiteralPath $env:GITHUB_ENV -Value "WIX=$Destination" }
