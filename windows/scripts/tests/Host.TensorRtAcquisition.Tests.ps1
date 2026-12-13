#requires -Version 7.0
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT

Describe 'Install-Tensorrt archive acquisition' {
    foreach ($name in 'Get-TensorRtZipShaKey', 'Test-TensorRtZipArch', 'Find-TensorRtZipIn', 'Find-TensorRtStagedZip', 'Get-TensorRtZipUrl', 'Invoke-TensorRtZipDownload', 'Resolve-TensorRtZip') {
        . (Get-ScriptFunctionDefinition -ScriptPath 'windows/scripts/host/Install-Tensorrt.ps1' -FunctionName $name)
    }
    $script:trtAttempts = [System.Collections.Generic.List[string]]::new()
    $script:trtDownloadWorks = $true
    function Resolve-ContainerImageValue { '13.4' }
    function Invoke-DownloadWithRetry {
        param([string]$Url, [string]$ExpectSignature)
        $script:trtAttempts.Add($Url)
        if ($ExpectSignature -ne 'PK') { throw 'the download must refuse a non-zip answer' }
        if (-not $script:trtDownloadWorks) { throw 'download rejected' }
    }

    It 'prefers the newest repo archive of the target arch before a public download, an unnamed one counting as amd64 (mutation)' {
        Invoke-InTestDir {
            param($dir)
            $repo = Join-Path $dir 'repo'
            $public = Join-Path $dir 'public'
            New-Item -ItemType Directory -Path $repo, $public | Out-Null
            $amd = 'TensorRT-Enterprise-10.4.0.1-Windows-amd64-cuda-13.4-Release-external.zip'
            $arm = 'TensorRT-Enterprise-11.5.0.63-Windows-arm64-cuda-13.5-Release-external.zip'
            foreach ($name in 'TensorRT-10.2.zip', $amd, $arm) { Set-Content -LiteralPath (Join-Path $repo $name) -Value fixture }
            Set-Content -LiteralPath (Join-Path $public 'TensorRT-11.0.zip') -Value fixture
            Assert-Equal (Join-Path $repo $amd) (Find-TensorRtStagedZip -RepoDir $repo -Arch amd64 -PublicDir $public 6>$null) 'never the newer arm64 zip'
            Assert-Equal (Join-Path $repo $arm) (Find-TensorRtStagedZip -RepoDir $repo -Arch arm64 -PublicDir $public 6>$null)
            Remove-Item -LiteralPath (Join-Path $repo $arm)
            Assert-Equal $null (Find-TensorRtStagedZip -RepoDir $repo -Arch arm64 -PublicDir $public 6>$null) 'an amd64 zip never stands in for arm64'
        }
    }

    It 'names the TensorRT 11 zip NVIDIA serves for the pin and the image CUDA line' {
        Assert-Equal 'https://developer.nvidia.com/downloads/compute/machine-learning/tensorrt/11.4.0/zip/TensorRT-Enterprise-11.4.0.106-Windows-amd64-cuda-13.4-Release-external.zip' (Get-TensorRtZipUrl -Version '11.4.0.106' -Cuda '13.4' -Arch amd64)
    }

    It 'names the arm64 zip for the cross lane and grades each arch against its own pin (mutation)' {
        Assert-Equal 'https://developer.nvidia.com/downloads/compute/machine-learning/tensorrt/11.5.0/zip/TensorRT-Enterprise-11.5.0.63-Windows-arm64-cuda-13.5-Release-external.zip' (Get-TensorRtZipUrl -Version '11.5.0.63' -Cuda '13.5' -Arch arm64)
        Assert-Equal 'TENSORRT_ZIP_SHA256' (Get-TensorRtZipShaKey -Arch amd64)
        Assert-Equal 'TENSORRT_WINDOWS_ARM64_ZIP_SHA256' (Get-TensorRtZipShaKey -Arch arm64)
        Assert-Throws { Get-TensorRtZipShaKey -Arch x86 } -MessagePattern 'amd64 and arm64 only'
        $pins = ConvertFrom-VersionsEnv -Path (Join-Path (Get-RepoRoot) 'linux/scripts/01-core/versions.env')
        Assert-Match '^[0-9a-f]{64}$' $pins['TENSORRT_WINDOWS_ARM64_ZIP_SHA256'] 'the arm64 zip is pinned'
        Assert-True ($pins['TENSORRT_WINDOWS_ARM64_ZIP_SHA256'] -ne $pins['TENSORRT_ZIP_SHA256']) 'one zip per arch, never the amd64 hash twice'
    }


    It 'forwards the target arch and the arm64 pin to the extract stage' {
        $wiring = [ordered]@{
            'windows/Dockerfile.nvidia'  = @('ARG WINDOWS_TARGET_ARCH=amd64', 'ARG TENSORRT_WINDOWS_ARM64_ZIP_SHA256=', '-TargetArch $env:WINDOWS_TARGET_ARCH; `')
            'windows/Build-Buildkit.ps1' = @("TENSORRT_WINDOWS_ARM64_ZIP_SHA256    = Get-Ver 'TENSORRT_WINDOWS_ARM64_ZIP_SHA256'", 'WINDOWS_TARGET_ARCH      = $TargetArch')
        }
        Assert-TestScriptWiring -Wiring $wiring -ReasonPrefix 'forwards'
    }

    It 'downloads only the CUDA pin and reports success only on a fetched archive' {
        $script:trtAttempts.Clear()
        $script:trtDownloadWorks = $true
        Assert-True (Invoke-TensorRtZipDownload -Version '11.4.0.106' -Destination 'fixture.zip' -Arch amd64 6>$null)
        Assert-Equal 1 $script:trtAttempts.Count
        Assert-Match 'cuda-13\.4-Release-external\.zip$' $script:trtAttempts[0]
        $script:trtAttempts.Clear()
        $script:trtDownloadWorks = $false
        Assert-False (Invoke-TensorRtZipDownload -Version '11.4.0.106' -Destination 'fixture.zip' -Arch amd64 6>$null)
        Assert-Equal 1 $script:trtAttempts.Count
    }

    It 'throws instead of continuing without TensorRT when nothing is staged and the download fails' {
        Invoke-InTestDir {
            param($dir)
            $script:trtDownloadWorks = $false
            Assert-Throws { Resolve-TensorRtZip -RepoDir $dir -Version '11.4.0.106' -Destination (Join-Path $dir 't.zip') -Arch amd64 6>$null } -MessagePattern 'nvidia lane needs TensorRT'
            Assert-Throws { Resolve-TensorRtZip -RepoDir $dir -Version '' -Destination (Join-Path $dir 't.zip') -Arch amd64 6>$null } -MessagePattern 'TENSORRT_VERSION is empty'
        }
    }

    It 'takes a staged zip before downloading and the download when nothing is staged' {
        Invoke-InTestDir {
            param($dir)
            $script:trtAttempts.Clear()
            $script:trtDownloadWorks = $true
            $dest = Join-Path $dir 't.zip'
            Assert-Equal $dest (Resolve-TensorRtZip -RepoDir $dir -Version '11.4.0.106' -Destination $dest -Arch amd64 6>$null)
            Assert-Equal 1 $script:trtAttempts.Count
            $staged = Join-Path $dir 'TensorRT-Enterprise-11.4.0.106-Windows-amd64-cuda-13.4-Release-external.zip'
            Set-Content -LiteralPath $staged -Value fixture
            $script:trtAttempts.Clear()
            Assert-Equal $staged (Resolve-TensorRtZip -RepoDir $dir -Version '11.4.0.106' -Destination $dest -Arch amd64 6>$null)
            Assert-Equal 0 $script:trtAttempts.Count
        }
    }

    It 'leaves no graceful skip in the installer or the extract stage' {
        $installer = Get-Content -Raw -LiteralPath (Join-Path (Get-RepoRoot) 'windows/scripts/host/Install-Tensorrt.ps1')
        Assert-False ($installer -match 'WITHOUT TensorRT') 'the installer still carries the graceful skip'
        $tree = Get-Content -Raw -LiteralPath (Join-Path (Get-RepoRoot) 'windows/scripts/build/Set-TensorrtTree.ps1')
        Assert-Match "absent after Install-Tensorrt\.ps1" $tree
    }

    It 'requires the TensorRT tree in the smoke gate of an nvidia image' {
        $smoke = Get-Content -Raw -LiteralPath (Join-Path (Get-RepoRoot) 'windows/scripts/build/Test-Container.ps1')
        Assert-Match ([regex]::Escape("if (`$ExpectGpu) { Assert-Test -Name 'TensorRT runtime staged (-ExpectGpu)' -Condition { `$script:tensorRtStaged }")) $smoke
    }

    # Wording only: the download, its SHA pin and a real Windows -Gpu run are not exercised here.
    It 'asks for no hand-staged zip: the pin says the lane downloads it, and no message asks for a re-stage' {
        $pin = [IO.File]::ReadAllText((Join-Path (Get-RepoRoot) 'linux/scripts/01-core/versions.env'))
        Assert-True ($pin.Contains('downloads the pinned zip itself')) 'the pin says the lane downloads the zip'
        $messages = foreach ($rel in 'windows/scripts/build/Set-TensorrtTree.ps1', 'windows/scripts/build/Copy-TensorrtRuntime.ps1') {
            [IO.File]::ReadAllText((Join-Path (Get-RepoRoot) $rel))
        }
        $all = $pin + ($messages -join "`n")
        foreach ($stale in 'fails without it', 'Re-stage the zip', 'no zip staged') {
            Assert-False ($all.Contains($stale)) "'$stale' asks for a hand-staged zip"
        }
    }
}
