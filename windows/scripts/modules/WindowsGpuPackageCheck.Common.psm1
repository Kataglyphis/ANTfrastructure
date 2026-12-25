#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# The steps that the checks of Windows GPU packages share; see docs/gpu-hand-receipts.md#shared-steps-of-a-windows-check
Set-StrictMode -Version Latest

$script:Hub = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..\..')).ProviderPath

function Invoke-GpuCheckPython {
    <#
    .SYNOPSIS
        Runs a Python script isolated from the user's packages, and throws the refusal when it fails.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Refusal,
        [Parameter(Mandatory)][string[]]$Arguments
    )
    python -I @Arguments
    if ($LASTEXITCODE -ne 0) { throw $Refusal }
}

function Get-GpuPackageFile {
    <#
    .SYNOPSIS
        Returns the path of the one file under a folder that matches a filter, and throws for none or several.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Directory,
        [Parameter(Mandatory)][string]$Filter
    )
    $files = @(Get-ChildItem -LiteralPath $Directory -Filter $Filter -File -Recurse)
    if ($files.Count -ne 1) { throw "Expected one $Filter in $Directory, found $($files.Count)." }
    return $files[0].FullName
}

function Expand-GpuPackage {
    <#
    .SYNOPSIS
        Unpacks the one ZIP of GPU_PACKAGE_DIR beside that folder, and returns the new folder.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    # The folder around the packages is the caller's own, and it goes when the check ends.
    $stage = Join-Path (Split-Path -Parent $env:GPU_PACKAGE_DIR) 'unpacked'
    [IO.Compression.ZipFile]::ExtractToDirectory((Get-GpuPackageFile $env:GPU_PACKAGE_DIR '*.zip'), $stage)
    return $stage
}

function Assert-GpuAdapter {
    <#
    .SYNOPSIS
        Throws unless DirectML's adapter GPU_DEVICE_INDEX is a real card of GPU_VENDOR; other providers need no adapter.
    #>
    [CmdletBinding()]
    param()
    if ($env:GPU_PROVIDER -ne 'directml') { return }
    Invoke-GpuCheckPython "DXGI adapter $env:GPU_DEVICE_INDEX is not a physical $env:GPU_VENDOR GPU." @(
        (Join-Path $script:Hub 'windows/scripts/diagnostics/verify-dxgi-adapter.py')
        '--vendor', $env:GPU_VENDOR, '--index', $env:GPU_DEVICE_INDEX
    )
}

function Assert-GpuProfile {
    <#
    .SYNOPSIS
        Throws unless the one profile NAME*.json in GPU_EVIDENCE_DIR has model operators on GPU_PROVIDER.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    Invoke-GpuCheckPython "No model operator of $Name ran on $env:GPU_PROVIDER." @(
        (Join-Path $script:Hub 'shared/python/verify_ort_profile.py')
        (Get-GpuPackageFile $env:GPU_EVIDENCE_DIR "$Name*.json"), '--device', $env:GPU_PROVIDER
    )
}

Export-ModuleMember -Function Invoke-GpuCheckPython, Get-GpuPackageFile, Expand-GpuPackage, Assert-GpuAdapter, Assert-GpuProfile
