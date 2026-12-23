#requires -Version 7.0
# mutation-gate: runs on the Windows lane
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Reads real MSI tables through the Windows Installer COM API, which only a Windows host has.
Import-Module (Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsMsiLicense.Common.psm1') -Force -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'WindowsMsiDatabase.Fixture.psm1') -Force -DisableNameChecking

function Clear-TestMsiReference {
    param($Object)
    & (Get-Module WindowsMsiLicense.Common) { param($value) Clear-MsiLicenseComReference $value } $Object
}

function New-MsiLicenseTableFixture {
    param([Parameter(Mandatory)][string]$Path)
    & (Get-Module WindowsMsiLicense.Common) { param($path, $body) Invoke-WithMsiLicenseDatabase -Path $path -Mode 3 -Body $body } $Path {
        param($database)
        $view = $null
        try {
            $statements = @(
                'CREATE TABLE `File` (`File` CHAR(72) NOT NULL, `FileName` CHAR(255) NOT NULL, `Sequence` SHORT NOT NULL PRIMARY KEY `File`)',
                'INSERT INTO `File` (`File`, `FileName`, `Sequence`) VALUES (''payloadA'', ''NOTICE~1.Z|NOTICES.Z'', 1)',
                'INSERT INTO `File` (`File`, `FileName`, `Sequence`) VALUES (''payloadB'', ''same.txt'', 2)',
                'INSERT INTO `File` (`File`, `FileName`, `Sequence`) VALUES (''payloadC'', ''same.txt'', 3)',
                'INSERT INTO `File` (`File`, `FileName`, `Sequence`) VALUES (''payloadD'', ''second.txt'', 4)',
                'CREATE TABLE `Media` (`DiskId` SHORT NOT NULL, `LastSequence` SHORT NOT NULL, `Cabinet` CHAR(255) PRIMARY KEY `DiskId`)',
                'INSERT INTO `Media` (`DiskId`, `LastSequence`, `Cabinet`) VALUES (1, 2, ''#cab1.cab'')',
                'INSERT INTO `Media` (`DiskId`, `LastSequence`, `Cabinet`) VALUES (2, 4, ''#cab2.cab'')'
            )
            foreach ($sql in $statements) {
                $view = $database.OpenView($sql)
                $null = $view.Execute(); $null = $view.Close()
                Clear-TestMsiReference $view; $view = $null
            }
            $null = $database.Commit()
        } finally { Clear-TestMsiReference $view }
    }
}

Describe 'MSI license tables on a real database' {
    if ($IsWindows) {
        It 'reads an actual MSI table, closes its handles and refuses ambiguous names' {
            Invoke-InTestDir { param($dir)
                $msi = Join-Path $dir 'file table.msi'
                New-MsiLicenseTableFixture -Path $msi
                Assert-Equal 'payloadA' (Get-MsiLicenseFileId -Path $msi -FileName 'NOTICES.Z')
                Assert-Equal 'payloadA' (Get-MsiLicenseFileId -Path $msi -FileName 'NOTICE~1.Z')
                Assert-Equal 'cab1.cab::payloadA' (Get-MsiCabinetPattern -Path $msi -FileId 'payloadA')
                Assert-Equal 'cab2.cab::payloadC cab1.cab::payloadB' ((Get-MsiCabinetPattern -Path $msi -FileId 'payloadC', 'payloadB') -join ' ')
                Assert-Throws { Get-MsiLicenseFileId -Path $msi -FileName 'same.txt' } -MessagePattern 'matched 2 rows'
                Assert-Throws { Get-MsiLicenseFileId -Path $msi -FileName 'missing' } -MessagePattern 'matched 0 rows'
                Rename-Item -LiteralPath $msi -NewName 'renamed.msi' -ErrorAction Stop
            }
        }

        It 'reads a file name in the database code page' {
            Invoke-InTestDir -Files @{ 'codepage.idt' = "`r`n`r`n1252`t_ForceCodepage`r`n" } { param($dir)
                $msi = Join-Path $dir 'names.msi'; $name = "$([char]0xDC)berblick.txt"
                New-MsiLicenseTableFixture -Path $msi
                & (Get-Module WindowsMsiLicense.Common) { param($path, $folder, $body) Invoke-WithMsiLicenseDatabase -Path $path -Mode 1 -ArgumentList $folder -Body $body } $msi $dir {
                    param($database, $folder)
                    $null = $database.Import($folder, 'codepage.idt'); $null = $database.Commit()
                }
                Invoke-TestMsiStatement -Path $msi -Statement ('INSERT INTO `File` (`File`, `FileName`, `Sequence`) VALUES (''named'', ''{0}'', 5)' -f $name)
                $names = @(Get-MsiInstalledFileNames -Path $msi)
                Assert-Equal '5 True' "$($names.Count) $($names -ccontains $name)"
            }
        }

        It 'returns each row of a query as strings, numbers included' {
            Invoke-InTestDir { param($dir)
                $msi = Join-Path $dir 'rows.msi'
                New-MsiLicenseTableFixture -Path $msi
                $rows = @(Get-MsiRow -Path $msi -Query 'SELECT `File`, `Sequence` FROM `File` WHERE `FileName` = ''same.txt''')
                Assert-Equal 'payloadB=2 payloadC=3' (($rows | ForEach-Object { $_ -join '=' }) -join ' ')
                Assert-Equal 1 @(Get-MsiRow -Path $msi -Query 'SELECT `Cabinet` FROM `Media` WHERE `DiskId` = 1').Count
                Assert-Equal 0 @(Get-MsiRow -Path $msi -Query 'SELECT `File` FROM `File` WHERE `FileName` = ''none''').Count
            }
        }

        It 'batches exact filename mappings across cabinets in one verifier call' {
            Invoke-InTestDir { param($dir)
                $msi = Join-Path $dir 'batch.msi'; $verifier = Join-Path $dir 'verifier.py'
                $one = Join-Path $dir 'one'; $two = Join-Path $dir 'two'
                New-MsiLicenseTableFixture -Path $msi
                Set-Content -LiteralPath $one -Value 'first text'
                Set-Content -LiteralPath $two -Value 'second text'
                Set-Content -LiteralPath $verifier -Value "import sys; sys.exit(0 if len(sys.argv) == 6 and sys.argv[2] == '--require' and sys.argv[3].startswith('cab1.cab::payloadA=') and sys.argv[4] == '--require' and sys.argv[5].startswith('cab2.cab::payloadD=') else 9)"
                $python = Get-TestPython
                Assert-MsiPackageLicenses -Path $msi -FileName @('NOTICES.Z', 'second.txt') -LicensePath @($one, $two) -VerifierPath $verifier -PythonPath $python
                Assert-Throws { Assert-MsiPackageLicenses -Path $msi -FileName @('NOTICES.Z', 'same.txt') -LicensePath @($one, $two) -VerifierPath $verifier -PythonPath $python } -MessagePattern 'matched 2 rows'
                Assert-Throws { Assert-MsiPackageLicenses -Path $msi -FileName @('NOTICES.Z', 'missing') -LicensePath @($one, $two) -VerifierPath $verifier -PythonPath $python } -MessagePattern 'matched 0 rows'
                Assert-Throws { Assert-MsiPackageLicenses -Path $msi -FileName @('NOTICES.Z', 'second.txt') -LicensePath @($one) -VerifierPath $verifier -PythonPath $python } -MessagePattern 'equal, nonzero counts'
                Set-Content -LiteralPath $verifier -Value 'import sys; sys.exit(42)'
                Assert-Throws { Assert-MsiPackageLicenses -Path $msi -FileName @('NOTICES.Z', 'second.txt') -LicensePath @($one, $two) -VerifierPath $verifier -PythonPath $python } -MessagePattern 'exit 42'
                Rename-Item -LiteralPath $msi -NewName 'renamed-batch.msi' -ErrorAction Stop
            }
        }

        It 'compares texts that share one name, each by its installed path' {
            Invoke-InTestDir -Files ([ordered]@{ 'app/LICENSE' = 'project terms'; 'app/licenses/one@1.0/LICENSE' = 'first crate'; 'app/licenses/two@2.0/LICENSE' = 'second crate' }) { param($dir)
                $app = Join-Path $dir 'app'; $msi = Join-Path $dir 'texts.msi'; $folders = [ordered]@{ APPDIR = 'TARGETDIR', 'Demo'; licenses = 'APPDIR', 'licenses' }
                $items = @(@{ Id = 'f0'; Name = 'LICENSE'; Dir = 'APPDIR'; Source = Join-Path $app 'LICENSE' })
                foreach ($crate in 'one@1.0', 'two@2.0') {
                    $id = $crate.Substring(0, 3); $folders[$id] = 'licenses', $crate
                    $items += @{ Id = "f$id"; Name = 'LICENSE'; Dir = $id; Source = Join-Path $app "licenses/$crate/LICENSE" }
                }
                New-TestMsi -Path $msi -Item $items -Directory $folders -Cabinet (New-TestMsiCabinet -Directory (Join-Path $dir 'cab') -Item $items)
                $texts = @{ LICENSE = Join-Path $app 'LICENSE'; licenses = Join-Path $app 'licenses' }
                Assert-Match '3 declared license text' (Assert-PackageLicenses -Path $msi -Text $texts -MsiRoot APPDIR)
                Assert-Throws { Assert-PackageLicenses -Path $msi -Text $texts } -MessagePattern "'LICENSE' matched 3 rows"
                Set-Content -LiteralPath (Join-Path $app 'licenses/two@2.0/LICENSE') -Value 'other terms'
                Assert-Throws { Assert-PackageLicenses -Path $msi -Text $texts -MsiRoot APPDIR 2>$null } -MessagePattern 'license verification failed'
                Set-Content -LiteralPath (Join-Path $app 'licenses/NOTICE') -Value 'not in the package'
                Assert-Throws { Assert-PackageLicenses -Path $msi -Text $texts -MsiRoot APPDIR } -MessagePattern "'licenses/NOTICE' matched 0 rows"
            }
        }
    }
}
