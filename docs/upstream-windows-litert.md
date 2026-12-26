<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Windows upstream inventory: LiteRT and LiteRT-LM

What the Windows LiteRT and LiteRT-LM builds change in upstream code, including the Bazel and
CMake dependencies they fetch. The tables are generated from `docs/patches/windows-litert.json`;
[the schema](patch-register.md) defines the columns.

Three lanes run: `Build-LitertFromSource.ps1` (LiteRT through CMake), `Build-LitertWheelBazel.ps1` (the
LiteRT wheel through Bazel) and `Build-LitertLmBazel.ps1` (LiteRT-LM through Bazel).
LiteRT-LM's CMake lane is gone, with its records WL19 to WL42: nothing called it.

## google-ai-edge/LiteRT

Pins: `LITERT_VERSION` with `LITERT_WINDOWS_SOURCE_COMMIT`. Repo:
<https://github.com/google-ai-edge/LiteRT>. The GStreamer build copies `include\tflite` to
`include\tensorflow\lite` for its tflite plugin ([WM10](upstream-windows-media.md#wm10)).

<!-- generated:patch-register.windows-litert:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WL1](#google-ai-edgelitert) | google-ai-edge/LiteRT | tflite proto `CMakeLists.txt` become empty INTERFACE projects | `windows/scripts/build/Build-LitertFromSource.ps1::proto_stub_` | workaround | configure runs protoc generation it cannot do | wont-file | n/a: local choice | keep local |
| [WL2](#wl2) | google-ai-edge/LiteRT | a SHARED `tensorflowlite_c` target with the C API sources | `windows/scripts/build/Build-LitertFromSource.ps1::tensorflowlite_c`, `windows/scripts/build/Build-LitertFromSource.ps1::Assert-LitertCapiSourceParity` | required | the tflite plugin has no C API DLL to link | filed; [google-ai-edge/LiteRT#13398](https://github.com/google-ai-edge/LiteRT/issues/13398) open | n/a: no upstream fix yet | address feedback on #13398 |
| [WL3](#wl3) | google/XNNPACK | aarch64 `.S` kernels get an `.arch` line | `windows/scripts/build/Build-LitertFromSource.ps1::Add-LitertArmAsmFeatures` | workaround | the arm64 cross cannot assemble the kernels | filed; [google/XNNPACK#12490](https://github.com/google/XNNPACK/issues/12490) open | n/a: no upstream fix yet | address feedback on #12490 |
| [WL4](#wl4) | google-ai-edge/LiteRT | `backports.strenum` only below Python 3.11 | `windows/scripts/patches/litert/002-setup-strenum-marker.patch`, `windows/scripts/build/Build-LitertWheelBazel.ps1::patches\litert` | required | the wheel refuses Python 3.15 | filed; [google-ai-edge/LiteRT#5298](https://github.com/google-ai-edge/LiteRT/issues/5298) open | LITERT_VERSION at a release with #5298 | +1 on #5298 |
| [WL5](#wl5) | google-ml-infra/rules_ml_toolchain | drop `base_url = ""` | `windows/scripts/patches/litert/003-rules-ml-toolchain-base-urls.patch` | required | rules_python 2.2.0 refuses the argument | filed; [google-ml-infra/rules_ml_toolchain#390](https://github.com/google-ml-infra/rules_ml_toolchain/issues/390) open | LITERT_VERSION once its rules_ml_toolchain has the fix | address feedback on #390 |
| [WL6](#google-ai-edgelitert) | google-ai-edge/LiteRT | an `x64_windows-clang-cl` platform | `windows/scripts/patches/litert/004-platforms-windows-clang-cl.patch` | workaround | the `@org_tensorflow` shim lacks the platform | wont-file | n/a: local choice | keep local: upstream uses MSVC |
| [WL7](#google-ai-edgelitert) | google-ai-edge/LiteRT | a Python 3.15 requirements lock | `windows/scripts/patches/litert/requirements_lock_3_15.txt`, `windows/scripts/build/Build-LitertWheelBazel.ps1::requirements_lock_` | policy | the hermetic Python 3.15 has no lock | wont-file | LITERT_VERSION once it ships a 3.15 lock | keep until upstream ships one |
| [WL8](#google-ai-edgelitert) | google-ai-edge/LiteRT | prebuilts, pip and OpenVINO repos overridden | `windows/scripts/build/Build-LitertWheelBazel.ps1::New-LitertPrebuiltsRepo`, `windows/scripts/build/Build-LitertWheelBazel.ps1::New-PipOverrideRepo`, `windows/scripts/build/Build-LitertWheelBazel.ps1::OPENVINO_NATIVE_DIR` | policy | unhashed floating fetches | wont-file | n/a: local choice | keep local (hash pinning) |

<!-- generated:patch-register.windows-litert:end -->

## Trees the LiteRT wheel fetches

`Invoke-LitertExternalRewrite` rewrites these after the fetch; each anchor miss throws. The rewrites follow upstream
LiteRT's own `ci/build_pip_package_with_bazel_windows.ps1`, so ask LiteRT first whether the fixes
belong in its `third_party` patches.

<!-- generated:patch-register.windows-litert-trees:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WL9](#wl9) | protocolbuffers/protobuf | java `context.h` includes `field_common.h` | `windows/scripts/build/Build-LitertWheelBazel.ps1::Invoke-LitertExternalRewrite` | required | protoc's java generator does not compile | fixed-upstream; in protobuf v32.0 | LITERT_VERSION once it pins protobuf v32.0 or later | drop at LiteRT's protobuf bump |
| [WL10](#wl10) | protocolbuffers/protobuf | `UntypedMessage` holds `unique_ptr`; `InsertField` rewritten | `windows/scripts/patches/litert/untyped_message_insert_field.cc`, `windows/scripts/build/Build-LitertWheelBazel.ps1::Get-LitertGetMessageSource` | required | an incomplete type in a `std::variant` fails | fixed-upstream; v32.0 fixes it another way | LITERT_VERSION once it pins protobuf v32.0 or later | build once at the protobuf bump, then drop |
| [WL11](#trees-the-litert-wheel-fetches) | protocolbuffers/protobuf | objectivec and rust generators dropped from protoc | `windows/scripts/build/Build-LitertWheelBazel.ps1::objectivec` | optimisation | nothing; protoc builds two unused generators | wont-file | n/a: local choice | keep local |

<!-- generated:patch-register.windows-litert-trees:end -->

Dropped at v2.5.0, which fixes them upstream: the OpenVINO plugins left the Windows wheel's package
data, LiteRT's own `third_party/absl/source_location.patch` sets `ABSL_OPTION_USE_STD_SOURCE_LOCATION`
to 0, and highwayhash and snappy are no longer fetched, so their rewrites would throw on a missing file.

## google-ai-edge/LiteRT-LM, Bazel lane

Pins: `LITERT_LM_VERSION`, `LITERT_LM_BAZEL_WINDOWS_VERSION`. Repo:
<https://github.com/google-ai-edge/LiteRT-LM>.

<!-- generated:patch-register.windows-litert-lm-bazel:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [WL12](#google-ai-edgelitert-lm-bazel-lane) | google-ai-edge/LiteRT-LM | WORKSPACE Highway becomes `LITERT_LM_HIGHWAY_VERSION` | `windows/scripts/build/Build-LitertLmBazel.ps1::Set-LitertLmHighwayPin` | workaround | Highway 1.3.0 does not build here | fixed-upstream; [google/highway#2705](https://github.com/google/highway/issues/2705) closed | LITERT_LM_VERSION 0.21.0 or later | drop at that LiteRT-LM bump |
| [WL13](#google-ai-edgelitert-lm-bazel-lane) | google/highway | `HWY_DISABLED_TARGETS` drops the AVX-512 targets | `windows/scripts/build/Build-LitertLmBazel.ps1::HWY_DISABLED_TARGETS` | workaround | the AVX-512 targets fail under clang-cl | wont-file | n/a: local choice | re-test with each LLVM bump |
| [WL14](#wl14) | google-ai-edge/LiteRT | Dawn's source download gets a `sha256` | `windows/scripts/build/Build-LitertLmBazel.ps1::Set-LitertLmDawnSourcePin` | policy | nothing breaks; the fetch is unhashed | filed; [google-ai-edge/LiteRT#13397](https://github.com/google-ai-edge/LiteRT/issues/13397) open | n/a: no upstream fix yet | address feedback on #13397 |
| [WL16](#google-ai-edgelitert-lm-bazel-lane) | google-ai-edge/LiteRT-LM | minizip from the GitHub release, not zlib.net | `windows/scripts/build/Build-LitertLmBazel.ps1::zlib.net/fossils` | workaround | the zlib.net fossils fetch is flaky | wont-file | n/a: local choice | keep local |
| [WL17](#wl17) | tensorflow/tensorflow | `ANDROID_NDK_VERSION` emptied | `windows/scripts/build/Build-LitertLmBazel.ps1::ANDROID_NDK_VERSION` | workaround | `int()` fails on a dotted NDK revision | wont-file; [tensorflow/tensorflow#131532](https://github.com/tensorflow/tensorflow/issues/131532) closed; TensorFlow closed #131532 as low priority | n/a: no upstream fix yet | keep local |
| [WL18](#google-ai-edgelitert-lm-bazel-lane) | google-ai-edge/LiteRT-LM | clang-cl toolchain, ISA floor, `/DEBUG:NONE`, `python3` shim | `windows/scripts/build/Build-LitertLmBazel.ps1::Write-BazelPython3Shim`, `windows/scripts/build/Build-LitertLmBazel.ps1::/DEBUG:NONE`, `windows/scripts/modules/WindowsBazel.Common.psm1::Get-BazelClangClArg` | policy | the build would use MSVC and no ISA floor | wont-file | n/a: local choice | keep local |

<!-- generated:patch-register.windows-litert-lm-bazel:end -->

## Evidence

What the check against upstream's current code found, per record.

- <a id="wl2"></a>WL2, the C API exports: `c_api_types.h` checks `TFL_STATIC_LIBRARY_BUILD` before `TFL_COMPILE_LIBRARY`, and the define is PUBLIC, so a Windows shared build exports no C API. Reorder the macros or make it PRIVATE. [`c_api_types.h:55`](https://github.com/google-ai-edge/LiteRT/blob/e2499bc3ff/tflite/core/c/c_api_types.h#L55), [`tflite/CMakeLists.txt:714`](https://github.com/google-ai-edge/LiteRT/blob/e2499bc3ff/tflite/CMakeLists.txt#L714), [`c/CMakeLists.txt:73`](https://github.com/google-ai-edge/LiteRT/blob/e2499bc3ff/tflite/c/CMakeLists.txt#L73)
- <a id="wl3"></a>WL3, XNNPACK: the aarch64 `.S` kernels get only `/arch:armv8.2` under the MSVC frontend, but SME already has a clang-cl branch. Reuse that branch; medium confidence, not built. [XNNPACK `CMakeLists.txt:1200`](https://github.com/google/XNNPACK/blob/5dbaecf736/CMakeLists.txt#L1200-L1221)
- <a id="wl4"></a>WL4, `backports.strenum`: PR #5298 makes exactly our change and is open. Add a +1 there. [LiteRT#5298](https://github.com/google-ai-edge/LiteRT/pull/5298), [`setup_with_binary.py:220`](https://github.com/google-ai-edge/LiteRT/blob/e2499bc3ff/ci/tools/python/wheel/setup_with_binary.py#L220)
- <a id="wl5"></a>WL5, rules_ml_toolchain: it still passes `base_url = ""`, which rules_python 2.x no longer knows. Removing the line is trivial and ends our patch inside a patch. [`python_register_toolchain.bzl:69`](https://github.com/google-ml-infra/rules_ml_toolchain/blob/0a71423c94/py/python_register_toolchain.bzl#L69-L71)
- <a id="wl9"></a>WL9, protobuf `java/context.h`: protobuf v32.0 and later include `field_common.h` there. The rewrite goes when LiteRT pins that protobuf. [protobuf commit](https://github.com/protocolbuffers/protobuf/commit/3765ff4fb855e08bb5e8ef692c539e2048eae366), [`context.h:15`](https://github.com/protocolbuffers/protobuf/blob/9d64a3a23c/src/google/protobuf/compiler/java/context.h#L15)
- <a id="wl10"></a>WL10, `UntypedMessage`: from protobuf v32.0 it holds its values through `unique_ptr`, a different fix from ours. Build once under clang-cl at LiteRT's protobuf bump. [protobuf commit](https://github.com/protocolbuffers/protobuf/commit/3b1ba48c73), [`untyped_message.h:243`](https://github.com/protocolbuffers/protobuf/blob/9d64a3a23c/src/google/protobuf/json/internal/untyped_message.h#L243)
- <a id="wl14"></a>WL14, Dawn: the download in `third_party/dawn/workspace.bzl` still has no sha256. A one-line hash is a supply-chain gain for everyone and ends our `patch_cmd`. [`workspace.bzl:206`](https://github.com/google-ai-edge/LiteRT/blob/e2499bc3ff4c/third_party/dawn/workspace.bzl#L206)
- <a id="wl17"></a>WL17, `android_configure.bzl`: it still calls `int()` on a dotted NDK revision, in TensorFlow and in LiteRT's copy. A one-line major-version parse, though it only tidies our environment. TensorFlow closed [#131532](https://github.com/tensorflow/tensorflow/pull/131532) as low priority. [`android_configure.bzl:70`](https://github.com/tensorflow/tensorflow/blob/1d59e426ec/third_party/android/android_configure.bzl#L70-L71)
