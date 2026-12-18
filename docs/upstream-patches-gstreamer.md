<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Linux upstream patches: GStreamer and cerbero

Why each GStreamer, gst-plugins-rs, cerbero and meson row of the [Linux upstream
inventory](upstreamable-patches.md) exists, with the text to send where one is ready.

GStreamer and cerbero review on `gitlab.freedesktop.org`. A new account there needs a permission
request on the wiki first, so start that early.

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
the header, forget the library" shape is worth a look across the other `ext/` probes.

```
lame: require the library, not just the header

have_lame is set from cc.has_header_symbol() alone; lame_dep is looked up and
then never consulted. On a sysroot that carries lame/lame.h but no linkable
libmp3lame the plugin is configured and fails at link.
```

## 8. gst-plugins-rs: the cargo wrapper clobbers `RUSTFLAGS` (withdrawn)

Part of `linux/scripts/patches/gstreamer/003-cargo-wrapper-cross-rust-target.patch`. Do not file it.
`cargo_wrapper.py` already folds the caller's `RUSTFLAGS` into `rust_flags` before it writes them
back, so nothing is clobbered:

```python
rust_flags = rustc_cmdline[1:] + shlex.split(env.get('RUSTFLAGS', ''))  # caller's flags
...
env['RUSTFLAGS'] = shlex_join(rust_flags)                               # written back merged
```

Our patch prepends `env['RUSTFLAGS']` to a list that already holds it, so every flag appears twice.
It is harmless, and it should leave our tree with entry 9.

## 9. gst-plugins-rs: `CARGO_BUILD_TARGET` never reaches cargo (withdrawn)

The second half of `003-cargo-wrapper-cross-rust-target.patch`, and
`004-meson-build-cargo-build-target.patch`. Do not file these either: upstream has a working
mechanism, and our build bypasses it.

`gst-plugins-rs/meson.build` forwards meson's own compiler command as `RUSTC`, and `cargo_wrapper.py`
pulls `--target <triple>` back out of it. In a meson cross build `rustc.cmd_array()` carries the
triple. Ours does not, because `cross-meson.sh` writes `rust = '<wrapper script>'`, a wrapper that
adds `--target` inside itself. Meson accepts a list for a binary, so
`rust = ['<rustc>', '--target', '<triple>']` puts the triple where upstream looks. Do that, confirm the
cross target, then delete `003` and `004`.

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
([measured](linux-cross-failures.md#the-core-registry-blacklists-libgstvalidatessimso)).

```
validate: ssim: do not fail plugin init outside gst-validate

Validate plugins live under <libdir>/gstreamer-1.0/validate, which the core
registry scans too. Returning FALSE when gst-validate is not initialized makes
every core registry blacklist libgstvalidatessim.so. Return TRUE without
registering anything, as the gapplication plugin does; gst-validate's own
registry still loads and initializes it.
```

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
`undefined symbol: libiconv_open`.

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
answers, so there is nothing to report.

## 52 to 54. GStreamer build workarounds

- 52. gst-plugins-bad's `ext/tflite/meson.build` finds TensorFlow Lite with `cc.find_library` only and
  never asks pkg-config. `_gst_tflite_symlink_for_meson` in `build-gstreamer-monorepo.sh` therefore
  links the library into the cross compiler's own library directories. Upstream should try
  `dependency()` first.
- 53. `prebuild_gstreamer_riscv_targets` in the same script builds `gmodule-visibility.h` and the
  Graphene GIR before `meson compile` on riscv64. It looks like a missing dependency edge, but the
  reason is not written down. Reproduce it before filing anything.
- 54. `setup-gstreamer.sh` pins meson 1.11.2 on riscv64 (`MESON-GI`), because meson 1.12 cannot
  resolve gobject-introspection's `subproject('glib')` in the cross build. meson PR #16297, in
  1.13.0rc3, repairs such build-machine subprojects; re-test the cross build without the pin.

## 55 and 56. gst-plugins-rs dependencies

- 55. csound-sys 0.1.2 writes `[0i8; 64usize]` for C `char` arrays, which breaks where `char` is
  unsigned. `build-gstreamer-monorepo.sh` rewrites it to `[0; 64usize]` in the extracted crate.
  csound-sys 0.2.0 fixed it, but gst-plugins-rs still locks the old crate, and the newer csound
  crate changes its API. Ask gst-plugins-rs for the bump.
- 56. skia's gn build passes a clang-only `--target`, so the skia plugin is off on riscv64. Nothing
  is patched.

## 57 and 58. cerbero source hosts

`cerbero_redirect_source_host` in `build-android-from-source.sh` moves two recipe URLs:

- 57. spandsp's host, soft-switch.org, answers 403; the freedesktop mirror serves the same tarball.
  Send an MR moving the recipe there, as upstream did for soundtouch.
- 58. zbar's host sits behind an intermittent bot check, and we fetch from the Wayback Machine. The
  freedesktop mirror has no zbar; ask for a copy there.

## Verification

The verification pass checked each row below against upstream's current code. [The verdicts](upstreamable-patches.md#verification-verdicts) are defined on the Linux page.

| Row | Verdict | Why | Evidence |
| --- | --- | --- | --- |
| [5](#5-gstreamer-the-lame-probe-checks-the-header-and-ignores-the-library) | send | `have_lame` still checks only the header and ignores `lame_dep`. An obviously right one-liner; no open MR covers it. | [`meson.build:27`](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/blob/e5a4de677023/subprojects/gst-plugins-good/ext/lame/meson.build#L27) |
| [22](#22-gst-devtools-the-ssim-validate-plugin-fails-init-outside-gst-validate) | send | `gst_validate_ssim_init` still returns FALSE outside gst-validate, while the application path returns TRUE. A one-liner with no competing MR. | [`gstvalidatessim.c:755`](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/blob/e5a4de677023/subprojects/gst-devtools/validate/plugins/ssim/gstvalidatessim.c#L755) |
| [17](#17-cerbero-glib-does-not-declare-its-libiconv-dependency-on-android) | send | `glib.recipe` still declares libiconv on Android only below API 28, while fontconfig, libass and zbar always pull it. The race remains and no MR addresses it. | [`glib.recipe:146`](https://gitlab.freedesktop.org/gstreamer/cerbero/-/blob/7eb81b0/recipes/glib.recipe#L146) |
| [19](#19-cerbero-the-pkg-config-redirect-a-withdrawn-report) | skip | The cause is ours: cerbero's fallback is the namespaced `src/mirror/pkg-config/` path, which answers 200. Our 404 came from the flat path cerbero never uses; drop the drafted issue and keep the primary redirect local. | [`source.py:109`](https://gitlab.freedesktop.org/gstreamer/cerbero/-/blob/7eb81b0/cerbero/build/source.py#L109), [`config.py:45`](https://gitlab.freedesktop.org/gstreamer/cerbero/-/blob/7eb81b0/cerbero/config.py#L45), [mirror copy](https://gstreamer.freedesktop.org/src/mirror/pkg-config/pkg-config-0.29.2.tar.gz) |
| [52](#52-to-54-gstreamer-build-workarounds) | send | The tflite plugin uses only `cc.find_library`, never `dependency()`. Trying `dependency()` first is small and general; send it in one MR with the Windows path probe. | [`meson.build:41`](https://gitlab.freedesktop.org/gstreamer/gstreamer/-/blob/e5a4de677023/subprojects/gst-plugins-bad/ext/tflite/meson.build#L41) |
| [53](#52-to-54-gstreamer-build-workarounds) | unclear | Why `gmodule-visibility.h` and the Graphene GIR must be built first is not recorded. A riscv64 log without the prebuild shows whose dependency edge is missing. | [`build-gstreamer-monorepo.sh:20`](../linux/scripts/03-media/build/gstreamer/common/build-gstreamer-monorepo.sh) |
| [54](#52-to-54-gstreamer-build-workarounds) | unclear | The cause is ours to test: meson PR #16297, in 1.13.0rc3, repairs failed build-machine subprojects such as glib. Run the riscv64 cross build with 1.13.0rc3 and without the 1.11.2 pin. | [meson#16297](https://github.com/mesonbuild/meson/pull/16297), [meson#16294](https://github.com/mesonbuild/meson/issues/16294) |
| [55](#55-and-56-gst-plugins-rs-dependencies) | send | gst-plugins-rs still locks csound 0.1.8 and csound-sys 0.1.2, while csound 0.3.0 with a bindgen csound-sys 0.2.0 is on crates.io. A bump MR, with the API changes, ends our `sed`. | [`Cargo.lock:2564`](https://gitlab.freedesktop.org/gstreamer/gst-plugins-rs/-/blob/b294363/Cargo.lock#L2564) |
| [57](#57-and-58-cerbero-source-hosts) | send | soft-switch.org redirects to probellum.com and answers 403, and the fdo mirror copy has the same sha256. Pointing the URL at the mirror is the same one-liner as the merged soundtouch MR !2308. | [`spandsp.recipe:10`](https://gitlab.freedesktop.org/gstreamer/cerbero/-/blob/7eb81b0/recipes/spandsp.recipe#L10), [cerbero!2308](https://gitlab.freedesktop.org/gstreamer/cerbero/-/merge_requests/2308) |
| [58](#57-and-58-cerbero-source-hosts) | skip | The fdo mirror copy of zbar exists with the right sha256, and cerbero falls back to it. The primary URL also answers cerbero's user agent now. | [mirror copy](https://gstreamer.freedesktop.org/src/mirror/zbar/zbar-0.23.93.tar.gz), [`zbar.recipe:11`](https://gitlab.freedesktop.org/gstreamer/cerbero/-/blob/7eb81b0/recipes/zbar.recipe#L11) |
