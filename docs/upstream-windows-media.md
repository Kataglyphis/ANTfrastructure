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
| gst-libav: `V308`, `V408`, `V410` exclusions | G:979-990 | codec IDs FFmpeg removed | fixed upstream | see [upstreamable-patches.md entry 12](upstreamable-patches.md#12-gst-libav-codec-ids-removed-from-ffmpeg-8--already-fixed-upstream) |
| ext/opencv: OpenCV 5 headers, `ftello` renames | G:194-213, 640-659 | OpenCV 5 moved symbols | fixed upstream for the headers | see [upstreamable-patches.md entry 10](upstreamable-patches.md#10-gstreamer-opencv-5-moved-symbols-into-new-headers--already-fixed-upstream); the `_ftelli64` part stays local |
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
| [x265](https://bitbucket.org/multicoreware/x265_git) | `CMAKE_POLICY_VERSION_MINIMUM=3.5`, `CL=/w` | C:181-189 | not filed | file issue: the CMake 4 minimum |
| x265 | `x265.pc` gains `-ladvapi32` | C:191 | not filed | file issue: `threadpool.cpp` calls `RegOpenKeyExA` |
| [intel/libvpl](https://github.com/intel/libvpl) | `CMP0091=NEW`; `.pc` prefix and system libs | C:196-204 | not filed | file issue: `cmake_policy` runs before `project()` |
