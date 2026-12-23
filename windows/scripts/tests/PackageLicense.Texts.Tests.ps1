#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Reads small packages with the real Python verifier. An MSI's two database lookups are replaced; Msi.LicenseTable.Tests.ps1 reads a real MSI.
$script:msiModule = Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsMsiLicense.Common.psm1'
Import-Module $script:msiModule -Force -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'WindowsPackageArchive.Fixture.psm1') -Force -DisableNameChecking
$script:textPython = Get-TestPython
# Two crates share the project license's name, and one its text.
$script:textFiles = [ordered]@{
    'app/LICENSE'                          = 'project terms'
    'app/licenses/cargo/one@1.0/LICENSE'   = 'project terms'
    'app/licenses/cargo/two@2.0/LICENSE'   = 'second crate'
    'app/demo.exe'                         = 'program'
}

function Get-TestTextTable([string]$Dir) {
    return [ordered]@{ 'LICENSE' = Join-Path $Dir 'app/LICENSE'; 'licenses' = Join-Path $Dir 'app/licenses' }
}

Describe 'Assert-PackageLicenses with a table of texts' {
    It 'finds every text in a folder, a ZIP and an MSIX, and fails for each one that is missing' {
        Invoke-InTestDir -Files $script:textFiles { param($dir)
            $texts = Get-TestTextTable $dir
            Assert-Match '3 declared license text' (Assert-PackageLicenses -Path (Join-Path $dir 'app') -Text $texts -PythonPath $script:textPython)
            foreach ($case in @(@{ Path = Join-Path $dir 'app.zip'; Prefix = 'app-1.0/' }, @{ Path = Join-Path $dir 'app.msix'; Prefix = '' })) {
                $pack = @{ Root = Join-Path $dir 'app' } + $case
                $check = { param($path) Assert-PackageLicenses -Path $path -Text $texts -Prefix $case.Prefix -PythonPath $script:textPython }
                Assert-Match '3 declared license text' (& $check (New-TestPackageArchive @pack))
                foreach ($lost in 'LICENSE', 'licenses/cargo/one@1.0/LICENSE', 'licenses/cargo/two@2.0/LICENSE') {
                    Assert-Throws { & $check (New-TestPackageArchive @pack -Drop $lost) 2>$null } -MessagePattern 'license verification failed'
                }
            }
        }
    }

    It 'fails without a text to look for' {
        Invoke-InTestDir -Files $script:textFiles { param($dir)
            $check = { param($name, $texts) Assert-PackageLicenses -Path (Join-Path $dir $name) -Text $texts -PythonPath $script:textPython 2>$null }
            Assert-Throws { & $check 'app' @{} } -MessagePattern 'license verification failed'
            $none = @{ licenses = (New-Item -ItemType Directory -Path (Join-Path $dir 'none')).FullName }
            Assert-Throws { & $check 'app' $none } -MessagePattern 'license verification failed'
            Assert-Throws { & $check 'app.msi' $none } -MessagePattern 'no license text in folder'
        }
    }

    It 'looks each text of an MSI up by its installed path below the given root' {
        Invoke-InTestDir -Files $script:textFiles { param($dir)
            $verifier = Join-Path $dir 'verifier.py'
            Set-Content -LiteralPath $verifier -Value 'import sys; print("|".join([*sys.argv[2:], *sorted(sys.stdin.read().splitlines())]))'
            & (Get-Module WindowsMsiLicense.Common) {
                Set-Item Function:script:Get-MsiInstalledFileId -Value { param($Path, $RelativePath, $RootDirectoryId) $RelativePath | ForEach-Object { "$RootDirectoryId<$_>" } }
                Set-Item Function:script:Get-MsiCabinetPattern -Value { param($Path, $FileId) $FileId | ForEach-Object { "a.cab::$_" } }
            }
            try {
                $report = Assert-PackageLicenses -Path (Join-Path $dir 'app.msi') -Text (Get-TestTextTable $dir) -MsiRoot 'APPDIR' -PythonPath $script:textPython -VerifierPath $verifier
            } finally { Import-Module $script:msiModule -Force -DisableNameChecking }
            $app = Join-Path $dir 'app'
            $expected = foreach ($name in 'LICENSE', 'licenses/cargo/one@1.0/LICENSE', 'licenses/cargo/two@2.0/LICENSE') {
                "a.cab::APPDIR<$name>=$((Get-Item -LiteralPath (Join-Path $app $name)).FullName)"
            }
            Assert-Equal (@('--require', '-') + $expected -join '|') $report
        }
    }
}
