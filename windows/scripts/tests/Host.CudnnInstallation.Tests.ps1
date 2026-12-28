#requires -Version 7.0
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT

function Get-CudaHeaderFallbackMarkers {
    return [ordered]@{
        Required = "'cccl\cub\cub.cuh', 'nv\target', 'crt\host_config.h'"
        Assert   = 'Assert-CudaHeaders -IncludeDir $cudaIncludeDir'
        Alias    = "`$targetFile = Join-Path `$cudaIncludeDir 'nv\target.h'"
        Guard    = 'if (-not (Test-Path $targetFile))'
    }
}

function Assert-CudaHeaderFallbackOrder {
    param([string]$Text)
    $indices = @{}
    foreach ($marker in (Get-CudaHeaderFallbackMarkers).GetEnumerator()) {
        $index = $Text.IndexOf($marker.Value)
        Assert-True ($index -ge 0) "$($marker.Key) marker is missing"
        $indices[$marker.Key] = $index
    }
    Assert-True ($indices['Required'] -lt $indices['Assert'] -and $indices['Assert'] -lt $indices['Alias'] -and
        $indices['Alias'] -lt $indices['Guard']) 'the extensionless assertion must precede alias creation'
}

Describe 'Install-Cuda cuDNN verification' {
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows/scripts/host/Install-Cuda.ps1' -FunctionName 'Assert-CudnnInstallation')

    It 'accepts one header, one import library and one runtime DLL' {
        Invoke-InTestDir {
            param($dir)
            foreach ($name in 'cudnn.h', 'cudnn.lib', 'cudnn64_9.dll') {
                Set-Content -LiteralPath (Join-Path $dir $name) -Value 'fixture'
            }
            $output = Assert-CudnnInstallation -Root $dir 6>&1 | Out-String
            Assert-Match '1 headers, 1 libs, 1 DLLs' $output
        }
    }

    It 'fails separately when headers, import libraries or DLLs are missing' {
        Invoke-InTestDir {
            param($dir)
            foreach ($name in 'cudnn.h', 'cudnn.lib', 'cudnn64_9.dll') {
                Set-Content -LiteralPath (Join-Path $dir $name) -Value 'fixture'
            }
            foreach ($case in @(
                @{ Name = 'cudnn.h'; Pattern = 'headers.*not found' },
                @{ Name = 'cudnn.lib'; Pattern = 'import libs.*not found' },
                @{ Name = 'cudnn64_9.dll'; Pattern = 'DLLs.*not found' }
            )) {
                $path = Join-Path $dir $case.Name
                Remove-Item -LiteralPath $path
                Assert-Throws { Assert-CudnnInstallation -Root $dir 6>$null } -MessagePattern $case.Pattern
                Set-Content -LiteralPath $path -Value 'fixture'
            }
        }
    }
}

Describe 'Install-Cuda header verification' {
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows/scripts/host/Install-Cuda.ps1' -FunctionName 'Assert-CudaHeaders')

    It 'names each header the installer did not deliver (mutation)' {
        Invoke-InTestDir {
            param($dir)
            foreach ($header in 'cccl\cub\cub.cuh', 'nv\target', 'crt\host_config.h') {
                Assert-Throws { Assert-CudaHeaders -IncludeDir $dir 6>$null } -MessagePattern ([regex]::Escape($header))
                New-Item -ItemType File -Force -Path (Join-Path $dir $header) | Out-Null
            }
            Assert-Match 'verified present' (Assert-CudaHeaders -IncludeDir $dir 6>&1 | Out-String)
        }
    }

    It 'requires extensionless nv/target before creating the nv/target.h fallback' {
        Assert-CudaHeaderFallbackOrder -Text (Get-RepoText 'windows/scripts/host/Install-Cuda.ps1')
    }

    It 'rejects nv/target.h as a substitute for the required extensionless header (mutation)' {
        Invoke-TestFunctionMutations -ScriptPath 'windows/scripts/host/Install-Cuda.ps1' -FunctionName 'Assert-CudaHeaders' `
            -Find "'nv\target'" -Replace "'nv\target.h'" -Expected 'nv\\target\.h' -IncludeControl -Body {
                Invoke-InTestDir { param($dir)
                    foreach ($header in 'cccl\cub\cub.cuh', 'nv\target', 'crt\host_config.h') {
                        New-Item -ItemType File -Force -Path (Join-Path $dir $header) | Out-Null
                    }
                    Assert-Match 'verified present' (Assert-MutCudaHeaders -IncludeDir $dir 6>&1 | Out-String)
                }
            }
    }

    It 'rejects a wrong header, missing assertion and reordered fallback (mutation)' {
        $text = Get-RepoText 'windows/scripts/host/Install-Cuda.ps1'
        $markers = Get-CudaHeaderFallbackMarkers
        $wrongHeader = $markers.Required.Replace("'nv\target'", "'nv\target.h'")
        foreach ($case in @(
            @{ Text = $text.Replace($markers.Required, $wrongHeader); Expected = 'Required marker is missing' },
            @{ Text = $text.Replace($markers.Assert, ''); Expected = 'Assert marker is missing' }
        )) {
            Assert-Throws { Assert-CudaHeaderFallbackOrder -Text $case.Text } -MessagePattern $case.Expected
        }
        $placeholder = '__CUDA_HEADER_ASSERTION__'
        $swapped = $text.Replace($markers.Assert, $placeholder).Replace($markers.Alias, $markers.Assert).Replace($placeholder, $markers.Alias)
        Assert-Throws { Assert-CudaHeaderFallbackOrder -Text $swapped } -MessagePattern 'extensionless assertion must precede alias creation'
    }
}

Describe 'Install-Cuda network installer package list' {
    It 'names only subpackages the pinned installer ships, with CCCL from cccl (mutation)' {
        # See docs/windows-gpu-ml-failures.md § The CUDA network installer exits 0xE0E00019.
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot '..\host\Install-Cuda.ps1'), [ref]$null, [ref]$null)
        $assign = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$cudaPkgs' }, $true)
        $names = @($assign.Right.FindAll({ param($n) $n -is [System.Management.Automation.Language.StringConstantExpressionAst] }, $true) | ForEach-Object Value)
        Assert-True ($names -contains 'cccl') 'CCCL ships in cccl since 13.5; thrust is an empty stub'
        foreach ($gone in 'occupancy_calculator', 'thrust') { Assert-False ($names -contains $gone) "$gone makes the 13.5 installer exit 0xE0E00019 or install no CCCL" }
    }
}
