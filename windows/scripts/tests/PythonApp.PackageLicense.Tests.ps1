#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Runs the packager's text check on a small ZIP and checks where it is called; the image lane builds real ZIP, MSI and MSIX packages.
foreach ($name in 'modules/WindowsMsiLicense.Common', 'modules/WindowsMsvcRuntimeNotice.Common', 'modules/WindowsSourceOffer.Build', 'modules/WindowsSourceOffer.Common',
    'tests/WindowsSourceOffer.Fixture', 'tests/WindowsPackageArchive.Fixture') {
    Import-Module (Join-Path (Get-RepoRoot) "windows/scripts/$name.psm1") -Force -DisableNameChecking
}
$script:packager = 'windows/scripts/python/New-PythonAppPackage.ps1'
# Linux runners name the interpreter python3.
if (-not (Get-Command python -ErrorAction SilentlyContinue)) { Set-Alias -Name python -Value python3 -Scope Global }

Describe 'Python application package license checks' {
    It 'refuses a package without any one of the texts it owes' {
        Invoke-InTestDir { param($dir)
            $image = New-SourceOfferFixture -Dir (Join-Path $dir 'image')
            $null = Publish-NativeSourceOffer @image
            $bundle = Join-Path $dir 'app'
            $ort = 'runtime/Lib/site-packages/onnxruntime'
            Write-TestFileTree -Root $bundle -Files ([ordered]@{
                    'LICENSE' = 'project terms'; "$ort/LICENSE" = 'runtime terms'; "$ort/ThirdPartyNotices.txt" = 'runtime notices'
                    'runtime/msvcp140.dll' = 'MZ'; 'licenses/msvc-runtime/Redist.txt' = 'redist list'; 'runtime/Lib/site-packages/cv2/bin/avcodec-63.dll' = 'MZ'
                })
            # The names the packager's function reads from its script.
            $script:licensePath = Join-Path $bundle 'LICENSE'; $script:ortLicenses = Join-Path $bundle $ort
            $script:msvcRedist = Join-Path $bundle 'licenses/msvc-runtime/Redist.txt'
            $ffmpegOffer = @{ Root = $image.Root; Owner = 'ffmpeg'; Bundle = $bundle; Indicator = 'avcodec-*.dll' }
            $null = Copy-NativeSourceOffer @ffmpegOffer
            . (Get-ScriptFunctionDefinition -ScriptPath $script:packager -FunctionName 'Assert-PythonAppPackageTexts')

            $pack = @{ Root = $bundle; Path = Join-Path $dir 'app.zip'; Prefix = 'app-1.0/' }
            $check = { Assert-PythonAppPackageTexts -Path $pack.Path -Prefix 'app-1.0/' 2>$null }
            $null = New-TestPackageArchive @pack
            & $check
            foreach ($lost in 'LICENSE', "$ort/LICENSE", "$ort/ThirdPartyNotices.txt", 'licenses/msvc-runtime/Redist.txt', 'licenses/ffmpeg-source/SOURCE-OFFER.txt') {
                $null = New-TestPackageArchive @pack -Drop $lost
                Assert-Throws $check -Message "without $lost" -MessagePattern 'license verification failed|ships only with its notice'
            }
        }
    }

    It 'checks each format once it is built, also with -SkipTest' {
        foreach ($case in @(
                @{ Function = 'Invoke-ZipPackage'; Build = 'tar.exe'; Check = 'Assert-PythonAppPackageTexts -Path $zip -Prefix "$stem/"' }
                @{ Function = 'Invoke-MsiAppPackage'; Build = 'New-PythonAppMsi'; Check = 'Assert-PythonAppPackageTexts -Path $msi' }
                @{ Function = 'Invoke-MsixAppPackage'; Build = "'makeappx.exe'"; Check = 'Assert-PythonAppPackageTexts -Path $msix' })) {
            $body = (Get-ScriptFunctionDefinition -ScriptPath $script:packager -FunctionName $case.Function).ToString()
            $built = $body.IndexOf($case.Build); $checked = $body.IndexOf($case.Check); $tested = $body.IndexOf('if (-not $test)')
            Assert-True ($built -ge 0 -and $built -lt $checked -and $checked -lt $tested) "$($case.Function): built at $built, checked at $checked, tested from $tested"
        }
    }

    It 'takes ONNX Runtime''s texts from its wheel and puts FFmpeg''s sources beside the packages' {
        Assert-Equal 1 @(Get-TestScriptCommands -ScriptPath $script:packager -Name 'Resolve-PythonOrtLicenses').Count
        $bundleText = Get-RepoText 'windows/scripts/python/New-PythonAppBundle.ps1'
        $copyAt = $bundleText.IndexOf('Copy-PythonAppFfmpegOffer -Bundle $bundle')
        Assert-True ($copyAt -gt $bundleText.IndexOf('Install-PythonAppChainOpenCv @cv2Args')) 'the bundle copies the offer after cv2\bin holds FFmpeg'
        $packageText = Get-RepoText $script:packager
        $exportAt = $packageText.IndexOf("Export-NativeSourceArchive -Offer `$ffmpegOffer -Destination (Join-Path `$OutDir 'source-offer')")
        Assert-True ($exportAt -gt $packageText.IndexOf("'msix' { Invoke-MsixAppPackage }")) 'the release sources go beside the packages, under the collected packages folder'
    }
}
