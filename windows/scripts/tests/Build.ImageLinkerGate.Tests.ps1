#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Fixture trees cover the Rich-header reader, the prebuilt list and the own-wheel rule; which PEs a real image holds is proven only by the smoke gate.

Import-TestRepoModule -Name 'WindowsTargetArch.Common', 'WindowsLinkerGate.Common'
$script:Prebuilt = (Import-PowerShellDataFile -LiteralPath (Join-Path (Get-RepoRoot) 'windows\scripts\build\linker-prebuilt.psd1')).Prebuilt

# A site-packages tree with one installed distribution whose RECORD lists -Member, each a stub PE.
function New-LinkerGateDist {
    param([Parameter(Mandatory)][string]$SitePackages, [Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string[]]$Member, [switch]$Rich)
    $info = Join-Path $SitePackages "$Name-1.0.dist-info"
    $null = New-Item -ItemType Directory -Force -Path $info
    foreach ($m in $Member) { New-TestStubPeFile -Path (Join-Path $SitePackages $m) -Rich:$Rich }
    [IO.File]::WriteAllLines((Join-Path $info 'RECORD'), @(@($Member | ForEach-Object { "$_,sha256=x,256" }) + "$Name-1.0.dist-info/RECORD,,"))
}

# An own wheel: its installed distribution with Rich members, and the wheel file the chain built.
function New-LinkerGateOwnWheel {
    param([Parameter(Mandatory)][string]$Dir, [Parameter(Mandatory)][string]$SitePackages, [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string[]]$Member, [string]$WheelName = $Name)
    New-LinkerGateDist -SitePackages $SitePackages -Name $Name -Member $Member -Rich
    Write-TestFileTree -Root (Join-Path $Dir 'wheels') -Files @{ "$WheelName-1.0-cp315-cp315-win_amd64.whl" = 'zip' }
}

# Exactly one finding under -Prebuilt plus an entry for the -Covered pattern: -File, relative to -Dir, for -Reason.
function Assert-OneLinkerGateFinding {
    param([Parameter(Mandatory)][string]$Dir, [object[]]$Prebuilt = @(), [string]$Covered, [Parameter(Mandatory)][string]$File, [Parameter(Mandatory)][string]$Reason)
    if ($Covered) { $Prebuilt += @{ Path = (Join-Path $Dir $Covered); Origin = "fixture $Covered" } }
    $f = Get-LinkerGateTestFinding -Dir $Dir -Prebuilt $Prebuilt
    Assert-Equal 1 $f.Count "one finding, for $File"
    Assert-Match ([regex]::Escape((Get-Item -LiteralPath (Join-Path $Dir $File)).FullName + ': ' + $Reason)) $f[0] $Reason
}

# Collects the findings as section 26 of Test-Container.ps1 does, so a clean tree must count 0 there too.
function Get-LinkerGateTestFinding {
    param([Parameter(Mandatory)][string]$Dir, [object[]]$Prebuilt = @(), [string]$Arch = 'amd64')
    $findings = @(Get-RichHeaderFinding -Root (Join-Path $Dir 'image') -Prebuilt $Prebuilt -WheelDir (Join-Path $Dir 'wheels') -Arch $Arch)
    return , $findings
}

Describe 'Test-PeRichHeader: the DOS stub decides, and a non-PE never passes' {

    It 'reads MSVC''s marker from the stub and refuses a file that is no PE (mutation)' {
        Invoke-InTestDir { param($dir)
            New-TestStubPeFile -Path (Join-Path $dir 'msvc.dll') -Rich
            New-TestStubPeFile -Path (Join-Path $dir 'lld.dll')
            Assert-True (Test-PeRichHeader -Path (Join-Path $dir 'msvc.dll')) 'link.exe output'
            Assert-False (Test-PeRichHeader -Path (Join-Path $dir 'lld.dll')) 'lld-link output'
            [IO.File]::WriteAllText((Join-Path $dir 'text.dll'), ('x' * 0x100))
            Assert-Throws { Test-PeRichHeader -Path (Join-Path $dir 'text.dll') } 'no PE signature' -MessagePattern 'is not a PE file'
            $noSignature = [byte[]]::new(0x100); $noSignature[0x3C] = 0x80
            [IO.File]::WriteAllBytes((Join-Path $dir 'nosig.dll'), $noSignature)
            Assert-Throws { Test-PeRichHeader -Path (Join-Path $dir 'nosig.dll') } 'a stub offset but no PE signature' -MessagePattern 'is not a PE file'
            [IO.File]::WriteAllText((Join-Path $dir 'tiny.dll'), 'MZ')
            Assert-Throws { Test-PeRichHeader -Path (Join-Path $dir 'tiny.dll') } 'shorter than a DOS header' -MessagePattern 'too small to be a PE file'
        }
    }
}

Describe 'Get-RichHeaderFinding: every PE link.exe linked has a named origin' {

    It 'names a Rich PE no entry covers, and passes one an entry covers (mutation)' {
        Invoke-InTestDir { param($dir)
            foreach ($rich in 'ours/tool.exe', 'vendor/sdk.dll') { New-TestStubPeFile -Path (Join-Path $dir "image/$rich") -Rich }
            New-TestStubPeFile -Path (Join-Path $dir 'image/ours/clean.dll')
            Assert-OneLinkerGateFinding -Dir $dir -Covered 'image/vendor/*' -File 'image/ours/tool.exe' -Reason "MSVC's link.exe linked it, and no prebuilt entry names its origin"
        }
    }

    It 'counts an entry with Arch only on that arch (mutation)' {
        Invoke-InTestDir { param($dir)
            New-TestStubPeFile -Path (Join-Path $dir 'image/layers/layer.dll') -Rich
            $sdkCopy = @{ Path = (Join-Path $dir 'image/layers/layer.dll'); Origin = 'SDK copy'; Arch = 'amd64' }
            Assert-Equal 0 (Get-LinkerGateTestFinding -Dir $dir -Prebuilt @($sdkCopy) -Arch 'amd64').Count 'the amd64 copy is prebuilt'
            Assert-Equal 1 (Get-LinkerGateTestFinding -Dir $dir -Prebuilt @($sdkCopy) -Arch 'arm64').Count 'the arm64 layer is built here'
        }
    }

    It 'fails a file of a wheel the chain built even where the site-packages entry covers PyPI''s (mutation)' {
        Invoke-InTestDir { param($dir)
            $sp = Join-Path $dir 'image/venv/site-packages'
            New-LinkerGateOwnWheel -Dir $dir -SitePackages $sp -Name 'av' -Member 'av/_core.pyd'
            New-LinkerGateDist -SitePackages $sp -Name 'numpy' -Member 'numpy/_multiarray.pyd' -Rich
            Assert-OneLinkerGateFinding -Dir $dir -Covered 'image/venv/site-packages/*' -File 'image/venv/site-packages/av/_core.pyd' -Reason "part of a wheel the chain built, and MSVC's link.exe linked it"
        }
    }

    It 'lets an InOwnWheel entry name a redistributable inside an own wheel (mutation)' {
        Invoke-InTestDir { param($dir)
            $sp = Join-Path $dir 'image/site-packages'
            New-LinkerGateOwnWheel -Dir $dir -SitePackages $sp -Name 'onnx_runtime' -WheelName 'onnx.runtime' -Member 'onnxruntime/capi/DirectML.dll', 'onnxruntime/capi/dnnl.dll'
            $redist = @{ Path = '*DirectML.dll'; Origin = 'DirectML'; InOwnWheel = $true }
            $plain = @{ Path = '*dnnl.dll'; Origin = 'not for own wheels' }
            Assert-OneLinkerGateFinding -Dir $dir -Prebuilt @($redist, $plain) `
                -File 'image/site-packages/onnxruntime/capi/dnnl.dll' -Reason "part of a wheel the chain built, and MSVC's link.exe linked it"
        }
    }

    It 'names an unreadable PE and refuses an own distribution without a RECORD' {
        Invoke-InTestDir { param($dir)
            Write-TestFileTree -Root (Join-Path $dir 'image') -Files @{ 'broken.dll' = ('x' * 0x100) }
            Assert-Match 'broken\.dll: unreadable as a PE' ((Get-LinkerGateTestFinding -Dir $dir) -join '|') 'a text file named .dll'
            Remove-Item -LiteralPath (Join-Path $dir 'image/broken.dll')
            $sp = Join-Path $dir 'image/site-packages'
            New-LinkerGateOwnWheel -Dir $dir -SitePackages $sp -Name 'av' -Member 'av/_core.pyd'
            Remove-Item -LiteralPath (Join-Path $sp 'av-1.0.dist-info/RECORD')
            Assert-Throws { Get-LinkerGateTestFinding -Dir $dir } 'no RECORD' -MessagePattern 'has no RECORD'
        }
    }
}

Describe 'linker-prebuilt.psd1: an origin for every prebuilt PE, and none for the chain''s own' {

    It 'gives every entry a path and an origin' {
        Assert-True ($script:Prebuilt.Count -gt 0) 'entries'
        Assert-Equal '' (@($script:Prebuilt | Where-Object { -not $_['Path'] -or -not $_['Origin'] } | ForEach-Object { "$($_['Path'])" }) -join ', ') 'entries without a path or origin'
    }

    It 'names none of the PEs the chain links itself, on either arch (mutation)' {
        $own = @(
            'C:\llvm-patched\bin\clang-cl.exe', 'C:\runtime\lib\gstreamer-1.0\gstrswebrtc.dll', 'C:\runtime\lib\onnxruntime-source\bin\dnnl.dll',
            'C:\runtime\lib\onnxruntime-source\bin\onnxruntime.dll', 'C:\runtime\opt\llama.cpp-hip\ggml-hip.dll',
            'C:\Users\ContainerAdministrator\.cargo\bin\cxxbridge.exe', 'C:\Users\ContainerAdministrator\.cargo\bin\flutter_rust_bridge_codegen.exe',
            'C:\opt\flet-client\windows\flet.exe', 'C:\opt\flet-client\windows\window_manager_plugin.dll',
            'C:\vcpkg\installed\x64-windows\bin\z.dll', 'C:\temp\cpython\PCbuild\amd64\python315.dll', 'C:\python-freethreaded\python315t.dll')
        foreach ($arch in 'amd64', 'arm64') {
            $named = @($own | Where-Object { $p = $_; @($script:Prebuilt | Where-Object { (-not $_['Arch'] -or $_['Arch'] -eq $arch) -and $p -like $_['Path'] }).Count })
            Assert-Equal '' ($named -join ', ') "own PEs a prebuilt entry would excuse on $arch"
        }
        $layer = @($script:Prebuilt | Where-Object { 'C:\runtime\vulkan-layers\VkLayer_khronos_validation.dll' -like $_['Path'] })
        Assert-Equal 'amd64' "$($layer[0]['Arch'])" 'the validation layer is prebuilt on amd64 only'
    }
}

Describe 'Test-Container.ps1: the smoke gate runs the image-wide scan and the default-toolchain probe' {

    It 'scans C:\ but C:\Windows against the list and every wheelhouse, fails on any finding, and floors the section on every lane (mutation)' {
        $smoke = Get-RepoText 'windows\scripts\build\Test-Container.ps1'
        $section = [regex]::Match($smoke, '(?s)function Invoke-SmokeSection26 \{.+?\r?\n\}').Value
        Assert-Match "Join-Path \`$PSScriptRoot 'linker-prebuilt\.psd1'" $section 'the list beside the script'
        Assert-Match "Get-RichHeaderFinding -Root 'C:\\' -Skip 'C:\\Windows' -Prebuilt \`$prebuilt -WheelDir \`$wheelDirs -Arch \(Get-WindowsTargetArch\)" $section 'the whole image, for the target arch'
        foreach ($dir in 'C:\runtime\wheels', 'C:\runtime\wheels-free-threaded', 'C:\torch-rocm-wheels', 'C:\torch-rocm-wheels-free-threaded') {
            Assert-True ($section.Contains("'$dir'")) "the own-wheel rule reads $dir"
        }
        Assert-Match '-Condition \{ \$findings\.Count -eq 0 \}' $section 'any finding fails'
        Assert-Match "(?m)^\s+'26' = @\{ Gpu = 1; Cpu = 1; Arm64 = 1 \}" $smoke 'a floor on every lane'
    }

    It 'configures a CMake project with no compiler named and wants clang-cl, lld-link and no Rich header (mutation)' {
        $smoke = Get-RepoText 'windows\scripts\build\Test-Container.ps1'
        Assert-Match '& cmake -S \$tmpDir2 -B \$buildDefault -G Ninja 2>&1' $smoke 'no compiler on the command line'
        Assert-Match 'CMAKE_LINKER:\\w\+=\.\*\[\\\\/\]lld-link\\\.exe' $smoke 'lld-link from the cache'
        Assert-Match '-not \(Test-PeRichHeader -Path \$exe\)' $smoke 'the binary carries no Rich header'
    }
}
