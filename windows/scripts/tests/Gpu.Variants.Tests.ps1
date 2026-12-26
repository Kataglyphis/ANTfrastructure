#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
# The PowerShell reader of shared/contracts/gpu-variants.json; test-gpu-variants-contract.sh has the other two.

Import-Module (Join-Path $PSScriptRoot '..\modules\WindowsGpuVariants.Common.psm1') -Force -DisableNameChecking

Describe 'GPU variants' {
    It 'returns every row of the contract' {
        $contract = Join-Path $PSScriptRoot '..\..\..\shared\contracts\gpu-variants.json'
        $rows = (Get-Content -LiteralPath $contract -Raw | ConvertFrom-Json).variants
        Assert-True ($rows.Count -gt 0) 'the contract has rows'
        foreach ($row in $rows) {
            $read = Get-GpuVariant -Platform $row.platform -Vendor $row.vendor -Arch $row.arch
            Assert-Equal ($row | ConvertTo-Json -Compress) ($read | ConvertTo-Json -Compress) "$($row.platform)-$($row.vendor)-$($row.arch)"
        }
    }
    It 'takes Windows on x64 when only the vendor is named' {
        Assert-Equal 'winamd64-rocm directml' ((Get-GpuVariant -Vendor amd | ForEach-Object { $_.image_tag, $_.provider }) -join ' ') 'the AMD row'
    }
    It 'refuses the tables that the Python reader refuses' {
        $cases = Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\..\..\shared\contracts\gpu-variants-refused.json') -Raw | ConvertFrom-Json
        Assert-True (@($cases.refused.PSObject.Properties).Count -gt 5) 'the refused tables'
        Invoke-InTestDir {
            param($folder)
            $table = Join-Path $folder 'gpu-variants.json'
            $cases.accepted | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $table
            Assert-Equal 'directml' (Get-GpuVariant -Vendor amd -Contract $table).provider 'the good table'
            foreach ($case in $cases.refused.PSObject.Properties) {
                ConvertTo-Json -InputObject $case.Value -Depth 5 | Set-Content -LiteralPath $table
                Assert-Throws { Get-GpuVariant -Vendor amd -Contract $table } $case.Name
            }
        }
    }
    It 'throws for a variant that no image builds' {
        Assert-Throws { Get-GpuVariant -Vendor nvidia -Arch arm64 } 'Windows arm64' -MessagePattern 'No GPU variant windows-nvidia-arm64'
        Assert-Throws { Get-GpuVariant -Vendor intel } 'another vendor' -MessagePattern 'No GPU variant windows-intel-x64'
    }
}
