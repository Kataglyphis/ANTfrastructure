#requires -Version 7.0
# mutation-gate: runs on the Windows lane

# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
Import-TestRepoModule -Name 'WindowsTargetArch.Common'
# Each build that would fall back to MSVC's cl, link or lib names the LLVM tool instead; docs/windows-clang-cl.md § The rule.

Describe 'GStreamer meson archives with llvm-lib' {

    It 'sets AR to llvm-lib beside CC and CXX, so the amd64 host and the cross build machine skip lib.exe (mutation)' {
        $text = (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\build\Build-GstreamerFromSource.ps1' -FunctionName 'Initialize-GstCompiler').ToString()
        Assert-True ($text -match "(?m)^\s*\`$env:AR\s*=\s*'llvm-lib'") 'Initialize-GstCompiler sets AR=llvm-lib'
    }
}

Describe 'FFmpeg regenerates a missing import library with llvm-lib' {

    BeforeAll {
        . (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\build\Build-FfmpegFromSource.ps1' -FunctionName 'Install-FfmpegImportLibs', 'New-FfmpegImportLib')
        # Stands in for llvm-lib: the library names exactly the DLL of the .def's LIBRARY line.
        function Invoke-ShieldedNative { param($Label, $CommandLine)
            $script:implib.Command = $CommandLine
            $script:implib.Def = [IO.File]::ReadAllLines(($CommandLine -replace '.*/def:"([^"]+)".*', '$1'))
            $library = @($script:implib.Def | Where-Object { $_ -match '^LIBRARY ' }) -replace '^LIBRARY ', ''
            if ($script:implib.Write) { [IO.File]::WriteAllText(($CommandLine -replace '.*/out:"([^"]+)".*', '$1'), "lib for $library") }
        }
        function Get-LibMachineArg { param($Arch) "M-$Arch" }
    }

    It 'runs llvm-lib for the target machine on a .def whose LIBRARY line names the versioned DLL (mutation)' {
        Invoke-InTestDir { param($d)
            $null = New-Item -ItemType Directory -Path "$d\bin", "$d\prefix\lib", "$d\src"
            $null = New-Item -ItemType File -Path "$d\bin\ffmpeg.exe"
            Set-Content -LiteralPath "$d\prefix\lib\avformat-63.def" -Value 'EXPORTS', '    avformat_version'
            $script:implib = @{ Write = $true }
            Install-FfmpegImportLibs -ffmpegDir "$d\bin" -prefix "$d\prefix" -srcDir "$d\src" -ffTargetArch arm64 6>$null
            Assert-Match '^llvm-lib\.exe /nologo /machine:M-arm64 /def:"[^"]+" /out:".*[\\/]avformat\.lib"$' $script:implib.Command 'llvm-lib, never MSVC lib.exe'
            Assert-Equal 'LIBRARY avformat-63.dll|EXPORTS|    avformat_version' ($script:implib.Def -join '|') 'the DLL name leads the exports'
            Assert-Equal 'lib for avformat-63.dll' (Get-Content -Raw "$d\prefix\lib\avformat.lib") 'the import library'
        }
    }

    It 'fails when llvm-lib leaves no import library that names the DLL (mutation)' {
        Invoke-InTestDir { param($d)
            Set-Content -LiteralPath (Join-Path $d swscale-9.def) -Value 'EXPORTS'
            $script:implib = @{ Write = $false }
            Assert-Throws { New-FfmpegImportLib -DefPath (Join-Path $d swscale-9.def) -LibPath (Join-Path $d swscale.lib) -Machine x64 } -MessagePattern 'no import library for swscale-9\.dll'
        }
    }
}

Describe 'CPython builds with the image''s LLVM, not VS''s' {

    It 'hands MSBuild the clang-cl on PATH as LLVMInstallDir and LLVMToolsVersion for the build only (mutation)' {
        Invoke-InTestDir { param($d)
            $llvmBin = Join-Path $d llvm bin
            $null = New-Item -ItemType Directory -Path (Join-Path $d llvm lib clang 23)
            $clangCl = New-Item -ItemType File -Force -Path (Join-Path $llvmBin clang-cl.exe)
            if (-not $IsWindows) { $clangCl.UnixFileMode = 'UserRead, UserWrite, UserExecute' }
            $seen = [System.Collections.Generic.List[string]]::new()
            $prelude = 'param($Seen); function Get-CpythonPcbuildArguments { param($SourceDir, $Platform) @(''-p'', $Platform) }; ' +
                'function cmd { $Seen.Add("$env:LLVMInstallDir|$env:LLVMToolsVersion|$args"); $global:LASTEXITCODE = 0 }'
            Invoke-WithProcessEnvironment -Environment @{ LLVMInstallDir = 'prior'; PATH = "$llvmBin$([IO.Path]::PathSeparator)$env:PATH" } -ScriptBlock {
                Invoke-WithFunctionModule -ScriptPath 'windows/scripts/modules/WindowsSourceBuild.Common.psm1' -FunctionName Invoke-CpythonPcbuild `
                    -Prelude $prelude -ArgumentList @(, $seen) -BodyArgumentList @($seen, $d) -Body { param($log, $root)
                    Invoke-MutCpythonPcbuild -SourceDir "$root\src" -Platform ARM64 6>$null
                    Assert-Equal "$(Join-Path $root llvm)|23|/c cd /d $root\src && PCbuild\build.bat -p ARM64" $log[0] 'build.bat sees the image LLVM'
                    Assert-Equal 'prior' $env:LLVMInstallDir 'the caller''s value is back'
                    $null = New-Item -ItemType Directory -Path (Join-Path $root llvm lib clang 22)
                    Assert-Throws { Invoke-MutCpythonPcbuild -SourceDir "$root\src" 6>$null } -MessagePattern 'one resource directory under .*found 2'
                }
            }
        }
    }
}
