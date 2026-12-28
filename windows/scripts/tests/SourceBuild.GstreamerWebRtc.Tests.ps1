#requires -Version 7.0
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT

# WebRTC on Windows broke twice with every gate green: libffi linked a zeroed type table, and OpenSSL 4 read an empty DTLS BIO as EOF.

# New-OrtTestPe's export table retargeted at libffi's three descriptors; -Bss leaves them past the raw data, an uninitialized tail.
function New-LibffiTestPe {
    param([Parameter(Mandatory)][string]$Path, [hashtable]$Type = @{}, [switch]$Bss)
    $names = @('ffi_type_pointer', 'ffi_type_sint32', 'ffi_type_void')
    New-OrtTestPe -Path $Path -Export $names
    $pe = [System.IO.File]::ReadAllBytes($Path)
    # Its one section maps RVA 0x1000 to file offset 0x200, in a file padded to 2048 bytes.
    $toFile = { param($rva) [int]($rva - 0x1000 + 0x200) }
    $exportEnd = [BitConverter]::ToUInt32($pe, 0x58 + 112) + [BitConverter]::ToUInt32($pe, 0x58 + 116)
    $dataRva = $exportEnd + (8 - $exportEnd % 8) % 8
    $functions = & $toFile ([BitConverter]::ToUInt32($pe, (& $toFile ([BitConverter]::ToUInt32($pe, 0x58 + 112))) + 28))
    for ($i = 0; $i -lt $names.Count; $i++) {
        [BitConverter]::GetBytes([uint32]($dataRva + 24 * $i)).CopyTo($pe, $functions + 4 * $i)
        $t = if ($Type.ContainsKey($names[$i])) { $Type[$names[$i]] } else { @(0, 0, 0) }
        $at = & $toFile ($dataRva + 24 * $i)
        [BitConverter]::GetBytes([uint64]$t[0]).CopyTo($pe, $at)
        [BitConverter]::GetBytes([uint16]$t[1]).CopyTo($pe, $at + 8)
        [BitConverter]::GetBytes([uint16]$t[2]).CopyTo($pe, $at + 10)
    }
    # The virtual size covers the descriptors; under -Bss the raw size stops before them, though the bytes are in the file.
    [BitConverter]::GetBytes([uint32]($dataRva + 72 - 0x1000)).CopyTo($pe, 0x148 + 8)
    [BitConverter]::GetBytes([uint32]($dataRva - 0x1000 + $(if ($Bss) { 0 } else { 72 }))).CopyTo($pe, 0x148 + 16)
    [System.IO.File]::WriteAllBytes($Path, $pe)
}

$script:goodTypes = @{ ffi_type_sint32 = @(4, 4, 10); ffi_type_pointer = @(8, 8, 14); ffi_type_void = @(1, 1, 0) }

Describe 'Assert-LibffiTypeExport (the shipped-bytes guard for ffi-7.dll)' {

    It 'passes the descriptors types.c defines' {
        Invoke-InTestDir { param($dir)
            New-LibffiTestPe -Path (Join-Path $dir 'ffi-7.dll') -Type $script:goodTypes
            Assert-Match 'sint32 4/4/10' (Assert-LibffiTypeExport -Path (Join-Path $dir 'ffi-7.dll'))
        }
    }

    It 'fails the zeroed table a /FORCE:MULTIPLE link shipped' {
        Invoke-InTestDir { param($dir)
            New-LibffiTestPe -Path (Join-Path $dir 'ffi-7.dll')
            Assert-Throws { Assert-LibffiTypeExport -Path (Join-Path $dir 'ffi-7.dll') } -MessagePattern 'ffi_type_sint32 is size=0 align=0 type=0'
        }
    }

    It 'reads a .bss tail as zeros, the way the loader maps it, and fails it' {
        Invoke-InTestDir { param($dir)
            New-LibffiTestPe -Path (Join-Path $dir 'ffi-7.dll') -Type $script:goodTypes -Bss
            Assert-Throws { Assert-LibffiTypeExport -Path (Join-Path $dir 'ffi-7.dll') } -MessagePattern 'ffi_type_void is size=0'
        }
    }

    It 'fails one wrong field, not only an all-zero table' {
        Invoke-InTestDir { param($dir)
            $types = $script:goodTypes.Clone()
            $types['ffi_type_sint32'] = @(4, 4, 9)
            New-LibffiTestPe -Path (Join-Path $dir 'ffi-7.dll') -Type $types
            Assert-Throws { Assert-LibffiTypeExport -Path (Join-Path $dir 'ffi-7.dll') } -MessagePattern 'ffi_type_sint32 is size=4 align=4 type=9'
        }
    }

    It 'names a missing export and refuses a non-PE file' {
        Invoke-InTestDir { param($dir)
            New-LibffiTestPe -Path (Join-Path $dir 'ffi-7.dll') -Type $script:goodTypes
            Assert-Throws { Read-PeExportData -Path (Join-Path $dir 'ffi-7.dll') -Name 'ffi_type_double' } -MessagePattern 'does not export ffi_type_double'
            $badSignature = [System.IO.File]::ReadAllBytes((Join-Path $dir 'ffi-7.dll'))
            $peOffset = [BitConverter]::ToUInt32($badSignature, 0x3C)
            $badSignature[[int]$peOffset] = 0
            [System.IO.File]::WriteAllBytes((Join-Path $dir 'bad-signature.dll'), $badSignature)
            Assert-Throws { Read-PeExportData -Path (Join-Path $dir 'bad-signature.dll') -Name 'x' } -MessagePattern 'has no PE signature'
            Set-Content -Path (Join-Path $dir 'not-pe.dll') -Value 'text'
            Assert-Throws { Read-PeExportData -Path (Join-Path $dir 'not-pe.dll') -Name 'x' } -MessagePattern 'not a PE image'
        }
    }
}

Describe 'ConvertTo-GstDtlsRetryRead (upstream 17d22abe89 for OpenSSL 4)' {

    . (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\build\Build-GstreamerFromSource.ps1' -FunctionName 'ConvertTo-GstDtlsRetryRead')
    # bio_method_read as GStreamer 1.29.2 ships it, and the same lines after the upstream commit.
    $before = "  if (!priv->bio_buffer) {`n    GST_LOG_OBJECT (self, `"BIO: EOF`");`n    return 0;`n  }`n"
    $after = "  if (!priv->bio_buffer) {`n    GST_LOG_OBJECT (self, `"BIO: no data available, retry later`");`n    BIO_set_retry_read (bio);`n    return -1;`n  }`n"

    It 'turns the EOF return into upstream''s retry, byte for byte' {
        Assert-Equal $after (ConvertTo-GstDtlsRetryRead -Text $before)
    }

    It 'keeps CRLF sources CRLF' {
        Assert-Equal ($after -replace "`n", "`r`n") (ConvertTo-GstDtlsRetryRead -Text ($before -replace "`n", "`r`n"))
    }

    It 'leaves the fixed text and the other BIO: EOF messages alone' {
        Assert-Equal $after (ConvertTo-GstDtlsRetryRead -Text $after)
        $reset = "      GST_LOG_OBJECT (self, `"BIO: EOF reset`");`n      return 1;`n"
        Assert-Equal $reset (ConvertTo-GstDtlsRetryRead -Text $reset)
    }
}

Describe 'Get-GstRustCargoPlan' {

    $contract = @(Get-RequiredGstPlugin -Arch 'amd64')

    It 'builds exactly the contract''s cargo packages, locked, on amd64' {
        $plan = Get-GstRustCargoPlan -Plugin $contract -Arch 'amd64' -TargetDir 'C:\t' -PkgConfigDir 'C:\p\lib\pkgconfig' -Jobs 8
        $joined = $plan.Args -join ' '
        Assert-Match '^build --release --locked --target-dir C:\\t ' $joined
        Assert-Match '-p gst-plugin-webrtc -p gst-plugin-rtp' $joined
        Assert-Match '--jobs 8$' $joined
        Assert-False ($joined -match '--target ') 'a native build names no target triple'
        Assert-Equal 'C:\p\lib\pkgconfig' $plan.Env['PKG_CONFIG_PATH']
        Assert-Equal '-C target-cpu=x86-64-v3' $plan.Env['CARGO_TARGET_X86_64_PC_WINDOWS_MSVC_RUSTFLAGS'] 'amd64 compiles at the x86-64-v3 floor (CON265)'
        Assert-Equal 2 $plan.Env.Count 'amd64 needs no cross environment'
        Assert-Equal 'C:\t\release\gstrswebrtc.dll,C:\t\release\gstrsrtp.dll' (@($plan.Dlls | ForEach-Object { $_.Path }) -join ',')
    }

    It 'cross-builds for aarch64-pc-windows-msvc with target compilers and pkg-config allowed to cross' {
        $plan = Get-GstRustCargoPlan -Plugin @(Get-RequiredGstPlugin -Arch 'arm64') -Arch 'arm64' -TargetDir 'C:\t' -PkgConfigDir 'C:\p'
        Assert-Match '--target aarch64-pc-windows-msvc' ($plan.Args -join ' ')
        Assert-Equal '1' $plan.Env['PKG_CONFIG_ALLOW_CROSS']
        Assert-Equal 'lld-link' $plan.Env['CARGO_TARGET_AARCH64_PC_WINDOWS_MSVC_LINKER']
        Assert-Equal 'clang-cl' $plan.Env['CC_aarch64_pc_windows_msvc']
        Assert-Equal '--target=aarch64-pc-windows-msvc' $plan.Env['CFLAGS_aarch64_pc_windows_msvc']
        Assert-Equal 'C:\t\aarch64-pc-windows-msvc\release\gstrswebrtc.dll' @($plan.Dlls)[0].Path
    }

    It 'sets no RUSTC_WRAPPER unless the caller passes one' {
        foreach ($arch in 'amd64', 'arm64') {
            $plan = Get-GstRustCargoPlan -Plugin @(Get-RequiredGstPlugin -Arch $arch) -Arch $arch -TargetDir 'C:\t' -PkgConfigDir 'C:\p'
            Assert-False ($plan.Env.Contains('RUSTC_WRAPPER')) "no wrapper on $arch"
        }
    }

    It 'wraps cargo in the cache wrapper with the real clang-cl as CC and CXX, as the other Rust builds are (owner 2026-12-09)' {
        $plan = Get-GstRustCargoPlan -Plugin $contract -Arch 'amd64' -TargetDir 't' -PkgConfigDir 'p' -RustcWrapper 'C:\sccache.exe' -ClangCl 'C:\llvm\bin\clang-cl.exe'
        Assert-Equal 'C:\sccache.exe' $plan.Env['RUSTC_WRAPPER']
        Assert-Equal 'C:\llvm\bin\clang-cl.exe' $plan.Env['CC'] 'never meson''s shim'
        Assert-Equal 'C:\llvm\bin\clang-cl.exe' $plan.Env['CXX']
        Assert-Equal '0' $plan.Env['CARGO_INCREMENTAL']
        Assert-Equal 6 $plan.Env.Count 'the wrapper adds four names to the native pair'
    }
    It 'refuses a wrapper without the real clang-cl, so CC never falls back to the shim' {
        Assert-Throws { Get-GstRustCargoPlan -Plugin $contract -TargetDir 't' -PkgConfigDir 'p' -RustcWrapper 'C:\sccache.exe' } -MessagePattern 'real clang-cl'
    }
    It 'refuses a contract without cargo entries, so the step cannot pass by building nothing' {
        $cOnly = @($contract | Where-Object { $_.Detection -ne 'cargo' })
        Assert-Throws { Get-GstRustCargoPlan -Plugin $cOnly -TargetDir 'C:\t' -PkgConfigDir 'C:\p' } -MessagePattern 'nothing to build'
    }
}

Describe 'Get-GstRustSourceMirrorConfig (gitlab.freedesktop.org git sources go to GitHub)' {

    # Three lock entries in upstream's shape: two from one gitlab source, one from GitHub.
    $lock = @(
        '[[package]]', 'name = "gstreamer"', 'source = "git+https://gitlab.freedesktop.org/gstreamer/gstreamer-rs?branch=main#d523456b641b6258889f30f627cf0825eda7759d"', '',
        '[[package]]', 'name = "gstreamer-sys"', 'source = "git+https://gitlab.freedesktop.org/gstreamer/gstreamer-rs?branch=main#d523456b641b6258889f30f627cf0825eda7759d"', '',
        '[[package]]', 'name = "glib"', 'source = "git+https://github.com/gtk-rs/gtk-rs-core?branch=main#7e58f9f00177227296cfb8a5c2892157e7c8767b"'
    ) -join "`n"

    It 'replaces each gitlab source once, with the same branch, by the GStreamer mirror' {
        $toml = Get-GstRustSourceMirrorConfig -CargoLock $lock
        Assert-Equal 1 ([regex]::Matches($toml, 'replace-with').Count) 'one replacement for the one gitlab source spec'
        Assert-Match '(?m)^\[source\.gitlab-gstreamer-rs-branch-main\]\ngit = "https://gitlab\.freedesktop\.org/gstreamer/gstreamer-rs"\nbranch = "main"\nreplace-with = "github-gstreamer-rs-branch-main"' $toml
        Assert-Match '(?m)^\[source\.github-gstreamer-rs-branch-main\]\ngit = "https://github\.com/GStreamer/gstreamer-rs"\nbranch = "main"' $toml
        Assert-False ($toml -match 'gtk-rs-core') 'a GitHub source needs no replacement'
    }

    It 'keeps a tag or rev spec, so --locked still finds the pinned commit' {
        $tagged = 'source = "git+https://gitlab.freedesktop.org/gstreamer/gstreamer-rs?tag=0.25.1#abc"'
        Assert-Match '(?m)^tag = "0\.25\.1"$' (Get-GstRustSourceMirrorConfig -CargoLock $tagged)
    }

    It 'emits nothing for a lock without gitlab git sources' {
        Assert-Equal '' (Get-GstRustSourceMirrorConfig -CargoLock 'source = "registry+https://github.com/rust-lang/crates.io-index"')
    }
}

Describe 'Build-GstreamerFromSource.ps1: the WebRTC wiring stays in place' {

    $script:gstScript = 'windows/scripts/build/Build-GstreamerFromSource.ps1'
    $text = (Get-TestScriptAst -ScriptPath $script:gstScript).Extent.Text

    It 'links without /FORCE:MULTIPLE and compiles C with -fcommon, the build machine included' {
        Assert-False ($text -match "'/FORCE:MULTIPLE'") '/FORCE:MULTIPLE turned the libffi duplicate symbols into a silently zeroed DLL'
        Assert-Match '-Wno-undef -fcommon' $text
        Assert-Match "(?m)^c_args = \['-fcommon'\]$" $text
    }

    It 'pins meson to PY_MESON_VERSION on both pip paths' {
        Assert-False ($text -match 'pip install meson >') 'the first install floated'
        Assert-False ($text -match '--no-deps meson >>') 'the launcher reinstall floated'
        Assert-Match 'pip install meson==\$mesonPin' $text
        Assert-Match '--no-deps meson==\$mesonPin' $text
    }

    It 'fails the build when the DTLS patch neither applies nor is upstream' {
        Assert-Match "ReadAllText\(\`$dtlsConn\)\.Contains\('BIO: no data available, retry later'\)" $text
        Assert-Match 'neither applied nor is upstream' $text
    }

    It 'runs the libffi guard, the OpenSSL staging and the cargo step on both lanes, before the plugin gate' {
        $driver = (Get-ScriptFunctionDefinition -ScriptPath $script:gstScript -FunctionName 'Invoke-GstSourceBuild').ToString()
        $install = (Get-ScriptFunctionDefinition -ScriptPath $script:gstScript -FunctionName 'Invoke-GstInstall').ToString()
        $verify = (Get-ScriptFunctionDefinition -ScriptPath $script:gstScript -FunctionName 'Assert-GstInstalledPlugins').ToString()
        Assert-Match '(?s)Invoke-GstInstall -mesonExe .*?Install-GstRustPlugins -resolvedSrcDir .*?Assert-GstInstalledPlugins -resolvedInstallDir ' $driver 'install, cargo, verify call order'
        Assert-Match '\$sslRuntimeRoot = if \(\$script:GstCross\)' $install 'OpenSSL runtime staged on both lanes'
        Assert-Match '(?s)Assert-LibffiTypeExport -Path .*?foreach \(\$plugin in @\(Get-RequiredGstPlugin -Arch \$script:GstTargetArch\)\)' $verify 'libffi before plugin iteration'
        Assert-Match 'Test-GstPlugin -plugin \$plugin .*?-Cross:\$script:GstCross' $verify 'both lanes use the plugin gate'
        $pluginGate = (Get-ScriptFunctionDefinition -ScriptPath $script:gstScript -FunctionName 'Test-GstPlugin').ToString()
        Assert-Match '(?s)if \(\$Cross\) \{.*?Get-UnresolvedDeps .*?\} else \{.*?& \$gstInspect' $pluginGate 'static cross and native load verdicts'
        Assert-False ($install -match 'if \(\$script:GstCross\) \{\s*\$sslRuntimeRoot') 'the OpenSSL staging must not be arm64-only again'
    }

    It 'fails a cross plugin with no DLL or no dependency checker' {
        . (Get-ScriptFunctionDefinition -ScriptPath $script:gstScript -FunctionName 'Test-GstPlugin')
        function log { param($Text) }
        Invoke-InTestDir { param($dir)
            $plugin = [pscustomobject]@{ Name = 'webrtc'; Why = 'required for media' }
            $missing = @(Test-GstPlugin -plugin $plugin -gstPluginDir $dir -dumpbin '' -dllSearchDirs @($dir) -Cross)
            Assert-Equal 1 $missing.Count 'an absent DLL fails'
            Assert-Equal 'webrtc' $missing[0].Name 'the failing plugin is returned'
            New-Item -ItemType File -Path (Join-Path $dir 'gstwebrtc.dll') | Out-Null
            $unchecked = @(Test-GstPlugin -plugin $plugin -gstPluginDir $dir -dumpbin '' -dllSearchDirs @($dir) -Cross)
            Assert-Equal 1 $unchecked.Count 'a file without dumpbin proof fails'
        }
    }

    It 'hands cargo the GitHub mirror config built from the checkout''s own Cargo.lock' {
        Assert-Match "Get-GstRustSourceMirrorConfig -CargoLock \(\[System\.IO\.File\]::ReadAllText\(\(Join-Path \`$rsSrcDir 'Cargo\.lock'\)\)\)" $text
        Assert-Match "\`$rsArgs = @\(\`$rsPlan\.Args\) \+ @\('--config', \`$rsSources\)" $text
        Assert-Match '& cargo @rsArgs' $text
    }

    It 'applies the patch folder to the checkout between the clone and cargo, with the three fixes in it' {
        $clone = $text.IndexOf("Invoke-GitClone -RepoUrl 'https://github.com/GStreamer/gst-plugins-rs.git'")
        $apply = $text.IndexOf("Invoke-GstRustPatchFolder -PatchDir (Join-Path `$scriptAssetRoot 'patches\gst-plugins-rs') -SourceDir `$rsSrcDir")
        $cargo = $text.IndexOf('& cargo @rsArgs')
        Assert-Equal $true ($clone -ge 0 -and $apply -gt $clone -and $cargo -gt $apply) 'the patch folder lands after the clone and before cargo runs'
        $names = @(Get-ChildItem -LiteralPath 'windows/scripts/patches/gst-plugins-rs' -Filter '*.patch' -File | Sort-Object Name | ForEach-Object Name)
        Assert-Equal '001-vp8depay-keyframe-first.patch|002-basedepay-return-push-error.patch|003-signaller-queue-before-stop.patch' ($names -join '|')
    }

    It 'hands each patch of the folder to Invoke-SourcePatch and names gst-plugins-rs when there is none (mutation)' {
        $state = New-TestCallState
        Import-Module (Join-Path (Get-RepoRoot) 'windows\scripts\modules\WindowsFolderList.Common.psm1') -Force -Global
        $prelude = 'function Invoke-SourcePatch { param($PatchFile, $SourceDir, $Description) $State.Calls.Add("$(Split-Path -Leaf $PatchFile)|$SourceDir|$Description") }'
        Invoke-TestFunctionMutations -ScriptPath 'windows/scripts/modules/WindowsGstPlugins.Common.psm1' -FunctionName 'Invoke-GstRustPatchFolder' -Prelude $prelude -FixtureState $state -IncludeControl -Case @(
            @{ Find = "-Filter '*.patch'"; Replace = "-Filter '*'"; Expected = 'README\.md' }
            @{ Find = "-Owner 'gst-plugins-rs'"; Replace = "-Owner 'gst'"; Expected = 'gst-plugins-rs: no' }
        ) -Body { param($State)
            Invoke-InTestDir { param($dir)
                $State.Calls.Clear()
                $empty = New-Item -ItemType Directory -Path (Join-Path $dir 'empty')
                Write-TestFileTree -Root $dir -Files @{ '001-a.patch' = 'x'; 'README.md' = 'x' }
                Invoke-MutGstRustPatchFolder -PatchDir $dir -SourceDir 'C:\src'
                Assert-Equal '001-a.patch|C:\src|gst-plugins-rs: 001-a' ($State.Calls -join ',')
                Assert-Throws { Invoke-MutGstRustPatchFolder -PatchDir $empty.FullName -SourceDir 'C:\src' } -MessagePattern 'gst-plugins-rs: no \*\.patch in'
            }
        }
    }

    It 'returns a downstream flow error from the depayloader base class, with its regression test' {
        $patch = Get-Content -LiteralPath 'windows/scripts/patches/gst-plugins-rs/002-basedepay-return-push-error.patch' -Raw
        Assert-Match '\+\+\+ b/net/rtp/src/basedepay/imp\.rs' $patch
        Assert-Match '\+                return Err\(err\);' $patch
        Assert-Match '\+    assert_eq!\(h\.push\(keyframe\(1, 3_000\)\), Err\(gst::FlowError::Eos\)\);' $patch
    }

    It 'queues each signaller message before stop() can close the channel, with its regression test' {
        $patch = Get-Content -LiteralPath 'windows/scripts/patches/gst-plugins-rs/003-signaller-queue-before-stop.patch' -Raw
        Assert-Match '\+\+\+ b/net/webrtc/src/signaller/imp\.rs' $patch
        Assert-Match '\+            if let Err\(err\) = sender\.try_send\(msg\) \{' $patch
        Assert-Match '\+        self\.send\(p::IncomingMessage::EndSession\(p::EndSessionMessage \{' $patch
        Assert-Match '\+        assert_eq!\(\*errors\.lock\(\)\.unwrap\(\), Vec::<String>::new\(\)\);' $patch
        Assert-False ($patch -match '(?m)^\+.*sender\.send\(') 'no message waits in a spawned task for stop() to close the channel'
    }

    It 'finds each plugin DLL by its exact name, never a wildcard that also matches gstrswebrtc.dll' {
        Assert-False ($text -match 'gst\*\$\(\$plugin\.Name\)\*\.dll') 'gst*webrtc*.dll would pick gstrswebrtc.dll for the webrtc entry'
        Assert-Match 'Join-Path \$gstPluginDir "gst\$\(\$plugin\.Name\)\.dll"' $text
    }

    It 'waits for and requests the first keyframe at stream start, whatever request-keyframe is set to' {
        $patch = Get-Content -LiteralPath 'windows/scripts/patches/gst-plugins-rs/001-vp8depay-keyframe-first.patch' -Raw
        Assert-Match '\+            if !frame_header\.is_keyframe && !self\.seen_keyframe\.load\(Ordering::Relaxed\) \{' $patch
        Assert-False ($patch -match '\+            request_keyframe: true,') 'request-keyframe keeps its upstream default; webrtcsrc cannot set it, so the loss path is not changed here'
    }

    It 'drops an incomplete frame at a new frame start instead of panicking on the upstream assert' {
        $patch = Get-Content -LiteralPath 'windows/scripts/patches/gst-plugins-rs/001-vp8depay-keyframe-first.patch' -Raw
        Assert-Match '-            assert!\(state\.pending_frame\.is_empty\(\)\);' $patch
        Assert-Match '\+                state\.pending_frame\.clear\(\);' $patch
    }

    It 'splits the VP8 keyframe and panic repairs into separate reverse patches' {
        $functions = 'Read-Vp8DepayPatch', 'Group-Vp8DepayHunks', 'Write-Vp8DepayPatchParts', 'Split-Vp8DepayPatch'
        . (Get-ScriptFunctionDefinition -ScriptPath 'windows/scripts/diagnostics/Test-GstRsPatchUnit.ps1' -FunctionName $functions)
        Invoke-InTestDir { param($dir)
            $parts = Split-Vp8DepayPatch -PatchFile 'windows/scripts/patches/gst-plugins-rs/001-vp8depay-keyframe-first.patch' -OutputDir $dir
            Assert-Equal 2 $parts.Count
            $keyframe = Get-Content -LiteralPath $parts['Keyframe'] -Raw
            $panic = Get-Content -LiteralPath $parts['Panic'] -Raw
            Assert-MatchCount -Expected 6 -Actual $keyframe -Pattern '(?m)^@@ ' -Message 'all six keyframe hunks stay together'
            Assert-MatchCount -Expected 1 -Actual $panic -Pattern '(?m)^@@ ' -Message 'the panic repair is one independent hunk'
            Assert-Match 'seen_keyframe|AtomicBool' $keyframe
            Assert-False ($keyframe -match 'assert!\(state\.pending_frame\.is_empty') 'the keyframe reversal leaves the panic repair intact'
            Assert-Match 'assert!\(state\.pending_frame\.is_empty' $panic
            Assert-Match 'state\.pending_frame\.clear' $panic
            Assert-False ($panic -match 'seen_keyframe|AtomicBool') 'the panic reversal leaves the keyframe repair intact'
            foreach ($patch in $keyframe, $panic) {
                Assert-MatchCount -Expected 1 -Actual $patch -Pattern '(?m)^diff --git ' -Message 'each partial patch has one file header'
                Assert-False ($patch -match 'net/rtp/src/vp8/tests\.rs') 'both regression tests stay applied during either reversal'
            }
        }
    }
}

function Test-GstReadinessFixture {
    param($Module, $Producer, [string]$Condition, [int]$Port = 0, [string]$LogPath = '', [int]$Seconds = 2)
    $options = @{ Producer = $Producer; Condition = $Condition; Deadline = [DateTime]::UtcNow.AddSeconds($Seconds) }
    if ($Condition -eq 'Port') { $options.Port = $Port }
    else { $options.ProducerLogPath = $LogPath }
    return & $Module { param($arguments) Test-GstLoopbackReadiness @arguments } $options
}

Describe 'Invoke-GstWebRtcLoopback readiness and verdict' {
    $gstModule = @(Get-Module WindowsGstPlugins.Common)[0]

    It 'stops readiness checks as soon as the producer exits' {
        $exited = [pscustomobject]@{ HasExited = $true }
        Assert-False (Test-GstReadinessFixture -Module $gstModule -Producer $exited -Condition Port -Port 1 -Seconds 1)
        Assert-False (Test-GstReadinessFixture -Module $gstModule -Producer $exited -Condition Registration -LogPath 'missing.log' -Seconds 1)
    }

    It 'waits for both the listening port and the producer registration line' {
        Invoke-InTestDir { param($dir)
            $listener = Start-LoopbackListener
            try {
                $producer = [pscustomobject]@{ HasExited = $false }
                $port = ([System.Net.IPEndPoint]$listener.LocalEndpoint).Port
                Assert-True (Test-GstReadinessFixture -Module $gstModule -Producer $producer -Condition Port -Port $port)
            } finally { $listener.Stop() }
            $log = Join-Path $dir 'producer.log'
            Set-Content -LiteralPath $log -Value 'registered as [Producer]'
            Assert-True (Test-GstReadinessFixture -Module $gstModule -Producer $producer -Condition Registration -LogPath $log)
        }
    }

    It 'grades the consumer by its own exit code: nothing in the module rewrites it' {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path 'windows/scripts/modules/WindowsGstPlugins.Common.psm1').Path, [ref]$null, [ref]$null)
        $writes = @($ast.FindAll({ param($n)
                    $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and
                    $n.Left -is [System.Management.Automation.Language.MemberExpressionAst] -and $n.Left.Member.Extent.Text -eq 'ExitCode' }, $true))
        Assert-Equal 1 $writes.Count 'one write of a loopback ExitCode'
        Assert-Equal '$result.ExitCode = $consumer.ExitCode' $writes[0].Extent.Text
    }

    It 'fails a consumer that exits 1 after its frames arrived, as the signaller teardown error did' {
        $prelude = 'function Invoke-GstWebRtcLoopback { [pscustomobject]@{ ExitCode = 1; TimedOut = $false; Port = 1; Detail = @($script:teardownDetail) } }'
        $prelude += "`n`$script:teardownDetail = 'consumer-err: Signalling error: Error: send failed because receiver is gone'"
        Invoke-TestFunctionMutations -ModuleArguments @{ ScriptPath = 'windows/scripts/modules/WindowsGstPlugins.Common.psm1'; FunctionName = @('Assert-GstWebRtcLoopback'); Prelude = $prelude } `
            -Throws 'exit cleanly \(consumer exit 1\): consumer-err: Signalling error: Error: send failed because receiver is gone' `
            -Find 'if ($r.ExitCode -ne 0) {' -Replace 'if ($r.ExitCode -notin 0, 1) {' -IncludeControl -Body { Assert-MutGstWebRtcLoopback }
    }
}
