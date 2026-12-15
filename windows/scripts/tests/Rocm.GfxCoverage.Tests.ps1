#requires -Version 7.0
# The Windows ROCm tarball serves every ROCM_GFX_TARGETS GPU, and its three consumers grade against it; no download, no GPU.

foreach ($module in 'modules\WindowsScripts.Shared.psm1', 'modules\WindowsNative.Common.psm1', 'tests\WindowsDriverVariant.Fixture.psm1') {
    Import-Module (Join-Path (Get-RepoRoot) "windows\scripts\$module") -DisableNameChecking
}

$script:GfxPins = Get-DriverVariantPin
$script:GfxTargets = "$($script:GfxPins['ROCM_GFX_TARGETS'])".Trim('"')
$script:InstallRocm = 'windows\scripts\host\Install-Rocm.ps1'

. (Get-ScriptFunctionDefinition -ScriptPath $script:InstallRocm -FunctionName 'Get-RocmWindowsFamilyGpu', 'Get-RocmWindowsTargetList',
    'Get-RocmWindowsMissingFile', 'Assert-RocmWindowsFamilyCoverage', 'Assert-RocmWindowsTargetKernel')
foreach ($consumer in 'rocm-checks\Torch.ps1|Get-TorchRocmKernelFinding', 'rocm-checks\LlamaCpp.ps1|Get-LlamaCppHipTargetFinding',
    'Install-TorchRocm.ps1|Assert-TorchRocmGpuCoverage') {
    $path, $name = $consumer -split '\|'
    . (Get-ScriptFunctionDefinition -ScriptPath "windows\scripts\build\$path" -FunctionName $name)
}

Describe 'Install-Rocm: the tarball family serves every ROCM_GFX_TARGETS GPU' {

    It 'the pinned family covers the pinned targets, checked before any download' {
        Assert-RocmWindowsFamilyCoverage -GfxFamily $script:GfxPins['ROCM_WINDOWS_GFX_FAMILY'] -Targets $script:GfxTargets
        Assert-True ($script:GfxTargets -match 'gfx1036') "$($script:GfxPins['ROCM_WINDOWS_GFX_FAMILY']) serves $script:GfxTargets"
    }

    It 'refuses gfx120X-all for the RDNA2 iGPU, an unknown family and an empty target pin' {
        Assert-Throws { Assert-RocmWindowsFamilyCoverage -GfxFamily 'gfx120X-all' -Targets 'gfx1200;gfx1201;gfx1036' } 'gfx120X-all' `
            -MessagePattern 'gfx120X-all tarball''s rocBLAS has no kernels for gfx1036 '
        Assert-Throws { Assert-RocmWindowsFamilyCoverage -GfxFamily 'gfx999X-all' -Targets 'gfx1201' } 'unknown' -MessagePattern 'has no known GPU list'
        Assert-Throws { Assert-RocmWindowsFamilyCoverage -GfxFamily 'multiarch' -Targets '' } 'empty' -MessagePattern 'ROCM_GFX_TARGETS is empty'
        Assert-RocmWindowsFamilyCoverage -GfxFamily 'gfx103X-all' -Targets 'gfx1036'
        Assert-Equal 22 @(Get-RocmWindowsFamilyGpu -GfxFamily 'multiarch').Count 'multiarch: the 22 GPUs its 10.2.0 rocBLAS lists'
    }

    It 'after the extraction, every target needs its TensileLibrary_lazy_<gfx>.dat' {
        Invoke-InTestDir { param($dir)
            Write-TestFileTree -Root $dir -Files @{ 'bin/rocblas/library/TensileLibrary_lazy_gfx1200.dat' = 'x'; 'bin/rocblas/library/TensileLibrary_lazy_gfx1201.dat' = 'x' }
            Assert-RocmWindowsTargetKernel -Root $dir -Targets 'gfx1200;gfx1201'
            Assert-Throws { Assert-RocmWindowsTargetKernel -Root $dir -Targets 'gfx1200;gfx1201;gfx1036' } 'gfx1036 missing' -MessagePattern 'for gfx1036:'
        }
    }

    It 'the script runs both: the family before the download, the kernels after the extraction' {
        $src = Get-Content -Raw (Join-Path (Get-RepoRoot) $script:InstallRocm)
        $family = $src.IndexOf('Assert-RocmWindowsFamilyCoverage -GfxFamily $GfxFamily -Targets $GfxTargets')
        $kernel = $src.IndexOf('Assert-RocmWindowsTargetKernel -Root $InstallDir -Targets $GfxTargets')
        $download = $src.IndexOf('$tarball = Get-RocmWindowsTarball -Url $url')
        $extract = $src.IndexOf('Invoke-SystemTarExtract -Archive $tarball')
        Assert-True ($family -gt 0 -and $download -gt $family) 'family check precedes the download'
        Assert-True ($extract -gt $download -and $kernel -gt $extract) 'kernel check follows the extraction'
        Assert-Match "GfxTargets -EnvironmentVariable 'ROCM_GFX_TARGETS'" $src 'the targets come from the pin'
    }
}

Describe 'torch and ggml-hip: every GPU they target needs the image rocBLAS, which may serve more' {
    $script:Want = @($script:GfxTargets -split ';')
    $script:Dists = @{}
    foreach ($gfx in $script:Want) { $script:Dists["rocm-sdk-device-$gfx"] = '10.2.0' }

    It 'an RDNA4-only rocBLAS fails all three on the iGPU' {
        Invoke-InTestDir { param($dir)
            foreach ($g in 'gfx1200', 'gfx1201') { Set-Content -LiteralPath (Join-Path $dir "TensileLibrary_lazy_$g.dat") -Value 'x' }
            Assert-Match 'gfx1036, which ROCm' (Get-LlamaCppHipTargetFinding -Target $script:Want -RocblasLibraryDir $dir) 'ggml-hip'
            $f = @(Get-TorchRocmKernelFinding -ArchText ($script:Want -join ' ') -Dists $script:Dists -Release '10.2.0' -RocmGpu @('gfx1200', 'gfx1201')) -join "`n"
            Assert-Match 'torch was built for gfx1036, which ROCm' $f 'torch'
            Assert-Throws { Assert-TorchRocmGpuCoverage -GfxTarget $script:Want -RocmGpu @('gfx1200', 'gfx1201') } 'device pins' -MessagePattern 'name gfx1036'
        }
    }

    It 'a multiarch rocBLAS, a superset of the targets, passes all three' {
        Invoke-InTestDir { param($dir)
            $served = @('gfx1030', 'gfx1036', 'gfx1100', 'gfx1200', 'gfx1201')
            foreach ($g in $served) { Set-Content -LiteralPath (Join-Path $dir "TensileLibrary_lazy_$g.dat") -Value 'x' }
            Assert-Null (Get-LlamaCppHipTargetFinding -Target $script:Want -RocblasLibraryDir $dir) 'ggml-hip'
            Assert-Equal 0 @(Get-TorchRocmKernelFinding -ArchText ($script:Want -join ' ') -Dists $script:Dists -Release '10.2.0' -RocmGpu $served).Count 'torch'
            Assert-TorchRocmGpuCoverage -GfxTarget $script:Want -RocmGpu $served
        }
    }
}
