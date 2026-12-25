#requires -Version 7.0
# mutation-gate: runs on the Windows lane

# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# The packagers and the signing are stand-ins; the licence check reads small packages with the real verifier.

BeforeAll {
    $script:Module = 'WindowsAppFolder.Common'
    Import-Module (Join-Path (Get-RepoRoot) "windows/scripts/modules/$script:Module.psm1") -Force -DisableNameChecking
    Import-Module (Join-Path $PSScriptRoot 'WindowsPackageArchive.Fixture.psm1') -Force -DisableNameChecking

    # A folder as an app build leaves it, with two licence texts and the runtime's notice.
    $script:Folder = @{
        'app/app.exe' = 'program'; 'app/lib/plugin.dll' = 'library'; 'app/vcruntime140.dll' = 'the runtime'
        'app/licenses/engine/LICENSE' = 'engine terms'; 'app/licenses/msvc-runtime/Redist.txt' = 'runtime terms'; 'app/data/NOTICES' = 'more terms'
        'LICENSE' = 'project terms'; 'own.pfx' = 'the certificate'
        # What a build that was stopped left in the work folder.
        'work/msix-signing/old.pfx' = 'its key'; 'work/msix-stage/old.dll' = 'its library'
    }

    function New-TestPlan([string]$Root) {
        return New-AppInstallerPlan -AppDir "$Root/app" -Manufacturer 'Maker' -Arch 'arm64' -OutBase "$Root/app-1.2-windows-arm64" -WorkDir "$Root/work" -LicenseFile "$Root/LICENSE"
    }

    # What the packager is given for an MSI of -Plan.
    function Invoke-MsiCase($Plan, [hashtable]$Options = @{}, [string]$ExeName = 'app.exe') {
        $script:Msi = $null
        Mock -ModuleName $script:Module Invoke-MsiPackage { $script:Msi = $PesterBoundParameters; Set-Content -LiteralPath $OutFile -Value 'msi' }
        New-AppMsi -Context ([pscustomobject]@{}) -Plan $Plan -ExeName $ExeName -ProductName 'App' -Version '1.2.0' @Options 6>$null
        return $script:Msi
    }
}

Describe 'the packages of an app folder' {
    It 'plans both installers and lists the folder''s licence texts, and refuses a folder without any' {
        Invoke-InTestDir -Files $script:Folder { param($dir)
            $plan = New-TestPlan $dir
            "$($plan.Msi)|$($plan.Msix)" | Should -Be "$dir/app-1.2-windows-arm64.msi|$dir/app-1.2-windows-arm64.msix"
            @($plan.Text.Keys | Sort-Object) | Should -Be 'data/NOTICES', 'licenses/engine/LICENSE', 'licenses/msvc-runtime/Redist.txt'
            Remove-Item -LiteralPath "$dir/app/licenses", "$dir/app/data" -Recurse
            { New-TestPlan $dir } | Should -Throw '*carries no licence text*'
        }
    }

    It 'builds the MSI from the hub''s frame, with every file of the folder and the plan''s maker and LICENSE' {
        Invoke-InTestDir -Files $script:Folder { param($dir)
            $plan = New-TestPlan $dir
            $extensions = 'WixToolset.UI.wixext', 'WixToolset.Firewall.wixext'
            $call = Invoke-MsiCase $plan @{ Extensions = $extensions; WixVariables = @{ UpgradeCode = 'U' } }
            $call.ContainsKey('WxsFile') | Should -BeFalse
            $call.Extensions | Should -Be $extensions
            "$($call.Manufacturer)|$($call.LicenseFile)|$($call.Arch)|$($call.WixVariables.UpgradeCode)" | Should -Be "Maker|$dir/LICENSE|arm64|U"
            Split-Path -Leaf $call.ExeSource | Should -Be 'app.exe'
            @($call.PayloadFiles | ForEach-Object { Split-Path -Leaf $_.Source } | Sort-Object) | Should -Be 'LICENSE', 'NOTICES', 'plugin.dll', 'Redist.txt', 'vcruntime140.dll'
            { Invoke-MsiCase $plan -ExeName 'other.exe' } | Should -Throw 'no other.exe in *'
        }
    }
}

Describe 'the MSIX of an app folder' {
    BeforeAll {
        # What the packager was given, and what the signing and staging folders held at that time.
        function Invoke-MsixCase([string]$Root, [hashtable]$Options = @{}) {
            $script:Msix = $null
            Mock -ModuleName $script:Module Invoke-MsixPackage {
                $script:Msix = @{ Call = $PesterBoundParameters; Keys = @(Get-ChildItem -LiteralPath $SigningRoot, $StagingDir -Name); Password = $env:MSIX_PFX_PASSWORD }
                Set-Content -LiteralPath $OutputPath -Value 'msix'
            }
            New-AppMsix -Context ([pscustomobject]@{}) -Plan (New-TestPlan $Root) -ManifestTemplate 'm.xml' -LogoPath 'logo.png' -Version '1.2.0.0' @Options 6>$null
            return $script:Msix
        }
    }

    It 'is signed as the maker with a throwaway certificate, whose public half alone stays' {
        Invoke-InTestDir -Files $script:Folder { param($dir)
            Invoke-WithEnv @{ MSIX_PFX_PASSWORD = 'before' } {
                $run = Invoke-MsixCase $dir
                "$($run.Call.SignerSubject)|$($run.Call.TokenMap['__PUBLISHER__'])|$($run.Call.TokenMap['__ARCH__'])" | Should -Be 'CN=Maker|CN=Maker|arm64'
                $run.Call.RequireSignature | Should -BeTrue
                $run.Keys | Should -Be 'test.pfx'
                $run.Password | Should -Not -Be 'before'
                $env:MSIX_PFX_PASSWORD | Should -Be 'before'
                Test-Path -LiteralPath "$dir/app-1.2-windows-arm64-testcert.cer" | Should -BeTrue
                Test-Path -LiteralPath "$dir/work/msix-signing" | Should -BeFalse
            }
        }
    }

    It 'takes a certificate with its password from the caller, and the publisher it is for' {
        Invoke-InTestDir -Files $script:Folder { param($dir)
            Invoke-WithEnv @{ MSIX_PFX_PASSWORD = 'secret' } {
                $run = Invoke-MsixCase $dir @{ Pfx = "$dir/own.pfx"; Publisher = 'CN=Other'; TokenMap = @{ '__IDENTITY_NAME__' = 'I' } }
                "$($run.Call.SignerSubject)|$($run.Call.TokenMap['__IDENTITY_NAME__'])|$($run.Keys)|$($run.Password)" | Should -Be 'CN=Other|I|own.pfx|secret'
                Test-Path -LiteralPath "$dir/app-1.2-windows-arm64-testcert.cer" | Should -BeFalse
            }
        }
    }

    It 'lets no manifest token replace the signer the package is checked against' {
        Invoke-InTestDir -Files $script:Folder { param($dir)
            { Invoke-MsixCase $dir @{ TokenMap = @{ '__PUBLISHER__' = 'CN=Other' } } } | Should -Throw
            Test-Path -LiteralPath "$dir/work/msix-signing" | Should -BeFalse
        }
    }
}

Describe 'the licence check of a finished package' {
    It 'accepts a ZIP and an MSIX with every text, and refuses one that lacks any' {
        Invoke-InTestDir -Files $script:Folder { param($dir)
            $plan = New-TestPlan $dir
            foreach ($case in @{ Path = "$dir/app.msix"; Prefix = '' }, @{ Path = "$dir/app.zip"; Prefix = 'app-1.2/' }) {
                $null = New-TestPackageArchive -Root "$dir/app" @case
                Assert-AppInstallerLicense -Plan $plan @case
                foreach ($text in $plan.Text.Keys) {
                    $null = New-TestPackageArchive -Root "$dir/app" @case -Drop $text
                    { Assert-AppInstallerLicense -Plan $plan @case 2>$null } | Should -Throw -Because "$($case.Path) lacks $text"
                }
            }
        }
    }

    It 'looks an MSI''s texts up below the folder the frame installs into, whichever id the product gives it' {
        Invoke-InTestDir -Files $script:Folder { param($dir)
            Mock -ModuleName $script:Module Assert-PackageMsvcRuntimeNotice { }
            Mock -ModuleName $script:Module Assert-PackageLicenses { }
            $plan = New-TestPlan $dir
            foreach ($facts in @{}, @{ FolderId = 'INSTALLFOLDER' }) {
                $null = Invoke-MsiCase $plan @{ WixVariables = $facts }
                Assert-AppInstallerLicense -Plan $plan -Path $plan.Msi
            }
            foreach ($root in 'APPLICATIONFOLDER', 'INSTALLFOLDER') {
                Should -Invoke -ModuleName $script:Module Assert-PackageLicenses -Exactly 1 -ParameterFilter { $Path -eq $plan.Msi -and $MsiRoot -ceq $root -and $Text.Count -eq 3 }
            }
            Should -Invoke -ModuleName $script:Module Assert-PackageMsvcRuntimeNotice -Exactly 2 -ParameterFilter { $Path -eq $plan.Msi -and (Test-Path -LiteralPath $RedistText) }
        }
    }
}
