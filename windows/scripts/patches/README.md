<!-- Reviewer-facing catalogue of the Windows source-build patches. Keep in sync with the
     windows/scripts/build/Build-*.ps1 scripts and windows/scripts/modules/WindowsSourceBuild.Common.psm1. -->

# Windows source-build patches

The Windows container builds ONNX Runtime, ONNX-GenAI, OpenCV, FFmpeg, LiteRT, LiteRT-LM, TVM,
IREE, HailoRT, GStreamer and its own patched clang/LLVM (plus MIGraphX on the rocm lane)
**from source with clang-cl / lld-link**. clang-cl is stricter than MSVC in a number of
spots these upstreams rely on MSVC leniency for, so each source tree needs a few edits before it
compiles. Those edits live in two forms:

1. **Static `.patch` files** in this directory — applied by `Invoke-SourcePatch` (git-apply with a
   `patch.exe` fallback, `--ignore-whitespace`). Used where the target file + hunk are **stable across
   the pinned upstream version** and the change is expressible as a unified diff. These are the
   reviewable, upstreamable artifacts.
2. **Inline patches** in the `Build-*.ps1` scripts / `WindowsSourceBuild.Common.psm1` — applied by
   `Invoke-InlineRegexPatch` (regex, guarded), `Edit-SourceFile` (arbitrary scriptblock transform),
   or `Add-FileBlockOnce` (idempotent graft). Used where a static `.patch` would **silently rot** (it
   targets a floating dep SHA / ExternalProject-fetched tree / installed toolset header), where the
   edit is **not a textual diff** (a binary byte-filter or a whole-file replacement), or where a
   **per-file conditional** is needed. Every inline patch is guarded and **warns-not-throws** on an
   anchor miss, so an upstream fix or version bump degrades to a NOTE rather than a hard failure.

**Sending one of these upstream?** The graded register of every Windows-lane
third-party change — what to file, what must stay local, and what upstream has
already fixed — is [`docs/upstream-windows-patches.md`](../../../docs/upstream-windows-patches.md).
The ready-to-send patches and their PR descriptions, and the superseded ones,
are under [`windows/upstream/`](../../upstream/README.md). Do not post any of them
without the owner saying so.

Where a `.patch` could drift, the build applies it **first** and falls back to the drift-tolerant
inline form in a `try/catch` (see `008-cuda-plugin-clangcl-force-include` and `003-dml-clangcl-compat` in
`Build-OnnxFromSource.ps1`) — best of both: a clean diff for review, a robust net for CI.

## Static `.patch` files

All paths are `-p1`, applied to the root of the named upstream checkout. Pinned versions come from
`linux/scripts/01-core/versions.env` (the single source of truth).

| Patch | Upstream @ pinned ref | What it does | git headers |
|-------|-----------------------|--------------|-------------|
| `onnxruntime/001-softmax-clangcl-keywords.patch` | microsoft/onnxruntime **`ONNXRUNTIME_VERSION`** | `softmax.cc`: the one real ISO-646 keyword operator `or` → `\|\|` on the dispatch `if` (clang-cl in MS-compat mode treats `or` as an identifier without `<iso646.h>`). Comments left untouched. | ✅ `index` |
| `onnxruntime/003-dml-clangcl-compat.patch` | microsoft/onnxruntime **`ONNXRUNTIME_VERSION`** | DirectML EP (5 files) under clang-cl + `USE_DML=ON`: (#1) out-of-line `AbstractOperatorDesc` special members / `GetTensors<>()` / 4 tensor accessors past `OperatorField`'s definition to break a mutual-recursion incomplete-type (llvm #57700); (#2) drop the spurious `.##Z` token-paste in `MLOperatorAuthorImpl.cpp`'s `CASE_PROTO`; (#3) widen `Dispatch<uint32_t TSize>` → `size_t` in `DmlDFT.h`/`DmlGridSample.h`. | ✅ `index` |
| `onnxruntime/004-tunable-severity-macro-collision.patch` | microsoft/onnxruntime **`ONNXRUNTIME_VERSION`** | `tunable.h`: `#undef ERROR` / `#undef VERBOSE` after the includes, so `wingdi.h`'s `ERROR` no longer expands inside `LOGS_DEFAULT` (CUDA EP). | ✅ `index` |
| `onnxruntime/005-xqa-host-stub-sccache.patch` | microsoft/onnxruntime **`ONNXRUNTIME_VERSION`** | `xqa_impl_gen.cuh`: emit the XQA host stub unconditionally, because sccache's nvcc decomposition can drop the `HAS_SM80_OR_LATER` define in the host pass. Correct only for an sm80+ `CUDA_ARCHITECTURES`. | ✅ `index` |
| `onnxruntime/008-cuda-plugin-clangcl-force-include.patch` | microsoft/onnxruntime **`ONNXRUNTIME_VERSION`** | `onnxruntime_providers_cuda_plugin.cmake`: the four force-include tests use `CXX_COMPILER_FRONTEND_VARIANT:MSVC` instead of `CXX_COMPILER_ID:MSVC`, so clang-cl gets `/FI` rather than GCC's `-include`. | ✅ `index` |
| `onnxruntime/006-dml-matmul-1d-rhs.patch` | microsoft/onnxruntime **`ONNXRUNTIME_VERSION`** | `DmlOperatorMatMul.cpp`: give a 1-D right-hand input its padded physical shape. Upstream broadcasts from the unpadded `[n]`, which sets the `n` axis stride to 0, so every row reads `B[0]` and the result is wrong with no error (CON220). Fatal when it stops applying. | ✅ `index` |
| `onnxruntime/007-pybind-free-threaded-define.patch` | microsoft/onnxruntime **`ONNXRUNTIME_VERSION`** | `onnxruntime_python.cmake`: define `Py_GIL_DISABLED=1` on the pybind target where upstream only prints that it enables free-threading. The arm64 twin failed `Assert-NinjaFreeThreadedDefine` without it; the target-scoped define recompiles no other object. Fatal when it stops applying. | ✅ `index` |
| `opencv/001-cmake-clang-cl-compat.patch` | opencv/opencv **`OPENCV_VERSION`** | root `CMakeLists.txt` (CMP0146/CMP0148 OLD→NEW) + `cmake/FindONNX.cmake` + `cmake/OpenCVDetectCUDA{Language,Utils}.cmake` for clang-cl/CUDA compat. | ✅ `index` |
| `opencv_contrib/002-arm64-cudafilters-popcount.patch` | opencv/opencv_contrib **`OPENCV_VERSION`** | `wavelet_matrix_2d.cuh`: a software popcount under `_M_ARM64`, where the x86 `_mm_popcnt_u64` does not exist (#176). | ✅ `index` |
| `opencv_contrib/003-gapi-fluid-clangcl-setr-epi64x.patch` | opencv/opencv_contrib **`OPENCV_VERSION`** | `gfluidcore_simd_sse41.hpp`: the five `_mm_setr_epi64x` branches only for real MSVC (`!defined(__clang__)`). clang-cl defines `_MSC_VER` but has no such intrinsic, and it takes the portable `_mm_setr_epi64` branch instead. It first broke the default `:winamd64` build (`CPU_BASELINE=AVX2`) on 2026-09-30. | ✅ `index` |
| `llvm/001-aarch64-ehlabel-size.patch`, `llvm/002-aarch64-seh-pseudo-size.patch` | llvm/llvm-project **`llvmorg-<LLVM_WINDOWS_VERSION>`** | `AArch64InstrInfo.cpp`: the instruction-size fixes of the patched toolchain (llvm#219275, llvm#219276). Applied by `Build-LlvmFromSource.ps1`. | ✅ `index` |
| `litert/002-setup-strenum-marker.patch` | google-ai-edge/LiteRT **`LITERT_VERSION`** | `setup_with_binary.py`: `backports.strenum` only below Python 3.11, where it is imported; its 1.3.1 refuses 3.15. | ✅ `index` |
| `litert/003-rules-ml-toolchain-base-urls.patch` | google-ai-edge/LiteRT **`LITERT_VERSION`** | `litert_workspace.bzl` gives `rules_ml_toolchain` a patch, which this one adds under `third_party/py/`: its `HERMETIC_PYTHON_URL` branch passes `base_url = ""`, which rules_python 2.2.0 refuses (it takes `base_urls`). Needed since v2.3.0 moved to that rules_python. | ✅ `index` |
| `litert/004-platforms-windows-clang-cl.patch` | google-ai-edge/LiteRT **`LITERT_VERSION`** | `platforms/BUILD`: an `x64_windows-clang-cl` platform with the `@bazel_tools//tools/cpp:clang-cl` constraint, since v2.5.0's `@org_tensorflow` is a shim that no longer carries TensorFlow's. Applied by `Build-LitertWheelBazel.ps1`. | ✅ `index` |
| `hailo/001` … `hailo/004` | hailo-ai/hailort **`v<HAILORT_VERSION>`** | The HailoRT clang-cl and ARM64 fixes: the `_MSC_VER` guard on x86 rounding intrinsics, `template<>` on two `nullptr_t` specialisations, the missing `LockedFile` destructor, and `_ARM64_` for an ARM64 target. Applied by `Build-HailortFromSource.ps1`, each with an inline fallback. | ✅ `index` |
| `ffmpeg/001-allow-msys-builds.patch` | FFmpeg/FFmpeg **`FFMPEG_VERSION`** | `configure`: turn the `msys*` "native builds discouraged" `die` into an informational echo. | ✅ `index` |
| `gstreamer/003-onnxinference-wide-model-path.patch` | gstreamer/gstreamer **`GSTREAMER_VERSION`** | `gstonnxinference.c`: convert the model path to UTF-16 on Windows. Upstream passes a `gchar *` where `ORTCHAR_T` is `wchar_t`, so every session fails with a garbled path; the build's `-Wno-incompatible-pointer-types` hides the warning. Fatal when it stops applying. | ✅ `index` |
| `gstreamer/002-libvpx-clangcl-simd-flags.patch` | gstreamer/meson-ports/libvpx **`LIBVPX_MESON_COMMIT`** | root `meson.build`: use the per-file `-mssse3`-style flags under clang-cl, whose MSVC argument syntax otherwise selects the empty MSVC table and fails with `requires target feature`. Applied by meson through the wrap's `diff_files`. | ✅ `index` |
| `gstreamer/001-ges-commit-rename.patch` | gstreamer/gstreamer **`GSTREAMER_VERSION`** | `ges-validate.c`: `#define _commit ges__commit` before clang-cl's `-FIio.h` force-include exposes a colliding CRT `_commit`. | ✅ `index` |
| `gst-plugins-rs/001-vp8depay-keyframe-first.patch` | gstreamer/gst-plugins-rs **`GSTREAMER_VERSION`** (tag `gstreamer-<ver>`) | `net/rtp/src/vp8/depay/imp.rs` + `tests.rs`: `rtpvp8depay2` waits for the first keyframe and requests one upstream; a `seen_keyframe` flag survives `reset()`. Without it a late-joining `webrtcsrc` consumer decodes nothing (CON241). A new frame start while a frame is still pending drops the incomplete frame instead of panicking on the upstream `assert!` (`test_vp8_new_frame_start_drops_incomplete_frame`). `request-keyframe` keeps its upstream default (the loss stall is still open, CON241). Applied by `Build-GstreamerFromSource.ps1` before cargo; proved by `Test-GstRsPatchUnit.ps1`. Fatal when it stops applying. | ✅ `index` |
| `gst-plugins-rs/002-basedepay-return-push-error.patch` | gstreamer/gst-plugins-rs **`GSTREAMER_VERSION`** (tag `gstreamer-<ver>`) | `net/rtp/src/basedepay/imp.rs` + `vp8/tests.rs`: `RtpBaseDepay2` returns a failed downstream push instead of logging it and returning `Ok`. Without it `rtpjitterbuffer` never sees the EOS of a consumer that ends on `identity eos-after`, and the VP8 smoke loopback never ends. Every Rust `*depay2` element now passes EOS, FLUSHING and NOT_LINKED upstream, as the C depayloaders do. Applies alone and after 001. Applied by `Build-GstreamerFromSource.ps1` before cargo; proved by `Test-GstRsPatchUnit.ps1` (`test_vp8_depay_returns_downstream_eos`). Fatal when it stops applying. | ✅ `index` |
| `gst-plugins-rs/003-signaller-queue-before-stop.patch` | gstreamer/gst-plugins-rs **`GSTREAMER_VERSION`** (tag `gstreamer-<ver>`) | `net/webrtc/src/signaller/imp.rs`: `send()` queues each message on the websocket channel before it returns, instead of from a spawned task, and both end-session messages go through it. Without it `webrtcsrc`'s teardown calls `stop()`, which closes the channel before the deferred send runs, and the consumer exits 1 with `Signalling error: Error: send failed because receiver is gone` (CON68). Applies alone and after 001 and 002. The build applies every `*.patch` of this folder in name order (`Invoke-GstRustPatchFolder`), so a new fix needs its file and its row here. Proved by `Test-GstRsPatchUnit.ps1` (`test_end_session_right_before_stop`). Fatal when it stops applying. | ✅ `index` |
| `pytorch/001-torchvision-host-sccache.patch` | pytorch/pytorch **`PYTORCH_VERSION`** | `torch/utils/cpp_extension.py`: opt torchvision's Windows HIP build into its host C++ compiler launcher. The patched source belongs to PyTorch; `TORCHVISION_VERSION` does not select it. | no `index` |

`cpython/001-short-clang-compiler-id.patch` was dropped with CPython 3.14.8, whose `PC/pyconfig.h`
names clang by `major.minor.patch` itself (`_Py_CLANG_COMPILER`); `Build-ToolchainAll.ps1` still refuses
a `sys.version` without `AMD64`.

`ffmpeg/makedef` is **not** a patch — it is a replacement `makedef` script staged over FFmpeg's (a
whole-file swap, not a diff).

GenAI needs no ORT 1.31 patch since v0.19.0 (`upstreamable-patches.md` entry 23, retired).

OpenCV 5.1.0 absorbed five fixes. Their patches went with the bump.
Upstream builds MLAS on Windows only for MSVC on arm64. So clang-cl never compiles it.
That retired the MLAS force-include and the WIN32 MLAS skip.
The ORT profiling path, the cudev LLP64 traits and the FFmpeg 9 port are upstream too.

## Deliberately kept inline (NOT `.patch` files) — and why

These are documented here so a reviewer knows the omission is intentional, not an oversight:

| Fix | Where | Why not a `.patch` |
|-----|-------|--------------------|
| `onnxruntime.rc` non-ASCII strip | `Build-OnnxFromSource.ps1` | Binary byte-filter (`byte -le 127`) — **not a textual diff**. |
| CUTLASS `_udiv128` | `Build-OnnxFromSource.ps1` | Targets onnxruntime's `cutlass-src` **ExternalProject SHA** — a fixed diff would rot. |
| GenAI `RESTORE_PACKAGES` drop | `Build-OnnxGenaiFromSource.ps1` | Small guarded regex on genai's `CMakeLists.txt`; kept as drift-tolerant `Invoke-InlineRegexPatch`. |
| MSVC STL `yvals_core.h` `_EMIT_STL_ERROR` no-op | `Build-OnnxGenaiFromSource.ps1` | Patches an **installed MSVC toolset header**, not an upstream repo — version-specific, floats with the toolchain. Wrapping the one `_EMIT_STL_ERROR` define in `#ifdef __clang__` no-ops **every** STL error code (STL1009/1010/1011) under clang-cl, so no per-header (e.g. `<experimental/coroutine>`) patch is needed. Guarded by a loud drift-assertion that fails fast if a future toolset changes the macro's format. |
| ~30 LiteRT-LM CMake/source edits | `Build-LitertLmFromSource.ps1` | Target **ExternalProject-fetched trees** (protobuf / sentencepiece / tflite / re2 / tokenizers) and LiteRT-LM's own `*_patcher.cmake` hooks; the tags float and the anchors move between releases. Applied via `Edit-SourceFile` / `Invoke-InlineRegexPatch` / `Add-FileBlockOnce`, each guarded + warn-on-miss. |

To regenerate a `.patch` against its pinned tag: shallow-clone the upstream at the version above
with `core.autocrlf=false`, apply the edit, and write the patch with `git diff`. Do not hand-edit
the result. A placeholder `index 0000000..0000000` line makes GNU patch treat the target as a new
file ("which already exists!"), and a hunk with less trailing than leading context is anchored at
end of file. `git apply` forgives both, which is how the four HailoRT patches stayed dead until
2026-10-08. Tarball sources are not git repos, so `Invoke-SourcePatch` applies their patches with
GNU patch (Git for Windows' `usr\bin\patch.exe` in the image).

## Verifying the patches still apply (before a version bump)

`windows/scripts/tests/Test-PatchesApplyClean.ps1` automates the whole-catalogue check: for every
`.patch` above it parses the `+++ b/<path>` headers, blobless-sparse-clones the pinned upstream, and
runs the exact `git apply --check -p1 --ignore-whitespace` the build uses on a git source, then GNU
patch's `--dry-run` it uses on a tarball — no container rebuild. It takes Git for Windows' GNU patch,
not the first `patch.exe` on `PATH`: Strawberry Perl's patch 2.5.9, first on the dev host's
`PATH`, asserts on every patch (`Assertation failed!`). Run
it after bumping a version in `versions.env`; any `FAIL` means that patch must be regenerated against
the new tree.

```pwsh
pwsh -File windows/scripts/tests/Test-PatchesApplyClean.ps1
# override a pin without editing the script:
pwsh -File windows/scripts/tests/Test-PatchesApplyClean.ps1 -Versions @{ ONNXRUNTIME = 'v1.28.0' }
```

The script reads the pinned refs from `versions.env`; its defaults are only the fallback
when that file is absent. A new patch directory needs a `Get-PatchRepoMap` entry and its
source pin in `Get-PatchRefs`, or the check reports FAIL for it. Local accounting fixtures
check every current static patch's mapping, source-pin selection and explicit override
precedence before any clone; they do not prove upstream application. CI runs the real check as the `patch-drift` job of
`.github/workflows/windows-x64.yml`. It runs in the hub's nightly run of `develop`.

ONNX first tries the Microsoft release. Only after a failed clone does it fetch the pinned
commit from our mirror (`ONNXRUNTIME_MIRROR_REPO`), then from the ROCm fork.
Every transport requires the configured commit
and `VERSION_NUMBER` before a clone enters the cache; a successful but wrong primary identity
fails immediately. Sparse checkout, Git apply and GNU patch dry runs remain mandatory.
If a clone still cannot be obtained, a confirmed HTTP 404 is reported as `NOT CHECKED` to
distinguish unavailability from a reachable clone failure. Both statuses leave this required
gate red: the diagnostic is not patch-application evidence. CON280 stays open until our mirror
exists. Local fixtures cover identity, fallback and verdict accounting; the real
upstream check supplies separate network and patch-application evidence.
