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
| [5](#5-gstreamer-the-lame-probe-checks-the-header-and-ignores-the-library) | gstreamer/gstreamer | the lame probe requires the library | `linux/scripts/patches/gstreamer/002-lame-probe-tighten.patch` | required | a sysroot with `lame.h` but no `libmp3lame` fails at link | not-filed; main still has it | GSTREAMER_VERSION at the first release with the fix | draft MR |
| [10](#10-gstreamer-opencv-5-moved-symbols-into-new-headers-fixed-upstream) | gstreamer/gstreamer | OpenCV 5 header includes | `linux/scripts/patches/gstreamer/005a-opencv5-segmentation-geometry-include.patch`, `linux/scripts/patches/gstreamer/005b-opencv5-cameracalibrate-objdetect-include.patch` | required | `ext/opencv` fails to compile against OpenCV 5 | fixed-upstream; [gstreamer/gstreamer!12338](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/merge_requests/12338) merged; not in 1.29.2 | GSTREAMER_VERSION 1.29.3 or later | drop after the bump |
| [11](#11-gstreamer-opencv-5-dropped-the-cascade-classifier-elements-fixed-upstream) | gstreamer/gstreamer | OpenCV 5 cascade elements removed | `linux/scripts/patches/gstreamer/005c-opencv5-remove-cascade-elements.patch` | workaround | `ext/opencv` fails to compile against OpenCV 5 | fixed-upstream; [gstreamer/gstreamer!12338](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/merge_requests/12338) merged; upstream keeps the elements | GSTREAMER_VERSION 1.29.3 or later | drop after the bump; three elements return |
| [12](#12-gst-libav-codec-ids-removed-from-ffmpeg-8-fixed-upstream) | gstreamer/gstreamer | gst-libav defines codec IDs FFmpeg 8 removed | `linux/scripts/patches/gstreamer/006-libav-removed-codec-fallbacks.patch` | required | gst-libav fails to compile against FFmpeg 8 | fixed-upstream; [gstreamer/gstreamer!12217](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/merge_requests/12217) merged; in 1.28.6, not in 1.29.2 | GSTREAMER_VERSION 1.29.3 or later | drop after the bump |
| [22](#22-gst-devtools-the-ssim-validate-plugin-fails-init-outside-gst-validate) | gstreamer/gstreamer | SSIM validate plugin init returns TRUE outside gst-validate | `linux/scripts/patches/gstreamer/007-validate-ssim-register-outside-validate.patch` | required | every plain GStreamer process blacklists the plugin | not-filed; main still has it | GSTREAMER_VERSION at the first release with the fix | draft MR |
| [146](#146-to-148-gstreamer-the-video-unit-of-a-spacemit-k3) | gstreamer/gstreamer | v4l2 registers a device that both decodes and encodes | `linux/scripts/patches/gstreamer/008-v4l2-register-combined-codec-devices.patch` | workaround | a SpacemiT K3's video unit does not appear; each viewer costs 0.9 of a core instead of 0.3 | not-filed; main still has it | GSTREAMER_VERSION at the first release with the fix | draft MR |
| [147](#146-to-148-gstreamer-the-video-unit-of-a-spacemit-k3) | gstreamer/gstreamer | v4l2 encoders offer `constrained-baseline` | `linux/scripts/patches/gstreamer/009-v4l2-offer-constrained-baseline.patch` | required | with 146, `webrtcsink` picks the K3's encoder and cannot start it | not-filed; main still has it | GSTREAMER_VERSION at the first release with the fix | draft MR |
| [148](#146-to-148-gstreamer-the-video-unit-of-a-spacemit-k3) | gstreamer/gstreamer | the v4l2 probe leaves the caller's caps alone | `linux/scripts/patches/gstreamer/010-v4l2-tag-the-candidate-caps.patch` | workaround | each start of an encoder prints seven `GStreamer-CRITICAL` lines | fixed-upstream; [gstreamer/gstreamer!12529](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/merge_requests/12529) merged; not in 1.29.2 | GSTREAMER_VERSION 1.29.3 or later | drop after the bump |
| [52](#52-to-54-gstreamer-build-workarounds) | gstreamer/gstreamer | TFLite linked into the cross compiler's library dirs | `linux/scripts/03-media/build/gstreamer/common/build-gstreamer-monorepo.sh::_gst_tflite_symlink_for_meson` | workaround | the tflite plugin is not built in a cross build | not-filed | GSTREAMER_VERSION once the probe tries `dependency()` | one MR with the Windows path probe |
| [53](#52-to-54-gstreamer-build-workarounds) | gstreamer/gstreamer | riscv64 builds GIR targets first | `linux/scripts/03-media/build/gstreamer/common/build-gstreamer-monorepo.sh::prebuild_gstreamer_riscv_targets` | workaround | the riscv64 build misses generated headers | not-filed; cause unproven | n/a: no defect captured | capture a riscv64 log without the prebuild |
| [54](#52-to-54-gstreamer-build-workarounds) | mesonbuild/meson | meson 1.11.2 pinned on riscv64 | `linux/scripts/03-media/build/gstreamer/common/setup-gstreamer.sh::MESON-GI` | workaround | the riscv64 prebuild stops: `glib-2.0` names two targets | not-filed; reproduced with 1.12.1, 1.13.0, 1.13.1 and master | n/a: no upstream fix yet | the owner reports it, as meson takes no AI-written text |
| [55](#55-and-56-gst-plugins-rs-dependencies) | gstreamer/gst-plugins-rs | csound-sys `[0i8; 64usize]` made untyped | `linux/scripts/03-media/build/gstreamer/common/build-gstreamer-monorepo.sh::0i8; 64usize` | workaround | csound-sys fails where `char` is unsigned | not-filed; gst-plugins-rs locks csound-sys 0.1.2 | GSTREAMER_VERSION once gst-plugins-rs locks csound-sys 0.2.0 | MR bumping csound |
| [56](#55-and-56-gst-plugins-rs-dependencies) | rust-skia/rust-skia | skia plugin off on riscv64 | `linux/scripts/03-media/build/gstreamer/common/build-gstreamer-monorepo.sh::csound skia` | workaround | no skia plugin on riscv64 | wont-file; unchecked | n/a: nothing patched | optional issue |
| [15](#15-cerbero-dropping-the-m4-build-tool-dependency-local-only) | gstreamer/cerbero | `m4` build-tool dependency dropped | `linux/scripts/patches/cerbero/001-drop-m4-dependency.patch` | optimisation | nothing breaks; cerbero builds its own `m4` | wont-file | n/a: local choice | keep |
| [17](#17-cerbero-glib-does-not-declare-its-libiconv-dependency-on-android) | gstreamer/cerbero | glib declares libiconv on Android at every API level | `linux/scripts/03-media/build/gstreamer/android/build-android-from-source.sh::override_glib_libiconv_dep` | workaround | Android glib may fail on `undefined symbol: libiconv_open` | not-filed; main still has it | GSTREAMER_VERSION once `glib.recipe` declares the dependency | draft MR |
| [18](#18-cerbero-the-soundtouch-tarball-checksum-is-stale-fixed-upstream) | gstreamer/cerbero | soundtouch checksum re-pinned | `linux/scripts/03-media/build/gstreamer/android/build-android-from-source.sh::override_soundtouch_codeberg_checksum` | workaround | the Android build fails the soundtouch checksum | fixed-upstream; [gstreamer/cerbero#587](https://gitlab.freedesktop.org/gstreamer/cerbero/-/issues/587) closed; not in 1.29.2 | GSTREAMER_VERSION past 1.29.2 | delete after the bump |
| [19](#19-cerbero-the-pkg-config-redirect-a-withdrawn-report) | gstreamer/cerbero | pkg-config sources redirected to macports | `linux/scripts/03-media/build/gstreamer/android/build-android-from-source.sh::PKGCFG-MIRROR` | policy | nothing breaks; an availability choice | wont-file; our 404 came from a path cerbero never uses | n/a: local availability choice | drop the drafted issue |
| [57](#57-and-58-cerbero-source-hosts) | gstreamer/cerbero | spandsp fetched from the fdo mirror | `linux/scripts/03-media/build/gstreamer/android/build-android-from-source.sh::SPANDSP-MIRROR` | workaround | spandsp's host answers 403 | not-filed | GSTREAMER_VERSION once the recipe names the mirror | MR moving the URL to the mirror |
| [58](#57-and-58-cerbero-source-hosts) | gstreamer/cerbero | zbar fetched from the Wayback Machine | `linux/scripts/03-media/build/gstreamer/android/build-android-from-source.sh::ZBAR-MIRROR` | workaround | an intermittent bot check failed the zbar fetch | wont-file; the mirror copy exists and the host answers again | n/a: nothing broken upstream | test without the redirect, then drop it |

<!-- generated:patch-register.linux-gstreamer:end -->

## 5. GStreamer: the lame probe checks the header and ignores the library

`linux/scripts/patches/gstreamer/002-lame-probe-tighten.patch`, applied by
`03-media/build/gstreamer/common/patch-gstreamer-sources.sh`.

`subprojects/gst-plugins-good/ext/lame/meson.build` does:

```meson
lame_dep = cc.find_library('mp3lame', required: false)
have_lame = cc.has_header_symbol('lame/lame.h', 'lame_init')
```

`lame_dep` is looked up and then never consulted. A cross sysroot with `lame/lame.h` but no linkable
`libmp3lame` configures the plugin, which then fails at link. The fix requires both. The same "probe
the header, forget the library" shape is worth a look across the other `ext/` probes. No open MR
covers it ([`meson.build:27`](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/blob/e5a4de677023/subprojects/gst-plugins-good/ext/lame/meson.build#L27)).

```
lame: require the library, not just the header

have_lame is set from cc.has_header_symbol() alone; lame_dep is looked up and
then never consulted. On a sysroot that carries lame/lame.h but no linkable
libmp3lame the plugin is configured and fails at link.
```

## 10. GStreamer: OpenCV 5 moved symbols into new headers (fixed upstream)

`005a-opencv5-segmentation-geometry-include.patch` and
`005b-opencv5-cameracalibrate-objdetect-include.patch`. Upstream `main` carries both includes.
`gstsegmentation.cpp` guards `<opencv2/geometry.hpp>` with `CV_MAJOR_VERSION >= 5`, because OpenCV 4
lacks it. `gstcameracalibrate.cpp` includes `<opencv2/objdetect.hpp>` unguarded, because OpenCV 4 has
it. This is !12338, backported to 1.28 as !12363; 1.29.2 predates it. Drop both patches with the
GStreamer bump that carries them. To align sooner, take upstream's
guarded form: ours would break an OpenCV 4 build.

## 11. GStreamer: OpenCV 5 dropped the cascade-classifier elements (fixed upstream)

`linux/scripts/patches/gstreamer/005c-opencv5-remove-cascade-elements.patch` removes `faceblur`,
`facedetect` and `handdetect` from `ext/opencv`, because OpenCV 5 moved the cascade classifier API they
use. Upstream's OpenCV 5 port, !12338, keeps all three: on OpenCV 5 they include
`<opencv2/xobjdetect.hpp>` from opencv_contrib, which our OpenCV build has. Drop the patch with the
GStreamer bump past 1.29.2, and the three elements come back.

## 12. gst-libav: codec IDs removed from FFmpeg 8 (fixed upstream)

`006-libav-removed-codec-fallbacks.patch` defines `AV_CODEC_ID_V308`, `V408` and `V410` to `0` when
FFmpeg lacks them. Upstream `main` drops the comparisons behind `#if LIBAVCODEC_VERSION_MAJOR < 63` in
`gstavviddec.c` and `gstavvidenc.c`, beside an older `< 61` guard for `AYUV`. This is !12217, in 1.28.6 and later but not in 1.29.2. Ours is
semantically wrong, since `0` is `AV_CODEC_ID_NONE`; upstream's removes the comparison. Drop it with
the GStreamer bump that carries the guard. The Windows lane keeps the same exclusion inline
([Windows register](upstream-windows-patches.md)).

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
- **148** is upstream's own fix, [!12529](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/merge_requests/12529).

Measured on a K3 on 2026-12-25, `webrtcsink` with a 720p test picture at 30 pictures per second and 2 Mbit/s:

| Encoder | No viewer | One viewer | Four viewers |
| --- | --- | --- | --- |
| `openh264enc` | 7 % of a core | 97 % | |
| `v4l2h264enc` | 7 % of a core | 39 % | 199 % |

Every viewer got all 30 pictures. A test picture with 0.5, 2 and 6 Mbit/s asked came out at 0.52, 2.0 and
6.1 Mbit/s. A program needs access to `/dev/video8`, so its user belongs to the group `video`. Without
access the encoder does not appear, and `webrtcsink` encodes in software.

## 15. cerbero: dropping the `m4` build-tool dependency (local only)

`linux/scripts/patches/cerbero/001-drop-m4-dependency.patch`, applied by
`03-media/build/gstreamer/android/build-android-from-source.sh`, sets `deps = []` on the `autoconf`
and `libtool` build-tool recipes. Do not file it. cerbero builds its own tools on purpose, so its
output does not depend on the host. We drop the recipe because the image already has a suitable
`m4`. The upstream ask, if any, is a feature: let a build tool come from the system above a version
floor.

## 17. cerbero: glib does not declare its libiconv dependency on Android

A named `sed` in `build-android-from-source.sh` (`override_glib_libiconv_dep`, marker `CERB-ICONV`). It
restores the recipe from a backup and warns when upstream's text has moved.

`recipes/glib.recipe` declares the libiconv dependency only below Android API 28. Other Android
recipes install GNU libiconv's renaming `iconv.h` anyway, and nothing orders them against glib. When
glib configures after that header appears, it links without `-liconv` and fails on
`undefined symbol: libiconv_open`. fontconfig, libass and zbar always pull libiconv, and no MR
addresses the race ([`glib.recipe:146`](https://gitlab.freedesktop.org/gstreamer/cerbero/-/blob/7eb81b0/recipes/glib.recipe#L146)).

```
glib: declare the libiconv dependency on Android regardless of API level

glib.recipe declares the libiconv dep only below API 28, but other Android
recipes install GNU libiconv's renaming iconv.h anyway and nothing orders them
against glib. When glib configures after that header appears it picks up the
libiconv_* names but still links without -liconv, and fails with

    undefined symbol: libiconv_open

Declaring the dep unconditionally is deterministic and pulls in no new recipe.
```

## 18. cerbero: the soundtouch tarball checksum is stale (fixed upstream)

`build-android-from-source.sh` pre-fetches the soundtouch archive, hashes it and rewrites
`tarball_checksum` in the recipe when it differs. Upstream fixed it under cerbero#587 by moving the
source to the freedesktop mirror, which serves the pinned archive; 1.29.2 predates that. After the
bump our re-pin finds no Codeberg URL and does nothing, so delete it then. The table keeps the hashes
for the record.

| soundtouch 2.4.1 | sha256 |
| --- | --- |
| recipe pins | `e07abf20ce8f95850c280132e1f61ad400fc1f4011b7fac698a503de6aab6733` |
| Codeberg serves | `35d404e6e8c2ebd12fb4000da6fadd75c99e37eed2126a04721828c11c0377ec` |

## 19. cerbero: the pkg-config redirect, a withdrawn report

`build-android-from-source.sh` rewrites the pkg-config source URLs in every recipe that has them, to
`distfiles.macports.org`. The freedesktop primary answers. The redirect stays local as an
availability choice. Nothing is broken upstream: our 404 came from the flat
`src/mirror/pkg-config-0.29.2.tar.gz`, but cerbero falls back to `src/mirror/pkg-config/`, which
answers, so there is nothing to report
([`source.py:109`](https://gitlab.freedesktop.org/gstreamer/cerbero/-/blob/7eb81b0/cerbero/build/source.py#L109),
[`config.py:45`](https://gitlab.freedesktop.org/gstreamer/cerbero/-/blob/7eb81b0/cerbero/config.py#L45),
[mirror copy](https://gstreamer.freedesktop.org/src/mirror/pkg-config/pkg-config-0.29.2.tar.gz)).

## 52 to 54. GStreamer build workarounds

- 52. gst-plugins-bad's `ext/tflite/meson.build` finds TensorFlow Lite with `cc.find_library` only and
  never asks pkg-config. `_gst_tflite_symlink_for_meson` in `build-gstreamer-monorepo.sh` therefore
  links the library into the cross compiler's own library directories. Upstream should try
  `dependency()` first, in one MR with the Windows path probe
  ([`meson.build:41`](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/blob/e5a4de677023/subprojects/gst-plugins-bad/ext/tflite/meson.build#L41)).
- 53. `prebuild_gstreamer_riscv_targets` in the same script builds `gmodule-visibility.h` and the
  Graphene GIR before `meson compile` on riscv64. It looks like a missing dependency edge, but the
  reason is not written down. A riscv64 log without the prebuild shows whose edge is missing.
- 54. `setup-gstreamer.sh` pins meson 1.11.2 on riscv64 (`MESON-GI`). riscv64 forces the glib fallback, and
  meson 1.12 and later then configure glib for the build machine too. The prebuild stops with ``Can't invoke target
  `glib-2.0`: ambiguous name``. Both copies also write the same `meson-uninstalled/*.pc` files, so gst-plugins-rs
  no longer links the target's glib
  ([`pkgconfig.py:562`](https://github.com/mesonbuild/meson/blob/1.13.0/mesonbuild/modules/pkgconfig.py#L562)).

## 55 and 56. gst-plugins-rs dependencies

- 55. csound-sys 0.1.2 writes `[0i8; 64usize]` for C `char` arrays, which breaks where `char` is
  unsigned. `build-gstreamer-monorepo.sh` rewrites it to `[0; 64usize]` in the extracted crate.
  csound-sys 0.2.0 fixed it, but gst-plugins-rs still locks the old crate, and the newer csound
  crate changes its API. Ask gst-plugins-rs for the bump to csound 0.3.0
  ([`Cargo.lock:2564`](https://gitlab.freedesktop.org/gstreamer/gst-plugins-rs/-/blob/b294363/Cargo.lock#L2564)).
- 56. skia's gn build passes a clang-only `--target`, so the skia plugin is off on riscv64. Nothing
  is patched.

## 57 and 58. cerbero source hosts

`cerbero_redirect_source_host` in `build-android-from-source.sh` moves two recipe URLs:

- 57. spandsp's host, soft-switch.org, answers 403; the freedesktop mirror serves the same tarball.
  Send an MR moving the recipe there, as upstream did for soundtouch in
  [cerbero!2308](https://gitlab.freedesktop.org/gstreamer/cerbero/-/merge_requests/2308)
  ([`spandsp.recipe:10`](https://gitlab.freedesktop.org/gstreamer/cerbero/-/blob/7eb81b0/recipes/spandsp.recipe#L10)).
- 58. zbar's host sits behind an intermittent bot check, and we fetch from the Wayback Machine. The
  The fdo mirror now holds zbar with the right sha256, cerbero falls back to it, and the primary
  answers cerbero's user agent again, so test without the redirect and drop it
  ([mirror copy](https://gstreamer.freedesktop.org/src/mirror/zbar/zbar-0.23.93.tar.gz),
  [`zbar.recipe:11`](https://gitlab.freedesktop.org/gstreamer/cerbero/-/blob/7eb81b0/recipes/zbar.recipe#L11)).
