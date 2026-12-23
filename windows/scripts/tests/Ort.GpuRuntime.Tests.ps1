#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# The image's GPU runtime proof over synthetic DLLs and wheels; no real image, provider or card.
foreach ($name in 'WindowsOrtPayload.Common', 'WindowsOrtLicense.Common', 'WindowsOrtGpu.Common') {
    Import-Module (Join-Path (Get-RepoRoot) "windows/scripts/modules/$name.psm1") -DisableNameChecking -ErrorAction Stop
}

$script:WheelName = 'onnxruntime_gpu-1.2.3-cp315-cp315-win_amd64.whl'

# A chain install and the wheel built from its DLLs, with the optional DLLs the image has unless -Without names them.
function New-GpuRuntimeCase {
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
    New-TestZipFile -Path "$($case.Wheels)/$script:WheelName" -Member $member -FileValues
    return $case
}

function Set-GpuRuntimeDll {
    param([Parameter(Mandatory)][object]$Case, [Parameter(Mandatory)][string]$Name, [string]$Tag = 'built', [uint16]$Machine = 0x8664, [string]$Folder = 'bin')
    New-TestPeFile -Path "$($Case.Chain)/$Folder/$Name" -Machine $Machine -Tag "$Name $Tag"
}

function Invoke-GpuRuntimeCase {
    param([Parameter(Mandatory)][scriptblock]$Body, [string[]]$Without = @())
    Invoke-InTestDir { param($dir) & $Body (New-GpuRuntimeCase -Dir $dir -Without $Without) $dir }
}

# A package folder as New-GpuCandidate.ps1 and its siblings fill it, with the wheel's texts beside the DLLs.
function Set-GpuRuntimeBundle([object]$Case, [string]$Provider) {
    $extra = @(if ($Provider -eq 'cuda') { 'onnxruntime_providers_cuda.dll' })
    $null = Copy-ChainOrtBeside -OnnxRoot $Case.Chain -Destination $Case.Bundle -RequiredProvider $extra
    $null = Copy-OrtWheelLicenses -OrtDll "$($Case.Bundle)/onnxruntime.dll" -WheelDir $Case.Wheels -Destination $Case.Bundle
}

function Assert-GpuBundle([object]$Case, [string]$Provider) {
    Assert-ChainOrtGpuRuntime -Provider $Provider -OnnxRoot $Case.Chain -WheelDir $Case.Wheels -Bundle $Case.Bundle -LicenseDirectory "$($Case.Bundle)/licenses/onnxruntime"
}

function Get-ProvenLeaf([object]$Case, [string]$Provider) {
    return (@(Assert-ChainOrtGpuRuntime -Provider $Provider -OnnxRoot $Case.Chain -WheelDir $Case.Wheels) | Split-Path -Leaf) -join ','
}

function Assert-GpuRuntimeRefusal([object]$Case, [string]$Provider, [string]$Pattern) {
    Assert-Throws { Assert-ChainOrtGpuRuntime -Provider $Provider -OnnxRoot $Case.Chain -WheelDir $Case.Wheels } -MessagePattern $Pattern
}

Describe 'the GPU runtime a package would ship' {
    It 'names and returns the chain files of each provider, core first' {
        Invoke-GpuRuntimeCase { param($c)
            Assert-Equal 'onnxruntime.dll,onnxruntime_providers_shared.dll,DirectML.dll,onnxruntime_providers_dnnl.dll' (Get-ProvenLeaf $c 'directml')
            Assert-Equal 'onnxruntime.dll,onnxruntime_providers_shared.dll,onnxruntime_providers_cuda.dll,DirectML.dll,onnxruntime_providers_dnnl.dll' (Get-ProvenLeaf $c 'cuda')
            Assert-True (Test-Path -LiteralPath @(Assert-ChainOrtGpuRuntime -Provider cuda -OnnxRoot $c.Chain -WheelDir $c.Wheels)[2]) 'whole paths'
        }
    }

    It 'names exactly the ORT DLLs Copy-ChainOrtBeside stages, with and without the optional ones' {
        foreach ($without in @(), @('onnxruntime_providers_dnnl.dll'), @('DirectML.dll')) {
            Invoke-GpuRuntimeCase -Without $without { param($c)
                foreach ($provider in 'cuda', 'directml') {
                    if ($provider -eq 'directml' -and 'DirectML.dll' -in $without) { continue }
                    Set-GpuRuntimeBundle $c $provider
                    $staged = @(Get-OrtFamilyFile -Directory $c.Bundle | ForEach-Object Name | Sort-Object) -join ','
                    Assert-Equal $staged (@(Get-ChainOrtGpuRuntimeName -Provider $provider -OnnxRoot $c.Chain | Sort-Object) -join ',') "$provider without '$without'"
                }
            }.GetNewClosure()
        }
    }

    It 'asks for DirectML.dll in an NVIDIA set only when the chain has it, and always in an AMD set' {
        Invoke-GpuRuntimeCase -Without 'DirectML.dll', 'onnxruntime_providers_dnnl.dll' { param($c)
            Assert-Equal 'onnxruntime.dll,onnxruntime_providers_shared.dll,onnxruntime_providers_cuda.dll' (Get-ProvenLeaf $c 'cuda')
            Assert-GpuRuntimeRefusal $c 'directml' 'DirectML\.dll is missing'
        }
    }

    It 'reads the wheel store of the image by default, and writes nothing to the temp folder' {
        Invoke-GpuRuntimeCase { param($c, $dir)
            $temp = "$dir/tmp"
            $null = New-Item -ItemType Directory -Path $temp
            Invoke-WithEnv @{ PYTHON_WHEELS = $c.Wheels; TMPDIR = $temp; TEMP = $temp; TMP = $temp } { $null = Assert-ChainOrtGpuRuntime -Provider cuda -OnnxRoot $c.Chain }
            Assert-Equal 0 @(Get-ChildItem -LiteralPath $temp -Recurse).Count
            Invoke-WithEnv @{ PYTHON_WHEELS = "$dir/none" } {
                Assert-Throws { Assert-ChainOrtGpuRuntime -Provider cuda -OnnxRoot $c.Chain } -MessagePattern 'matched 0 wheels'
            }
        }
    }

    It 'refuses an unset root, a missing provider, and an empty or arm64 file' {
        Assert-Throws { Assert-ChainOrtGpuRuntime -Provider cuda -OnnxRoot '' -WheelDir 'x' } -MessagePattern 'ONNX_ROOT is not set'
        Invoke-GpuRuntimeCase { param($c)
            $cuda = "$($c.Chain)/bin/onnxruntime_providers_cuda.dll"
            Remove-Item -LiteralPath $cuda
            Assert-GpuRuntimeRefusal $c 'cuda' 'onnxruntime_providers_cuda\.dll is missing'
            [IO.File]::WriteAllBytes($cuda, [byte[]]@())
            Assert-GpuRuntimeRefusal $c 'cuda' 'too small to be a PE file'
            Set-GpuRuntimeDll -Case $c -Name 'onnxruntime_providers_cuda.dll' -Machine 0xAA64
            Assert-GpuRuntimeRefusal $c 'cuda' 'require x64: .*is PE machine 0xAA64'
        }
    }

    It 'refuses any shipped DLL the core''s wheel does not hold byte for byte' {
        foreach ($case in @(
                @{ Provider = 'cuda'; Name = 'onnxruntime.dll'; Pattern = 'matched 0 wheels' }
                @{ Provider = 'directml'; Name = 'onnxruntime_providers_shared.dll'; Pattern = 'differs from the matching wheel' }
                @{ Provider = 'cuda'; Name = 'onnxruntime_providers_cuda.dll'; Pattern = 'differs from the matching wheel' }
                @{ Provider = 'directml'; Name = 'DirectML.dll'; Pattern = 'DirectML runtime differs' }
                @{ Provider = 'cuda'; Name = 'DirectML.dll'; Pattern = 'DirectML runtime differs' }
                @{ Provider = 'directml'; Name = 'onnxruntime_providers_dnnl.dll'; Pattern = 'differs from the matching wheel' }
            )) {
            Invoke-GpuRuntimeCase { param($c)
                Set-GpuRuntimeDll -Case $c -Name $case.Name -Tag 'other build'
                Assert-GpuRuntimeRefusal $c $case.Provider $case.Pattern
            }.GetNewClosure()
        }
    }

    It 'grades the copy a package would get: bin wins over lib, as Copy-ChainOrtBeside stages it' {
        Invoke-GpuRuntimeCase { param($c)
            Set-GpuRuntimeDll -Case $c -Name 'onnxruntime_providers_cuda.dll' -Folder lib -Tag 'other build'
            $null = Assert-ChainOrtGpuRuntime -Provider cuda -OnnxRoot $c.Chain -WheelDir $c.Wheels
            Remove-Item -LiteralPath "$($c.Chain)/bin/onnxruntime_providers_cuda.dll"
            Assert-GpuRuntimeRefusal $c 'cuda' 'differs from the matching wheel'
        }
    }

    It 'proves a package folder against the chain and returns its own files' {
        Invoke-GpuRuntimeCase { param($c)
            Set-GpuRuntimeBundle $c 'cuda'
            $files = @(Assert-GpuBundle $c 'cuda')
            Assert-Equal 5 $files.Count
            Assert-Equal (Join-Path $c.Bundle 'onnxruntime.dll') $files[0]
            Remove-Item -LiteralPath "$($c.Bundle)/onnxruntime_providers_dnnl.dll"
            Assert-Equal 'onnxruntime.dll,onnxruntime_providers_shared.dll,onnxruntime_providers_cuda.dll,DirectML.dll' (@(Assert-GpuBundle $c 'cuda' | Split-Path -Leaf) -join ',') 'a CMake install leaves DNNL out'
            Assert-Throws { Assert-ChainOrtGpuRuntime -Provider cuda -OnnxRoot $c.Chain -WheelDir $c.Wheels -Bundle '' } -MessagePattern 'Bundle'
        }
    }

    It 'refuses a package folder with a missing or another DLL, whichever it is' {
        Invoke-GpuRuntimeCase { param($c)
            foreach ($name in 'onnxruntime.dll', 'onnxruntime_providers_shared.dll', 'onnxruntime_providers_cuda.dll', 'DirectML.dll', 'onnxruntime_providers_dnnl.dll') {
                Set-GpuRuntimeBundle $c 'cuda'
                New-TestPeFile -Path "$($c.Bundle)/$name" -Machine 0x8664 -Tag 'other build'
                Assert-Throws { Assert-GpuBundle $c 'cuda' } $name -MessagePattern "has another $([regex]::Escape($name)) than the chain"
                if ($name -eq 'onnxruntime_providers_dnnl.dll') { continue }
                Remove-Item -LiteralPath "$($c.Bundle)/$name"
                Assert-Throws { Assert-GpuBundle $c 'cuda' } $name -MessagePattern "GPU bundle lacks $([regex]::Escape($name))"
            }
        }
    }

    It 'refuses a package whose ONNX Runtime texts are missing or not the wheel''s' {
        foreach ($name in 'LICENSE', 'ThirdPartyNotices.txt') {
            Invoke-GpuRuntimeCase { param($c)
                Set-GpuRuntimeBundle $c 'directml'
                [IO.File]::WriteAllText("$($c.Bundle)/licenses/onnxruntime/$name", 'another text')
                Assert-Throws { Assert-GpuBundle $c 'directml' } $name -MessagePattern 'text differs from matching wheel'
                Remove-Item -LiteralPath "$($c.Bundle)/licenses/onnxruntime/$name"
                Assert-Throws { Assert-GpuBundle $c 'directml' } "$name is missing"
            }.GetNewClosure()
        }
    }
}
