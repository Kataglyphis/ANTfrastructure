#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# libvpl's build wiring and the QSV smoke rows; not covered: a real libvpl build, FFmpeg's probe, or a QSV session on an Intel GPU.

. (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\modules\WindowsSourceBuild.Common.psm1' -FunctionName 'Find-TextLineIndexes')

Describe 'libvpl: FFmpeg''s Intel QSV dispatcher' {
    BeforeAll {
        . (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\build\Build-FfmpegCodecs.ps1' -FunctionName 'Get-CodecPcField', 'Set-CodecPcPrefix', 'Get-CodecQsvConfigSymbol')
        $script:CodecsText = [IO.File]::ReadAllText((Join-Path (Get-RepoRoot) 'windows/scripts/build/Build-FfmpegCodecs.ps1'))
    }

    It 'pins vpl.pc to the forward-slash prefix, as make''s shell strips the backslashes ${pcfiledir} gives (mutation)' {
        Invoke-InTestDir { param($root)
            $pc = Join-Path $root 'vpl.pc'
            [IO.File]::WriteAllText($pc, "prefix=`${pcfiledir}/../..`nlibdir=`${pcfiledir}/../../lib`nincludedir=`${pcfiledir}/../../include`nName: Intel VPL`nLibs: -L`${libdir} -lvpl`nCflags: -I`${includedir} -I`${includedir}/vpl`n")
            Set-CodecPcPrefix -Pc $pc -Prefix 'C:\runtime\ffmpeg-codecs'
            $lines = @(Get-Content -LiteralPath $pc)
            Assert-Equal 'prefix=C:/runtime/ffmpeg-codecs' $lines[0]
            Assert-Equal 'libdir=${prefix}/lib' $lines[1]
            Assert-Equal 'includedir=${prefix}/include' $lines[2]
            Assert-Equal 'Cflags: -I${includedir} -I${includedir}/vpl' $lines[5] 'mfxvideo.h is found under include/vpl'
            [IO.File]::WriteAllText($pc, "prefix=`${pcfiledir}/../..`nName: x`nCflags: -I`${pcfiledir}/inc`n")
            Assert-Throws { Set-CodecPcPrefix -Pc $pc -Prefix 'C:\p' } -MessagePattern 'still resolves through'
            [IO.File]::WriteAllText($pc, "Name: x`n")
            Assert-Throws { Set-CodecPcPrefix -Pc $pc -Prefix 'C:\p' } -MessagePattern 'has 0 prefix= line'
        }
    }

    It 'builds a static, static-CRT dispatcher from the pinned tag and asks FFmpeg for every QSV symbol (mutation)' {
        Assert-Match "foreach \(\`$key in 'LIBVPL_VERSION', 'LIBVPL_SHA256'\)" $script:CodecsText 'the version comes from versions.env, forwarded, with no default'
        Assert-Match 'Get-CodecTarball [^\n]*\$vplSha256' $script:CodecsText 'and the archive is checked against its pin'
        foreach ($flag in '-DBUILD_SHARED_LIBS=OFF', '-DUSE_MSVC_STATIC_RUNTIME=ON') { Assert-Match ([regex]::Escape("'$flag'")) $script:CodecsText }
        Assert-Match "Add-CodecPcSystemLib -Pc \`$vplPc -Name 'advapi32', 'ole32'" $script:CodecsText 'the dispatcher''s registry and COM imports'
        Assert-Match "'--enable-libvpl'" $script:CodecsText
        $symbols = @(Get-CodecQsvConfigSymbol)
        foreach ($s in 'CONFIG_LIBVPL', 'CONFIG_QSV', 'CONFIG_H264_QSV_ENCODER', 'CONFIG_HEVC_QSV_ENCODER', 'CONFIG_AV1_QSV_ENCODER', 'CONFIG_H264_QSV_DECODER') {
            Assert-True ($s -in $symbols) "$s is required in config.mak"
        }
        Assert-Match '\+ @\(Get-CodecQsvConfigSymbol\)' $script:CodecsText 'and the build checks them'
    }

    It 'lists the QSV encoders and decoders on every native lane and none on cross (mutation)' {
        . (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\modules\WindowsSmokeTest.Common.psm1' -FunctionName 'Get-FfmpegSmokeListingCheck')
        foreach ($case in @(@{}, @{ Nvidia = $true }, @{ Rocm = $true })) {
            $qsv = @(Get-FfmpegSmokeListingCheck @case | Where-Object { $_.Expect -contains 'h264_qsv' })
            Assert-Equal 2 $qsv.Count "native lane $($case.Keys): encoders and decoders"
            Assert-Equal '-encoders' $qsv[0].Listing
            Assert-True ('av1_qsv' -in $qsv[0].Expect)
            Assert-Equal '-decoders' $qsv[1].Listing
        }
        Assert-Equal 0 @(Get-FfmpegSmokeListingCheck -CrossTarget | Where-Object { $_.Expect -contains 'h264_qsv' }).Count 'the arm64 bundle builds no libvpl'
    }
}
