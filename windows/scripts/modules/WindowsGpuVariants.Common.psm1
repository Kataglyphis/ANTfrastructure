#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# PowerShell access to shared/contracts/gpu-variants.json; see docs/gpu-hand-receipts.md#the-gpu-variants
Set-StrictMode -Version Latest

function Get-GpuVariant {
    <#
    .SYNOPSIS
        Returns the platform, arch, vendor, image_tag and provider of one GPU variant, and throws for one that no image builds.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Vendor,
        [string]$Platform = 'windows',
        [string]$Arch = 'x64'
    )
    $contract = Join-Path $PSScriptRoot '../../../shared/contracts/gpu-variants.json'
    $rows = @((Get-Content -LiteralPath $contract -Raw | ConvertFrom-Json).variants |
        Where-Object { $_.platform -ceq $Platform -and $_.vendor -ceq $Vendor -and $_.arch -ceq $Arch })
    if ($rows.Count -ne 1) { throw "No GPU variant $Platform-$Vendor-$Arch" }
    return $rows[0]
}

Export-ModuleMember -Function Get-GpuVariant
