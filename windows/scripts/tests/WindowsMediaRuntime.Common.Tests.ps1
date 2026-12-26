#requires -Version 7.0
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT
# NOT covered: a real chain install, ORT linked statically into another DLL, bytes the census would call foreign.

Describe 'WindowsMediaRuntime.Common' {

    # New-BuildContext is called here directly. Unforced: a -Force reload after another suite's breaks its guarded Shared import.
    Import-Module (Join-Path (Split-Path $PSScriptRoot -Parent) 'modules\WindowsBuild.Common.psm1') -DisableNameChecking
    Import-Module (Join-Path (Split-Path $PSScriptRoot -Parent) 'modules\WindowsMediaRuntime.Common.psm1') -Force -DisableNameChecking

    $files = @{ 'gst-a/bin/gstreamer-1.0-0.dll' = "a$([Environment]::NewLine)"; 'gst-a/bin/glib-2.0-0.dll' = "a$([Environment]::NewLine)"
        'gst-a/bin/notes.txt' = "a$([Environment]::NewLine)"; 'gst-a/bin/onnxruntime_c_api.h' = 'header'; 'gst-a/bin/onnxruntime.lib' = 'import-lib'
        'gst-b/bin/gstreamer-1.0-0.dll' = "b$([Environment]::NewLine)"
        'gst-foreign/bin/gstreamer-1.0-0.dll' = "f$([Environment]::NewLine)" }
    Invoke-InTestDir -Prefix 'mediart-' -Files $files -Body { param($root)
    $gstA = Join-Path $root 'gst-a\bin'
    $gstB = Join-Path $root 'gst-b\bin'
    $gstForeign = Join-Path $root 'gst-foreign\bin'

    # The chain ORT and GenAI installs in the image's layout, a NuGet package planted inside the chain root, a bundled ORT.
    $nugetNative = 'onnxruntime-source\packages\Microsoft.ML.OnnxRuntime.1.2.3\runtimes\win-x64\native'
    $nugetGenAi = 'Microsoft.ML.OnnxRuntimeGenAI.DirectML.0.14.1'
    $peFixture = [ordered]@{
        'gst-foreign\bin\onnxruntime.dll'                         = 'bundled'
        'gst-dml\bin\DirectML.dll'                               = 'foreign-dml'
        'gst-genai\bin\onnxruntime-genai.dll'                     = 'bundled-genai'
        "$nugetGenAi\runtimes\win-x64\native\onnxruntime-genai.dll" = 'nuget-genai' # GenAI's nupkg holds no ORT file
        'onnxruntime-source\bin\onnxruntime.dll'                  = 'chain-ort'
        'onnxruntime-source\bin\onnxruntime_providers_shared.dll' = 'chain-shared'
        'onnxruntime-source\bin\DirectML.dll'                     = 'dml-ort'
        'onnxruntime-source\lib\onnxruntime_providers_cuda.dll'   = 'chain-cuda'
        "$nugetNative\onnxruntime.dll"                            = 'nuget'
        'onnxruntime-genai-source\lib\onnxruntime-genai.dll'      = 'chain-genai'
        'onnxruntime-genai-source\lib\DirectML.dll'               = 'dml-genai'
    }
    foreach ($rel in $peFixture.Keys) { New-TestPeFile (Join-Path $root $rel) -Tag $peFixture[$rel] }
    [IO.File]::WriteAllText((Join-Path $root 'onnxruntime-source\lib\onnxruntime.lib'), 'lib')
    [IO.File]::WriteAllText((Join-Path $root "$nugetGenAi\$nugetGenAi.nupkg"), 'nupkg')
    $ortRoot, $genRoot = @('onnxruntime-source', 'onnxruntime-genai-source') | ForEach-Object { Join-Path $root $_ }
    $plantedNative, $ortBin, $ortLib, $genLib = @($nugetNative, 'onnxruntime-source\bin', 'onnxruntime-source\lib',
        'onnxruntime-genai-source\lib') | ForEach-Object { (Resolve-Path -LiteralPath (Join-Path $root $_)).Path }

    $logDir = Join-Path $root 'logs'
    New-Item -ItemType Directory -Path $logDir -Force | Out-Null
    $ctx = New-BuildContext -Workspace $root -LogDir $logDir
    $ctx.SuppressConsoleOutput = $true
    # The NuGet-era version parameters stay accepted and ignored, so the GStreamer-only cases still pass them empty.
    $listGStreamer = { param([string[]]$GStreamerRoot)
        Get-MediaRuntimeDirectory -GStreamerRoot $GStreamerRoot -OnnxRoot '' -OnnxVersion '' -OnnxGenAiVersion '' -OnnxDirectMlVersion ''
    }
    $stageGStreamer = { param([string]$Target, [string[]]$GStreamerRoot)
        Copy-MediaRuntimeBundle -Context $ctx -TargetDir $Target -GStreamerRoot $GStreamerRoot `
            -OnnxRoot '' -OnnxVersion '' -OnnxGenAiVersion '' -OnnxDirectMlVersion ''
    }
    $assertSameBytes = { param([string]$From, [string]$To, [string]$Name)
        Assert-Equal (Get-FileHash -LiteralPath (Join-Path $From $Name)).Hash (Get-FileHash -LiteralPath (Join-Path $To $Name)).Hash $Name
    }
    $chainOrder = @((Resolve-Path -LiteralPath $gstA).Path, $ortLib, $ortBin) -join '|'

    Invoke-WithEnv @{ WINDOWS_TARGET_ARCH = $null; ONNX_ROOT = $null; ONNX_GENAI_ROOT = $null; GSTREAMER_BIN = $null } {

        It 'returns an EMPTY ARRAY, not $null, when nothing is installed' {
            # Under StrictMode an unrolled empty array is $null, and $null.Count kills the step after a good compile.
            $r = @(& $listGStreamer @((Join-Path $root 'nope')))
            Assert-Equal 0 $r.Count
        }

        It 'lists an extra GStreamer root that exists' {
            $r = @(& $listGStreamer @($gstA))
            Assert-True ($r -contains (Resolve-Path -LiteralPath $gstA).Path)
        }

        It 'skips a named root that does not exist instead of failing' {
            $r = @(& $listGStreamer @((Join-Path $root 'absent'), $gstA))
            Assert-Equal 1 $r.Count
        }

        It 'de-duplicates two spellings of one directory' {
            $twice = Join-Path (Join-Path $gstA '..') 'bin'
            $r = @(& $listGStreamer @($gstA, $twice))
            Assert-Equal 1 $r.Count
        }

        It 'probes GSTREAMER_BIN, the image''s C:\runtime\bin, after the named roots (mutation)' {
            Invoke-WithEnv @{ GSTREAMER_BIN = $gstB } {
                $r = @(Get-MediaRuntimeDirectory -GStreamerRoot @($gstA) -OnnxRoot '')
                Assert-Equal ((@($gstA, $gstB) | ForEach-Object { (Resolve-Path -LiteralPath $_).Path }) -join '|') ($r -join '|')
            }
        }

        It 'stages the image''s GStreamer with no root named (AccelerANTgine run 36044940426, mutation)' {
            # That run staged only the ORT DLLs: GStreamer was looked for where the SDK installer puts it.
            $target = Join-Path $root 'stage9\bin'
            Invoke-WithEnv @{ GSTREAMER_BIN = $gstA } {
                $n = Copy-MediaRuntimeBundle -Context $ctx -TargetDir $target -OnnxRoot $ortRoot
                Assert-Equal 6 $n 'gst 2 + ort lib 1 + ort bin 3'
                Assert-True (Test-Path -LiteralPath (Join-Path $target 'gstreamer-1.0-0.dll'))
            }
        }

        It 'resolves the chain ORT: ONNX_ROOT\lib then \bin, after GStreamer (mutation)' {
            $r = @(Get-MediaRuntimeDirectory -GStreamerRoot @($gstA) -OnnxRoot $ortRoot)
            Assert-Equal $chainOrder ($r -join '|')
        }

        It 'lists the chain GenAI before the chain ORT, so ORT wins a name collision (mutation)' {
            $r = @(Get-MediaRuntimeDirectory -GStreamerRoot @() -OnnxRoot $ortRoot -OnnxGenAiRoot $genRoot)
            Assert-Equal (@($genLib, $ortLib, $ortBin) -join '|') ($r -join '|')
        }

        It 'never walks a NuGet runtimes\<rid>\native tree, even one inside the chain root (mutation)' {
            $r = @(Get-MediaRuntimeDirectory -GStreamerRoot @() -OnnxRoot $ortRoot)
            Assert-False ($r -contains (Resolve-Path -LiteralPath $plantedNative).Path) ($r -join ', ')
            Assert-Equal 2 $r.Count
        }

        It 'refuses an ONNX_ROOT that is not the chain install, before listing anything (mutation)' {
            # Get-OnnxChainLayout owns the rules (NuGet tree, release zip, wrong machine, GenAI with its own ORT); its suite pins them.
            Assert-Throws { Get-MediaRuntimeDirectory -GStreamerRoot @($gstA) -OnnxRoot (Join-Path $ortRoot 'packages') } `
                -MessagePattern 'not the chain install.*chain build only' 'a NuGet root must not stage anything'
            Assert-Throws { Get-MediaRuntimeDirectory -GStreamerRoot @() -OnnxRoot '' -OnnxGenAiRoot $genRoot } `
                -MessagePattern 'ONNX_ROOT is not set' 'GenAI without the chain ORT'
            # A NuGet GenAI root used to pass and then stage no GenAI at all, silently.
            $target = Join-Path $root 'stage-nuget-genai\bin'
            Assert-Throws { Copy-MediaRuntimeBundle -Context $ctx -TargetDir $target -OnnxRoot $ortRoot -OnnxGenAiRoot (Join-Path $root $nugetGenAi) } `
                -MessagePattern 'is a NuGet package.*chain build only' 'a NuGet GenAI root'
            Assert-Equal 0 @(Get-ChildItem -LiteralPath $target -Force).Count 'nothing staged before the refusal'
        }

        It 'refuses an ORT DLL bundled in a GStreamer directory (mutation)' {
            Assert-Throws { Get-MediaRuntimeDirectory -GStreamerRoot @($gstForeign) -OnnxRoot $ortRoot } `
                -MessagePattern 'outside the chain install.*onnxruntime\.dll'
            Assert-Throws { Get-MediaRuntimeDirectory -GStreamerRoot @($gstForeign) -OnnxRoot '' } `
                -MessagePattern 'outside the chain install' 'no ONNX_ROOT does not make a bundled ORT acceptable'
            Assert-Throws { Get-MediaRuntimeDirectory -GStreamerRoot @((Join-Path $root 'gst-genai\bin')) -OnnxRoot $ortRoot -OnnxGenAiRoot $genRoot } `
                -MessagePattern 'outside the chain install.*onnxruntime-genai\.dll' 'a bundled GenAI is as foreign as a bundled ORT'
        }

        It 'refuses DirectML from a GStreamer root before copying (mutation)' {
            $gstDml = Join-Path $root 'gst-dml\bin'
            $target = Join-Path $root 'stage-foreign-dml\bin'
            Assert-Throws { Get-MediaRuntimeDirectory -GStreamerRoot @($gstDml) -OnnxRoot $ortRoot } `
                -MessagePattern 'outside the chain install.*DirectML\.dll'
            Assert-Throws { Copy-MediaRuntimeBundle -Context $ctx -TargetDir $target -GStreamerRoot @($gstDml) -OnnxRoot $ortRoot } `
                -MessagePattern 'outside the chain install.*DirectML\.dll'
            Assert-False (Test-Path -LiteralPath (Join-Path $target 'DirectML.dll'))
        }

        It 'ignores ONNX headers and import libraries in a GStreamer root during foreign-DLL checks' {
            $r = @(Get-MediaRuntimeDirectory -GStreamerRoot @($gstA) -OnnxRoot $ortRoot)
            Assert-True ($r -contains (Resolve-Path -LiteralPath $gstA).Path)
        }

        It 'accepts a chain directory passed as a GStreamer root and still lists it last' {
            $r = @(Get-MediaRuntimeDirectory -GStreamerRoot @($ortBin, $gstA) -OnnxRoot $ortRoot)
            Assert-Equal $chainOrder ($r -join '|')
            $target = Join-Path $root 'stage-chain-as-gst\bin'
            [void](Copy-MediaRuntimeBundle -Context $ctx -TargetDir $target -GStreamerRoot @($ortBin, $gstA) -OnnxRoot $ortRoot)
            & $assertSameBytes $ortBin $target 'DirectML.dll'
        }

        It 'ignores the NuGet-era version parameters' {
            $with = @(Get-MediaRuntimeDirectory -GStreamerRoot @($gstA) -OnnxRoot $ortRoot `
                    -OnnxVersion '1.2.3' -OnnxGenAiVersion '0.1.0' -OnnxDirectMlVersion '1.2.3')
            $without = @(Get-MediaRuntimeDirectory -GStreamerRoot @($gstA) -OnnxRoot $ortRoot)
            Assert-Equal ($without -join '|') ($with -join '|')
        }

        It 'stages every DLL and reports the distinct count' {
            $target = Join-Path $root 'stage1\bin'
            $n = & $stageGStreamer $target @($gstA)
            Assert-Equal 2 $n
            Assert-True (Test-Path -LiteralPath (Join-Path $target 'gstreamer-1.0-0.dll'))
            Assert-True (Test-Path -LiteralPath (Join-Path $target 'glib-2.0-0.dll'))
        }

        It 'copies DLLs only, never the rest of the directory' {
            $target = Join-Path $root 'stage2\bin'
            [void](& $stageGStreamer $target @($gstA))
            Assert-False (Test-Path -LiteralPath (Join-Path $target 'notes.txt'))
        }

        It 'creates the target directory when it does not exist' {
            $target = Join-Path $root 'stage3\deep\bin'
            [void](& $stageGStreamer $target @($gstA))
            Assert-True (Test-Path -LiteralPath $target)
        }

        It 'counts a name found in two directories once, and the LAST one wins' {
            # Resolver order is load order, so a later directory winning is the documented precedence.
            $target = Join-Path $root 'stage4\bin'
            $n = & $stageGStreamer $target @($gstA, $gstB)
            Assert-Equal 2 $n
            Assert-Equal 'b' (Get-Content -LiteralPath (Join-Path $target 'gstreamer-1.0-0.dll') -Raw).Trim()
        }

        It 'returns 0 and does not throw when there is no payload at all' {
            # Media features are opt-in, so a build without them is legitimate.
            $target = Join-Path $root 'stage5\bin'
            $n = & $stageGStreamer $target @((Join-Path $root 'nowhere'))
            Assert-Equal 0 $n
        }

        It 'stages the chain ORT bytes, and the chain DirectML.dll over GenAI''s (mutation)' {
            $target = Join-Path $root 'stage6\bin'
            $n = Copy-MediaRuntimeBundle -Context $ctx -TargetDir $target -GStreamerRoot @($gstA) `
                -OnnxRoot $ortRoot -OnnxGenAiRoot $genRoot
            Assert-Equal 7 $n 'gst 2 + genai 2 + ort lib 1 + ort bin 3, DirectML.dll counted once'
            foreach ($name in 'onnxruntime.dll', 'onnxruntime_providers_shared.dll', 'DirectML.dll') { & $assertSameBytes $ortBin $target $name }
            & $assertSameBytes $genLib $target 'onnxruntime-genai.dll'
        }

        It 'refuses a TargetDir left holding ORT or GenAI that is not the chain''s bytes (mutation)' {
            # A stale copy is foreign under Stale's roots; under Clean's the chain overwrites it and the check passes.
            $cases = @(
                @{ Name = 'onnxruntime.dll'; Stale = @{ OnnxRoot = '' }; Clean = @{ OnnxRoot = $ortRoot } }
                @{ Name = 'onnxruntime-genai.dll'; Stale = @{ OnnxRoot = $ortRoot }; Clean = @{ OnnxRoot = $ortRoot; OnnxGenAiRoot = $genRoot } }
                @{ Name = 'DirectML.dll'; Stale = @{ OnnxRoot = '' }; Clean = @{ OnnxRoot = $ortRoot } }
            )
            foreach ($case in $cases) {
                $target = Join-Path $root "stage7\$([IO.Path]::GetFileNameWithoutExtension($case.Name))"
                New-TestPeFile (Join-Path $target $case.Name) -Tag "stale-$($case.Name)"
                $stale, $clean = $case.Stale, $case.Clean
                Assert-Throws { Copy-MediaRuntimeBundle -Context $ctx -TargetDir $target -GStreamerRoot @($gstA) @stale } `
                    -MessagePattern ('not the chain''s bytes: ' + [regex]::Escape($case.Name) + '\.') $case.Name
                [void](Copy-MediaRuntimeBundle -Context $ctx -TargetDir $target -GStreamerRoot @() @clean)
            }
            New-TestPeFile (Join-Path $target 'onnxruntime_providers_webgpu.dll') -Tag 'prebuilt-ep'
            Assert-Throws { Copy-MediaRuntimeBundle -Context $ctx -TargetDir $target -GStreamerRoot @() @clean } `
                -MessagePattern 'not the chain''s bytes: onnxruntime_providers_webgpu\.dll\.' 'an EP the chain did not build is foreign'
        }

        It 'the bundle check compares bytes, not only names (mutation)' {
            # End to end the chain copy always overwrites; a failed or skipped copy is what this catches.
            $check = { param($t, $c) Assert-MediaRuntimeOnnxFromChain -TargetDir $t -ChainDirectory $c }
            $mod = Get-Module -Name 'WindowsMediaRuntime.Common'
            $target = Join-Path $root 'stage8\bin'
            New-TestPeFile (Join-Path $target 'onnxruntime.dll') -Tag 'same-name-other-bytes'
            Assert-Throws { & $mod $check $target @($ortBin) } -MessagePattern 'not the chain''s bytes: onnxruntime\.dll'
            Copy-Item -LiteralPath (Join-Path $ortBin 'onnxruntime.dll') -Destination $target -Force
            & $mod $check $target @($ortBin)
        }

        It 'exports exactly the documented functions' {
            $m = Get-Module -Name 'WindowsMediaRuntime.Common'
            Assert-Equal ('Copy-GStreamerPlugin,Copy-MediaRuntimeBundle,Get-GStreamerPluginDirectory,Get-GStreamerPluginFile,' +
                'Get-GStreamerPluginScanner,Get-MediaRuntimeDirectory') (($m.ExportedFunctions.Keys | Sort-Object) -join ',')
        }
    }

    }
}

Describe 'GStreamer plugins of a package' {

    Invoke-InTestDir -Prefix 'mediaplug-' -Body { param($root)
    $plugins = Join-Path $root 'runtime\lib\gstreamer-1.0'
    foreach ($name in 'coreelements', 'app', 'vpx') { New-TestPeFile (Join-Path $plugins "gst$name.dll") -Tag $name }
    New-TestPeFile (Join-Path $plugins 'gstarm.dll') -Machine 0xAA64
    $scanner = Join-Path $root 'runtime\libexec\gstreamer-1.0\gst-plugin-scanner.exe'
    New-TestPeFile $scanner
    $leaf = { param([string[]]$Path) @($Path | ForEach-Object { Split-Path $_ -Leaf }) -join ',' }
    $listed = { param([string]$Path) (@(Get-ChildItem -LiteralPath $Path -File | ForEach-Object Name | Sort-Object) -join ',') }

    Invoke-WithEnv @{ GSTREAMER_BIN = (Join-Path $root 'runtime\bin'); GSTREAMER_PLUGIN_DIR = $null } {

        It 'finds the plugins beside GSTREAMER_BIN, and still takes GSTREAMER_PLUGIN_DIR first (mutation)' {
            Assert-Equal $plugins (Get-GStreamerPluginDirectory)
            Invoke-WithEnv @{ GSTREAMER_BIN = $null } {
                Assert-Equal 'C:\runtime\lib\gstreamer-1.0' ((Get-GStreamerPluginDirectory) -replace '/', '\') 'the image sets the variable; a bare shell gets its value'
                Invoke-WithEnv @{ GSTREAMER_PLUGIN_DIR = $plugins } { Assert-Equal $plugins (Get-GStreamerPluginDirectory) 'OxidANT and the arm64 app name the folder itself' }
            }
        }

        It 'copies the named plugins, with or without their prefix, and returns the copies (mutation)' {
            $target = Join-Path $root 'app\lib\gstreamer-1.0'
            $copies = @(Copy-GStreamerPlugin -Name 'gstcoreelements', 'app' -OptionalName 'vpx' -Destination $target)
            Assert-Equal ((@('gstcoreelements.dll', 'gstapp.dll', 'gstvpx.dll') | ForEach-Object { Join-Path $target $_ }) -join ',') ($copies -join ',')
            Assert-Equal 'gstapp.dll,gstcoreelements.dll,gstvpx.dll' (& $listed $target) 'and nothing the caller did not name'
            Assert-Match 'app$' ([IO.File]::ReadAllText($copies[1])) 'the plugin''s own bytes'
        }

        It 'names every missing plugin and copies none of the others (mutation)' {
            $target = Join-Path $root 'incomplete'
            Assert-Throws { Copy-GStreamerPlugin -Name 'coreelements', 'winks', 'gstmediafoundation' -Destination $target } `
                -MessagePattern ([regex]::Escape("GStreamer plugins missing from $plugins`: gstwinks, gstmediafoundation."))
            Assert-False (Test-Path -LiteralPath $target)
        }

        It 'only warns about a missing optional plugin, and names it (mutation)' {
            $files = @(Get-GStreamerPluginFile -Name 'app' -OptionalName 'vpx', 'd3d11' -WarningVariable said -WarningAction SilentlyContinue)
            Assert-Equal 'gstapp.dll,gstvpx.dll' (& $leaf $files)
            Assert-Equal "Optional GStreamer plugin gstd3d11 is not in $plugins" (@($said) -join '|')
        }

        It 'stops when a copy fails, even where the session goes on after errors (mutation)' {
            $target = Join-Path $root 'in-use'
            $null = New-Item -ItemType Directory -Path $target
            $held = [IO.File]::Open((Join-Path $target 'gstapp.dll'), 'Create', 'ReadWrite', 'None')
            $before = $global:ErrorActionPreference
            $global:ErrorActionPreference = 'Continue'
            try { Assert-Throws { Copy-GStreamerPlugin -Name 'app' -Destination $target } -MessagePattern 'gstapp\.dll' }
            finally { $global:ErrorActionPreference = $before; $held.Dispose() }
        }

        It 'refuses a plugin and a scanner of the wrong machine when the target is named (mutation)' {
            Assert-Equal 'gstapp.dll' (& $leaf @(Get-GStreamerPluginFile -Name 'app' -Arch amd64))
            Assert-Throws { Get-GStreamerPluginFile -Name 'app', 'arm' -Arch amd64 } -MessagePattern 'GStreamer: .*gstarm\.dll is PE machine 0xAA64, expected 0x8664'
            Assert-Throws { Get-GStreamerPluginScanner -Arch arm64 } -MessagePattern 'GStreamer: .*gst-plugin-scanner\.exe is PE machine 0x8664, expected 0xAA64'
        }

        It 'copies no plugin when one of them is of the wrong machine (mutation)' {
            $target = Join-Path $root 'arm64-package'
            Assert-Throws { Copy-GStreamerPlugin -Name 'arm', 'app' -Destination $target -Arch arm64 } -MessagePattern 'GStreamer: .*gstapp\.dll is PE machine 0x8664, expected 0xAA64'
            Assert-False (Test-Path -LiteralPath $target)
        }

        It 'returns the scanner of the same image, or throws (mutation)' {
            Assert-Equal $scanner (Get-GStreamerPluginScanner -Arch amd64)
            Invoke-WithEnv @{ GSTREAMER_BIN = (Join-Path $root 'other\bin') } {
                Assert-Throws { Get-GStreamerPluginScanner } -MessagePattern 'gst-plugin-scanner\.exe is missing from the image: .*other[\\/]libexec'
            }
        }
    }

    }
}
