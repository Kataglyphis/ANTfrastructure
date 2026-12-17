<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Windows failures: media, GStreamer and WebRTC

Part of [Failure modes](failure-modes.md): the media, GStreamer and WebRTC notes.

## libvpl: `undefined symbol __declspec(dllimport) fread` at the FFmpeg configure step

**Symptom.** FFmpeg configure reports `ERROR: libvpl >= 2.6 not found`. Probing libvpl, `lld-link` then reports `undefined symbol __declspec(dllimport) fread`, and similar CRT symbols.

**Cause.** libvpl calls `cmake_policy(SET CMP0091 NEW)` before `project()`, while `MSVC` is still unset. `USE_MSVC_STATIC_RUNTIME=ON` is therefore ignored, and libvpl's objects link against the DLL CRT.

**Fix.** `windows/scripts/build/Build-FfmpegCodecs.ps1` also passes `-DCMAKE_POLICY_DEFAULT_CMP0091=NEW`. `SourceBuild.FfmpegLibvpl.Tests.ps1` checks that the flag is passed.

## FFmpeg `make install` fails with `unexpected EOF while looking for matching '"'`

**Symptom.** `make: *** [ffbuild/library.mak:154: install-libavutil-headers] Error 2`, with the shell reporting an unterminated quote. The build continues until the `.pc` gate reports that `libavutil.pc` is missing.

**Cause.** The quiet-mode install recipe prints one line per header with `printf`. For libavutil's 103 headers that line is about 11,900 characters, longer than the shell accepted here. The exact limit is not measured. The step was also `-Optional`, which turned the failure into a warning.

**Fix.** `make install V=1` keeps the plain `INSTALL_FILES` line (about 2,300 characters). The step is no longer `-Optional`, and on failure the driver runs `make -n install V=1` to show the recipe the shell could not parse. Test: `windows/scripts/tests/SourceBuild.FfmpegInstall.Tests.ps1` (mutation-checked).

## Highway under clang 22+ and 23: `requires target feature 'avx512f'`

**Symptom.** The `media-litert-built` stage stops compiling `support/preprocessor/pixel_convert.cc`: `ERROR: C:/llm/support/preprocessor/BUILD:410:11: Compiling support/preprocessor/pixel_convert.cc failed: (Exit 1): clang-cl.exe failed`. The compiler output holds `external/highway\hwy/ops/x86_512-inl.h(283,24): error: always_inline function '_mm512_set1_ps' requires target feature 'avx512f'`, then 15 more `avx512f` errors and `avx512bw` errors on other intrinsics. Bazel ends with `bazel build failed (1)`. The same errors came first with Highway 1.3.0 and again after the move to 1.4.0, with clang 23.1.7 in the toolchain.

**Cause.** LiteRT-LM v0.20.1 pins Highway 1.3.0 in its WORKSPACE. Highway 1.3.0 still assumes clang's `evex512` feature, which clang 22 removed, so its AVX-512 inline functions cannot be inlined into code built without `avx512f` (google/highway#2705). Highway 1.4.0 is the pin now, and clang 23.1.7 still rejects its AVX-512 intrinsics in the `pixel_convert.cc` build. I found no later upstream change for it. On the host, clang-cl 22.1.3 compiled a one-file probe on 1.4.0 (exit 0), but that probe does not include `pixel_convert.cc`, so it does not prove the container build.

**Fix.** `Get-LitertLmBazelArg` in `windows/scripts/build/Build-LitertLmBazel.ps1` disables Highway's AVX-512 targets, so Highway builds only its AVX2 path in LiteRT. The owner chose this; the exact set and the exception are in [the build invariants](windows-build-invariants.md#highways-avx-512-targets-the-one-disabled-set). `Set-LitertLmHighwayPin` (step 3/6) still rewrites LiteRT-LM's highway `http_archive` to Highway 1.4.0. The version and sha256 come from `versions.env` (`LITERT_LM_HIGHWAY_VERSION`, `LITERT_LM_HIGHWAY_SHA256`). It refuses a version that is not a release, a digest that is not 64 hex characters, and a WORKSPACE without exactly one highway block. Still rejected: a per-file `/clang:-mavx512f`, which lets the whole translation unit use AVX-512. Tests: `windows/scripts/tests/Build.LitertLmWorkspace.Tests.ps1` (the pin) and `windows/scripts/tests/Rocm.LitertLm.Tests.ps1` (the copt, mutation-checked). The tests do not compile Highway; the LiteRT-LM build does. Not measured: the speed of the AVX2 path in LiteRT.

## `ERROR: Subproject wayland is buildable: NO` in the GStreamer meson setup

- **Symptom.** The meson setup log of `Build-GstreamerFromSource.ps1` prints `wayland-protocols| ERROR: Subproject wayland is buildable: NO`. The build goes on, but the line contains `ERROR:`, which the acceptance check counts.
- **Cause.** `-Dwrap_mode=forcefallback` builds each missing dependency from a subproject. gst-plugins-bad looks up `wayland-protocols` in two places. The `wayland` feature gates the lookup in `gst-libs/gst/wayland`, but the Vulkan block (`gst-libs/gst/vulkan/meson.build`) looks up `wayland-client` and `wayland-protocols` with `required: false` whenever `vulkan-windowing` is `auto`, its default. The feature does not reach that block. The fallback then needs a `wayland` subproject that the GStreamer tree does not ship, so it fails with the ERROR line.
- **Fix.** Three arguments in `Get-GstMesonSetupArgs`: `-Dgst-plugins-bad:wayland=disabled`; `-Dgst-plugins-bad:vulkan-windowing=x11`, the only valid value that is neither `auto` nor `wayland`, so the Vulkan lookup is skipped (Windows still gets its win32 winsys); and `-Dgst-plugins-bad:va=disabled`, because libva's fallback fails on `win32/va_win32.h` and the `va` plugin is not built on Windows.
- **Tests.** `SourceBuild.GstreamerWayland.Tests.ps1` checks all three arguments; removing one fails it. Not covered: whether meson still runs the lookup. The next chain's setup log shows that.

## `Unknown option: "cairo:win32"` in the GStreamer meson setup

- **Symptom.** The meson setup log of `Build-GstreamerFromSource.ps1` prints `cairo| Exception: Unknown option: "cairo:win32".` and the feature summary shows `cairo : NO Unknown option`. The same setup prints `gst-devtools| Exception: Unknown option: "gst-devtools:dots-viewer"`.
- **Cause.** cairo 1.18.4 has no `win32` option. Its win32 backend is always built for a Windows host, so the argument could never switch it off. That backend crashes clang-cl (LLVM 22, `mmintrin.h` `__builtin_shufflevector`). gst-devtools names its option `dots_viewer`, with an underscore.
- **Fix.** Both invalid arguments are gone. cairo stays out by turning off each requester: `gst-plugins-good:cairo`, `gst-plugins-base:pango`, `gst-plugins-bad:analyticsoverlay`, `gst-plugins-bad:rsvg` and `gst-plugins-bad:ttml`, plus the top-level `python` (pygobject asks for pycairo) and `devtools` (GstValidateVideo asks for cairo). None of them shipped in the failed run, so the image should not change; the rebuild's install list confirms it. Dropping only the `win32` argument would not help, since that backend is built anyway.
- **Tests.** `SourceBuild.GstreamerCairoOff.Tests.ps1` checks each disable and fails if either invalid argument returns. The `gstreamer-cairo.*` mutation entries break each one. Not covered: an option name that does not exist in 1.29.2; a wrong name shows as an `Unknown option` line in the next setup log.

## Windows media build crawls; `Building with ninja -j2`

**Symptom.** Windows media build crawls; `Building with ninja -j2` in the stage log (`logs\windows-build-logs\bk-<runid>-Dockerfile.media-builder-media-core-*.log`)

**Cause.** `-j2` is the FLOOR of `Get-BuildJobCount` (`max(2, min(cores, MEMORY_LIMIT_GB/4))`), so the container resolved a near-zero memory budget — BK RUN steps are process-isolated with all host CPUs, so this is memory-bound, not a CPU cap. *(Historical: on the classic lane the same line meant media-core had fallen back to a 2-CPU `docker build` instead of `Invoke-RunCommitStage`; that driver has gone.)*

**Fix.** Check the driver's `preseed: memory-limit-gb=<N> published` line and that the stage carries `SCCACHE_WEBDAV_ENDPOINT` — #51 publishes the budget to the WebDAV rather than as an ARG/ENV (both are cache keys), and a container that cannot read it falls back to CIM host RAM. Worked numbers: [`windows-build-resources.md`](windows-build-resources.md) § Media fan-out and memory budgeting.

## A GitLab download "succeeds" with HTTP 200 but is a few KB

**Symptom.** A download from gitlab.freedesktop.org / code.videolan.org "succeeds" (HTTP 200) but is a few KB and extraction fails — e.g. GStreamer wraps "downloaded but extraction into X failed"

**Cause.** **Anubis anti-scraper**: browser User-Agents without JS get an HTML challenge page as a 200 (the shared `Invoke-DownloadWithRetry` sends a browser UA). Second variant: `.git` left in a GitLab `/-/archive/` URL serves HTML even to curl. Both burned a merge run.

**Fix.** Both halves live in `Invoke-GstWrapProvisioning` (in `WindowsMeson.Common.psm1` — the merge-lane leaf mounted by `Dockerfile.media-merge-builder` only, so editing it costs the GStreamer layer and not the whole media chain): it fetches via `Invoke-WrapDownload` (curl-native UA + gzip/bzip2 magic-byte check) and strips `.git` from GitLab archive URLs in both branches. Diagnosis in 10 s: read the first bytes — `<!doctype html>` = challenge page, not a corrupt archive.

## meson cross: `Summary section 'Build environment' already have key 'host cpu'`, then `Subproject "subprojects/glib" required but not found`

**Symptom.** arm64 GStreamer merge (cross file + native file): `glib-2.86.3/meson.build:2777:0: Exception: Summary section 'Build environment' already have key 'host cpu'` right after glib's build-machine configure reached its summary, then `gstreamer| Subproject subprojects\glib-2.86.3 is buildable: NO (disabling)`, dozens of `Dependency 'libpcre2-8' is required but not found` re-tries, and finally `libnice-0.1.23/meson.build:214:4: Exception: Subproject "subprojects/glib" required but not found` → `gst-libs/gst/webrtc/nice/meson.build:16:14: ERROR: Subproject "subprojects/libnice" required but not found` (arm64 run 25). The host glib configured fine minutes earlier.

**Cause.** Three meson bugs around "build-only" subprojects (checked on 1.12.0 and `master`). Nothing in the monorepo asks for a build-machine glib; meson's gnome module does (`mkenums_simple` → `find_tool` → `dependency('glib-2.0', native: true, required: false)`), so under forcefallback glib's `meson.build` runs a second time for the build machine. (1) `Interpreter.summary` is keyed by NAME and shared across interpreters → the second run throws at its `summary({'host cpu': …})`. (2) `do_subproject`'s failure paths call `disabled_subproject(subp_name, exception=e)` without `for_machine` (default HOST) → the failed build-machine holder **overwrites the healthy host glib holder** — that is the poison: libnice's anonymous `dependency('', fallback: ['glib', 'libglib_dep'])` reaches glib by NAME and inherits the failure (the `gio-2.0` lookup survives through the override table), and every later `native: true` request re-runs the whole failing configure because the BUILD key never got the disabled entry. (3) `configure_file` writes to the unprefixed `self.subdir` while targets/include dirs of a build-only subproject live under `build.<subdir>` → the build machine's `glibconfig.h`/`config.h`/`fficonfig.h` overwrite the host's, and a build-machine compile cannot find them (run 27). Not a toolchain problem — the build-machine sanity checks link x64 via `/vctoolsdir`+`/winsdkdir` and its libffi assembles with the x64 `cl`/`ml64` named in the native file (backlog #128 runs 23–27 for the earlier costumes of this chain).

**Fix.** `Invoke-MesonBuildSubprojectPatch` (in `WindowsMeson.Common.psm1`, the merge-lane leaf above) patches the pip-installed `mesonbuild/interpreter/interpreter.py` before `meson setup`: `for_machine=for_machine` at both `disabled_subproject` failure sites, and the project prefix on `configure_file`'s output path and returned File. Bug (1) is deliberately left alone — a build-machine glib that configures is one that compiles (5772 targets) into more unprefixed paths, and nothing consumes it; with (2) fixed its failure is recorded under BUILD only, with (3) fixed it clobbers nothing, gnome's `find_tool` falls through to the host override as designed, and libnice/webrtc configure against the host glib. Idempotent by marker; THROWS when a site count is off so a newer meson cannot silently skip it and resurface as the libnice error two hours later. Fixture test `SourceBuild.MesonBuildSubprojectPatch.Tests.ps1`; upstream draft `out/upstream-issue-meson-summary-build-subproject.md` (all three). If you see this on a meson newer than 1.12.0, check whether upstream fixed it before re-anchoring the regexes.

## `webrtcbin`'s action signals never reply; `ffi_prep_cif` returns `FFI_BAD_TYPEDEF`

`create-offer`, `get-stats` and `create-data-channel` on `webrtcbin` do nothing,
not even the `closed` error a `webrtcbin` in NULL state must answer with. Signals
without arguments still work. GLib's generic marshaller runs every signal with
arguments through libffi, and `ffi-7.dll` exported its `ffi_type_*` descriptors
as zeros: `ffi_type_sint32 size=0 align=0 type=0`, so `ffi_prep_cif` failed and
`g_cclosure_marshal_generic` returned without calling the handler. The build log
shows the cause as 60 `lld-link: warning: duplicate symbol: ffi_type_*` lines at
`Linking target subprojects/libffi/src/ffi-7.dll`, a warning only because of
`/FORCE:MULTIPLE`. Mechanism and fix:
[`windows-build-matrix.md` § libffi's type exports](windows-build-matrix.md#libffis-type-exports).
`Assert-LibffiTypeExport` now fails the build on it.

## `dtlsconnection ... unexpected eof while reading` at the first DTLS step

Signalling and ICE complete, then both peers fail with `ssl error:
...:error:0A000126:SSL routines::unexpected eof while reading:ssl\record\rec_layer_d1.c:254`
from `gst_dtls_enc_change_state`, and the consumer reports `Connection state
failed`. OpenSSL 4.0 takes the empty read GStreamer 1.29.2's DTLS BIO returns as
end of file:
[`windows-build-matrix.md` § DTLS with OpenSSL 4](windows-build-matrix.md#dtls-with-openssl-4).
If it comes back after a `GSTREAMER_VERSION` bump, check that the build log still
says the patch applied or that upstream carries it.

## VP8 loopback decodes nothing: `rtpvp8depay2` starts without a keyframe

**Symptom.** The smoke gate fails `WebRTC loopback: webrtcsink -> webrtcsrc decodes 60 VP8 frames`, or the `:winamd64` consumer gets no frames in 90 s. `vp8dec` shows no output. A lost packet can log `Waiting for start of picture` from `rtpvp8depay2`, and the stream stays dark after it. With `decodebin3`, `Test-Vp8DepayLoss.ps1` gives `frames=0` at 2 % and 10 % packet loss.

**Cause.** Not yet proven. The depayloader passes inter frames before any keyframe, which the patch fixes at stream start. The loss stall is still open. Ruled out: the `request-keyframe` default. A chain built with it fails the same smoke test. The lab numbers that favoured it (`Test-Vp8DepayLoss.ps1`) did not carry into the chain. Open suspects: the sender (`webrtcsink` with `keyframe-mode=disabled`, `keyframe-max-dist=2000`, CBR at a 150 ms buffer) and the `DISCONT` flag after each reset. Proof: a probe, not yet run.

**Fix.** The gst-plugins-rs patch `windows/scripts/patches/gst-plugins-rs/001-vp8depay-keyframe-first.patch`, applied by `Build-GstreamerFromSource.ps1` (Phase 8b) before cargo, makes the stream-start change. Before the stream's first keyframe, the depayloader drops inter frames and requests one upstream; a `seen_keyframe` flag keeps `reset()` from re-arming that wait. `request-keyframe` keeps its upstream default. [`Test-GstRsPatchUnit.ps1`](windows-diagnostic-probes.md#test-gstrspatchunitps1) is red on the reverted depayloader and green with the patch. The WebRTC wiring test and mutation `gst.webrtc-vp8-stream-start-wait` guard the wait. This fix does not clear the smoke failure; [the swallowed EOS](#the-vp8-smoke-consumer-never-ends-rtpbasedepay2-swallows-the-downstream-eos) does.

**Not covered.** The loss path and the sender's answer to a keyframe request: the unit probe checks only the stream-start wait, and the pipeline is covered by the smoke gate and `Test-Vp8DepayLoss.ps1`, not by the unit probe ([upstream-windows-patches.md](upstream-windows-patches.md)).

## The VP8 smoke consumer never ends: `rtpbasedepay2` swallows the downstream EOS

**Symptom.** The smoke gate's `WebRTC loopback: webrtcsink -> webrtcsrc decodes 60 VP8 frames` times out, although the frames were decoded. With `multiqueue:5`, `multiqueue0:queue_0` logs `starting EOS drop` at frame 60. After that it logs a `Dropping EOS buffer` and `committed EOS drop` pair for every frame until the timeout. No pad logs an EOS event. The same run passes with the C `rtpvp8depay` (`GST_PLUGIN_FEATURE_RANK=rtpvp8depay2:0`), and H.264 passes.

**Cause.** The consumer ends on a flow return, not an event: `identity eos-after=60` returns `GST_FLOW_EOS`. decodebin3's multiqueue passes that return upstream and waits for an EOS event. Only `rtpjitterbuffer` sends that event, and only when its own push returns EOS. `RtpBaseDepay2::finish_pending_buffers` in gst-plugins-rs logs a failed push and returns `Ok`. So the jitterbuffer keeps pushing frames, and the multiqueue drops them. The C base depayloader returns the push result, and so does the Rust payloader base. Upstream `main` still swallows it.

**Fix.** `windows/scripts/patches/gst-plugins-rs/002-basedepay-return-push-error.patch` returns the push error from `finish_pending_buffers`. Every Rust `*depay2` element now passes EOS, FLUSHING and NOT_LINKED upstream, as the C depayloaders do. The patch applies alone and after 001.

**Tests.** `test_vp8_depay_returns_downstream_eos`, in the patch, pushes a keyframe into an EOS sink pad and expects `Err(Eos)`. [`Test-GstRsPatchUnit.ps1`](windows-diagnostic-probes.md#test-gstrspatchunitps1) reverts each fix in turn, and only that fix's tests fail. A wiring It in `SourceBuild.GstreamerWebRtc.Tests.ps1` and two mutation entries guard the build call and the patch text.

**Not covered.** Ctrl+C with `gst-launch-1.0 -e` still ends no `webrtcsrc` consumer, because `webrtcsrc` answers every non-navigation event with true and forwards none. A producer whose source ends tears the session down instead of sending EOS. So the smoke gate keeps ending its consumer with `identity eos-after`.

## `Signalling error: Error: send failed because receiver is gone` after the loopback's EOS

**Symptom.** A WebRTC loopback consumer decodes its frames and reaches EOS. While the pipeline goes to NULL, it logs `ERROR: from element /GstPipeline:pipeline0/GstWebRTCSrc:webrtcsrc0: GStreamer encountered a general stream error.` with `Signalling error: Error: send failed because receiver is gone`, and `gst-launch-1.0` exits 1. It happened in 1 run of 30 on an idle host and 5 of 25 under load.

**Cause.** gst-plugins-rs' signaller sends each message from a spawned task. webrtcsrc's `unprepare()` calls `end_session()` and then `stop()` at once. `stop()` closes the message channel. If the runtime's one worker has not run the end-session task yet, that task finds the channel closed and emits the signaller's `error` signal. webrtcsrc turns it into an element error, and the end-session message is lost.

**Fix.** `windows/scripts/patches/gst-plugins-rs/003-signaller-queue-before-stop.patch` puts every message into the queue with `try_send` before the call returns. `stop()` drains that queue, so the end-session message goes out and nothing fails. A failed `try_send` still emits the error from the runtime, as before. The smoke gate's loopback passes only a consumer that exits 0, so a relapse fails the gate.

**Tests.** `test_end_session_right_before_stop`, in the patch, holds the runtime's one worker, then calls `end_session()` and `stop()`. It expects no error and exactly the end-session message in the queue. With the old signaller it fails on `["Error: send failed because receiver is gone"]`. [`Test-GstRsPatchUnit.ps1`](windows-diagnostic-probes.md#test-gstrspatchunitps1) proves both sides. `SourceBuild.GstreamerWebRtc.Tests.ps1` checks the wiring, the patch text and that the gate fails an exit 1.

**Not covered.** The websocket send loop and a live signalling server: the test injects the channel. The smoke gate's two loopbacks cover the live path.
