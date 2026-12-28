<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Linux upstream patch evidence: ML libraries

This page holds detailed evidence for OpenCV, LiteRT and Hailo rows whose generated register table stays
on [the ML libraries page](upstream-patches-ml.md). Independent mechanisms have separate records. None
of these records is removal proof without the clean A/B named in its next action.

## OpenCV

<a id="65-to-71-opencv"></a>
### 65 to 71. OpenCV

OpenCV 5.1.0 retired entries 2, 6 and 20 with their patches (opencv#30513, opencv#29362,
opencv#29455). `build-opencv.sh` now stops on a C `<complex.h>` include before a cross configure
([failure](linux-cross-failures.md#opencv-stdcomplex-breaks-on-a-shadowed-complexh)).

- 65. `opencv-ort.sh` defines `HAVE_ONNXRUNTIME=1`, because dnn downloads ONNX Runtime even with
  `DOWNLOAD_ONNXRUNTIME=OFF`. The upstream condition and release comparison is owned by
  [WN57](upstream-windows-opencv-iree.md#wn57); keep the Linux preset at 5.1.0. Linux removal additionally
  needs clean pinned riscv64 one-ORT artifact/linkage and runtime evidence; header/package policy stays independent.
- 66. The same script removes the DirectML headers from the ORT tree it hands OpenCV.
  `FindONNX.cmake` sets `HAVE_ONNX_DML` on any OS when the header exists, and contrib's G-API then
  includes a Windows-only header.
  [opencv#31835](https://github.com/opencv/opencv/pull/31835) adds a `WIN32` guard on 5.x
  ([`FindONNX.cmake:29`](https://github.com/opencv/opencv/blob/a27e213/cmake/FindONNX.cmake#L29)).
- 67. riscv64 links `install-deps.sh`'s libpng because the bundled 1.6.57 has CVE-2026-46675. The open-5.x
  versus merged-4.x comparison is owned by [WN54](upstream-windows-opencv-iree.md#wn54). External
  `LIBPNG_VERSION=1.6.59` remains local riscv64 policy even after a bundle bump. At a carrying release, require
  clean pinned riscv64 configure/build/link and PNG artifact/linkage/version + runtime A/B; the historical RVV
  check with GCC 16.2.0 is not that proof.
- 68. Retired: OpenCV 5.1.0 with contrib links without `--allow-multiple-definition` on amd64, and
  cross-built for arm64 and riscv64 with Ubuntu's GCC.
- 69. `install-deps.sh` moves harfbuzz's `Requires.private` to `Requires`, because our consumer links
  statically without `--static`. Upstream's file is right. A host static-link A/B reproduced the reason:
  the original non-static pkg-config link failed on the missing FreeType symbol, while `--static` and
  the `Requires` rewrite linked and ran. The actual riscv64 OpenCV configure/link and runtime smoke
  remain required before removal.
- 70. OpenCV 5 always adds `samples/`, and `add_android_project` is undefined with
  `BUILD_ANDROID_PROJECTS=OFF`, so `android/build-android.sh` deletes the samples and writes a stub.
  Its current flags do not set `BUILD_ANDROID_EXAMPLES=OFF`; no clean NDK A/B proves that or another
  option can replace the stub. [opencv#31837](https://github.com/opencv/opencv/pull/31837) adds the
  guard upstream ([`CMakeLists.txt:843`](https://github.com/opencv/opencv/blob/de043f6/CMakeLists.txt#L843)).
- 71. Retired: OpenCV 5.1.0 builds for Android riscv64 with NDK 30 and the RVV HAL on.

## LiteRT pip script

<a id="13"></a>
### 13. TensorFlow checkout path and version overrides

`linux/scripts/patches/litert/001-env-var-overrides.patch`, applied through
`03-media/build/litert/litert-wheel.sh`, changes four independent things. Record 13 owns only these two:

1. `TENSORFLOW_DIR` can be overridden, and its default depth moves from `../../../..` to `../../..`.
2. `TENSORFLOW_VERSION` can be overridden, and its `grep` no longer fails when the file is absent.

Record 164 owns `EXTRA_CMAKE_FLAGS`; record 151 owns the native-flag replacement. Upstream's `../../../..`
points outside the LiteRT checkout, and `tensorflow/tf_version.bzl` does not exist in that repository.
The script still assumes a TensorFlow checkout, so `TENSORFLOW_VERSION` comes out empty.

Checked upstream: `main` and v2.5.0 still use `../../../..` and the missing file. LiteRT's maintainers
say they do not support CMake pip builds. Filed with 81 as
[LiteRT#13436](https://github.com/google-ai-edge/LiteRT/issues/13436)
([`build_pip_package_with_cmake.sh:21`](https://github.com/google-ai-edge/LiteRT/blob/e2499bc3ff/tflite/tools/pip_package/build_pip_package_with_cmake.sh#L21),
[LiteRT#5062](https://github.com/google-ai-edge/LiteRT/issues/5062)). That issue does not cover record 164.

<a id="151"></a>
### 151. Native flags are a local cross-build policy

The patch's `native` case replaces `-march=native` with `-idirafter /usr/include`, and `litert-wheel.sh`
sets the same local build flags. Our "native" wheel is a cross build, so host-native instructions and host
include selection are not upstream defaults we want. Keep this local and independent of #13436. No target
wheel ISA/include A/B has run; that proof is required before any narrowing.

<a id="164"></a>
### 164. `EXTRA_CMAKE_FLAGS` is not covered by the filed issue

The patch forwards `EXTRA_CMAKE_FLAGS`, word-split, to every CMake call, and `litert-wheel.sh` exports the
chain's arguments. [LiteRT#13436](https://github.com/google-ai-edge/LiteRT/issues/13436) covers the
checkout path, version and module naming, but never mentions this flag channel. No clean current v2.5.0
wheel configure exists without it. Capture that A/B, then file a focused issue if the configure fails.

## LiteRT build and packaging

<a id="77-to-82-litert"></a>
### 77 to 82. LiteRT

- 77. Retired: since v2.4.0 the C API build reads `tflite/` itself
  ([LiteRT commit](https://github.com/google-ai-edge/LiteRT/commit/9128db947a)), so it needs no
  `tensorflow/lite` link. The wheel step still makes one for the pip script (13), and the header link
  for consumers stays.
- 78. GCC 16 cross ICEs on the Samsung vendor code, which also includes a Samsung SDK header the
  repository does not ship. Version 2.5.0 supplies `LITERT_ENABLE_SAMSUNG=OFF`, but that switch does not
  fix the compiler ICE. Keep the disable and reduce/report the cross-GCC failure; no GCC issue has been filed.
- 79. The QAIRT, NeuroPilot and LiteCore downloads carry no hash, while the same file fetches the
  Vulkan headers with `EXPECTED_HASH`. Since v2.5.0 each sits behind its vendor switch, so we pass the
  switches off after checking that each switch still gates its download. Filed as
  [LiteRT#13437](https://github.com/google-ai-edge/LiteRT/issues/13437)
  ([how](qnn-linux.md#no-staged-sdk-upstreams-unhashed-15-gb-download),
  [`vendors/CMakeLists.txt:39`](https://github.com/google-ai-edge/LiteRT/blob/e12b78b3e4/litert/vendors/CMakeLists.txt#L39)).
- 80. The gemma3 example fetches sentencepiece v0.2.0, which lacks `<cstdint>` under clang, so the
  examples are pruned. sentencepiece v0.2.1 has it
  ([sentencepiece#1109](https://github.com/google/sentencepiece/pull/1109)). LiteRT#13434 has no saved
  reviews or comments. The local pruning is broader than that include fix; verify the fetched source and
  require clean example build/artifact/runtime A/B before removal.
- 81. The CMake pip path names the extension `_pywrap_tensorflow_*`, while its init symbol and
  importers use `_pywrap_litert_*`. `litert-wheel.sh` renames it inside the wheel. A rename PR,
  [LiteRT#4757](https://github.com/google-ai-edge/LiteRT/pull/4757), closed unmerged;
  [LiteRT#13436](https://github.com/google-ai-edge/LiteRT/issues/13436) reports it with 13.
- 82. `CMAKE_POLICY_VERSION_MINIMUM=3.5` is passed at both current configure sites for the bundled
  `neon2sse`. [LiteRT#13435](https://github.com/google-ai-edge/LiteRT/issues/13435) asks for that minimum
  for the pinned subdirectory only. The manual C API copy is record 160 and stripping is record 167.
  Removal needs clean LiteRT and C API configure A/B without the argument.

<a id="160"></a>
### 160. Manual C API copy is local packaging, not the neon2sse fix

`build-litert.sh` says some LiteRT revisions omit the C API install rule. `_tflite_c_install_and_verify`
runs the install, then unconditionally searches for and copies `libtensorflowlite_c*.so*`. A missing
library only warns. This is independent of #13435. Keep it local until a missing library is fatal and a
clean install plus consumer A/B proves what the copy still does.

<a id="167"></a>
### 167. Stripping is a local packaging control with a hidden failure

The LiteRT prefix libraries are stripped before `verify_installation`, which is the right order for
checking the shipped bytes. The call currently ends in `|| true`, so a strip failure is hidden. Keep the
policy local; the owner must make failure fatal and verify the stripped libraries before narrowing it.

## HailoRT and TAPPAS

Hailo takes reports on its community forum; GitHub issues are off for HailoRT. TAPPAS has its own upstream.

<a id="72-to-74-hailort-and-tappas"></a>
### 72 to 74. HailoRT and TAPPAS

- 72. `hailo-build-lib.sh` turns off pyhailort's forced LTO, which leaves an empty module when our
  lld links GCC LTO objects. Upstream still forces it on; suggest `check_ipo_supported` in a forum post
  ([`CMakeLists.txt:32`](https://github.com/hailo-ai/hailort/blob/e7727f7/hailort/libhailort/bindings/python/src/CMakeLists.txt#L32)).
- 73. `build-hailort.sh` widens `requires-python` past `<3.14`. This is a local interpreter-support choice,
  not a proven upstream defect: [v5.5.0 declares `>=3.10,<3.14`](https://github.com/hailo-ai/hailort/blob/v5.5.0/platform/pyproject.toml#L16)
  while our image selects Python 3.15.3, whose runtime compatibility is unproven. The existing
  [forum topic](https://community.hailo.ai/t/support-for-ubuntu-26-lts-resolute-python-3-14/19851) is one
  unrelated Python 3.14 post with zero replies, and [PR 26](https://github.com/hailo-ai/hailort/pull/26) is an
  automation version bump, not a metadata fix. Keep the sed and make no post. After record 168 supplies hashed
  backends, require clean without-sed/with-sed build, wheel artifact, target ELF/PyInit and installed
  import/runtime A/B on amd64 and arm64 before any narrowing.
- 74. Our build pre-stages externals and carries the launcher through upstream's `env -i` nested build.
  These are local offline and compiler-cache policies. The pybind11, TAPPAS and backend-supply-chain
  mechanisms formerly mixed into this row are records 157, 158, 159 and 168.

<a id="157"></a>
### 157. pyhailort needs an explicit pybind11 package

Our native `--no-build-isolation` flow installs pybind11 in site-packages, which `find_package()` does not
search. The script therefore gets `pybind11 --cmakedir` and passes `pybind11_DIR` through `CMAKE_ARGS`. This is
a local layout choice, not a proven upstream defect: [v5.5.0](https://github.com/hailo-ai/hailort/blob/v5.5.0/src/CMakeLists.txt#L67-L92)
auto-runs `cmakedir` only for cross-compilation and ends discovery with `find_package(pybind11 CONFIG REQUIRED)`;
no without-dir silent-stub fallback is shown. The empty-module mechanism belongs to record 72's forced-IPO/lld
path. Generic [pybind11#3445](https://github.com/pybind/pybind11/issues/3445) prior art does not prove HailoRT
stub behavior. Keep the explicit dir and `HAILO_PYHAILORT_IPO=off`, and make no post. After record 168 pins the backends, require a clean effective-pin build+artifact+runtime A/B in the actual
native --no-build-isolation flow, changing only `pybind11_DIR`; capture CMakeCache/configure logs, wheel
metadata/content, target ELF/PyInit and installed import/runtime on amd64 and arm64, plus a real-toolchain
cross control. Remove it only if the without-dir arm passes every gate.

<a id="158"></a>
### 158. TAPPAS Meson arguments have a separate upstream

`build_tappas` passes `-Dlibargs=`, `-Dlibxtensor=`, `-Dlibcxxopts=` and `-Dlibrapidjson=` so Meson sees
the chain headers and staged `open_source` dependencies. These arguments belong to `hailo-ai/tappas`, not
to HailoRT's pybind11 handling. No current configure without each argument has run; capture that evidence
before filing or removal.

<a id="159"></a>
### 159. TAPPAS plugin placement is our image layout

TAPPAS Meson hardcodes the system multiarch libdir. The build copies the plugin from that directory into
the image's `GST_PLUGIN_PATH` location. This is local packaging policy, not the Meson argument defect in
record 158. Keep it local and verify the registry scan and plugin load after any layout change.

<a id="168"></a>
### 168. pyhailort backend pins are an owner action

`build-hailort.sh` installs unpinned, unhashed `scikit-build-core>=0.10` and
`pybind11>=2.13.6,<3`. The canonical `PY_PYBIND11_VERSION` is 3.1.0, so the script's `<3` is not aligned
with the repository's current pin. [The Hailo page](hailo-support.md#pyhailort) already owns the open
action, and [its open questions](hailo-support.md#open-questions) require a real build. Python is 3.15.3,
but no Python 3.15 image build/import proof exists. Do not choose replacement versions in this audit:
the owner/Renovate dependency process must select compatible hashed pins, followed by a clean wheel
build and import test.
