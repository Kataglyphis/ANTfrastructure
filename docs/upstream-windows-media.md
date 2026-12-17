<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Windows upstream inventory: GStreamer, gst-plugins-rs, meson and FFmpeg

The media stack's local edits on Windows: GStreamer and its meson subprojects, gst-plugins-rs,
meson itself, FFmpeg and its codecs. Before sending one, read the checklist on
[upstream-windows-patches.md](upstream-windows-patches.md).
`G` is
`windows/scripts/build/Build-GstreamerFromSource.ps1`, `F` is `.../Build-FfmpegFromSource.ps1`,
`C` is `.../Build-FfmpegCodecs.ps1` and `P/` is `windows/scripts/patches/`.

## gstreamer/gstreamer

Pin: `GSTREAMER_VERSION`. Repo: <https://gitlab.freedesktop.org/gstreamer/gstreamer>; merge
requests go there, not to the GitHub mirror. Rows were checked against `main`.

| Change | Local file | What it fixes | Status | Next step |
| --- | --- | --- | --- | --- |
| onnxinference: model path converted to UTF-16 | `P/gstreamer/003-onnxinference-wide-model-path.patch`, G:667 (fatal) | `ORTCHAR_T` is `wchar_t` on Windows, so every session failed | fixed upstream: `main` rewrote the element on a base class that converts the path; no release yet | drop after the bump past the pin |
| dtls: an empty BIO read signals retry | G:114-118, 615-626 (`Invoke-GstDtlsPatch`) | OpenSSL 4 broke every DTLS handshake | fixed upstream: commit `17d22abe89` on `main`; no release yet | drop after the bump |
| mediafoundation: `winapi_app` only with `msvc` | G:601-612 | clang-cl demands a GstWinRt that is never built | draft ready (`windows/upstream/gstreamer-mediafoundation-msvc-gate`) | file the draft MR |
| base: `have_sse`, `have_sse2` gated on `cpu_family` | G:712-733, arm64 only | x86 resampler code compiled for aarch64 | draft ready (`gstreamer-base-sse-cpu-family`) | file the draft MR |
| vulkan: library dir from `host_machine` | G:734-751, arm64 only | the Windows SDK lib dir came from `build_machine` | fixed upstream: `main` now uses meson's own `vulkan` dependency | drop after the bump; the draft is superseded |
| gst-libav: `V308`, `V408`, `V410` exclusions | G:979-990 | codec IDs FFmpeg removed | fixed upstream | see [upstreamable-patches.md entry 12](upstream-patches-gstreamer.md#12-gst-libav-codec-ids-removed-from-ffmpeg-8-fixed-upstream) |
| ext/opencv: OpenCV 5 headers, `ftello` renames | G:194-213, 640-659 | OpenCV 5 moved symbols | fixed upstream for the headers | see [upstreamable-patches.md entry 10](upstream-patches-gstreamer.md#10-gstreamer-opencv-5-moved-symbols-into-new-headers-fixed-upstream); the `_ftelli64` part stays local |
| ext/opencv `meson.build`: drop `-lopencv_tracking` | G:651-658 | the chain's `opencv4.pc` already names the versioned lib | local | keep local |
| ext/tflite: `include\tflite` copied to `tensorflow\lite` | G:1556-1572 | the plugin probes the pre-rename LiteRT path | not filed | file issue: probe the new path |
| GES `_commit` renamed | `P/gstreamer/001-ges-commit-rename.patch`, G:1024 | CRT `_commit` under `-FIio.h` | local, dormant at the pin | keep local |
| tree-wide `cpp_std=c++11` to `c++17` | G:628-638 | VS 18's STL needs C++14 or newer | local | keep local; upstream needs per-plugin judgement |
| `-FIio.h`, POSIX-to-CRT defines, a stub `unistd.h` | G:470-490, 803, 831 | flex and bison output call POSIX names | local | keep local (toolchain) |
| `-Wno-incompatible-pointer-types` and two siblings | G:831-832 | clang errors MSVC lets through | local | keep local; this flag hid the onnxinference bug, so review it at each bump |
| `-fcommon` | G:831 | libffi's type exports | local | keep local ([why](windows-build-matrix.md#libffis-type-exports)) |
| extra GUID import libs, compiler-rt builtins | G:585-597 | lld-link does not pull the libs `link.exe` does | local | keep local |
| `wasapi`, `svtjpegxs`, `nvcodec`, `cairo`, `pango`, `rsvg`, `ttml` disabled | G:836-850 | each fails under clang-cl; cairo crashes clang | local | file an LLVM issue for the cairo crash once reduced |
| wraps pre-extracted from archives, FFmpeg wrap disabled | G:454-463, 1530-1539; `modules/WindowsMeson.Common.psm1:209-271` | git clone fails in Windows containers; gst-libav uses the chain FFmpeg | local | keep local |
| TLS verification off for wrap fetches | G:328-330 | a fetch workaround | local | keep local; tracked in the backlog as a security gap |

## Meson subprojects and ports

| Upstream | Change | Local file | Status | Next step |
| --- | --- | --- | --- | --- |
| [gstreamer/meson-ports/libvpx](https://gitlab.freedesktop.org/gstreamer/meson-ports/libvpx), `LIBVPX_MESON_COMMIT` | clang-cl takes the per-file `-mssse3`-style flags | `P/gstreamer/002-libvpx-clangcl-simd-flags.patch` via `diff_files` | not filed | draft MR to the port |
| libvpx port | `vpx.wrap` rewritten to a hash-pinned `wrap-file` | G:400-425 | local | keep local |
| libvpx port | `default_library=static`, `cpp_std=c++17` | G:858-864 | local | file issue: the port refuses `shared` on Windows |
| [meson-ports/libffi](https://gitlab.freedesktop.org/gstreamer/meson-ports/libffi), `LIBFFI_MESON_VERSION` | the port tarball replaces the bundled wrap | G:434-443 | local | keep local; it has no sha256, which the pin rule asks for |
| [webrtc-audio-processing](https://gitlab.freedesktop.org/pulseaudio/webrtc-audio-processing) | `.m256_f32[` style union access becomes a subscript | G:960-975 | not filed | file issue with the rewrite: MSVC-only syntax |
| [ebassi/graphene](https://github.com/ebassi/graphene) | `-Werror=undef` stripped | G:992-1001 | not filed; `master` still appends it after the caller's flags | file issue |
| graphene | `graphene:sse2=false` | G:838 | not filed | file issue with the graphene one above: SSE4.1 intrinsics without a target guard |
| [xiph/opus](https://gitlab.xiph.org/xiph/opus) | `opus:intrinsics=disabled` | G:848 | local | keep local; aarch64 RTCD needs MSVC's `__emit` |

## gstreamer/gst-plugins-rs

Pin: tag `gstreamer-<GSTREAMER_VERSION>`. Repo: <https://gitlab.freedesktop.org/gstreamer/gst-plugins-rs>.
`Invoke-GstRustPatchFolder` applies every patch of `P/gst-plugins-rs/` in name order, and a miss is fatal.

| Change | Local file | Status | Next step |
| --- | --- | --- | --- |
| `rtpvp8depay2` waits for and requests the first keyframe | `001-vp8depay-keyframe-first.patch` | not filed; `main` has the same `wait-for-keyframe` default | keep until the loss path is tested, then draft MR |
| `RtpBaseDepay2` returns a failed downstream push | `002-basedepay-return-push-error.patch` | not filed; `main` still logs and returns `Ok` | draft MR once a `:winamd64` smoke passes with it |
| the signaller queues a message before `stop()` | `003-signaller-queue-before-stop.patch` | not filed; `main` still sends from a spawned task | draft MR together with 002 |
| locked GitLab git sources redirected to the GitHub mirror | `modules/WindowsGstPlugins.Common.psm1:352-375` | local | keep local |

## mesonbuild/meson

Pin: `PY_MESON_VERSION`. Repo: <https://github.com/mesonbuild/meson>. `Invoke-MesonBuildSubprojectPatch`
in `modules/WindowsMeson.Common.psm1:20-60` rewrites the installed `interpreter.py`.

| Change | Status | Next step |
| --- | --- | --- |
| a failed build-machine subproject is recorded under its own machine | fixed upstream: `master` and 1.13.0rc3 pass `for_machine` | drop with the bump to 1.13.0. The function throws on the new layout, so the bump must remove it |
| `configure_file` output of a build-only subproject gets its project prefix | fixed upstream: `master` and 1.13.0rc3 join `current_build_dir()` | drop with the same bump |
| `summary()` in a build-machine subproject | not patched; draft in `out/` | re-test on 1.13.0, then file the issue |

## FFmpeg/FFmpeg and its codecs

Pin: `FFMPEG_VERSION`. Repo: <https://github.com/FFmpeg/FFmpeg>; patches go to the
`ffmpeg-devel` list or <https://code.ffmpeg.org>.

| Upstream | Change | Local file | Status | Next step |
| --- | --- | --- | --- | --- |
| FFmpeg | `configure`: the MSYS `die` becomes a notice | `P/ffmpeg/001-allow-msys-builds.patch` | local | keep local: upstream means the `die` |
| FFmpeg | `compat/windows/makedef` replaced | `P/ffmpeg/makedef`, F:656-660 | not filed | file issue: one `lib.exe` call overruns the command-line limit |
| FFmpeg | `-showIncludes`, `-options:strict` and the `.d` include stripped from the makefiles | F:89-105, 626-632 | not filed | file issue: the msvc preset assumes `cl.exe`; ask for a clang-cl toolchain |
| FFmpeg | `EXTRALIBS-lib*` inter-library import libs forced | F:634-653 | not filed | file issue with the clang-cl one above |
| FFmpeg | `VERSION` and `lib*.version` written by hand | F:303-334 | local | keep local (tarball and Git Bash awk) |
| FFmpeg | MSYS prefixes in `.pc` files rewritten; missing import libs regenerated | F:740-822 | local | keep local |
| [nv-codec-headers](https://git.videolan.org/?p=ffmpeg/nv-codec-headers.git) | cloned by tag, no hash | F:373-385 | local | keep local; pin the commit, as the pin rule asks |
| [meson-ports/x264](https://gitlab.freedesktop.org/gstreamer/meson-ports/x264), `X264_MESON_COMMIT` | built from GStreamer's meson fork | C:162-166 | local | keep local |
| dav1d, x264 | static CRT; `.a` renamed to `.lib` | C:100-170 | local | keep local |
| [x265](https://bitbucket.org/multicoreware/x265_git) | `CMAKE_POLICY_VERSION_MINIMUM=3.5`, `CL=/w` | C:181-189 | policy minimum removed in #922; `CL=/w` stays | file issue: the CMake 4 minimum |
| x265 | `x265.pc` gains `-ladvapi32` | C:191 | not filed | file issue: `threadpool.cpp` calls `RegOpenKeyExA` |
| [intel/libvpl](https://github.com/intel/libvpl) | `CMP0091=NEW`; `.pc` prefix and system libs | C:196-204 | not filed | file issue: `cmake_policy` runs before `project()` |

## Verification

The verification pass checked each row below against upstream's current code. [The verdicts](upstreamable-patches.md#verification-verdicts) are defined on the Linux page.

| Row | Verdict | Why | Evidence |
| --- | --- | --- | --- |
| [GStreamer (mediafoundation)](#gstreamergstreamer): Detect winapi_app only with msvc | send | gstwinrt builds only with `msvc`, but mediafoundation detects `winapi_app` without that condition. The one-line draft applies unchanged on `main`; no MR covers it. | [`meson.build:106`](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/blob/e5a4de677023/subprojects/gst-plugins-bad/sys/mediafoundation/meson.build#L106) |
| [GStreamer (gst-plugins-base)](#gstreamergstreamer): Gate have_sse and have_sse2 on cpu_family | send | `have_sse` and `have_sse2` still rest on `cc.has_argument` alone, while `have_sse41` checks `cpu_family`. The draft is small and consistent, with no competition. | [`meson.build:444`](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/blob/e5a4de677023/subprojects/gst-plugins-base/meson.build#L444) |
| [GStreamer (ext/tflite)](#gstreamergstreamer): tflite plugin probes the pre-rename tensorflow/lite path | send | The tflite plugin probes only `tensorflow/lite/c/c_api.h`, but LiteRT ships `tflite/c/c_api.h`. A second probe path; send it in one MR with Linux entry 52. | [`meson.build:54`](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/blob/e5a4de677023/ext/tflite/meson.build#L54) |
| [LLVM (clang crash on cairo)](#gstreamergstreamer): Plugins disabled under clang-cl; cairo crashes clang | unclear | No LLVM issue for the clang-cl crash in cairo's win32 backend, seen only with LLVM 22; we now pin 23.1.7. Re-test, then reduce with creduce. | [`windows-media-failures.md:44`](../docs/windows-media-failures.md), [`Build-GstreamerFromSource.ps1:841`](../windows/scripts/build/Build-GstreamerFromSource.ps1) |
| [libvpx meson port](#meson-subprojects-and-ports): clang-cl takes per-file -mssse3-style SIMD flags | send | The port still sets empty SSE flags for `msvs`, clang-cl included. A one-condition fix; the port takes outside MRs and none matches. | [libvpx `meson.build:1720`](https://gitlab.freedesktop.org/gstreamer/meson-ports/libvpx/-/blob/95e7e1f9/meson.build#L1720) |
| [libvpx meson port](#meson-subprojects-and-ports): Port refuses default_library=shared on Windows | skip | The shared-library refusal outside ELF and Darwin is a deliberate limit, we build static, and meson-1.16 fixes the `cpp_std` part. Goes with the bump. | [libvpx `meson.build:1574`](https://gitlab.freedesktop.org/gstreamer/meson-ports/libvpx/-/blob/95e7e1f9/meson.build#L1574-L1580) |
| [webrtc-audio-processing](#meson-subprojects-and-ports): MSVC-only `.m256_f32` member access becomes a subscript | send | `matched_filter_avx2.cc` still tests only `_MSC_VER`, which clang-cl sets, and takes the MSVC-only `.m256_f32` syntax. Add `&& !defined(__clang__)`; upstream takes small build fixes. | [webrtc-audio-processing `matched_filter_avx2.cc:16`](https://gitlab.freedesktop.org/pulseaudio/webrtc-audio-processing/-/blob/d0569cf/webrtc/modules/audio_processing/aec3/matched_filter_avx2.cc#L16-L24) |
| [graphene](#meson-subprojects-and-ports): -Werror=undef appended after the caller's flags | send | `graphene-macros.h` still uses a bare `#if __GNUC__`, which breaks under `-Werror=undef` without GCC. A `defined()` guard is trivial, but the project rarely merges. | [`graphene-macros.h:84`](https://github.com/ebassi/graphene/blob/98173e5/include/graphene-macros.h#L84), [`meson.build:120`](https://github.com/ebassi/graphene/blob/98173e5/meson.build#L120) |
| [graphene](#meson-subprojects-and-ports): SSE4.1 intrinsics without a target guard | unclear | meson's SSE test already stops on `_MSC_VER` without `_M_X64`, so aarch64 should get no SSE at HEAD. The configure log must show why `sse2=false` is still needed. | [`meson.build:286`](https://github.com/ebassi/graphene/blob/98173e5/meson.build#L286) |
| [gst-plugins-rs (rtpvp8depay2)](#gstreamergst-plugins-rs): Wait for and request the first keyframe | send | The `assert!(state.pending_frame.is_empty())` on a new frame without a marker is a panic the network can trigger, and likely welcome. Do not send the keyframe part as a default change. | [`imp.rs:43`](https://gitlab.freedesktop.org/gstreamer/gst-plugins-rs/-/blob/b294363/net/rtp/src/vp8/depay/imp.rs#L43) |
| [gst-plugins-rs (RtpBaseDepay2)](#gstreamergst-plugins-rs): Return a failed downstream push instead of Ok | send | `RtpBaseDepay2` swallows a failed downstream push and returns Ok, while `RtpBasePay2` returns Err in the same case. A clear general bug; a small patch with a test. | [`basedepay/imp.rs:788`](https://gitlab.freedesktop.org/gstreamer/gst-plugins-rs/-/blob/b294363/net/rtp/src/basedepay/imp.rs#L788), [`basepay/imp.rs:901`](https://gitlab.freedesktop.org/gstreamer/gst-plugins-rs/-/blob/b294363/net/rtp/src/basepay/imp.rs#L901) |
| [gst-plugins-rs (webrtc signaller)](#gstreamergst-plugins-rs): Queue a message before stop() | filed | MR !3174 fixes the same race between `end_session` and `stop` with `block_on`. Offer our `try_send` approach and test there; issue #851 shows the same effect. | [gst-plugins-rs!3174](https://gitlab.freedesktop.org/gstreamer/gst-plugins-rs/-/merge_requests/3174) |
| [meson](#mesonbuildmeson): summary() in a build-machine subproject | fixed | meson `master` stores `summary()` per project and machine, and PR #16297 names the subproject failure. In 1.13.0, not in 1.12.1. | [meson#16297](https://github.com/mesonbuild/meson/pull/16297), [`interpreter.py:1473`](https://github.com/mesonbuild/meson/blob/acab4a4/mesonbuild/interpreter/interpreter.py#L1473), [`build.py:484`](https://github.com/mesonbuild/meson/blob/acab4a4/mesonbuild/build.py#L484) |
| [FFmpeg](#ffmpegffmpeg-and-its-codecs): compat/windows/makedef overruns the command-line limit | fixed | `makedef` takes response files since PR #23591, backported to 9.0, and our pin n9.1 has it. Test at the bump whether our replacement can go. | [FFmpeg#23591](https://code.ffmpeg.org/FFmpeg/FFmpeg/pulls/23591) |
| [FFmpeg](#ffmpegffmpeg-and-its-codecs): msvc preset assumes cl.exe; ask for a clang-cl toolchain | skip | clang-cl is detected as msvc and understands `-showIncludes`; only `-options:strict` with sccache hurts, too setup-specific for a toolchain request. | [`configure:5405`](https://github.com/FFmpeg/FFmpeg/blob/351935ff3dc0/configure#L5405) |
| [FFmpeg](#ffmpegffmpeg-and-its-codecs): Inter-library EXTRALIBS import libs forced under clang-cl | unclear | Upstream links dependencies through `FFLIBS` with `LD_LIB=%.lib`, and MSVC shared builds run in FATE. Without the real clang-cl link error no upstream defect is shown. | [`common.mak:214`](https://github.com/FFmpeg/FFmpeg/blob/351935ff3dc0/ffbuild/common.mak#L214) |
| [x265](#ffmpegffmpeg-and-its-codecs): CMake 4 policy minimum | fixed | x265 4.2, our pin, already has `cmake_minimum_required(VERSION 2.8.8...3.10)`, which CMake 4 accepts. `-DCMAKE_POLICY_VERSION_MINIMUM=3.5` can go now. | [x265 4.2 `CMakeLists.txt:14`](https://bitbucket.org/multicoreware/x265_git/src/4.2/source/CMakeLists.txt#lines-14) |
| [x265](#ffmpegffmpeg-and-its-codecs): x265.pc lacks -ladvapi32 (threadpool calls RegOpenKeyExA) | skip | x265 removes `-ladvapi32` from `Libs.private` on purpose, although the thread pool calls `RegOpenKeyExA` since 4.2. Similar pkg-config PRs wait unreviewed, so our one-liner is cheaper. | [`CMakeLists.txt:1207`](https://bitbucket.org/multicoreware/x265_git/src/b81f650/source/CMakeLists.txt#lines-1207), [`threadpool.cpp:940`](https://bitbucket.org/multicoreware/x265_git/src/b81f650/source/common/threadpool.cpp#lines-940), [x265_git#37](https://bitbucket.org/multicoreware/x265_git/pull-requests/37) |
| [libvpl](#ffmpegffmpeg-and-its-codecs): cmake_policy CMP0091 runs before project() | send | `cmake_policy(SET CMP0091 NEW)` sits in `if(MSVC)` before `project()`, where `MSVC` is still empty, so it never applies. Move one line; nothing is filed. | [`CMakeLists.txt:7`](https://github.com/intel/libvpl/blob/ec718e8ede85/CMakeLists.txt#L7) |
