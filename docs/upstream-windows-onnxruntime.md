<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Windows upstream inventory: ONNX Runtime, its plugin EPs and GenAI

ONNX Runtime and the projects around it, as the Windows chain changes them: ORT itself, the trees
it fetches, its plugin execution providers, onnxruntime-genai and llguidance. The [register](upstream-windows-patches.md)
defines the status words and the filing checklist.
Paths are under
`windows/scripts/` unless they start with `shared/` or `linux/`. `B-Onnx` is
`build/Build-OnnxFromSource.ps1`, `B-Genai` is `build/Build-OnnxGenaiFromSource.ps1` and `P/` is
`patches/onnxruntime/`.

## microsoft/onnxruntime

Pin: `ONNXRUNTIME_VERSION` with `ONNXRUNTIME_WINDOWS_SOURCE_COMMIT`. Repo:
<https://github.com/microsoft/onnxruntime>. Every row was checked against `main`; the defect is
still there unless the status says otherwise.

| Change | Local file | What it fixes | Status | Next step |
| --- | --- | --- | --- | --- |
| `softmax.cc`: alternative token `or` becomes `\|\|` | `P/001-softmax-clangcl-keywords.patch`, B-Onnx:756 | clang-cl in MS mode has no ISO-646 keywords | draft ready (`windows/upstream/onnxruntime-cuda-softmax-alt-token`) | file the draft PR |
| DML `AbstractOperatorDesc` members out of line | `P/003-dml-clangcl-compat.patch`, fallback `Invoke-OnnxDmlClangClPatch` | an incomplete-type cycle clang rejects | superseded by [#29741](https://github.com/microsoft/onnxruntime/pull/29741), open | drop the hunks when #29741 merges |
| DML `CASE_PROTO` stray `##` paste | same patch | token paste onto nothing is invalid outside MSVC | superseded by #29741 | drop with #29741 |
| DML `Dispatch<uint32_t TSize>` becomes `size_t` | same patch (`DmlDFT.h`, `DmlGridSample.h`) | template argument type mismatch under clang | superseded by #29741 | drop with #29741 |
| `tunable.h`: `#undef ERROR` and `VERBOSE` | `P/004-tunable-severity-macro-collision.patch`, B-Onnx:741 | `wingdi.h`'s `ERROR` breaks `LOGS_DEFAULT(ERROR)` in the CUDA EP | draft ready (`onnxruntime-tunable-error-macro`), grade B | file the draft PR |
| XQA host stub emitted unconditionally | `P/005-xqa-host-stub-sccache.patch`, B-Onnx:748 | sccache's nvcc host pass loses `HAS_SM80_OR_LATER` | local | keep local: wrong below sm80. Its header still names an older arch list |
| DML MatMul with a 1-D right input | `P/006-dml-matmul-1d-rhs.patch`, B-Onnx:595 (fatal) | stride 0 on the `n` axis gives a silently wrong product | not filed | draft PR first: a wrong result with no error |
| pybind target gets `Py_GIL_DISABLED=1` | `P/007-pybind-free-threaded-define.patch`, B-Onnx:597 (fatal) | upstream only prints that it enables free threading | not filed | draft PR |
| CUDA plugin force-includes keyed on the frontend variant | `P/008-cuda-plugin-clangcl-force-include.patch`, B-Onnx:736 | clang-cl got GCC's `-include` | not filed | draft PR |
| CUDA plugin `--std c++20` becomes `-std=c++20` | B-Onnx:716-729 (`ConvertTo-OrtCudaStandardText`) | the pinned sccache reads the split value as a second input | shared with Linux, grade B there | see [upstreamable-patches.md entry 26](upstream-patches-onnxruntime.md#26-onnxruntime-joined-cuda-standard-options-for-sccache) |
| `onnxruntime.rc` non-ASCII bytes stripped | B-Onnx:586 | llvm-rc rejects non-ASCII | local | keep local (byte filter); an issue to LLVM is an option |
| DML redist dir lower-cased | B-Onnx:603-617, two regex edits | upstream spells the dir `arm64-win` and `ARM64-win` | not filed | file issue with the fix inline |
| MLAS arm64 asm rule assembles the GNU `.S` twins | B-Onnx:64-129 (`Edit-MlasArm64AsmRule`, a `gnu-arm64-asm.ps1` shim) | a clang-only cross has no `armasm64` or `cl /P` | local | keep local (toolchain) |
| `build.ninja`: drop `/arch`, `/bigobj`, `-WX`, `/experimental:external` | `Update-NinjaFile -OrtMsvcOnlyFlags` in `modules/WindowsSourceBuild.Patches.psm1:26` | cl-only flags become warnings, then errors, under clang-cl | local | keep local |
| per-TU SIMD flags on MLAS kernels | B-Onnx:506-533 | the build's ISA floor | local | keep local (policy) |
| `/clang:-Wno-invalid-specialization`, `/WX-`, `-Xcompiler=/wd4067` | B-Onnx:1064, `modules/WindowsSourceBuild.Cuda.psm1:205` | warning noise from CUTLASS and nvcc | local | keep local |
| clone falls back to our mirror, then the ROCm fork | `modules/WindowsSourceBuild.Common.psm1:255-296` | transport only; commit and `VERSION_NUMBER` are asserted | local | keep local |

## Trees ORT fetches

| Upstream | Change | Local file | Status | Next step |
| --- | --- | --- | --- | --- |
| [onnx/onnx](https://github.com/onnx/onnx), ORT's `deps.txt` (onnx 1.22.0) | `ScopedHandle` becomes a hand-written RAII class | B-Onnx:659-692 | fixed upstream: onnx#8279, in onnx 1.23.0; ORT `main` pins onnx 1.23.2 | drop after the ORT bump |
| [NVIDIA/cutlass](https://github.com/NVIDIA/cutlass), ORT's `deps.txt` | `uint128.h` `_udiv128` guard gains `!defined(__clang__)` | B-Onnx:702-711 | not filed; `main` still has it | file issue with the one-line fix |
| NVIDIA/cutlass | `and`, `or`, `not` rewritten in every `*.hpp` | B-Onnx:697 (`Edit-CppKeywordAlternatives`) | local | keep local; it also edits comments, so narrow it before any PR |
| [ARM-software/kleidiai](https://github.com/ARM-software/kleidiai) | `CMAKE_ASM_MARMASM_COMPILE_OBJECT` sent to the GNU asm shim | B-Onnx:151-184 | local | keep local (toolchain) |
| [google/dawn](https://dawn.googlesource.com/dawn), rocm WebGPU spike | ORT's own Dawn patches re-applied; a `DAWN_PREBUILT_DXC_DIR` branch | B-Onnx:307-362 | local | keep local; the prebuilt-DXC option could become a Dawn feature request |

## Plugin execution providers

| Upstream | Change | Local file | Status | Next step |
| --- | --- | --- | --- | --- |
| [onnxruntime/onnxruntime-ep-amdgpu](https://github.com/onnxruntime/onnxruntime-ep-amdgpu), `ORT_AMDGPU_EP_COMMIT` | `NodeComputeInfoBase` with a virtual destructor | `linux/scripts/03-media/build/onnxruntime/build/patches/001-node-compute-info-lifetime.patch`, `build/Build-OrtAmdgpuEpFromSource.ps1:60` | not filed; `main` still has it. The Linux lane applies the same file, and its page has no row | issue with the patch attached, since PRs are for collaborators only: undefined behaviour at cleanup |
| onnxruntime-ep-amdgpu | owning `Ort::KernelRegistry` plus a mutex | `.../002-kernel-registry-lifetime.patch` | not filed; `main` still has it | issue with the patch, together with the row above: a leak and a race |
| [onnxruntime/onnxruntime-qnn](https://github.com/onnxruntime/onnxruntime-qnn), `ORT_QNN_EP_VERSION` | `deps.txt` `ort_core` row repointed to a local archive; SHA1 becomes SHA256 | `build/Build-OrtQnnEpFromSource.ps1:60-87` | local | keep local (one ORT source); SHA256 support is a small upstream ask |
| onnxruntime-qnn | ninja flag strip | same, :226 | local | keep local |
| [protocolbuffers/protobuf](https://github.com/protocolbuffers/protobuf) 21.12, the TensorRT EP's seed | `add_definitions(/MP /utf-8 …)` becomes C and C++-only compile options | `build/Build-OrtTensorRtEpFromSource.ps1:106-132` | local; protobuf 21.x is out of support | keep local; ask the EP to move to a newer protobuf |
| [onnxruntime/onnxruntime-ep-tensorrt](https://github.com/onnxruntime/onnxruntime-ep-tensorrt) | `onnxruntime_ep_tensorrt_OBJECT_CACHE=OFF` | same, :143-151 | local | keep local: its own sccache lookup replaces our launcher |

## microsoft/onnxruntime-genai

Pin: `ONNXRUNTIME_GENAI_VERSION`. Repo: <https://github.com/microsoft/onnxruntime-genai>. Checked
against `main` and the newer v0.20.0 release.

| Change | Local file | What it fixes | Status | Next step |
| --- | --- | --- | --- | --- |
| `RESTORE_PACKAGES` dropped from the build | B-Genai:102-110, two regex edits | a NuGet DXC restore regenerates shaders that ship pre-built | local | file issue: ask for an option to skip the restore |
| `snapshot_cache.emplace()` becomes an assignment | B-Genai:115-126 (`Install-GenaiSnapshotCachePatch`) | clang-cl rejects the zero-argument `optional<…>::emplace()` | not filed; `main` and v0.20.0 still have it | reduce to a clang bug or send the one-line PR |
| generated `setup.py` depends on `onnxruntime` | B-Genai:300-311 | the chain ships one combined ORT wheel | local | keep local |
| `ENABLE_TELEMETRY=OFF`, `-Xcompiler=/wd4996` | B-Genai:139, 398 | bundled zlib's `-std=c11` under `-Werror`; CUDA 13's curand deprecation | local | keep local; the deprecation is genai#1877 |
| `build.ninja`: drop `/Qspectre`, `/WX` | B-Genai:565 | cl-only flags | local | keep local |
| MSVC STL `yvals_core.h`: `_EMIT_STL_ERROR` empty under clang | B-Genai:212-239 | the installed STL refuses clang-cl for coroutine headers | local | keep local. It edits the image's toolset, so every later clang-cl build sees it |
| clone falls back to our mirror, then CodeLinaro forks | `modules/WindowsSourceBuild.Common.psm1:259-260` | transport only | local | keep local |

## microsoft/llguidance

| Change | Local file | Status | Next step |
| --- | --- | --- | --- |
| `Cargo.lock` bumps `anyhow` and `crossbeam-epoch` for two RUSTSEC advisories | `shared/upstream/llguidance/patches/0001-cargo-lock-security-bumps.patch`, B-Genai:51 | not filed; [guidance-ai/llguidance](https://github.com/guidance-ai/llguidance) `main` still locks the old versions | draft PR: a lock bump. Drop it when GenAI's `deps.txt` names a fixed commit |

## Verification

The verification pass checked each row below against upstream's current code. [The verdicts](upstreamable-patches.md#verification-verdicts) are defined on the Linux page.

| Row | Verdict | Why | Evidence |
| --- | --- | --- | --- |
| [ONNX Runtime](#microsoftonnxruntime): softmax.cc: \|\| instead of alternative token or | send | `softmax.cc` still uses the alternative token `or`, which clang-cl in MS mode rejects. A one-character PR; ORT has merged clang-cl fixes (#33830). | [`softmax.cc:31`](https://github.com/microsoft/onnxruntime/blob/034f51a/onnxruntime/core/providers/cuda/math/softmax.cc#L31), [onnxruntime#33830](https://github.com/microsoft/onnxruntime/pull/33830) |
| [ONNX Runtime (CUDA EP)](#microsoftonnxruntime): tunable.h: #undef Windows ERROR and VERBOSE macros | unclear | `tunable.h` still lacks `#undef ERROR`, yet upstream's Windows CUDA CI builds. Reproduce with a stock MSVC host and current CUDA to rule out our clang-cl setup. | [`tunable.h:153`](https://github.com/microsoft/onnxruntime/blob/034f51a/onnxruntime/core/framework/tunable.h#L153) |
| [ONNX Runtime (DirectML EP)](#microsoftonnxruntime): DML MatMul with a 1-D right input | send | `DmlOperatorMatMul` still builds the 1-D B descriptor with no special case, a silent wrong result. Nothing is filed; a repro issue with the patch. | [`DmlOperatorMatMul.cpp:29`](https://github.com/microsoft/onnxruntime/blob/034f51a/onnxruntime/core/providers/dml/DmlExecutionProvider/src/Operators/DmlOperatorMatMul.cpp#L29) |
| [ONNX Runtime (Python)](#microsoftonnxruntime): pybind target gets Py_GIL_DISABLED=1 on free-threaded Python | send | `onnxruntime_python.cmake` detects `Py_GIL_DISABLED` and prints it but sets no definition, and Windows `pyconfig.h` lacks it. One line for every free-threaded Windows build. | [`onnxruntime_python.cmake:85`](https://github.com/microsoft/onnxruntime/blob/034f51a/cmake/onnxruntime_python.cmake#L85) |
| [ONNX Runtime (CUDA plugin EP)](#microsoftonnxruntime): Force-include flag keyed on the compiler frontend variant | send | The CUDA plugin force-includes still key on `CXX_COMPILER_ID:MSVC`, so clang-cl gets GCC's `-include`. Switch to `CXX_COMPILER_FRONTEND_VARIANT`. | [`onnxruntime_providers_cuda_plugin.cmake:222`](https://github.com/microsoft/onnxruntime/blob/034f51a/cmake/onnxruntime_providers_cuda_plugin.cmake#L222) |
| [ONNX Runtime (DirectML)](#microsoftonnxruntime): DML redist directory casing (arm64-win vs ARM64-win) | send | Upstream spells the DML redist directory `arm64-win` once and `ARM64-win` once, which trips Ninja on ARM64. A small issue with the fix inline. | [`onnxruntime_providers_dml.cmake:32`](https://github.com/microsoft/onnxruntime/blob/034f51a/cmake/onnxruntime_providers_dml.cmake#L32) |
| [CUTLASS](#trees-ort-fetches): uint128.h _udiv128 guard adds !defined(__clang__) | send | CUTLASS still calls `_udiv128` under `_MSC_VER` for clang-cl, which lacks the intrinsic (llvm#59168 open). A one-line guard helps every clang-cl user. | [`uint128.h:56`](https://github.com/NVIDIA/cutlass/blob/39443ce/include/cutlass/uint128.h#L56), [llvm-project#59168](https://github.com/llvm/llvm-project/issues/59168) |
| [onnxruntime-genai](#microsoftonnxruntime-genai): Option to skip the NuGet DXC RESTORE_PACKAGES step | send | `RESTORE_PACKAGES` is still an ALL target that fetches `dxc.exe` through NuGet, and nothing uses it. Our anchor no longer matches `main`, which names `${ORTGENAI_COMPILE_TARGET}`. | [onnxruntime-genai `CMakeLists.txt:410`](https://github.com/microsoft/onnxruntime-genai/blob/271a99b/CMakeLists.txt#L410-L427) |
| [onnxruntime-genai](#microsoftonnxruntime-genai): snapshot_cache.emplace() becomes an assignment | send | `snapshot_cache.emplace()` is still in `src/config.cpp`, and clang-cl rejects it while the assignment builds the same value. A harmless one-line PR. | [onnxruntime-genai `config.cpp:3641`](https://github.com/microsoft/onnxruntime-genai/blob/271a99b/src/config.cpp#L3641) |
