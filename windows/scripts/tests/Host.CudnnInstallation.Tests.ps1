#requires -Version 7.0
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT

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

Describe 'Install-Cuda cuDNN download' {
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows/scripts/host/Install-Cuda.ps1' -FunctionName 'Get-CudnnRedistUrl')

    It 'names the CUDA major alone on both platforms (mutation)' {
        foreach ($case in @(@{ Arch = 'amd64'; Platform = 'windows-x86_64' }, @{ Arch = 'arm64'; Platform = 'windows-arm64' })) {
            $url = Get-CudnnRedistUrl -TargetArch $case.Arch -CudnnVersion '9.29.0.40' -CudaVersion '13.5'
            Assert-Equal "https://developer.download.nvidia.com/compute/cudnn/redist/cudnn/$($case.Platform)/cudnn-$($case.Platform)-9.29.0.40_cuda13-archive.zip" $url $case.Arch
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
