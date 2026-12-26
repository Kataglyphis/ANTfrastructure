#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# An image's ONNX Runtime install and the wheel it was built with, from synthetic DLLs, for the suites of Assert-ChainOrtGpuRuntime and of the scripts that call it.
Import-Module (Join-Path $PSScriptRoot 'TestHarness.psm1') -ErrorAction Stop

function New-GpuRuntimeCase {
    <#
    .SYNOPSIS
        Builds the install and the wheel below Dir and returns their folders as Chain and Wheels.
    .PARAMETER Without
        Optional DLLs this image lacks.
    #>
    param([Parameter(Mandatory)][string]$Dir, [string[]]$Without = @())
    $case = [pscustomobject]@{ Chain = "$Dir/onnx"; Wheels = "$Dir/wheels"; Bundle = "$Dir/bundle" }
    $member = [ordered]@{}
    foreach ($name in 'onnxruntime.dll', 'onnxruntime_providers_shared.dll', 'onnxruntime_providers_cuda.dll', 'DirectML.dll', 'onnxruntime_providers_dnnl.dll') {
        if ($name -in $Without) { continue }
        Set-GpuRuntimeDll -Case $case -Name $name
        $member["onnxruntime/capi/$name"] = "$($case.Chain)/bin/$name"
    }
    Set-GpuRuntimeDll -Case $case -Name 'dnnl.dll'
    Write-TestFileTree -Root $case.Chain -Files @{ 'licenses/onednn/LICENSE' = 'Apache License 2.0'; 'licenses/onednn/THIRD-PARTY-PROGRAMS' = 'Xbyak' }
    $text = "$Dir/text.txt"
    [IO.File]::WriteAllText($text, 'original wheel text')
    foreach ($name in 'LICENSE', 'ThirdPartyNotices.txt') { $member["onnxruntime/$name"] = $text }
    New-TestZipFile -Path "$($case.Wheels)/onnxruntime_gpu-1.2.3-cp315-cp315-win_amd64.whl" -Member $member -FileValues
    return $case
}

function Set-GpuRuntimeDll {
    <#
    .SYNOPSIS
        Writes one DLL of the install; another Tag than the default gives it other bytes than the wheel's.
    #>
    param([Parameter(Mandatory)][object]$Case, [Parameter(Mandatory)][string]$Name, [string]$Tag = 'built', [uint16]$Machine = 0x8664, [string]$Folder = 'bin')
    New-TestPeFile -Path "$($Case.Chain)/$Folder/$Name" -Machine $Machine -Tag "$Name $Tag"
}

Export-ModuleMember -Function New-GpuRuntimeCase, Set-GpuRuntimeDll
