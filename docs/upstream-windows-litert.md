<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Windows upstream inventory: LiteRT and LiteRT-LM

What the Windows LiteRT and LiteRT-LM builds change in upstream code, including the Bazel and
CMake dependencies they fetch. The tables are generated from `docs/patches/windows-litert.json`;
[the schema](patch-register.md) defines the columns.

Three lanes run: `Build-LitertFromSource.ps1` (LiteRT through CMake), `Build-LitertWheelBazel.ps1` (the
LiteRT wheel through Bazel) and `Build-LitertLmFromSource.ps1` (LiteRT-LM through upstream's CMake superbuild).
LiteRT-LM's Bazel lane is gone since 0.21.0, with its records WL12 to WL18.

## google-ai-edge/LiteRT

Pins: `LITERT_VERSION` with `LITERT_WINDOWS_SOURCE_COMMIT`. Repo:
<https://github.com/google-ai-edge/LiteRT>. The GStreamer build copies `include\tflite` to
`include\tensorflow\lite` for its tflite plugin ([WM10](upstream-windows-media-evidence.md#wm10)).

<!-- generated:patch-register.windows-litert:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WL2](#wl2) | google-ai-edge/LiteRT | a SHARED `tensorflowlite_c` target with the C API sources | `windows/scripts/build/Build-LitertFromSource.ps1::tensorflowlite_c`, `windows/scripts/build/Build-LitertFromSource.ps1::Assert-LitertCapiSourceParity` | required | the tflite plugin has no C API DLL to link | filed; [google-ai-edge/LiteRT#13398](https://github.com/google-ai-edge/LiteRT/issues/13398) open | n/a: no upstream fix yet | address feedback on #13398 |
| [WL3](#wl3) | google/XNNPACK | aarch64 `.S` kernels get an `.arch` line | `windows/scripts/modules/WindowsXnnpack.Common.psm1::Add-XnnpackArmAsmFeature` | workaround | the arm64 cross cannot assemble the kernels | filed; [google/XNNPACK#12490](https://github.com/google/XNNPACK/issues/12490) open | LITERT_VERSION once its XNNPACK pin has #12490 | address feedback on #12490 |
| [WL4](#wl4) | google-ai-edge/LiteRT | `backports.strenum` only below Python 3.11 | `windows/scripts/patches/litert/002-setup-strenum-marker.patch`, `windows/scripts/build/Build-LitertWheelBazel.ps1::patches\litert` | required | the wheel refuses Python 3.15 | filed; [google-ai-edge/LiteRT#5298](https://github.com/google-ai-edge/LiteRT/issues/5298) open | LITERT_VERSION at a release with #5298 | +1 on #5298 |
| [WL5](#wl5) | google-ml-infra/rules_ml_toolchain | drop `base_url = ""` | `windows/scripts/patches/litert/003-rules-ml-toolchain-base-urls.patch` | required | rules_python 2.2.0 refuses the argument | filed; [google-ml-infra/rules_ml_toolchain#390](https://github.com/google-ml-infra/rules_ml_toolchain/issues/390) open | LITERT_VERSION once its rules_ml_toolchain has the fix | address feedback on #390 |
| [WL6](#google-ai-edgelitert) | google-ai-edge/LiteRT | an `x64_windows-clang-cl` platform | `windows/scripts/patches/litert/004-platforms-windows-clang-cl.patch` | workaround | the `@org_tensorflow` shim lacks the platform | wont-file | n/a: local choice | keep local; upstream's Windows clang-cl configuration differs |
| [WL7](#google-ai-edgelitert) | google-ai-edge/LiteRT | a Python 3.15 requirements lock | `windows/scripts/patches/litert/requirements_lock_3_15.txt`, `windows/scripts/build/Build-LitertWheelBazel.ps1::requirements_lock_` | policy | the hermetic Python 3.15 has no lock | wont-file | LITERT_VERSION once it ships a 3.15 lock | keep until upstream ships one |
| [WL8](#wl8) | google-ai-edge/LiteRT | prebuilts and OpenVINO repos overridden | `windows/scripts/build/Build-LitertWheelBazel.ps1::New-LitertPrebuiltsRepo`, `windows/scripts/build/Build-LitertWheelBazel.ps1::OPENVINO_NATIVE_DIR` | policy | the source prebuilt/OpenVINO downloads declare no SHA256; local overrides enforce hash/offline policy, but empty OPENVINO_NATIVE_DIR leaves a separate Windows fallback and no effective artifact proof | wont-file; local override policy; inspected OpenVINO channel is release 2026.5.0, not the script comment's nightly; no effective repository output, fetched-archive or dependency-graph proof; pip override split to WL45 | n/a: local override/hash policy pending effective-repository evidence and clean pinned A/B | keep both overrides local; capture the effective Bazel repository graph and fetched artifacts, then require clean pinned build + artifact + runtime A/B before narrowing; do not retire them with WL45's pip A/B |
| [WL45](#wl45) | bazel-contrib/rules_python | pypi__pip overridden with CPython's ensurepip wheel | `windows/scripts/build/Build-LitertWheelBazel.ps1::New-PipOverrideRepo` | workaround | rules_python's pinned pip 24.3.1 failed on Python 3.15 typing in historical probe P5; current need is unproven | not-filed; only the historical P5 probe exists; no clean current wheel build without the override has run | n/a: no current-pin failure captured | run a clean current LiteRT wheel build without New-PipOverrideRepo; drop it if green, otherwise capture the rules_python/pip diagnostic and file there |

<!-- generated:patch-register.windows-litert:end -->

## Trees the LiteRT wheel fetches

`Invoke-LitertExternalRewrite` rewrites these after the fetch; each anchor miss throws. The rewrites follow upstream
LiteRT's own `ci/build_pip_package_with_bazel_windows.ps1`, so ask LiteRT first whether the fixes
belong in its `third_party` patches.

<!-- generated:patch-register.windows-litert-trees:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WL9](#wl9) | protocolbuffers/protobuf | java `context.h` includes `field_common.h` | `windows/scripts/build/Build-LitertWheelBazel.ps1::Invoke-LitertExternalRewrite`, `windows/scripts/build/Build-LitertWheelBazel.ps1::compiler\java\context.h`, `windows/scripts/build/Build-LitertWheelBazel.ps1::compiler\java\BUILD.bazel` | required | protoc's java generator does not compile | fixed-upstream; v32 source carries field_common.h/BUILD changes; current LiteRT protobuf pin is v6.31.1. Saved CI and direct local rewrites cover context.h/BUILD.bazel, but effective tree/graph and clean wheel build + artifact + runtime A/B are unproven | LITERT_VERSION at a reconciled effective pin containing protobuf v32+, after effective fetched-tree/dependency-graph verification and clean pinned wheel build + artifact + runtime A/B | keep the rewrites now; at a reconciled containing pin inspect the effective external/com_google_protobuf tree and dependency graph, then require clean pinned wheel build + artifact + runtime A/B before retiring any proven-redundant hunk |
| [WL10](#wl10) | protocolbuffers/protobuf | `UntypedMessage` holds `unique_ptr`; `InsertField` rewritten | `windows/scripts/patches/litert/untyped_message_insert_field.cc`, `windows/scripts/build/Build-LitertWheelBazel.ps1::Get-LitertGetMessageSource`, `windows/scripts/build/Build-LitertWheelBazel.ps1::Invoke-LitertExternalRewrite`, `windows/scripts/build/Build-LitertWheelBazel.ps1::unparser_traits.h` | required | an incomplete type in a `std::variant` fails | fixed-upstream; v32 changes fields_ to absl::flat_hash_map<int32_t, std::unique_ptr<Value>>, but leaves UntypedMessage variant/vector alternatives by value; saved v6.31.1 source has direct storage. Coupled CI/direct rewrites lack effective tree/graph and clean wheel build + artifact + runtime A/B | LITERT_VERSION at a reconciled effective pin containing protobuf v32+, after hunk-by-hunk effective fetched-tree/dependency-graph verification and clean pinned wheel build + artifact + runtime A/B | keep the coupled rewrite set now; at a reconciled containing pin inspect the effective external/com_google_protobuf tree and dependency graph, then require clean pinned wheel build + artifact + runtime A/B before retiring any proven-redundant hunk |

<!-- generated:patch-register.windows-litert-trees:end -->

Dropped at v2.5.0, which fixes them upstream: the OpenVINO plugins left the Windows wheel's package
data, LiteRT's own `third_party/absl/source_location.patch` sets `ABSL_OPTION_USE_STD_SOURCE_LOCATION`
to 0, and highwayhash and snappy are no longer fetched, so their rewrites would throw on a missing file.

## google-ai-edge/LiteRT-LM

Pins: `LITERT_LM_VERSION` and `shared/upstream/litert-lm/`. Repo:
<https://github.com/google-ai-edge/LiteRT-LM>. Upstream's CMake presets build it with clang-cl on both
architectures, so no source patch is left. The arm64 lane also needs [WL3](#wl3)'s XNNPACK flags and
[WL44](#wl44)'s define.

<!-- generated:patch-register.windows-litert-lm:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WL43](#google-ai-edgelitert-lm) | mlc-ai/tokenizers-cpp | our `Cargo.lock` is copied into its crate | `windows/scripts/build/Build-LitertLmFromSource.ps1::Add-LitertLmCargoLock`, `shared/upstream/litert-lm/tokenizers-cpp.Cargo.lock` | policy | nothing breaks; the crates float | wont-file | n/a: local choice | keep local; re-derive at each LiteRT-LM bump |
| [WL44](#wl44) | protocolbuffers/protobuf | `__SEH__` defined for the C files of the arm64 build | `windows/scripts/build/Build-LitertLmFromSource.ps1::Get-LitertLmConfigureArg` | required | clang-cl fails on upb's `encoder.c` for arm64 | fixed-upstream; fixed on main with the _WIN32 guard; sources.lock pins protobuf 36.1 f377bfef, which still has only #ifndef __SEH__ | LITERT_LM_VERSION once its protobuf has the `_WIN32` check | at a protobuf bump with the _WIN32 guard, drop only after a clean arm64 LiteRT-LM build and upb artifact/runtime A/B |

<!-- generated:patch-register.windows-litert-lm:end -->

## Evidence

What the check against upstream's current code found, per record.

- <a id="wl2"></a>WL2, the C API exports: `c_api_types.h` checks `TFL_STATIC_LIBRARY_BUILD` before `TFL_COMPILE_LIBRARY`, and the define is PUBLIC, so a Windows shared build exports no C API. Reorder the macros or make it PRIVATE. [`c_api_types.h:55`](https://github.com/google-ai-edge/LiteRT/blob/e2499bc3ff/tflite/core/c/c_api_types.h#L55), [`tflite/CMakeLists.txt:714`](https://github.com/google-ai-edge/LiteRT/blob/e2499bc3ff/tflite/CMakeLists.txt#L714), [`c/CMakeLists.txt:73`](https://github.com/google-ai-edge/LiteRT/blob/e2499bc3ff/tflite/c/CMakeLists.txt#L73)
- <a id="wl3"></a>WL3, XNNPACK: the aarch64 `.S` kernels get only `/arch:armv8.2` under the MSVC frontend, but SME already has a clang-cl branch. Reuse that branch; medium confidence, not built. [XNNPACK `CMakeLists.txt:1200`](https://github.com/google/XNNPACK/blob/5dbaecf736/CMakeLists.txt#L1200-L1221)
- <a id="wl4"></a>WL4, `backports.strenum`: PR #5298 makes exactly our change and is open. Add a +1 there. [LiteRT#5298](https://github.com/google-ai-edge/LiteRT/pull/5298), [`setup_with_binary.py:220`](https://github.com/google-ai-edge/LiteRT/blob/e2499bc3ff/ci/tools/python/wheel/setup_with_binary.py#L220)
- <a id="wl5"></a>WL5, rules_ml_toolchain: it still passes `base_url = ""`, which rules_python 2.x no longer knows. Removing the line is trivial and ends our patch inside a patch. [`python_register_toolchain.bzl:69`](https://github.com/google-ml-infra/rules_ml_toolchain/blob/0a71423c94/py/python_register_toolchain.bzl#L69-L71)
- <a id="wl8"></a>WL8, prebuilts/OpenVINO: the source downloads declare no SHA256. Empty
  `OPENVINO_NATIVE_DIR` diverts `intel_openvino` but not the separate `@intel_openvino_windows`
  fallback, which has no `local_path_env`. The inspected channel is release 2026.5.0, not the script
  comment's "nightly". No effective repository output, dependency graph, fetched-archive receipt or
  clean pinned A/B proves the resulting artifact or justifies narrowing. Keep both overrides local and
  independent of WL45's pip A/B.
- <a id="wl45"></a>WL45, pip override: only historical probe P5 records rules_python's pip 24.3.1 failing
  on Python 3.15 typing. No clean current wheel build without `New-PipOverrideRepo` has run. Drop the
  override if that build is green; otherwise capture the current diagnostic and file it to rules_python.
- <a id="wl9"></a>WL9, protobuf `java/context.h`: v32 source adds `field_common.h` and related BUILD target changes; the current LiteRT protobuf pin is v6.31.1. The saved CI script and direct local build both contain rewrites, but no effective fetched-tree/dependency-graph receipt or clean wheel build + artifact + runtime A/B proves removal. At a reconciled containing pin, verify the effective tree and graph, then require that A/B before retiring any hunk. [protobuf fix](https://github.com/protocolbuffers/protobuf/commit/3765ff4fb855e08bb5e8ef692c539e2048eae366), [`v6.31.1 context.h:15`](https://github.com/protocolbuffers/protobuf/blob/v6.31.1/src/google/protobuf/compiler/java/context.h#L15)
- <a id="wl10"></a>WL10, `UntypedMessage`: v32 changes `fields_` to `absl::flat_hash_map<int32_t, std::unique_ptr<Value>>`. It leaves `UntypedMessage` variant/vector alternatives by value. Saved v6.31.1 source has the direct Value map and by-value alternatives. The local/PR5447 carrier instead rewrites variant/vector storage, GetMessage, InsertField and unparser_traits.h together. Both the saved CI script and direct local build contain that carrier. The effective fetched tree, Bazel graph and produced wheel remain unverified, so redundancy and removal safety are unproven. Keep the coupled set unless a reconciled containing pin passes tree/graph inspection and clean wheel build, artifact and runtime A/B. [protobuf fix](https://github.com/protocolbuffers/protobuf/commit/3b1ba48c73), [`v6.31.1 untyped_message.h:148`](https://github.com/protocolbuffers/protobuf/blob/v6.31.1/src/google/protobuf/json/internal/untyped_message.h#L148-L159)
- <a id="wl44"></a>WL44, upb `encoder.c`: arm64 inline alignment causes 'Failed to evaluate function length in SEH unwind info' ([llvm#47432](https://github.com/llvm/llvm-project/issues/47432)). The locked protobuf 36.1 commit has only `#ifndef __SEH__`; main adds the `_WIN32` check. The local arm64 `/D__SEH__` flag remains the current-lock workaround. [LLVM#122707](https://github.com/llvm/llvm-project/issues/122707) is a closed duplicate of #47432; open LLVM alternatives are not upb artifact proof. At a reconciled containing lock, verify the effective tree/graph, then require clean arm64 LiteRT-LM build + upb artifact + runtime A/B before dropping the define. [`locked encoder.c`](https://github.com/protocolbuffers/protobuf/blob/f377bfefc5e2cfab68b816903c25b23e091c439d/upb/wire/internal/encoder.c#L173-L177), [`main encoder.c`](https://github.com/protocolbuffers/protobuf/blob/main/upb/wire/internal/encoder.c#L173-L177)
