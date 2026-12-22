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
| [WO1](#wo1) | microsoft/onnxruntime | softmax.cc: alternative token `or` becomes `\|\|` | `windows/scripts/patches/onnxruntime/001-softmax-clangcl-keywords.patch`, `windows/scripts/build/Build-OnnxFromSource.ps1::001-softmax` | required | clang-cl in MS mode fails on the ISO-646 keyword | filed; [microsoft/onnxruntime#34747](https://github.com/microsoft/onnxruntime/issues/34747) open | ONNXRUNTIME_VERSION at the first release with the fix | mark it ready; sign the CLA if the bot asks |
| [WO2](#wo2) | microsoft/onnxruntime | DML AbstractOperatorDesc members moved out of line | `windows/scripts/patches/onnxruntime/003-dml-clangcl-compat.patch`, `windows/scripts/build/Build-OnnxFromSource.ps1::Invoke-OnnxDmlClangClPatch` | required | clang rejects an incomplete-type cycle in the DirectML EP | filed; [microsoft/onnxruntime#29741](https://github.com/microsoft/onnxruntime/issues/29741) open; someone else's PR carries our hunks | ONNXRUNTIME_VERSION at the first release with #29741 | drop the hunks when #29741 merges |
| [WO3](#wo3) | microsoft/onnxruntime | DML CASE_PROTO stray `##` paste dropped | `windows/scripts/patches/onnxruntime/003-dml-clangcl-compat.patch` | required | a token paste onto nothing fails outside MSVC | filed; [microsoft/onnxruntime#29741](https://github.com/microsoft/onnxruntime/issues/29741) open | ONNXRUNTIME_VERSION at the first release with #29741 | drop with #29741 |
| [WO4](#wo4) | microsoft/onnxruntime | DML `Dispatch<uint32_t TSize>` becomes size_t | `windows/scripts/patches/onnxruntime/003-dml-clangcl-compat.patch` | required | clang rejects the template argument type mismatch | filed; [microsoft/onnxruntime#29741](https://github.com/microsoft/onnxruntime/issues/29741) open | ONNXRUNTIME_VERSION at the first release with #29741 | drop with #29741 |
| [WO5](#wo5) | microsoft/onnxruntime | tunable.h: `#undef ERROR` and `VERBOSE` | `windows/scripts/patches/onnxruntime/004-tunable-severity-macro-collision.patch`, `windows/scripts/build/Build-OnnxFromSource.ps1::004-tunable` | workaround | wingdi.h's ERROR breaks LOGS_DEFAULT(ERROR) in the CUDA EP | not-filed; unproven: upstream's Windows CUDA CI builds | ONNXRUNTIME_VERSION at the first release with the fix | reproduce on a stock MSVC host before filing the draft |
| [WO6](#wo6) | microsoft/onnxruntime | XQA host stub emitted unconditionally | `windows/scripts/patches/onnxruntime/005-xqa-host-stub-sccache.patch`, `windows/scripts/build/Build-OnnxFromSource.ps1::005-xqa` | workaround | sccache's nvcc host pass loses HAS_SM80_OR_LATER and the build fails | wont-file | n/a: wrong below sm80, so never upstream | keep; its header names an older arch list |
| [WO7](#wo7) | microsoft/onnxruntime | DML MatMul gives a 1-D right input its padded shape | `windows/scripts/patches/onnxruntime/006-dml-matmul-1d-rhs.patch`, `windows/scripts/build/Build-OnnxFromSource.ps1::006-dml-matmul` | required | a 1-D right input gives a silently wrong product | filed; [microsoft/onnxruntime#34750](https://github.com/microsoft/onnxruntime/issues/34750) open; new test fails without the fix on an RTX 2080 | ONNXRUNTIME_VERSION at the first release with the fix | mark it ready; sign the CLA if the bot asks |
| [WO8](#wo8) | microsoft/onnxruntime | pybind target gets Py_GIL_DISABLED=1 | `windows/scripts/patches/onnxruntime/007-pybind-free-threaded-define.patch`, `windows/scripts/build/Build-OnnxFromSource.ps1::007-pybind` | required | the cross-built free-threaded twin builds without the define | filed; [microsoft/onnxruntime#34777](https://github.com/microsoft/onnxruntime/issues/34777) draft; CMake 4.4.5 and newer add no define when cross-compiling | ONNXRUNTIME_VERSION at the first release with the fix | mark it ready |
| [WO9](#wo9) | microsoft/onnxruntime | CUDA plugin force-includes keyed on the frontend variant | `windows/scripts/patches/onnxruntime/008-cuda-plugin-clangcl-force-include.patch`, `windows/scripts/build/Build-OnnxFromSource.ps1::008-cuda-plugin` | required | clang-cl gets GCC's -include and the CUDA plugin fails | filed; [microsoft/onnxruntime#34752](https://github.com/microsoft/onnxruntime/issues/34752) open | ONNXRUNTIME_VERSION at the first release with the fix | mark it ready; sign the CLA if the bot asks |
| [WO10](#wo10) | microsoft/onnxruntime | onnxruntime.rc non-ASCII bytes stripped | `windows/scripts/build/Build-OnnxFromSource.ps1::onnxruntime.rc` | workaround | llvm-rc rejects the resource file | wont-file | n/a: a byte filter for llvm-rc, no upstream fix planned | keep; an LLVM issue is an option |
| [WO11](#wo11) | microsoft/onnxruntime | DML redist directory lower-cased | `windows/scripts/build/Build-OnnxFromSource.ps1::arm64-win and ARM64-win` | required | Ninja cannot find the ARM64 DirectML redist | filed; [microsoft/onnxruntime#34751](https://github.com/microsoft/onnxruntime/issues/34751) open; not rebuilt for ARM64 | ONNXRUNTIME_VERSION at the first release with the fix | mark it ready; sign the CLA if the bot asks |
| [WO12](#wo12) | microsoft/onnxruntime | MLAS arm64 asm rule assembles the GNU .S twins | `windows/scripts/build/Build-OnnxFromSource.ps1::Edit-MlasArm64AsmRule` | workaround | a clang-only cross has no armasm64 for MLAS | wont-file | n/a: toolchain choice, never retires | keep |
| [WO13](#wo13) | microsoft/onnxruntime | build.ninja drops cl-only flags | `windows/scripts/modules/WindowsSourceBuild.Patches.psm1::OrtMsvcOnlyFlags` | workaround | cl-only flags turn into clang-cl errors | wont-file | n/a: toolchain choice, never retires | keep |
| [WO14](#wo14) | microsoft/onnxruntime | per-TU SIMD flags on the MLAS kernels | `windows/scripts/build/Build-OnnxFromSource.ps1::Per-TU SIMD for MLAS kernels` | policy | global SIMD flags crash hosts below the ISA floor | wont-file | n/a: local choice, never retires | keep |
| [WO15](#wo15) | microsoft/onnxruntime | CUTLASS and nvcc warning flags silenced | `windows/scripts/build/Build-OnnxFromSource.ps1::invalid-specialization`, `windows/scripts/build/Build-OnnxFromSource.ps1::-Xcompiler=/wd4067` | workaround | CUTLASS and nvcc warnings fail the build | wont-file | n/a: warning noise from fetched trees | keep |
| [WO16](#wo16) | microsoft/onnxruntime | clone falls back to our mirror, then the ROCm fork | `windows/scripts/modules/WindowsSourceBuild.Common.psm1::ONNXRUNTIME_MIRROR_REPO` | policy | a failed upstream clone stops the lane | wont-file | n/a: local choice, never retires | keep; commit and VERSION_NUMBER stay asserted |

<!-- generated:patch-register.windows-ort-core:end -->

## Trees ORT fetches

<!-- generated:patch-register.windows-ort-trees:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WO17](#wo17) | onnx/onnx | ScopedHandle becomes a hand-written RAII class | `windows/scripts/build/Build-OnnxFromSource.ps1::ScopedHandle` | required | clang-cl rejects the pointer template argument | fixed-upstream; [onnx/onnx#8279](https://github.com/onnx/onnx/issues/8279) merged; in onnx 1.23.0; ORT main pins 1.23.2 | ONNXRUNTIME_VERSION at the first release pinning onnx 1.23 | drop after the ORT bump |
| [WO18](#wo18) | NVIDIA/cutlass | uint128.h `_udiv128` guard gains !defined(__clang__) | `windows/scripts/build/Build-OnnxFromSource.ps1::_udiv128` | required | clang-cl lacks the _udiv128 intrinsic | filed; [NVIDIA/cutlass#4133](https://github.com/NVIDIA/cutlass/issues/4133) open | n/a: CUTLASS follows ORT's deps.txt, no fix yet | mark it ready |
| [WO19](#wo19) | NVIDIA/cutlass | `and`, `or`, `not` rewritten in every CUTLASS header | `windows/scripts/build/Build-OnnxFromSource.ps1::Edit-CppKeywordAlternatives -Path $_.FullName` | workaround | clang-cl rejects the keyword alternatives | wont-file | n/a: no fix upstream; it also edits comments | keep; narrow it before any PR |
| [WO20](#wo20) | ARM-software/kleidiai | MARMASM compile rule sent to the GNU asm shim | `windows/scripts/build/Build-OnnxFromSource.ps1::CMAKE_ASM_MARMASM_COMPILE_OBJECT` | workaround | KleidiAI's arm64 assembly needs armasm64, which a clang-only cross lacks | wont-file | n/a: toolchain choice, never retires | keep |
| [WO21](#wo21) | google/dawn | ORT's Dawn patches re-applied; a prebuilt DXC branch | `windows/scripts/build/Build-OnnxFromSource.ps1::DAWN_PREBUILT_DXC_DIR` | workaround | the rocm WebGPU spike cannot build Dawn offline | wont-file | n/a: the rocm WebGPU spike only | keep; a prebuilt-DXC option could be a Dawn feature request |

<!-- generated:patch-register.windows-ort-trees:end -->

## Plugin execution providers

<!-- generated:patch-register.windows-ort-plugins:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WO22](#wo22) | onnxruntime/onnxruntime-qnn | ort_core repointed to a local archive; SHA1 becomes SHA256 | `windows/scripts/build/Build-OrtQnnEpFromSource.ps1::DEP_SHA1_ort_core` | policy | the fork fetches its own ORT core, against the one-ORT rule | wont-file | n/a: local choice, never retires | keep; SHA1 is the convention of the whole deps.txt |
| [WO23](#wo23) | onnxruntime/onnxruntime-qnn | build.ninja drops cl-only flags | `windows/scripts/build/Build-OrtQnnEpFromSource.ps1::-OrtMsvcOnlyFlags` | workaround | cl-only flags turn into clang-cl errors | wont-file | n/a: toolchain choice, never retires | keep |
| [WO24](#wo24) | protocolbuffers/protobuf | protobuf 21.12 `add_definitions` become C and C++ compile options | `windows/scripts/build/Build-OrtTensorRtEpFromSource.ps1::add_definitions` | workaround | MSVC flags reach the TensorRT EP's non-C sources | wont-file; protobuf 21.x is out of support | ORT_TENSORRT_EP_PROTOBUF_VERSION once the EP leaves protobuf 21 | ask the EP to move to a newer protobuf |
| [WO25](#wo25) | onnxruntime/onnxruntime-ep-tensorrt | `onnxruntime_ep_tensorrt_OBJECT_CACHE=OFF` | `windows/scripts/build/Build-OrtTensorRtEpFromSource.ps1::onnxruntime_ep_tensorrt_OBJECT_CACHE=OFF` | optimisation | nothing breaks; the EP's own sccache lookup replaces our launcher | wont-file | n/a: cache policy, never retires | keep |

<!-- generated:patch-register.windows-ort-plugins:end -->

## microsoft/onnxruntime-genai

Pin: `ONNXRUNTIME_GENAI_VERSION`. Repo: <https://github.com/microsoft/onnxruntime-genai>. Checked
against `main` and the newer v0.20.0 release.

<!-- generated:patch-register.windows-genai:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WO26](#wo26) | microsoft/onnxruntime-genai | RESTORE_PACKAGES dropped from the build | `windows/scripts/build/Build-OnnxGenaiFromSource.ps1::RESTORE_PACKAGES` | workaround | a NuGet DXC restore regenerates shaders that ship pre-built | filed; [microsoft/onnxruntime-genai#3123](https://github.com/microsoft/onnxruntime-genai/issues/3123) draft | ONNXRUNTIME_GENAI_VERSION at the first release with #3123 | the owner marks #3123 ready |
| [WO27](#wo27) | microsoft/onnxruntime-genai | `snapshot_cache.emplace()` becomes an assignment | `windows/scripts/build/Build-OnnxGenaiFromSource.ps1::Install-GenaiSnapshotCachePatch` | required | clang-cl rejects the zero-argument optional emplace | filed; [microsoft/onnxruntime-genai#3116](https://github.com/microsoft/onnxruntime-genai/issues/3116) open | ONNXRUNTIME_GENAI_VERSION at the first release with the assignment | mark it ready; sign the CLA if the bot asks |
| [WO28](#wo28) | microsoft/onnxruntime-genai | generated setup.py depends on plain onnxruntime | `windows/scripts/build/Build-OnnxGenaiFromSource.ps1::_onnxruntime_dependency` | policy | the wheel requires a PyPI ORT the bundle never stages | wont-file | n/a: the bundle ships one combined ORT wheel | keep |
| [WO29](#wo29) | microsoft/onnxruntime-genai | ENABLE_TELEMETRY=OFF and `-Xcompiler=/wd4996` | `windows/scripts/build/Build-OnnxGenaiFromSource.ps1::ENABLE_TELEMETRY`, `windows/scripts/build/Build-OnnxGenaiFromSource.ps1::wd4996` | workaround | bundled zlib fails -Werror; CUDA 13 deprecations fail the build | wont-file; [microsoft/onnxruntime-genai#1877](https://github.com/microsoft/onnxruntime-genai/issues/1877) open | n/a: telemetry stays off by policy | keep; the deprecation is genai#1877 |
| [WO30](#wo30) | microsoft/onnxruntime-genai | build.ninja drops `/Qspectre` and `/WX` | `windows/scripts/build/Build-OnnxGenaiFromSource.ps1::Qspectre` | workaround | cl-only flags turn into clang-cl errors | wont-file | n/a: toolchain choice, never retires | keep |
| [WO31](#wo31) | microsoft/STL | installed yvals_core.h: `_EMIT_STL_ERROR` empty under clang | `windows/scripts/build/Build-OnnxGenaiFromSource.ps1::_EMIT_STL_ERROR` | workaround | the STL refuses clang-cl for the coroutine headers | wont-file; STL1009 to STL1011 are intended | n/a: intended STL behaviour; follows the MSVC toolset | keep; it edits the image's toolset for every later build |
| [WO32](#wo32) | microsoft/onnxruntime-genai | clone falls back to our mirror, then CodeLinaro forks | `windows/scripts/modules/WindowsSourceBuild.Common.psm1::ONNXRUNTIME_GENAI_MIRROR_REPO` | policy | a failed upstream clone stops the lane | wont-file | n/a: local choice, never retires | keep |

<!-- generated:patch-register.windows-genai:end -->

## microsoft/llguidance

The `Cargo.lock` security bumps are one patch for both lanes, applied by `Build-OnnxGenaiFromSource.ps1` here:
[record 111](upstream-patches-onnxruntime.md#110-and-111-genai-and-llguidance).

## Evidence

Each record links here; the links name the upstream code that was checked.

- <a id="wo1"></a>WO1, softmax: `softmax.cc` still uses the alternative token `or`. clang-cl rejects it
  under `/permissive`, which ORT sets for CUDA. Filed as the draft [onnxruntime#34747](https://github.com/microsoft/onnxruntime/pull/34747) ([`softmax.cc:31`](https://github.com/microsoft/onnxruntime/blob/034f51a/onnxruntime/core/providers/cuda/math/softmax.cc#L31),
  [onnxruntime#33830](https://github.com/microsoft/onnxruntime/pull/33830)).
- <a id="wo2"></a>WO2, DML members: [onnxruntime#29741](https://github.com/microsoft/onnxruntime/pull/29741),
  someone else's open PR for clang on Windows, carries our DML hunks.
- <a id="wo3"></a>WO3, DML `CASE_PROTO`: also carried by #29741.
- <a id="wo4"></a>WO4, DML `Dispatch`: also carried by #29741.
- <a id="wo5"></a>WO5, `tunable.h`: it still lacks `#undef ERROR`, yet upstream's Windows CUDA CI builds.
  Reproduce with a stock MSVC host and current CUDA to rule out our clang-cl setup
  ([`tunable.h:153`](https://github.com/microsoft/onnxruntime/blob/034f51a/onnxruntime/core/framework/tunable.h#L153)).
  The draft waits in `windows/upstream/onnxruntime-tunable-error-macro`. The error line points at whatever
  `LOGS_DEFAULT(...)` use sits there, so read the line, not the macro argument you expect.
- <a id="wo6"></a>WO6, XQA: sccache's nvcc decomposition can drop target defines in the host sub-step, which
  fails as `C2039` in a synthetic `x_?.cudafe1.stub.c`. We pin sm80 and newer, so the stub is always right here.
- <a id="wo7"></a>WO7, DML MatMul: `DmlOperatorMatMul` still builds the 1-D B descriptor with no special case,
  a silent wrong result, which the draft [onnxruntime#34750](https://github.com/microsoft/onnxruntime/pull/34750) fixes ([`DmlOperatorMatMul.cpp:29`](https://github.com/microsoft/onnxruntime/blob/034f51a/onnxruntime/core/providers/dml/DmlExecutionProvider/src/Operators/DmlOperatorMatMul.cpp#L29)).
- <a id="wo8"></a>WO8, pybind: `onnxruntime_python.cmake` detects `Py_GIL_DISABLED` and prints it but sets no definition.
  CMake 4.4.5 and newer add none when cross-compiling, so the arm64 free-threaded twin needs it. Filed as the draft
  [onnxruntime#34777](https://github.com/microsoft/onnxruntime/pull/34777).
- <a id="wo9"></a>WO9, CUDA plugin: the force-includes still key on `CXX_COMPILER_ID:MSVC`.
  Filed as the draft [onnxruntime#34752](https://github.com/microsoft/onnxruntime/pull/34752) ([`onnxruntime_providers_cuda_plugin.cmake:222`](https://github.com/microsoft/onnxruntime/blob/034f51a/cmake/onnxruntime_providers_cuda_plugin.cmake#L222)).
- <a id="wo11"></a>WO11, DML redist: upstream spells the directory `arm64-win` once and `ARM64-win` once.
  Filed as the draft [onnxruntime#34751](https://github.com/microsoft/onnxruntime/pull/34751) ([`onnxruntime_providers_dml.cmake:32`](https://github.com/microsoft/onnxruntime/blob/034f51a/cmake/onnxruntime_providers_dml.cmake#L32)).
- <a id="wo10"></a><a id="wo12"></a><a id="wo13"></a><a id="wo14"></a><a id="wo15"></a><a id="wo16"></a>WO10 and WO12 to WO16: local
  toolchain and policy edits with no upstream defect, see [the section](#microsoftonnxruntime).
- <a id="wo17"></a>WO17, onnx: [onnx#8279](https://github.com/onnx/onnx/pull/8279) is merged and in onnx 1.23.0.
- <a id="wo18"></a>WO18, CUTLASS: `uint128.h` still calls `_udiv128` under `_MSC_VER` for clang-cl, which lacks
  it. Filed as the draft [cutlass#4133](https://github.com/NVIDIA/cutlass/pull/4133) ([`uint128.h:56`](https://github.com/NVIDIA/cutlass/blob/39443ce/include/cutlass/uint128.h#L56),
  [llvm-project#59168](https://github.com/llvm/llvm-project/issues/59168)).
- <a id="wo19"></a><a id="wo20"></a><a id="wo21"></a>WO19 to WO21: local rewrites of fetched trees, see
  [the section](#trees-ort-fetches).
- <a id="wo22"></a><a id="wo23"></a><a id="wo24"></a><a id="wo25"></a>WO22 to WO25: local, see
  [the section](#plugin-execution-providers).
- <a id="wo26"></a>WO26, `RESTORE_PACKAGES`: still an ALL target that fetches `dxc.exe` through NuGet, which
  nothing uses. The draft [onnxruntime-genai#3123](https://github.com/microsoft/onnxruntime-genai/pull/3123)
  makes it an explicit target. Our anchor no longer matches `main`, which names `${ORTGENAI_COMPILE_TARGET}`
  ([`CMakeLists.txt:410`](https://github.com/microsoft/onnxruntime-genai/blob/271a99b/CMakeLists.txt#L410-L427)).
- <a id="wo27"></a>WO27, `snapshot_cache`: `emplace()` is still in `src/config.cpp`, and the assignment builds the
  same value. Filed as the draft [onnxruntime-genai#3116](https://github.com/microsoft/onnxruntime-genai/pull/3116) ([`config.cpp:3641`](https://github.com/microsoft/onnxruntime-genai/blob/271a99b/src/config.cpp#L3641)).
- <a id="wo28"></a><a id="wo29"></a><a id="wo30"></a><a id="wo31"></a><a id="wo32"></a>WO28 to WO32: local.
  The STL errors STL1009 to STL1011 under clang are intended
  ([`yvals_core.h:906`](https://github.com/microsoft/STL/blob/7581ffdf33/stl/inc/yvals_core.h#L906)).
