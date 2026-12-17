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
| tflite proto `CMakeLists.txt` files become empty INTERFACE projects | LS:73-89 | local | keep local |
| a SHARED `tensorflowlite_c` target is added | LS:92-128 | not filed | file issue: `TFL_STATIC_LIBRARY_BUILD` blanks `TFL_CAPI_EXPORT` before `TFL_COMPILE_LIBRARY` is checked |
| XNNPACK aarch64 `.S` kernels get an `.arch` line; per-TU `-march` flags | LS:22-44, 196-213, arm64 cross only | not filed | file issue on [google/XNNPACK](https://github.com/google/XNNPACK): it adds the features only for GNU frontends |
| OpenVINO plugins dropped from the Windows wheel | `windows/scripts/patches/litert/001-wheel-windows-drop-openvino.patch` | local | keep local: their SDK is an unhashed nightly |
| `backports.strenum` marked `python_version<"3.11"` | `.../002-setup-strenum-marker.patch` | not filed | draft PR |
| `rules_ml_toolchain` gets a patch that drops `base_url = ""` | `.../003-rules-ml-toolchain-base-urls.patch` | not filed | file issue on [google-ml-infra/rules_ml_toolchain](https://github.com/google-ml-infra/rules_ml_toolchain): rules_python 2.2.0 refuses the argument |
| a Python 3.15 requirements lock | `windows/scripts/patches/litert/requirements_lock_3_15.txt` | local | keep local until upstream ships a 3.15 lock |
| `@litert_prebuilts` and `@pypi__pip` overridden; OpenVINO fetch suppressed; hermetic Python from the image | LW:66-137 | local | keep local (hash pinning) |
| `include\tflite` copied to `include\tensorflow\lite` | `Build-GstreamerFromSource.ps1:1556-1572` | consumer side | see [the GStreamer row](upstream-windows-media.md#gstreamergstreamer) |

## Trees the LiteRT wheel fetches

LW:151-231 rewrites these after the fetch; each anchor miss throws. The rewrites follow upstream
LiteRT's own `ci/build_pip_package_with_bazel_windows.ps1`, so ask LiteRT first whether the fixes
belong in its `third_party` patches.

| Upstream | Change | Status | Next step |
| --- | --- | --- | --- |
| [abseil/abseil-cpp](https://github.com/abseil/abseil-cpp) | `ABSL_OPTION_USE_STD_SOURCE_LOCATION` 2 to 0 | local, mirrors LiteRT's script | keep local |
| [protocolbuffers/protobuf](https://github.com/protocolbuffers/protobuf) | java `context.h` includes `field_common.h` | not filed | file issue with LiteRT's pinned protobuf |
| protobuf | `UntypedMessage` holds `unique_ptr`; a `GetMessage` accessor; `InsertField` rewritten (`windows/scripts/patches/litert/untyped_message_insert_field.cc`) | not filed | re-check on protobuf `main`, then file issue: an incomplete type in a `std::variant` |
| protobuf | objectivec and rust generators dropped from protoc | local | keep local |
| [google/highwayhash](https://github.com/google/highwayhash) | `HH_ALIGNAS` as `__declspec(align)` and moved before each declaration | local | keep local; `master` still uses `alignas` after the type |
| [google/snappy](https://github.com/google/snappy) | `--per_file_copt=external/snappy/.*@-mbmi2` | local | keep local |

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
| tokenizers ExternalProject rewritten for Ninja and `tokenizers_c.lib` | LMS:259-287; `windows/scripts/patches/litert-lm/tokenizers_libname_patch.cmake` | #3245; the library name is a [mlc-ai/tokenizers-cpp](https://github.com/mlc-ai/tokenizers-cpp) defect | file issue on tokenizers-cpp: key the name on the Windows ABI |
| duplicate `tflite_profiling` proto rule; Android-only `atrace_profiler.cc` | LMS:290-304 | #3245 | comment on #3245 |
| `-isystem` for flatbuffers in the LiteRT flags | LMS:317-322 | #3245 | comment on #3245 |
| new INTERFACE targets for constrained decoding and the preprocessor; `SUPPORT_SRC` globs | `Export-LitertLmBridge.ps1:59-204` | #3245 | comment on #3245 |
| protobuf: upb generators skipped, host protoc used | LMS:241-251; `windows/scripts/patches/litert-lm/protobuf-upb-generators-skip.cmake` | local | keep local |
| sentencepiece: `-fPIC` stripped, CLI tools skipped | `windows/scripts/patches/litert-lm/sentencepiece-winfix.cmake` | not filed | file issue on [google/sentencepiece](https://github.com/google/sentencepiece): `-fPIC` keyed on the compiler id |
| sentencepiece: duplicate `ABSL_FLAG(minloglevel)` dropped | same file | not filed | file issue with the one above: an ODR clash with `absl_log_flags` |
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
