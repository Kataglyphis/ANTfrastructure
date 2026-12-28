<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Windows media upstream evidence

Detailed proof for the generated [GStreamer/meson register](upstream-windows-media.md). Independent mechanisms have separate records. A fixed upstream commit is not removal proof: every retirement also
requires the named pin and clean build/artifact/runtime A/B.

## Evidence

- <a id="wm3"></a>WM3, mediafoundation: the prepared one-line draft still matches the reviewed source, but its compiler version is unidentified. Revalidate current source, symbol and application with pinned LLVM 23.1.8 before owner submission; no MR is filed. [Draft](../windows/upstream/gstreamer-mediafoundation-msvc-gate/PR.md).

- <a id="wm4"></a>WM4, gst-plugins-base SSE: the draft proof used clang-cl 23.1.0, not the pinned 23.1.8. Revalidate `have_sse`/`have_sse2` against current source and the pinned compiler before owner submission. [Draft](../windows/upstream/gstreamer-base-sse-cpu-family/PR.md).

- <a id="wm8"></a>WM8, OpenCV seeks: [MR !4280](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/merge_requests/4280) changes one `ftello` call to `ftell` in `MotionCells.cpp`; it does not carry our `_ftelli64`/`_fseeki64` mapping. The open MR is related, not a fix for this record, so the 64-bit mapping stays local.

- <a id="wm9"></a>WM9, OpenCV link: [#3755](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/issues/3755) names the unversioned `-lopencv_tracking`. Open MRs [!7413](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/merge_requests/7413) and [!4280](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/merge_requests/4280) both remove it. Retire only at a tag containing an accepted fix, after clean link/runtime A/B.

- <a id="wm10"></a>WM10, ext/tflite: the plugin probes only `tensorflow/lite/c/c_api.h`, but LiteRT ships `tflite/c/c_api.h`. Send a second probe path in one MR with Linux entry 52. [`meson.build:54`](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/blob/e5a4de677023/ext/tflite/meson.build#L54)

- <a id="wm13"></a>WM13, flex: `gst/parse/meson.build` passes `--nounistd` only for `msvc`, which clang-cl is not. The draft proof used clang-cl 23.1.7, not pinned 23.1.8; revalidate current source, symbols and application first. [Draft](../windows/upstream/gstreamer-flex-nounistd-clang-cl/PR.md).

- <a id="wm14"></a>WM14, warning suppressions: host clang-cl 22.1.3 fails each isolated baseline under `/WX` and passes with its corresponding `-Wno-cast-function-type-mismatch`, `-Wno-incompatible-function-pointer-types` or `-Wno-incompatible-pointer-types`. In non-strict mode, related [LLVM #135660](https://github.com/llvm/llvm-project/pull/135660) and [20.x backport #135798](https://github.com/llvm/llvm-project/pull/135798) avoid only Windows FARPROC-like `-Wcast-function-type-mismatch` diagnostics; [#159216](https://github.com/llvm/llvm-project/pull/159216) only adds `-Wno-incompatible-pointer-types` to one LLVM Objective-C rewriter test. Immutable-pin `SemaCast.cpp` and the two saved test sources contain those changes, but map no GStreamer source and do not prove effective build/artifact/runtime containment. Keep all three local; map each flag to its GStreamer source and run clean pinned build, artifact and runtime A/B before narrowing.

- <a id="wm15"></a>WM15, libffi exports: [meson-port MR !12](https://gitlab.freedesktop.org/gstreamer/meson-ports/libffi/-/merge_requests/12) is open but `cannot_be_merged`. Its diff carries the `FFI_API`/`FFI_EXTERN` split and `types.c` exports, so rebase it or prepare a fresh current-branch MR; keep `-fcommon` and the shipped-DLL export assertion meanwhile. [Measured failure and proof](windows-build-matrix.md#libffis-type-exports)

- <a id="wm17"></a>WM17 keeps only local policy: `wasapi` needs Core Audio GUIDs and `wasapi2` replaces it; SVT-JPEG-XS needs its own flags so our ISA floor does not override AVX-512. No current-pin A/B supports enabling either. Cairo is independent record [WM48](#wm48). [`windows-media-failures.md`](windows-media-failures.md).

- <a id="wm20"></a>WM20, libvpx SIMD flags: current `LIBVPX_MESON_COMMIT=5ad3f2a5a9e0e39ac991dea9a8ec4681bad6010f` (`meson-1.15`) still sets empty SSE flags for `msvs`, including clang-cl. The pinned apply receipt passes. Rebase a focused MR on `5ad3f2a` and capture current-pin configure/build A/B before submission. [Current `meson.build`](https://gitlab.freedesktop.org/gstreamer/meson-ports/libvpx/-/blob/5ad3f2a5a9e0e39ac991dea9a8ec4681bad6010f/meson.build).

- <a id="wm22"></a>WM22 owns only `default_library=static`: the port deliberately refuses shared builds outside ELF and Darwin. The independent C++ standard override is [WM49](#wm49); neither record retires the other. [Current `meson.build`](https://gitlab.freedesktop.org/gstreamer/meson-ports/libvpx/-/blob/5ad3f2a5a9e0e39ac991dea9a8ec4681bad6010f/meson.build).

- <a id="wm24"></a>WM24, webrtc-audio-processing: the rewrite covers six patterns across matching `.cc/.h` files: `.m256_f32[`, `.m256d_f64[`, `.m256i_i/u8/16/32/64[`, `.m128_f32[`, `.m128d_f64[` and `.m128i_i/u8/16/32/64[`. Host clang-cl 22.1.3 gave 10 errors without it and none with it; that is not pinned LLVM 23.1.8 proof. Inventory every matched file/failure before preparing a scoped MR. [`matched_filter_avx2.cc`](https://gitlab.freedesktop.org/pulseaudio/webrtc-audio-processing/-/blob/d0569cf/webrtc/modules/audio_processing/aec3/matched_filter_avx2.cc#L16-L24).

- <a id="wm25"></a>WM25, graphene `-Werror=undef`: `graphene-macros.h` still uses a bare `#if __GNUC__`. Another author's [graphene#251](https://github.com/ebassi/graphene/pull/251) carries the guard, but the project rarely merges. [`graphene-macros.h:84`](https://github.com/ebassi/graphene/blob/98173e5/include/graphene-macros.h#L84), [`meson.build:120`](https://github.com/ebassi/graphene/blob/98173e5/meson.build#L120)

- <a id="wm27"></a>WM27 owns only conditional `opus:intrinsics`: `GstCross` means target != the fixed amd64 host. The table currently has amd64 and arm64, so only arm64 disables intrinsics; unknown targets throw. Native amd64 keeps intrinsics under x86-64-v3. A future non-amd64 table entry inherits the disable and needs explicit review. Wiring tests, amd64 Opus tests and arm64 compilation are not an arm64 device run or clean without-option A/B. Keep local; [WM52](#wm52) is independent.

- <a id="wm52"></a>WM52 owns unconditional `opus:rtcd=disabled` for native and cross Meson setups. This local runtime-detection/ISA-floor policy has no isolated pinned Meson `__emit` failure or clean without-rtcd A/B. [Opus PR429](https://github.com/xiph/opus/pull/429) is supporting context only: open, CMake-only, and changes `OPUS_MAY_HAVE_NEON` in `cmake/OpusConfig.cmake`; it is not a carrying ref or proof for either option. Keep local; [WM27](#wm27) is independent.

- <a id="wm28"></a>WM28 owns only the panic repair: a new frame with nonempty `pending_frame` formerly hit `assert!`; it now drops that frame. The [owner-review packet](../windows/upstream/gst-plugins-rs-vp8-incomplete-frame/PR.md) records the test, suite and duplicate-audit receipts. It also records the open current-main suite and recovery-policy limits.
  The earlier `logs/windows-build-logs/gst-rs-patch-unit-adversarial.log` independently reverses this hunk while WM50 stays green. Keyframe policy is [WM50](#wm50); neither these units nor the packet proves the loss-stall cause, smoke recovery, or that dropping is the maintainer-preferred recovery policy.

- <a id="wm29"></a>WM29, `RtpBaseDepay2`: the [owner-review packet](../windows/upstream/gst-plugins-rs-basedepay-push-error/PR.md) returns the failed downstream push instead of logging it and continuing toward success. The packet records the EOS regression, suite comparisons and all-state duplicate review. The unit receipt does not prove application-level EOS recovery or maintainer agreement for every flow error. [`basedepay/imp.rs`](https://gitlab.freedesktop.org/gstreamer/gst-plugins-rs/-/blob/6bcc343ad4a5f134878ac633742ea86f5b43535c/net/rtp/src/basedepay/imp.rs#L788).

- <a id="wm30"></a>WM30, the signaller: MR !3174 fixes the same race between `end_session` and `stop` with `block_on`. Offer our `try_send` approach and test there; issue #851 shows the same effect. [gst-plugins-rs!3174](https://gitlab.freedesktop.org/gstreamer/gst-plugins-rs/-/merge_requests/3174)

- <a id="wm46"></a>WM46, libnice: without `unistd.h`, `stund.c` maps `close` to `_close` and never includes `io.h`. The argument is a socket, so `closesocket` may be the better upstream fix. The draft used clang-cl 23.1.7, not pinned 23.1.8; resolve that design choice and revalidate before submission. [Draft](../windows/upstream/libnice-stund-io-h/PR.md).

## Fixed-upstream tag and split evidence

- <a id="wm1"></a>WM1, onnxinference model path: commit `9363de6031ba8a196ea9783d09f3b6add0e3c548` (“onnx: Fix model file loading on Windows”) adds UTF-16 conversion through merged [!12277](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/merge_requests/12277). Current `main` uses `string_to_ort_string`; tag 1.29.2 and tags 1.28.7-1.28.10 still pass `self->model_file` directly. No tag is verified to contain the fix. At a containing tag, run clean Windows onnxinference build and model-load runtime A/B before removal.

- <a id="wm2"></a>WM2, DTLS retry: commit `17d22abe89b4e80b0fe2a3d0642c0dd8a5362945` through merged [!11897](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/merge_requests/11897) calls `BIO_set_retry_read(bio)` and returns `-1`. Tag 1.28.10 contains it; tag 1.29.2 still logs `BIO: EOF` and returns 0. Version ordering alone therefore cannot retire the patch; require a verified containing tag and clean DTLS build/handshake/runtime A/B.

- <a id="wm5"></a>WM5, Vulkan library discovery: commit `505a62c66d34f51cadf686e74a94e8f5dd8b5d7a` in merged [!9568](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/merge_requests/9568) removes the Windows `VK_SDK_PATH`/`build_machine` branch and uses Meson’s built-in Vulkan dependency on `main`. Tags 1.28.10 and 1.29.2 retain the old branch. Retirement covers only this Vulkan edit, not WM4 or the shared patch driver, and needs clean Windows amd64/arm64 configure/build/plugin-runtime A/B.

- <a id="wm6"></a>WM6, gst-libav codec IDs: the shared upstream and tag proof is owned by [Linux record 12](upstream-patches-gstreamer.md#12-gst-libav-codec-ids-removed-from-ffmpeg-8-fixed-upstream). Windows retires only its inline V308/V408/V410 exclusions at a verified containing tag with the pinned FFmpeg, after clean gst-libav build and codec plugin runtime A/B.

- <a id="wm7"></a>WM7, OpenCV includes: the shared upstream and backport proof is owned by [Linux record 10](upstream-patches-gstreamer.md#10-gstreamer-opencv-5-moved-symbols-into-new-headers-fixed-upstream). Windows retires only include-map entries proven fixed at a containing tag, after clean OpenCV build/plugin-runtime A/B. WM8’s `_ftelli64`/`_fseeki64` mapping in the same helper and WM9’s link edit stay independent.

- <a id="wm12"></a>WM12, C++ standard sweep: `Invoke-GstCppStandardPatch` recursively processes every `meson.build` below the GStreamer source and replaces every `cpp_std=c++11` match. No current matched-file inventory exists, so a gst-plugins-bad-only retirement would be unsafe. Retirement is `n/a` until every matched file and failure is inventoried and each proven-fixed file passes clean A/B.

- <a id="wm48"></a>WM48, cairo attribute guard: merged [cairo!612](https://gitlab.freedesktop.org/cairo/cairo/-/merge_requests/612), merge commit `55cb75c4dfb0dca0c55e238b2cab514c49ab3472`, changes the guard to `#if !defined(__GNUC__) && !defined (__clang__)`. Cairo 1.18.6 contains it. GStreamer 1.29.2 and current `main` still wrap cairo 1.18.4 with hash `445ed8208a6e4823de1226a74ca319d3600e83f6369f99b14265006599c32ccb`. Retire only when the wrap contains 1.18.6+, then run clean configure/build/cairo-plugin runtime A/B. The executed setup-arg mutant removes only cairo and leaves WM17's WASAPI/SVT arguments unchanged; this proves wiring independence, not removability.

- <a id="wm49"></a>WM49, libvpx C++ standard: current `LIBVPX_MESON_COMMIT=5ad3f2a5a9e0e39ac991dea9a8ec4681bad6010f` (`meson-1.15`, project 1.15.2) sets `cpp_std=gnu++11,c++11`. Commit `95e7e1f9a4abcee29e9d086c0650a33f8163a5f8` on the libvpx branch `meson-1.16` (project 1.16.0) sets `gnu++17,c++17`. This is not Meson-build-system 1.16; live Meson tags end at 1.13.1. At that port commit or later, remove only `-Dvpx:cpp_std=c++17` after clean libvpx configure/build A/B; WM22 static policy stays.

- <a id="wm50"></a>WM50, first-keyframe policy: `seen_keyframe` waits for and requests the first keyframe, independently of WM28’s panic repair. Its separate reversal in `gst-rs-patch-unit-adversarial.log` fails only `test_vp8_waits_for_keyframe`; WM28's test stays green. This proves unit independence, not the loss-stall cause or smoke recovery. Keep the stream-start policy local rather than changing upstream’s default.

## Retired Meson records

Pin: `PY_MESON_VERSION`. Repo: <https://github.com/mesonbuild/meson>. WM32 and WM33 are retired: 1.13.0 carries
those fixes, so `interpreter.py` is not rewritten any more
([meson#16297](https://github.com/mesonbuild/meson/pull/16297)).
