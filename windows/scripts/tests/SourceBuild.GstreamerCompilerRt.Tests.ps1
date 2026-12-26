#requires -Version 7.0
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT

# The patched LLVM builds host-arch builtins only, so the arm64 GStreamer link needs aarch64 compiler-rt mined in.

Describe 'GStreamer cross-lane compiler-rt self-heal (#135 follow-up)' {

    $gstText = (Get-TestScriptAst -ScriptPath 'windows/scripts/build/Build-GstreamerFromSource.ps1').Extent.Text

    It 'mines the aarch64 builtins from the LLVM release archive' {
        Assert-Match 'clang_rt\.builtins-aarch64\.lib' $gstText
        Assert-Match 'clang%2Bllvm-\$rtVer-aarch64-pc-windows-msvc\.tar\.xz' $gstText
    }

    It 'places the mined lib beside the x86_64 builtins (the dir every consumer searches)' {
        Assert-Match 'rtHostLib\[0\]\.Directory\.FullName' $gstText
    }

    It 're-runs the candidate search after placement so the link actually uses it' {
        Assert-Match 'rtCandidates = @\(Get-ChildItem -Path "\$llvmRoot\\lib\\clang"' $gstText
    }

    It 'keeps the self-heal inside the cross-lane gate (amd64 never downloads)' {
        # Index-based, so whitespace reformatting cannot break the ordering assertion.
        $gateIdx = $gstText.IndexOf('if ($script:GstCross) {')
        $healIdx = $gstText.IndexOf('# SELF-HEAL')
        $warnIdx = $gstText.IndexOf('WARN, do not throw')
        Assert-True ($gateIdx -ge 0 -and $healIdx -gt $gateIdx -and $warnIdx -gt $healIdx) 'self-heal must sit between the cross-lane gate and the warn block'
    }
}

Describe 'GStreamer meson options that clang-cl no longer needs turned off' {

    . (Get-ScriptFunctionDefinition -ScriptPath 'windows/scripts/build/Build-GstreamerFromSource.ps1' -FunctionName 'Get-GstMesonSetupArgs')
    function Get-GstGdkPixbufMesonArgs { param([switch]$Cross) @() }
    function Get-GstRocmMesonArgs { param($GpuEnv) @() }
    function Get-GstLaneArg {
        param([Parameter(Mandatory)][string]$Arch)
        $script:GstTargetArch = $Arch; $script:GstCross = $Arch -eq 'arm64'; $script:TfliteIncludeArg = ''; $script:GstTfliteAvailable = $false; $script:SkipPluginGate = $true
        Get-GstMesonSetupArgs -resolvedBuildDir 'b' -gstSrcDir 's' -resolvedInstallDir 'i' -gstCrossArg '' -linkArgElems '' -requiredPlugins @() -gpuEnv @{} -mesonCrossArgs @() -MesonSetupArgs @()
    }

    It 'builds the SIMD code of opus and SVT-JPEG-XS on amd64 only' {
        foreach ($case in @{ Arch = 'amd64'; Want = 'enabled' }, @{ Arch = 'arm64'; Want = 'disabled' }) {
            $line = @(Get-GstLaneArg -Arch $case.Arch)
            Assert-True ($line -contains "-Dopus:intrinsics=$($case.Want)") "$($case.Arch): opus intrinsics $($case.Want)"
            Assert-True ($line -contains "-Dgst-plugins-bad:svtjpegxs=$($case.Want)") "$($case.Arch): svtjpegxs $($case.Want)"
            Assert-True ($line -contains '-Dopus:rtcd=disabled') "$($case.Arch): aarch64 detection needs MSVC's __emit"
            Assert-True ($line -contains '-Dsvtjpegxs:c_args=-fcommon') "$($case.Arch): -march would override the wrap's AVX-512 flags"
        }
    }

    It 'enables nvcodec by name and keeps no POSIX define or stub unistd.h' {
        $line = @(Get-GstLaneArg -Arch 'amd64')
        Assert-True ($line -contains '-Dgst-plugins-bad:nvcodec=enabled') 'auto would skip it silently'
        $cArgs = [string]($line -match '^-Dc_args=')
        Assert-Match '-FIio\.h -DYY_NO_UNISTD_H ' $cArgs 'the two that remain'
        Assert-False ($cArgs -match '_isatty|_fileno|_close|_write|STDOUT_FILENO') 'each came from our own stub'
        Assert-False ((Get-TestScriptAst -ScriptPath 'windows/scripts/build/Build-GstreamerFromSource.ps1').Extent.Text -match "'unistd\.h'") 'a stub flips HAVE_UNISTD_H'
    }
}
