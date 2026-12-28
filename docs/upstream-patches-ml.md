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
| [13](upstream-patches-ml-evidence.md#13) | google-ai-edge/LiteRT | TensorFlow checkout path and version overridable in the pip script | `linux/scripts/patches/litert/001-env-var-overrides.patch::TENSORFLOW_DIR`, `linux/scripts/patches/litert/001-env-var-overrides.patch::TENSORFLOW_VERSION`, `linux/scripts/03-media/build/litert/litert-wheel.sh::TENSORFLOW_DIR`, `linux/scripts/03-media/build/litert/litert-wheel.sh::TENSORFLOW_VERSION` | required | a cross wheel reads an empty TENSORFLOW_VERSION from a nonexistent checkout | filed; [google-ai-edge/LiteRT#13436](https://github.com/google-ai-edge/LiteRT/issues/13436) open; #13436 covers these checkout/version overrides and module naming; native flags and EXTRA_CMAKE_FLAGS are split to 151 and 164 | LITERT_VERSION once the pip script stops assuming a TensorFlow checkout | follow #13436; keep 151 and 164 independent of its retirement |
| [151](upstream-patches-ml-evidence.md#151) | google-ai-edge/LiteRT | native pip build uses the target include path instead of -march=native | `linux/scripts/patches/litert/001-env-var-overrides.patch::BUILD_FLAGS=${BUILD_FLAGS:-"-idirafter /usr/include`, `linux/scripts/03-media/build/litert/litert-wheel.sh::local litert_build_flags="-idirafter /usr/include"` | policy | a cross wheel must not emit host-native instructions or lose the target include path | wont-file; local cross-build ISA/include policy; independent of #13436 | n/a: local cross-build policy | keep local; A/B the actual target wheel and its ISA before considering narrowing |
| [164](upstream-patches-ml-evidence.md#164) | google-ai-edge/LiteRT | EXTRA_CMAKE_FLAGS reaches every pip-script CMake call | `linux/scripts/patches/litert/001-env-var-overrides.patch::EXTRA_CMAKE_FLAGS`, `linux/scripts/03-media/build/litert/litert-wheel.sh::EXTRA_CMAKE_FLAGS` | workaround | the cross configure cannot receive the chain's required CMake arguments | not-filed; #13436 does not mention EXTRA_CMAKE_FLAGS; no current without-flags wheel A/B exists | n/a: no current-pin failure captured | capture a clean current wheel configure with and without the flags, then file a focused LiteRT issue if it fails |
| [126](#126-litert-the-cmake-header-list-lacks-pybind11_libh) | google-ai-edge/LiteRT | pybind11_lib.h added to the CMake header list | `linux/scripts/patches/litert/002-tensorflow-headers-pybind11-lib.patch`, `linux/scripts/03-media/build/litert/litert-wheel.sh::002-tensorflow-headers-pybind11-lib.patch` | required | the CMake wheel fails to compile interpreter_wrapper_pybind11.cc | filed; [google-ai-edge/LiteRT#13371](https://github.com/google-ai-edge/LiteRT/issues/13371) open; our PR | LITERT_VERSION at the first release with LiteRT PR 13371 | follow #13371 |
| [14](#14-torchvision-setuppy-cannot-be-pointed-at-a-staged-torch) | pytorch/vision | setup.py can point at a staged torch | `linux/scripts/patches/torchvision/001-torch-staging-paths.patch`, `linux/scripts/05-frameworks/torch/build-app-wheelhouse.sh::TORCHVISION_TORCH_STAGING` | workaround | torchvision builds against the importable host torch, not the target one | wont-file; the mechanism is not upstreamable | n/a: local cross-build mechanism | keep local; at most a feature request |
| [65](upstream-patches-ml-evidence.md#65-to-71-opencv) | opencv/opencv | HAVE_ONNXRUNTIME preset to skip dnn's ORT download | `linux/scripts/03-media/build/opencv/opencv-ort.sh::-DHAVE_ONNXRUNTIME=1` | workaround | dnn downloads a second ONNX Runtime despite DOWNLOAD_ONNXRUNTIME=OFF | fixed-upstream; [opencv/opencv#31339](https://github.com/opencv/opencv/issues/31339) merged; merged on 5.x but not in 5.1.0, which still tests NOT HAVE_ONNXRUNTIME; WN57 tracks the Windows preset | OPENCV_VERSION at the first 5.x release verified to contain #31339 | keep at 5.1.0; at a verified containing release, drop only this preset after clean pinned build + one-ORT artifact/linkage + runtime A/B; coordinate WN57 |
| [66](upstream-patches-ml-evidence.md#65-to-71-opencv) | opencv/opencv | DirectML headers removed from the ORT tree OpenCV sees | `linux/scripts/03-media/build/opencv/opencv-ort.sh::core/providers/dml` | workaround | G-API includes a Windows-only DML header and fails on Linux | filed; [opencv/opencv#31835](https://github.com/opencv/opencv/issues/31835) open; the requested change is pushed; one approval | OPENCV_VERSION at a release gating DML on WIN32 | wait for the second review |
| [67](upstream-patches-ml-evidence.md#65-to-71-opencv) | opencv/opencv | riscv64 uses an external libpng | `linux/scripts/03-media/build/opencv/build-opencv.sh::_ota_riscv64_png` | policy | the vendored libpng 1.6.57 has CVE-2026-46675 | filed; [opencv/opencv#31587](https://github.com/opencv/opencv/issues/31587) open, [opencv/opencv#31381](https://github.com/opencv/opencv/issues/31381) merged; 5.1.0 bundles 1.6.57; #31587 is open/unmerged on 5.x; #31381 is merged on 4.x only; external LIBPNG_VERSION=1.6.59 remains local riscv64 policy; the RVV check passes with GCC 16.2.0 | OPENCV_VERSION at the first 5.x release bundling libpng 1.6.59 or later | keep external libpng until a carrying 5.x release and clean pinned riscv64 build + PNG artifact/linkage + runtime A/B |
| [69](upstream-patches-ml-evidence.md#65-to-71-opencv) | harfbuzz/harfbuzz | harfbuzz.pc Requires.private moved to Requires | `linux/scripts/03-media/build/opencv/install-deps.sh::Requires, not Requires.private` | policy | our static link without --static misses libfreetype | wont-file; static-link A/B: original non-static pkg-config link fails; --static and the Requires rewrite pass; riscv64 OpenCV build not run | n/a: our static-link layout, never retires | keep local; validate the actual riscv64 OpenCV configure/link and FreeType runtime smoke before considering removal |
| [70](upstream-patches-ml-evidence.md#65-to-71-opencv) | opencv/opencv | add_android_project stubbed for the Android build | `linux/scripts/03-media/build/opencv/android/build-android.sh::add_android_project` | workaround | the Android configure adds `samples/` by default and fails on the undefined add_android_project | filed; [opencv/opencv#31837](https://github.com/opencv/opencv/issues/31837) open; approved; found by reading, no NDK build | OPENCV_VERSION at a release guarding samples/android | wait for #31837; keep the stub unless a clean Android configure/build proves another option replaces it |
| [72](upstream-patches-ml-evidence.md#72-to-74-hailort-and-tappas) | hailo-ai/hailort | pyhailort's forced LTO turned off | `linux/scripts/03-media/build/hailo/hailo-build-lib.sh::hailo_pyhailort_ipo` | workaround | lld links GCC LTO objects into an empty module | not-filed; forum only; GitHub issues are off | HAILORT_VERSION at a release that checks IPO support | forum post suggesting check_ipo_supported |
| [73](upstream-patches-ml-evidence.md#72-to-74-hailort-and-tappas) | hailo-ai/hailort | requires-python widened past <3.14 | `linux/scripts/03-media/build/hailo/build-hailort.sh::requires-python` | workaround | the image selects Python 3.15.3 while v5.5.0 declares >=3.10,<3.14; runtime compatibility is unproven | wont-file; local interpreter-support choice; topic 19851 and PR 26 are unrelated and carry no fix | HAILORT_VERSION at a release allowing Python 3.15; removal still requires clean pinned A/B | keep local; make no post; after record 168 pins backends, require clean pinned Python 3.15.3 build + wheel/ELF artifact + amd64/arm64 import/runtime A/B before narrowing |
| [74](upstream-patches-ml-evidence.md#72-to-74-hailort-and-tappas) | hailo-ai/hailort | externals staged and the nested launcher carries the compiler cache | `linux/scripts/03-media/build/hailo/build-hailort.sh::stage_remaining_externals`, `linux/scripts/03-media/build/hailo/hailo-build-lib.sh::_HAILO_CLEAN_ENV_CHANNEL`, `linux/scripts/03-media/build/hailo/build-hailort.sh::HAILO_NESTED_CACHE` | policy | the nested configure would fetch externals and lose the run's compiler cache | wont-file; local offline/cache policy; pybind11 and TAPPAS are split to 157-159 and backend pins to 168 | n/a: local offline and cache layout | keep local; file only a separately reproduced upstream defect |
| [157](upstream-patches-ml-evidence.md#157) | hailo-ai/hailort | pyhailort receives an explicit pybind11 CMake package | `linux/scripts/03-media/build/hailo/build-hailort.sh::pybind11_DIR`, `linux/scripts/03-media/build/hailo/build-hailort.sh::pybind11 --cmakedir` | workaround | our native --no-build-isolation flow installs pybind11 in site-packages, which find_package() does not search; without-dir necessity is unproven | wont-file; [pybind/pybind11#3445](https://github.com/pybind/pybind11/issues/3445) closed; local layout; v5.5.0 requires pybind11 CONFIG; no silent-stub fallback shown; pybind11#3445 related cross-repo prior art only; records 72 and 168 stay independent | n/a: native --no-build-isolation layout; removal requires clean effective-pin build+artifact+runtime A/B | keep local; after record 168 pins backends, require clean effective-pin build+artifact+runtime A/B changing only pybind11_DIR, with cross control, before removal |
| [158](upstream-patches-ml-evidence.md#158) | hailo-ai/tappas | TAPPAS Meson arguments name staged headers and dependencies | `linux/scripts/03-media/build/hailo/build-hailort.sh::-Dlibargs=`, `linux/scripts/03-media/build/hailo/build-hailort.sh::-Dlibxtensor=`, `linux/scripts/03-media/build/hailo/build-hailort.sh::-Dlibcxxopts=`, `linux/scripts/03-media/build/hailo/build-hailort.sh::-Dlibrapidjson=` | workaround | default Meson options miss the chain include paths and open_source dependencies | not-filed; independent of pybind11 and plugin layout; no current without-args configure A/B exists | n/a: no upstream fix yet | capture current TAPPAS configure without each argument and file a focused report; keep the arguments meanwhile |
| [159](upstream-patches-ml-evidence.md#159) | hailo-ai/tappas | TAPPAS plugin copied from its hard-coded multiarch libdir into GST_PLUGIN_PATH | `linux/scripts/03-media/build/hailo/build-hailort.sh::TAPPAS's meson hardcodes the system multiarch libdir`, `linux/scripts/03-media/build/hailo/build-hailort.sh::plugin_dir=` | policy | the hard-coded system libdir does not match the image plugin layout | wont-file; local image layout; independent of the Meson argument defect in 158 | n/a: local plugin layout | keep local; verify registry scan and plugin load after any layout change |
| [168](upstream-patches-ml-evidence.md#168) | hailo-ai/hailort | pyhailort build backend installed from floating unhashed requirements | `linux/scripts/03-media/build/hailo/build-hailort.sh::scikit-build-core>=0.10`, `linux/scripts/03-media/build/hailo/build-hailort.sh::pybind11>=2.13.6,<3` | policy | the backend and headers can change shipped wheel bytes without a reviewed pin | wont-file; local supply-chain action, not an upstream filing; canonical PY_PYBIND11_VERSION=3.1.0 conflicts with the script's <3 and Python 3.15.3 build/import is unproven | n/a: owner/Renovate pin decision required | owner chooses compatible hashed pins through the dependency process, then runs a clean Python 3.15 wheel build/import; do not hand-pick versions |
| [75](#75-and-76-arm-nn-and-compute-library) | ARM-software/armnn | source_group name quoted | `linux/scripts/patches/armnn/001-quote-source-group-name.patch`, `linux/scripts/03-media/build/armnn/build-armnn.sh::001-quote-source-group-name.patch` | required | CMake 4.5 rejects the empty source_group name at configure | filed; [ARM-software/armnn#832](https://github.com/ARM-software/armnn/issues/832) open; #832, by another author, quotes the same line | ARMNN_VERSION at a release quoting the name | wait for #832 |
| [76](#75-and-76-arm-nn-and-compute-library) | ARM-software/ComputeLibrary | `Werror=0` for the Compute Library | `linux/scripts/03-media/build/armnn/build-arm-compute-library.sh::Werror=0` | workaround | GCC 16 `-Wmaybe-uninitialized` in libstdc++ `std_function.h` fails `-Werror` | not-filed; 56 warnings, all at one `std_function.h` line | n/a: no owner until reduced | reduce it, then report it to GCC |
| [78](upstream-patches-ml-evidence.md#77-to-82-litert) | google-ai-edge/LiteRT | Samsung vendor code switched off | `linux/scripts/03-media/build/litert/build-litert.sh::LITERT_ENABLE_SAMSUNG` | workaround | cross GCC 16 ICEs on the Samsung vendor code | not-filed; v2.5.0 provides the vendor switch, but the cross GCC 16 ICE is still unreported and the disable remains necessary | n/a: upstream's own switch; the GCC ICE has no fix yet | reduce the cross GCC 16 ICE and report it to GCC; keep LITERT_ENABLE_SAMSUNG=OFF until a fixed compiler builds it |
| [79](upstream-patches-ml-evidence.md#77-to-82-litert) | google-ai-edge/LiteRT | unhashed vendor SDK downloads switched off | `linux/scripts/03-media/build/litert/build-litert.sh::litert_vendor_fetch_args` | policy | the build would fetch vendor SDKs without a hash | filed; [google-ai-edge/LiteRT#13437](https://github.com/google-ai-edge/LiteRT/issues/13437) open | LITERT_VERSION at a release hashing the vendor downloads | PR once the issue is answered |
| [80](upstream-patches-ml-evidence.md#77-to-82-litert) | google-ai-edge/LiteRT | tensor examples pruned | `linux/scripts/03-media/build/litert/android/litert-tensor-examples.sh::litert_prune_tensor_examples` | workaround | the gemma3 example fails under clang on sentencepiece v0.2.0 | filed; [google-ai-edge/LiteRT#13434](https://github.com/google-ai-edge/LiteRT/issues/13434) open | LITERT_VERSION at a release fetching sentencepiece v0.2.1 or later | keep local; verify pin and clean example A/B |
| [81](upstream-patches-ml-evidence.md#77-to-82-litert) | google-ai-edge/LiteRT | pywrap extension renamed inside the wheel | `linux/scripts/03-media/build/litert/litert-wheel.sh::_litert_fix_pywrap_ext_name` | workaround | the extension cannot be imported under its init symbol | filed; [google-ai-edge/LiteRT#4757](https://github.com/google-ai-edge/LiteRT/issues/4757) closed, [google-ai-edge/LiteRT#13436](https://github.com/google-ai-edge/LiteRT/issues/13436) open; an earlier rename PR closed unmerged | LITERT_VERSION at a release naming the target _pywrap_litert | PR once the issue is answered |
| [82](upstream-patches-ml-evidence.md#77-to-82-litert) | google-ai-edge/LiteRT | neon2sse CMake policy minimum scoped to LiteRT configures | `linux/scripts/03-media/build/litert/build-litert.sh:184`, `linux/scripts/03-media/build/litert/build-litert.sh:258` | workaround | the bundled neon2sse fails CMake 4 | filed; [google-ai-edge/LiteRT#13435](https://github.com/google-ai-edge/LiteRT/issues/13435) open; #13435 requests the minimum for the pinned neon2sse subdirectory only; manual C API copy and stripping are split to 160 and 167 | LITERT_VERSION at the first release with the neon2sse fix | address review; A/B both LiteRT and C API configures without the argument before removal |
| [160](upstream-patches-ml-evidence.md#160) | google-ai-edge/LiteRT | C API library manually copied and checked after install | `linux/scripts/03-media/build/litert/build-litert.sh::_tflite_c_install_and_verify`, `linux/scripts/03-media/build/litert/build-litert.sh::find . -name "libtensorflowlite_c*.so*"` | policy | some LiteRT revisions omit the C API install rule and consumers need the shared library | wont-file; local packaging; the copy runs unconditionally and a missing library only warns, with no current without-copy A/B | n/a: local packaging policy | keep local; make a missing library fatal and run clean install/consumer A/B before narrowing or assigning upstream |
| [167](upstream-patches-ml-evidence.md#167) | google-ai-edge/LiteRT | LiteRT libraries stripped before installation verification | `linux/scripts/03-media/build/litert/build-litert.sh::strip_media_libs "${LITERT_PREFIX}/lib"` | policy | local packaging limits shipped symbols, but the current call hides strip failure behind \|\| true | wont-file; local packaging/compliance policy; no stripped-library verification A/B exists | n/a: local packaging policy | owner makes strip failure fatal and verifies the stripped libraries before narrowing; keep local meanwhile |
| [86](#86-to-89-iree-and-cmake) | iree-org/iree | setup.py's forced abi3 defeated for GIL and free-threaded wheels | `linux/scripts/05-frameworks/torch/iree-wheelhouse.sh::_iree_patch_setup_py_abi3` | workaround | the rewrite runs unconditionally; the free-threaded wheel is tagged abi3 and will not load, and GIL packaging is also changed | filed; [iree-org/iree#25544](https://github.com/iree-org/iree/issues/25544) open; the requested rework is pushed; the local rewrite covers GIL as well as free-threaded packaging and has no paired A/B | IREE_VERSION at a release honouring IREE_ENABLE_PYTHON_STABLE_ABI; drop only after paired GIL/free-threaded A/B | wait for the second review; run clean GIL/free-threaded configure, build and import A/B before narrowing or dropping it |
| [87](#86-to-89-iree-and-cmake) | iree-org/iree | configured twice for libbacktrace | `linux/scripts/05-frameworks/torch/iree-wheelhouse.sh::libbacktrace` | workaround | the first configure links an empty libbacktrace target | filed; [iree-org/iree#25526](https://github.com/iree-org/iree/issues/25526) open; another author's PR | IREE_VERSION at a release adding libbacktrace first | drop the second configure once it merges |
| [89](#86-to-89-iree-and-cmake) | Kitware/CMake | SKBUILD_SOABI passed to the cross IREE build | `linux/scripts/05-frameworks/torch/iree-wheelhouse.sh::SKBUILD_SOABI` | workaround | nanobind keeps the GIL suffix for the free-threaded build | not-filed; current CMake 4.5.2/4.5.1 and IREE 3.15.0 A/B is not run; the old CMake 4.4.5 explanation is not current-pin proof | n/a: no current-pin failure captured | capture clean free-threaded cross configure, build and import with and without SKBUILD_SOABI at current pins; keep it meanwhile, then assign the owner or drop it |
| [142](#142-pytorch-amds-header-blanks-__noinline__) | ROCm/rocm-systems | the ROCm torch builds without HIP's blank `__noinline__` | `linux/scripts/05-frameworks/torch/build-torch-rocm-wheels.sh::rocm_header_keeps_noinline` | workaround | GCC 16's `<format>` fails in 42 files of torch | filed; [ROCm/rocm-systems#9897](https://github.com/ROCm/rocm-systems/issues/9897) open, [ROCm/rocm-systems#12596](https://github.com/ROCm/rocm-systems/issues/12596) open; by other authors | ROCM_VERSION at the first release with #12596 | follow #12596 |
| [143](#143-and-144-llamacpp-on-spacemits-ai-cores) | ggml-org/llama.cpp | faster attention with longer texts on the A100 cores | `linux/scripts/patches/llama-cpp/001-spacemit-attention-longer-texts.patch` | workaround | reading a question after 2048 tokens is about 30 % slower with Qwen3 4B | filed; [ggml-org/llama.cpp#32194](https://github.com/ggml-org/llama.cpp/issues/32194) open; by another author | LLAMA_CPP_SPACEMIT_COMMIT at a commit with #32194 | wait for the merge; the patch is #32194 at 07b12b5c |
| [144](#143-and-144-llamacpp-on-spacemits-ai-cores) | ggml-org/llama.cpp | every row's maximum set in the A100 attention | `linux/scripts/patches/llama-cpp/002-spacemit-attention-row-maxima.patch` | required | wrong answers from the A100 attention code | filed; [ggml-org/llama.cpp#35658](https://github.com/ggml-org/llama.cpp/issues/35658) open; by another author | LLAMA_CPP_SPACEMIT_COMMIT at a commit with #35658 | wait for #35658 |
| [149](linux-amd-wsl.md#the-rebuilt-librocdxg) | ROCm/rocm-systems | librocdxg maps system memory on every GPU, not the first adapter only | `linux/scripts/patches/rocdxg/001-map-system-memory-on-every-gpu.patch` | required | under WSL a card beside processor graphics hangs at its first copy | fixed-upstream; [ROCm/rocm-systems#13442](https://github.com/ROCm/rocm-systems/issues/13442) merged; not in ROCm 10.2 | ROCM_VERSION 10.3 or later | at ROCm 10.3+, verify the fix then drop the step/pins only after clean WSL multi-adapter copy/runtime A/B |

<!-- generated:patch-register.linux-ml:end -->

## 13. LiteRT: the pip build script hardcodes what a cross build must override

The checkout/version evidence and the independent native-flag and CMake-flag records are on
[the LiteRT evidence page](upstream-patches-ml-evidence.md#13).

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

The OpenCV evidence, including the local static-link and Android-stub limits, is on
[the ML evidence page](upstream-patches-ml-evidence.md#65-to-71-opencv).

## 72 to 74. HailoRT and TAPPAS

The HailoRT/TAPPAS evidence and the split pybind11, Meson, plugin-layout and backend-pin records are on
[the Hailo evidence page](upstream-patches-ml-evidence.md#72-to-74-hailort-and-tappas).

## 75 and 76. Arm NN and Compute Library

`linux/scripts/patches/armnn/001-quote-source-group-name.patch` quotes the group name in
`cmake/Utils.cmake`'s `source_group`, which CMake 4.5 rejects when empty. `main` and v26.12 still
call it unquoted ([`Utils.cmake:12`](https://github.com/ARM-software/armnn/blob/7f59c936b/cmake/Utils.cmake#L12)).
[armnn#832](https://github.com/ARM-software/armnn/pull/832), by another author, fixes the same line,
so nothing of ours is filed.

The Compute Library builds with `Werror=0` (76): GCC 16.2.0 raises `-Wmaybe-uninitialized` inside
libstdc++'s `std_function.h`, which its `-Werror` turns into errors.

## 77 to 82. LiteRT

The LiteRT build/package evidence and the independent C API copy and stripping records are on
[the LiteRT evidence page](upstream-patches-ml-evidence.md#77-to-82-litert).

## 86 to 89. IREE and CMake

IREE requires a DCO sign-off on every commit. PyTorch entries 84 and 85 are retired: PyTorch 2.15.0
sets `Python_SOABI` in a cross build and reads `CMAKE_ARGS` itself.

- 86. `iree-wheelhouse.sh` stops IREE's `setup.py` from forcing abi3 on Python 3.12 and later. `main`
  now exempts free-threaded builds there. On Windows `cpXYt-win_amd64` never matches
  `^cpython-[0-9]+t` either, which [iree#25537](https://github.com/iree-org/iree/pull/25537) fixes
  ([`CMakeLists.txt:808`](https://github.com/iree-org/iree/blob/fa45ae416ca5d7d333ea965b14a063324845db89/CMakeLists.txt#L808-L817)).
  [iree#25544](https://github.com/iree-org/iree/pull/25544) makes `setup.py` honour the switch. Its review asks for one
  normalised ON/OFF flag, because CMake accepts more false values than the patch reads. Our rewrite is
  called unconditionally, so it changes GIL as well as free-threaded packaging. No paired A/B has run;
  retirement needs clean configure, build and import proofs for both.
- 87. IREE is configured twice, because the top-level `CMakeLists.txt` adds `runtime` before
  `libbacktrace`, so the target is empty on the first configure. Another author's PR,
  [iree#25526](https://github.com/iree-org/iree/pull/25526), fixes it
  ([`CMakeLists.txt:1230`](https://github.com/iree-org/iree/blob/fa45ae416ca5d7d333ea965b14a063324845db89/CMakeLists.txt#L1230)).
- 88. IREE's bytecode genrules call a bare `python3`. Nothing changes on Linux, where `PATH` has the
  right one; the Windows register carries the edit.
- 89. Earlier notes blamed CMake 4.4.5's cross FindPython for an empty `Python_SOABI`. Current CMake
  4.5.2/4.5.1 and IREE 3.15.0 have no clean with/without `SKBUILD_SOABI` A/B, so that categorical
  explanation is not current-pin proof. Keep the explicit free-threaded suffix while capturing
  configure, build and import evidence; then assign the owning project or drop the flag if green.

## 142. PyTorch: AMD's header blanks `__noinline__`

HIP's `host_defines.h` defines `__noinline__` as nothing for every compiler but HIP clang. GCC 16's
`<format>` contains `[[__gnu__::__noinline__]]`, so C++20 code that includes a HIP header before
`<chrono>` or `<format>` fails with `expected an identifier for the attribute name`. torch 2.15 does so in
42 files. `rocm_header_keeps_noinline` turns the line into a comment, in torch's build stage only, and
stops the build when a ROCm bump no longer has the line.

The image ships AMD's header as it is. Code built there includes `<format>` first, and `<stacktrace>` too in C++23.
[rocm-systems#9897](https://github.com/ROCm/rocm-systems/issues/9897) reports it, and
[rocm-systems#12596](https://github.com/ROCm/rocm-systems/pull/12596) drops the line from the header.

## 143 and 144. llama.cpp on SpacemiT's AI cores

`03-media/build/llama-cpp/build-llama-cpp.sh` applies two patches from `linux/scripts/patches/llama-cpp`, in this order:

- **143**, `001-spacemit-attention-longer-texts.patch`: the change of
  [llama.cpp#32194](https://github.com/ggml-org/llama.cpp/pull/32194) to `ggml/src/ggml-cpu/spacemit`. The agent stays
  fast when a long text precedes the question. By another author. It encodes `vfwmadot` directly, because clang 23.1.7
  rejects that name.
- **144**, `002-spacemit-attention-row-maxima.patch`: `float M[QLEN] = { -INFINITY }` sets only the first row's
  maximum; the other rows start at 0. [llama.cpp#35658](https://github.com/ggml-org/llama.cpp/pull/35658), by another
  author, fixes the same line.
