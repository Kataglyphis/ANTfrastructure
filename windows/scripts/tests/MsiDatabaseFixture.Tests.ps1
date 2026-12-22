#requires -Version 7.0
# mutation-gate: runs on the Windows lane
Set-StrictMode -Version Latest

if ($IsWindows) {
    Import-Module (Join-Path $PSScriptRoot 'WindowsMsiDatabase.Fixture.psm1') -Force -DisableNameChecking
    Import-Module (Join-Path $PSScriptRoot '../modules/WindowsMsiLicense.Common.psm1') -Force -DisableNameChecking

    Describe 'shared MSI test fixture' {
        It 'writes the directory chain, the files and a cabinet that can be swapped' {
            Invoke-InTestDir -Prefix 'msi-fixture-' -Body {
                param($dir)
                $items = foreach ($name in 'LICENSE', 'NOTICE') {
                    $source = Join-Path $dir "$name.txt"
                    [IO.File]::WriteAllText($source, "$name payload " * $name.Length * $name.Length)
                    @{ Id = "f_$name"; Name = $name; Dir = 'ort'; Source = $source }
                }
                $cabinet = New-TestMsiCabinet -Directory (Join-Path $dir 'cab') -Item $items
                $msi = Join-Path $dir 'fixture.msi'
                New-TestMsi -Path $msi -Cabinet $cabinet -Item $items -Directory ([ordered]@{
                        app = 'TARGETDIR', 'AccelerANTgine'
                        lic = 'app', 'licenses'
                        ort = 'lic', 'onnxruntime'
                    })
                $find = { Get-MsiInstalledFileId -Path $msi -RelativePath 'AccelerANTgine/licenses/onnxruntime/LICENSE' -RootDirectoryId TARGETDIR }
                Assert-Equal 'f_LICENSE' (& $find)

                $variant = { param($name, $change) New-TestMsiCabinet -Directory (Join-Path $dir $name) -Item $items @change }
                $smaller = & $variant 'smaller' @{ Omit = 'NOTICE' }
                $replaced = & $variant 'replaced' @{ Replace = @{ LICENSE = $items[1].Source } }
                Assert-True ((Get-Item -LiteralPath $smaller).Length -lt (Get-Item -LiteralPath $cabinet).Length) 'Omit drops an entry'
                Set-TestMsiCabinet -Path $msi -Cabinet $replaced
                Invoke-TestMsiStatement -Path $msi -Statement 'INSERT INTO `File` (`File`, `FileName`, `Component_`, `Sequence`) VALUES (''f_second'', ''LICENSE'', ''c1'', 3)'
                Assert-Throws $find -MessagePattern 'matched 2 rows'
                Rename-Item -LiteralPath $msi -NewName 'closed.msi' -ErrorAction Stop
            }
        }
    }
}
