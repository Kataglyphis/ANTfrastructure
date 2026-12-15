#requires -Version 7.0
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT
# Archive and copied-byte checks do not prove ARM64 payload execution.

Describe 'Export-Arm64Bundle: packs a real bundle or throws' {
    BeforeAll {
    $script:exportScript = Join-Path $PSScriptRoot '..\build\Export-Arm64Bundle.ps1'
    $script:work = New-TestDir -Prefix 'export-arm64bundle-'
    $real = Join-Path $script:work 'real'
    $empty = Join-Path $script:work 'empty'
    $script:out = Join-Path $script:work 'out'
    Write-TestFileTree -Root $real -Files @{ 'BUNDLE-ENV.ps1' = ''; 'python/python.exe' = 'fake' }
    foreach ($name in 'onnxruntime.dll', 'onnxruntime_providers_shared.dll', 'DirectML.dll') {
        New-OrtTestPe -Path (Join-Path $real "lib/onnxruntime-source/bin/$name") -Text @($name)
    }
    [void](New-Item -ItemType Directory -Force -Path $empty)
    }

    It 'refuses a root without BUNDLE-ENV.ps1' {
        Assert-Throws { & $script:exportScript -BundleRoot $empty -OutDir $script:out } 'empty root' -MessagePattern 'BUNDLE-ENV'
    }

    It 'refuses a root without the bundle python' {
        $noPy = Join-Path $script:work 'nopy'
        [void](New-Item -ItemType Directory -Force -Path $noPy)
        Set-Content -Path (Join-Path $noPy 'BUNDLE-ENV.ps1') -Value '# fake'
        Assert-Throws { & $script:exportScript -BundleRoot $noPy -OutDir $script:out } 'no python' -MessagePattern 'python'
    }

    It 'packs the root and copies the gate script beside the zip' {
        & $script:exportScript -BundleRoot $real -OutDir $script:out
        Assert-True (Test-Path (Join-Path $script:out 'bundle.zip')) 'the zip exists'
        Assert-True (Test-Path (Join-Path $script:out 'Test-Arm64Bundle.ps1')) 'the gate script travels with it'
        $helper = Join-Path (Get-RepoRoot) 'linux\scripts\02-toolchain\python\free-threaded-wheel.py'
        Assert-Equal (Get-FileHash $helper).Hash (Get-FileHash (Join-Path $script:out 'free-threaded-wheel.py')).Hash 'and the helper the gate proves the cp3XYt twins with'
        foreach ($companion in @{ 'genai-guidance-smoke.py' = 'windows\scripts\build\genai-guidance-smoke.py'; 'tiny-genai-model.py' = 'linux\scripts\lib\tiny-genai-model.py' }.GetEnumerator()) {
            $src = Join-Path (Get-RepoRoot) $companion.Value
            Assert-Equal (Get-FileHash $src).Hash (Get-FileHash (Join-Path $script:out $companion.Key)).Hash "and $($companion.Key), which the GenAI schema step runs (LAI-H2)"
        }
        foreach ($module in 'WindowsGstPlugins.Common.psm1', 'WindowsFolderList.Common.psm1', 'WindowsTargetArch.Common.psm1',
            'WindowsScripts.Shared.psm1', 'WindowsArm64Acceptance.Common.psm1', 'WindowsPythonWheel.Common.psm1', 'WindowsOrtDmlCheck.Common.psm1') {
            $src = Join-Path (Get-RepoRoot) "windows\scripts\modules\$module"
            Assert-Equal (Get-FileHash $src).Hash (Get-FileHash (Join-Path $script:out $module)).Hash "and $module, which a gate step imports"
        }
    }

    It 'the zip expands to the bundle markers' {
        $dest = Join-Path $script:work 'extract'
        Expand-Archive -LiteralPath (Join-Path $script:out 'bundle.zip') -DestinationPath $dest -Force
        Assert-True (Test-Path (Join-Path $dest 'BUNDLE-ENV.ps1')) 'BUNDLE-ENV.ps1 extracts'
        Assert-True (Test-Path (Join-Path $dest 'python\python.exe')) 'python extracts'
        foreach ($name in 'onnxruntime.dll', 'onnxruntime_providers_shared.dll', 'DirectML.dll') {
            Assert-Equal (Get-FileHash (Join-Path $real "lib/onnxruntime-source/bin/$name")).Hash (Get-FileHash (Join-Path $dest "bin/$name")).Hash 'the chain DLL is beside gst-launch in the finished ZIP'
            Assert-False (Test-Path -LiteralPath (Join-Path $real "bin/$name")) 'export leaves the image tree unchanged'
        }
    }

    AfterAll { Remove-TestDir -Path $script:work }
}
