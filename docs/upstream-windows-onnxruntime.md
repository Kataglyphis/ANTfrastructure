<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Windows upstream inventory: ONNX Runtime, its plugin EPs and GenAI

ONNX Runtime and the projects around it, as the Windows chain changes them: ORT itself, the trees
it fetches, its plugin execution providers, onnxruntime-genai and llguidance. Rows come from `docs/patches/windows-onnxruntime.json`;
[the register page](patch-register.md) defines the columns.
Changes both lanes carry render once, on [the Linux page](upstream-patches-onnxruntime.md#register):
the CUDA standard option (26), the AMD GPU EP lifetime patches (104 and 105) and llguidance (111).

## microsoft/onnxruntime

Pin: `ONNXRUNTIME_VERSION` with `ONNXRUNTIME_WINDOWS_SOURCE_COMMIT`. Repo:
<https://github.com/microsoft/onnxruntime>. Every row was checked against `main`; the defect is
still there unless the status says otherwise.

<!-- generated:patch-register.windows-ort-core:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WO2](#wo2) | microsoft/onnxruntime | DML AbstractOperatorDesc members moved out of line | `windows/scripts/patches/onnxruntime/003-dml-clangcl-compat.patch`, `windows/scripts/build/Build-OnnxFromSource.ps1::Invoke-OnnxDmlClangClPatch` | required | clang rejects an incomplete-type cycle in the DirectML EP | fixed-upstream; [microsoft/onnxruntime#29741](https://github.com/microsoft/onnxruntime/issues/29741) merged; someone else's PR carries our hunks; merged after v1.32.0 | ONNXRUNTIME_VERSION at the first release with #29741 | at an ORT release with #29741, drop the hunk only after clean DML clang-cl build/EP runtime A/B; recheck its arm64 clang-cl refusal and MSVC linker default |
| [WO3](#wo3) | microsoft/onnxruntime | DML CASE_PROTO stray `##` paste dropped | `windows/scripts/patches/onnxruntime/003-dml-clangcl-compat.patch` | required | a token paste onto nothing fails outside MSVC | fixed-upstream; [microsoft/onnxruntime#29741](https://github.com/microsoft/onnxruntime/issues/29741) merged | ONNXRUNTIME_VERSION at the first release with #29741 | at an ORT release with #29741, drop the hunk only after a clean DML clang-cl build and EP runtime A/B |
| [WO4](#wo4) | microsoft/onnxruntime | DML `Dispatch<uint32_t TSize>` becomes size_t | `windows/scripts/patches/onnxruntime/003-dml-clangcl-compat.patch` | required | clang rejects the template argument type mismatch | fixed-upstream; [microsoft/onnxruntime#29741](https://github.com/microsoft/onnxruntime/issues/29741) merged | ONNXRUNTIME_VERSION at the first release with #29741 | at an ORT release with #29741, drop the hunk only after a clean DML clang-cl build and EP runtime A/B |
| [WO7](#wo7) | microsoft/onnxruntime | DML MatMul gives a 1-D right input its padded shape | `windows/scripts/patches/onnxruntime/006-dml-matmul-1d-rhs.patch`, `windows/scripts/build/Build-OnnxFromSource.ps1::006-dml-matmul` | required | a 1-D right input gives a silently wrong product | filed; [microsoft/onnxruntime#34750](https://github.com/microsoft/onnxruntime/issues/34750) open; new test fails without the fix on an RTX 2080 | ONNXRUNTIME_VERSION at the first release with the fix | address review feedback |
| [WO8](#wo8) | microsoft/onnxruntime | pybind target gets Py_GIL_DISABLED=1 | `windows/scripts/patches/onnxruntime/007-pybind-free-threaded-define.patch`, `windows/scripts/build/Build-OnnxFromSource.ps1::007-pybind` | required | the cross-built free-threaded twin builds without the define | filed; [microsoft/onnxruntime#34777](https://github.com/microsoft/onnxruntime/issues/34777) open; CMake 4.4.5 and newer add no define when cross-compiling | ONNXRUNTIME_VERSION at the first release with the fix | address review feedback |
| [WO9](#wo9) | microsoft/onnxruntime | CUDA plugin force-includes keyed on the frontend variant | `windows/scripts/patches/onnxruntime/008-cuda-plugin-clangcl-force-include.patch`, `windows/scripts/build/Build-OnnxFromSource.ps1::008-cuda-plugin` | required | clang-cl gets GCC's -include and the CUDA plugin fails | filed; [microsoft/onnxruntime#34752](https://github.com/microsoft/onnxruntime/issues/34752) open | ONNXRUNTIME_VERSION at the first release with the fix | wait for the approval; the first review found nothing |
| [WO11](#wo11) | microsoft/onnxruntime | DML redist directory lower-cased | `windows/scripts/build/Build-OnnxFromSource.ps1::arm64-win and ARM64-win` | required | Ninja cannot find the ARM64 DirectML redist | filed; [microsoft/onnxruntime#34751](https://github.com/microsoft/onnxruntime/issues/34751) open; not rebuilt for ARM64 | ONNXRUNTIME_VERSION at the first release with the fix | address review feedback |
| [WO12](#wo12) | microsoft/onnxruntime | MLAS arm64 asm rule assembles the GNU .S twins | `windows/scripts/build/Build-OnnxFromSource.ps1::Edit-MlasArm64AsmRule` | workaround | a clang-only cross has no armasm64 for MLAS | wont-file | n/a: toolchain choice, never retires | keep |
| [WO13](#wo13) | microsoft/onnxruntime | build.ninja drops cl-only flags | `windows/scripts/modules/WindowsSourceBuild.Patches.psm1::OrtMsvcOnlyFlags` | workaround | cl-only flags turn into clang-cl errors | wont-file | n/a: toolchain choice, never retires | keep |
| [WO14](#wo14) | microsoft/onnxruntime | per-TU SIMD flags on the MLAS kernels | `windows/scripts/build/Build-OnnxFromSource.ps1::Per-TU SIMD for MLAS kernels` | policy | global SIMD flags crash hosts below the ISA floor | wont-file | n/a: arm64 stays; the amd64 half goes at the first ORT release after v1.32.0 | keep |
| [WO16](#wo16) | microsoft/onnxruntime | clone falls back to our mirror, then the ROCm fork | `windows/scripts/modules/WindowsSourceBuild.Common.psm1::ONNXRUNTIME_MIRROR_REPO` | policy | a failed upstream clone stops the lane | wont-file | n/a: local choice, never retires | keep; commit and VERSION_NUMBER stay asserted |

<!-- generated:patch-register.windows-ort-core:end -->

## Trees ORT fetches

<!-- generated:patch-register.windows-ort-trees:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WO15](#wo15) | NVIDIA/cutlass | CUTLASS 4.7's `is_reference` specialization warning is suppressed | `windows/scripts/build/Build-OnnxFromSource.ps1::invalid-specialization`, `windows/scripts/modules/WindowsSourceBuild.Common.psm1::Get-OrtPluginEpCmakeArgs`, `windows/scripts/build/Build-OrtQnnEpFromSource.ps1::Get-OrtPluginEpCmakeArgs`, `windows/scripts/build/Build-OrtTensorRtEpFromSource.ps1::Get-OrtPluginEpCmakeArgs` | workaround | CUTLASS 4.7's forbidden STL specialization fails under /WX; plugin EPs share the flag | fixed-upstream; [NVIDIA/cutlass#3896](https://github.com/NVIDIA/cutlass/issues/3896) merged; PR #3896 moved the specialization into cute's own trait in v4.9.0; ORT v1.32.0 deps.txt still pins v4.7.0; host clang-cl 22.1.3 minimal A/B reproduces the old failure and the 4.9 pattern passing | ONNXRUNTIME_VERSION once its deps.txt pins CUTLASS v4.9.0 or later | keep the suppression at CUTLASS 4.7.0; at a 4.9+ ORT bump run clean ORT, QNN and TensorRT EP builds without it, and drop only the flag no consumer needs |
| [WO18](#wo18) | NVIDIA/cutlass | uint128.h `_udiv128` guard gains !defined(__clang__) | `windows/scripts/build/Build-OnnxFromSource.ps1::_udiv128` | required | clang-cl lacks the _udiv128 intrinsic | filed; [NVIDIA/cutlass#4133](https://github.com/NVIDIA/cutlass/issues/4133) open | n/a: CUTLASS follows ORT's deps.txt, no fix yet | address review feedback |
| [WO20](#wo20) | ARM-software/kleidiai | MARMASM compile rule sent to the GNU asm shim | `windows/scripts/build/Build-OnnxFromSource.ps1::CMAKE_ASM_MARMASM_COMPILE_OBJECT` | workaround | KleidiAI's arm64 assembly needs armasm64, which a clang-only cross lacks | wont-file; ORT v1.32.0 pins v1.30.0 with no compile rule; v1.31.0 and main add an MSVC cl.exe+armasm64 rule, so the local editor throws for rederivation | ONNXRUNTIME_VERSION once its deps.txt moves from KleidiAI v1.30.0; v1.31.0 requires a new toolchain decision | keep at v1.30.0; at every ORT deps bump re-read KleidiAI CMakeLists and rederive the GNU shim; never overwrite v1.31.0's own MSVC rule |
| [WO21](#wo21) | google/dawn | ORT's Dawn patches re-applied; a prebuilt DXC branch | `windows/scripts/build/Build-OnnxFromSource.ps1::DAWN_PREBUILT_DXC_DIR` | workaround | the rocm WebGPU spike cannot build Dawn offline | wont-file | n/a: the rocm WebGPU spike only | keep |

<!-- generated:patch-register.windows-ort-trees:end -->

## Plugin execution providers

<!-- generated:patch-register.windows-ort-plugins:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WO22](#wo22) | onnxruntime/onnxruntime-qnn | QNN plugin tarball pin/SHA256, chain-DLL byte identity/foreign-core rejection and Get-OrtQnnEpModuleFinding line-161 ORT-import checks stay local policy | `windows/scripts/build/Build-OrtQnnEpFromSource.ps1:30-39`, `windows/scripts/build/Build-OrtQnnEpFromSource.ps1:142-153`, `windows/scripts/build/Build-OrtQnnEpFromSource.ps1:161`, `windows/scripts/build/Build-OrtQnnEpFromSource.ps1:208`, `windows/scripts/build/Build-OrtQnnEpFromSource.ps1:210`, `windows/scripts/build/Build-OrtQnnEpFromSource.ps1:233-234`, `windows/scripts/build/Build-OrtQnnEpFromSource.ps1:236-237` | policy | unverified plugin source, foreign core bytes or non-chain ORT imports bypass pinned-source/one-ORT policy | wont-file | n/a: plugin-pin and chain/one-ORT policy survives upstream fetch changes | keep; :208/:210 are QNN Get-OrtQnnEpPin/Save-VerifiedSourceArchive call integration only, :233-234 enforce foreign-core rejection, and :236-237 are shared ModuleFinding enforcement context; export/QAIRT checks and shared definitions are not reassigned. Plugin version/tarball hash stay here; deps.txt core version, ORT_QNN_EP_CORE_COMMIT/runtime ZIP digest and ort_core mechanics belong to WO34; rederive anchors after edits |
| [WO23](#wo23) | onnxruntime/onnxruntime-qnn | build.ninja drops cl-only flags | `windows/scripts/build/Build-OrtQnnEpFromSource.ps1::-OrtMsvcOnlyFlags` | workaround | cl-only flags turn into clang-cl errors | wont-file | n/a: toolchain choice, never retires | keep |
| [WO24](#wo24) | onnxruntime/onnxruntime-ep-tensorrt | protobuf 21.12 `add_definitions` become C and C++ compile options | `windows/scripts/build/Build-OrtTensorRtEpFromSource.ps1::add_definitions` | workaround | MSVC flags reach protobuf's own `version.rc`, which clang-cl builds reject | not-filed; canonical pins select protobuf 21.12; focused EP searches found no match, not absence | ORT_TENSORRT_EP_PROTOBUF_VERSION once the EP leaves protobuf 21 | ask the EP to leave protobuf 21.12; keep C/CXX scoping until both pins move and clean effective-pin build/artifact/runtime A/B passes |
| [WO25](#wo25) | onnxruntime/onnxruntime-ep-tensorrt | `onnxruntime_ep_tensorrt_OBJECT_CACHE=OFF` | `windows/scripts/build/Build-OrtTensorRtEpFromSource.ps1::onnxruntime_ep_tensorrt_OBJECT_CACHE=OFF` | optimisation | nothing breaks; the EP's own sccache lookup replaces our launcher | wont-file | n/a: cache policy, never retires | keep |
| [WO34](#wo34) | onnxruntime/onnxruntime-qnn | QNN ort_core clone/local ZIP/DEP_SHA1_ort_core SHA256 editor and post-configure Copy-OrtQnnEpHeader feed the old prebuilt fetch/patch/ExternalProject-target lifecycle | `windows/scripts/build/Build-OrtQnnEpFromSource.ps1:41-47`, `windows/scripts/build/Build-OrtQnnEpFromSource.ps1:49-58`, `windows/scripts/build/Build-OrtQnnEpFromSource.ps1:60-68`, `windows/scripts/build/Build-OrtQnnEpFromSource.ps1:69-71`, `windows/scripts/build/Build-OrtQnnEpFromSource.ps1:72-87`, `windows/scripts/build/Build-OrtQnnEpFromSource.ps1:110-125`, `windows/scripts/build/Build-OrtQnnEpFromSource.ps1:211-215`, `windows/scripts/build/Build-OrtQnnEpFromSource.ps1:224` | workaround | current v2.9.0 ORT_HOME still fetches/patches/populates ort_core and declares ExternalProject despite suppressing core compilation | fixed-upstream; [onnxruntime/onnxruntime-qnn#550](https://github.com/onnxruntime/onnxruntime-qnn/issues/550) merged; PR550 adds only prebuilt ORT_HOME no-fetch/no-patch/no-ExternalProject-target behavior with a copy custom target; v2.9.0 lacks it; source mode retains FetchContent/PATCH_COMMAND/SHA1/ExternalProject and the deps.txt SHA1 row; no effective-pin A/B | ORT_QNN_EP_VERSION at a verified release with PR550's prebuilt no-fetch/no-patch/no-ExternalProject-target branch, after required migration and clean effective-pin build + artifact + runtime A/B | no present removal, pin rekeying, core-pin bump or header substitution. At a containing pin, before configure, stage root VERSION_NUMBER meeting upstream's minimum for prebuilt binaries and separately verified complete header provenance for every file in core/session, core/providers/cpu and core/framework; header/chain versions may differ. Before configure, rederive or disable the moved CMake editor. Preserve chain-library copying, the onnxruntime_ORT_HOME argument and shared export/QAIRT behavior. After clean effective-pin build + artifact + runtime A/B, disable only WO34 with WO22 retained. Line 213 Invoke-OrtSourceClone is QNN call integration only; shared clone/identity definitions stay unchanged; rederive line anchors after edits |

<!-- generated:patch-register.windows-ort-plugins:end -->

## microsoft/onnxruntime-genai

Pin: `ONNXRUNTIME_GENAI_VERSION`. Repo: <https://github.com/microsoft/onnxruntime-genai>. Checked
against `main` and the newer v0.20.0 release.

<!-- generated:patch-register.windows-genai:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WO27](#wo27) | microsoft/onnxruntime-genai | `snapshot_cache.emplace()` becomes an assignment | `windows/scripts/build/Build-OnnxGenaiFromSource.ps1::Install-GenaiSnapshotCachePatch` | required | clang-cl rejects the zero-argument optional emplace | fixed-upstream; [microsoft/onnxruntime-genai#3116](https://github.com/microsoft/onnxruntime-genai/issues/3116) merged; PR #3116 merged after v0.20.0; the pinned tag and Windows source commit still contain the RuntimeProfile emplace, while main has the exact assignment | ONNXRUNTIME_GENAI_VERSION at the first release with #3116's RuntimeProfile assignment | at a release with the assignment, drop only after a clean GenAI clang-cl build/runtime A/B and the inline skip-guard check |
| [WO28](#wo28) | microsoft/onnxruntime-genai | generated setup.py depends on plain onnxruntime | `windows/scripts/build/Build-OnnxGenaiFromSource.ps1::_onnxruntime_dependency` | policy | the wheel requires a PyPI ORT the bundle never stages | wont-file | n/a: the bundle ships one combined ORT wheel | keep |
| [WO29](#wo29) | microsoft/onnxruntime-genai | ENABLE_TELEMETRY=OFF | `windows/scripts/build/Build-OnnxGenaiFromSource.ps1::ENABLE_TELEMETRY` | policy | telemetry stays off by local policy | wont-file; telemetry only; the bundled-zlib claim needs a separate repro and is not covered by genai#1877 | n/a: telemetry stays off by policy | keep local; capture any bundled-zlib failure separately before assigning it an upstream record |
| [WO33](#wo33) | microsoft/onnxruntime-genai | `-Xcompiler=/wd4996` for CUDA 13 deprecations | `windows/scripts/build/Build-OnnxGenaiFromSource.ps1::wd4996` | workaround | CUDA 13's curand C4996 warnings become errors in the GenAI build | filed; [microsoft/onnxruntime-genai#1877](https://github.com/microsoft/onnxruntime-genai/issues/1877) open; genai#1877 shows curand_poisson.h C4996 promoted by C2220; this record covers only the CUDA half; current GenAI v0.20.0/CUDA 13.5.1 has no clean paired A/B | ONNXRUNTIME_GENAI_VERSION at the first release with genai#1877 resolved, paired with CUDA_VERSION at a pin whose clean build passes without /wd4996 | address genai#1877; keep the suppression until the pinned GenAI/CUDA build passes without it |
| [WO30](#wo30) | microsoft/onnxruntime-genai | build.ninja drops `/Qspectre` and `/WX` | `windows/scripts/build/Build-OnnxGenaiFromSource.ps1::Qspectre` | workaround | `/Qspectre` is unused by clang-cl and becomes an error under `/WX`; stripping `/WX` too is broader than that failure | wont-file; host clang-cl 22.1.3 A/B: keeping `/WX` and stripping only `/Qspectre` passes; pinned 23.1.8 GenAI build not run | n/a: local clang-cl workaround; revisit after the pinned GenAI A/B | keep local; run pinned GenAI Ninja+clang-cl with `/WX` retained and only `/Qspectre` stripped, then narrow if green |
| [WO31](#wo31) | microsoft/onnxruntime-extensions | the extensions build as C++20 | `windows/scripts/build/Build-OnnxGenaiFromSource.ps1::Install-GenaiExtensionsCxx20Patch` | required | as C++17, `winrt/base.h` takes a header the STL refuses under clang (STL1009) | filed; [microsoft/onnxruntime-extensions#1195](https://github.com/microsoft/onnxruntime-extensions/issues/1195) draft; the pull request keeps a standard of 17 or newer that the caller sets; OCOS_USE_WINRT cannot replace the local patch, as its helper rejects Ninja | ONNXRUNTIME_GENAI_VERSION at a release whose extensions build C++20 for Ninja+clang-cl without requiring CppWinRT | owner reviews the draft and marks it ready; keep the local C++20 patch until the pinned extensions have it |
| [WO32](#wo32) | microsoft/onnxruntime-genai | clone falls back to our mirror, then CodeLinaro forks | `windows/scripts/modules/WindowsSourceBuild.Common.psm1::ONNXRUNTIME_GENAI_MIRROR_REPO` | policy | a failed upstream clone stops the lane | wont-file | n/a: local choice, never retires | keep |

<!-- generated:patch-register.windows-genai:end -->

## microsoft/llguidance

The `Cargo.lock` security bumps are one patch for both lanes, applied by `Build-OnnxGenaiFromSource.ps1` here:
[record 111](upstream-patches-onnxruntime.md#110-and-111-genai-and-llguidance).

## Evidence

Each record links here; the links name the upstream code that was checked.

- WO1 (softmax's `or`) and WO19 (CUTLASS's `and`, `or`, `not`): retired. clang-cl 23.1.7 rejects the words only under
  `/permissive` alone, and the CUDA plugin force-includes `iso646.h` beside it.
- <a id="wo2"></a>WO2, DML members: [onnxruntime#29741](https://github.com/microsoft/onnxruntime/pull/29741),
  someone else's merged PR for clang on Windows, carries our DML hunks.
- <a id="wo3"></a>WO3, DML `CASE_PROTO`: also carried by #29741.
- <a id="wo4"></a>WO4, DML `Dispatch`: also carried by #29741.
- WO5 (`tunable.h`'s `ERROR`) and `/wd4067` (half of WO15): retired. The whole CUDA plugin compiles without them.
- WO6 (XQA's host stub): retired. All 41 XQA files compile through sccache on a cold cache.
- <a id="wo2-next"></a>WO2 to WO4, the next ORT release: `main` stops at configure when clang-cl targets anything but Windows
  x64, which breaks our arm64 cross build. It also picks the MSVC linker unless `CMAKE_LINKER_TYPE` is set.
  At that bump, patch the check out, set `CMAKE_LINKER_TYPE=LLD` and prove the arm64 build. Then send arm64 support upstream.
- <a id="wo7"></a>WO7, DML MatMul: `DmlOperatorMatMul` still builds the 1-D B descriptor with no special case,
  a silent wrong result, which [onnxruntime#34750](https://github.com/microsoft/onnxruntime/pull/34750) fixes ([`DmlOperatorMatMul.cpp:29`](https://github.com/microsoft/onnxruntime/blob/034f51a/onnxruntime/core/providers/dml/DmlExecutionProvider/src/Operators/DmlOperatorMatMul.cpp#L29)).
- <a id="wo8"></a>WO8, pybind: `onnxruntime_python.cmake` detects `Py_GIL_DISABLED` and prints it but sets no definition.
  CMake 4.4.5 and newer add none when cross-compiling, so the arm64 free-threaded twin needs it. Filed as
  [onnxruntime#34777](https://github.com/microsoft/onnxruntime/pull/34777).
- <a id="wo9"></a>WO9, CUDA plugin: the force-includes still key on `CXX_COMPILER_ID:MSVC`.
  Filed as [onnxruntime#34752](https://github.com/microsoft/onnxruntime/pull/34752) ([`onnxruntime_providers_cuda_plugin.cmake:222`](https://github.com/microsoft/onnxruntime/blob/034f51a/cmake/onnxruntime_providers_cuda_plugin.cmake#L222)).
- <a id="wo11"></a>WO11, DML redist: upstream spells the directory `arm64-win` once and `ARM64-win` once.
  Filed as [onnxruntime#34751](https://github.com/microsoft/onnxruntime/pull/34751) ([`onnxruntime_providers_dml.cmake:32`](https://github.com/microsoft/onnxruntime/blob/034f51a/cmake/onnxruntime_providers_dml.cmake#L32)).
- <a id="wo12"></a><a id="wo13"></a><a id="wo14"></a><a id="wo16"></a>WO12 to WO14 and WO16: local
  toolchain and policy edits with no upstream defect, see [the section](#microsoftonnxruntime).
- <a id="wo15"></a>WO15, CUTLASS `is_reference`: [PR #3896](https://github.com/NVIDIA/cutlass/pull/3896) merged the
  4.9.0 fix. [4.7.0](https://github.com/NVIDIA/cutlass/blob/v4.7.0/include/cute/container/array_subbyte.hpp#L594-L614)
  specializes the STL trait; [4.9.0](https://github.com/NVIDIA/cutlass/blob/v4.9.0/include/cute/util/type_traits.hpp#L127-L135)
  gives CuTe its own trait and moves the proxy specialization into `cute`. ORT v1.32.0 still pins [CUTLASS 4.7.0](https://github.com/microsoft/onnxruntime/blob/fab30a46491a40f5e4c968b80e8a59acbbb91b53/cmake/deps.txt#L53).
  A minimal host clang-cl 22.1.3 A/B reproduced the 4.7 pattern's `-Winvalid-specialization` error under `/WX`, passed with
  the suppression, and passed the 4.9 pattern without it. The full-header probe stopped at absent CUDA SDK headers; clean
  pinned ORT, QNN and TensorRT EP builds remain required before dropping the shared flag.
- <a id="wo18"></a>WO18, CUTLASS: `uint128.h` still calls `_udiv128` under `_MSC_VER` for clang-cl, which lacks
  it. Filed as [cutlass#4133](https://github.com/NVIDIA/cutlass/pull/4133) ([`uint128.h:56`](https://github.com/NVIDIA/cutlass/blob/39443ce/include/cutlass/uint128.h#L56),
  [llvm-project#59168](https://github.com/llvm/llvm-project/issues/59168)).
- <a id="wo20"></a>WO20, KleidiAI MARMASM: ORT v1.32.0 pins [1.30.0](https://github.com/microsoft/onnxruntime/blob/fab30a46491a40f5e4c968b80e8a59acbbb91b53/cmake/deps.txt#L60),
  whose [CMakeLists](https://github.com/ARM-software/kleidiai/blob/v1.30.0/CMakeLists.txt#L13-L17) has no compile rule. [1.31.0](https://github.com/ARM-software/kleidiai/blob/v1.31.0/CMakeLists.txt#L13-L23)
  adds an MSVC `cl.exe`+armasm64 rule. The local editor throws on that rule rather than overwriting it; the GNU shim stays
  a local toolchain decision to re-derive at the ORT deps bump. The test fixture now names the actual 1.30.0 row.
- <a id="wo21"></a>WO21: a local rewrite of a fetched tree, see [the section](#trees-ort-fetches).
- <a id="wo22"></a>WO22: `ORT_QNN_EP_VERSION`/`ORT_QNN_EP_SOURCE_SHA256` pin only the plugin tag/tarball (:208/:210 call integration); chain-byte/foreign-core checks (:233-234) and line-161 ORT-import rule stay local. Lines 236-237 are shared enforcement; export/QAIRT behavior and shared helpers are not reassigned. PR550 does not retire WO22; WO34 owns ort_core. See [chain root](onnxruntime-single-source.md#a-plugin-ep-built-from-an-ort-fork-is-a-chain-root).

- <a id="wo23"></a>WO23 and <a id="wo25"></a>WO25 remain local toolchain/cache policy; see
  [plugin EPs](#plugin-execution-providers).
- <a id="wo34"></a>WO34: the saved v2.9.0 tag and PR550 diff prove different fetch lifecycles, not containment in our effective pin. The record keeps plugin identity separate from core version/hash/archive identity and limits line-213 ownership to the QNN call site. Retirement remains conditional on the containing release, staged version/header provenance, preconfigure editor handling, preserved chain integration, and clean effective-pin build + artifact + runtime A/B; no present removal or pin/header change. See [QNN mechanics](windows-cross-builds.md#the-qnn-plugin-ep) and [chain-root policy](onnxruntime-single-source.md#a-plugin-ep-built-from-an-ort-fork-is-a-chain-root).

- <a id="wo24"></a>WO24: canonical pins select protobuf v21.12; focused EP searches found no match, not absence. [microsoft/vcpkg#17240](https://github.com/microsoft/vcpkg/issues/17240) is related RC work, not an EP filing or our C/CXX-scoping fix. Keep the options until both pins move and clean effective-pin build/artifact/runtime A/B passes.
- <a id="wo27"></a>WO27, `snapshot_cache`: [PR #3116](https://github.com/microsoft/onnxruntime-genai/pull/3116) merged after v0.20.0. The tag and Windows source commit have the same `config.cpp`, still with the RuntimeProfile `emplace()` at [line 3404](https://github.com/microsoft/onnxruntime-genai/blob/v0.20.0/src/config.cpp#L3404); `main` has the exact assignment at [line 3713](https://github.com/microsoft/onnxruntime-genai/blob/main/src/config.cpp#L3713). Drop only at a release with no matching `emplace()`.
- <a id="wo28"></a><a id="wo29"></a><a id="wo32"></a>WO28 and WO32 are local. WO29 is only the telemetry-off policy; its bundled-zlib claim needs a separate repro and is not covered by genai#1877.
- <a id="wo33"></a>WO33, CUDA deprecations: [genai#1877](https://github.com/microsoft/onnxruntime-genai/issues/1877) shows `curand_poisson.h` C4996 warnings promoted by C2220. This is the filed CUDA half of the old WO29; retirement needs both the GenAI and CUDA pins plus a clean paired build without `/wd4996`, which current v0.20.0/13.5.1 has not run.
- <a id="wo30"></a>WO30, GenAI flags: the host clang-cl 22.1.3 A/B fails on `/Qspectre` under `/WX`.
  Retaining `/WX` while stripping only `/Qspectre` passes, as does targeted suppression. The pinned 23.1.8 GenAI build has not run, so the local strip stays until that A/B proves the narrower form.
- <a id="wo31"></a>WO31: [the pinned option](https://github.com/microsoft/onnxruntime-extensions/blob/ff54fe174/CMakeLists.txt#L48-L55) couples C++20 to CppWinRT, and [its helper](https://github.com/microsoft/onnxruntime-extensions/blob/ff54fe174/cmake/winrt.cmake#L22-L26) rejects Ninja. In the minimal configure A/B, OFF succeeded and ON failed at that guard. With clang-cl 22.1.3 a source that includes `winrt/base.h` fails as C++17 (STL1009) and compiles as C++20. [#1195](https://github.com/microsoft/onnxruntime-extensions/pull/1195) keeps a newer standard the caller sets; the local C++20 patch stays until the pin has it.
