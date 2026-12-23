#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Checks how an MSI's exported tables are read and which cabinet holds a file, on every host.
Import-Module (Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsMsiLicense.Common.psm1') -Force -DisableNameChecking

Describe 'MSI tables and cabinets' {
    # Everything an exported table holds is a string, so '10' must not sort before '9'.
    It 'maps file sequence to exactly one embedded Media cabinet' {
        $files = @([pscustomobject]@{ Id = 'f1'; Sequence = '1' }, [pscustomobject]@{ Id = 'f3'; Sequence = '12' }, [pscustomobject]@{ Id = 'F1'; Sequence = '12' })
        $media = @([pscustomobject]@{ DiskId = '10'; LastSequence = '12'; Cabinet = '#cab2.cab' },
                   [pscustomobject]@{ DiskId = '9'; LastSequence = '3'; Cabinet = '#cab1.cab' })
        Assert-Equal 'cab1.cab::f1' (Resolve-MsiCabinetPattern -FileId f1 -Files $files -Media $media)
        Assert-Equal 'cab2.cab::f3 cab2.cab::F1 cab1.cab::f1' ((Resolve-MsiCabinetPattern -FileId f3, F1, f1 -Files $files -Media $media) -join ' ')
        Assert-Throws { Resolve-MsiCabinetPattern -FileId missing -Files $files -Media $media } -MessagePattern 'no unique positive sequence'
        Assert-Throws { Resolve-MsiCabinetPattern -FileId f1 -Files @($files[0], $files[0]) -Media $media } -MessagePattern 'no unique positive sequence'
        Assert-Throws { Resolve-MsiCabinetPattern -FileId f3 -Files $files -Media @($media[1]) } -MessagePattern 'no matching media'
        Assert-Throws { Resolve-MsiCabinetPattern -FileId 'f*' -Files $files -Media $media } -MessagePattern 'invalid MSI file identifier'
        $media[0].LastSequence = '3'
        Assert-Throws { Resolve-MsiCabinetPattern -FileId f1 -Files $files -Media $media } -MessagePattern 'ambiguous or unordered'
        $media[0].LastSequence = '12'; $media[0].Cabinet = 'external.cab'
        Assert-Throws { Resolve-MsiCabinetPattern -FileId f3 -Files $files -Media $media } -MessagePattern 'not a safe embedded cabinet'
    }

    It 'reads an exported table by column name and in its code page' {
        Invoke-InTestDir { param($dir)
            $module = Get-Module WindowsMsiLicense.Common; $file = Join-Path $dir 'File.idt'
            $read = { param($path, $column) @(ConvertFrom-MsiTableExport -Path $path -Column $column | ForEach-Object { "$($_.Id)=$($_.Name)" }) -join ' ' }
            $columns = @{ Id = 'File'; Name = 'FileName' }
            $text = "File`tComponent_`tFileName`r`ns72`ts72`tl255`r`n{0}File`tFile`r`na`tone`tPlain.txt`r`nb`t`t{1}berblick.txt`r`n"
            [IO.File]::WriteAllText($file, ($text -f '', 'U'), [Text.Encoding]::ASCII)
            Assert-Equal 'a=Plain.txt b=Uberblick.txt' (& $module $read $file $columns)
            foreach ($page in 1252, 65001) {
                $encoding = if ($page -eq 65001) { [Text.UTF8Encoding]::new($false) } else { [Text.Encoding]::GetEncoding($page) }
                [IO.File]::WriteAllText($file, ($text -f "$page`t", [char]0xDC), $encoding)
                Assert-Equal "a=Plain.txt b=$([char]0xDC)berblick.txt" (& $module $read $file $columns) "code page $page"
            }
            Assert-Throws { & $module $read $file @{ Id = 'File'; Name = 'Missing' } } -MessagePattern "no column 'Missing'"
            Add-Content -LiteralPath $file -Value 'only one value'
            Assert-Throws { & $module $read $file $columns } -MessagePattern 'row 3 has 1 of 3 columns'
        }
    }
}
