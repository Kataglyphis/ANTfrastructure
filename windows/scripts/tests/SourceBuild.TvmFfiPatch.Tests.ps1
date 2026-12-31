#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# The patch call, its checkout guard and its mount; test-tvm-ffi-patch.sh applies the patch itself. No wheel is built.

Import-Module (Join-Path $PSScriptRoot 'WindowsHarness.CallAssertions.psm1') -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'WindowsHarness.DockerFixtures.psm1') -ErrorAction Stop

$script:TvmBuilder = 'windows/scripts/build/Build-TvmFromSource.ps1'
$script:TvmFfiPatch = '0001-numpy-2.6-scalars-are-no-tensors.patch'

function script:Invoke-TvmFfiPatchFixture {
    param([Parameter(Mandatory)][scriptblock]$Body, [string[]]$Folder = @())
    Invoke-InTestDir -Prefix 'tvm-ffi-patch-' -Body {
        param($root)
        foreach ($item in $Folder) { $null = New-Item -ItemType Directory -Path (Join-Path $root $item) }
        $state = [pscustomobject]@{ Calls = [Collections.Generic.List[object]]::new() }
        $prelude = 'param($State); $script:patchState = $State; function Invoke-RequiredSourcePatch { param($PatchFile, $SourceDir) $script:patchState.Calls.Add(@($PatchFile, $SourceDir)) }'
        Invoke-WithFunctionModule -ScriptPath $script:TvmBuilder -FunctionName Invoke-TvmFfiSourcePatch -Prelude $prelude -ArgumentList @($state) `
            -Body $Body -BodyArgumentList @($state, $root)
    }
}

Describe 'TVM-FFI patch for NumPy 2.6 scalars' {
    It 'patches the submodule from the mounted folder' {
        Invoke-TvmFfiPatchFixture -Folder 'src/3rdparty/tvm-ffi/.git', 'assets/patches/tvm-ffi' -Body {
            param($state, $root)
            Invoke-MutTvmFfiSourcePatch -SourceDir (Join-Path $root 'src') -AssetRoot (Join-Path $root 'assets')
            Assert-Equal 1 $state.Calls.Count
            Assert-Equal (Join-Path $root 'assets\patches\tvm-ffi\0001-numpy-2.6-scalars-are-no-tensors.patch') $state.Calls[0][0]
            Assert-Equal (Join-Path $root 'src\3rdparty\tvm-ffi') $state.Calls[0][1]
        }
    }

    It 'takes the repository copy outside the image' {
        Invoke-TvmFfiPatchFixture -Folder 'src/3rdparty/tvm-ffi/.git' -Body {
            param($state, $root)
            $assets = Join-Path (Get-RepoRoot) 'windows\scripts'
            Invoke-MutTvmFfiSourcePatch -SourceDir (Join-Path $root 'src') -AssetRoot $assets
            Assert-True (Test-Path -LiteralPath $state.Calls[0][0] -PathType Leaf) "the patch exists at $($state.Calls[0][0])"
        }
    }

    It 'refuses a submodule folder that is no checkout, where git would skip the patch' {
        Invoke-TvmFfiPatchFixture -Folder 'src/3rdparty/tvm-ffi', 'assets/patches/tvm-ffi' -Body {
            param($state, $root)
            Assert-Throws { Invoke-MutTvmFfiSourcePatch -SourceDir (Join-Path $root 'src') -AssetRoot (Join-Path $root 'assets') } -MessagePattern 'is no git checkout'
            Assert-Equal 0 $state.Calls.Count
        }
    }

    It 'patches after the clone and before anything reads the source' {
        $order = @{ Name = 'Invoke-GitClone', 'Invoke-TvmFfiSourcePatch', 'Get-TvmRocmPlan'; Text = 'Invoke-TvmFfiSourcePatch -SourceDir $SourceDir -AssetRoot $scriptAssetRoot' }
        Assert-TestScriptCallOrder -ScriptPath $script:TvmBuilder @order -RequiredIndex 1 -Unconditional
    }

    It 'mounts the patches in the TVM build' {
        $patch = "shared/upstream/tvm-ffi/patches/$script:TvmFfiPatch"
        Assert-True (Test-Path -LiteralPath (Join-Path (Get-RepoRoot) $patch) -PathType Leaf) 'the mounted patch exists'
        $run = Get-TestDockerfileBuildRun -Path 'windows/Dockerfile.media-builder' -ScriptLeaf 'Build-TvmFromSource.ps1' -Stage 'media-tvm-built'
        Assert-True $run.Command.Contains("source=$patch,target=C:\bkmnt\patches\tvm-ffi\$script:TvmFfiPatch") 'the mount the build script looks in'
    }
}
