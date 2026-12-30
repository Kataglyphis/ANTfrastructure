#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Reads small packages with the real Python verifier. Off Windows an MSI's database lookups are replaced.
$script:payloadModule = Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsPackageBinary.Common.psm1'
Import-Module $script:payloadModule -Force -DisableNameChecking
foreach ($fixture in 'WindowsPackageArchive', 'WindowsMsiDatabase') { Import-Module (Join-Path $PSScriptRoot "$fixture.Fixture.psm1") -Force -DisableNameChecking }
$script:payloadFiles = [ordered]@{
    'app/bin/demo.exe'        = 'program'
    'app/bin/onnxruntime.dll' = 'core'
    'app/bin/DirectML.dll'    = 'directml'
    'app/bin/models/net.onnx' = 'weights'
}

function Get-TestPayload([string]$Dir, [string]$Root = 'app') {
    $files = @{}
    foreach ($name in $script:payloadFiles.Keys) { $files[$name.Substring($Root.Length + 1)] = Join-Path $Dir $name }
    return $files
}

Describe 'Assert-PackagePayload' {
    # An MSIX has the program's folder at its top.
    foreach ($layout in @{ Kind = 'zip'; Root = 'app'; Bin = 'bin/'; Prefix = 'app-1.0/' }, @{ Kind = 'msix'; Root = 'app/bin'; Bin = ''; Prefix = '' }) {
        It "wants every file of a $($layout.Kind) unchanged and no other ONNX Runtime DLL" {
            Invoke-InTestDir -Files $script:payloadFiles { param($dir)
                $files = Get-TestPayload $dir $layout.Root
                $bin = Join-Path $dir 'app/bin'
                $check = { param([string]$Lost)
                    $package = New-TestPackageArchive -Root (Join-Path $dir $layout.Root) -Path (Join-Path $dir "demo.$($layout.Kind)") -Prefix $layout.Prefix -Drop $Lost
                    Assert-PackagePayload -Path $package -File $files -Prefix $layout.Prefix 2>$null
                }
                & $check
                foreach ($name in $files.Keys) { Assert-Throws { & $check $name } -MessagePattern 'verification failed|missing a required ORT family file' }
                foreach ($stray in 'onnxruntime_providers_cuda.dll', 'plugins/onnxruntime.dll') {
                    $added = New-Item -ItemType File -Force -Path (Join-Path $bin $stray) -Value 'stray'
                    Assert-Throws { & $check } -MessagePattern 'unexpected'
                    Remove-Item -LiteralPath $added.FullName
                }
                $files["$($layout.Bin)models/net.onnx"] = Join-Path $bin 'demo.exe'
                Assert-Throws { & $check } -MessagePattern 'binary verification failed'
            }
        }
    }

    It 'refuses a list without an ONNX Runtime DLL, or with two folders of them' {
        $pattern = 'must name its ONNX Runtime DLLs, all in one folder'
        Assert-Throws { Assert-PackagePayload -Path 'app.zip' -File @{ 'bin/demo.exe' = 'demo.exe' } } -MessagePattern $pattern
        Assert-Throws { Assert-PackagePayload -Path 'app.zip' -File @{ 'bin/onnxruntime.dll' = 'a'; 'DirectML.dll' = 'b' } } -MessagePattern $pattern
    }

    It 'takes the GenAI DLLs from one folder of their own, and from nowhere else' {
        $names = 'ort/onnxruntime.dll', 'genai/onnxruntime-genai.dll', 'genai/onnxruntime-genai-cuda.dll'
        foreach ($stray in '', 'ort/onnxruntime-genai.dll', 'genai/onnxruntime.dll', 'genai/onnxruntime-genai-extra.dll') {
            $content = @{}
            foreach ($name in $names + $stray -ne '') { $content["app/$name"] = $name }
            Invoke-InTestDir -Files $content { param($dir)
                $files = @{}
                foreach ($name in $names) { $files[$name] = Join-Path $dir "app/$name" }
                $zip = New-TestPackageArchive -Root (Join-Path $dir 'app') -Path (Join-Path $dir 'demo.zip') -Prefix 'app-1.0/'
                $check = { Assert-PackagePayload -Path $zip -File $files -Prefix 'app-1.0/' }
                if ($stray) { Assert-Throws $check -MessagePattern 'unexpected'; return }
                & $check
                $files['ort/onnxruntime-genai-cuda.dll'] = $files['genai/onnxruntime-genai-cuda.dll']
                Assert-Throws $check -MessagePattern 'must name the GenAI DLLs in one folder'
            }
        }
    }

    It 'finds the files of an MSI below its root folder' {
        Invoke-InTestDir -Files $script:payloadFiles { param($dir)
            $files = Get-TestPayload $dir
            $msi = Join-Path $dir 'app.msi'
            $check = { param($name) Assert-PackagePayload -Path $msi -File $files -MsiRoot APPDIR -MsiRootName $name }
            if ($IsWindows) {
                New-TestMsiFromFolder -Root (Join-Path $dir 'app') -Path $msi
                & $check app
                Assert-Throws { & $check Other } -MessagePattern "expected 'Other'"
                Set-Content -LiteralPath $files['bin/demo.exe'] -Value 'other program'
                Assert-Throws { & $check app 2>$null } -MessagePattern 'binary verification failed'
                return
            }
            $null = New-Item -ItemType File -Path $msi
            & (Get-Module WindowsPackageBinary.Common) {
                Set-Item Function:script:Get-MsiInstalledFileNames -Value { param($Path) 'demo.exe', 'ONNXRU~1.DLL|onnxruntime.dll', 'DirectML.dll', 'net.onnx' }
                Set-Item Function:script:Get-MsiInstalledFileId -Value { param($Path, $RelativePath, $RootDirectoryId, $RootDirectoryName) $RelativePath | ForEach-Object { "$RootDirectoryId($RootDirectoryName)/$_" } }
                Set-Item Function:script:Assert-PackageBinary -Value { param($Path, $Member, $SourcePath) for ($i = 0; $i -lt $Member.Count; $i++) { "$($Member[$i])=$($SourcePath[$i])" } }
            }
            try { $rules = @(& $check app) } finally { Import-Module $script:payloadModule -Force -DisableNameChecking }
            Assert-Equal ((@($files.Keys | ForEach-Object { "APPDIR(app)/$_=$($files[$_])" }) | Sort-Object) -join '|') (($rules | Sort-Object) -join '|')
        }
    }
}
