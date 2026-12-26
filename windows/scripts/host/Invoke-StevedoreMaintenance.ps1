#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis. SPDX-License-Identifier: MIT
[CmdletBinding()]
param([switch]$Apply, [switch]$Status, [switch]$RecurringOnly, [string]$OneShotApprovalSha256 = '', [string]$OneShotPreviewRunId = '', [ValidateRange(0, 3600)][int]$WaitSeconds = 300)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
try {
    $hasApproval = [bool]($OneShotApprovalSha256 -or $OneShotPreviewRunId)
    Import-Module (Join-Path (Split-Path $PSScriptRoot -Parent) 'modules\WindowsStevedoreDelegation.Task.psm1') -ErrorAction Stop
    if ($Status) {
        if ($Apply -or $RecurringOnly -or $hasApproval) { throw 'Status is read-only and cannot be combined with Apply, RecurringOnly or one-shot approval.' }
        @(Get-DelegatedMaintenanceStatus) | ConvertTo-Json -Depth 12
        exit 0
    }
    if ($RecurringOnly -and -not $Apply) { throw 'RecurringOnly requires Apply.' }
    if ($hasApproval -and (-not $Apply -or $RecurringOnly)) { throw 'One-shot approval requires Apply and cannot be combined with RecurringOnly.' }
    $result = Start-DelegatedMaintenance -Apply:$Apply -RecurringOnly:$RecurringOnly -OneShotApprovalSha256 $OneShotApprovalSha256 -OneShotPreviewRunId $OneShotPreviewRunId -WaitSeconds $WaitSeconds
    $result | ConvertTo-Json -Depth 12
    if ($result.state -eq 'submitted-not-completed') { exit 2 }
    exit $result.raw_exit
} catch { Write-Error ($_ | Out-String); exit 1 }
