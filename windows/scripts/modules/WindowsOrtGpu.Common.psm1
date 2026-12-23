#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Proves the x64 GPU runtime of an image or a package folder; it loads no provider.

Set-StrictMode -Version Latest
foreach ($sibling in 'WindowsTargetArch.Common', 'WindowsOrtProvenance.Common', 'WindowsOrtPayload.Common', 'WindowsOrtLicense.Common') {
    Import-Module (Join-Path $PSScriptRoot "$sibling.psm1") -DisableNameChecking -ErrorAction Stop
}

$script:DnnlProvider = 'onnxruntime_providers_dnnl.dll'

function Get-ChainOrtGpuRuntimeName {
    <#
    .SYNOPSIS
        The ONNX Runtime DLLs Copy-ChainOrtBeside stages for a Windows GPU package, core first. It adds the DNNL provider, and DirectML.dll beside CUDA, when the chain has them.
    #>
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][ValidateSet('cuda', 'directml')][string]$Provider,
        [Parameter(Mandatory)][AllowEmptyString()][string]$OnnxRoot
    )
    'onnxruntime.dll'
    'onnxruntime_providers_shared.dll'
    if ($Provider -eq 'cuda') { 'onnxruntime_providers_cuda.dll' }
    if ($Provider -eq 'directml' -or (Get-ChainOrtRuntimeFile -OnnxRoot $OnnxRoot -Name 'DirectML.dll' -AllowMissing)) { 'DirectML.dll' }
    if (Get-ChainOrtRuntimeFile -OnnxRoot $OnnxRoot -Name $script:DnnlProvider -AllowMissing) { $script:DnnlProvider }
}

# The package's copy of one chain file; nothing for a DNNL provider the package leaves out, as a CMake install does.
function Get-OrtGpuBundleCopy {
    param([Parameter(Mandatory)][string]$Bundle, [Parameter(Mandatory)][string]$Source)
    $name = Split-Path -Leaf $Source
    $copy = Join-Path $Bundle $name
    if (-not (Test-Path -LiteralPath $copy -PathType Leaf)) {
        if ($name -eq $script:DnnlProvider) { return }
        throw "GPU bundle lacks ${name}: $Bundle"
    }
    if ((Get-FileHash -LiteralPath $copy -Algorithm SHA256).Hash -cne (Get-FileHash -LiteralPath $Source -Algorithm SHA256).Hash) {
        throw "GPU bundle has another $name than the chain: $copy"
    }
    return $copy
}

function Assert-ChainOrtGpuRuntime {
    <#
    .SYNOPSIS
        Proves each DLL a Windows GPU package ships: in the chain install, x64, and from the one wheel whose texts go with it. Writes nothing; returns the paths, core first.
    .PARAMETER Bundle
        A package's DLL folder: its copies must have the chain's bytes, and their paths are returned instead.
    .PARAMETER LicenseDirectory
        A package's folder with the two texts, which must be the wheel's.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)][ValidateSet('cuda', 'directml')][string]$Provider,
        [Parameter(Mandatory)][AllowEmptyString()][string]$OnnxRoot,
        [string]$WheelDir = (Get-OrtChainWheelStore),
        [ValidateNotNullOrEmpty()][string]$Bundle,
        [ValidateNotNullOrEmpty()][string]$LicenseDirectory
    )
    $files = [ordered]@{}
    foreach ($name in Get-ChainOrtGpuRuntimeName -Provider $Provider -OnnxRoot $OnnxRoot) {
        $files[$name] = Get-ChainOrtRuntimeFile -OnnxRoot $OnnxRoot -Name $name
    }
    $null = Assert-PeTargetMachine -Path @($files.Values) -Arch amd64 -Context 'Windows GPU packages require x64'
    $wheel = @{ OrtDll = $files['onnxruntime.dll']; WheelDir = $WheelDir }
    $wheel.ProviderDll = @($files.Keys | Where-Object { $_ -like 'onnxruntime_providers_*' } | ForEach-Object { $files[$_] })
    if ($files.Contains('DirectML.dll')) { $wheel.DirectMl = $files['DirectML.dll'] }
    $texts = Get-OrtWheelLicenseTexts @wheel
    if ($LicenseDirectory) { Assert-OrtWheelLicensesInDirectory -Directory $LicenseDirectory -Text $texts }
    if (-not $Bundle) { return [string[]]@($files.Values) }
    return [string[]]@($files.Values | ForEach-Object { Get-OrtGpuBundleCopy -Bundle $Bundle -Source $_ })
}

Export-ModuleMember -Function Get-ChainOrtGpuRuntimeName, Assert-ChainOrtGpuRuntime
