<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Linux upstream patch evidence: ML libraries

This page holds detailed evidence for OpenCV, LiteRT, Hailo and IREE rows whose generated register table stays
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

<a id="170"></a>
### 170. LiteRT's cpuinfo has the L2 fault too

`tflite/tools/cmake/modules/cpuinfo.cmake` fetches cpuinfo `783a616b`, whose two walks over the cores disagree as
[record 141](upstream-patches-onnxruntime.md#141-cpuinfo-an-l2-cache-that-only-sysfs-knows) tells.
`linux/scripts/patches/litert/003-cpuinfo-l2-count.patch` gives that module a patch step and brings the same change to
the source. `build-litert.sh` applies it for the libraries and the wheel, `litert/android/build-android.sh` for Android.

- `UPDATE_DISCONNECTED` keeps a second configure from applying the change again; the commit is fixed anyway.
- `find_program(... patch REQUIRED)` stops the configure where the tool is missing.

`test-litert-cpuinfo-l2-count.sh` configures the pinned module without and with the patch, and holds the change
identical to ONNX Runtime's. The real module fetched and patched the real source in `:latest`, as a clone and as an
archive. Not checked: an app with LiteRT on the emulator.

## HailoRT and TAPPAS

Hailo takes reports on its community forum; GitHub issues are off for HailoRT. TAPPAS has its own upstream.

<a id="72-to-74-hailort-and-tappas"></a>
### 72 to 74. HailoRT and TAPPAS

- 72. `hailo-build-lib.sh` turns off pyhailort's forced LTO, which leaves an empty module when our
  lld links GCC LTO objects. Upstream still forces it on; suggest `check_ipo_supported` in a forum post
  ([`CMakeLists.txt:32`](https://github.com/hailo-ai/hailort/blob/e7727f7/hailort/libhailort/bindings/python/src/CMakeLists.txt#L32)).
- 73. `build-hailort.sh` widens `requires-python` past `<3.14`. This is a local interpreter-support choice,
  not a proven upstream defect: [v5.5.0 declares `>=3.10,<3.14`](https://github.com/hailo-ai/hailort/blob/v5.5.0/platform/pyproject.toml#L16)
  and our image has 3.15. Without the sed, pip refuses to build the wheel. With it, the module builds and
  imports on amd64; arm64 is unchecked. The existing
  [forum topic](https://community.hailo.ai/t/support-for-ubuntu-26-lts-resolute-python-3-14/19851) is one
  unrelated Python 3.14 post with zero replies, and [PR 26](https://github.com/hailo-ai/hailort/pull/26) is an
  automation version bump, not a metadata fix. Keep the sed and make no post.
- 74. Our build pre-stages externals and carries the launcher through upstream's `env -i` nested build.
  These are local offline and compiler-cache policies. The TAPPAS mechanisms formerly mixed into this row
  are records 158 and 159. Record 157 (`pybind11_DIR`) is gone: scikit-build-core gives CMake
  site-packages, and the wheel is the same, byte for byte, without the option. Record 168 is gone because
  [the backend is pinned](hailo-support.md#pyhailort).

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

## TVM

<!-- generated:patch-register.shared-tvm:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [179](#179) | apache/tvm-ffi | NumPy 2.6 scalars stay Python numbers | `shared/upstream/tvm-ffi/patches/0001-numpy-2.6-scalars-are-no-tensors.patch`, `linux/scripts/05-frameworks/tvm.sh::patch_tvm_ffi`, `windows/scripts/build/Build-TvmFromSource.ps1::Invoke-TvmFfiSourcePatch` | required | with NumPy 2.6 a scalar reaches TVM as a tensor, and compiling a model fails | filed; [apache/tvm-ffi#994](https://github.com/apache/tvm-ffi/issues/994) open; another author's fix, ported to the tvm-ffi commit that TVM_COMMIT pins | TVM_COMMIT once its tvm-ffi has #994 | drop the patch when it no longer applies because the fix is in |

<!-- generated:patch-register.shared-tvm:end -->

<a id="179"></a>
### 179. NumPy 2.6 scalars reach TVM as tensors

NumPy 2.6 gives its scalars `__dlpack__`. tvm-ffi takes whatever has that method for a tensor, so `np.int64(3)` arrives as a
`Tensor`. Compiling a one-layer ONNX model then stops with ``calling `ir.Range` ... Expected `Optional<ir.Expr>` but got
`ffi.Tensor` ``. [tvm-ffi#994](https://github.com/apache/tvm-ffi/pull/994) converts
scalars before it looks for the method. One of its hunks does not fit the tvm-ffi commit that `TVM_COMMIT` pins, so ours is a port.
Upstream's 26 NumPy tests pass with 2.6.0 on that commit, and the same model compiles.

`git apply` skips a patch without a word in a folder that is no checkout of its own, so both lanes look for `.git` first.

## IREE

<a id="86-to-89-iree-and-cmake"></a>
### 86 to 89. IREE and CMake

IREE requires a DCO sign-off on every commit. PyTorch entries 84 and 85 are retired: PyTorch 2.15.0
sets `Python_SOABI` in a cross build and reads `CMAKE_ARGS` itself.

- 86. `iree-wheelhouse.sh` stops IREE's `setup.py` from forcing abi3 on Python 3.12 and later. `main`
  now exempts free-threaded builds there. On Windows `cpXYt-win_amd64` never matches
  `^cpython-[0-9]+t` either, which [iree#25537](https://github.com/iree-org/iree/pull/25537) fixes
  ([`CMakeLists.txt:808`](https://github.com/iree-org/iree/blob/fa45ae416ca5d7d333ea965b14a063324845db89/CMakeLists.txt#L808-L817)).
  [iree#25544](https://github.com/iree-org/iree/pull/25544) makes `setup.py` honour the switch. It is merged, but in no
  release or pre-release yet. Our rewrite is
  called unconditionally, so it changes GIL as well as free-threaded packaging. No paired A/B has run;
  retirement needs clean configure, build and import proofs for both.
- 87. IREE is configured twice, because the top-level `CMakeLists.txt` adds `runtime` before
  `libbacktrace`, so the target is empty on the first configure. Another author's
  [iree#25526](https://github.com/iree-org/iree/pull/25526) is merged, but in no release yet
  ([`CMakeLists.txt:1230`](https://github.com/iree-org/iree/blob/fa45ae416ca5d7d333ea965b14a063324845db89/CMakeLists.txt#L1230)).
- 88. IREE's bytecode genrules call a bare `python3`. Nothing changes on Linux, where `PATH` has the
  right one; the Windows register carries the edit.
- 89. Earlier notes blamed CMake 4.4.5's cross FindPython for an empty `Python_SOABI`. Current CMake
  4.5.2/4.5.1 and IREE 3.15.0 have no clean with/without `SKBUILD_SOABI` A/B, so that categorical
  explanation is not current-pin proof. Keep the explicit free-threaded suffix while capturing
  configure, build and import evidence; then assign the owning project or drop the flag if green.

<a id="172-to-178-iree-in-the-browser"></a>
### 172 to 178. IREE in the browser

`linux/scripts/patches/iree/apply-iree-patches.sh` puts the first four into the browser runtime and all five into the amd64
compiler. Its `dawn` mode puts 178 into the compiler's Dawn checkout. The proof is the DEIM detector in Chrome against ONNX Runtime, on IREE 3.15.0.

- 172. IREE compiles a value known only at run time, such as an offset, to WGSL's `immediate` address space. Chrome refuses
  it: `use of variable address space 'immediate' requires the immediate_address_space language feature`.
  [iree#25285](https://github.com/iree-org/iree/pull/25285) uses a uniform buffer instead. Without it 42 of the detector's
  shaders do not compile.
- 173. WGSL has no `erf`, so a GELU does not compile (`failed to legalize operation 'math.erf'`).
  [iree#25211](https://github.com/iree-org/iree/pull/25211) expands it.
- 174. The threaded CPU driver asserts 8-byte pointers in its command layout, so it does not compile for wasm32. IREE's futex
  also blocks a worker in a way that keeps Emscripten from loading a new kernel into it. The patch pads the pointers and
  calls Emscripten's futex.
- 175. torch-mlir's GridSample reads past the image for a sample at the border, so the detector answered differently on every
  run. [torch-mlir#4944](https://github.com/llvm/torch-mlir/pull/4944) fixes it, and
  [iree#25511](https://github.com/iree-org/iree/pull/25511) takes that into IREE.
- 176. On `webgpu-spirv`, IREE merges a softmax with the transpose after it and computes wrong values. The compile tool turns
  the pass off with `--iree-global-opt-propagate-transposes=false`. The same operations are right on CPU and Vulkan with
  IREE 3.16.0rc20261231, with and without the pass; its Windows package has no WebGPU target.
- 177. The WebGPU queue takes a host-memory file for a file descriptor, so uploads and readbacks copy nothing and every
  result is zero, with no error. [iree#25194](https://github.com/iree-org/iree/pull/25194) copies the bytes.
- 178. Tint, Dawn's shader compiler, builds with `-pedantic-errors`. In C++20 GCC 16 then refuses its generated tables:
  `call to non-'constexpr' function 'bool tint::core::intrinsic::MatchVec(...)'`. The patch turns that one diagnostic off.
  [Dawn's change 311035](https://dawn-review.googlesource.com/c/dawn/+/311035) makes the functions `constexpr`: with GCC 16.2
  all six tables of its main compile without the patch, and none of the three tried from the Dawn that IREE takes does.

[iree#25573](https://github.com/iree-org/iree/pull/25573) is left out on purpose: on 3.15.0 it breaks depthwise convolutions.
[iree#25247](https://github.com/iree-org/iree/pull/25247) and [iree#25264](https://github.com/iree-org/iree/pull/25264) are
compiler changes that make no difference to the detector.
