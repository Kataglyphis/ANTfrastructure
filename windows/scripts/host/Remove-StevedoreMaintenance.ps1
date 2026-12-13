#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis. SPDX-License-Identifier: MIT
[CmdletBinding()]
param([switch]$Apply)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path (Split-Path $PSScriptRoot -Parent) 'modules\WindowsStevedoreDelegation.Security.psm1') -ErrorAction Stop
Revoke-DelegatedMaintenance -Apply:$Apply | ConvertTo-Json
exit 0
