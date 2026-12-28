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
| [WN1](#wn1) | opencv/opencv | FindONNX: `add_library` for the IMPORTED ORT target | `windows/scripts/patches/opencv/001-cmake-clang-cl-compat.patch` | required | the configure fails on the chain ORT's imported target | fixed-upstream; [opencv/opencv#31834](https://github.com/opencv/opencv/issues/31834) merged; merged on 5.x; 5.1.0 still calls ocv_add_library; shares patch 001 with WN3, so retirement is FindONNX-hunk-scoped | OPENCV_VERSION at the first 5.x release verified to contain #31834 | keep at 5.1.0; at a verified containing release, drop only this hunk after clean pinned build + imported-ORT artifact/linkage + runtime A/B; keep WN3's hunks 2-4 |
| [WN2](#wn2) | opencv/opencv | NEON dotprod and fp16 probes accept clang-cl | `windows/scripts/build/Build-OpencvFromSource.ps1::Invoke-OpencvArmPatches` | required | arm64 loses the NEON fp16 and dotprod dispatch | filed; [opencv/opencv#31836](https://github.com/opencv/opencv/issues/31836) open, [opencv/opencv#25052](https://github.com/opencv/opencv/issues/25052) open; local probe edit covers FP16/DOTPROD; the prepared clang-only draft differs from the filed PR's MSVC dotprod/runtime-detection scope and needs current-pin revalidation | OPENCV_VERSION at a verified release containing #31836's probe guards | await remaining maintainer/CI review; require containing-pin and clean effective-pin configure+build+artifact+runtime A/B |
| [WN3](#wn3) | opencv/opencv | CUDA allowed under clang-cl; clang-only flags kept from nvcc's host pass | `windows/scripts/patches/opencv/001-cmake-clang-cl-compat.patch` | workaround | OpenCV turns CUDA off for the clang-cl lane | wont-file; patch 001, hunks 2-4 of 4; WN1 owns the separate FindONNX hunk | n/a: upstream refuses clang-cl as nvcc host on purpose | keep local; never drop shared patch 001 while these CUDA hunks are still required |
| [WN6](#wn6) | opencv/opencv | arm64 `softfloat.cpp` typedefs become macros | `windows/scripts/build/Build-OpencvFromSource.ps1::Invoke-OpencvSoftfloatPatch` | workaround | `arm_neon.h` fails with a `__builtin_bit_cast` error on arm64 | filed; [opencv/opencv#31852](https://github.com/opencv/opencv/issues/31852) draft | OPENCV_VERSION at a verified release containing #31852 | await maintainer evaluation of supplied repro; require containing-pin and clean effective-pin configure+build+artifact+ARM64-runtime A/B |
| [WN7](#wn7) | opencv/opencv | NEON FP16/DOTPROD/BF16 probe cache overrides | `windows/scripts/build/Build-OpencvFromSource.ps1::CPU_NEON_FP16_FLAGS_ON`, `windows/scripts/build/Build-OpencvFromSource.ps1::CPU_NEON_DOTPROD_FLAGS_ON`, `windows/scripts/build/Build-OpencvFromSource.ps1::CPU_NEON_BF16_FLAGS_ON` | workaround | arm64 probes get GCC syntax; BF16 is independent | filed; [opencv/opencv#31836](https://github.com/opencv/opencv/issues/31836) open; #31836: fp16/dotprod only; bf16 independent; #24745 skips MSVC merging; #25930 adds no NEON flags; 5.1.0 containment unproven | OPENCV_VERSION with verified #31836 containment for fp16/dotprod only; bf16: independent manual policy | no present narrowing or removal; future fp16/dotprod retirement needs verified #31836 containment and clean effective-pin configure+build+artifact+runtime A/B; BF16 stays independent manual policy |
| [WN8](#wn8) | opencv/opencv | `/D_USE_MATH_DEFINES` on the arm64 configure line | `windows/scripts/build/Build-OpencvFromSource.ps1::_USE_MATH_DEFINES` | workaround | carotene misses `M_PI` | fixed-upstream; [opencv/opencv#30567](https://github.com/opencv/opencv/issues/30567) merged; merged on 5.x; 5.1.0 carries the same carotene guard/define; local /D is broader global C/CXX; detector and removal A/B are unproven | OPENCV_VERSION at the first 5.x release verified to contain #30567's CV_CLANG_CL detection and carotene define | keep the broader flag pending detector verification and clean pinned build + artifact + runtime A/B; do not file a duplicate of #30567 |
| [WN9](#opencvopencv-and-opencv_contrib) | opencv/opencv | gapi delay-loads dxcore, d3d12, dxgi and DirectML | `windows/scripts/patches/opencv/cmake-hooks/POST_CREATE_MODULE_LIBRARY_opencv_gapi.cmake` | policy | opencv_gapi hard-imports DLLs Server Core lacks | wont-file | n/a: local policy, never retires | keep local (Server Core) |
| [WN10](#wn10) | opencv/opencv | pkg-config on Windows for the chain FFmpeg | `windows/scripts/patches/opencv/pkgconfig-shim.cmake` | workaround | videoio does not find the chain FFmpeg | wont-file | n/a: upstream runs pkg-config only on UNIX on purpose | keep local |
| [WN11](#wn11) | opencv/opencv | ORT header tree staged; ORT config package disabled | `windows/scripts/build/Build-OpencvFromSource.ps1::New-OpencvOrtNestedInclude`, `windows/scripts/build/Build-OpencvFromSource.ps1::Get-OpencvOrtCmakeArgs` | policy | the chain ships one ORT; FindONNX would link the DLL its config package exports | wont-file; local one-ORT header/package policy; the HAVE_ONNXRUNTIME download preset is split to WN57 | n/a: the one-ORT rule | keep local; do not drop header staging or package disables with WN57 |
| [WN57](#wn57) | opencv/opencv | dnn's ORT download pre-empted with HAVE_ONNXRUNTIME=ON | `windows/scripts/build/Build-OpencvFromSource.ps1::-DHAVE_ONNXRUNTIME=ON` | workaround | dnn fetches a second ONNX Runtime instead of using the chain tree | fixed-upstream; [opencv/opencv#31339](https://github.com/opencv/opencv/issues/31339) merged; fixed after 5.1.0; current 5.1.0 still needs the preset; Linux 65 tracks the same upstream fix | OPENCV_VERSION at the first 5.x release verified to contain #31339 | keep at 5.1.0; at a verified containing release, drop only this flag after clean pinned build + one-ORT artifact/linkage + runtime A/B; keep WN11's policy |
| [WN12](#wn12) | opencv/opencv_contrib | software popcount on `_M_ARM64` in cudafilters | `windows/scripts/patches/opencv_contrib/002-arm64-cudafilters-popcount.patch` | required | the arm64 CUDA build fails on the x86 `_mm_popcnt_u64` | filed; [opencv/opencv_contrib#4334](https://github.com/opencv/opencv_contrib/issues/4334) open | OPENCV_VERSION at the first release with an ARM64 popcount | address review feedback |
| [WN13](#wn13) | opencv/opencv_contrib | gapi fluid: `_mm_setr_epi64x` only for real MSVC | `windows/scripts/patches/opencv_contrib/003-gapi-fluid-clangcl-setr-epi64x.patch` | required | the AVX2 build fails on an intrinsic clang-cl lacks | filed; [opencv/opencv_contrib#4333](https://github.com/opencv/opencv_contrib/issues/4333) open | OPENCV_VERSION at a verified release containing the #4333 clang guards | await human review and clean effective-pin configure+build+artifact+AVX2-runtime A/B |
| [WN54](#wn54) | opencv/opencv | bundled libpng raised to 1.6.59 | `windows/scripts/patches/opencv/002-libpng-1.6.59.patch` | policy | the bundled libpng 1.6.57 has CVE-2026-46675 | filed; [opencv/opencv#31587](https://github.com/opencv/opencv/issues/31587) open, [opencv/opencv#31381](https://github.com/opencv/opencv/issues/31381) merged; 5.1.0 bundles 1.6.57; #31587 is open on 5.x; #31381 merged on 4.x only | OPENCV_VERSION at the first 5.x release bundling libpng 1.6.59 or later | keep patch 002 until a carrying 5.x release and clean pinned build + bundled-libpng artifact/version + runtime PNG A/B |

<!-- generated:patch-register.windows-opencv:end -->

## iree-org/iree

Pin: `IREE_VERSION`. Repo: <https://github.com/iree-org/iree>. IREE enforces DCO, so every PR
needs a sign-off.

<!-- generated:patch-register.windows-iree:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WN14](#wn14) | iree-org/iree | ELF trampoline: `MATCHES 64` becomes x64 only | `windows/scripts/build/Build-IreeFromSource.ps1::MSVC_C_ARCHITECTURE_ID MATCHES 64` | required | arm64 assembles the x64 MASM trampoline and fails | filed; [iree-org/iree#25531](https://github.com/iree-org/iree/issues/25531) open; filed #25531 is open; prepared proof is historical v3.11/e09064b, not current 3.15.0 evidence | IREE_VERSION at the first release with the x64 match | address feedback on #25531; revalidate the prepared proof on the current pin before reuse or removal |
| [WN15](#wn15) | iree-org/iree | i8mm ukernel tile drops `ALWAYS_INLINE inline` | `windows/scripts/build/Build-IreeFromSource.ps1::iree_uk_mmt4d_tile_s8s4s32_1x8x16_arm_64_i8mm` | required | the arm64 link misses the tile symbol | filed; [iree-org/iree#25532](https://github.com/iree-org/iree/issues/25532) open; filed #25532 is open; prepared proof is historical v3.11/e09064b, not current 3.15.0 evidence | IREE_VERSION at the first release with the linkage fix | address feedback on #25532; revalidate the prepared proof on the current pin before reuse or removal |
| [WN16](#wn16) | iree-org/iree | literal `ml64` becomes `${IREE_MASM_COMPILER} -m64` with llvm-ml selection | `windows/scripts/build/Build-IreeFromSource.ps1::IREE_MASM_COMPILER` | required | the build needs MSVC's ml64, which the clang lane lacks | filed; [iree-org/iree#25538](https://github.com/iree-org/iree/issues/25538) open | IREE_VERSION at a verified release covering the MASM variable, -m64 and llvm-ml selection | await human review; clean effective-pin configure+build+artifact+runtime A/B must cover every local hunk element |
| [WN17](#wn17) | iree-org/iree | genrule rootpath `python3` uses `${Python3_EXECUTABLE}` | `windows/scripts/build/Build-IreeFromSource.ps1::Set-IreeGenrulePython` | required | genrules fail: no image has a bare `python3` | filed; [iree-org/iree#25536](https://github.com/iree-org/iree/issues/25536) open | IREE_VERSION at a verified release with equivalent genrule coverage | await human review; prove central/rootpath coverage equivalence and clean effective-pin configure+build+artifact+runtime A/B |
| [WN18](#iree-orgiree) | iree-org/iree | AVX-512 ukernel flags for clang-cl | `windows/scripts/build/Build-IreeFromSource.ps1::Set-IreeX86KernelCmakeFlags` | policy | our ISA floor overrides the kernels' `/arch` | wont-file | n/a: local policy, never retires | keep local |
| [WN19](#wn19) | iree-org/iree | HIP loader tries `amdhip64_7.dll` and `_6`, resetting the path per name | `windows/scripts/build/Build-IreeFromSource.ps1::Invoke-IreeHipDylibNamePatch` | required | the HIP driver finds no TheRock or Adrenalin runtime | filed; [iree-org/iree#25535](https://github.com/iree-org/iree/issues/25535) open; no HIP device to test on | IREE_VERSION at a verified release containing both #25535 loader edits | await human review; require containing-pin and clean effective-pin configure+build+artifact+AMD-device-runtime A/B |
| [WN22](#wn22) | iree-org/iree | abi3 off for the free-threaded twin | `windows/scripts/build/Build-IreeFromSource.ps1::-DIREE_ENABLE_PYTHON_STABLE_ABI=OFF`, `windows/scripts/build/Build-IreeFromSource.ps1::-DMLIR_ENABLE_PYTHON_STABLE_ABI=OFF` | required | the `cpXYt` twin builds abi3 modules it cannot load | fixed-upstream; [iree-org/iree#25537](https://github.com/iree-org/iree/issues/25537) merged; merged; v3.15.0 lacks the SOABI regex and does not clear reused-tree cached ON; containing release unverified; WN60 independent | IREE_VERSION at a verified release containing #25537 | drop only both OFF args after cache reset/fresh-tree redesign and clean same-tree configure+build+artifact+runtime A/B with free-threaded import; keep WN60 |
| [WN60](#wn60) | iree-org/iree | free-threaded twin names stable python3t.lib, clears nanobind suffixes and passes SOABI | `windows/scripts/build/Build-IreeFromSource.ps1::Get-IreeFreeThreadedCmakeArgs`, `windows/scripts/build/Build-IreeFromSource.ps1::Get-IreeTwinSoabi` | workaround | the reused GIL configure caches Python library and module suffixes that the free-threaded import cannot use | wont-file; independent of #25537; local reused-tree mechanism with no clean without-logic A/B | n/a: local reused-tree policy | keep local; A/B each stable-library, -UNB_SUFFIX and SKBUILD_SOABI element in a clean free-threaded configure/build/import before narrowing |
| [WN23](#wn23) | iree-org/iree | host tools copied to names without `.exe` | `windows/scripts/build/Build-IreeFromSource.ps1::IREE names host tools without .exe` | required | every Windows cross build misses its host tools | fixed-upstream; [iree-org/iree#25534](https://github.com/iree-org/iree/issues/25534) merged; merged; both v3.15.0 helpers omit IREE_HOST_EXECUTABLE_SUFFIX; containing release unverified | IREE_VERSION at a verified release containing #25534 | keep copies pending containing-pin and clean effective-pin Windows-cross configure+build+artifact+host-tool-runtime A/B |
| [WN24](#wn24) | iree-org/iree | `enable-ehsc.cmake` adds `/EHsc` for nanobind | `windows/scripts/patches/iree/enable-ehsc.cmake::add_compile_options` | workaround | nanobind compiles without `/EH` and fails | not-filed; host clang-cl 22.1.3 exception A/B fails without /EHsc and passes with it; pinned IREE/nanobind repro not run | IREE_VERSION at the first release whose nanobind targets enable /EHsc for clang-cl | capture the pinned IREE/nanobind failure and propose target-scoped /EHsc to IREE; keep the include meanwhile |
| [WN56](#wn56) | llvm/llvm-project | `_SILENCE_NONFLOATING_COMPLEX_DEPRECATION_WARNING` for MLIR non-floating `std::complex` | `windows/scripts/patches/iree/enable-ehsc.cmake::_SILENCE_NONFLOATING_COMPLEX_DEPRECATION_WARNING` | workaround | VS 18's STL can emit STL4037 under /WX; LLVM #191821 replaced MLIR's non-floating uses with `mlir::Complex`, but the directory-wide define may cover other instances | fixed-upstream; [llvm/llvm-project#191821](https://github.com/llvm/llvm-project/issues/191821) merged, [llvm/llvm-project#65255](https://github.com/llvm/llvm-project/issues/65255) closed, [microsoft/STL#6524](https://github.com/microsoft/STL/issues/6524) merged; #191821 carries the MLIR fix; #65255 is its report; STL#6524 is related behavior. Canonical v3.15.0 decisive headers match, but effective-pin/full-submodule coverage is unverified; STL4037 remains intentional and WN24's /EHsc is independent | IREE_VERSION v3.15.0 (canonical) with third_party/llvm-project=iree-org/llvm-project@d894eac; retirement requires verified effective-pin containment and clean pinned build+artifact+runtime A/B | keep local; verify the effective pin and full complex-use scan, then require clean define/no-define build + artifact + runtime A/B before dropping or target-narrowing; retain WN24's /EHsc |
| [WN25](#wn25) | iree-org/iree | compiler-rt builtins on the link line | `windows/scripts/build/Build-IreeFromSource.ps1::Get-IreeCompilerRtCmakeArgs` | workaround | lld-link misses `__udivti3` in `iree-profile.exe` | draft-ready; on main 28336c8 with clang-cl 22.1.3 both objects need `__udivti3` before the fix and not after, x64 and arm64; branch `fix/clang-cl-int128-division` is on the fork | IREE_VERSION at a release with the fix; the DIA half never | owner approves the exact change and text, which IREE asks for before an agent opens a pull request; drop the flags only after a clean build without them |
| [WN58](#wn58) | iree-org/iree | DIA SDK off for clang-cl | `windows/scripts/build/Build-IreeFromSource.ps1::-DLLVM_ENABLE_DIA_SDK=OFF` | policy | DIA dies on `atlbase.h` in the clang-cl build | wont-file; independent of WN25's compiler-rt draft; local toolchain policy | n/a: local toolchain policy | keep local; do not drop it with WN25 and revisit only with a clean build while DIA is enabled |

<!-- generated:patch-register.windows-iree:end -->

## Evidence

Each entry is what a check of upstream's current code found for one row.

- <a id="wn1"></a>WN1, FindONNX: [5.1.0 still calls `ocv_add_library`](https://github.com/opencv/opencv/blob/5.1.0/cmake/FindONNX.cmake#L147)
  for an IMPORTED target, while [opencv#31834](https://github.com/opencv/opencv/pull/31834) merged the
  `add_library` correction on 5.x. No saved release receipt identifies a containing tag. Keep the hunk at 5.1.0;
  at the first verified containing release, drop only it after clean pinned configure/build, imported-ORT
  artifact/linkage and runtime A/B. Patch 001's WN3 CUDA hunks 2-4 remain independent.
- <a id="wn2"></a>WN2: [opencv#31836](https://github.com/opencv/opencv/pull/31836) exceeds the local FP16/DOTPROD probe guards with MSVC DOTPROD, runtime-detection and matmul changes; WN6/WN7 stay independent. #25052/#31855 details remain incomplete. Approval is not 5.1.0 containment; await maintainer/CI review and clean effective-pin configure+build+artifact+runtime A/B.
- <a id="wn3"></a>WN3, CUDA under clang-cl: OpenCV turns CUDA off for Clang outside UNIX on purpose, and nvcc does
  not support clang-cl as host compiler. Large effort, low odds.
  [`OpenCVDetectCUDA.cmake:6`](https://github.com/opencv/opencv/blob/a27e213/cmake/OpenCVDetectCUDA.cmake#L6),
  [`OpenCVDetectCUDALanguage.cmake:23`](https://github.com/opencv/opencv/blob/a27e213/cmake/OpenCVDetectCUDALanguage.cmake#L23).
  Patch 001's hunks 2-4 of 4 stay local; WN1 owns the separate FindONNX hunk.
- <a id="wn5"></a>WN5 (retired): OpenCV skips `find_python` when `PYTHON3INTERP_FOUND` is preset, as ours
  is, so the FindPythonInterp stub and the `CMP0148` change were never reached.
  [`CMakeLists.txt:91`](https://github.com/opencv/opencv/blob/a27e213/CMakeLists.txt#L91)
- <a id="wn6"></a>WN6: draft [opencv#31852](https://github.com/opencv/opencv/pull/31852) has the same typedef-to-macro mechanism; its repro is supplied. Maintainer evaluation, 5.1.0 containment and clean effective-pin configure+build+artifact+ARM64-runtime A/B remain unproven.
- <a id="wn7"></a>WN7: #31836 covers FP16/DOTPROD only; BF16 remains independent manual policy.
  Follow-ups #24745 (MSVC merge skipped) and #25930 (no NEON flags) leave effective-5.1.0 containment unproven.
  No present narrowing or removal. FP16/DOTPROD retirement needs verified #31836 containment and clean effective-pin configure+build+artifact+runtime A/B.
- <a id="wn8"></a>WN8, carotene `M_PI`: [opencv#30567](https://github.com/opencv/opencv/pull/30567) merged
  on 5.x with a `MINGW OR CV_CLANG_CL` guard and a target-scoped `_USE_MATH_DEFINES` define. The saved
  [5.1.0 carotene file](https://github.com/opencv/opencv/blob/5.1.0/hal/carotene/CMakeLists.txt#L47-L48)
  matches the merge, but the separate compiler detector is unverified. Our `/D` flag is global C/CXX under
  `$ocvCross`, broader than upstream's `carotene_objs`; keep it pending detector verification and clean pinned
  build + artifact + runtime A/B before narrowing. Do not file a duplicate.
- <a id="wn11"></a>WN11, one ORT: nested header staging and disabling ORT's config package are local
  one-ORT policy. They are independent of the download preset and must not retire with WN57.
- <a id="wn57"></a>WN57, ORT download preset: `HAVE_ONNXRUNTIME=ON` stops dnn fetching a second ORT.
  [opencv#31339](https://github.com/opencv/opencv/pull/31339) merged the condition correction on 5.x, but
  5.1.0 still tests `NOT HAVE_ONNXRUNTIME` and no containing release is verified. Keep the preset there.
  At a verified containing release, drop only this flag after clean pinned configure/build, one-ORT
  artifact/linkage and runtime A/B; coordinate Linux record 65, while WN11's header/package policy stays independent.
- <a id="wn10"></a>WN10, pkg-config: OpenCV runs pkg-config only under UNIX or MinGW on purpose. Our shim runs
  through `CMAKE_PROJECT_INCLUDE` with no source patch, so there is little to gain upstream.
  [`CMakeLists.txt:711`](https://github.com/opencv/opencv/blob/de043f6/CMakeLists.txt#L711)
- <a id="wn12"></a>WN12, popcount: `wavelet_matrix_2d.cuh` still calls `_mm_popcnt_u64` under `_MSC_VER`, which
  ARM64 lacks, on 5.x. Only Windows ARM64 CUDA needs [opencv_contrib#4334](https://github.com/opencv/opencv_contrib/pull/4334).
  [`wavelet_matrix_2d.cuh:704`](https://github.com/opencv/opencv_contrib/blob/2f5266f/modules/cudafilters/src/cuda/wavelet_matrix_2d.cuh#L704-L707)
- <a id="wn13"></a>WN13: [opencv_contrib#4333](https://github.com/opencv/opencv_contrib/pull/4333) matches all five local guard edits. No saved human review, 5.1.0 containment or clean effective-pin configure+build+artifact+AVX2-runtime A/B exists.
- <a id="wn54"></a>WN54, bundled libpng: 5.1.0 still bundles 1.6.57 (CVE-2026-46675).
  [opencv#31587](https://github.com/opencv/opencv/pull/31587) is the open, unmerged 5.x bump to 1.6.59;
  [opencv#31381](https://github.com/opencv/opencv/pull/31381) merged only on 4.x. Patch 002 matches their shared
  `.c`/`.h` diff without CHANGES/README, and the saved static check says it applies to 5.1.0. Neither fact is a
  clean build or runtime proof. Wait for a carrying 5.x release, then require clean pinned configure/build,
  bundled-libpng artifact/version and runtime PNG A/B before removal.
- <a id="wn14"></a>WN14, ELF trampoline: `main` still tests `MSVC_C_ARCHITECTURE_ID MATCHES 64`, which ARM64 also
  matches. cl.exe is affected too. Filed as [iree#25531](https://github.com/iree-org/iree/pull/25531).
  [iree `CMakeLists.txt:98`](https://github.com/iree-org/iree/blob/fa45ae416ca5d7d333ea965b14a063324845db89/runtime/src/iree/hal/local/elf/CMakeLists.txt#L98).
  The prepared proof is historical v3.11/e09064b evidence, not current 3.15.0 proof; revalidate before reuse.
- <a id="wn15"></a>WN15, i8mm tile: the s8s4s32 i8mm tile is still `ALWAYS_INLINE inline` but is used by address,
  so cl.exe and clang-cl emit no symbol. Filed as [iree#25532](https://github.com/iree-org/iree/pull/25532).
  [iree `mmt4d_arm_64_i8mm.c:118`](https://github.com/iree-org/iree/blob/fa45ae416ca5d7d333ea965b14a063324845db89/runtime/src/iree/builtins/ukernel/arch/arm_64/mmt4d_arm_64_i8mm.c#L118).
  The prepared proof is historical v3.11/e09064b evidence, not current 3.15.0 proof; revalidate before reuse.
- <a id="wn16"></a>WN16: [iree#25538](https://github.com/iree-org/iree/pull/25538) covers only the MASM-variable portion; local `-m64`/llvm-ml selection stays independent. No saved human review, v3.15.0 containment or clean effective-pin configure+build+artifact+runtime A/B exists.
- <a id="wn17"></a>WN17: [iree#25536](https://github.com/iree-org/iree/pull/25536) proposes central `iree_genrule` handling; local recursive rootpath rewrites differ. No saved human review or v3.15.0 containment exists; compare generated commands and require clean effective-pin configure+build+artifact+runtime A/B.
- <a id="wn19"></a>WN19: [iree#25535](https://github.com/iree-org/iree/pull/25535) matches both loader edits. No saved human review, v3.15.0 containment or clean effective-pin configure+build+artifact+AMD-device-runtime A/B exists.
- <a id="wn22"></a>WN22: v3.15.0 lacks #25537's SOABI regex; containing release unverified. Reused-tree cached ON survives; require cache reset/fresh-tree redesign and clean same-tree configure+build+artifact+runtime A/B with free-threaded import. WN60 stays independent.
- <a id="wn60"></a>WN60, reused-tree Python logic: naming `python3t.lib`, clearing `NB_SUFFIX` and passing
  `SKBUILD_SOABI` are independent of #25537. They remain local while each element gets a clean
  free-threaded configure/build/import A/B; the old CMake 4.4.5 explanation is not current-pin proof.
- <a id="wn23"></a>WN23: both v3.15.0 helpers lack #25534's `${IREE_HOST_EXECUTABLE_SUFFIX}`; containing release unverified. Keep copies pending clean effective-pin Windows-cross configure+build+artifact+host-tool-runtime A/B.
- <a id="wn24"></a>WN24, `/EHsc`: host clang-cl 22.1.3 fails an exception fixture without `/EHsc` under `/WX` and passes with it. That isolates the flag from the STL define, but the pinned IREE/nanobind repro is still required before proposing a target-scoped fix.
  [`enable-ehsc.cmake`](../windows/scripts/patches/iree/enable-ehsc.cmake)
- <a id="wn56"></a>WN56, MLIR non-floating complex: [LLVM#191821](https://github.com/llvm/llvm-project/pull/191821)
  merged the `mlir::Complex` fix for [LLVM#65255](https://github.com/llvm/llvm-project/issues/65255). Saved
  canonical IREE v3.15.0 headers carry that mechanism in the two decisive files compared, but this is not
  full-submodule or ancestry proof. The checked-in Windows generated pin still names IREE v3.14.0, so regenerate
  and verify the effective pin. [STL#6524](https://github.com/microsoft/STL/pull/6524) restored non-floating
  `complex`; STL4037 remains intentional. Keep the define pending a full use scan and clean define/no-define
  build + artifact + runtime A/B. WN24's `/EHsc` is independent.
  [`enable-ehsc.cmake`](../windows/scripts/patches/iree/enable-ehsc.cmake)
- <a id="wn25"></a>WN25, `__udivti3`: two files divide `__uint128_t` whenever `__SIZEOF_INT128__` is set. clang-cl sets it,
  but the MSVC link line has no compiler-rt. Both already hold a 64-bit fallback. The [plain-diff draft](../windows/upstream/iree-int128-division-clang-cl/PR.md)
  works on `main`: with clang-cl 22.1.3 both objects need `__udivti3` before it, not after, on x64 and
  arm64. The v3.15.0 runtime links with it (clang-cl 23.1.7). Keep the flags until a clean build passes.
- <a id="wn58"></a>WN58, DIA SDK: `LLVM_ENABLE_DIA_SDK=OFF` is independent local clang-cl policy because
  DIA dies on `atlbase.h`. It does not retire with WN25; revisit only with a clean build while DIA is enabled.
