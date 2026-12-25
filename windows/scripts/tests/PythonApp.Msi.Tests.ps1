#requires -Version 7.0
# mutation-gate: runs on the Windows lane
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# NOT covered: wix build and msiexec (Test-MsiFrame.ps1 runs both on a runner, New-PythonAppPackage.ps1 inside :winamd64).

Import-Module (Join-Path (Get-RepoRoot) 'windows\scripts\modules\WindowsBuild.Common.psm1') -DisableNameChecking
Import-Module (Join-Path (Get-RepoRoot) 'windows\scripts\modules\WindowsPythonApp.Common.psm1') -Force -DisableNameChecking
Import-Module (Join-Path (Get-RepoRoot) 'windows\scripts\modules\WindowsMsix.Common.psm1') -DisableNameChecking

function script:New-TestApp {
    param([string]$Name = 'Demo')
    return @{ name = $Name; id = 'demo'; publisher = 'Pub & Co'; description = 'A <demo>'; homepage = 'https://example.invalid/demo'
        scripts = @('demo-gui', 'demo-cli'); gui_script = 'demo-gui'; msi_upgrade_code = '{B7345903-A839-44F0-9784-35FA77657D53}' }
}

if ($IsWindows) { Describe 'ConvertTo-PythonAppIcon' {

    It 'wraps the PNG as the one image of an .ico, 256 stored as 0' {
        Invoke-InTestDir { param($d)
            foreach ($size in 1, 256) {
                if ($size -eq 256) { Copy-Item -LiteralPath (Join-Path (Get-RepoRoot) 'images/logo.png') -Destination "$d\logo.png" }
                else {
                    $onePixel = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAAXNSR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAAAANSURBVBhXY/jPwPAfAAUAAf+mXJtdAAAAAElFTkSuQmCC'
                    [IO.File]::WriteAllBytes("$d\logo.png", [Convert]::FromBase64String($onePixel))
                }
                $png = [IO.File]::ReadAllBytes("$d\logo.png")
                $ico = [IO.File]::ReadAllBytes((ConvertTo-PythonAppIcon -PngPath "$d\logo.png" -Destination "$d\app.ico"))
                Assert-Equal '0,1,1' "$([BitConverter]::ToUInt16($ico, 0)),$([BitConverter]::ToUInt16($ico, 2)),$([BitConverter]::ToUInt16($ico, 4))" "$size`: ICONDIR"
                Assert-Equal ($size % 256) ([int]$ico[6]) "$size`: width byte"
                Assert-Equal "$($png.Length),22" "$([BitConverter]::ToUInt32($ico, 14)),$([BitConverter]::ToUInt32($ico, 18))" "$size`: size and offset"
                Assert-Equal ([Convert]::ToBase64String($png)) ([Convert]::ToBase64String($ico[22..($ico.Length - 1)])) "$size`: the PNG itself"
            }
        }
    }

    It 'refuses a file that is no PNG, and a PNG larger than an .ico entry holds' {
        Invoke-InTestDir { param($d)
            Set-Content -LiteralPath "$d\logo.png" -Value 'not an image at all, just text' -Encoding ASCII
            Assert-Throws { ConvertTo-PythonAppIcon -PngPath "$d\logo.png" -Destination "$d\a.ico" } -MessagePattern 'is not a PNG'
            $png = [IO.File]::ReadAllBytes((Join-Path (Get-RepoRoot) 'images/logo.png'))
            $png[18] = 2; $png[19] = 0; $png[22] = 2; $png[23] = 0
            [IO.File]::WriteAllBytes("$d\big.png", $png)
            Assert-Throws { ConvertTo-PythonAppIcon -PngPath "$d\big.png" -Destination "$d\b.ico" } -MessagePattern '512x512'
        }
    }

    It 'rejects a truncated PNG' {
        Invoke-InTestDir { param($d)
            $bad = Join-Path $d 'truncated.png'
            [IO.File]::WriteAllBytes($bad, [byte[]](0x89,0x50,0x4e,0x47,13,10,26,10,0,0,0,13,73,72,68,82,0,0,0,1,0,0,0,1))
            Assert-Throws { ConvertTo-PythonAppIcon -PngPath $bad -Destination "$d\bad.ico" } -MessagePattern 'not a readable image'
        }
    }

    It 'rejects a completely transparent PNG' {
        Invoke-InTestDir { param($d)
            $blank = Join-Path $d 'transparent.png'
            New-TransparentPng -Path $blank -Width 1 -Height 1
            Assert-Throws { ConvertTo-PythonAppIcon -PngPath $blank -Destination "$d\blank.ico" } -MessagePattern 'visible PNG'
        }
    }
} }

# The real packager on a bundle of -Files, with a wix that only records its arguments; returns them and the listed payload.
function script:Invoke-TestAppMsi {
    param([Parameter(Mandatory)][string]$Dir, [hashtable]$App = (New-TestApp), [string]$Version = '0.0.28', [string[]]$Files = @('demo-gui.exe', 'LICENSE'))
    foreach ($file in $Files) { $null = New-Item -ItemType File -Force -Path "$Dir\bundle\$file" -Value 'x' }
    $wix = New-TestPwshTool -Directory "$Dir\tool" -Name 'wix' -Body "[IO.File]::WriteAllLines('$Dir\argv.txt', [string[]]`$args)",
        'Set-Content -LiteralPath $args[[array]::IndexOf($args, "-out") + 1] -Value msi'
    $context = New-BuildContext -Workspace $Dir -LogDir "$Dir\logs"
    $context.SuppressConsoleOutput = $true
    Set-Content -LiteralPath "$Dir\app.ico" -Value 'icon'
    $msi = New-PythonAppMsi -Context $context -Bundle "$Dir\bundle" -App $App -Version $Version -IconPath "$Dir\app.ico" -Arch arm64 `
        -WixPath $wix -FragmentPath "$Dir\files.wxs" -OutFile "$Dir\demo.msi"
    Assert-Equal "$Dir\demo.msi" $msi 'the package'
    $namespace = @{ w = 'http://wixtoolset.org/schemas/v4/wxs' }
    return [pscustomobject]@{
        Argv  = [IO.File]::ReadAllLines("$Dir\argv.txt")
        Files = @(Select-Xml -Path "$Dir\files.wxs" -XPath '//w:File' -Namespace $namespace | ForEach-Object { $_.Node.Source.Substring("$Dir\bundle\".Length) } | Sort-Object)
    }
}

Describe 'New-PythonAppMsi' {

    It 'hands the frame the app''s facts, under the ids and names its installed copies have' {
        Invoke-InTestDir { param($d)
            $run = Invoke-TestAppMsi -Dir $d -Files 'demo-gui.exe', 'demo-cli.exe', 'runtime\Lib\a&b.py'
            foreach ($fact in 'ProductName=Demo', 'Manufacturer=Pub & Co', 'Version=0.0.28', 'UpgradeCode={B7345903-A839-44F0-9784-35FA77657D53}',
                'Language=0', 'FolderId=INSTALLFOLDER', 'PathEntry=yes', 'MenuDirectory=ProgramMenuFolder', 'MenuComponent=StartMenuShortcut', 'KeyValue=StartMenuShortcut',
                'Dialogs=no', 'ShortcutTarget=[INSTALLFOLDER]demo-gui.exe', 'ShortcutDescription=A <demo>', 'AboutLink=https://example.invalid/demo',
                "ExeSource=$d\bundle\demo-gui.exe", "IconFile=$d\app.ico") {
                $at = [array]::IndexOf($run.Argv, $fact)
                Assert-True ($at -gt 0 -and $run.Argv[$at - 1] -ceq '-d') "wix gets $fact"
            }
            Assert-Equal 'build -arch arm64' ($run.Argv[0..2] -join ' ') 'the target'
            Assert-False ($run.Argv -contains '-ext') 'no dialogs, so no extension'
            Assert-Equal 'demo-cli.exe,runtime\Lib\a&b.py' ($run.Files -join ',') 'every other file once'
        }
    }

    It 'refuses what an MSI cannot carry: no upgrade code, a four-part version, a path past MAX_PATH, no program to start' {
        Invoke-InTestDir { param($d)
            $app = New-TestApp
            $app.Remove('msi_upgrade_code')
            Assert-Throws { Invoke-TestAppMsi -Dir $d -App $app } -MessagePattern 'msi_upgrade_code'
            Assert-Throws { Invoke-TestAppMsi -Dir $d -Version '1.0.0.4' } -MessagePattern 'major.minor.build'
            Assert-Throws { Invoke-TestAppMsi -Dir $d -App (New-TestApp -Name ('N' * 240)) } -MessagePattern 'MSI stops at 259'
            Assert-Throws { Invoke-TestAppMsi -Dir "$d\none" -Files 'LICENSE' } -MessagePattern 'demo-gui\.exe'
            Assert-Equal 0 @(Get-ChildItem -LiteralPath $d -Recurse -Filter 'argv.txt').Count 'wix never ran'
        }
    }
}
