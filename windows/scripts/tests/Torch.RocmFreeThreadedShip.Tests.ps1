#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# NOT covered: the rocm chain that builds and ships the twin, and smoke section 20 loading it with the GIL off on the image.
Import-Module (Join-Path $PSScriptRoot '..\modules\WindowsPythonWheel.Common.psm1') -DisableNameChecking
. (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\build\Install-TorchRocm.ps1' -FunctionName 'Copy-TorchRocmFreeThreadedTwin')

$script:rows = @(
    [pscustomobject]@{ Distribution = 'onnxruntime'; Verdict = 'twin' }
    [pscustomobject]@{ Distribution = 'torch'; Verdict = 'twin:KG_TEST_FT_KNOB' }
    [pscustomobject]@{ Distribution = 'numpy'; Verdict = 'twin:KG_TEST_FT_KNOB' }
    [pscustomobject]@{ Distribution = 'opencv'; Verdict = 'gil' }
)
$script:torchVersion = '2.15.0+rocm10.2.0'

Describe 'the rocm image ships its free-threaded torch twin' {

    It 'expects a knob twin only while the image''s knob is 1 and the chain built that distribution' {
        $rows = $script:rows
        $expect = { param($Knob, $Chain) Invoke-WithEnv @{ KG_TEST_FT_KNOB = $Knob } { (Get-FreeThreadedExpectedTwin -Rows $rows -ChainBuilt $Chain) -join ',' }.GetNewClosure() }.GetNewClosure()
        Assert-Equal 'onnxruntime,torch' (& $expect '1' @('torch', 'onnxruntime')) 'the rocm image: torch from the chain, numpy from an index'
        Assert-Equal 'onnxruntime' (& $expect '0' @('torch')) 'a knob at 0 ships no torch twin'
        Assert-Equal 'onnxruntime' (& $expect $null @('torch')) 'an image without the knob (cpu, nvidia) ships none'
        Assert-Equal 'onnxruntime' (& $expect '1' @()) 'an index torch takes no twin'
    }

    It 'counts only the distributions a venv installed from a local wheel file' {
        $site = New-TestDir -Prefix 'ft-site-' -Files ([ordered]@{
                'torch-2.15.0+rocm10.2.0.dist-info/direct_url.json' = '{"url": "file:///C:/bkmnt/torch-rocm-wheels/torch.whl", "archive_info": {}}'
                'Onnx_Runtime-1.31.1.dist-info/direct_url.json'     = '{"url": "FILE:///C:/runtime/wheels/onnxruntime.whl"}'
                'numpy-2.5.5.dist-info/METADATA'                    = 'Name: numpy'
                'sympy-1.14.dist-info/direct_url.json'              = '{"url": "https://files.example/sympy.whl"}'
            })
        try {
            Assert-Equal 'onnx-runtime,torch' (@(Get-LocalWheelDistribution -SitePackages $site | Sort-Object) -join ',')
        } finally { Remove-TestDir -Path $site }
    }

    It 'stores the one cp3XYt torch twin of the GIL build''s version, and refuses anything else' {
        $dir = New-TestDir -Prefix 'ft-twin-' -Files ([ordered]@{ 'twin/torch-2.15.0+rocm10.2.0-cp315-cp315t-win_amd64.whl' = 'PK' })
        try {
            $store = Join-Path $dir 'store'
            $stored = Copy-TorchRocmFreeThreadedTwin -TorchTwin '1' -WheelDir (Join-Path $dir 'twin') -Store $store -TorchVersion $script:torchVersion 6>$null
            Assert-Equal (Join-Path $store 'torch-2.15.0+rocm10.2.0-cp315-cp315t-win_amd64.whl') $stored
            Assert-True (Test-Path -LiteralPath $stored) 'the twin is in the store'
            Assert-Equal '' (Copy-TorchRocmFreeThreadedTwin -TorchTwin '0' -WheelDir (Join-Path $dir 'twin') -Store $store -TorchVersion $script:torchVersion 6>$null)
            Assert-Throws { Copy-TorchRocmFreeThreadedTwin -TorchTwin '1' -WheelDir (Join-Path $dir 'twin') -Store $store -TorchVersion '2.16.0+rocm10.2.0' } -MessagePattern 'exactly one torch-2\.16\.0'
            Assert-Throws { Copy-TorchRocmFreeThreadedTwin -TorchTwin '1' -WheelDir (Join-Path $dir 'none') -Store $store -TorchVersion $script:torchVersion } -MessagePattern 'found \[\]'
            Assert-Throws { Copy-TorchRocmFreeThreadedTwin -TorchTwin '1' -WheelDir (Join-Path $dir 'twin') -Store '' -TorchVersion $script:torchVersion } -MessagePattern 'PYTHON_WHEELS_FREE_THREADED is unset'
            Assert-Throws { Copy-TorchRocmFreeThreadedTwin -TorchTwin '2' -WheelDir (Join-Path $dir 'twin') -Store $store -TorchVersion $script:torchVersion } -MessagePattern "FT_TORCH_TWIN is '2'"
            $gil = New-Item -ItemType Directory -Path (Join-Path $dir 'gil')
            Set-Content -LiteralPath (Join-Path $gil 'torch-2.15.0+rocm10.2.0-cp315-cp315-win_amd64.whl') -Value 'PK'
            Assert-Throws { Copy-TorchRocmFreeThreadedTwin -TorchTwin '1' -WheelDir $gil.FullName -Store $store -TorchVersion $script:torchVersion } -MessagePattern 'found \[torch-2\.15\.0\+rocm10\.2\.0-cp315-cp315-win'
            Set-Content -LiteralPath (Join-Path $dir 'twin/torch-2.15.0+rocm10.2.0-cp315-cp315-win_amd64.whl') -Value 'PK'
            Assert-Throws { Copy-TorchRocmFreeThreadedTwin -TorchTwin '1' -WheelDir (Join-Path $dir 'twin') -Store $store -TorchVersion $script:torchVersion } -MessagePattern 'exactly one'
        } finally { Remove-TestDir -Path $dir }
    }

    It 'mounts the twin into rocm-1, keeps the knob in the image and hands both to the installer' {
        $torch = Get-TestDockerfileStagesFromPath -Path (Join-Path (Get-RepoRoot) 'windows\Dockerfile.torch') -JoinContinuations -IgnoreComments -TrimLines -StrictFromHeader
        $rocm1 = @($torch.ByName['rocm-1'].Lines)
        Assert-True ($rocm1 -ccontains 'ARG FT_TORCH_TWIN=1') 'the knob, as versions.env sets it'
        Assert-True ($rocm1 -ccontains 'ENV FT_TORCH_TWIN=${FT_TORCH_TWIN}') 'smoke section 20 reads it from the image'
        $run = @($rocm1 | Where-Object { $_.Contains('Install-TorchRocm.ps1') })
        Assert-Equal 1 $run.Count 'one installer RUN'
        Assert-True $run[0].Contains('--mount=type=bind,from=torch-rocm-wheels,source=/torch-rocm-wheels-free-threaded,target=C:\bkmnt\torch-rocm-wheels-free-threaded') 'the twin mount'
        Assert-True $run[0].Contains("-FreeThreadedWheelDir 'C:\bkmnt\torch-rocm-wheels-free-threaded'") 'the installer reads it there'
        $smoke = Get-Content -Raw (Join-Path (Get-RepoRoot) 'windows\scripts\build\Test-Container.ps1')
        Assert-Match 'Get-FreeThreadedExpectedTwin -Rows @\(Get-FreeThreadedTwinTable -Path \$ftTable\) -ChainBuilt \$ftChain' $smoke 'section 20 holds the store to the expected set'
    }
}
