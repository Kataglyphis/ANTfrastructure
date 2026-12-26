<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Linux upstream patches: OpenCV, HailoRT, Arm NN, LiteRT, PyTorch and IREE

Why each vision and ML-framework row of the [Linux upstream inventory](upstreamable-patches.md)
exists, with the text to send where one is ready. Camera, codec, DeepStream, Mesa and Flet rows are on
[the media page](upstream-patches-media.md).

## Register

<!-- generated:patch-register.linux-ml:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [13](#13-litert-the-pip-build-script-hardcodes-what-a-cross-build-must-override) | google-ai-edge/LiteRT | pip script takes path, version and flag overrides | `linux/scripts/patches/litert/001-env-var-overrides.patch`, `linux/scripts/03-media/build/litert/litert-wheel.sh::001-env-var-overrides.patch` | required | a cross wheel build reads an empty TENSORFLOW_VERSION and ignores our flags | filed; [google-ai-edge/LiteRT#13436](https://github.com/google-ai-edge/LiteRT/issues/13436) open; CMake pip builds are unsupported upstream | LITERT_VERSION once the pip script stops assuming a TensorFlow checkout | PR once the issue is answered |
| [126](#126-litert-the-cmake-header-list-lacks-pybind11_libh) | google-ai-edge/LiteRT | pybind11_lib.h added to the CMake header list | `linux/scripts/patches/litert/002-tensorflow-headers-pybind11-lib.patch`, `linux/scripts/03-media/build/litert/litert-wheel.sh::002-tensorflow-headers-pybind11-lib.patch` | required | the CMake wheel fails to compile interpreter_wrapper_pybind11.cc | filed; [google-ai-edge/LiteRT#13371](https://github.com/google-ai-edge/LiteRT/issues/13371) open; our PR | LITERT_VERSION at the first release with LiteRT PR 13371 | follow #13371 |
| [14](#14-torchvision-setuppy-cannot-be-pointed-at-a-staged-torch) | pytorch/vision | setup.py can point at a staged torch | `linux/scripts/patches/torchvision/001-torch-staging-paths.patch`, `linux/scripts/05-frameworks/torch/build-app-wheelhouse.sh::TORCHVISION_TORCH_STAGING` | workaround | torchvision builds against the importable host torch, not the target one | wont-file; the mechanism is not upstreamable | n/a: local cross-build mechanism | keep local; at most a feature request |
| [65](#65-to-71-opencv) | opencv/opencv | HAVE_ONNXRUNTIME preset to skip dnn's ORT download | `linux/scripts/03-media/build/opencv/opencv-ort.sh::-DHAVE_ONNXRUNTIME=1` | workaround | dnn downloads a second ONNX Runtime despite DOWNLOAD_ONNXRUNTIME=OFF | fixed-upstream; [opencv/opencv#31339](https://github.com/opencv/opencv/issues/31339) merged; not in 5.1.0 | OPENCV_VERSION 5.2.0 or later | drop after 5.2.0, with its critical-fixes pair |
| [66](#65-to-71-opencv) | opencv/opencv | DirectML headers removed from the ORT tree OpenCV sees | `linux/scripts/03-media/build/opencv/opencv-ort.sh::core/providers/dml` | workaround | G-API includes a Windows-only DML header and fails on Linux | filed; [opencv/opencv#31835](https://github.com/opencv/opencv/issues/31835) open; the requested change is pushed; one approval | OPENCV_VERSION at a release gating DML on WIN32 | wait for the second review |
| [67](#65-to-71-opencv) | opencv/opencv | riscv64 uses an external libpng | `linux/scripts/03-media/build/opencv/build-opencv.sh::_ota_riscv64_png` | policy | the vendored libpng 1.6.57 has CVE-2026-46675 | fixed-upstream; [opencv/opencv#31381](https://github.com/opencv/opencv/issues/31381) merged; 1.6.59 is on 4.x, 5.x bundles 1.6.57; the RVV check passes with GCC 16.2.0 | OPENCV_VERSION at a release bundling libpng 1.6.59 | drop it at that release |
| [69](#65-to-71-opencv) | harfbuzz/harfbuzz | harfbuzz.pc Requires.private moved to Requires | `linux/scripts/03-media/build/opencv/install-deps.sh::Requires, not Requires.private` | policy | our static link without --static misses libfreetype | wont-file; upstream's file is right | n/a: our static-link layout, never retires | keep local |
| [70](#65-to-71-opencv) | opencv/opencv | add_android_project stubbed for the Android build | `linux/scripts/03-media/build/opencv/android/build-android.sh::add_android_project` | workaround | the Android configure adds `samples/` by default and fails on the undefined add_android_project | filed; [opencv/opencv#31837](https://github.com/opencv/opencv/issues/31837) open; approved; found by reading, no NDK build | OPENCV_VERSION at a release guarding samples/android | wait for the merge; `-DBUILD_ANDROID_EXAMPLES=OFF` could replace the stub |
| [72](#72-to-74-hailort-and-tappas) | hailo-ai/hailort | pyhailort's forced LTO turned off | `linux/scripts/03-media/build/hailo/hailo-build-lib.sh::hailo_pyhailort_ipo` | workaround | lld links GCC LTO objects into an empty module | not-filed; forum only; GitHub issues are off | HAILORT_VERSION at a release that checks IPO support | forum post suggesting check_ipo_supported |
| [73](#72-to-74-hailort-and-tappas) | hailo-ai/hailort | requires-python widened past <3.14 | `linux/scripts/03-media/build/hailo/build-hailort.sh::requires-python` | workaround | pip refuses the wheel on the image's Python | filed; [https://community.hailo.ai/t/support-for-ubuntu-26-lts-resolute-python-3-14/19851](https://community.hailo.ai/t/support-for-ubuntu-26-lts-resolute-python-3-14/19851) open; someone else's forum thread | HAILORT_VERSION at a release allowing Python 3.15 | add our finding to the forum thread |
| [74](#72-to-74-hailort-and-tappas) | hailo-ai/hailort | externals staged, launcher through env -i, pybind11_DIR, TAPPAS libdir | `linux/scripts/03-media/build/hailo/build-hailort.sh::pybind11_DIR`, `linux/scripts/03-media/build/hailo/hailo-build-lib.sh::_HAILO_CLEAN_ENV_CHANNEL`, `linux/scripts/03-media/build/hailo/build-hailort.sh::build_tappas` | workaround | the nested build loses the compiler cache, externals are cloned at configure time, and pybind11 is not found | wont-file; optional forum posts | n/a: local offline and cache layout | optional forum posts |
| [75](#75-and-76-arm-nn-and-compute-library) | ARM-software/armnn | source_group name quoted | `linux/scripts/patches/armnn/001-quote-source-group-name.patch`, `linux/scripts/03-media/build/armnn/build-armnn.sh::001-quote-source-group-name.patch` | required | CMake 4.5 rejects the empty source_group name at configure | filed; [ARM-software/armnn#832](https://github.com/ARM-software/armnn/issues/832) open; #832, by another author, quotes the same line | ARMNN_VERSION at a release quoting the name | wait for #832 |
| [76](#75-and-76-arm-nn-and-compute-library) | ARM-software/ComputeLibrary | `Werror=0` for the Compute Library | `linux/scripts/03-media/build/armnn/build-arm-compute-library.sh::Werror=0` | workaround | GCC 16 `-Wmaybe-uninitialized` in libstdc++ `std_function.h` fails `-Werror` | not-filed; 56 warnings, all at one `std_function.h` line | n/a: no owner until reduced | reduce it, then report it to GCC |
| [78](#77-to-82-litert) | google-ai-edge/LiteRT | Samsung vendor code switched off | `linux/scripts/03-media/build/litert/build-litert.sh::LITERT_ENABLE_SAMSUNG` | workaround | cross GCC 16 ICEs on the Samsung vendor code | fixed-upstream; v2.5.0 gates it; the GCC ICE is unreported | n/a: upstream's own switch; the GCC ICE has no fix yet | reduce the ICE for GCC |
| [79](#77-to-82-litert) | google-ai-edge/LiteRT | unhashed vendor SDK downloads switched off | `linux/scripts/03-media/build/litert/build-litert.sh::litert_vendor_fetch_args` | policy | the build would fetch vendor SDKs without a hash | filed; [google-ai-edge/LiteRT#13437](https://github.com/google-ai-edge/LiteRT/issues/13437) open | LITERT_VERSION at a release hashing the vendor downloads | PR once the issue is answered |
| [80](#77-to-82-litert) | google-ai-edge/LiteRT | tensor examples pruned | `linux/scripts/03-media/build/litert/android/litert-tensor-examples.sh::litert_prune_tensor_examples` | workaround | the gemma3 example fails under clang on sentencepiece v0.2.0 | filed; [google-ai-edge/LiteRT#13434](https://github.com/google-ai-edge/LiteRT/issues/13434) open | LITERT_VERSION at a release fetching sentencepiece v0.2.1 or later | address review feedback |
| [81](#77-to-82-litert) | google-ai-edge/LiteRT | pywrap extension renamed inside the wheel | `linux/scripts/03-media/build/litert/litert-wheel.sh::_litert_fix_pywrap_ext_name` | workaround | the extension cannot be imported under its init symbol | filed; [google-ai-edge/LiteRT#4757](https://github.com/google-ai-edge/LiteRT/issues/4757) closed, [google-ai-edge/LiteRT#13436](https://github.com/google-ai-edge/LiteRT/issues/13436) open; an earlier rename PR closed unmerged | LITERT_VERSION at a release naming the target _pywrap_litert | PR once the issue is answered |
| [82](#77-to-82-litert) | google-ai-edge/LiteRT | C API library copy, policy minimum | `linux/scripts/03-media/build/litert/build-litert.sh::libtensorflowlite_c*.so*`, `linux/scripts/03-media/build/litert/build-litert.sh::CMAKE_POLICY_VERSION_MINIMUM` | workaround | the bundled neon2sse fails CMake 4 | filed; [google-ai-edge/LiteRT#13435](https://github.com/google-ai-edge/LiteRT/issues/13435) open; the policy minimum; the C API copy is our packaging | LITERT_VERSION at the first release with the neon2sse fix | address review feedback |
| [86](#86-to-89-iree-and-cmake) | iree-org/iree | setup.py's forced abi3 defeated | `linux/scripts/05-frameworks/torch/iree-wheelhouse.sh::_iree_patch_setup_py_abi3` | workaround | the free-threaded wheel is tagged abi3 and will not load | filed; [iree-org/iree#25544](https://github.com/iree-org/iree/issues/25544) open; the requested rework is pushed | IREE_VERSION at a release honouring IREE_ENABLE_PYTHON_STABLE_ABI | wait for the second review |
| [87](#86-to-89-iree-and-cmake) | iree-org/iree | configured twice for libbacktrace | `linux/scripts/05-frameworks/torch/iree-wheelhouse.sh::libbacktrace` | workaround | the first configure links an empty libbacktrace target | filed; [iree-org/iree#25526](https://github.com/iree-org/iree/issues/25526) open; another author's PR | IREE_VERSION at a release adding libbacktrace first | drop the second configure once it merges |
| [89](#86-to-89-iree-and-cmake) | Kitware/CMake | SKBUILD_SOABI passed to the cross IREE build | `linux/scripts/05-frameworks/torch/iree-wheelhouse.sh::SKBUILD_SOABI` | workaround | nanobind keeps the GIL suffix for the free-threaded build | wont-file; the cause is ours | n/a: CMake overwrites `Python_SOABI` in a cross build, so nanobind needs SKBUILD_SOABI | keep |
| [142](#142-pytorch-amds-header-blanks-__noinline__) | ROCm/rocm-systems | the ROCm torch builds without HIP's blank `__noinline__` | `linux/scripts/05-frameworks/torch/build-torch-rocm-wheels.sh::rocm_header_keeps_noinline` | workaround | GCC 16's `<format>` fails in 42 files of torch | filed; [ROCm/rocm-systems#9897](https://github.com/ROCm/rocm-systems/issues/9897) open, [ROCm/rocm-systems#12596](https://github.com/ROCm/rocm-systems/issues/12596) open; by other authors | ROCM_VERSION at the first release with #12596 | follow #12596 |
| [143](#143-to-145-llamacpp-on-spacemits-ai-cores) | ggml-org/llama.cpp | faster attention with longer texts on the A100 cores | `linux/scripts/patches/llama-cpp/001-spacemit-attention-longer-texts.patch` | workaround | reading a question after 2048 tokens is about 30 % slower with Qwen3 4B | filed; [ggml-org/llama.cpp#32194](https://github.com/ggml-org/llama.cpp/issues/32194) open; by another author | LLAMA_CPP_SPACEMIT_COMMIT at a commit with #32194 | refresh the patch from #32194's head, then wait for the merge |
| [144](#143-to-145-llamacpp-on-spacemits-ai-cores) | ggml-org/llama.cpp | every row's maximum set in the A100 attention | `linux/scripts/patches/llama-cpp/002-spacemit-attention-row-maxima.patch` | required | wrong answers from the A100 attention code | filed; [ggml-org/llama.cpp#35658](https://github.com/ggml-org/llama.cpp/issues/35658) open; by another author | LLAMA_CPP_SPACEMIT_COMMIT at a commit with #35658 | wait for #35658 |
| [145](#143-to-145-llamacpp-on-spacemits-ai-cores) | ggml-org/llama.cpp | `vfwmadot` written as its word | `linux/scripts/patches/llama-cpp/003-spacemit-vfwmadot-word.patch` | required | clang 23.1.7 rejects the bare `vfwmadot` that patch 143 uses | filed; [ggml-org/llama.cpp#32194](https://github.com/ggml-org/llama.cpp/issues/32194) open; fixed in the PR on 2026-12-25 | LLAMA_CPP_SPACEMIT_COMMIT at a commit with #32194; earlier if patch 143 is refreshed from it | refresh 143, build riscv64, delete this one |
| [149](linux-amd-wsl.md#the-rebuilt-librocdxg) | ROCm/rocm-systems | librocdxg maps system memory on every GPU, not the first adapter only | `linux/scripts/patches/rocdxg/001-map-system-memory-on-every-gpu.patch` | required | under WSL a card beside processor graphics hangs at its first copy | fixed-upstream; [ROCm/rocm-systems#13442](https://github.com/ROCm/rocm-systems/issues/13442) merged; not in ROCm 10.2 | ROCM_VERSION 10.3 or later | check the release for the fix, then drop the step and its pins |

<!-- generated:patch-register.linux-ml:end -->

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

Checked upstream: `main` and v2.5.0 still use `../../../..` and the missing file. LiteRT's maintainers
say they do not support CMake pip builds, so the odds are medium. Filed with 81 as [LiteRT#13436](https://github.com/google-ai-edge/LiteRT/issues/13436)
([`build_pip_package_with_cmake.sh:21`](https://github.com/google-ai-edge/LiteRT/blob/e2499bc3ff/tflite/tools/pip_package/build_pip_package_with_cmake.sh#L21),
[LiteRT#5062](https://github.com/google-ai-edge/LiteRT/issues/5062)).

## 126. LiteRT: the CMake header list lacks `pybind11_lib.h`

`002-tensorflow-headers-pybind11-lib.patch` adds `pybind11_lib.h` to the header list in
`Findtensorflow_headers.cmake`. Since v2.5.0 the CMake build fetches single TensorFlow headers,
and the list lacks the one `interpreter_wrapper_pybind11.cc` includes. The Bazel shim,
`third_party/tensorflow_shim.bzl`, fetches it at the same hash and asks to keep both lists in sync.
It is filed as [LiteRT#13371](https://github.com/google-ai-edge/LiteRT/pull/13371)
([failure](linux-cross-failures.md#litert-wheel-tensorflowpythonlibcorepybind11_libh-file-not-found)).

## 14. torchvision: `setup.py` cannot be pointed at a staged torch

`linux/scripts/patches/torchvision/001-torch-staging-paths.patch`, applied by
`05-frameworks/torch/build-app-wheelhouse.sh`. It adds `TORCHVISION_TORCH_STAGING`, which
monkey-patches `torch.utils.cpp_extension.include_paths` and `library_paths` to a staged torch tree.

The need is real; the mechanism is not upstreamable. torchvision will not merge a `setup.py` that
reassigns another package's functions. Checked upstream: `setup.py` still imports torch and has no
switch for an outside torch. The request is narrow to cross builds, so keep the patch local
([vision `setup.py:15`](https://github.com/pytorch/vision/blob/4174d08e4/setup.py#L15)).

## 65 to 71. OpenCV

OpenCV 5.1.0 retired entries 2, 6 and 20 with their patches (opencv#30513, opencv#29362,
opencv#29455). `build-opencv.sh` now stops on a C `<complex.h>` include before a cross configure
([failure](linux-cross-failures.md#opencv-stdcomplex-breaks-on-a-shadowed-complexh)).

- 65. `opencv-ort.sh` defines `HAVE_ONNXRUNTIME=1`, because dnn downloads ONNX Runtime even with
  `DOWNLOAD_ONNXRUNTIME=OFF`. opencv#31339 fixed the condition after 5.1.0.
- 66. The same script removes the DirectML headers from the ORT tree it hands OpenCV.
  `FindONNX.cmake` sets `HAVE_ONNX_DML` on any OS when the header exists, and contrib's G-API then
  includes a Windows-only header.
  [opencv#31835](https://github.com/opencv/opencv/pull/31835) adds a `WIN32` guard on 5.x
  ([`FindONNX.cmake:29`](https://github.com/opencv/opencv/blob/a27e213/cmake/FindONNX.cmake#L29)).
- 67. riscv64 links `install-deps.sh`'s libpng: OpenCV 5.x bundles 1.6.57, which has CVE-2026-46675. The RVV check
  that first forced this passes with GCC 16.2.0; 4.x has the bump
  ([opencv#31381](https://github.com/opencv/opencv/pull/31381)).
- 68. Retired: OpenCV 5.1.0 with contrib links without `--allow-multiple-definition` on amd64, and
  cross-built for arm64 and riscv64 with Ubuntu's GCC.
- 69. `install-deps.sh` moves harfbuzz's `Requires.private` to `Requires`, because our consumer links
  statically without `--static`. Upstream's file is right.
- 70. OpenCV 5 always adds `samples/`, and `add_android_project` is undefined with
  `BUILD_ANDROID_PROJECTS=OFF`, so `android/build-android.sh` stubs it. With `BUILD_JAVA=OFF` the SDK
  detection never loads, yet `BUILD_ANDROID_EXAMPLES` stays on. The local fix is
  `-DBUILD_ANDROID_EXAMPLES=OFF` instead of the stub;
  [opencv#31837](https://github.com/opencv/opencv/pull/31837) adds the guard upstream
  ([`CMakeLists.txt:843`](https://github.com/opencv/opencv/blob/de043f6/CMakeLists.txt#L843)).
- 71. Retired: OpenCV 5.1.0 builds for Android riscv64 with NDK 30 and the RVV HAL on.

## 72 to 74. HailoRT and TAPPAS

Hailo takes reports on its community forum; GitHub issues are off.

- 72. `hailo-build-lib.sh` turns off pyhailort's forced LTO, which leaves an empty module when our
  lld links GCC LTO objects. Upstream still forces it on; suggest `check_ipo_supported` in a forum post
  ([`CMakeLists.txt:32`](https://github.com/hailo-ai/hailort/blob/e7727f7/hailort/libhailort/bindings/python/src/CMakeLists.txt#L32)).
- 73. `build-hailort.sh` widens `requires-python` past `<3.14`. A
  [forum thread](https://community.hailo.ai/t/support-for-ubuntu-26-lts-resolute-python-3-14/19851)
  already asks for 3.14; add our finding there.
- 74. Our build also pre-stages the externals, carries the launcher through upstream's `env -i`
  nested build, passes `pybind11_DIR` (without it a stub module is built) and copies the TAPPAS plugin
  out of a hard-coded multiarch libdir. Each is a possible request.

## 75 and 76. Arm NN and Compute Library

`linux/scripts/patches/armnn/001-quote-source-group-name.patch` quotes the group name in
`cmake/Utils.cmake`'s `source_group`, which CMake 4.5 rejects when empty. `main` and v26.12 still
call it unquoted ([`Utils.cmake:12`](https://github.com/ARM-software/armnn/blob/7f59c936b/cmake/Utils.cmake#L12)).
[armnn#832](https://github.com/ARM-software/armnn/pull/832), by another author, fixes the same line,
so nothing of ours is filed.

The Compute Library builds with `Werror=0` (76): GCC 16.2.0 raises `-Wmaybe-uninitialized` inside
libstdc++'s `std_function.h`, which its `-Werror` turns into errors.

## 77 to 82. LiteRT

- 77. Retired: since v2.4.0 the C API build reads `tflite/` itself
  ([LiteRT commit](https://github.com/google-ai-edge/LiteRT/commit/9128db947a)), so it needs no
  `tensorflow/lite` link. The wheel step still makes one for the pip script (13), and the header link
  for consumers stays.
- 78. GCC 16 cross ICEs on the Samsung vendor code, which also includes a Samsung SDK header the
  repository does not ship. Since v2.5.0 both lanes pass `LITERT_ENABLE_SAMSUNG=OFF` instead of
  stubbing the directory. Reduce the ICE for GCC.
- 79. The QAIRT, NeuroPilot and LiteCore downloads carry no hash, while the same file fetches the
  Vulkan headers with `EXPECTED_HASH`. Since v2.5.0 each sits behind its vendor switch, so we pass the
  switches off, after checking that each switch still gates its download. Filed as
  [LiteRT#13437](https://github.com/google-ai-edge/LiteRT/issues/13437)
  ([how](qnn-linux.md#no-staged-sdk-upstreams-unhashed-15-gb-download),
  [`vendors/CMakeLists.txt:39`](https://github.com/google-ai-edge/LiteRT/blob/e12b78b3e4/litert/vendors/CMakeLists.txt#L39)).
- 80. The gemma3 example fetches sentencepiece v0.2.0, which lacks `<cstdint>` under clang, so the
  examples are pruned. sentencepiece v0.2.1 has it
  ([sentencepiece#1109](https://github.com/google/sentencepiece/pull/1109)).
- 81. The CMake pip path names the extension `_pywrap_tensorflow_*`, while its init symbol and
  importers use `_pywrap_litert_*`. `litert-wheel.sh` renames it inside the wheel. A rename PR,
  [LiteRT#4757](https://github.com/google-ai-edge/LiteRT/pull/4757), closed unmerged; [LiteRT#13436](https://github.com/google-ai-edge/LiteRT/issues/13436) reports it with 13.
- 82. A fallback copy of the C API library, and `CMAKE_POLICY_VERSION_MINIMUM=3.5` for the bundled
  `neon2sse`. The `c2y` waiver is retired: v2.5.0 builds without a `c2y` diagnostic.

## 86 to 89. IREE and CMake

IREE requires a DCO sign-off on every commit. PyTorch entries 84 and 85 are retired: PyTorch 2.15.0
sets `Python_SOABI` in a cross build and reads `CMAKE_ARGS` itself.

- 86. `iree-wheelhouse.sh` stops IREE's `setup.py` from forcing abi3 on Python 3.12 and later. `main`
  now exempts free-threaded builds there. On Windows `cpXYt-win_amd64` never matches
  `^cpython-[0-9]+t` either, which [iree#25537](https://github.com/iree-org/iree/pull/25537) fixes
  ([`CMakeLists.txt:808`](https://github.com/iree-org/iree/blob/fa45ae416ca5d7d333ea965b14a063324845db89/CMakeLists.txt#L808-L817)).
  [iree#25544](https://github.com/iree-org/iree/pull/25544) makes `setup.py` honour the switch. Its review asks for one
  normalised ON/OFF flag, because CMake accepts more false values than the patch reads.
- 87. IREE is configured twice, because the top-level `CMakeLists.txt` adds `runtime` before
  `libbacktrace`, so the target is empty on the first configure. Another author's PR,
  [iree#25526](https://github.com/iree-org/iree/pull/25526), fixes it
  ([`CMakeLists.txt:1230`](https://github.com/iree-org/iree/blob/fa45ae416ca5d7d333ea965b14a063324845db89/CMakeLists.txt#L1230)).
- 88. IREE's bytecode genrules call a bare `python3`. Nothing changes on Linux, where `PATH` has the
  right one; the Windows register carries the edit.
- 89. A cross FindPython leaves `Python_SOABI` empty, so the IREE build passes `SKBUILD_SOABI`. CMake
  also overwrites a `-DPython_SOABI` from outside, so that one does not help
  ([`Support.cmake:4265`](https://gitlab.kitware.com/cmake/cmake/-/blob/1b90ca28/Modules/FindPython/Support.cmake#L4265)).

## 142. PyTorch: AMD's header blanks `__noinline__`

HIP's `host_defines.h` defines `__noinline__` as nothing for every compiler but HIP clang. GCC 16's
`<format>` contains `[[__gnu__::__noinline__]]`, so C++20 code that includes a HIP header before
`<chrono>` or `<format>` fails with `expected an identifier for the attribute name`. torch 2.15 does so in
42 files. `rocm_header_keeps_noinline` turns the line into a comment, in torch's build stage only, and
stops the build when a ROCm bump no longer has the line.

The image ships AMD's header as it is. Code built there includes `<format>` first, and `<stacktrace>` too in C++23.
[rocm-systems#9897](https://github.com/ROCm/rocm-systems/issues/9897) reports it, and
[rocm-systems#12596](https://github.com/ROCm/rocm-systems/pull/12596) drops the line from the header.

## 143 to 145. llama.cpp on SpacemiT's AI cores

`03-media/build/llama-cpp/build-llama-cpp.sh` applies three patches from `linux/scripts/patches/llama-cpp`, in this order:

- **143**, `001-spacemit-attention-longer-texts.patch`: the change of
  [llama.cpp#32194](https://github.com/ggml-org/llama.cpp/pull/32194) to `ggml/src/ggml-cpu/spacemit`. The agent stays
  fast when a long text precedes the question. By another author.
- **144**, `002-spacemit-attention-row-maxima.patch`: `float M[QLEN] = { -INFINITY }` sets only the first row's
  maximum; the other rows start at 0. [llama.cpp#35658](https://github.com/ggml-org/llama.cpp/pull/35658), by another
  author, fixes the same line.
- **145**, `003-spacemit-vfwmadot-word.patch`: patch 143 uses the instruction `vfwmadot`, which clang 23.1.7
  rejects under that name. The patch writes the instruction as its 32-bit word.
