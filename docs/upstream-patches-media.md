<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Linux upstream patches: camera, vision and ML libraries

Why each camera, vision, ML-framework and Mesa row of the [Linux upstream
inventory](upstreamable-patches.md) exists, with the text to send where one is ready.

## 4. libcamera: `apps_lib` uses libtiff but does not depend on it

`linux/scripts/patches/libcamera/001-apps-add-libtiff-dependency.patch`, applied by
`03-media/build/libcamera/build-libcamera.sh`.

One line in `src/apps/common/meson.build` adds `libtiff` to the `dependencies` of the `apps_lib`
static library. Upstream compiles `dng_writer.cpp` into `apps_lib` whenever libtiff is found, but
never declares the dependency, so a consumer of the static library fails to link. The defect does not
depend on the architecture. It is masked wherever the linker pulls libtiff in for another reason.

```
apps: add libtiff to apps_lib dependencies

apps_lib compiles dng_writer.cpp whenever libtiff is found, but does not list
libtiff in its dependencies. Linking against the static library then fails on
the TIFF* symbols. It only builds where the linker happens to pull libtiff in
for some other reason.
```

libcamera reviews on its mailing list. Confirm the bug still exists on `master` first.

## 16. libyuv: the RVV rows are clang-gated (fixed upstream)

`linux/scripts/patches/libyuv/001-rvv-build-with-gcc.patch`, applied by `build-libcamera.sh` to the
libyuv revision that libcamera's `subprojects/libyuv.wrap` pins. `row.h` enables all `HAS_*_RVV` entry
points for any RVV compiler, while `row_rvv.cc` and `scale_rvv.cc` also required `defined(__clang__)`.
A GCC build therefore referenced rows that compiled to nothing. Upstream dropped the clang gate; our
patch is that change, backported ([analysis](riscv64-rva23-baseline.md#libyuv-rvv)).

The action is a wrap bump in libcamera, not a libyuv PR. Find the commit that removed the gate, and ask
libcamera to move `subprojects/libyuv.wrap` past it:

```sh
git clone https://chromium.googlesource.com/libyuv/libyuv
git -C libyuv log --oneline 500f4565..HEAD -- source/row_rvv.cc
```

When libcamera moves it, delete our patch and the `patch_libyuv_rvv_sources` call. Keep
`verify_libyuv_rvv_rows`, which proves the rows exist wherever they come from.

## 2, 6 and 20. OpenCV (fixed upstream)

OpenCV 5.1.0 retired all three:

- 2: the FFmpeg 8 port of `AVCodec.pix_fmts` and `supported_framerates` came to `5.x` as opencv#30513.
- 6: opencv#29362 defines `MlasHGemmSupported` in the `MLAS_GEMM_ONLY` block of its MLAS trim.
- 20: opencv#29455 makes `hal_internal.cpp` include C++ `<complex>`, not C `<complex.h>`.

The `complex.h` shim for 20 is gone too. In C it only passed through, and at 5.1.0 no module
source includes C `<complex.h>`: LAPACK's `lapack.h` takes C++ `<complex>`. Instead,
`build-opencv.sh` scans the module trees before a cross configure and stops on such an include
([failure](linux-cross-failures.md#opencv-stdcomplex-breaks-on-a-shadowed-complexh)).

## 13. LiteRT: the pip build script hardcodes what a cross build must override

`linux/scripts/patches/litert/001-env-var-overrides.patch`, applied through
`03-media/build/litert/litert-wheel.sh`. It changes
`tflite/tools/pip_package/build_pip_package_with_cmake.sh` in four ways:

1. `TENSORFLOW_DIR` can be overridden, and its default depth moves from `../../../..` to `../../..`.
2. `TENSORFLOW_VERSION` can be overridden, and its `grep` no longer fails when the file is absent.
3. `EXTRA_CMAKE_FLAGS` reaches every `cmake` call.
4. The `native` case replaces `-march=native` with `-idirafter /usr/include`.

Upstream's `../../../..` points outside the LiteRT checkout, and the file it reads,
`tensorflow/tf_version.bzl`, does not exist in the LiteRT repository. The script still assumes a
TensorFlow checkout, so `TENSORFLOW_VERSION` comes out empty. Items 1 and 2 are a bug report, and 3 is
build-script hygiene. Item 4 is ours: our "native" builds are not native, so keep it local. LiteRT's
maintainers say they do not support CMake pip builds
([#5062](https://github.com/google-ai-edge/LiteRT/issues/5062)).

`002-tensorflow-headers-pybind11-lib.patch` adds `pybind11_lib.h` to the header list in
`Findtensorflow_headers.cmake`. Since v2.5.0 the CMake build fetches single TensorFlow headers,
and the list lacks the one `interpreter_wrapper_pybind11.cc` includes. The Bazel shim,
`third_party/tensorflow_shim.bzl`, fetches it at the same hash and asks to keep both lists in sync.
Send it.

```
pip build script still assumes the in-tree TensorFlow layout

tflite/tools/pip_package/build_pip_package_with_cmake.sh sets
    TENSORFLOW_DIR="${SCRIPT_DIR}/../../../.."
which points outside the checkout, and then reads
    "${TENSORFLOW_DIR}/tensorflow/tf_version.bzl"
which does not exist anywhere in this repository. TENSORFLOW_VERSION ends up
empty and the version arithmetic below it silently works on nothing.

It would also help cross builds if TENSORFLOW_DIR, TENSORFLOW_VERSION and the
cmake flags could be overridden from the environment instead of being computed
unconditionally. Happy to send a patch for either part.
```

## 14. torchvision: `setup.py` cannot be pointed at a staged torch

`linux/scripts/patches/torchvision/001-torch-staging-paths.patch`, applied by
`05-frameworks/torch/build-app-wheelhouse.sh`. It adds `TORCHVISION_TORCH_STAGING`, which
monkey-patches `torch.utils.cpp_extension.include_paths` and `library_paths` to a staged torch tree.

The need is real; the mechanism is not upstreamable. torchvision will not merge a `setup.py` that
reassigns another package's functions. Open an issue for the underlying ask, "build against a torch
that is not the importable one", and let them design the knob. Do not lead with this diff.

## 59 and 60. libcamera warning waivers

`build-libcamera.sh` sets `-Wno-error=array-bounds` on the native GCC 16 build (59), a likely false
positive on the shared `std::mutex` teardown and logger path, and `-Dwerror=false` on the cross build
(60), which is wider. Capture both diagnostics. If 59 reproduces standalone, it is a GCC report.

## 61 to 63. FFmpeg

- 61. `build-ffmpeg.sh` passes `-U__USE_TIME_BITS64`, with a comment about Clang. FFmpeg now builds
  with GCC, and glibc's `features-time64.h` sets the macro again after the command line. Prove it is
  dead, then delete it.
- 62. riscv64 links with `-Wl,-z,notext`: FFmpeg's RVV assembly uses absolute relocations, which need
  text relocations in a shared library. Capture the link error and report it.
- 63. `configure` requires `libonnxruntime` and `libtensorflow` with a bare `require`, not
  `require_pkg_config`. `ffmpeg-dnn-backends.sh` passes the paths through `--extra-*`.

## 64. libvpl: `CXX_LIB` is never set

`CMakeLists.txt` writes `CXX_LIB` into `vpl.pc` but never sets it, so a static link misses
`-lstdc++`. `build-libvpl.sh` passes `-DCXX_LIB=-lstdc++`. intel/libvpl#197 reports it with the same
workaround.

## 65 to 71. OpenCV

- 65. `opencv-ort.sh` defines `HAVE_ONNXRUNTIME=1`, because dnn downloads ONNX Runtime even with
  `DOWNLOAD_ONNXRUNTIME=OFF`. opencv#31339 fixed the condition after 5.1.0.
- 66. The same script removes the DirectML headers from the ORT tree it hands OpenCV.
  `FindONNX.cmake` sets `HAVE_ONNX_DML` on any OS when the header exists, and contrib's G-API then
  includes a Windows-only header. Gate it on `WIN32`.
- 67. OpenCV's vendored libpng stops at a failed RVV check under GCC 16, so riscv64 uses
  `install-deps.sh`'s libpng. Capture the configure log; `-DPNG_RISCV_RVV=off` may be enough.
- 68. `build-opencv.sh` links with `--allow-multiple-definition` for duplicate vendored symbols; which
  ones is not recorded.
- 69. `install-deps.sh` moves harfbuzz's `Requires.private` to `Requires`, because our consumer links
  statically without `--static`. Upstream's file is right.
- 70. OpenCV 5 always adds `samples/`, and `add_android_project` is undefined with
  `BUILD_ANDROID_PROJECTS=OFF`, so `android/build-android.sh` stubs it. The local fix is
  `-DBUILD_ANDROID_EXAMPLES=OFF` instead of the stub.
- 71. The Android riscv64 build turns the RVV HAL off: the NDK's clang rejects a by-copy lambda capture
  of sizeless RVV types. Reduce it to tell an OpenCV bug from a clang one.

## 72 to 74. HailoRT and TAPPAS

Hailo takes reports on its community forum; GitHub issues are off.

- 72. `hailo-build-lib.sh` turns off pyhailort's forced LTO, which leaves an empty module when our
  lld links GCC LTO objects. `check_ipo_supported` upstream would help.
- 73. `build-hailort.sh` widens `requires-python` past `<3.14`.
- 74. Our build also pre-stages the externals, carries the launcher through upstream's `env -i`
  nested build, passes `pybind11_DIR` (without it a stub module is built) and copies the TAPPAS plugin
  out of a hard-coded multiarch libdir. Each is a possible request.

## 75 and 76. Arm NN and Compute Library

`linux/scripts/patches/armnn/001-quote-source-group-name.patch` quotes the group name in
`cmake/Utils.cmake`'s `source_group`, which CMake 4.5 rejects when empty. Arm NN reviews on Gerrit.
`build-armnn.sh` also sets `-Wno-array-bounds`, and the Compute Library builds with `Werror=0` (76).

## 77 to 82. LiteRT

- 77. `build-litert.sh` links `tensorflow/lite` to `tflite/`. v2.5.0's C API CMake no longer needs
  it, but the header install and the pip path still read the TensorFlow layout. Report it with entry 13.
- 78. GCC 16 cross ICEs on the Samsung vendor code, which also includes a Samsung SDK header the
  repository does not ship. Since v2.5.0 both lanes pass `LITERT_ENABLE_SAMSUNG=OFF` instead of
  stubbing the directory. Reduce the ICE for GCC.
- 79. The QAIRT, NeuroPilot and LiteCore downloads carry no hash. Since v2.5.0 each sits behind its
  vendor switch, so we pass the switches off instead of patching the `if()` lines, after checking
  that each switch still gates its download ([how](qnn-linux.md#no-staged-sdk-upstreams-unhashed-15-gb-download)).
- 80. The gemma3 example fetches sentencepiece v0.2.0, which lacks `<cstdint>` under clang, so the
  examples are pruned. sentencepiece v0.2.3 has it.
- 81. The CMake pip path names the extension `_pywrap_tensorflow_*`, while its init symbol and
  importers use `_pywrap_litert_*`. `litert-wheel.sh` renames it inside the wheel.
- 82. A fallback copy of the C API library, `CMAKE_POLICY_VERSION_MINIMUM=3.5` and
  `-Wno-c2y-extensions` for the bundled benchmark library. Record which dependency needs each.

## 83. vvdec

`install-vvdec.sh` sets `-Wno-error=unused-but-set-variable` and `-Wno-error=maybe-uninitialized`,
seen under GCC 16 with RVV on, and `-Wl,--allow-shlib-undefined`, which is unexplained. Capture both.

## 84 to 89. PyTorch, IREE and CMake

IREE requires a DCO sign-off on every commit.

- 84. Removed in #922: PyTorch 2.15.0 names `torch/_C` from the target's SOABI. `torch-build-lib.sh`
  now fails a wheel without its tagged `_C` instead of injecting one.
- 85. `setup.py` no longer drops `CMAKE_ARGS`, so #922 moved the host protoc there. The Python include
  and library stay in the shared toolchain file, which IREE reads too. Without them torch still turns
  `BUILD_PYTHON` off with only a warning, so both torch passes fail on `BUILD_PYTHON:BOOL=OFF`.
- 86. `iree-wheelhouse.sh` stops IREE's `setup.py` from forcing abi3 on Python 3.12 and later.
  Upstream could honour `IREE_ENABLE_PYTHON_STABLE_ABI`.
- 87. IREE is configured twice, because `iree::base` links before the libbacktrace target exists.
- 88. IREE's bytecode genrules call a bare `python3`. Nothing changes on Linux, where `PATH` has the
  right one; a drafted fix waits for the owner (`BACKLOG.md`).
- 89. A cross FindPython leaves `Python_SOABI` empty, so the IREE build passes `SKBUILD_SOABI`. That
  is intended without a target interpreter, so the fix is ours: pass `-DPython_SOABI`.

## 90 to 94. DeepStream

`05-frameworks/deepstream.sh` builds the open sources of the pinned DeepStream. Their upstream is
[NVIDIA/DeepStream](https://github.com/NVIDIA/DeepStream), not deepstream_reference_apps:

- 90. It replaces the literal `gcc` in `dsexample_lib/Makefile` with `$(CC)`. v9.2.0 still has it.
- 91. A force-included header and `-Wno-error=non-c-typedef-for-linkage` cover sources that miss
  `<cstdint>` and `<algorithm>` under GCC 16.
- 92. Helper libraries move out of `gst-plugins/`, because the registry scan loads and unloads them
  and crashes.
- 93. `NVCC_CFLAGS` replaces gst-nvvideotestsrc's hard-coded `/usr/include/gstreamer-1.0`.
- 94. `linux/Dockerfile.package` sets `USE_NEW_NVSTREAMMUX=yes`, because the legacy mux fails on
  GStreamer 1.28 and later.

## 95. Mesa: lavapipe's BVH sort needs 8-lane subgroups

`linux/Dockerfile.package` sets `LP_NATIVE_VECTOR_WIDTH=256`, because lavapipe's BVH radix sort
assumes 8 lanes and llvmpipe has 4 on arm64 and riscv64. Mesa ebcfbe60 deletes that sort; 26.3 carries
it. The image's Mesa is Ubuntu's, so the line goes when Ubuntu ships 26.3. Entry 29 is its side effect.

## 96 to 98. Flet and python-build-standalone

- 96. The Flet template patch adds `onlyIf` to `downloadDistArchive_` and `downloadDartBridge_`,
  because serious_python revalidates its download on every build.
- 97. `flet-build-shim.py` replaces Flet's fixed Flutter, JDK and API pins and forces an offline
  `pub get`: our offline policy.
- 98. `python-app-bundle.sh` scrubs the `/tools/deps/lib` run path from Tcl and Tk.
  astral-sh/python-build-standalone#805 tracks it.

## Verification

The verification pass checked each row below against upstream's current code. [The verdicts](upstreamable-patches.md#verification-verdicts) are defined on the Linux page.

| Row | Verdict | Why | Evidence |
| --- | --- | --- | --- |
| [4](#4-libcamera-apps_lib-uses-libtiff-but-does-not-depend-on-it) | send | `apps_lib` builds `dng_writer.cpp` when libtiff is found but still does not list libtiff, nor libevent, in `dependencies`. Correct one-liner; nothing competing on patchwork. | [`meson.build:18`](https://git.libcamera.org/libcamera/libcamera.git/tree/src/apps/common/meson.build?id=8b48f90#n18) |
| [13](#13-litert-the-pip-build-script-hardcodes-what-a-cross-build-must-override) | send | The script still uses `../../../..` and the missing `tensorflow/tf_version.bzl` on `main` and v2.5.0. LiteRT maintainers say they do not support CMake pip builds (#5062), so odds are medium; send with 81. | [`build_pip_package_with_cmake.sh:21`](https://github.com/google-ai-edge/LiteRT/blob/e2499bc3ff/tflite/tools/pip_package/build_pip_package_with_cmake.sh#L21), [LiteRT#5062](https://github.com/google-ai-edge/LiteRT/issues/5062) |
| [14](#14-torchvision-setuppy-cannot-be-pointed-at-a-staged-torch) | skip | torchvision still imports torch in `setup.py` and has no switch for an outside torch. The request is narrow to cross builds and needs a redesign upstream is unlikely to make. | [vision `setup.py:15`](https://github.com/pytorch/vision/blob/4174d08e4/setup.py#L15) |
| [59](#59-and-60-libcamera-warning-waivers) | unclear | Probably a GCC 16 false positive, but without a captured diagnostic and a minimal repro neither libcamera nor GCC is the proven owner. | [`build-libcamera.sh:162`](../linux/scripts/03-media/build/libcamera/build-libcamera.sh) |
| [60](#59-and-60-libcamera-warning-waivers) | unclear | The cross warnings behind `-Dwerror=false` are not captured. Log the cross build without the waiver first. | [`build-libcamera.sh:190`](../linux/scripts/03-media/build/libcamera/build-libcamera.sh) |
| [62](#61-to-63-ffmpeg) | unclear | Upstream's RVV assembly addresses with `lla` and puts absolute tables in `.data.rel.ro`, so no text relocation shows. Capture the real link error without `-z,notext`. | [`asm.S:73`](https://github.com/FFmpeg/FFmpeg/blob/351935ff3dc0/libavutil/riscv/asm.S#L73), [`h264dsp_rvv.S:165`](https://github.com/FFmpeg/FFmpeg/blob/351935ff3dc0/libavcodec/riscv/h264dsp_rvv.S#L165) |
| [63](#61-to-63-ffmpeg) | filed | FFmpeg PR #26495 moves libonnxruntime to pkg-config and is open. Comment or test there instead of a PR of our own. | [FFmpeg#26495](https://code.ffmpeg.org/FFmpeg/FFmpeg/pulls/26495) |
| [64](#64-libvpl-cxx_lib-is-never-set) | filed | Issue #197 describes the missing `-lstdc++` in `vpl.pc` and is open with no PR. A small PR citing #197 is cheap. | [libvpl#197](https://github.com/intel/libvpl/issues/197) |
| [66](#65-to-71-opencv) | send | FindONNX sets `HAVE_ONNX_DML` on every platform once the DML header is in the ORT tree. A `WIN32` guard is a one-liner for 4.x and 5.x. | [`FindONNX.cmake:29`](https://github.com/opencv/opencv/blob/a27e213/cmake/FindONNX.cmake#L29) |
| [67](#65-to-71-opencv) | unclear | The riscv64 RVV check of the vendored libpng 1.6.57 cannot be assigned to OpenCV's wrapper or libpng without a captured configure log. | [`CMakeLists.txt:201`](https://github.com/opencv/opencv/blob/de043f6/3rdparty/libpng/CMakeLists.txt#L201) |
| [68](#65-to-71-opencv) | unclear | Which vendored symbols are duplicated is not recorded. Without a linker log there is nothing to say about upstream. | [`build-opencv.sh`](../linux/scripts/03-media/build/opencv/build-opencv.sh) |
| [70](#65-to-71-opencv) | send | With `BUILD_JAVA=OFF` the Android SDK detection never loads, yet `BUILD_ANDROID_EXAMPLES` is on and `samples/android` calls `add_android_project`. A small guard upstream; the local fix is `-DBUILD_ANDROID_EXAMPLES=OFF` instead of the stub. | [`CMakeLists.txt:843`](https://github.com/opencv/opencv/blob/de043f6/CMakeLists.txt#L843), [`samples/CMakeLists.txt:44`](https://github.com/opencv/opencv/blob/de043f6/samples/CMakeLists.txt#L44) |
| [71](#65-to-71-opencv) | unclear | Whether NDK clang or OpenCV is at fault needs a reduced repro of the RVV lambda capture. | [`build-android.sh`](../linux/scripts/03-media/build/opencv/android/build-android.sh) |
| [72](#72-to-74-hailort-and-tappas) | send | pyhailort still forces `CMAKE_INTERPROCEDURAL_OPTIMIZATION` on, which leaves an empty module with lld. Hailo takes reports on its forum only: post it there with a `check_ipo_supported` suggestion. | [hailort `CMakeLists.txt:32`](https://github.com/hailo-ai/hailort/blob/e7727f7/hailort/libhailort/bindings/python/src/CMakeLists.txt#L32) |
| [73](#72-to-74-hailort-and-tappas) | filed | `requires-python` is still `<3.14`, and a Hailo forum thread already asks for 3.14. Hailo takes reports on its forum only: add our finding to that thread. | [Hailo forum thread](https://community.hailo.ai/t/support-for-ubuntu-26-lts-resolute-python-3-14/19851), [`pyproject.toml:16`](https://github.com/hailo-ai/hailort/blob/e7727f7/hailort/libhailort/bindings/python/platform/pyproject.toml#L16) |
| [75](#75-and-76-arm-nn-and-compute-library) | send | `cmake/Utils.cmake` still calls `source_group` unquoted on `main` and v26.12. A general one-line fix with no issue; only the Gerrit setup costs time. | [armnn `Utils.cmake:12`](https://github.com/ARM-software/armnn/blob/7f59c936b/cmake/Utils.cmake#L12) |
| [76](#75-and-76-arm-nn-and-compute-library) | unclear | The same GCC 16 array-bounds error in Arm NN (#824) went away with a GCC update. First build without the two waivers to see whether a warning remains. | [armnn#824](https://github.com/ARM-software/armnn/issues/824) |
| [77](#77-to-82-litert) | fixed | Since v2.4.0 `tflite/c/CMakeLists.txt` builds from `CMAKE_CURRENT_LIST_DIR/..`, so v2.5.0's C API build needs no symlink. The header link for consumers is separate. | [`CMakeLists.txt:21`](https://github.com/google-ai-edge/LiteRT/blob/e12b78b3e4/tflite/c/CMakeLists.txt#L21), [LiteRT commit](https://github.com/google-ai-edge/LiteRT/commit/9128db947a) |
| [79](#77-to-82-litert) | send | The QAIRT, LiteCore and NeuroPilot downloads still have no hash, while the same file fetches the Vulkan headers with `EXPECTED_HASH`. Small, security-relevant, with a template in place. | [`vendors/CMakeLists.txt:39`](https://github.com/google-ai-edge/LiteRT/blob/e12b78b3e4/litert/vendors/CMakeLists.txt#L39), [`:405`](https://github.com/google-ai-edge/LiteRT/blob/e12b78b3e4/litert/vendors/CMakeLists.txt#L405) |
| [80](#77-to-82-litert) | send | The gemma3 example still fetches sentencepiece v0.2.0, which lacks `<cstdint>` until v0.2.1 (#1109). A URL and hash bump is trivial, at little gain since we prune the examples. | [`CMakeLists.txt:27`](https://github.com/google-ai-edge/LiteRT/blob/e2499bc3ff/tensor/examples/gemma3/CMakeLists.txt#L27), [sentencepiece#1109](https://github.com/google/sentencepiece/pull/1109) |
| [81](#77-to-82-litert) | send | The CMake target is still `_pywrap_tensorflow_interpreter_wrapper`, while the module expects `_pywrap_litert_interpreter_wrapper`; rename PR #4757 closed unmerged. Send with 13, though maintainers do not support CMake pip builds. | [`tflite/CMakeLists.txt:782`](https://github.com/google-ai-edge/LiteRT/blob/e2499bc3ff/tflite/CMakeLists.txt#L782), [`interpreter_wrapper_pybind11.cc:32`](https://github.com/google-ai-edge/LiteRT/blob/e2499bc3ff/tflite/python/interpreter_wrapper/interpreter_wrapper_pybind11.cc#L32), [LiteRT#4757](https://github.com/google-ai-edge/LiteRT/pull/4757) |
| [82](#77-to-82-litert) | unclear | No culprit is assigned to the three workarounds; candidates in v2.5.0 are google_benchmark v1.7.0 and FP16's old CMake minimum. A v2.5.0 build without them, with a log, decides. | [`Findgoogle_benchmark.cmake:25`](https://github.com/google-ai-edge/LiteRT/blob/e12b78b3e4/tflite/tools/cmake/modules/Findgoogle_benchmark.cmake#L25) |
| [83](#83-vvdec) | unclear | vvdec defaults to `-Werror` and no issue covers GCC 16 or RVV, but the warning and `--allow-shlib-undefined` are unexplained without a riscv64 GCC 16 log. Locally `-DVVDEC_ENABLE_WERROR=OFF` suffices. | [vvdec `CMakeLists.txt:251`](https://github.com/fraunhoferhhi/vvdec/blob/2122006afa/CMakeLists.txt#L251) |
| [84](#84-to-89-pytorch-iree-and-cmake) | fixed | Since the move to scikit-build-core PyTorch sets `Python_SOABI` in a cross build itself, so `_C` is no longer dropped. In v2.15.0; our injection becomes a no-op. | [pytorch#189388](https://github.com/pytorch/pytorch/pull/189388) |
| [85](#84-to-89-pytorch-iree-and-cmake) | fixed | `setup.py` is a shim since v2.14.0, and scikit-build-core reads `CMAKE_ARGS`. Only the silent `BUILD_PYTHON` switch-off, with a warning, remains. | [pytorch commit](https://github.com/pytorch/pytorch/commit/0fd154363), [`Dependencies.cmake:867`](https://github.com/pytorch/pytorch/blob/635941d81/cmake/Dependencies.cmake#L867) |
| [86](#84-to-89-pytorch-iree-and-cmake) | send | On Windows `cpXYt-win_amd64` never matches `^cpython-[0-9]+t`, so CMake turns abi3 on for free-threaded too. A small general fix; IREE requires a DCO sign-off. | [iree `CMakeLists.txt:808`](https://github.com/iree-org/iree/blob/fa45ae416ca5d7d333ea965b14a063324845db89/CMakeLists.txt#L808-L817) |
| [87](#84-to-89-pytorch-iree-and-cmake) | send | The top-level `CMakeLists.txt` adds `runtime` before `libbacktrace`, so the target is empty on the first configure. Moving one line fixes it; IREE requires a DCO sign-off. | [iree `CMakeLists.txt:1230`](https://github.com/iree-org/iree/blob/fa45ae416ca5d7d333ea965b14a063324845db89/CMakeLists.txt#L1230) |
| [88](#84-to-89-pytorch-iree-and-cmake) | send | Genrules still call a bare `python3`, and `iree_genrule.cmake` does not substitute `Python3_EXECUTABLE`. Breaks on Windows, easy to fix centrally; IREE requires a DCO sign-off. | [iree `CMakeLists.txt:22`](https://github.com/iree-org/iree/blob/fa45ae416ca5d7d333ea965b14a063324845db89/runtime/src/iree/vm/bytecode/isa/CMakeLists.txt#L22), [`iree_genrule.cmake:36`](https://github.com/iree-org/iree/blob/fa45ae416ca5d7d333ea965b14a063324845db89/build_tools/cmake/iree_genrule.cmake#L36) |
| [89](#84-to-89-pytorch-iree-and-cmake) | skip | The cause is ours: without a target interpreter FindPython reads `SOABI` from `python-config` and keeps a preset `Python_SOABI`. Pass `-DPython_SOABI` instead of `SKBUILD_SOABI`. | [`Support.cmake:4265`](https://gitlab.kitware.com/cmake/cmake/-/blob/1b90ca28/Modules/FindPython/Support.cmake#L4265), [`Support.cmake:583`](https://gitlab.kitware.com/cmake/cmake/-/blob/1b90ca28/Modules/FindPython/Support.cmake#L583) |
| [90](#90-to-94-deepstream) | send | The upstream is NVIDIA/DeepStream, not deepstream_reference_apps. `dsexample_lib/Makefile` still calls a literal `gcc` on `main` and `develop`; one line to `$(CC)`, no open issue. | [DeepStream `Makefile:17`](https://github.com/NVIDIA/DeepStream/blob/2a77198/src/gst-plugins/gst-dsexample/dsexample_lib/Makefile#L17) |
| [91](#90-to-94-deepstream) | unclear | We force-include the headers globally, so the affected sources are unknown. A GCC 16 build without the force-include lists them for an issue against NVIDIA/DeepStream. | [`deepstream.sh:334`](../linux/scripts/05-frameworks/deepstream.sh) |
| [92](#90-to-94-deepstream) | send | In NVIDIA/DeepStream the helper libraries still install into `lib/gst-plugins`, where the registry scan loads them. A bug issue is cheap and general. | [DeepStream `Makefile:48`](https://github.com/NVIDIA/DeepStream/blob/2a77198/src/gst-plugins/gst-nvdspreprocess/nvdspreprocess_lib/Makefile#L48) |
| [93](#90-to-94-deepstream) | send | NVIDIA/DeepStream's `gst-nvvideotestsrc/Makefile` still hard-codes `-I/usr/include/gstreamer-1.0`. A `pkg-config` call is a small general fix. | [DeepStream `Makefile:52`](https://github.com/NVIDIA/DeepStream/blob/2a77198/src/gst-plugins/gst-nvvideotestsrc/Makefile#L52) |
| [94](#90-to-94-deepstream) | send | The legacy mux is now source in NVIDIA/DeepStream and reads `in_info.data` after `gst_buffer_unmap`, which is NULL from GStreamer 1.28. Swapping two lines fixes it; no issue exists. | [DeepStream `gstnvstreammux.cpp:804`](https://github.com/NVIDIA/DeepStream/blob/2a77198/src/gst-plugins/gst-nvmultistream/gstnvstreammux.cpp#L804-L806) |
| [96](#96-to-98-flet-and-python-build-standalone) | skip | serious_python revalidates by ETag on purpose, so republished tarballs arrive (#208), and the download plugin skips the check under `--offline`. Our `onlyIf` is an offline special case. | [`build.gradle.kts:241`](https://github.com/flet-dev/serious-python/blob/f1ae40bd50/src/serious_python_android/android/build.gradle.kts#L241), [serious-python#208](https://github.com/flet-dev/serious-python/pull/208), [gradle-download-task#33](https://github.com/michel-kraemer/gradle-download-task/issues/33) |
