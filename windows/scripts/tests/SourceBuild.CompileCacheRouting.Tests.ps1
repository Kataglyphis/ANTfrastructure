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
    It 'hands meson (dav1d, x264) the sccache shim, and nothing without a remote backend (mutation)' {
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
        foreach ($site in @(
                @{ Script = 'Build-FfmpegCodecs.ps1'; Function = 'Get-CodecMesonCompiler'; Check = $meson })) {
            Invoke-ShimFixture -Script $site.Script -Function $site.Function -Body $site.Check
        }
    }

    It 'builds PyAV and its twin with clang-cl, lld-link and llvm-lib, through sccache when there is one, the target an argument (mutation)' {
        $path = 'windows\scripts\build\Build-FfmpegFromSource.ps1'
        . (Get-ScriptFunctionDefinition -ScriptPath $path -FunctionName 'Get-PyavCompilerEnvironment')
        $text = [IO.File]::ReadAllText((Join-Path $script:Repo $path))
        Invoke-InTestDir { param($d)
            $llvm = Join-Path $d 'llvm'
            $null = New-Item -ItemType File -Force -Path ('clang-cl.exe', 'lld-link.exe', 'llvm-lib.exe' | ForEach-Object { Join-Path $llvm $_ })
            $seen = New-TestCallState
            function New-ForwardShim { param($Command, $OutDir, $ExeName, $Builder) $seen.Calls.Add(@($ExeName, (@($Command) -join '|'), $Builder)); Join-Path $OutDir $ExeName }
            $clang = Join-Path $llvm 'clang-cl.exe'
            $pyavEnv = Get-PyavCompilerEnvironment -Sccache $script:FakeSccache -ShimDir "$d\shim" -TargetTriple 'aarch64-pc-windows-msvc' -ClangCl $clang
            Assert-TestSequence -Actual $seen.Calls[0] -Expected @('cl.exe', "C:\s\sccache.exe|$clang|--target=aarch64-pc-windows-msvc", $clang)
            Assert-TestSequence -Actual $seen.Calls[1] -Expected @('link.exe', (Join-Path $llvm 'lld-link.exe'), $clang)
            Assert-TestSequence -Actual $seen.Calls[2] -Expected @('lib.exe', (Join-Path $llvm 'llvm-lib.exe'), $clang)
            Assert-Equal "$d\shim" ($pyavEnv.PATH -split ';')[0] 'the shims win setuptools'' PATH lookup for cl, link and lib'
            Assert-Equal '1' $pyavEnv.DISTUTILS_USE_SDK 'setuptools takes its tools from PATH'
            Assert-Equal '1' $pyavEnv.MSSdk
            $seen.Calls.Clear()
            $null = Get-PyavCompilerEnvironment -Sccache $null -ShimDir "$d\shim" -ClangCl $clang
            Assert-TestSequence -Actual $seen.Calls[0] -Expected @('cl.exe', $clang, $clang) 'no remote backend and no cross target: clang-cl itself'
            Remove-Item -LiteralPath (Join-Path $llvm 'lld-link.exe')
            Assert-Throws { Get-PyavCompilerEnvironment -Sccache $null -ShimDir "$d\shim" -ClangCl $clang } 'no lld-link, no build'
        }
        Assert-Match "\`$pyavTriple = if \(\`$ffCross\) \{ Get-ClangTargetTriple -Arch \(Get-WindowsTargetArch\) \} else \{ '' \}" $text 'the cross lane names its target'
        Assert-Match '(?s)Invoke-WithProcessEnvironment -Environment \$pyavCompilerEnv -ScriptBlock \{\s*#[^\n]*\n\s*Invoke-PythonWheelBuild [^\n]*\n\s*Assert-PyavClangLinked -BuildDir [^\n]*\n\s*\[void\]\(Invoke-FreeThreadedTwinWheel [^\n]*\n[^\n]*\n\s*Assert-PyavClangLinked -BuildDir ' $text 'the GIL wheel and its twin build inside it, each graded'
        Assert-Match "Import-Module \(Resolve-SourceBuildLeafModule -AssetRoot \`$scriptAssetRoot -Name 'WindowsSccacheShim\.Build\.psm1'\)" $text
    }

    It 'fails a PyAV module MSVC''s linker wrote, and an empty build (mutation)' {
        . (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\build\Build-FfmpegFromSource.ps1' -FunctionName 'Assert-PyavClangLinked')
        Invoke-InTestDir { param($d)
            $lib = Join-Path $d 'build\lib.win-amd64-cpython-315\av'
            $null = New-Item -ItemType Directory -Path $lib
            Assert-Throws { Assert-PyavClangLinked -BuildDir "$d\build" } 'no module, nothing proven'
            Set-Content -LiteralPath (Join-Path $lib 'a.pyd') -Value 'lld'
            Set-Content -LiteralPath (Join-Path $lib 'b.pyd') -Value 'msvc'
            function Test-PeRichHeader { param($Path) (Get-Content -LiteralPath $Path -Raw).Trim() -eq 'msvc' }
            Assert-Throws { Assert-PyavClangLinked -BuildDir "$d\build" 6>$null } 'one MSVC-linked module fails the build'
            Remove-Item -LiteralPath (Join-Path $lib 'b.pyd')
            Assert-PyavClangLinked -BuildDir "$d\build" 6>$null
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
