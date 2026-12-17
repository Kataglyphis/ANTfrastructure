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
build-script hygiene. Item 4 is ours: our "native" builds are not native, so keep it local.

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
  `BUILD_ANDROID_PROJECTS=OFF`, so `android/build-android.sh` stubs it.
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

- 77. `build-litert.sh` links `tensorflow/lite` to `tflite/`, because the C API's CMake still expects
  the TensorFlow layout. Report it with entry 13.
- 78. The Samsung vendor directory is replaced by a stub. GCC 16 cross ICEs on it, and it includes a
  Samsung SDK header the repository does not ship. v2.5.0 adds `LITERT_ENABLE_SAMSUNG`; use it after
  the bump, and reduce the ICE for GCC.
- 79. The QAIRT, Samsung dispatch, NeuroPilot and LiteCore downloads carry no hash, so we branch them
  off. The `if()` anchors our scripts match are gone in v2.5.0, so re-derive them at the bump.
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

- 84. A cross `bdist_wheel` drops `torch/_C`, so `torch-build-lib.sh` injects the `_C*.so` files.
- 85. torch's `setup.py` drops `CMAKE_ARGS`, so the Python include and library reach CMake through a
  toolchain file. Without them torch turns `BUILD_PYTHON` off silently.
- 86. `iree-wheelhouse.sh` stops IREE's `setup.py` from forcing abi3 on Python 3.12 and later.
  Upstream could honour `IREE_ENABLE_PYTHON_STABLE_ABI`.
- 87. IREE is configured twice, because `iree::base` links before the libbacktrace target exists.
- 88. IREE's bytecode genrules call a bare `python3`. Nothing changes on Linux, where `PATH` has the
  right one; a drafted fix waits for the owner (`BACKLOG.md`).
- 89. A cross FindPython leaves `Python_SOABI` empty, so the IREE build passes `SKBUILD_SOABI`.

## 90 to 94. DeepStream

`05-frameworks/deepstream.sh` builds the open sources of the pinned DeepStream:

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
