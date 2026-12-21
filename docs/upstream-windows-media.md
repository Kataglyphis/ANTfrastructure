<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Windows upstream inventory: GStreamer, gst-plugins-rs, meson and FFmpeg

The media stack's local edits on Windows: GStreamer and its meson subprojects, gst-plugins-rs,
meson itself, FFmpeg and its codecs. Before sending one, read the checklist on
[upstream-windows-patches.md](upstream-windows-patches.md).
The tables are generated from `docs/patches/windows-media.json`; [the schema](patch-register.md) defines the columns.

## gstreamer/gstreamer

Pin: `GSTREAMER_VERSION`. Repo: <https://gitlab.freedesktop.org/gstreamer/gstreamer>; merge
requests go there, not to the GitHub mirror. Rows were checked against `main`.

<!-- generated:patch-register.windows-gstreamer:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WM1](#gstreamergstreamer) | gstreamer/gstreamer | onnxinference converts the model path to UTF-16 | `windows/scripts/patches/gstreamer/003-onnxinference-wide-model-path.patch` | required | every onnxinference session fails to load its model | fixed-upstream; main rewrote the element; no release yet | GSTREAMER_VERSION at the first release after 1.29.2 | drop after the bump |
| [WM2](#gstreamergstreamer) | gstreamer/gstreamer | dtls: an empty BIO read signals retry | `windows/scripts/build/Build-GstreamerFromSource.ps1::Invoke-GstDtlsPatch` | required | every DTLS handshake fails with OpenSSL 4 | fixed-upstream; on main; no release yet | GSTREAMER_VERSION at the first release after 1.29.2 | drop after the bump |
| [WM3](#wm3) | gstreamer/gstreamer | mediafoundation detects `winapi_app` only with `msvc` | `windows/scripts/build/Build-GstreamerFromSource.ps1::Invoke-GstMediaFoundationPatch` | required | clang-cl demands a GstWinRt that is never built | draft-ready | n/a: no upstream fix yet | file the draft MR |
| [WM4](#wm4) | gstreamer/gstreamer | base: `have_sse`, `have_sse2` gated on `cpu_family` | `windows/scripts/build/Build-GstreamerFromSource.ps1::have_sse` | required | arm64 compiles x86 resampler code | draft-ready | n/a: no upstream fix yet | file the draft MR |
| [WM5](#gstreamergstreamer) | gstreamer/gstreamer | vulkan: library dir from `host_machine` | `windows/scripts/build/Build-GstreamerFromSource.ps1::Vulkan lib dir follows host_machine` | required | arm64 links the x64 `vulkan-1.lib` | fixed-upstream; main uses meson's vulkan dependency | GSTREAMER_VERSION at the first release after 1.29.2 | drop after the bump; the draft is moot |
| [WM6](#gstreamergstreamer) | gstreamer/gstreamer | gst-libav: `V308`, `V408`, `V410` exclusions dropped | `windows/scripts/build/Build-GstreamerFromSource.ps1::V308/V408/V410` | required | gst-libav names codec IDs FFmpeg removed | fixed-upstream; [gstreamer/gstreamer!12217](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/merge_requests/12217) merged | GSTREAMER_VERSION 1.29.3 or later | drop after 1.29.3 |
| [WM7](#gstreamergstreamer) | gstreamer/gstreamer | ext/opencv: OpenCV 5 header moves | `windows/scripts/build/Build-GstreamerFromSource.ps1::ConvertTo-GstOpenCv5Text` | required | ext/opencv does not compile against OpenCV 5 | fixed-upstream; [gstreamer/gstreamer!12338](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/merge_requests/12338) merged | GSTREAMER_VERSION 1.29.3 or later | drop after 1.29.3 |
| [WM8](#gstreamergstreamer) | gstreamer/gstreamer | ext/opencv: `ftello`, `fseeko` become `_ftelli64`, `_fseeki64` | `windows/scripts/build/Build-GstreamerFromSource.ps1::_ftelli64` | workaround | the CRT has no POSIX seek names | wont-file | n/a: local choice | keep local |
| [WM9](#gstreamergstreamer) | gstreamer/gstreamer | ext/opencv `meson.build` drops `-lopencv_tracking` | `windows/scripts/build/Build-GstreamerFromSource.ps1::-lopencv_tracking` | workaround | the link asks for an unversioned lib that does not exist | wont-file | n/a: local choice | keep local |
| [WM10](#wm10) | gstreamer/gstreamer | tflite headers copied to `tensorflow\lite` | `windows/scripts/build/Build-GstreamerFromSource.ps1::tfAliasRoot` | workaround | the tflite plugin probes the pre-rename path | not-filed | n/a: no upstream fix yet | one MR with Linux entry 52 |
| [WM11](#gstreamergstreamer) | gstreamer/gstreamer | GES `_commit` renamed | `windows/scripts/patches/gstreamer/001-ges-commit-rename.patch` | workaround | dormant: CRT `_commit` collides under `-FIio.h` | wont-file | n/a: local choice | keep local |
| [WM12](#gstreamergstreamer) | gstreamer/gstreamer | tree-wide `cpp_std=c++11` becomes `c++17` | `windows/scripts/build/Build-GstreamerFromSource.ps1::Invoke-GstCppStandardPatch` | workaround | VS 18's STL fails in C++11 mode | wont-file | n/a: local choice | keep local |
| [WM13](#gstreamergstreamer) | gstreamer/gstreamer | `-FIio.h`, POSIX-to-CRT defines, a stub `unistd.h` | `windows/scripts/build/Build-GstreamerFromSource.ps1::Initialize-GstCompatibilityHeaders`, `windows/scripts/build/Build-GstreamerFromSource.ps1::-Disatty=_isatty` | workaround | flex and bison output calls POSIX names | wont-file | n/a: local choice | keep local |
| [WM14](#gstreamergstreamer) | gstreamer/gstreamer | `-Wno-incompatible-pointer-types` and two siblings | `windows/scripts/build/Build-GstreamerFromSource.ps1::-Wno-incompatible-pointer-types` | workaround | clang errors that MSVC lets through | wont-file | n/a: local choice | review at each bump; it hid WM1 |
| [WM15](#gstreamergstreamer) | gstreamer/gstreamer | `-fcommon` | `windows/scripts/build/Build-GstreamerFromSource.ps1::-fcommon` | workaround | libffi's type exports break | wont-file | n/a: local choice | keep local |
| [WM16](#gstreamergstreamer) | gstreamer/gstreamer | extra GUID import libs, compiler-rt builtins | `windows/scripts/build/Build-GstreamerFromSource.ps1::guidLibs`, `windows/scripts/build/Build-GstreamerFromSource.ps1::Get-GstCompilerRtLinkPath` | workaround | lld-link misses libs `link.exe` pulls | wont-file | n/a: local choice | keep local |
| [WM17](#wm17) | llvm/llvm-project | `wasapi`, `cairo` and five more plugins disabled | `windows/scripts/build/Build-GstreamerFromSource.ps1::-Dgst-plugins-bad:wasapi=disabled`, `windows/scripts/build/Build-GstreamerFromSource.ps1::-Dgst-plugins-good:cairo=disabled` | workaround | each fails under clang-cl; cairo crashes clang | not-filed | n/a: no upstream fix yet | re-test on LLVM 23, reduce, file |
| [WM18](#gstreamergstreamer) | gstreamer/gstreamer | wraps pre-extracted; the FFmpeg wrap disabled | `windows/scripts/build/Build-GstreamerFromSource.ps1::[wrap-git]`, `windows/scripts/build/Build-GstreamerFromSource.ps1::FFmpeg.wrap`, `windows/scripts/modules/WindowsMeson.Common.psm1::Invoke-GstWrapProvisioning` | policy | git clone fails in containers; gst-libav would take FFmpeg 7.1.1 | wont-file | n/a: local choice | keep local |
| [WM19](#gstreamergstreamer) | gstreamer/gstreamer | TLS verification off for wrap fetches | `windows/scripts/build/Build-GstreamerFromSource.ps1::GIT_SSL_NO_VERIFY`, `windows/scripts/build/Build-GstreamerFromSource.ps1::PYTHONHTTPSVERIFY` | workaround | wrap fetches fail on the missing CA store | wont-file | n/a: local choice | close the backlog security gap |

<!-- generated:patch-register.windows-gstreamer:end -->

## Meson subprojects and ports

<!-- generated:patch-register.windows-meson-ports:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WM20](#wm20) | gstreamer/meson-ports/libvpx | clang-cl takes the per-file `-mssse3`-style flags | `windows/scripts/patches/gstreamer/002-libvpx-clangcl-simd-flags.patch` | required | libvpx fails with `requires target feature` | not-filed | LIBVPX_MESON_COMMIT at a port commit with the fix | draft MR to the port |
| [WM21](#meson-subprojects-and-ports) | gstreamer/meson-ports/libvpx | `vpx.wrap` becomes a hash-pinned `wrap-file` | `windows/scripts/build/Build-GstreamerFromSource.ps1::Install-GstVpxWrap` | policy | nothing breaks; the fetch is unpinned | wont-file | n/a: local choice | keep local |
| [WM22](#wm22) | gstreamer/meson-ports/libvpx | `default_library=static`, `cpp_std=c++17` | `windows/scripts/build/Build-GstreamerFromSource.ps1::-Dvpx:default_library=static`, `windows/scripts/build/Build-GstreamerFromSource.ps1::-Dvpx:cpp_std=c++17` | workaround | the port refuses `shared` on Windows | wont-file | n/a: local choice | keep; drop `cpp_std` at meson 1.16 |
| [WM23](#meson-subprojects-and-ports) | gstreamer/meson-ports/libffi | the port tarball replaces the bundled wrap | `windows/scripts/modules/WindowsMeson.Common.psm1::Get-GstLibffiArchiveUrl` | policy | libffi's wrap-git cannot clone in a container | wont-file | n/a: local choice | add a sha256 to the pin |
| [WM24](#wm24) | pulseaudio/webrtc-audio-processing | `.m256_f32[` union access becomes a subscript | `windows/scripts/build/Build-GstreamerFromSource.ps1::m256_f32` | required | MSVC-only syntax fails under clang-cl | not-filed | n/a: no upstream fix yet | send `&& !defined(__clang__)` |
| [WM25](#wm25) | ebassi/graphene | `-Werror=undef` stripped | `windows/scripts/build/Build-GstreamerFromSource.ps1::'-Werror=undef'` | workaround | a bare `#if __GNUC__` fails under clang-cl | filed; [ebassi/graphene#251](https://github.com/ebassi/graphene/issues/251) open, [ebassi/graphene#292](https://github.com/ebassi/graphene/issues/292) draft; #251 no longer applies; #292 is ours | n/a: no upstream fix yet | mark #292 ready |
| [WM26](#wm26) | ebassi/graphene | `graphene:sse2=false` | `windows/scripts/build/Build-GstreamerFromSource.ps1::-Dgraphene:sse2=false` | workaround | unproven: SSE intrinsics on aarch64 | filed; [ebassi/graphene#292](https://github.com/ebassi/graphene/issues/292) draft; clang-cl was assumed to have SSE4.1 | n/a: no upstream fix yet | mark it ready |
| [WM27](#meson-subprojects-and-ports) | xiph/opus | `opus:intrinsics=disabled` | `windows/scripts/build/Build-GstreamerFromSource.ps1::-Dopus:intrinsics=disabled` | workaround | aarch64 RTCD needs MSVC's `__emit` | wont-file | n/a: local choice | keep local |

<!-- generated:patch-register.windows-meson-ports:end -->

## gstreamer/gst-plugins-rs

Pin: tag `gstreamer-<GSTREAMER_VERSION>`. Repo: <https://gitlab.freedesktop.org/gstreamer/gst-plugins-rs>.
`Invoke-GstRustPatchFolder` applies every patch of `P/gst-plugins-rs/` in name order, and a miss is fatal.

<!-- generated:patch-register.windows-gst-plugins-rs:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WM28](#wm28) | gstreamer/gst-plugins-rs | `rtpvp8depay2` waits for and requests a keyframe | `windows/scripts/patches/gst-plugins-rs/001-vp8depay-keyframe-first.patch`, `windows/scripts/modules/WindowsGstPlugins.Common.psm1::Invoke-GstRustPatchFolder` | required | a late-joining consumer decodes nothing | not-filed | GSTREAMER_VERSION at a release with the fix | MR for the panic only |
| [WM29](#wm29) | gstreamer/gst-plugins-rs | `RtpBaseDepay2` returns a failed downstream push | `windows/scripts/patches/gst-plugins-rs/002-basedepay-return-push-error.patch` | required | the VP8 loopback never sees EOS | not-filed | GSTREAMER_VERSION at a release with the fix | draft MR with its test |
| [WM30](#wm30) | gstreamer/gst-plugins-rs | the signaller queues a message before `stop()` | `windows/scripts/patches/gst-plugins-rs/003-signaller-queue-before-stop.patch` | required | the consumer exits 1: receiver is gone | filed; [gstreamer/gst-plugins-rs!3174](https://gitlab.freedesktop.org/gstreamer/gst-plugins-rs/-/merge_requests/3174) open | GSTREAMER_VERSION at the release with !3174 | offer our test on !3174 |
| [WM31](#gstreamergst-plugins-rs) | gstreamer/gst-plugins-rs | locked GitLab git sources go to the GitHub mirror | `windows/scripts/modules/WindowsGstPlugins.Common.psm1::Get-GstRustSourceMirrorConfig` | policy | cargo cannot clone GitLab sources in a container | wont-file | n/a: local choice | keep local |

<!-- generated:patch-register.windows-gst-plugins-rs:end -->

## mesonbuild/meson

Pin: `PY_MESON_VERSION`. Repo: <https://github.com/mesonbuild/meson>. `Invoke-MesonBuildSubprojectPatch`
in `modules/WindowsMeson.Common.psm1` rewrites the installed `interpreter.py`. A third defect, `summary()` in a
build-machine subproject, is not patched; meson 1.13.0 stores `summary()` per project and machine
([meson#16297](https://github.com/mesonbuild/meson/pull/16297)).

<!-- generated:patch-register.windows-meson:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WM32](#mesonbuildmeson) | mesonbuild/meson | a failed build-machine subproject keeps its machine | `windows/scripts/modules/WindowsMeson.Common.psm1::Invoke-MesonBuildSubprojectPatch` | required | a native subproject failure is filed under the host | fixed-upstream; in 1.13.0rc3 | PY_MESON_VERSION 1.13.0 or later | drop at 1.13.0; it throws there |
| [WM33](#mesonbuildmeson) | mesonbuild/meson | `configure_file` of a build-only subproject gets its prefix | `windows/scripts/modules/WindowsMeson.Common.psm1::Invoke-MesonBuildSubprojectPatch` | required | two machines write one output path | fixed-upstream; in 1.13.0rc3 | PY_MESON_VERSION 1.13.0 or later | drop with WM32 |

<!-- generated:patch-register.windows-meson:end -->

## FFmpeg/FFmpeg and its codecs

Pin: `FFMPEG_VERSION`. Repo: <https://github.com/FFmpeg/FFmpeg>; patches go to the
`ffmpeg-devel` list or <https://code.ffmpeg.org>.

<!-- generated:patch-register.windows-ffmpeg:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WM34](#ffmpegffmpeg-and-its-codecs) | FFmpeg/FFmpeg | `configure`: the MSYS `die` becomes a notice | `windows/scripts/patches/ffmpeg/001-allow-msys-builds.patch` | workaround | configure refuses an MSYS build | wont-file | n/a: local choice | keep local: upstream means it |
| [WM35](#wm35) | FFmpeg/FFmpeg | `compat/windows/makedef` replaced | `windows/scripts/patches/ffmpeg/makedef`, `windows/scripts/build/Build-FfmpegFromSource.ps1::patches\ffmpeg\makedef` | required | a DLL exports nothing, links fail later | fixed-upstream; [https://code.ffmpeg.org/FFmpeg/FFmpeg/pulls/23591](https://code.ffmpeg.org/FFmpeg/FFmpeg/pulls/23591) merged | FFMPEG_VERSION n9.1, pinned: test without it | drop ours after a test build |
| [WM36](#wm36) | FFmpeg/FFmpeg | `-showIncludes`, `-options:strict` stripped from makefiles | `windows/scripts/build/Build-FfmpegFromSource.ps1::Remove-MakefileShowIncludes` | workaround | sccache objects land in an NTFS stream | wont-file | n/a: local choice | keep local |
| [WM37](#wm37) | FFmpeg/FFmpeg | `EXTRALIBS-lib*` import libs forced | `windows/scripts/build/Build-FfmpegFromSource.ps1::Update-FfmpegGeneratedMakefiles` | workaround | unproven: inter-library links | not-filed | n/a: no upstream defect shown | capture the link error without it |
| [WM38](#ffmpegffmpeg-and-its-codecs) | FFmpeg/FFmpeg | `VERSION` and `lib*.version` written by hand | `windows/scripts/build/Build-FfmpegFromSource.ps1::Set-FfmpegVersionFiles` | workaround | Git Bash's awk writes them empty | wont-file | n/a: local choice | keep local |
| [WM39](#ffmpegffmpeg-and-its-codecs) | FFmpeg/FFmpeg | MSYS `.pc` prefixes rewritten; import libs regenerated | `windows/scripts/build/Build-FfmpegFromSource.ps1::Set-FfmpegPackageConfigPaths`, `windows/scripts/build/Build-FfmpegFromSource.ps1::Install-FfmpegImportLibs` | workaround | consumers read MSYS paths | wont-file | n/a: local choice | keep local |
| [WM40](#ffmpegffmpeg-and-its-codecs) | FFmpeg/nv-codec-headers | cloned by tag, no hash | `windows/scripts/build/Build-FfmpegFromSource.ps1::nv-codec-headers clone` | policy | nothing breaks; the fetch is unhashed | wont-file | n/a: local choice | pin the commit |
| [WM41](#ffmpegffmpeg-and-its-codecs) | gstreamer/meson-ports/x264 | x264 built from GStreamer's meson fork | `windows/scripts/build/Build-FfmpegCodecs.ps1::X264_MESON_COMMIT` | policy | nothing breaks; one x264 for both | wont-file | n/a: local choice | keep local |
| [WM42](#ffmpegffmpeg-and-its-codecs) | FFmpeg/FFmpeg | codecs on the static CRT; `.a` renamed `.lib` | `windows/scripts/build/Build-FfmpegCodecs.ps1::Copy-CodecStaticLib` | policy | FFmpeg's msvc link cannot find `lib*.a` | wont-file | n/a: local choice | keep local |
| [WM43](#wm43) | multicoreware/x265_git | `CL=/w` silences x265's `-Wall` | `windows/scripts/build/Build-FfmpegCodecs.ps1::$env:CL = '/w'` | optimisation | nothing breaks; tens of thousands of warnings | wont-file | n/a: local choice | keep local |
| [WM44](#wm44) | multicoreware/x265_git | `x265.pc` gains `-ladvapi32` | `windows/scripts/build/Build-FfmpegCodecs.ps1::Add-CodecPcSystemLib -Pc (Join-Path $libDir 'pkgconfig\x265.pc') -Name 'advapi32'` | workaround | FFmpeg's link test misses `RegOpenKeyExA` | wont-file | n/a: local choice | keep local |
| [WM45](#wm45) | intel/libvpl | `CMP0091=NEW`; `.pc` prefix and system libs | `windows/scripts/build/Build-FfmpegCodecs.ps1::CMAKE_POLICY_DEFAULT_CMP0091=NEW`, `windows/scripts/build/Build-FfmpegCodecs.ps1::Set-CodecPcPrefix` | workaround | libvpl's `/MT` option never applies | filed; [intel/libvpl#201](https://github.com/intel/libvpl/issues/201) draft; covers the policy, not the `.pc` edits | n/a: no upstream fix yet | mark it ready |

<!-- generated:patch-register.windows-ffmpeg:end -->

## Evidence

What the check against upstream's current code found, per record.

- <a id="wm3"></a>WM3, mediafoundation: gstwinrt builds only with `msvc`, but mediafoundation detects `winapi_app` without that condition. The one-line draft applies unchanged on `main`; no MR covers it. [`meson.build:106`](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/blob/e5a4de677023/subprojects/gst-plugins-bad/sys/mediafoundation/meson.build#L106)
- <a id="wm4"></a>WM4, gst-plugins-base SSE: `have_sse` and `have_sse2` still rest on `cc.has_argument` alone, while `have_sse41` checks `cpu_family`. The draft is small, with no competition. [`meson.build:444`](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/blob/e5a4de677023/subprojects/gst-plugins-base/meson.build#L444)
- <a id="wm10"></a>WM10, ext/tflite: the plugin probes only `tensorflow/lite/c/c_api.h`, but LiteRT ships `tflite/c/c_api.h`. Send a second probe path in one MR with Linux entry 52. [`meson.build:54`](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/blob/e5a4de677023/ext/tflite/meson.build#L54)
- <a id="wm17"></a>WM17, the cairo crash: no LLVM issue covers the clang-cl crash in cairo's win32 backend, seen only with LLVM 22; we now pin 23.1.7. Re-test, then reduce with creduce. [`windows-media-failures.md`](windows-media-failures.md), [`Build-GstreamerFromSource.ps1`](../windows/scripts/build/Build-GstreamerFromSource.ps1)
- <a id="wm20"></a>WM20, libvpx port SIMD flags: the port still sets empty SSE flags for `msvs`, clang-cl included. A one-condition fix; the port takes outside MRs and none matches. [libvpx `meson.build:1720`](https://gitlab.freedesktop.org/gstreamer/meson-ports/libvpx/-/blob/95e7e1f9/meson.build#L1720)
- <a id="wm22"></a>WM22, libvpx port `shared`: the refusal outside ELF and Darwin is deliberate, we build static, and meson 1.16 fixes the `cpp_std` part. [libvpx `meson.build:1574`](https://gitlab.freedesktop.org/gstreamer/meson-ports/libvpx/-/blob/95e7e1f9/meson.build#L1574-L1580)
- <a id="wm24"></a>WM24, webrtc-audio-processing: `matched_filter_avx2.cc` still tests only `_MSC_VER`, which clang-cl sets, and takes the MSVC-only `.m256_f32` syntax. Upstream takes small build fixes. [`matched_filter_avx2.cc:16`](https://gitlab.freedesktop.org/pulseaudio/webrtc-audio-processing/-/blob/d0569cf/webrtc/modules/audio_processing/aec3/matched_filter_avx2.cc#L16-L24)
- <a id="wm25"></a>WM25, graphene `-Werror=undef`: `graphene-macros.h` still uses a bare `#if __GNUC__`. Another author's [graphene#251](https://github.com/ebassi/graphene/pull/251) carries the guard, but the project rarely merges. [`graphene-macros.h:84`](https://github.com/ebassi/graphene/blob/98173e5/include/graphene-macros.h#L84), [`meson.build:120`](https://github.com/ebassi/graphene/blob/98173e5/meson.build#L120)
- <a id="wm26"></a>WM26, graphene SSE: meson's SSE test already stops on `_MSC_VER` without `_M_X64`, so aarch64 should get no SSE at HEAD. The configure log must show why `sse2=false` is still needed. [`meson.build:286`](https://github.com/ebassi/graphene/blob/98173e5/meson.build#L286)
- <a id="wm28"></a>WM28, `rtpvp8depay2`: the `assert!` on a new frame without a marker is a panic the network can trigger, and a fix is likely welcome. Do not send the keyframe part as a default change. [`imp.rs:43`](https://gitlab.freedesktop.org/gstreamer/gst-plugins-rs/-/blob/b294363/net/rtp/src/vp8/depay/imp.rs#L43)
- <a id="wm29"></a>WM29, `RtpBaseDepay2`: it swallows a failed downstream push and returns Ok, while `RtpBasePay2` returns Err. A clear general bug; a small patch with a test. [`basedepay/imp.rs:788`](https://gitlab.freedesktop.org/gstreamer/gst-plugins-rs/-/blob/b294363/net/rtp/src/basedepay/imp.rs#L788), [`basepay/imp.rs:901`](https://gitlab.freedesktop.org/gstreamer/gst-plugins-rs/-/blob/b294363/net/rtp/src/basepay/imp.rs#L901)
- <a id="wm30"></a>WM30, the signaller: MR !3174 fixes the same race between `end_session` and `stop` with `block_on`. Offer our `try_send` approach and test there; issue #851 shows the same effect. [gst-plugins-rs!3174](https://gitlab.freedesktop.org/gstreamer/gst-plugins-rs/-/merge_requests/3174)
- <a id="wm35"></a>WM35, `makedef`: upstream's `makedef` takes response files since PR #23591, and our pin n9.1 has it. Test a build without our replacement before dropping it. [FFmpeg#23591](https://code.ffmpeg.org/FFmpeg/FFmpeg/pulls/23591)
- <a id="wm36"></a>WM36, the msvc preset: clang-cl is detected as msvc and understands `-showIncludes`. Only `-options:strict` with sccache hurts, which is too setup-specific for a toolchain request. [`configure:5405`](https://github.com/FFmpeg/FFmpeg/blob/351935ff3dc0/configure#L5405)
- <a id="wm37"></a>WM37, `EXTRALIBS`: upstream links dependencies through `FFLIBS` with `LD_LIB=%.lib`, and MSVC shared builds run in FATE. Without the real clang-cl link error no upstream defect is shown. [`common.mak:214`](https://github.com/FFmpeg/FFmpeg/blob/351935ff3dc0/ffbuild/common.mak#L214)
- <a id="wm43"></a>WM43, x265: x265 4.2, our pin, declares `cmake_minimum_required(VERSION 2.8.8...3.10)`, which CMake 4 accepts, so the policy minimum went; `Assert-X265CmakeCompatible` guards it. [x265 4.2 `CMakeLists.txt:14`](https://bitbucket.org/multicoreware/x265_git/src/4.2/source/CMakeLists.txt#lines-14)
- <a id="wm44"></a>WM44, `x265.pc`: x265 drops `-ladvapi32` from `Libs.private` on purpose, although the thread pool calls `RegOpenKeyExA` since 4.2. Similar pkg-config PRs wait unreviewed, so our one-liner is cheaper. [`CMakeLists.txt:1207`](https://bitbucket.org/multicoreware/x265_git/src/b81f650/source/CMakeLists.txt#lines-1207), [`threadpool.cpp:940`](https://bitbucket.org/multicoreware/x265_git/src/b81f650/source/common/threadpool.cpp#lines-940), [x265_git#37](https://bitbucket.org/multicoreware/x265_git/pull-requests/37)
- <a id="wm45"></a>WM45, libvpl: `cmake_policy(SET CMP0091 NEW)` sits in `if(MSVC)` before `project()`, where `MSVC` is still empty, so it never applies. The draft [libvpl#201](https://github.com/intel/libvpl/pull/201) fixes it. [`CMakeLists.txt:7`](https://github.com/intel/libvpl/blob/ec718e8ede85/CMakeLists.txt#L7)
