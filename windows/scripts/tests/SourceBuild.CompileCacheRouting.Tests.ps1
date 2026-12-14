#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# CON229's sites hand their compiles to sccache; not covered: a real compile, a cache hit or an upload, which only a chain shows.

Import-Module (Join-Path $PSScriptRoot 'WindowsHarness.CallAssertions.psm1') -ErrorAction Stop

# A build script's function over a recording shim and a fake tool lookup; the body gets the record, a shim dir and the script's text.
function script:Invoke-ShimFixture([string]$Script, [string]$Function, [scriptblock]$Body) {
    $path = "windows\scripts\build\$Script"
    . (Get-ScriptFunctionDefinition -ScriptPath $path -FunctionName $Function)
    $seen = New-TestCallState
    function New-SccacheCompilerShim { param($Sccache, $Compiler, $OutDir, $ExeName = 'clang-cl.exe', $Builder = '') $seen.Calls.Add(@($Sccache, $Compiler, $OutDir, $ExeName, $Builder)); Join-Path $OutDir $ExeName }
    $null = Set-Item -Path Function:\Get-Command -Value { param($Name, $ErrorAction) [pscustomobject]@{ Source = "C:\tools\$Name" } }
    & $Body $seen (Join-Path ([IO.Path]::GetTempPath()) 'sccache-shim') ([IO.File]::ReadAllText((Join-Path (Get-RepoRoot) $path)))
}

$script:Repo = Get-RepoRoot
$script:ReadRepo = { param($rel) [IO.File]::ReadAllText((Join-Path $script:Repo $rel)) }
$script:FakeSccache = [pscustomobject]@{ Source = 'C:\s\sccache.exe' }

Describe 'CON229: every named Windows compile site routes through sccache' {
    It 'hands meson (dav1d, x264) and setuptools (PyAV and its twin) the sccache shim, and nothing without a remote backend (mutation)' {
        $meson = { param($seen, $shimDir, $text)
            Assert-False ($text -match "'sccache clang-cl'") 'the prefix meson drops (hub #182)'
            Assert-Match '\$codecCc = Get-CodecMesonCompiler -Sccache \(Get-SourceBuildSccache\)' $text 'the shim follows the shared remote-backend rule'
            foreach ($name in 'dav1d', 'x264') {
                Assert-Match "Invoke-CodecMeson -Name '$name' [^\r\n]* -Compiler \`$codecCc" $text "$name compiles through it"
            }
            Assert-Equal 'clang-cl' (Get-CodecMesonCompiler -Sccache $null -ShimDir $shimDir) 'no remote backend, no shim'
            Assert-Equal 0 $seen.Calls.Count
            Assert-Equal (Join-Path $shimDir 'clang-cl.exe') (Get-CodecMesonCompiler -Sccache $script:FakeSccache -ShimDir $shimDir)
            Assert-TestSequence -Actual $seen.Calls[0] -Expected @('C:\s\sccache.exe', 'C:\tools\clang-cl.exe', $shimDir, 'clang-cl.exe', '')
        }
        $setuptools = { param($seen, $shimDir, $text)
            $pyavEnv = Get-PyavCompilerEnvironment -Sccache $script:FakeSccache -ShimDir $shimDir
            Assert-TestSequence -Actual $seen.Calls[0] -Expected @('C:\s\sccache.exe', 'C:\tools\cl.exe', $shimDir, 'cl.exe', 'C:\tools\clang-cl.exe')
            Assert-Equal $shimDir ($pyavEnv.PATH -split ';')[0] 'the shim wins the PATH lookup'
            Assert-Equal 'C:\tools' ($pyavEnv.PATH -split ';')[1] 'MSVC link.exe, beside the real cl.exe, beats Git usr\bin link.exe'
            Assert-Equal '1' $pyavEnv.DISTUTILS_USE_SDK 'setuptools takes cl.exe from PATH'
            Assert-Equal '1' $pyavEnv.MSSdk
            Assert-Equal 0 @((Get-PyavCompilerEnvironment -Sccache $null -ShimDir $shimDir).Keys).Count 'no remote backend: setuptools as before'
            Assert-Match '(?s)Invoke-WithProcessEnvironment -Environment \$pyavCompilerEnv -ScriptBlock \{\s*#[^\n]*\n\s*Invoke-PythonWheelBuild [^\n]*\n\s*\[void\]\(Invoke-FreeThreadedTwinWheel ' $text 'the GIL wheel and its twin both build inside it'
            Assert-Match "Import-Module \(Resolve-SourceBuildLeafModule -AssetRoot \`$scriptAssetRoot -Name 'WindowsSccacheShim\.Build\.psm1'\)" $text
        }
        foreach ($site in @(
                @{ Script = 'Build-FfmpegCodecs.ps1'; Function = 'Get-CodecMesonCompiler'; Check = $meson }
                @{ Script = 'Build-FfmpegFromSource.ps1'; Function = 'Get-PyavCompilerEnvironment'; Check = $setuptools })) {
            Invoke-ShimFixture -Script $site.Script -Function $site.Function -Body $site.Check
        }
    }

    It 'wraps llguidance''s cargo in sccache and restores the caller''s wrapper (mutation)' {
        . (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\build\Build-OnnxGenaiFromSource.ps1' -FunctionName 'Get-GenaiRustWrapper')
        Assert-Equal '' (Get-GenaiRustWrapper -Sccache $null) 'no remote backend, no wrapper'
        Assert-Equal 'C:\s\sccache.exe' (Get-GenaiRustWrapper -Sccache ([pscustomobject]@{ Source = 'C:\s\sccache.exe' }))
        $text = & $script:ReadRepo 'windows/scripts/build/Build-OnnxGenaiFromSource.ps1'
        $set = $text.IndexOf('$env:RUSTC_WRAPPER = Get-GenaiRustWrapper -Sccache (Get-SourceBuildSccache)')
        $build = $text.IndexOf('Invoke-NinjaBuildWithRetry -BuildDir $genaiBuildDir')
        $restore = $text.IndexOf('$env:RUSTC_WRAPPER = $genaiRustWrapperBefore')
        Assert-True ($set -ge 0 -and $set -lt $build) 'set before the ninja build that runs cargo'
        Assert-True ($restore -gt $build) 'restored after it'
    }

    It 'maps GENAI_CUDA_LAUNCHER onto SCCACHE_CUDA_LAUNCHER inside the GenAI RUN only (mutation)' {
        $df = (& $script:ReadRepo 'windows/Dockerfile.media-builder').Replace("`r", '')
        $stage = [regex]::Match($df, '(?s)\nFROM \$\{MEDIA_CORE_HAILO_IMAGE\} AS media-core-built\n.*?(?=\n# Direct module files|\nFROM )').Value
        Assert-Match 'ARG GENAI_CUDA_LAUNCHER="1"' $stage 'on by default, like OpenCV''s'
        Assert-Match "\`$env:SCCACHE_CUDA_LAUNCHER = \`$env:GENAI_CUDA_LAUNCHER; ``\r?\n\s*& 'C:\\bkmnt\\Build-MediaCoreAll\.ps1' -ResumeFrom 'ONNX GenAI'" $stage 'Get-SourceCmakeLauncherArgs reads the shared name'
        Assert-Equal 1 ([regex]::Matches($df, 'GENAI_CUDA_LAUNCHER').Count - 1) 'declared once, mapped once: no other stage re-keys on it'
    }

    It 'starts, reports and drains its own server around the arm64 Vulkan layer dependencies (mutation)' {
        $text = & $script:ReadRepo 'windows/scripts/build/Build-VulkanValidationLayers.ps1'
        $order = @('Start-SccacheServerSession', 'Invoke-CmakeConfigure -SourceDir $dep.SourceDir', 'Write-SccacheStatsToStderr -Advanced -RequireRemote', 'Complete-SccacheServerSession', 'Complete-SourceBuild')
        $at = @($order | ForEach-Object { $text.IndexOf($_) })
        Assert-False ($at -contains -1) "every step is there: $($order -join ', ')"
        for ($i = 1; $i -lt $at.Count; $i++) { Assert-True ($at[$i] -gt $at[$i - 1]) "$($order[$i - 1]) before $($order[$i])" }
    }
}
