<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Windows upstream inventory: OpenCV, IREE, TVM, HailoRT, LLVM, ROCm and the rest

OpenCV, IREE, TVM, HailoRT, LLVM, the ROCm projects and a few tools, each with the edits the
Windows build applies to it. [The index page](upstream-windows-patches.md) explains the columns.
Paths are under `windows/scripts/`
unless they start with `shared/`; `P/` is `patches/` and `build/` holds the `Build-*.ps1` scripts.

## opencv/opencv and opencv_contrib

Pin: `OPENCV_VERSION`. Repos: <https://github.com/opencv/opencv>,
<https://github.com/opencv/opencv_contrib>. A defect present on `4.x` is fixed on `4.x`.

| Change | Local file | Status | Next step |
| --- | --- | --- | --- |
| `FindONNX`: `ocv_add_library` becomes `add_library` for an IMPORTED target | `P/opencv/001-cmake-clang-cl-compat.patch` | draft ready (`windows/upstream/opencv-findonnx-imported-target`); `4.x` and `5.x` still have it | file the draft PR on `4.x` |
| NEON dotprod and fp16 probes accept clang-cl | `build/Build-OpencvFromSource.ps1:49-64` | draft ready (`opencv-neon-probes-clang-cl`), grade B | file the draft PR on `4.x` |
| CUDA refused under clang-cl; clang-only flags leak into nvcc's host pass | `P/opencv/001`, hunks 3 to 5 | not filed, grade B | file a feature issue first |
| CMP0146 and CMP0148 `OLD` to `NEW` | `P/opencv/001`, hunk 1 | local | keep local |
| a stub `FindPythonInterp.cmake` | `build/Build-OpencvFromSource.ps1:72-90` | local; the cause is ours | drop it: CMake still ships the module, and only our hunk 1 sets `CMP0148` to `NEW` |
| `softfloat.cpp` typedefs become macros, arm64 | same script, :37-47 | local hack; the issue draft is in `out/` | file the issue; upstream wants a rename |
| NEON probe flags given as cache overrides | same script, :279-287 | local | keep local until the probe PR lands |
| `/FIcstring`, `/D_USE_MATH_DEFINES` on arm64 | same script, :110, 132 | local | keep local |
| gapi `/DELAYLOAD` for dxcore and DirectML | `P/opencv/cmake-hooks/POST_CREATE_MODULE_LIBRARY_opencv_gapi.cmake` | local | keep local (Server Core) |
| pkg-config on Windows for the chain FFmpeg | `P/opencv/pkgconfig-shim.cmake` | local, opt-in | file issue: OpenCV runs pkg-config only on UNIX |
| ORT header tree staged; dnn's ORT download blocked | same script, :478-510 | local | keep local (one ORT) |
| `BUILD_opencv_dnn_superres=OFF` | same script, :145 | removed in #922 | file issue on opencv_contrib: it still uses `ENGINE_CLASSIC` |
| contrib: software popcount on `_M_ARM64` | `P/opencv_contrib/002-arm64-cudafilters-popcount.patch` | not filed; `5.x` still calls `_mm_popcnt_u64` | draft PR |
| contrib: `_mm_setr_epi64x` only for real MSVC | `P/opencv_contrib/003-gapi-fluid-clangcl-setr-epi64x.patch` | not filed | draft PR |

## iree-org/iree

Pin: `IREE_VERSION`. Repo: <https://github.com/iree-org/iree>. IREE enforces DCO.
`B-Iree` is `build/Build-IreeFromSource.ps1`.

| Change | Local file | Status | Next step |
| --- | --- | --- | --- |
| ELF trampoline: `MATCHES 64` becomes x64 only | B-Iree:304-312 | draft ready (`iree-elf-arch-x64-match`); `main` still has it | file the draft PR |
| i8mm tile loses `ALWAYS_INLINE inline` | B-Iree:331-337 | draft ready (`iree-ukernel-i8mm-linkage`); `main` still has it | file the draft PR |
| literal `ml64` becomes `${IREE_MASM_COMPILER}` | B-Iree:314-324 | not filed, grade B | raise as the reviewer note in the ELF PR |
| genrule `python3` becomes `${Python3_EXECUTABLE}` | B-Iree:289-300 | not filed | draft PR |
| AVX-512 ukernel flags for clang-cl | B-Iree:99-117 | local | keep local (our ISA floor overrides `/arch`) |
| HIP loader tries `amdhip64_7.dll` and `_6`, and resets the path builder per name | B-Iree:127-145 | not filed | file issue: Windows ROCm DLL names |
| empty `IREE_ROCM_TEST_TARGET_CHIP`; a local device bitcode path | B-Iree:124, 147-156 | not filed | file issue: the default bitcode URL is dead |
| `CleanEggInfo` no longer deletes the egg-info | B-Iree:170-178 | not filed | file issue |
| abi3 off for the free-threaded twin | B-Iree:180-195 | not filed | file issue: the SOABI test never matches `cpXYt-win_amd64` |
| host tools copied to names without `.exe` | B-Iree:405-410 | not filed; draft in `out/` | file the drafted issue |
| `enable-ehsc.cmake` project include | `P/iree/enable-ehsc.cmake` | local | keep local; report nanobind's missing `/EH` to MLIR if it recurs |
| compiler-rt builtins on the link line; DIA SDK off | B-Iree:158-168, 395 | local | keep local |

## apache/tvm

Pin: `TVM_COMMIT` (the tag name also names a branch). Repo: <https://github.com/apache/tvm>.

| Change | Local file | Status | Next step |
| --- | --- | --- | --- |
| ROCm runtime and `rocm.py` ported to Windows ROCm, seven regex edits | `build/Build-TvmFromSource.ps1:63-99`, the ROCm spike only | not filed | draft PR for the generic three: `hipGetDeviceCount`, `shutil.which`, the `rocminfo` fallback |
| wheel versions through `SETUPTOOLS_SCM_PRETEND_VERSION`; arm64 wheels assembled by hand | same script, :145-350; `modules/WindowsTvm.Common.psm1` | local | keep local |

## hailo-ai/hailort

Pin: `HAILORT_VERSION` with `HAILORT_COMMIT`. Repo: <https://github.com/hailo-ai/hailort>; it
publishes code drops, merges no outside pull requests and has GitHub issues off, so its forum is the only channel. Each patch has an inline fallback in
`build/Build-HailortFromSource.ps1:129-172`.

| Change | Local file | Status | Next step |
| --- | --- | --- | --- |
| x86 rounding intrinsics only for MSVC on x86 and x64 | `P/hailo/001-quantization-msvc-guard.patch` | not filed | forum post with the patch |
| `template<>` on two `nullptr_t` specialisations | `P/hailo/002-ioctl-nullptr-template-specialization.patch` | not filed; `master` still lacks it | forum post with the patch |
| `LockedFile` destructor defined | `P/hailo/003-windows-lockedfile-dtor.patch` | not filed | forum post with the patch |
| `_ARM64_=1` for an ARM64 target | `P/hailo/004-cmake-target-arch-macro.patch` | not filed; `master` sets `_AMD64_` for any 64-bit build | forum post with the patch |

## llvm/llvm-project

Pin: `LLVM_WINDOWS_VERSION`. `build/Build-LlvmFromSource.ps1` builds the patched toolchain that
every clang-cl build of the chain uses.

| Change | Local file | Status | Next step |
| --- | --- | --- | --- |
| AArch64 size of the async-EH nop after `EH_LABEL` | `P/llvm/001-aarch64-ehlabel-size.patch` | filed: [#219275](https://github.com/llvm/llvm-project/pull/219275), merged to `main`. Not on `release/23.x`, so not in 23.1.8 | drop when the pin reaches a release with it, likely 24.x |
| SEH pseudos report size zero | `P/llvm/002-aarch64-seh-pseudo-size.patch` | filed: [#219276](https://github.com/llvm/llvm-project/pull/219276), open | wait for review |
| aarch64 compiler-rt builtins grafted from the release archive | `build/Build-LlvmFromSource.ps1:41-63`; `host/Install-ScoopTools.ps1:335-350` | local | keep local. The base layer's graft has no sha256 yet |
| lld as the default linker; DIA SDK off | `build/Build-LlvmFromSource.ps1:149-185` | local | keep local |

## ROCm: MIGraphX, PyTorch, llama.cpp

| Upstream | Change | Local file | Status | Next step |
| --- | --- | --- | --- | --- |
| [ROCm/AMDMIGraphX](https://github.com/ROCm/AMDMIGraphX), `MIGRAPHX_WINDOWS_COMMIT` | explicit zero pads kept before max pooling | `shared/upstream/migraphx/patches/0001-preserve-zero-pad-maxpool.patch` (fatal) | fixed upstream: merged as [#5537](https://github.com/ROCm/AMDMIGraphX/pull/5537) after the `rocm-10.2` tag. The Linux copy matches #5537; this copy has older test hunks | drop after the ROCm bump that carries #5537; until then, take the Linux copy's test hunks |
| MIGraphX | a `CMakeLists.txt` for the sqlite amalgamation | `build/Build-MigraphxFromSource.ps1:66-76` | local | keep local |
| [ROCm/TheRock](https://github.com/ROCm/TheRock), `ROCM_WINDOWS_RELEASE` | `nlohmann_jsonConfig.cmake` shim drops a missing `.natvis` | `modules/WindowsMigraphx.Common.psm1:338-360` | not filed | file issue: packaging bug |
| TheRock | rocm-cmake from source; MLIR and CK off | `build/Build-MigraphxFromSource.ps1:85-152` | not filed | file issue: the dist lacks `rocm_add_version_resource` and rocMLIR |
| [pytorch/pytorch](https://github.com/pytorch/pytorch), `PYTORCH_VERSION` | torchvision's HIP host compiler gets a launcher | `P/pytorch/001-torchvision-host-sccache.patch` | local, grade C | keep local |
| PyTorch | `torch/_rocm_init.py` added after hipify | `build/Build-TorchRocmFromSource.ps1:51-65` | local | keep local; mirrors AMD's wheels |
| PyTorch | `Py_GIL_DISABLED=1` on `Python::Module` for the free-threaded twin | same script, :324-405 | not filed | file issue: on Windows the define selects `python3XYt.lib` |
| [pytorch/vision](https://github.com/pytorch/vision) | lld-link and llvm-lib shims ahead of `link.exe` | `build/Build-TorchvisionRocmFromSource.ps1:44-80` | local | keep local |
| [ggml-org/llama.cpp](https://github.com/ggml-org/llama.cpp), `LLAMA_CPP_HIP_COMMIT` | `-Wno-error=incompatible-pointer-types` and two warning flags | `build/Build-LlamaCppHipFromSource.ps1:61-63` | local | file issue once the AMD clang error is reduced to one site |
| llama.cpp | our `ggml-hip.dll` grafted into the prebuilt CPU zip | `build/Install-LlamaCpp.ps1:46-50` | local | keep local |

## Shader, Vulkan and Python tools

| Upstream | Change | Local file | Status | Next step |
| --- | --- | --- | --- | --- |
| [shader-slang/slang](https://github.com/shader-slang/slang), `SLANG_VERSION` | SPIR-V `Invariant` added on `Position` by a binary edit | `modules/WindowsSlang.Common.psm1:308-344` | fixed upstream: [#14772](https://github.com/shader-slang/slang/issues/14772) closed by slang#15222 (`[vk::invariant]`), after v2026.24.1 | drop after the bump to the first release with it |
| slang | WGSL depth-texture rewrites from the consumer manifest; a `@location` validator | `modules/WindowsSlang.Common.psm1:14, 458-478` | not filed | file issue for the dropped `@location` |
| [KhronosGroup/Vulkan-ValidationLayers](https://github.com/KhronosGroup/Vulkan-ValidationLayers), `VULKAN_VERSION` | `CL=/w`, `BUILD_WERROR=OFF`, no sccache for VVL | `build/Build-VulkanValidationLayers.ps1:48-118` | local | keep local; no source edit |
| [python/cpython](https://github.com/python/cpython), `PYTHON_VERSION` | `Directory.Build.props` forces ClangCL and the ISA floor | `build/cpython-Directory.Build.props` | local | keep local |
| CPython | `sitecustomize.py` pins `EXT_SUFFIX` on cross | `modules/WindowsSourceBuild.Common.psm1:2393-2497` | the `get_platform()` patch is removed: at `PYTHON_VERSION`, `PC/pyconfig.h` gives clang the `64 bit (AMD64)` and `64 bit (ARM64)` markers, and `get_platform()` reads `_sysconfig`, compiled from `_M_X64` or `_M_ARM64` | keep the cross part; `Test-Container.ps1`'s smoke checks the native name |
| CPython | import libs copied into `<src>\libs`; host CRT DLLs replaced on arm64 | same module, :760-871 | local; Microsoft ships `vcruntime140_1.dll` as ARM64EC on purpose, and CPython closed #109669 as not planned | keep local |
| [cheshirekow/cmake_format](https://github.com/cheshirekow/cmake_format), `cmake-format==0.6.13` | lexer vendors 3.14's `re.Scanner` | `linux/scripts/lib/cmakelang-py315.py` | local | keep local; the project is unmaintained |

## Verification

The verification pass checked each row below against upstream's current code. [The verdicts](upstreamable-patches.md#verification-verdicts) are defined on the Linux page.

| Row | Verdict | Why | Evidence |
| --- | --- | --- | --- |
| [OpenCV](#opencvopencv-and-opencv_contrib): FindONNX: add_library for the IMPORTED target | send | FindONNX still calls `ocv_add_library` for an IMPORTED target on 4.x and 5.x. The draft is ready, small and without a competing PR. | [`FindONNX.cmake:52`](https://github.com/opencv/opencv/blob/a27e213/cmake/FindONNX.cmake#L52) |
| [OpenCV](#opencvopencv-and-opencv_contrib): NEON dotprod and fp16 probes accept clang-cl | send | The NEON dotprod and fp16 probes still exclude Windows ARM64 wholesale (#25052 open). Enabling clang-cl is small but needs a maintainer's consent. | [`cpu_neon_dotprod.cpp:3`](https://github.com/opencv/opencv/blob/a27e213/cmake/checks/cpu_neon_dotprod.cpp#L3), [opencv#25052](https://github.com/opencv/opencv/issues/25052) |
| [OpenCV](#opencvopencv-and-opencv_contrib): CUDA refused under clang-cl; clang flags leak into nvcc | skip | OpenCV turns CUDA off for Clang outside UNIX on purpose, and nvcc does not support clang-cl as host compiler. Large effort, low odds. | [`OpenCVDetectCUDA.cmake:6`](https://github.com/opencv/opencv/blob/a27e213/cmake/OpenCVDetectCUDA.cmake#L6), [`OpenCVDetectCUDALanguage.cmake:23`](https://github.com/opencv/opencv/blob/a27e213/cmake/OpenCVDetectCUDALanguage.cmake#L23) |
| [OpenCV](#opencvopencv-and-opencv_contrib): Stop loading FindPythonInterp, removed in CMake 4 | skip | The cause is ours: OpenCV sets `CMP0148` to OLD and CMake still ships FindPythonInterp. Our patch hunk 1 sets `CMP0148` to NEW and forces the stub; drop that hunk and the stub. | [`CMakeLists.txt:91`](https://github.com/opencv/opencv/blob/a27e213/CMakeLists.txt#L91) |
| [OpenCV](#opencvopencv-and-opencv_contrib): softfloat.cpp typedef clash on arm64 (rename) | send | `softfloat.cpp`'s `float32_t` and `float64_t` typedefs still clash with `arm_neon.h` under clang-cl arm64. An issue proposing a rename; our macro hack is not upstream material. | [`softfloat.cpp:149`](https://github.com/opencv/opencv/blob/de043f6/modules/core/src/softfloat.cpp#L149) |
| [OpenCV](#opencvopencv-and-opencv_contrib): Run pkg-config on Windows too (chain FFmpeg) | skip | OpenCV runs pkg-config only under UNIX or MinGW on purpose, and our shim runs through `CMAKE_PROJECT_INCLUDE` with no source patch. Little to gain upstream. | [`CMakeLists.txt:711`](https://github.com/opencv/opencv/blob/de043f6/CMakeLists.txt#L711) |
| [opencv_contrib](#opencvopencv-and-opencv_contrib): dnn_superres still uses ENGINE_CLASSIC | fixed | dnn_superres dropped `ENGINE_CLASSIC` in PR #4166, and opencv_contrib 5.1.0, our pin, has it. `-DBUILD_opencv_dnn_superres=OFF` can go now. | [opencv_contrib#4166](https://github.com/opencv/opencv_contrib/pull/4166) |
| [opencv_contrib (cudafilters)](#opencvopencv-and-opencv_contrib): Software popcount on _M_ARM64 | send | `wavelet_matrix_2d.cuh` still calls `_mm_popcnt_u64` under `_MSC_VER`, which ARM64 lacks, on 4.x and 5.x. OpenCV takes such PRs; only Windows ARM64 CUDA needs it. | [opencv_contrib `wavelet_matrix_2d.cuh:704`](https://github.com/opencv/opencv_contrib/blob/2f5266f/modules/cudafilters/src/cuda/wavelet_matrix_2d.cuh#L704-L707) |
| [opencv_contrib (gapi fluid)](#opencvopencv-and-opencv_contrib): _mm_setr_epi64x only for real MSVC | send | `gfluidcore_simd_sse41.hpp` still takes `_mm_setr_epi64x` for any `_MSC_VER`, which clang-cl lacks. A small guard, for opencv 4.x and opencv_contrib 5.x, where G-API moved. | [`gfluidcore_simd_sse41.hpp:307`](https://github.com/opencv/opencv_contrib/blob/0a2b6ca/modules/gapi/src/backends/fluid/gfluidcore_simd_sse41.hpp#L307) |
| [IREE](#iree-orgiree): ELF trampoline: MATCHES 64 becomes x64 only | send | `main` still tests `MSVC_C_ARCHITECTURE_ID MATCHES 64`, which ARM64 also matches. Nothing is filed; our draft is ready with the DCO sign-off IREE requires. | [iree `CMakeLists.txt:98`](https://github.com/iree-org/iree/blob/fa45ae416ca5d7d333ea965b14a063324845db89/runtime/src/iree/hal/local/elf/CMakeLists.txt#L98) |
| [IREE](#iree-orgiree): i8mm ukernel tile drops ALWAYS_INLINE inline | send | The s8s4s32 i8mm tile is still `ALWAYS_INLINE inline` but is used by address, so clang-cl emits no symbol. A one-line draft; IREE requires a DCO sign-off. | [iree `mmt4d_arm_64_i8mm.c:118`](https://github.com/iree-org/iree/blob/fa45ae416ca5d7d333ea965b14a063324845db89/runtime/src/iree/builtins/ukernel/arch/arm_64/mmt4d_arm_64_i8mm.c#L118) |
| [IREE](#iree-orgiree): Literal ml64 becomes ${IREE_MASM_COMPILER} | send | `main` still calls a literal `ml64`. A variable defaulting to `ml64` allows llvm-ml and cross builds; send it with the ELF fix, DCO-signed. | [iree `CMakeLists.txt:108`](https://github.com/iree-org/iree/blob/fa45ae416ca5d7d333ea965b14a063324845db89/runtime/src/iree/hal/local/elf/CMakeLists.txt#L108) |
| [IREE](#iree-orgiree): HIP loader tries amdhip64_7.dll and _6 | send | The HIP driver knows only `amdhip64.dll` although TheRock ships `amdhip64_7.dll`, and the name loop does not reset the path buffer. Two general bugs; IREE requires a DCO sign-off. | [iree `dynamic_symbols.c:21`](https://github.com/iree-org/iree/blob/fa45ae416ca5d7d333ea965b14a063324845db89/runtime/src/iree/hal/drivers/hip/dynamic_symbols.c#L21-L27) |
| [IREE](#iree-orgiree): Default ROCm device bitcode URL is dead | fixed | The default bitcode download uses AMD's official package with a SHA256 since #25133, in v3.14.0, which we pin. Our local path is offline comfort only. | [iree#25133](https://github.com/iree-org/iree/pull/25133) |
| [IREE](#iree-orgiree): CleanEggInfo deletes the egg-info it needs | unclear | `CleanEggInfo` still deletes the egg-info before `egg_info.run`, but upstream builds Windows wheels fine. Needs a minimal repro outside our build tree. | [iree `setup.py:390`](https://github.com/iree-org/iree/blob/fa45ae416ca5d7d333ea965b14a063324845db89/compiler/setup.py#L390-L400) |
| [IREE](#iree-orgiree): Host tools expected without .exe | send | `flatbuffer_c_library` and `iree_c_embed_data` add no `.exe` to `IREE_HOST_BIN_DIR`, unlike `iree_import_binary`, so every Windows cross build fails. One line per file; DCO sign-off. | [`flatbuffer_c_library.cmake:91`](https://github.com/iree-org/iree/blob/fa45ae416ca5d7d333ea965b14a063324845db89/build_tools/cmake/flatbuffer_c_library.cmake#L91), [`iree_c_embed_data.cmake:98`](https://github.com/iree-org/iree/blob/fa45ae416ca5d7d333ea965b14a063324845db89/build_tools/cmake/iree_c_embed_data.cmake#L98) |
| [TVM](#apachetvm): Generic Windows ROCm fixes: hipGetDeviceCount, shutil.which, rocminfo fallback | filed | Open PR #20545 replaces `hsa_init` with `hipGetDeviceCount` for Windows ROCm. Our `rocm.py` parts, `shutil.which` and the `rocminfo` fallback, can go there as a comment. | [tvm#20545](https://github.com/apache/tvm/pull/20545) |
| [HailoRT](#hailo-aihailort): Four clang-cl and ARM64 fixes, as one issue | send | All four defects are still on `master`. Hailo merges no outside PRs and has GitHub issues off: post one forum report with the patches. | [`quantization.hpp:19`](https://github.com/hailo-ai/hailort/blob/e7727f7/hailort/libhailort/include/hailo/quantization.hpp#L19), [`CMakeLists.txt:26`](https://github.com/hailo-ai/hailort/blob/e7727f7/hailort/CMakeLists.txt#L26), [`driver_os_specific.cpp:311`](https://github.com/hailo-ai/hailort/blob/e7727f7/hailort/libhailort/src/vdma/driver/os/windows/driver_os_specific.cpp#L311) |
| [TheRock](#rocm-migraphx-pytorch-llamacpp): nlohmann_jsonConfig.cmake names a missing .natvis | send | TheRock's nlohmann-json artifact takes only the dev component's default patterns, so the `.natvis` is still missing. AMD tests it only in scratch PRs; a short issue is cheap. | [TheRock `artifact-nlohmann-json.toml`](https://github.com/ROCm/TheRock/blob/2ba9a6ab86/third-party/nlohmann-json/artifact-nlohmann-json.toml), [TheRock#8608](https://github.com/ROCm/TheRock/pull/8608) |
| [TheRock](#rocm-migraphx-pytorch-llamacpp): Dist lacks rocm_add_version_resource and rocMLIR | filed | The rocm-cmake part is fixed on `main` by PR #10270 but not in release 10.2; the missing rocMLIR and MIGraphX for Windows are the open feature issue #1912. | [TheRock#10270](https://github.com/ROCm/TheRock/pull/10270), [TheRock#1912](https://github.com/ROCm/TheRock/issues/1912) |
| [PyTorch](#rocm-migraphx-pytorch-llamacpp): Py_GIL_DISABLED=1 on Python::Module for free-threaded | skip | CMake's FindPython sets `Py_GIL_DISABLED=1` on Windows itself, and PyTorch ships official cp314t wheels. Our need comes from reusing the GIL build tree. | [cmake `Support.cmake:4179`](https://gitlab.kitware.com/cmake/cmake/-/blob/1b90ca28/Modules/FindPython/Support.cmake#L4179-4182) |
| [llama.cpp](#rocm-migraphx-pytorch-llamacpp): -Wno-error=incompatible-pointer-types for AMD clang | unclear | No matching llama.cpp issue, and the warning is not reduced. Build at the pin without `-Wno-error=incompatible-pointer-types` under AMD clang to name file and line. | [llama.cpp issues](https://github.com/ggml-org/llama.cpp/issues?q=incompatible-pointer-types) |
| [CPython](#shader-vulkan-and-python-tools): arm64 CRT DLL staging in the build | skip | Microsoft ships the arm64 `vcruntime140_1.dll` as ARM64EC on purpose, and CPython closed the same report (#109669) as not planned. Our stricter arch gate is our own choice. | [cpython#109669](https://github.com/python/cpython/issues/109669), [`pyproject.props:261`](https://github.com/python/cpython/blob/f4502dd525/PCbuild/pyproject.props#L261) |
| [slang](#shader-vulkan-and-python-tools): WGSL output drops @location | unclear | Seen with slangc 2026.1, and slang has open WGSL `@location` issues (#10802, #13687). Reduce to a minimal shader on v2026.24.1, then open or join an issue. | [`slang-emit-wgsl.cpp:325`](https://github.com/shader-slang/slang/blob/8cbd5c05c8fd/source/slang/emission/slang-emit-wgsl.cpp#L325), [slang#10802](https://github.com/shader-slang/slang/issues/10802) |
