<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Windows upstream inventory: LiteRT and LiteRT-LM

What the Windows LiteRT and LiteRT-LM builds change in upstream code, including the Bazel and
CMake dependencies they fetch. Column meanings: [upstream-windows-patches.md](upstream-windows-patches.md).
Paths are under
`windows/scripts/build/` unless they start with `windows/`. `LS` is `Build-LitertFromSource.ps1`,
`LW` is `Build-LitertWheelBazel.ps1`, `LMB` is `Build-LitertLmBazel.ps1` and `LMS` is
`Build-LitertLmFromSource.ps1`.

Three lanes run: LS (LiteRT through CMake), LW (the LiteRT wheel through Bazel) and LMB (LiteRT-LM
through Bazel). LMS and `Export-LitertLmBridge.ps1` are the frozen CMake fallback for LiteRT-LM.
Nothing calls them today, so their edits and the shims under `windows/scripts/shims/` are dormant.

## google-ai-edge/LiteRT

Pins: `LITERT_VERSION` with `LITERT_WINDOWS_SOURCE_COMMIT`. Repo:
<https://github.com/google-ai-edge/LiteRT>.

| Change | Local file | Status | Next step |
| --- | --- | --- | --- |
| tflite proto `CMakeLists.txt` files become empty INTERFACE projects | LS:88-104 | local | keep local |
| a SHARED `tensorflowlite_c` target is added, with every `core/c` source upstream's `tflite/c` target lists (v2.5.0 adds `c_api_create.cc`); `Assert-LitertCapiSourceParity` fails on a new one | LS:46-59, 106-144 | not filed | file issue: `TFL_STATIC_LIBRARY_BUILD` blanks `TFL_CAPI_EXPORT` before `TFL_COMPILE_LIBRARY` is checked |
| XNNPACK aarch64 `.S` kernels get an `.arch` line; per-TU `-march` flags | LS:22-44, 211-233, arm64 cross only | not filed | file issue on [google/XNNPACK](https://github.com/google/XNNPACK): it adds the features only for GNU frontends |
| `backports.strenum` marked `python_version<"3.11"` | `.../002-setup-strenum-marker.patch` | not filed | draft PR |
| `rules_ml_toolchain` gets a patch that drops `base_url = ""` | `.../003-rules-ml-toolchain-base-urls.patch` | not filed | file issue on [google-ml-infra/rules_ml_toolchain](https://github.com/google-ml-infra/rules_ml_toolchain): rules_python 2.2.0 refuses the argument |
| a `x64_windows-clang-cl` platform in `platforms/BUILD`, since v2.5.0's `@org_tensorflow` is a shim without TensorFlow's toolchains | `.../004-platforms-windows-clang-cl.patch` | local | keep local: upstream builds Windows with MSVC |
| a Python 3.15 requirements lock | `windows/scripts/patches/litert/requirements_lock_3_15.txt` | local | keep local until upstream ships a 3.15 lock |
| `@litert_prebuilts` and `@pypi__pip` overridden; OpenVINO fetch suppressed; hermetic Python from the image | LW:37-135 | local | keep local (hash pinning) |
| `include\tflite` copied to `include\tensorflow\lite` | `Build-GstreamerFromSource.ps1:1556-1572` | consumer side | see [the GStreamer row](upstream-windows-media.md#gstreamergstreamer) |

## Trees the LiteRT wheel fetches

LW:149-202 rewrites these after the fetch; each anchor miss throws. The rewrites follow upstream
LiteRT's own `ci/build_pip_package_with_bazel_windows.ps1`, so ask LiteRT first whether the fixes
belong in its `third_party` patches.

| Upstream | Change | Status | Next step |
| --- | --- | --- | --- |
| [protocolbuffers/protobuf](https://github.com/protocolbuffers/protobuf) | java `context.h` includes `field_common.h` | not filed | file issue with LiteRT's pinned protobuf |
| protobuf | `UntypedMessage` holds `unique_ptr`; a `GetMessage` accessor; `InsertField` rewritten (`windows/scripts/patches/litert/untyped_message_insert_field.cc`) | not filed | re-check on protobuf `main`, then file issue: an incomplete type in a `std::variant` |
| protobuf | objectivec and rust generators dropped from protoc | local | keep local |

Dropped at v2.5.0, which fixes them upstream: the OpenVINO plugins left the Windows wheel's package
data, LiteRT's own `third_party/absl/source_location.patch` sets `ABSL_OPTION_USE_STD_SOURCE_LOCATION`
to 0, and highwayhash and snappy are no longer fetched, so their rewrites would throw on a missing file.

## google-ai-edge/LiteRT-LM, Bazel lane

Pins: `LITERT_LM_VERSION`, `LITERT_LM_BAZEL_WINDOWS_VERSION`. Repo:
<https://github.com/google-ai-edge/LiteRT-LM>.

| Change | Local file | Status | Next step |
| --- | --- | --- | --- |
| WORKSPACE Highway 1.3.0 becomes `LITERT_LM_HIGHWAY_VERSION` | LMB:101-119 (`Set-LitertLmHighwayPin`) | fixed upstream in Highway 1.4.0 ([google/highway#2705](https://github.com/google/highway/issues/2705), closed) | drop when LiteRT-LM pins Highway 1.4.0 or later |
| `HWY_DISABLED_TARGETS` turns off the AVX-512 targets | LMB:58 | local | keep local; re-test with each LLVM bump |
| Dawn's source download gets a `sha256` through `patch_cmds` | LMB:72-83 | not filed | draft PR to LiteRT's `third_party/dawn/workspace.bzl`: the fetch is unhashed |
| bare Android rules commented out | LMB:121-135 | local; a no-op on the pin | keep local |
| minizip URL moves from zlib.net to the GitHub release | LMB:302-303 | local | keep local |
| `ANDROID_NDK_VERSION` emptied for TF's `android_configure.bzl` | LMB:58, 307-310 | not filed | file issue on [tensorflow/tensorflow](https://github.com/tensorflow/tensorflow): `int()` on a dotted NDK revision |
| clang-cl toolchain, ISA floor, `/DEBUG:NONE`, a `python3` shim | LMB:204-213, 321-334; `windows/scripts/modules/WindowsBazel.Common.psm1:66-143` | local | keep local |

## google-ai-edge/LiteRT-LM, the dormant CMake lane

[LiteRT-LM#3245](https://github.com/google-ai-edge/LiteRT-LM/issues/3245) is open and reports that
the CMake lane is stale against Bazel. The rows marked "#3245" are covered by it. Their anchors
target an older release, and most only warn on a miss, so several may be silent no-ops at the pin.
Re-check them before adding anything to #3245.

| Change | Local file | Status | Next step |
| --- | --- | --- | --- |
| minja `MINJA_EXAMPLE_ENABLE` typo | LMS:153-155 | #3245 | comment on #3245 |
| four missing protos; a stale abseil tag; a stale LiteRT commit | LMS:158-187 | #3245 | comment on #3245 |
| native `flatc` on Windows; inner build forced to Release | LMS:190-206 | #3245 | comment on #3245 |
| `engine_impl.cc` rename, placeholder sources, about 20 orphan sources added | LMS:697-747; `Export-LitertLmBridge.ps1:215-286` | #3245 | comment on #3245 |
| re2, ANTLR and protobuf CRT settings | LMS:395-409, 784-789 | #3245 | comment on #3245 |
| `/WHOLEARCHIVE` link branch for clang on Windows | LMS:415-425 | #3245 | comment on #3245 |
| `runtime_util_logging` made STATIC; two constrained-decoding sources | LMS:796-812 | #3245 | comment on #3245 |
| `lib*.a` names mapped to `*.lib` in the target maps | LMS:759-831 | #3245 | comment on #3245 |
| `SetWeightCacheFd` under `#if !_WIN32` | LMS:333-338 | #3245 | comment on #3245 |
| tokenizers ExternalProject rewritten for Ninja and `tokenizers_c.lib` | LMS:259-287; `windows/scripts/patches/litert-lm/tokenizers_libname_patch.cmake` | #3245; the tokenizers-cpp rename removed in #922, LiteRT-LM's own import is still renamed | file issue on tokenizers-cpp: key the name on the Windows ABI |
| duplicate `tflite_profiling` proto rule; Android-only `atrace_profiler.cc` | LMS:290-304 | #3245 | comment on #3245 |
| `-isystem` for flatbuffers in the LiteRT flags | LMS:317-322 | #3245 | comment on #3245 |
| new INTERFACE targets for constrained decoding and the preprocessor; `SUPPORT_SRC` globs | `Export-LitertLmBridge.ps1:59-204` | #3245 | comment on #3245 |
| protobuf: upb generators skipped, host protoc used | LMS:241-251; `windows/scripts/patches/litert-lm/protobuf-upb-generators-skip.cmake` | local | keep local |
| sentencepiece: `-fPIC` stripped, CLI tools skipped | `windows/scripts/patches/litert-lm/sentencepiece-winfix.cmake` | `-fPIC` strip removed in #922; the CLI tool skip stays | file issue on [google/sentencepiece](https://github.com/google/sentencepiece): `-fPIC` keyed on the compiler id |
| sentencepiece: duplicate `ABSL_FLAG(minloglevel)` dropped | same file | removed in #922 | file issue with the one above: an ODR clash with `absl_log_flags` |
| TF `model_building.h`: forward declarations before `Buffer` | `windows/scripts/patches/litert-lm/tflite-model-building-friend.cmake` | local | keep local; clang's MSVC friend extension |
| LiteRT `dynamic_loading.cc`: `std::filesystem::path` narrowed with `.string()` | `windows/scripts/patches/litert-lm/litert-patcher-winfix.cmake` | not filed | check LiteRT `main`, then draft PR |
| LiteRT tools set `EXCLUDE_FROM_ALL` | same file | not filed | file issue: the tools ignore `LITERT_BUILD_TOOLS` |
| LiteRT DLLs made STATIC; examples deleted | same file | local | keep local |
| API-skew guards (`SetKernelBatchSize`, `HasQuantization`, `SetPerformanceMode`, `kMinLoggerSeverity`) | LMS:341-389 | local | keep local; they follow the pinned LiteRT |
| `CreateFromFd` returns `UnimplementedError`; LiteRT `support/` grafted | `Export-LitertLmBridge.ps1:139-212` | local | keep local |
| CRT and Rust system-lib pragmas; `crtcompat.cc`; `/alternatename`; empty archive stubs | LMS:79-145, 433-625 | local | keep local (link workarounds) |

## The generic shims

Only LMS reads `windows/scripts/shims/`: `dlfcn.h` over `LoadLibrary`, `unistd.h` with `setenv`
over `_putenv_s`, `alloca.h` and `crtcompat.cc`. They are local and dormant with LMS.

## Verification

The verification pass checked each row below against upstream's current code. [The verdicts](upstreamable-patches.md#verification-verdicts) are defined on the Linux page.

| Row | Verdict | Why | Evidence |
| --- | --- | --- | --- |
| [LiteRT](#google-ai-edgelitert): TFL_STATIC_LIBRARY_BUILD blanks TFL_CAPI_EXPORT before COMPILE_LIBRARY check | send | `c_api_types.h` checks `TFL_STATIC_LIBRARY_BUILD` before `TFL_COMPILE_LIBRARY`, and the define is PUBLIC, so a Windows shared build exports no C API. Reorder the macros or make it PRIVATE. | [`c_api_types.h:55`](https://github.com/google-ai-edge/LiteRT/blob/e2499bc3ff/tflite/core/c/c_api_types.h#L55), [`tflite/CMakeLists.txt:714`](https://github.com/google-ai-edge/LiteRT/blob/e2499bc3ff/tflite/CMakeLists.txt#L714), [`c/CMakeLists.txt:73`](https://github.com/google-ai-edge/LiteRT/blob/e2499bc3ff/tflite/c/CMakeLists.txt#L73) |
| [XNNPACK](#google-ai-edgelitert): aarch64 .S kernels need .arch lines for non-GNU frontends | send | XNNPACK gives the aarch64 `.S` kernels only `/arch:armv8.2` under the MSVC frontend, but SME already has a clang-cl branch. Reuse that branch; medium confidence, not built. | [XNNPACK `CMakeLists.txt:1200`](https://github.com/google/XNNPACK/blob/5dbaecf736/CMakeLists.txt#L1200-L1221) |
| [LiteRT](#google-ai-edgelitert): backports.strenum marked python_version<3.11 | filed | PR #5298 makes exactly our change, `backports.strenum` only below Python 3.11, and is open. Add a +1 there. | [LiteRT#5298](https://github.com/google-ai-edge/LiteRT/pull/5298), [`setup_with_binary.py:220`](https://github.com/google-ai-edge/LiteRT/blob/e2499bc3ff/ci/tools/python/wheel/setup_with_binary.py#L220) |
| [rules_ml_toolchain](#google-ai-edgelitert): Drop base_url='' that rules_python 2.2.0 refuses | send | rules_ml_toolchain still passes `base_url = ""`, which rules_python 2.x no longer knows. Removing the line is trivial and ends our patch inside a patch. | [rules_ml_toolchain `python_register_toolchain.bzl:69`](https://github.com/google-ml-infra/rules_ml_toolchain/blob/0a71423c94/py/python_register_toolchain.bzl#L69-L71) |
| [protobuf](#trees-the-litert-wheel-fetches): java context.h includes field_common.h | fixed | protobuf v32.0 and later include `field_common.h` in `java/context.h`. LiteRT v2.3.0 still pins 31.1, so the patch goes with LiteRT's protobuf bump. | [protobuf commit](https://github.com/protocolbuffers/protobuf/commit/3765ff4fb855e08bb5e8ef692c539e2048eae366), [`context.h:15`](https://github.com/protocolbuffers/protobuf/blob/9d64a3a23c/src/google/protobuf/compiler/java/context.h#L15) |
| [protobuf](#trees-the-litert-wheel-fetches): UntypedMessage: incomplete type in std::variant | fixed | From protobuf v32.0 `UntypedMessage` holds its values through `unique_ptr`, a different fix from ours. Build once under clang-cl at LiteRT's protobuf bump. | [protobuf commit](https://github.com/protocolbuffers/protobuf/commit/3b1ba48c73), [`untyped_message.h:243`](https://github.com/protocolbuffers/protobuf/blob/9d64a3a23c/src/google/protobuf/json/internal/untyped_message.h#L243) |
| [LiteRT (third_party/dawn)](#google-ai-edgelitert-lm-bazel-lane): Dawn source download gets a sha256 | send | The Dawn download in `third_party/dawn/workspace.bzl` still has no sha256. A one-line hash is a supply-chain gain for everyone and ends our `patch_cmd`. | [`workspace.bzl:206`](https://github.com/google-ai-edge/LiteRT/blob/e2499bc3ff4c/third_party/dawn/workspace.bzl#L206) |
| [TensorFlow](#google-ai-edgelitert-lm-bazel-lane): android_configure.bzl int() on a dotted NDK revision | send | `android_configure.bzl` still calls `int()` on a dotted NDK revision, in TensorFlow and LiteRT's copy. A one-line major-version parse, though it only tidies our environment. | [tensorflow `android_configure.bzl:70`](https://github.com/tensorflow/tensorflow/blob/1d59e426ec/third_party/android/android_configure.bzl#L70-L71) |
| [tokenizers-cpp](#google-ai-edgelitert-lm-the-dormant-cmake-lane): Key the library name on the Windows ABI | fixed | tokenizers-cpp tests `WIN32` instead of `MSVC` since #97, and LiteRT-LM pins a fixed commit from v0.20.1. LiteRT-LM's own import is fixed on `main`, not in v0.20.2. | [tokenizers-cpp `CMakeLists.txt:128`](https://github.com/mlc-ai/tokenizers-cpp/blob/c586c52f93/CMakeLists.txt#L128-L132), [tokenizers-cpp#97](https://github.com/mlc-ai/tokenizers-cpp/pull/97) |
| [sentencepiece](#google-ai-edgelitert-lm-the-dormant-cmake-lane): -fPIC keyed on the compiler id, not the platform | fixed | sentencepiece sets `-fPIC` only under `if(NOT WIN32)` since v0.2.2, which LiteRT-LM pins from v0.20.1. Our strip does nothing. | [sentencepiece `CMakeLists.txt:305`](https://github.com/google/sentencepiece/blob/9a5cb47/src/CMakeLists.txt#L305-L307) |
| [sentencepiece](#google-ai-edgelitert-lm-the-dormant-cmake-lane): Duplicate ABSL_FLAG(minloglevel) clashes with absl_log_flags | fixed | sentencepiece dropped its own `minloglevel` flag for `absl::log`, and `src/error.cc` is gone in v0.2.2. Our required regex patch would now fail if the dormant lane ran. | [sentencepiece commit](https://github.com/google/sentencepiece/commit/7d25ca771b) |
| [LiteRT](#google-ai-edgelitert-lm-the-dormant-cmake-lane): dynamic_loading.cc narrows std::filesystem::path with .string() | fixed | Since LiteRT v2.4.0 `dynamic_loading.cc` is not compiled under WIN32 and `dynamic_loading_windows.cc` takes over. The `path.string()` narrowing is moot. | [`CMakeLists.txt:62`](https://github.com/google-ai-edge/LiteRT/blob/e2499bc3ff/litert/core/CMakeLists.txt#L62) |
| [LiteRT](#google-ai-edgelitert-lm-the-dormant-cmake-lane): Tools ignore LITERT_BUILD_TOOLS | filed | Open PR #11532 declares `LITERT_BUILD_TOOLS` and wraps `add_subdirectory(tools)`; LiteRT-LM already passes the option. Review or +1 there. | [LiteRT#11532](https://github.com/google-ai-edge/LiteRT/pull/11532), [`CMakeLists.txt:446`](https://github.com/google-ai-edge/LiteRT/blob/e2499bc3ff/litert/CMakeLists.txt#L446) |
