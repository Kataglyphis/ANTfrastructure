<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Linux upstream patches: GStreamer and cerbero

Why each GStreamer, gst-plugins-rs, cerbero and meson row of the [Linux upstream
inventory](upstreamable-patches.md) exists, with the text to send where one is ready.

GStreamer and cerbero review on `gitlab.freedesktop.org`. A new account there needs a permission
request on the wiki first, so start that early.

## Register

The rows come from `docs/patches/linux-gstreamer.json`; [the schema](patch-register.md) defines the columns.

<!-- generated:patch-register.linux-gstreamer:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [10](#10-gstreamer-opencv-5-moved-symbols-into-new-headers-fixed-upstream) | gstreamer/gstreamer | OpenCV 5 header includes | `linux/scripts/patches/gstreamer/005a-opencv5-segmentation-geometry-include.patch`, `linux/scripts/patches/gstreamer/005b-opencv5-cameracalibrate-objdetect-include.patch` | required | `ext/opencv` fails to compile against OpenCV 5 | fixed-upstream; [gstreamer/gstreamer!12338](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/merge_requests/12338) merged, [gstreamer/gstreamer!12363](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/merge_requests/12363) merged; Merged !12338/!12363 guard both includes and add the OpenCV 5 Meson fallback/prefix. Saved 1.28.10 blobs contain them; current 1.29.2 camera/segmentation/Meson blobs omit them. Main camera containment is unsaved | GSTREAMER_VERSION at a tag whose saved sources contain both guarded includes and the OpenCV 5 Meson port; 1.28.10 meets that code scope, current 1.29.2 does not; clean A/B is still required | at a containing tag, drop both patches only after clean GStreamer/OpenCV build and ext/opencv plugin smoke A/B; align sooner only with the per-file upstream guards |
| [11](#11-gstreamer-opencv-5-cascade-header-port-local-element-removal-stays) | gstreamer/gstreamer | remove OpenCV 5 cascade elements locally while upstream ports their headers | `linux/scripts/patches/gstreamer/005c-opencv5-remove-cascade-elements.patch` | workaround | `ext/opencv` fails to compile against OpenCV 5 | fixed-upstream; [gstreamer/gstreamer!12338](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/merge_requests/12338) merged, [gstreamer/gstreamer!12363](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/merge_requests/12363) merged; Merged !12338/!12363 port all three cascade headers but do not change registration or ext/opencv Meson lists. Saved 1.28.10 headers contain the port; current 1.29.2 does not. Registration/Meson containment is unsaved | GSTREAMER_VERSION only after saved tag sources prove all three header ports and unchanged registration/ext/opencv Meson inclusion; no tag is verified for this full removal scope | save candidate-tag gstopencv.cpp and ext/opencv/meson.build; keep 005c unless all three elements remain registered and built, then require clean build and registry/runtime A/B |
| [12](#12-gst-libav-codec-ids-removed-by-newer-ffmpeg-fixed-upstream) | gstreamer/gstreamer | gst-libav fallback defines for codec IDs removed by newer FFmpeg | `linux/scripts/patches/gstreamer/006-libav-removed-codec-fallbacks.patch` | required | gst-libav comparisons fail when V308/V408/V410 are undeclared; the upstream report concerns FFmpeg 9.0 and the current pin is n9.1 | fixed-upstream; [gstreamer/gstreamer!12217](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/merge_requests/12217) merged; Merged !12217 guards both decoder and encoder for libavcodec <63. Saved 1.28.6/1.28.10/main decoder blobs contain it; current 1.29.2 decoder omits it. Tag encoder and pinned n9.1 headers are unsaved | GSTREAMER_VERSION only after saved tag sources contain both decoder and encoder guards and pinned FFmpeg headers verify the version/enum assumptions; no tag is verified for the full scope | save both tag sources and pinned FFmpeg headers; do not equate local zero-defines with upstream's guard; drop the fallback only after clean gst-libav build and codec runtime A/B |
| [22](#22-gst-devtools-the-ssim-validate-plugin-fails-init-outside-gst-validate) | gstreamer/gstreamer | SSIM validate plugin init returns TRUE outside gst-validate | `linux/scripts/patches/gstreamer/007-validate-ssim-register-outside-validate.patch` | required | every plain GStreamer process blacklists the plugin | not-filed; main still has it | GSTREAMER_VERSION at the first release with the fix | draft MR |
| [146](#146-to-148-gstreamer-the-video-unit-of-a-spacemit-k3) | gstreamer/gstreamer | v4l2 registers a device that both decodes and encodes | `linux/scripts/patches/gstreamer/008-v4l2-register-combined-codec-devices.patch` | workaround | a SpacemiT K3's video unit does not appear; each viewer costs 0.9 of a core instead of 0.3 | not-filed; main still has it | GSTREAMER_VERSION at the first release with the fix | draft MR |
| [147](#146-to-148-gstreamer-the-video-unit-of-a-spacemit-k3) | gstreamer/gstreamer | v4l2 encoders offer `constrained-baseline` | `linux/scripts/patches/gstreamer/009-v4l2-offer-constrained-baseline.patch` | required | with 146, `webrtcsink` picks the K3's encoder and cannot start it | not-filed; main still has it | GSTREAMER_VERSION at the first release with the fix | draft MR |
| [148](#146-to-148-gstreamer-the-video-unit-of-a-spacemit-k3) | gstreamer/gstreamer | the v4l2 probe leaves the caller's caps alone | `linux/scripts/patches/gstreamer/010-v4l2-tag-the-candidate-caps.patch` | workaround | each start of an encoder prints seven `GStreamer-CRITICAL` lines | fixed-upstream; [gstreamer/gstreamer!12529](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/merge_requests/12529) merged, [gstreamer/gstreamer!12537](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/merge_requests/12537) merged; Merged !12529/backport !12537 replace caller-filter mutation with candidate-caps append. Saved 1.28.10/main blobs contain it; current 1.29.2 retains the mutation. Code equivalence does not prove the local seven-warning symptom | GSTREAMER_VERSION at a tag whose saved gstv4l2object.c contains the exact candidate-caps hunk; 1.28.10 meets that code scope, current 1.29.2 does not; clean A/B is required | at a containing tag, drop only patch 010 after clean v4l2 build and encoder-start A/B shows no caps warnings; records 146/147 and patch 008 stay independent |
| [52](#52-to-54-gstreamer-build-workarounds) | gstreamer/gstreamer | TFLite linked into the cross compiler's library dirs | `linux/scripts/03-media/build/gstreamer/common/build-gstreamer-monorepo.sh::_gst_tflite_symlink_for_meson` | workaround | the tflite plugin is not built in a cross build | not-filed | GSTREAMER_VERSION once the probe tries `dependency()` | the sources include `tensorflow/lite` headers directly, so a new probe alone is not enough |
| [53](#52-to-54-gstreamer-build-workarounds) | gstreamer/gstreamer | riscv64 prebuilds GLib/generated-header targets and Graphene GIR | `linux/scripts/03-media/build/gstreamer/common/build-gstreamer-monorepo.sh::prebuild_gstreamer_riscv_targets` | workaround | riscv64 keeps Graphene introspection enabled; separate GLib/generated-header and Graphene-GIR prebuild groups lack a captured failing dependency edge | not-filed; Graphene introspection is enabled. Separate GLib/gmodule-header/library and Graphene-GIR prebuild groups have no captured failing edge. GNOME/GLib diffs are analogies only, not Graphene containment or removal proof | n/a: no defect captured | capture riscv64 build.ninja edges and without-prebuild failures separately for GLib/generated headers and Graphene GIR; inspect current source containment before filing or removing either group; record 54 stays separate |
| [54](#52-to-54-gstreamer-build-workarounds) | mesonbuild/meson | meson 1.11.2 pinned on riscv64 | `linux/scripts/03-media/build/gstreamer/common/setup-gstreamer.sh::MESON-GI` | workaround | the riscv64 prebuild stops: `glib-2.0` names two targets | not-filed; raw logs missing; equivalent fix/1.11.2 containment unproven | n/a: no proven containing fix | keep; owner manually compares raw failure with PR12769/GStreamer#3247/PR8929 before reporting |
| [55](#55-and-56-gst-plugins-rs-dependencies) | gstreamer/gst-plugins-rs | csound-sys `[0i8; 64usize]` made untyped | `linux/scripts/03-media/build/gstreamer/common/build-gstreamer-monorepo.sh::0i8; 64usize` | workaround | csound-sys 0.1.2 fails where `char` is unsigned | not-filed; Saved gst-plugins-rs main and gstreamer-1.29.2 lockfiles still select csound 0.1.8/csound-sys 0.1.2; no consumer migration ref or diff is saved. The remaining not-filed action is the complete Csound 7 consumer migration. csound 0.2.0/csound-sys 0.2.0 is a Csound 7 ABI/API regeneration, not a drop-in literal fix | GSTREAMER_VERSION only when its gst-plugins-rs contains the complete Csound 7 consumer migration and affected consumer API adaptations, and a clean unsigned-char build, artifact/linkage inspection and csound plugin runtime A/B pass with the local rewrite disabled; locking csound-sys 0.2.0 alone is insufficient | Prepare a gst-plugins-rs consumer-migration MR for a Csound 7-compatible csound/csound-sys line, including affected consumer API adaptations; keep the local rewrite until a containing pin passes the clean unsigned-char build, artifact/linkage and csound plugin runtime A/B with the rewrite disabled |
| [56](#55-and-56-gst-plugins-rs-dependencies) | rust-skia/rust-skia | skia plugin off on riscv64 | `linux/scripts/03-media/build/gstreamer/common/build-gstreamer-monorepo.sh::skia's gn passes a clang-only --target` | workaround | rust-skia has no riscv64 prebuilt, and its source build passes a clang-only `--target` to GCC | wont-file; containment and pinned failing command unverified | n/a: nothing patched | keep; capture effective-pin GN failure; owner reviews separate PR527/PR1128/issue1396 filing candidate, distinct from issues1179/1323; removal needs clean effective-pin build/artifact/runtime A/B |
| [150](#150-gst-plugins-rs-csound-off-on-riscv64) | gstreamer/gst-plugins-rs | csound plugin off on riscv64 | `linux/scripts/03-media/build/gstreamer/common/build-gstreamer-monorepo.sh::csound has its lib and is off only as a precaution` | workaround | no csound failure is captured; record 55 owns the signedness defect | wont-file; local precaution; no riscv64 csound-enabled A/B has run | n/a: keep until a riscv64 csound-enabled build and plugin smoke pass | run riscv64 with csound enabled and the record 55 signedness fix, then gst-inspect and a csound plugin test |
| [18](#18-cerbero-the-soundtouch-tarball-checksum-is-stale-fixed-upstream) | gstreamer/cerbero | soundtouch checksum re-pinned | `linux/scripts/03-media/build/gstreamer/android/build-android-from-source.sh::override_soundtouch_codeberg_checksum` | workaround | the Android build fails the soundtouch checksum | fixed-upstream; [gstreamer/cerbero#587](https://gitlab.freedesktop.org/gstreamer/cerbero/-/issues/587) closed, [gstreamer/cerbero!2308](https://gitlab.freedesktop.org/gstreamer/cerbero/-/merge_requests/2308) merged, [gstreamer/cerbero!2352](https://gitlab.freedesktop.org/gstreamer/cerbero/-/merge_requests/2352) merged; Saved current 1.29.2 recipe names Codeberg; saved 1.28.10/main recipes name the freedesktop mirror with the same recipe checksum. Issue #587 is related artifact evidence, not issue-to-MR causation; !2352 changes surina.net, not Codeberg | GSTREAMER_VERSION at a cerbero tag whose saved recipe uses the freedesktop mirror and whose fetched artifact matches that recipe checksum; 1.28.10 proves recipe scope only, not live artifact or clean A/B | keep the override at the current Codeberg pin; at a candidate tag verify the mirror artifact/checksum and non-Codeberg skip, then require clean Android fetch/checksum A/B before removal |
| [57](#57-and-58-cerbero-source-hosts) | gstreamer/cerbero | spandsp fetched from the fdo mirror | `linux/scripts/03-media/build/gstreamer/android/build-android-from-source.sh::SPANDSP-MIRROR` | workaround | spandsp's host redirects to an unrelated site | draft-ready | GSTREAMER_VERSION once the effective recipe is verified to name the mirror and a clean effective-pin Cerbero fetch/checksum/build/artifact/runtime A/B passes with the local override disabled | Owner reviews and submits `linux/upstream/cerbero-spandsp-mirror/0001-cerbero-spandsp-mirror.patch`; the owner authors and posts the GStreamer MR text. Do not mark fixed-upstream or retire the local override until the effective recipe names the mirror and a clean effective-pin Cerbero fetch/checksum/build/artifact/runtime A/B passes |

<!-- generated:patch-register.linux-gstreamer:end -->

## 10. GStreamer: OpenCV 5 moved symbols into new headers (fixed upstream)

Local `005a`/`005b` add both includes unguarded. Merged !12338/!12363 guard both segmentation
`geometry.hpp` and camera `objdetect.hpp` with `CV_MAJOR_VERSION >= 5` and add the OpenCV 5 Meson
fallback/prefix. Saved 1.28.10 blobs contain them; current 1.29.2 camera/segmentation/Meson blobs omit
them. Main evidence covers segmentation/Meson only, not camera. At a containing tag, drop both only
after a clean GStreamer/OpenCV build and ext/opencv plugin smoke A/B. Align sooner only with the
per-file upstream guards.

<a id="11-gstreamer-opencv-5-dropped-the-cascade-classifier-elements-fixed-upstream"></a>
## 11. GStreamer: OpenCV 5 cascade header port (local element removal stays)

Local `005c` removes the three cascade includes/registration calls and their `ext/opencv` Meson
entries. Merged !12338/!12363 instead port the headers between `objdetect.hpp` and `xobjdetect.hpp`;
their complete diffs contain no `gstopencv.cpp` or `ext/opencv/meson.build` hunks. Saved 1.28.10
headers contain the port; current 1.29.2 retains unguarded `objdetect.hpp`. Registration/ext-Meson
snapshots are absent, so the upstream compile fix does not prove local element removal equivalent or
safe to retire. Capture those files at a candidate tag, then require a clean build and
faceblur/facedetect/handdetect registry/runtime A/B.

<a id="12-gst-libav-codec-ids-removed-from-ffmpeg-8-fixed-upstream"></a>
## 12. gst-libav: codec IDs removed by newer FFmpeg (fixed upstream)

Local `006` defines `AV_CODEC_ID_V308`, `V408` and `V410` as literal zero in both decoder and encoder,
then leaves their comparisons in place. `#ifndef` tests macro definitions, not enum presence, so this is
not upstream's mechanism. Merged !12217 closes #5251's FFmpeg 9.0 report and wraps only those
comparisons in `#if LIBAVCODEC_VERSION_MAJOR < 63` in both files, retaining the older AYUV `< 61` guard.
Saved 1.28.6/1.28.10/main decoder blobs contain the guard; current 1.29.2 omits it. The current pin is
n9.1; the original local FFmpeg 8 reproduction, tag encoder blobs and pinned header contents are
unsaved. Verify both files and the pinned headers at a candidate tag, then require a clean gst-libav
build and codec plugin runtime A/B. The Windows lane remains a separate scope.

## 22. gst-devtools: the SSIM validate plugin fails init outside gst-validate

`linux/scripts/patches/gstreamer/007-validate-ssim-register-outside-validate.patch`.

gst-devtools installs its validate plugins under `<libdir>/gstreamer-1.0/validate/`, which the core
registry's recursive scan also reaches. `gst_validate_ssim_init()` returns FALSE when gst-validate is
not initialized, so every plain GStreamer process blacklists the plugin. The gapplication plugin
returns TRUE in the same case. Returning TRUE registers nothing in the core registry, and gst-validate
still loads it from its own registry
([measured](linux-cross-failures.md#the-core-registry-blacklists-libgstvalidatessimso)). No MR competes
([`gstvalidatessim.c:755`](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/blob/e5a4de677023/subprojects/gst-devtools/validate/plugins/ssim/gstvalidatessim.c#L755)).

```
validate: ssim: do not fail plugin init outside gst-validate

Validate plugins live under <libdir>/gstreamer-1.0/validate, which the core
registry scans too. Returning FALSE when gst-validate is not initialized makes
every core registry blacklist libgstvalidatessim.so. Return TRUE without
registering anything, as the gapplication plugin does; gst-validate's own
registry still loads and initializes it.
```

## 146 to 148. GStreamer: the video unit of a SpacemiT K3

`linux/scripts/patches/gstreamer/008-v4l2-register-combined-codec-devices.patch`,
`009-v4l2-offer-constrained-baseline.patch` and `010-v4l2-tag-the-candidate-caps.patch`.

The K3's kernel offers its video unit, Arm's Linlon (`mvx`), as one V4L2 device for decoding and encoding.
Both queues list raw and coded formats. The `video4linux2` plugin knows a decoder, an encoder and a
converter, and a device that is all of them matched none.

- **146** splits each queue's formats into raw and coded ones. It then registers a decoder and the encoders.
- **147** adds the name `constrained-baseline`. The driver says `baseline`, but its stream starts with
  `42e01f`: constrained, one slice group, no redundant pictures. Browsers ask for the constrained name.
- **148** is the candidate/caller-filter ownership fix in merged
  [!12529](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/merge_requests/12529) and backport
  [!12537](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/merge_requests/12537). Saved 1.28.10 and
  `main` use `gst_caps_append_structure_full` on `format_caps`; current 1.29.2 still calls
  `gst_caps_set_features` on the incoming `filter`. This is exact code equivalence for patch 010, but
  the MR's described random SIGSEGV is not proven identical to the local seven `GStreamer-CRITICAL`
  lines. At a containing tag, drop only patch 010 after a clean v4l2 build and encoder-start A/B shows
  no caps warnings. Records 146/147 and patch 008's separate `gst_v4l2_keep_caps` mechanism stay
  independent.

Measured on a K3 on 2026-12-25, `webrtcsink` with a 720p test picture at 30 pictures per second and 2 Mbit/s:

| Encoder | No viewer | One viewer | Four viewers |
| --- | --- | --- | --- |
| `openh264enc` | 7 % of a core | 97 % | |
| `v4l2h264enc` | 7 % of a core | 39 % | 199 % |

Every viewer got all 30 pictures. A test picture with 0.5, 2 and 6 Mbit/s asked came out at 0.52, 2.0 and
6.1 Mbit/s. A program needs access to `/dev/video8`, so its user belongs to the group `video`. Without
access the encoder does not appear, and `webrtcsink` encodes in software.

## 18. cerbero: the soundtouch tarball checksum is stale (fixed upstream)

`build-android-from-source.sh` dynamically hashes and re-pins only Codeberg auto-archives; it skips
non-Codeberg URLs. The saved current 1.29.2 recipe names Codeberg, while saved 1.28.10 and `main`
recipes name the freedesktop mirror with the same recipe checksum. Issue #587 is a related checksum
report, not proof that a mirror MR caused or closed it; saved metadata ordering rules out attributing
the issue's earlier closure to !2308. Merged !2308 metadata and merged !2352's saved diff support the
mirror change, but !2308's own diff is not saved and !2352 changes surina.net rather than Codeberg.
These recipes establish URL/pin scope, not a newly fetched artifact. At a candidate tag, verify the
actual artifact and require a clean Android fetch/checksum A/B before removing the override. Issue
#587 reports a different Codeberg auto-archive value from the earlier local observation below; neither
is revalidated as the currently served hash.

| soundtouch 2.4.1 | sha256 |
| --- | --- |
| recipe pins | `e07abf20ce8f95850c280132e1f61ad400fc1f4011b7fac698a503de6aab6733` |
| earlier local Codeberg observation; not revalidated | `35d404e6e8c2ebd12fb4000da6fadd75c99e37eed2126a04721828c11c0377ec` |

## 19. cerbero: the pkg-config redirect (retired)

The primary answers with the recipe's sha256, and cerbero falls back to
[the freedesktop mirror](https://gstreamer.freedesktop.org/src/mirror/pkg-config/pkg-config-0.29.2.tar.gz).

## 52 to 54. GStreamer build workarounds

- 52. gst-plugins-bad's `ext/tflite/meson.build` finds TensorFlow Lite with `cc.find_library` only and
  never asks pkg-config. `_gst_tflite_symlink_for_meson` in `build-gstreamer-monorepo.sh` therefore
  links the library into the cross compiler's own library directories. Upstream should try
  `dependency()` first, in one MR with the Windows path probe
  ([`meson.build:41`](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/blob/e5a4de677023/subprojects/gst-plugins-bad/ext/tflite/meson.build#L41)).
- 53. `prebuild_gstreamer_riscv_targets` has two separable riscv64 scopes: `gmodule-visibility.h` plus
  the GLib/GObject/GModule/Gio targets, then separately `src/Graphene-1.0.gir`; Graphene introspection
  is explicitly enabled. Saved GNOME/GLib diffs are analogous ordering mechanisms only: none changes
  Graphene GIR or proves current pinned containment, and their comments/reviews are not saved. Capture
  `build.ninja` edges and without-prebuild failures separately for the GLib/header and Graphene-GIR
  groups; keep the prebuild and record 54's separate Meson ambiguity meanwhile.
- 54. `setup-gstreamer.sh` pins Meson 1.11.2 on riscv64 (`MESON-GI`). Later Meson configures build-machine GLib too, causing ambiguous `glib-2.0` targets and competing `meson-uninstalled/*.pc` writes ([`pkgconfig.py:562`](https://github.com/mesonbuild/meson/blob/1.13.0/mesonbuild/modules/pkgconfig.py#L562)). Reported later reproductions lack raw logs; equivalent fix/1.11.2 containment is unproven. Keep the pin. Before any manual owner report, compare the raw failure with PR12769, GStreamer#3247 and PR8929; no AI-written text.

## 55 and 56. gst-plugins-rs dependencies

- 55. csound-sys 0.1.2 has seven `[0i8; 64usize]` initializers for C `char` arrays, which break where `char` is unsigned. `build-gstreamer-monorepo.sh` rewrites them to `[0; 64usize]` in the extracted crate. The old 64-byte initializer patterns are absent from the enumerated, checksum-matched saved csound-sys 0.2.0 Rust sources, but the csound 0.2.0/csound-sys 0.2.0 line is a Csound 7 ABI/API regeneration, not a drop-in literal fix: the saved csound-sys snapshot changes `CS_AUDIODEVICE` and `CS_MIDIDEVICE` fields to `[libc::c_char; 128usize]`, regenerates sizes, offsets and defaults, and its `build.rs` requires Csound 7. [neithanmo/csound-rs#9](https://github.com/neithanmo/csound-rs/issues/9) is closed crate-side supporting evidence containing the exact failure report and a Csound 7 release announcement, not a gst-plugins-rs consumer migration. Saved gst-plugins-rs `main` and `gstreamer-1.29.2` lockfiles still select csound 0.1.8/csound-sys 0.1.2. Prepare a complete Csound 7 consumer migration, including affected consumer API adaptations. Retire the rewrite only at a containing `GSTREAMER_VERSION` after a clean unsigned-char build, artifact/linkage inspection and csound plugin runtime A/B pass with the rewrite disabled; merely locking csound-sys 0.2.0 is insufficient.
- 56. Skia stays disabled on riscv64: GN passes a clang-only `--target` to GCC; no prebuilt exists. Master/effective-pin containment and the pinned failing command are unverified. Owner captures that command and reviews a separate PR527/PR1128/issue1396 filing candidate, distinct from issues1179/1323. Record 150 is independent; removal needs clean effective-pin build/artifact/runtime A/B.

## 150. gst-plugins-rs csound off on riscv64

The same cross branch disables csound only as a precaution; no csound failure has been captured. Keep it local until a riscv64 build with csound enabled and record 55's signedness fix passes `gst-inspect-1.0` and a csound plugin test. Record 55 separately owns the unfiled gst-plugins-rs consumer migration; this riscv64 disable remains an independent local precaution.

## 57 and 58. cerbero source hosts

`cerbero_redirect_source_host` in `build-android-from-source.sh` moves one recipe URL:

- 57. A saved response probe followed `https://www.soft-switch.org/downloads/spandsp/spandsp-0.0.6.tar.gz` through an unrelated redirect to `https://www.probellum.com/`; the final response was HTTP 403 `text/html` (5077 bytes, Cloudflare challenge), not the expected tarball. `https://gstreamer.freedesktop.org/src/mirror/spandsp-0.0.6.tar.gz` returned HTTP 200 `application/x-gzip` (3309837 bytes), and its SHA256 matches the unchanged draft pin. The draft changes only the recipe URL. This is direct URL/artifact evidence, not a clean Cerbero fetch/checksum/build/artifact/runtime A/B or proof of current-tag containment; keep the local override until the effective recipe names the mirror and that A/B passes. The owner authors and posts any GStreamer MR text; [soundtouch !2308](https://gitlab.freedesktop.org/gstreamer/cerbero/-/merge_requests/2308) is only an analogue.
- 58. Retired: linuxtv.org serves zbar again with the recipe's sha256, and cerbero falls back to the fdo mirror's copy.
