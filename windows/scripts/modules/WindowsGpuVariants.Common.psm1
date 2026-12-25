#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# PowerShell access to shared/contracts/gpu-variants.json; see docs/gpu-hand-receipts.md#the-gpu-variants
Set-StrictMode -Version Latest

$script:Facts = 'arch image_tag platform provider vendor'

function Read-GpuVariantTable {
    <#
    .SYNOPSIS
        Returns the rows of the table, and throws for one that this reader does not understand whole, as gpu_variants.py does.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][string]$Contract)
    $table = Get-Content -LiteralPath $Contract -Raw | ConvertFrom-Json
    if ($table.schema_version -isnot [long] -or $table.schema_version -ne 1) { throw "Unknown schema of $Contract" }
    if ($table.variants -isnot [array] -or $table.variants.Count -eq 0) { throw "$Contract lists no variants" }
    foreach ($row in $table.variants) {
        $facts = @($row.PSObject.Properties)
        if ((($facts.Name | Sort-Object) -join ' ') -cne $script:Facts) { throw "$Contract has a row with other facts: $row" }
        if ($facts | Where-Object { $_.Value -isnot [string] -or -not $_.Value }) { throw "$Contract has a fact that is no text: $row" }
    }
    if ($table.variants | Group-Object platform, vendor, arch -CaseSensitive | Where-Object Count -gt 1) { throw "$Contract names a variant twice" }
    return $table.variants
}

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
        [string]$Arch = 'x64',
        # Another table, for the tests.
        [string]$Contract = (Join-Path $PSScriptRoot '../../../shared/contracts/gpu-variants.json')
    )
    $rows = @(Read-GpuVariantTable $Contract |
        Where-Object { $_.platform -ceq $Platform -and $_.vendor -ceq $Vendor -and $_.arch -ceq $Arch })
    if ($rows.Count -ne 1) { throw "No GPU variant $Platform-$Vendor-$Arch" }
    return $rows[0]
}

Export-ModuleMember -Function Get-GpuVariant
