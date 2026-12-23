#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Runs New-PortableBundle's own check on small packages with the real Python verifier; a ZIP stands in for the MSI and the setup.
foreach ($name in 'WindowsSourceBuild.GraphFixture', 'WindowsPackageArchive.Fixture') { Import-Module (Join-Path $PSScriptRoot "$name.psm1") -DisableNameChecking -ErrorAction Stop }
$script:cpackTexts = [ordered]@{
    'share/licenses/app/LICENSE'                = 'project terms'
    'share/licenses/third-party/zlib/zlib.h.txt' = 'zlib terms'
    'Resources/model/model.NOTICE'              = 'where the model is from'
    'Resources/model/CC-BY-4.0.txt'             = 'the model''s terms'
    'Resources/copying.txt'                     = 'other terms'
}

# A build folder whose install tree holds the texts. In the module, only what needs Windows or Visual Studio is replaced.
function New-LicenseTextBuild([string]$Dir) {
    Import-TestRepoModule 'WindowsMsiLicense.Common', 'WindowsCrossBundle.Common'
    $tree = Join-Path $Dir 'tree'
    Write-TestFileTree -Root $tree -Files $script:cpackTexts
    New-OrtTestPe -Path (Join-Path $tree 'bin/app.exe') -Import KERNEL32.dll -Machine 0xAA64
    $install = { param($File, [string[]]$Arguments) $null = $File; Copy-Item -LiteralPath $tree -Destination $Arguments[$Arguments.IndexOf('--prefix') + 1] -Recurse }
    $options = @{ BuildDir = Join-Path $Dir 'build'; DistDir = Join-Path $Dir 'dist'; Arch = 'arm64'; SearchDirectory = $tree; Runner = $install.GetNewClosure() }
    $null = New-Item -ItemType Directory -Path $options.BuildDir
    $build = New-TestCallState @{ Tree = $tree; Options = $options; Python = Get-TestPython; Opened = Join-Path $Dir 'opened.zip' }
    & (Get-Module WindowsCrossBundle.Common) { param($state)
        $script:testBuild = $state
        Set-Item Function:script:Test-NsisSetup -Value { $true }
        # The runtime's notice reaches the bundle after the install, so no installer can have it.
        Set-Item Function:script:Copy-MsvcRuntimeNotice -Value { param($Root) Write-TestFileTree -Root $Root -Files @{ 'licenses/msvc-runtime/Redist.txt' = 'runtime terms' }; Join-Path $Root 'licenses/msvc-runtime/Redist.txt' }
        Set-Item Function:script:Assert-PackageMsvcRuntimeNotice -Value { param($Path, $RedistText) $script:testBuild.Calls.Add("$(Split-Path $Path -Leaf) $(Split-Path $RedistText -Leaf)") }
        Set-Item Function:script:Assert-PackageLicenses -Value { param($Path, $Text, $Prefix, $MsiRoot)
            Copy-Item -LiteralPath $Path -Destination $script:testBuild.Opened
            $before = if ($Path -like '*.msi') { "$MsiRoot/" } else { $Prefix }
            WindowsMsiLicense.Common\Assert-PackageLicenses -Path $script:testBuild.Opened -Text $Text -Prefix $before -PythonPath $script:testBuild.Python 2> $null
        }
    } $build
    return $build
}

# What CPack packs from the install tree: one package of -Name, without the text -Lost.
function New-StandInInstaller($Build, [string]$Name, [string]$Lost = '') {
    $prefix = @{ '.zip' = 'app-1.0/'; '.msi' = 'INSTALL_ROOT/'; '.exe' = '' }[[IO.Path]::GetExtension($Name)]
    $null = New-TestPackageArchive -Root $Build.Tree -Path (Join-Path $Build.Options.BuildDir $Name) -Prefix $prefix -Drop $Lost
}

Describe 'New-PortableBundle compares every license text with each installer' {
    It 'copies out complete packages, and asks none for a text that only the bundle got' {
        Invoke-InTestDir { param($dir)
            $build = New-LicenseTextBuild $dir
            foreach ($name in 'app-1.0.zip', 'app-1.0.msi', 'app-1.0.exe') { New-StandInInstaller $build $name }
            $options = $build.Options
            $bundle = New-PortableBundle @options
            Assert-Equal 'app-1.0.exe app-1.0.msi app-1.0.zip' (($bundle.Installers | Sort-Object) -join ' ')
            Assert-True (Test-Path -LiteralPath (Join-Path $bundle.Bundle 'licenses/msvc-runtime/Redist.txt'))
            Assert-Equal 'app-1.0.exe Redist.txt,app-1.0.msi Redist.txt,app-1.0.zip Redist.txt' (($build.Calls | Sort-Object) -join ',')
        }
    }

    foreach ($installer in 'app-1.0.zip', 'app-1.0.msi', 'app-1.0.exe') {
        It "refuses $installer for each text that is missing, before it copies anything out" {
            Invoke-InTestDir { param($dir)
                $build = New-LicenseTextBuild $dir
                $options = $build.Options
                foreach ($lost in $script:cpackTexts.Keys) {
                    New-StandInInstaller $build $installer -Lost $lost
                    Assert-Throws { New-PortableBundle @options } -MessagePattern 'license verification failed' -Message "$installer lacks $lost"
                    Assert-Equal 0 @(Get-ChildItem -LiteralPath (Join-Path $options.DistDir 'packages')).Count
                }
                New-StandInInstaller $build $installer
                Assert-Equal $installer ((New-PortableBundle @options).Installers -join ' ') 'the same package with every text passes'
            }
        }
    }

    It 'refuses the packages of an install tree without any license text' {
        Invoke-InTestDir { param($dir)
            $build = New-LicenseTextBuild $dir
            foreach ($folder in 'share', 'Resources') { Remove-Item -LiteralPath (Join-Path $build.Tree $folder) -Recurse }
            New-StandInInstaller $build 'app-1.0.zip'
            $options = $build.Options
            Assert-Throws { New-PortableBundle @options } -MessagePattern 'license verification failed'
        }
    }
}
Import-TestRepoModule 'WindowsCrossBundle.Common'
