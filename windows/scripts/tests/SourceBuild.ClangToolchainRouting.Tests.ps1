#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Each build that would fall back to MSVC's cl, link or lib names the LLVM tool instead; docs/windows-cross-builds.md § clang-cl everywhere.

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
            Assert-Match '^llvm-lib\.exe /nologo /machine:M-arm64 /def:"[^"]+" /out:".*\\avformat\.lib"$' $script:implib.Command 'llvm-lib, never MSVC lib.exe'
            Assert-Equal 'LIBRARY avformat-63.dll|EXPORTS|    avformat_version' ($script:implib.Def -join '|') 'the DLL name leads the exports'
            Assert-Equal 'lib for avformat-63.dll' (Get-Content -Raw "$d\prefix\lib\avformat.lib") 'the import library'
        }
    }

    It 'fails when llvm-lib leaves no import library that names the DLL (mutation)' {
        Invoke-InTestDir { param($d)
            Set-Content -LiteralPath "$d\swscale-9.def" -Value 'EXPORTS'
            $script:implib = @{ Write = $false }
            Assert-Throws { New-FfmpegImportLib -DefPath "$d\swscale-9.def" -LibPath "$d\swscale.lib" -Machine x64 } -MessagePattern 'no import library for swscale-9\.dll'
        }
    }
}
