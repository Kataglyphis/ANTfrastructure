<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Windows upstream inventory: OpenCV and IREE

The edits the Windows build applies to OpenCV, opencv_contrib and IREE. The rows are generated from
`docs/patches/windows-native.json`; [the register](patch-register.md) defines the columns. TVM, HailoRT,
LLVM, the ROCm projects and the tools are on [upstream-windows-native.md](upstream-windows-native.md).

## opencv/opencv and opencv_contrib

Pin: `OPENCV_VERSION`. Repos: <https://github.com/opencv/opencv>,
<https://github.com/opencv/opencv_contrib>. We build OpenCV 5, so every fix targets `5.x`.
`Build-OpencvFromSource.ps1` applies patch 001 with no fallback, so a drifted patch throws an hour into
media-core: run `Test-PatchesApplyClean.ps1` after every pin bump.

<!-- generated:patch-register.windows-opencv:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WN1](#wn1) | opencv/opencv | FindONNX: `add_library` for the IMPORTED ORT target | `windows/scripts/patches/opencv/001-cmake-clang-cl-compat.patch` | required | the configure fails on the chain ORT's imported target | filed; [opencv/opencv#31834](https://github.com/opencv/opencv/issues/31834) open | OPENCV_VERSION at the first release with the FindONNX fix | add your own review comment, then mark it ready |
| [WN2](#wn2) | opencv/opencv | NEON dotprod and fp16 probes accept clang-cl | `windows/scripts/build/Build-OpencvFromSource.ps1::Invoke-OpencvArmPatches` | required | arm64 loses the NEON fp16 and dotprod dispatch | filed; [opencv/opencv#31836](https://github.com/opencv/opencv/issues/31836) open, [opencv/opencv#25052](https://github.com/opencv/opencv/issues/25052) open | OPENCV_VERSION at the first release whose probes accept clang-cl | add your own review comment, then mark it ready |
| [WN3](#wn3) | opencv/opencv | CUDA allowed under clang-cl; clang-only flags kept from nvcc's host pass | `windows/scripts/patches/opencv/001-cmake-clang-cl-compat.patch` | workaround | OpenCV turns CUDA off for the clang-cl lane | wont-file; patch 001, hunks 3 to 5 | n/a: upstream refuses clang-cl as nvcc host on purpose | keep local |
| [WN4](#wn5) | opencv/opencv | CMP0146 and CMP0148 set to `NEW` | `windows/scripts/patches/opencv/001-cmake-clang-cl-compat.patch` | workaround | CMake 4 deprecation noise; CMP0148 NEW is what needs the FindPythonInterp stub | wont-file; patch 001, hunk 1 | n/a: local policy, never retires | drop the CMP0148 part with the stub (WN5) |
| [WN5](#wn5) | opencv/opencv | a stub `FindPythonInterp.cmake` | `windows/scripts/build/Build-OpencvFromSource.ps1::Initialize-OpencvPython` | workaround | the configure misses FindPythonInterp once hunk 1 sets CMP0148 to NEW | wont-file | n/a: the cause is ours | drop the stub and hunk 1's CMP0148 change |
| [WN6](#wn6) | opencv/opencv | arm64 `softfloat.cpp` typedefs become macros | `windows/scripts/build/Build-OpencvFromSource.ps1::Invoke-OpencvSoftfloatPatch` | workaround | `arm_neon.h` fails with a `__builtin_bit_cast` error on arm64 | filed; [opencv/opencv#31852](https://github.com/opencv/opencv/issues/31852) draft | OPENCV_VERSION at the first release with #31852 | the owner marks #31852 ready |
| [WN7](#opencvopencv-and-opencv_contrib) | opencv/opencv | NEON probe flags given as cache overrides | `windows/scripts/build/Build-OpencvFromSource.ps1::CPU_NEON_DOTPROD_FLAGS_ON` | workaround | the arm64 probes get GCC's flag syntax | filed; [opencv/opencv#31836](https://github.com/opencv/opencv/issues/31836) open; WN2's PR; it leaves out bf16 and i8mm | OPENCV_VERSION at the first release that passes clang-cl the flags | once it merges, drop the dotprod and fp16 overrides |
| [WN8](#opencvopencv-and-opencv_contrib) | opencv/opencv | `/FIcstring` and `/D_USE_MATH_DEFINES` on the configure line | `windows/scripts/build/Build-OpencvFromSource.ps1::/FIcstring`, `windows/scripts/build/Build-OpencvFromSource.ps1::_USE_MATH_DEFINES` | workaround | carotene misses `M_PI` and sources miss `<cstring>` | wont-file | n/a: local policy, never retires | keep local |
| [WN9](#opencvopencv-and-opencv_contrib) | opencv/opencv | gapi delay-loads dxcore, d3d12, dxgi and DirectML | `windows/scripts/patches/opencv/cmake-hooks/POST_CREATE_MODULE_LIBRARY_opencv_gapi.cmake` | policy | opencv_gapi hard-imports DLLs Server Core lacks | wont-file | n/a: local policy, never retires | keep local (Server Core) |
| [WN10](#wn10) | opencv/opencv | pkg-config on Windows for the chain FFmpeg | `windows/scripts/patches/opencv/pkgconfig-shim.cmake` | workaround | videoio does not find the chain FFmpeg | wont-file | n/a: upstream runs pkg-config only on UNIX on purpose | keep local |
| [WN11](#opencvopencv-and-opencv_contrib) | opencv/opencv | ORT header tree staged; dnn's ORT download blocked | `windows/scripts/build/Build-OpencvFromSource.ps1::HAVE_ONNXRUNTIME pre-empts` | policy | dnn fetches a second ONNX Runtime | wont-file | n/a: the one-ORT rule | keep local |
| [WN12](#wn12) | opencv/opencv_contrib | software popcount on `_M_ARM64` in cudafilters | `windows/scripts/patches/opencv_contrib/002-arm64-cudafilters-popcount.patch` | required | the arm64 CUDA build fails on the x86 `_mm_popcnt_u64` | filed; [opencv/opencv_contrib#4334](https://github.com/opencv/opencv_contrib/issues/4334) open | OPENCV_VERSION at the first release with an ARM64 popcount | add your own review comment, then mark it ready |
| [WN13](#wn13) | opencv/opencv_contrib | gapi fluid: `_mm_setr_epi64x` only for real MSVC | `windows/scripts/patches/opencv_contrib/003-gapi-fluid-clangcl-setr-epi64x.patch` | required | the AVX2 build fails on an intrinsic clang-cl lacks | filed; [opencv/opencv_contrib#4333](https://github.com/opencv/opencv_contrib/issues/4333) open | OPENCV_VERSION at the first release with the clang guard | add your own review comment, then mark it ready |
| [WN54](#wn54) | opencv/opencv | bundled libpng raised to 1.6.59 | `windows/scripts/patches/opencv/002-libpng-1.6.59.patch` | policy | the bundled libpng 1.6.57 has CVE-2026-46675 | fixed-upstream; [opencv/opencv#31381](https://github.com/opencv/opencv/issues/31381) merged; on 4.x only; 5.x bundles 1.6.57 | OPENCV_VERSION at a release bundling libpng 1.6.59 | drop it at that release |

<!-- generated:patch-register.windows-opencv:end -->

## iree-org/iree

Pin: `IREE_VERSION`. Repo: <https://github.com/iree-org/iree>. IREE enforces DCO, so every PR
needs a sign-off.

<!-- generated:patch-register.windows-iree:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WN14](#wn14) | iree-org/iree | ELF trampoline: `MATCHES 64` becomes x64 only | `windows/scripts/build/Build-IreeFromSource.ps1::MSVC_C_ARCHITECTURE_ID MATCHES 64` | required | arm64 assembles the x64 MASM trampoline and fails | filed; [iree-org/iree#25531](https://github.com/iree-org/iree/issues/25531) open | IREE_VERSION at the first release with the x64 match | address feedback on #25531 |
| [WN15](#wn15) | iree-org/iree | i8mm ukernel tile drops `ALWAYS_INLINE inline` | `windows/scripts/build/Build-IreeFromSource.ps1::iree_uk_mmt4d_tile_s8s4s32_1x8x16_arm_64_i8mm` | required | the arm64 link misses the tile symbol | filed; [iree-org/iree#25532](https://github.com/iree-org/iree/issues/25532) open | IREE_VERSION at the first release with the linkage fix | address feedback on #25532 |
| [WN16](#wn16) | iree-org/iree | literal `ml64` becomes `${IREE_MASM_COMPILER}` | `windows/scripts/build/Build-IreeFromSource.ps1::IREE_MASM_COMPILER` | required | the build needs MSVC's ml64, which the clang lane lacks | filed; [iree-org/iree#25538](https://github.com/iree-org/iree/issues/25538) open | IREE_VERSION at the first release with a MASM variable | mark it ready |
| [WN17](#iree-orgiree) | iree-org/iree | genrule `python3` becomes `${Python3_EXECUTABLE}` | `windows/scripts/build/Build-IreeFromSource.ps1::Set-IreeGenrulePython` | required | genrules fail: no image has a bare `python3` | filed; [iree-org/iree#25536](https://github.com/iree-org/iree/issues/25536) open | IREE_VERSION at the first release with the configured Python | mark it ready |
| [WN18](#iree-orgiree) | iree-org/iree | AVX-512 ukernel flags for clang-cl | `windows/scripts/build/Build-IreeFromSource.ps1::Set-IreeX86KernelCmakeFlags` | policy | our ISA floor overrides the kernels' `/arch` | wont-file | n/a: local policy, never retires | keep local |
| [WN19](#wn19) | iree-org/iree | HIP loader tries `amdhip64_7.dll` and `_6`, resetting the path per name | `windows/scripts/build/Build-IreeFromSource.ps1::Invoke-IreeHipDylibNamePatch` | required | the HIP driver finds no TheRock or Adrenalin runtime | filed; [iree-org/iree#25535](https://github.com/iree-org/iree/issues/25535) open; no HIP device to test on | IREE_VERSION at the first release that knows the versioned DLLs | mark it ready |
| [WN20](#wn20) | iree-org/iree | local ROCm device bitcode path, empty test chip | `windows/scripts/build/Build-IreeFromSource.ps1::Get-IreeRocmDeviceBitcodeArg` | policy | nothing now; the default download works since v3.14.0 | fixed-upstream; [iree-org/iree#25133](https://github.com/iree-org/iree/issues/25133) merged | IREE_VERSION v3.14.0, already pinned | keep only as an offline path, or drop it |
| [WN21](#wn21) | iree-org/iree | `CleanEggInfo` no longer deletes the egg-info | `windows/scripts/build/Build-IreeFromSource.ps1::Edit-IreeCleanEggInfo` | workaround | the wheel build loses the egg-info it just made | not-filed; one wheel build runs egg_info once; not reproducible outside | n/a: no upstream fix yet | drop it after an IREE wheel build without it |
| [WN22](#iree-orgiree) | iree-org/iree | abi3 off for the free-threaded twin | `windows/scripts/build/Build-IreeFromSource.ps1::Get-IreeFreeThreadedCmakeArgs` | required | the `cpXYt` twin builds abi3 modules it cannot load | filed; [iree-org/iree#25537](https://github.com/iree-org/iree/issues/25537) open | n/a: no upstream fix yet | mark it ready |
| [WN23](#wn23) | iree-org/iree | host tools copied to names without `.exe` | `windows/scripts/build/Build-IreeFromSource.ps1::IREE names host tools without .exe` | required | every Windows cross build misses its host tools | filed; [iree-org/iree#25534](https://github.com/iree-org/iree/issues/25534) open | IREE_VERSION at the first release that adds `.exe` | mark it ready |
| [WN24](#iree-orgiree) | iree-org/iree | `enable-ehsc.cmake` project include | `windows/scripts/patches/iree/enable-ehsc.cmake` | workaround | nanobind compiles without `/EH` and fails | wont-file | n/a: no upstream fix yet | keep local; report to MLIR if it recurs |
| [WN25](#iree-orgiree) | iree-org/iree | compiler-rt builtins on the link line; DIA SDK off | `windows/scripts/build/Build-IreeFromSource.ps1::Get-IreeCompilerRtCmakeArgs`, `windows/scripts/build/Build-IreeFromSource.ps1::-DLLVM_ENABLE_DIA_SDK=OFF` | workaround | lld-link misses `__udivti3`; DIA dies on `atlbase.h` | wont-file | n/a: local policy, never retires | keep local |

<!-- generated:patch-register.windows-iree:end -->

## Evidence

Each entry is what a check of upstream's current code found for one row.

- <a id="wn1"></a>WN1, FindONNX: FindONNX still calls `ocv_add_library` for an IMPORTED target on 5.x.
  Filed as the draft [opencv#31834](https://github.com/opencv/opencv/pull/31834).
  [`FindONNX.cmake:52`](https://github.com/opencv/opencv/blob/a27e213/cmake/FindONNX.cmake#L52)
- <a id="wn2"></a>WN2, NEON probes: the NEON dotprod and fp16 probes still exclude Windows ARM64 wholesale, and
  #25052 is open. The draft [opencv#31836](https://github.com/opencv/opencv/pull/31836)
  enables clang-cl only, passes it the dotprod and fp16 flags, and detects both at run time.
  [`cpu_neon_dotprod.cpp:3`](https://github.com/opencv/opencv/blob/a27e213/cmake/checks/cpu_neon_dotprod.cpp#L3),
  [opencv#25052](https://github.com/opencv/opencv/issues/25052)
- <a id="wn3"></a>WN3, CUDA under clang-cl: OpenCV turns CUDA off for Clang outside UNIX on purpose, and nvcc does
  not support clang-cl as host compiler. Large effort, low odds.
  [`OpenCVDetectCUDA.cmake:6`](https://github.com/opencv/opencv/blob/a27e213/cmake/OpenCVDetectCUDA.cmake#L6),
  [`OpenCVDetectCUDALanguage.cmake:23`](https://github.com/opencv/opencv/blob/a27e213/cmake/OpenCVDetectCUDALanguage.cmake#L23)
- <a id="wn5"></a>WN4 and WN5, FindPythonInterp: the cause is ours. OpenCV sets `CMP0148` to OLD, and CMake still
  ships FindPythonInterp. Our hunk 1 sets `CMP0148` to NEW and so forces the stub; drop that hunk and the stub.
  [`CMakeLists.txt:91`](https://github.com/opencv/opencv/blob/a27e213/CMakeLists.txt#L91)
- <a id="wn6"></a>WN6, softfloat: the `float32_t` and `float64_t` typedefs in `softfloat.cpp` still clash with
  `arm_neon.h` under clang-cl arm64. The draft [opencv#31852](https://github.com/opencv/opencv/pull/31852) fixes it;
  our macro hack is not upstream material.
  [`softfloat.cpp:149`](https://github.com/opencv/opencv/blob/de043f6/modules/core/src/softfloat.cpp#L149)
- <a id="wn10"></a>WN10, pkg-config: OpenCV runs pkg-config only under UNIX or MinGW on purpose. Our shim runs
  through `CMAKE_PROJECT_INCLUDE` with no source patch, so there is little to gain upstream.
  [`CMakeLists.txt:711`](https://github.com/opencv/opencv/blob/de043f6/CMakeLists.txt#L711)
- <a id="wn12"></a>WN12, popcount: `wavelet_matrix_2d.cuh` still calls `_mm_popcnt_u64` under `_MSC_VER`, which
  ARM64 lacks, on 5.x. Only Windows ARM64 CUDA needs the draft [opencv_contrib#4334](https://github.com/opencv/opencv_contrib/pull/4334).
  [`wavelet_matrix_2d.cuh:704`](https://github.com/opencv/opencv_contrib/blob/2f5266f/modules/cudafilters/src/cuda/wavelet_matrix_2d.cuh#L704-L707)
- <a id="wn13"></a>WN13, gapi fluid: `gfluidcore_simd_sse41.hpp` still takes `_mm_setr_epi64x` for any `_MSC_VER`,
  which clang-cl lacks. Filed as the draft [opencv_contrib#4333](https://github.com/opencv/opencv_contrib/pull/4333) on 5.x, where G-API moved.
  [`gfluidcore_simd_sse41.hpp:307`](https://github.com/opencv/opencv_contrib/blob/0a2b6ca/modules/gapi/src/backends/fluid/gfluidcore_simd_sse41.hpp#L307)
- <a id="wn54"></a>WN54, bundled libpng: 5.x still has 1.6.57 (CVE-2026-46675). The patch takes the `.c` and `.h`
  files of the 4.x bump ([opencv#31381](https://github.com/opencv/opencv/pull/31381)), which makes them match libpng
  1.6.59.
- <a id="wn14"></a>WN14, ELF trampoline: `main` still tests `MSVC_C_ARCHITECTURE_ID MATCHES 64`, which ARM64 also
  matches. Filed as [iree#25531](https://github.com/iree-org/iree/pull/25531).
  [iree `CMakeLists.txt:98`](https://github.com/iree-org/iree/blob/fa45ae416ca5d7d333ea965b14a063324845db89/runtime/src/iree/hal/local/elf/CMakeLists.txt#L98)
- <a id="wn15"></a>WN15, i8mm tile: the s8s4s32 i8mm tile is still `ALWAYS_INLINE inline` but is used by address,
  so clang-cl emits no symbol. Filed as [iree#25532](https://github.com/iree-org/iree/pull/25532).
  [iree `mmt4d_arm_64_i8mm.c:118`](https://github.com/iree-org/iree/blob/fa45ae416ca5d7d333ea965b14a063324845db89/runtime/src/iree/builtins/ukernel/arch/arm_64/mmt4d_arm_64_i8mm.c#L118)
- <a id="wn16"></a>WN16, ml64: `main` still calls a literal `ml64`. A variable defaulting to `ml64` allows llvm-ml
  and cross builds: the draft [iree#25538](https://github.com/iree-org/iree/pull/25538).
  [iree `CMakeLists.txt:108`](https://github.com/iree-org/iree/blob/fa45ae416ca5d7d333ea965b14a063324845db89/runtime/src/iree/hal/local/elf/CMakeLists.txt#L108)
- <a id="wn19"></a>WN19, HIP loader: the HIP driver knows only `amdhip64.dll` although TheRock ships
  `amdhip64_7.dll`, and the name loop does not reset the path buffer. The draft
  [iree#25535](https://github.com/iree-org/iree/pull/25535) fixes both.
  [iree `dynamic_symbols.c:21`](https://github.com/iree-org/iree/blob/fa45ae416ca5d7d333ea965b14a063324845db89/runtime/src/iree/hal/drivers/hip/dynamic_symbols.c#L21-L27)
- <a id="wn20"></a>WN20, device bitcode: the default bitcode download uses AMD's official package with a SHA256
  since #25133, in v3.14.0, which we pin. Our local path is offline comfort only.
  [iree#25133](https://github.com/iree-org/iree/pull/25133)
- <a id="wn21"></a>WN21, CleanEggInfo: the error needs `egg_info` twice in one process, where setuptools' `mkpath` cache
  skips the removed directory; one `pip wheel` runs it once. Drop the edit after an IREE wheel build without it.
  [iree `setup.py:390`](https://github.com/iree-org/iree/blob/fa45ae416ca5d7d333ea965b14a063324845db89/compiler/setup.py#L390-L400)
- <a id="wn23"></a>WN23, host tools: `flatbuffer_c_library` and `iree_c_embed_data` add no `.exe` to
  `IREE_HOST_BIN_DIR`, unlike `iree_import_binary`, so every Windows cross build fails.
  Filed as the draft [iree#25534](https://github.com/iree-org/iree/pull/25534).
  [`flatbuffer_c_library.cmake:91`](https://github.com/iree-org/iree/blob/fa45ae416ca5d7d333ea965b14a063324845db89/build_tools/cmake/flatbuffer_c_library.cmake#L91),
  [`iree_c_embed_data.cmake:98`](https://github.com/iree-org/iree/blob/fa45ae416ca5d7d333ea965b14a063324845db89/build_tools/cmake/iree_c_embed_data.cmake#L98)
