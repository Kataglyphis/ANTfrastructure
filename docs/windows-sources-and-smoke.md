# Windows sources, smoke tests and lane notes

Part of [Windows builds](windows-builds.md): the patch policy, the ONNX Runtime sources, the smoke tests and the lane notes.

## Source Patch Policy

**Patch-first.** An upstream modification on the Windows lane is a reviewable `.patch` file under
`windows/scripts/patches/<component>/NNN-<slug>.patch`, applied by the idempotent helper
`Invoke-SourcePatch` (`windows/scripts/modules/WindowsSourceBuild.Patches.psm1`, re-exported by
`WindowsSourceBuild.Common.psm1`). Every `.patch` file:

- Is a standard `git diff` / unified diff (`a/`/`b/` prefix, `-p1` strip).
- Applies idempotently: `Invoke-SourcePatch` runs `git apply --reverse --check` first and skips an
  applied patch, falls back to `patch.exe -p1` for non-git tarball extractions, and throws with the
  patch file's first 40 lines on failure.
- Targets a *pinned* upstream version (e.g. the file header names the git tag in
  `linux/scripts/01-core/versions.env`).

Regex and callback edits share file reads and write/no-change verdicts in
`WindowsSourceBuild.Patches`; their transformations and idempotence rules stay separate.
`Add-SourceRegexGuard` shares ordered regex wrapping for LiteRT-LM preprocessor
guards. Callers retain patterns, conditions, indentation and marker-based idempotence;
the helper returns text and leaves file writes and diagnostics to the patch API.
`Edit-SourceRegexText` owns ordered case-sensitive .NET substitutions, including match
evaluators, while preserving replacement backreferences and exceptions.
Callback edits also accept `-Guard` to skip before transformation when the input
does not match, sharing input selection with their marker handling.
`Edit-SourceFile` and `Invoke-InlineRegexPatch` accept `-Quiet` for callers that
already own change counters and diagnostics. It suppresses informational and
no-change messages; required-input errors, callback exceptions and `AssertGone`
postconditions still throw. `Invoke-InlineRegexPatch -IfPresent` skips only an
absent optional input; present inputs retain required postconditions and failures.
Defaults retain their existing warnings. GStreamer's
zero-match C++ standard warning remains at the caller. C++ keyword conversion,
Ninja cleanup, IREE egg-info edits and LiteRT-LM CMake edits use the same
write/no-change machinery.

`Edit-SourceStaticLibraryReferences` sends LiteRT-LM import maps through the ordered file-patch set. Abseil retains its canonical `absl_` prefix and underscore-only names, protobuf keeps its leading-slash and lowercase/hyphen policy, and the remaining maps retain their broad GNU-name policy; each relative file keeps its own diagnostic. The suite checks these rules against fixture bytes and the builder callsites.

`Assert-SourceFileContent`, also re-exported by `WindowsSourceBuild.Common`, verifies
the written file with a caller predicate and diagnostic. The predicate must return
exactly one Boolean true; empty, textual or multiple results fail. OpenCV's ARM
softfloat check uses it. Fixture coverage exercises source edits and these
postconditions, without building OpenCV or proving compiler behavior.

**Exceptions, kept inline on purpose:**

1. **Generated build files.** FFmpeg's post-configure `ffbuild/*.mak`, `library.mak`, `subdir.mak`,
   `Makefile`, `ffbuild/config.mak` (content varies per `./configure` invocation), and the
   `Update-NinjaFile` calls in `Build-OnnxFromSource.ps1` / `Build-OnnxGenaiFromSource.ps1` that
   strip MSVC-only flags from CMake-generated `build.ninja` (varies per CMake configure). The
   canonical form for both: inline `-replace` on invariant sub-sequences (`-showIncludes`,
   `EXTRALIBS-lib*=`, `/experimental:external`, `/Qspectre`).

2. **Fetched third-party deps whose pinned version floats.** `Edit-CppKeywordAlternatives` walks the
   CUTLASS headers ONNX Runtime's ExternalProject fetches at configure time, plus the
   `_udiv128 → udiv128` substitution on `cutlass/uint128.h` (clang-cl lacks the MSVC-only
   intrinsic). The fetched CUTLASS SHA follows the provider's `cutlass-src` ExternalProject
   pointer, so a static `.patch` against a pinned tag would silently rot. The helper plus the
   targeted inline regex are canonical.

3. **Multi-file conditional substitutions.** LiteRT's `proto/CMakeLists.txt` disable loop
   (`Build-LitertFromSource.ps1`) walks ~17 files under `$tfliteSrc` and skips files whose content
   already lacks `protobuf_generate|protoc`. A static `.patch` against a pinned tag cannot express
   the per-file predicate and would cover only a fraction of the directories.

4. **Installed toolchain headers, not the upstream source tree.** `Build-OnnxGenaiFromSource.ps1`
   patches the installed MSVC STL `yvals_core.h`: it wraps the single `_EMIT_STL_ERROR` define in
   `#ifdef __clang__`, which no-ops *every* STL error code (STL1009/1010/1011, etc.) under clang-cl,
   so no per-header patch (e.g. for `<experimental/coroutine>`) is needed. The MSVC toolset version
   floats (resolved via `Get-MsvcToolsRoot`), so a static `.patch` would fit one toolset only; a
   drift assertion fails the build loudly if a future toolset changes the macro's format.

5. **Binary byte-filter edits.** `onnxruntime.rc` non-ASCII byte stripping (`-le 127`) is a byte
   filter, not expressible as a unified diff.

6. **Single-file regex edits on aggressively-changing generated-as-schema upstream files**: none
   left (checked 2026-09-25). The last one, an inline removal of OpenCV's
   `add_extra_compiler_option(-include cstring)` from `cmake/OpenCVCompilerOptions.cmake`, is gone;
   no build script edits that file. `Build-OpencvFromSource.ps1` passes `/FIcstring` in
   `CMAKE_CXX_FLAGS` on the configure line instead.

7. **Upstream export-gap bridges (LiteRT-LM v0.14.0): FROZEN FALLBACK ONLY.** The primary LiteRT-LM
   build is **Bazel** (`Build-LitertLmBazel.ps1`), the path Google CI-tests, which needs none of
   these bridges; this item covers only the retired CMake fallback `Build-LitertLmFromSource.ps1`.
   - Google ships LiteRT-LM tags whose CMake layer lags the source restructure. v0.14.0's was never
     buildable anywhere: it references the deleted `constrained_decoding` component, pins a LiteRT
     from *before* the `support/` tree its own shim headers `#include " from @litert"`, and
     compiles none of the new `logits_processor`/support subsystems.
   - The fallback bridges this with condition-gated blocks (`[LiteRTLM-winfix export-stubs]`,
     `[LiteRTLM-winfix support-graft]`, the v0.14-orphans + v0.14-deps blocks): stub CMakeLists are
     *generated*, the `support/` tree is *sparse-cloned from LiteRT at the version this container
     already ships* (`LITERT_VERSION`), and orphaned sources are injected into the engine lib.
   - A static `.patch` cannot express "graft a tree from another repo at a configurable tag" or
     "only when the referenced dir is missing". Every block is gated on the breakage itself, so a
     tag with a fixed export builds upstream's files untouched and the bridge self-retires.
   - The Gemma constraint provider is upstream's prebuilt-only DLL component: its import lib is
     linked on the exe, and the DLL is staged beside `litert_lm_main.exe` with `z.dll` +
     `kissfft-float.dll` (found via `llvm-objdump -p` after the exe died 0xC0000135 without them).

8. **OpenCV CMake hooks, not patches.** `windows/scripts/patches/opencv/cmake-hooks/` holds files
   OpenCV itself includes through `OPENCV_CMAKE_HOOKS_DIR`, one `<HOOK_NAME>.cmake` per hook. OpenCV
   registers every `*.cmake` there under its basename, so nothing else may live in that directory
   (a test enforces it). A hook only adds to a target (today `opencv_gapi`'s `/DELAYLOAD`s for the
   G-API DirectML EP) and edits no upstream text, so it needs no drift assert;
   `Get-OpencvOrtConfigureFinding` reads `build.ninja` to prove it took effect
   ([§ OpenCV 5.x](windows-build-matrix.md#opencv-5x)).

Every inline substitution in a build script carries a
`# Inline patch (kept inline, NOT a .patch file):` block comment with its canonical-form rationale.
The `.patch` inventory:

| Component | Patch | Upstream target | Purpose |
|---|---|---|---|
| FFmpeg | `001-allow-msys-builds.patch` | `configure` | Replace `die` with `echo` for MSYS2 build env |
| GStreamer | `001-ges-commit-rename.patch` | `subprojects/gst-editing-services/ges/ges-validate.c` | `#define _commit ges__commit` to dodge `-FIio.h` macro collision |
| ONNX Runtime | `001-softmax-clangcl-keywords.patch` | `core/providers/cuda/math/softmax.cc` | Change the one real ISO-646 `or` → `\|\|` on the dispatch `if` (clang-cl in MS-compat mode treats `or` as an identifier); comments left as upstream |
| ONNX Runtime | `008-cuda-plugin-clangcl-force-include.patch` | `cmake/onnxruntime_providers_cuda_plugin.cmake` | Key the CUDA plugin's force-includes on the MSVC frontend variant, so clang-cl gets `/FI` ([windows-cross-builds.md](windows-cross-builds.md#the-cuda-and-tensorrt-plugin-eps)) |
| ONNX Runtime | `003-dml-clangcl-compat.patch` | DirectML EP (5 files under `core/providers/dml/`) | [details](#003-dml-clangcl-compatpatch) |
| ONNX Runtime | `004-tunable-severity-macro-collision.patch` | `core/framework/tunable.h` | [details](#004-tunable-severity-macro-collisionpatch) |
| ONNX Runtime | `005-xqa-host-stub-sccache.patch` | `contrib_ops/cuda/bert/xqa/xqa_impl_gen.cuh` | [details](#005-xqa-host-stub-sccachepatch) |
| ONNX Runtime | ~~`006-cuda-llm-bare-nvcc.patch`~~ RETIRED 2026-08-18 | `cmake/onnxruntime_providers_cuda.cmake` | [details](#006-cuda-llm-bare-nvccpatch-retired-2026-08-18) |
| OpenCV | `001-cmake-clang-cl-compat.patch` | `CMakeLists.txt` + `cmake/FindONNX.cmake` + `cmake/OpenCVDetectCUDA{Language,Utils}.cmake` | [details](#001-cmake-clang-cl-compatpatch) |
| OpenCV | `cmake-hooks/POST_CREATE_MODULE_LIBRARY_opencv_gapi.cmake` (a hook, not a patch) | `opencv_gapi` link options | Delay-load dxcore/d3d12/dxgi/DirectML for the now-compiled G-API DirectML EP (§ Source Patch Policy, item 8) |
| OpenCV (contrib) | `002-arm64-cudafilters-popcount.patch` | `modules/cudafilters/src/cuda/wavelet_matrix_2d.cuh` | Software popcount under `_M_ARM64`: `_mm_popcnt_u64` is x86-only and nvcc's device front-end rejects `__builtin_popcountll` (#176, 2026-09-20) |
| LLVM | `001-aarch64-ehlabel-size.patch`, `002-aarch64-seh-pseudo-size.patch` | `llvm/lib/Target/AArch64/AArch64InstrInfo.cpp` | The AArch64 instruction-size fixes of the patched toolchain (llvm#219275, llvm#219276), applied by `Build-LlvmFromSource.ps1` |
| HailoRT | `001-quantization-msvc-guard.patch` | `hailort/libhailort/include/hailo/quantization.hpp` | The x86 rounding intrinsics only under MSVC on x86/x64, never under clang-cl or on ARM64 |
| HailoRT | `002-ioctl-nullptr-template-specialization.patch` | `hailort/libhailort/src/vdma/driver/os/windows/driver_os_specific.cpp` | The missing `template<>` on the two `nullptr_t` specialisations |
| HailoRT | `003-windows-lockedfile-dtor.patch` | `hailort/common/os/windows/filesystem.cpp` | Define `LockedFile::~LockedFile`, which the Windows stub declares and never defines (undefined symbol at link) |
| HailoRT | `004-cmake-target-arch-macro.patch` | `hailort/CMakeLists.txt` | `_ARM64_=1` on an ARM64 target instead of the pointer-size `_AMD64_=1` |

### Per-patch notes

Why each longer patch still exists. Retire a patch whose reason has expired; never carry it.

#### `003-dml-clangcl-compat.patch`

clang-cl + `USE_DML=ON`: out-of-line `AbstractOperatorDesc` members past `OperatorField`
(incomplete-type), drop the `.##Z` token-paste, widen `Dispatch<uint32_t>` → `size_t`.

#### `004-tunable-severity-macro-collision.patch`

ORT 1.28.0 + CUDA 13.3: `wingdi.h`'s `#define ERROR 0` (reached despite `-DNOGDI` when a header
includes wingdi directly, as `triton_kernel.h`'s chain does) pre-expands through the `LOGS_DEFAULT`
forwarding macro into the nonexistent `Severity::k0` (nvcc: `enum ... has no member "k0"` at the
`LOGS_DEFAULT(ERROR)` line, first TU `triton_kernel.cu`). Fix: guarded `#undef ERROR` +
`#undef VERBOSE` after the includes. Diagnosis trap: the error line points at whatever
`LOGS_DEFAULT(...)` use sits there; read the LINE, not the macro argument you expect.

#### `005-xqa-host-stub-sccache.patch`

ORT 1.28.0 XQA (paged-attention) kernels: the host-pass include guard keys on the cmake define
`HAS_SM80_OR_LATER`, and sccache's nvcc decomposition (`CMAKE_CUDA_COMPILER_LAUNCHER`) can drop
target `-D` defines in the host sub-step → `x_?.cudafe1.stub.c` `C2039/C2065` (`smemSize`/
`kernelType`/`cacheVTileSeqLen` missing from `H*::grp*_*`; the synthetic `x_?.cu` TU name is the
sccache fingerprint). We pin sm80+ archs, so the patch makes the host stub unconditional. NOT
upstreamable as-is (pre-sm80-only builds would regress).

#### ~~`006-cuda-llm-bare-nvcc.patch`~~ RETIRED 2026-08-18

sccache's nvcc decomposition crashed its server deterministically on the fused_moe_gemm generated
launchers (two chain runs died at ~4910 s, `os error 10054` on every client). The launchers all
live in the `onnxruntime_providers_cuda_llm` OBJECT library, so the patch cleared that ONE target's
`CUDA_COMPILER_LAUNCHER` property: bare nvcc there. History: CUDA went opt-in-bare on 2026-08-10,
then back to launcher-ON by DEFAULT on 2026-08-18 once mozilla/sccache#2811 fixed the dryrun
quote-collapse, so the launcher is on for every normal build; opt out with
`-BuildArg SCCACHE_CUDA_LAUNCHER=`. Hit rates per run: the `sccache-stats|` stderr block after the
ONNX build.

#### `001-cmake-clang-cl-compat.patch`

CMP0146/CMP0148 OLD→NEW + clang-cl/CUDA detection compat, regenerated against each `OPENCV_VERSION`
(5.1.0 brought the `CMP0218` block back into the first hunk's context). The patch applies with NO
fallback, so drift throws an hour into media-core: run `Test-PatchesApplyClean.ps1` after every pin bump.

OpenCV 5.1.0 retired four former neighbours here. Upstream builds bundled MLAS on Windows only for
MSVC on arm64 (opencv#29343, opencv#30332), so clang-cl never compiles it and `002-mlas-clangcl-force-include`,
`003-mlas-windows-skip`, the inline `<cstring>` prepend loop and the `mlasi.h` NEON-alias guard went;
`004-dnn-ort-profiling-wchar` is upstream as `toOrtPath()` (opencv#29309), and the contrib cudev
LLP64 traits as opencv_contrib#4144. A Windows arm64 MSVC build would compile MLAS again; the lane uses clang-cl.

`ffmpeg/makedef` is not a patch: it is a whole-file replacement script staged over FFmpeg's
`makedef` (a byte swap, not a diff), so the table omits it.

**After bumping any upstream version**, audit the `.patch` files before letting the orchestrator
loose: `windows/scripts/tests/Test-PatchesApplyClean.ps1` clones each pinned upstream and runs the
exact `git apply --check` the build uses (`windows/scripts/patches/README.md`). A patch that no
longer applies: regenerate it with `git diff` against the new tag and update the inventory above.

The Windows container build uses [Stevedore](https://github.com/slonopotamus/stevedore) (a Docker
distribution for Windows Containers) and is split into staged images:

- `windows/Dockerfile.base` builds the cached toolchain base image (CMake, VS Build Tools 18,
  LLVM/Clang, Rust, Flutter, WiX 7; every version from `versions.env`).
- The **sdk slot**. GPU lane: `windows/Dockerfile.nvidia` layers CUDA + cuDNN + TensorRT
  (`CUDA_VERSION`, `CUDNN_VERSION`, `TENSORRT_VERSION`) on the base, tagged `windows-sdk`;
  `-Variant rocm`: `windows/Dockerfile.rocm` takes the slot (§ ROCm layer). CPU lane: the base is
  re-exported as `windows-sdk` through a one-line `FROM` stage (containerd has no unprivileged
  `tag`; the former no-op `Dockerfile.sdk` shim was removed), and downstream stages build CPU-only
  (CUDA auto-detection falls back to `CPU-only build`). `windows/Build-Buildkit.ps1` selects with
  `-Gpu` / `-Variant`.
- The toolchain stage builds CPython `PYTHON_VERSION` (versions.env, 3.15.2) from source via
  `windows/Dockerfile.toolchain-builder` + `Build-ToolchainAll.ps1`, twice from one checkout: the
  GIL build and its free-threaded twin (§ [The free-threaded CPython](windows-build-matrix.md#the-free-threaded-cpython)).
  Then it builds the patched clang/LLVM on top by default (`patched-llvm` target,
  `BUILD_PATCHED_LLVM=1`; `-StockLlvm` opts out). The former standalone `Dockerfile.toolchain` was
  removed as dead code: it duplicated the builder without the nuget pre-seed fix.
- The **media stage fans out into three branch images** (`windows/Build-Buildkit.ps1`), built
  **sequentially** by default: media-core first, alone with the whole RAM budget for maximum ONNX
  parallelism; `-ConcurrentAux` builds litert and tvm side by side after it. All three branches
  share ONE multi-stage builder, `windows/Dockerfile.media-builder`, selected per stage via
  `--target`; then the stage fans in:
  - **media-core**: one `media-core-built-*` target and tag per library, in this order, each
    running `Build-MediaCoreAll.ps1` for its one library (HailoRT's script is called directly).
    ONNX Runtime (source build, pin `ONNXRUNTIME_VERSION`; CUDA EP when the NVIDIA layer was used,
    DirectML EP always via the clang-cl patch, the WebGPU EP on the rocm spike) → FFmpeg (pinned
    release tag `FFMPEG_VERSION`; MSVC toolchain via MSYS2 bash) → OpenCV 5.x (CMake+Ninja+clang-cl,
    CUDA auto-detected; after FFmpeg so its videoio links ours, #94) → HailoRT
    (`Build-HailortFromSource.ps1`, pin `HAILORT_VERSION`) → ONNX GenAI. All three consumers of ONNX
    Runtime take the chain's (§ FFmpeg, § OpenCV 5.x, § ONNX GenAI).
  - **media-litert** (`--target media-litert-built` + `Build-LitertAll.ps1`): LiteRT (pin
    `LITERT_VERSION`; CMake+Ninja; also the TFLite C-API lib `tensorflowlite_c`) → LiteRT-LM (pin
    `LITERT_LM_VERSION`; independent of ONNX; **Bazel** via `Build-LitertLmBazel.ps1` →
    `litert_lm_main.exe`; the CMake export-bridge path `Build-LitertLmFromSource.ps1` is a frozen
    fallback, § Source Patch Policy #7).
  - **media-tvm** (`--target media-tvm-built` + `Build-MediaTvmAll.ps1`): TVM → IREE (both
    LLVM-heavy ML compilers; each installs its Python wheels into the source-built CPython; IREE
    native tools land at `C:\runtime\iree`, `IREE_ROOT`/`IREE_BIN`).
  - **merge** (`Dockerfile.media-merge-builder`): `COPY --from` fan-in of the three branch trees
    into one `C:\runtime` + canonical env layout. The host CPython's site-packages of media-core and
    media-tvm merge in one `RUN` instead (`Merge-SitePackageTree`), because a `COPY` over a file a
    lower layer holds stores its name lowercased
    ([invariant](windows-build-invariants.md#a-layer-that-replaces-a-lower-layers-file-stores-its-name-lowercased)).
    A `cuda-runtime-stage` (`Copy-CudaRuntime.ps1`) FLATTENS the CUDA/cuDNN runtime DLLs into
    `C:\runtime\cuda-runtime\bin` on PATH, with `provenance.json` and the original licenses beside
    `bin` ([contract](consumer-image-contract.md#native-dll-provenance)); without it the CUDA-linked libs (notably OpenCV, which
    hard-links `cudnn64_9.dll`) fail to load in this non-nvidia-based image. Then GStreamer (pin
    `GSTREAMER_VERSION`) builds via `Build-GstreamerFromSource.ps1` (Meson + clang-cl; auto-detects
    CUDA, OpenCV, ONNX and FFmpeg from the merged tree).
- `windows/Dockerfile.torch` assembles the OrchestrANT app env on the media image
  (`media → torch → final`; tag `bk-windows-torch`), and `windows/Dockerfile` produces the final
  developer image FROM that torch image (VsDevCmd entrypoint). On `-Variant rocm` the `migraphx` and
  `llama` stages sit between media and torch ([`windows-rocm.md`](windows-rocm.md)).

## The Windows lane as AGENTS.md carried it

All stages use Ninja + clang-cl + lld-link on containerd + BuildKit + nerdctl, each tool where its
pipe ACL allows. Build non-admin with `windows\Build-Buildkit.ps1`, inspect `bk-*` images from an
admin shell. A fresh machine follows [`windows-host-setup.md`](windows-host-setup.md), not a
reconstructed sequence.

Moved out of `AGENTS.md` on 2026-09-15 (owner decision D10). The RULES stayed there; this is the
reference behind them.

All stages use **Ninja + clang-cl + lld-link**. The container toolchain is
**containerd + BuildKit + nerdctl**, each tool where its pipe ACL allows:

| Task | Tool | Shell |
|---|---|---|
| Build the chain | `windows\Build-Buildkit.ps1` → `buildctl` | non-admin |
| Inspect / run the `bk-*` images | `nerdctl --namespace buildkit` | **admin** |
| Publish / inspect images | Stevedore's `docker.exe` | non-admin |

```pwsh
.\windows\Build-Buildkit.ps1               # build :winamd64, CPU + DirectML (non-admin)
.\windows\Build-Buildkit.ps1 -Gpu          # build :winamd64-nvidia, bk-*-nvidia stage tags
```

**The lane mechanics live in [`docs/windows-build-lanes.md`](windows-build-lanes.md)**: isolation
policy and the probe-log trap, the sccache, RDNA4 and step-log preflight gates, the
BuildKit/containerd lane, the nerdctl lane, the classic lane's run+commit path (historical),
mid-chain failure recovery, and the RDNA4 A/B history. Four things an agent gets wrong without it:

- **Several variants in one run: `windows\Invoke-BkVariantChain.ps1`** (see [below](windows-build-matrix.md#several-variants-in-one-run)).
- **There is ONE Windows driver, `Build-Buildkit.ps1`.** The classic lane was retired 2026-08-26
  and `build.ps1` DELETED 2026-08-31, for two independent structural defects, both verified;
  reviving it is a redesign, not a target-pin change. A `.\windows\build.ps1` recipe from an older
  page or from shell history has nothing left to run. Reasons and the cut list:
  [windows-build-lanes.md](windows-build-lanes.md) § The classic lane was retired, which owns the
  topic; do not restate them.
- **`nerdctl` needs an ADMIN shell**: containerd's pipe is Administrator-only upstream, with no
  `--group` equivalent. No pipe-ACL hacks; do not re-litigate it.
- **Every Stevedore/containerd update reverts the patched runhcs shim.** Put
  `windows/scripts/host/Publish-ShimPatch.ps1 -ReportOnly` in your post-update routine.
  - Since 2026-09-01 the deployed shim is the **`upstream-env` variant built from the owner's
    fork** (`Kataglyphis/hcsshim@feature/configurable-teardown-timeout`). It is patched in effect
    only while the **containerd** service `Environment` carries
    `CONTAINERD_SHIM_RUNHCS_V1_TEARDOWN_TIMEOUT=5m`, a **Go duration string**; a bare number
    silently means stock 30 s.
  - So an update reverts TWO things: the binary AND (via reinstall) possibly that env value. Check
    both, restore both with `Publish-ShimPatch.ps1 -ShimPath <fork build> -ServiceEnvironment
    CONTAINERD_SHIM_RUNHCS_V1_TEARDOWN_TIMEOUT=5m`. A changed env value needs a containerd restart
    (the shim inherits containerd's environment at spawn).
  - **It can also wipe the buildkitd service `Environment`** (the `BUILDKIT_STEP_LOG_MAX_SIZE=-1` /
    `BUILDKIT_STEP_LOG_MAX_SPEED=-1` keys that prevent the 2 MiB step-log clip). Check with
    `(Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Services\buildkitd' -Name Environment).Environment`
    after any update; if empty, re-apply via `Install-NewHost.ps1` or the registry
    `Set-ItemProperty`. The build driver refuses to start without them.
- **A Stevedore REINSTALL wipes more than the shim**: the buildkitd service `Environment`, the dufs
  task and its serve directory go with it ([`docs/windows-host-setup.md`](windows-host-setup.md)
  § Phase R).

Fresh machine: § Prerequisites. Full build sequence: § Build Commands.


## The build notes AGENTS.md carried

Moved out of `AGENTS.md` on 2026-09-15 (owner decision D10); the media-core order and the
per-script pointer were corrected on 2026-09-25. The RULES stayed there; this is the reference
behind them.

The Windows lane source-builds the media stack with Ninja + clang-cl + lld-link; the exceptions
(CPython with the VS ClangCL toolset, FFmpeg, GStreamer, LiteRT-**LM**) are the Generator column of
§ Component Build Matrix.

- **The amd64 chain** is the staged-image list above. FFmpeg before OpenCV is load-bearing (#94):
  OpenCV's video backend links what FFmpeg installed. The authority is the `media-core-built-*`
  stage chain in `Dockerfile.media-builder`, which `Build-Buildkit.ps1` solves in that order, not
  this page.
- **arm64** (`-TargetArch arm64`): all three media branches build since 2026-08-24 (TVM/IREE
  runtime-only). What a branch cannot build for the target is decided INSIDE the branch and shipped
  as an empty, marker-carrying tree; the driver-level `$crossBlockedBranches` refusal list was
  removed on 2026-08-25. What each branch skips or names ABSENT inside the bundle (LiteRT-LM, the
  TVM/IREE compilers, the python packages that need the compilers) is owned by the status banner of
  `docs/windows-cross-builds.md`; do not restate it here, it moves.
- **Assemblers are the one place the "clang-cl everywhere" rule does not hold on amd64.**
  NASM-syntax kernels (FFmpeg since #119, libjpeg-turbo in OpenCV, openh264 in GStreamer) go
  through the pinned `nasm`; LLVM has no NASM-syntax assembler. MASM-syntax sources split by what
  LLVM's `llvm-ml` can actually parse (#123, 2026-08-25/26):
  - IREE's single trampoline `x86_64_msvc.asm` goes through `llvm-ml -m64`. `-m64` is
    load-bearing: llvm-ml assembles i386 by default and then rejects the `.seh_*` directives
    (proven on the cross lane's host tools).
  - **MLAS's x64 kernels stay on MSVC's `ml64.exe` by design**, measured on amd64 run 6: every MLAS
    `.asm` opens with `.xlist` (LLVM 22's MasmParser has no listing directives),
    `INCLUDE mlasi.inc` is not found (llvm-ml searches `-I` dirs only, ml64 also the includer's
    directory), and behind it sits the Windows SDK's MASM macro layer. The ORT configure log
    asserts ml64, so a drift stops at configure.
  - On arm64 every assembly path is clang's integrated assembler.
- **Versions.** All pins come from `linux/scripts/01-core/versions.env`; never restate versions
  here (the duplicated tables this section used to carry drifted, e.g. the GenAI/LiteRT-LM labels).
- **Per-library reference** (generator/compiler per component, EP/delegate flags, patch stacks, RAM
  budgets, fallback paths): § Component Build Matrix.
- **Per-script reference** (build/setup/verify and HOST-maintenance scripts, with flags, gotchas
  and refusal conditions; the ones without an entry yet are listed there):
  § Windows Script Reference.
- Build sequence and commands: § Build Commands; container validation: § Smoke Testing.

Update those tables in `docs/windows-builds.md`; this section stays a pointer. The Windows Build
Invariants are agent-behavioral rules, not reference data, so they are not here
([`windows-build-invariants.md`](windows-build-invariants.md)).

## Smoke Testing

**Automatic since 2026-08-14 (backlog #44): the last step of every amd64 BK chain.**
`Build-Buildkit.ps1` solves `windows/Dockerfile.smoke-gate` against the freshly built `winamd64`
image after `final`, and a failure fails the chain. Before that, neither driver invoked the smoke
test at all: a multi-hour build ended with "Done" and zero evidence the image worked, in a repo whose
defect history is dominated by "builds fine, fails to LOAD".

**On `-TargetArch arm64` the gate RUNS since 2026-08-24.** The 2026-08-23 blanket "inapplicable"
verdict was over-broad: roughly half the suite never touches the payload.

- The host-toolchain and static sections (1-6, 14-16, 19 arch-filtered, 23 and 25; 7 too on the
  cross GPU lane) execute against the arm64 image with their own floor column
  (`MIN_PASSED=76`/`MAX_SKIPPED=20`; measured green at 97/0/15 before sections 19 and 25 grew, so
  re-measure).
- Sections 14/15 compile **for the target** and assert the produced PE machine instead of running.
- The payload sections are skipped as sections with floor 0, a floor that must stay 0, never be
  "fixed" by a skip.
- The amd64 floors are untouched, so no later amd64 change can quietly be measured against a
  lowered number. The aarch64 payload itself remains verified statically, by `Test-TargetArch.ps1`
  in the merge stage.

**HISTORICAL: the CLASSIC driver (`build.ps1`) gated from 2026-08-21 until the lane's retirement**
(2026-08-14 to 2026-08-21 only the BK driver gated, so a classic chain then still ended
unverified). It ran a `docker run` with a DIRECTORY mount of
`windows\scripts`: its dockerd has no BuildKit `RUN --mount`, and Windows containers reject
single-FILE bind mounts outright; `docker run` enters through the ENTRYPOINT naturally (no
bare-`RUN` bypass to compensate for). The gate worked, and it proved the lane could never pass it
(`cv2.CAP_GSTREAMER`, [windows-build-lanes.md](windows-build-lanes.md)
§ The classic lane was retired).

The NVIDIA cuDNN control recursively resolves `cudnn.h`, `cudnn.lib` and
`cudnn64_*.dll` with the shared `Find-FirstTreeFile` helper. Missing main
files, scan errors or `CUDA_ROOT` fail; auxiliary SDK files cannot excuse
a skip. The native lane compiles, links and calls `cudnnGetVersion`, which
needs no GPU. The cross lane links and checks the target PE machine.
`Smoke.Cudnn.Tests.ps1` covers discovery and dispatch with fake compilation;
the actual image smoke must still prove SDK linkage and execution.

Three things about the gate are load-bearing:

- **It runs through `entrypoint.cmd`, not as a bare `RUN`.** A bare RUN bypasses `ENTRYPOINT`,
  which loads VsDevCmd and the LLVM clang_rt ASAN runtime dir. Skipping it made SIX assertions fail
  against a perfectly good image (msbuild, `VCToolsInstallDir`, MSBuild+ClangCL, nvcc, ASAN). If
  that cluster fails, suspect the invocation before the image.
- **It bind-mounts the CURRENT script + modules** instead of the copies baked into the image, so a
  fix to the smoke test is re-verifiable without first rebuilding the whole image (the friction that
  let this script go unrun for a month). It adds no layer, so the gate never alters the artifact it
  verifies.
- **Coverage floors, not just "0 failures".** `-MinPassed` / `-MaxSkipped` (driver:
  `-SmokeMinPassed` / `-SmokeMaxSkipped`, defaults 178 / 3; the GPU lane raises the effective floor
  to 198 unless overridden) make "nothing ran" a distinct failure, **exit 3 = INSUFFICIENT
  COVERAGE**. The verdict used to read only `$summary.Failed`, so a run where every section skipped
  printed "All smoke tests passed!" and exited 0. These defaults describe the **amd64** lane; never
  re-tune them to accommodate arm64, which has its OWN floor column and driver defaults (76/20,
  above). A lowered amd64 floor left lying around is how a gate silently stops gating.
  `-SkipSmokeGate` is for iterating on the chain itself and says loudly that the image is
  unverified; it is not a way to ship one.

To run it by hand against an existing image:

```pwsh
# Run smoke tests inside the built container. On a GPU (nvidia-lane) image,
# ALWAYS pass -ExpectGpu: without it a broken/missing CUDA_ROOT env silently
# SKIPS the whole CUDA section instead of failing it (the gate otherwise
# cannot distinguish a legitimate CPU-only image from a damaged GPU image).
& "C:\Program Files\Stevedore\bin\docker.exe" run --memory 48g -it --rm --isolation process `
  ghcr.io/kataglyphis/kataglyphis_beschleuniger:winamd64 `
  pwsh -File C:\temp\scripts\Test-Container.ps1 -ExpectGpu
```

The smoke test validates 25 categories, including the CUDA Toolkit, ONNX Runtime with CUDA, ONNX
GenAI with CUDA, LiteRT with GPU delegate, LiteRT-LM with CUDA, OpenCV with CUDA, GStreamer with
CUDA, TVM (source-built), IREE (source-built; native MLIR→vmfb compile + local-task execution, a
CUDA-target compile-only assert on the GPU lane, and a python `iree.compiler`→`iree.runtime`
end-to-end), FFmpeg (source-built with DNN/ONNX integration), compiler integration,
environment-pointer integrity, and Python bindings.

**Baselines.** Record the new figure here from each green run; a HIGHER count is growth, not a
regression.

- **Current (2026-09-22, `bk-20260922-034440`, the GPU lane with Hailo, zip-less): 236 passed /
  0 failed / 0 skipped.** The TensorRT asserts are conditional on the staged state
  (§ TensorRT setup), and Hailo section 24 adds six host-runnable assertions plus the two
  `HAILO_*` pointers, so the zip-less GPU run is a full pass.
- The CPU-lane figure remains 222/0/0 (2026-08-26, `bk-20260826-130136`, via the automatic gate),
  matching the arm64 parity table.
- It supersedes 184/0/1 (2026-08-14; the one skip was GPU device passthrough) and the long-stale
  2026-07-14 figure of 167/0/1, which predated the mandatory-plugin assertions, the
  `SCOOP_GLOBAL_SHIMS` checks, the bulk DLL-load enumeration (#57: it alone load-tests 65 OpenCV
  DLLs where one was tested before) and the LiteRT export asserts (#67).
- Growth over the 153 baseline: the PyAV asserts (staged `av-*.whl` + an in-memory mpeg4 encode
  through the container-built FFmpeg) and the IREE suite (section 22 native compile+run incl. a
  CUDA-target compile-only assert, wheel-pin + `--version` asserts, section 20 staged-wheel + python
  end-to-end asserts, section 19 `IREE_ROOT`/`IREE_BIN` pointers).
- Section 23 (#167) is the baked `C:\temp\scripts` surface, which this hand-run invocation does not
  exercise.
- On 2026-09-23 three sections grew for the ONNX Runtime single-source rule: section 19 gained the
  ort-crate-env assertion (floors Gpu 31 / Cpu 27 / Arm64 25), section 21 the venv's DirectML and
  chain-wheel checks (floor 4 on amd64), and the new section 25 is the ORT census (floor 5 on the
  amd64 columns, the four census assertions plus `ORT in-box`, and 4 on arm64, where the in-box
  assertion is a skip; plus the STAMP assertion now that the build gate exists;
  [`onnxruntime-single-source.md`](onnxruntime-single-source.md)). The next green run's figures are
  not measured yet.

### What is verified: native vs. Python

**Native (C++/CLI) functionality is verified end-to-end.** The suite compiles, links and *runs*
probe programs against the source-built libraries: ONNX Runtime (C API ABI + a real inference
session over an embedded 63-byte Identity model on the CPU EP), OpenCV (core API call), TVM (full
dependent-DLL chain load), LiteRT-LM (its `litert_lm_main.exe` smoke-run is a hard gate of the media
build itself), FFmpeg (a real lavfi→null filter graph), GStreamer (a live
`videotestsrc ! videoconvert` pipeline), plus clang-cl / CMake+Ninja / MSBuild integration builds.
Version pins (cmake, python, gstreamer) are asserted against versions.env to catch stale baked
layers.

The **toolchain** pins are asserted one layer earlier: `Test-Toolchain.ps1` checks clang-cl, ninja
and nasm against `versions.env` during the BASE build, where a mismatch costs seconds rather than
surfacing two hours into media-core. This suite keeps only a well-formedness check on clang-cl (plus
a non-fatal warning when the image's baked pin disagrees, and the manifest check of
§ Toolchain pins and the provenance manifest), because it also runs against PUBLISHED and older
images whose compiler legitimately predates the current pin; failing those would make it useless as
a regression gate.

**Python bindings are built, shipped, and functionally verified (since 2026-07-13) on the amd64
lane.**

- **amd64.** The media branches build python bindings for every source-built library that supports
  them and stage the wheels centrally at **`C:\runtime\wheels`** (`PYTHON_WHEELS` env):
  `onnxruntime` (CUDA+TRT+DML EPs, `ENABLE_PYTHON=ON`), `onnxruntime-genai-cuda` (`BUILD_WHEEL=ON`),
  `apache-tvm` (scikit-build-core), `iree-base-compiler` + `iree-base-runtime` (built from the IREE
  ninja tree's synthesized `compiler/`+`runtime` pip dirs with `--no-build-isolation`, so the wheels
  pack the existing LLVM objects instead of rebuilding them), and `av` (PyAV, below). `cv2` ships
  installed into CPython's site-packages (the opencv repo has no wheel machinery; opencv-python is a
  separate upstream project); `ai-edge-litert` is media-litert's bazel wheel
  (§ The ai-edge-litert wheel). All bindings are pre-installed with their PyPI deps, so
  `python -c "import onnxruntime, onnxruntime_genai, cv2, tvm, av"` works out of the box. Smoke
  section 20 verifies wheels + `win_amd64` tags, real python-side ONNX inference, a cv2 PNG
  round-trip, and genai/tvm imports.
- **arm64 cross lane.** The same set ships since 2026-08-24 evening (#120 step 2) and, since
  2026-08-26, **including the TVM and IREE runtime packages** (#133): the target aarch64 CPython
  (source-built at `C:\runtime\python`, step 1), the `onnxruntime`, `onnxruntime_genai_directml`,
  `av`, `apache_tvm`, `apache_tvm_ffi` and `iree_base_runtime` wheels in `C:\runtime\wheels`
  (staged, **not** installed: nothing here can import them; install them on the target host), and
  `cv2.cp315-win_arm64.pyd` installed into the target interpreter's site-packages. A device imports
  them: `Test-Arm64Bundle.ps1` on `windows-11-arm` installs the ORT, GenAI and `av` wheels offline
  and imports `numpy`, `onnxruntime`, `av` and `cv2`
  ([`windows-cross-builds.md` § Verification](windows-cross-builds.md#verification)).
- **The two sets.** Six wheels on each lane, differing in exactly two entries: amd64 additionally
  has `iree_base_compiler`, and installs `tvm_ffi` from the vendored source instead of shipping it
  as a wheel. The **compiler** packages (`iree.compiler`, TVM codegen) stay amd64-only: they need an
  LLVM cross-built for aarch64-windows (#116/#133).
- **PyAV** is compiled from sdist against the source-built FFmpeg via `setup.py --ffmpeg-dir`.
  PyPI's own av wheel is structurally unloadable on Server Core: its bundled avdevice imports the
  desktop-only `AVICAP32.dll`. The generic `h264` encoder alias resolves to `h264_d3d12va`, so
  headless code should request software codecs like `mpeg4`/`libx264` by name.
- Intel QSV: every native amd64 FFmpeg links Intel's libvpl dispatcher statically (`--enable-libvpl`,
  `LIBVPL_VERSION`), so `h264_qsv`, `hevc_qsv` and `av1_qsv` are listed. The runtime they load comes with
  Intel's driver, so a container lists them but cannot open a session. The smoke gate checks the listings;
  an encode needs an Intel GPU on the host.
- **Consumer CI venvs** synced inside the image are reconciled onto the ORT/GenAI wheels in this
  store (`Sync-UvChainOnnxRuntime`,
  [`python-ci.md` § Trap 3](python-ci.md#trap-3--onnx-runtime-comes-from-the-chain-not-pypi)).
- **FFmpeg's import-lib layout.** `FFMPEG_VERSION` is pinned to a release tag since 2026-08-04
  (`n9.0` then). It previously tracked `master`, where an upstream drop moved `avformat.lib` et al.
  from `lib\` to `bin\` overnight (2026-07-13; PyAV died with LNK1181). `Build-FfmpegFromSource.ps1`
  still normalizes the import-lib layout after `make install` as a guard across tag bumps: every
  `.lib`/`.def` is harvested into `lib\`, missing import libs are regenerated from their `.def` via
  `lib.exe`, and the PyAV step logs the lib inventory up front, so the next layout drift fails
  loudly with data.
- **Load-bearing plumbing (do not remove):** the `sitecustomize.py` shim fixes the clang-built
  CPython's win32 platform misreport AND registers the image's native DLL homes via
  `os.add_dll_directory` (CUDA 13/cuDNN 9 keep their runtime DLLs in `bin\x64`; python 3.8+ ignores
  PATH for pyd dependencies). OpenCV builds with `WITH_MSMF=OFF` *and* `WITH_OBSENSOR=OFF`, because
  both hard-import Media Foundation, which Server Core does not ship.

### The torch step (OrchestrANT app environment)

The final image bakes the runtime orchestrator at **`C:\opt\OrchestrANT`** (`TORCH_APP_DIR`),
assembled by `windows/scripts/build/Build-TorchApp.ps1` (mirror of the linux
`assemble-torch-app.sh` stage) in the torch stage (`windows/Dockerfile.torch`), which the final
image builds FROM:

- **Ref**: versions.env's **`APP_REF` names the branch the stage tracks** (`develop`, owner decision
  2026-09-29). `Resolve-TorchAppRef` resolves it to the commit it points at when the torch stage
  starts (`git ls-remote`, via `Resolve-GitRefCommit`), and that commit reaches the Dockerfile as
  the `APP_REF` build-arg. So the torch-step layer rebuilds exactly when the app moved, and the
  commit is the image's version label. `Build-TorchApp.ps1` fetches a commit as itself
  (`clone --branch` takes names only). A 40-hex `APP_REF` is built as given, with no lookup; an
  unreachable remote stops the stage. `-LatestApp` tracks the newest release tag instead. The Linux
  lane does the same: [`linux-cross-builds.md`](linux-cross-builds.md#the-app-the-wrapper-builds).
- **Sdists compile with clang-cl** (CON93). Under 3.15, line-profiler 5.0.2 and pyyaml 6.0.3 have no
  cp315 wheel, so uv builds them, and setuptools takes VS's `cl.exe` and `link.exe`. For both syncs,
  `Enable-ClangClSdistShim` (`WindowsSdistCompiler.Common.psm1`) puts copies of `clang-cl`, `lld-link`
  and `llvm-lib` first on `PATH`, named `cl`, `link` and `lib`, with `DISTUTILS_USE_SDK=1` and `MSSdk=1`.
  clang-cl and lld-link find VS and the SDK themselves. `CL` names the real resource directory, because
  a copied clang-cl looks for its builtin headers beside the copy, and adds `-fcommon`, which psutil needs.
  `LIB` comes from `VsDevCmd.bat`: lld-link finds VS and the SDK for default libraries only, so an sdist
  naming `kernel32.lib` on its link line needs it.
  - After the sync, `Assert-ClangClSdistBuild` fails the stage if any distribution uv reports as
    `Built` has a PE under site-packages with MSVC's Rich header. uv's own `Scripts\*.exe` launchers
    are outside site-packages.
  - Probe P13: line-profiler built this way has no Rich header and imports on 3.15. pyyaml compiles
    `_yaml` with clang-cl, finds no `yaml.h` and falls back to pure Python, as designed.
  - The shim is for native builds only, because a cross target would need `--target`.
- **Environment**: `uv sync` on the source-built CPython (extras `ml-ai`, `docs`, `frontend`, `pytorch-cpu`
  (`pytorch-<PYTORCH_CUDA_INDEX>` on the nvidia lane) and `test`, as on Linux; `frontend` brings flet and flet-desktop, its markers keep flet-web and FastAPI off Windows),
  with `--no-install-package` for every `onnxruntime*` name in `uv.lock` (a locked name whose family
  has no chain wheel stops the stage), then a reconcile so this lane's wheels always win.
  - Image assembly and consumer sync parse ORT lock names through
    `WindowsUvLock.Common.psm1`. Copy this companion with `WindowsUv.Common.psm1`;
    `Dockerfile.torch` also copies it beside the build script's other modules.
    Package-table counts, normalized ORT family names and safe package spelling are
    checked once. Consumer sync still treats an absent lock as empty; image assembly
    still refuses one. Focused lock fixtures cover parsing, not a real uv installation.
  - The ORT census (`ort-venv-census.py --purge-list`, run in the venv) names every installed ONNX
    Runtime distribution: any `onnxruntime` or `onnxruntime-*` name and any owner of the
    `onnxruntime`, `onnxruntime_genai` or `onnxruntime_extensions` package; there is no fixed list.
  - Those and the opencv-python variants are uninstalled, `C:\runtime\wheels` is force-installed
    `--no-deps` (genai-cuda's metadata names `onnxruntime-gpu`, which our combined wheel replaces),
    and `cv2` + `tvm_ffi` + the sitecustomize shim are staged from base site-packages into the venv.
  - The install ends with the census `--check`: every ORT distribution byte-identical to a wheel in
    `C:\runtime\wheels` and `onnxruntime` owned once, or the stage fails
    ([failure-modes](failure-modes.md#the-torch-stage-fails-with-ort-census-fail)).
- **`ai-edge-litert`** was installed from the app lock on every lane from 2026-09-26 (BACKLOG CON28)
  until the Python 3.15 pin: no release has a cp315 `win_amd64` wheel. `Get-TorchAppLitertSyncArg`
  now leaves it out of `uv sync` when the chain's store holds an `ai_edge_litert` wheel (built from
  source for the pin, CON91), or, with a warning, when neither the store nor the lock has one for
  the image's tag; the app's smoke then WARNs for litert. The rocm lane no longer pins its own
  ([`windows-rocm.md` § The LiteRT extra](windows-rocm.md#the-litert-extra)).
- **Gates**: the docker build itself fails unless the venv passes the import battery
  (numpy/cv2/torch/onnxruntime with a CUDA-EP build assert/genai/tvm) **and the app's own
  wheel-smoke suite** (`python -m orchestrant.smoke`: real torch/torchvision/ORT-inference/OpenCV
  work).
  - The check inventory is the app's own choice, so the expected pass count moves with the app
    commit. The rule on this lane: **all checks pass except a single WARN for the litert skip** on
    cpu/nvidia (the `ai-edge-litert` limitation above; the rocm verify finds it installed), plus any
    checks the built app commit does not yet ship (e.g. an iree check counts only once the app
    includes it).
  - `-Mode verify` runs the ORT census first, so the rocm-1 stage and smoke section 21 enforce it
    too. Smoke section 21 re-runs the same verification offline on every suite run; its app-verify
    assertion also requires the `ORT-CENSUS PASS` line and reports the census's FAIL lines as its
    message.
  - Section 21 adds two GPU-less checks on every amd64 lane: the venv's onnxruntime lists
    `DmlExecutionProvider` and its GenAI reports `is_dml_available()` (the verify above asserts only
    the CUDA EP), and the venv's onnxruntime is the chain wheel, the sole owner of the package with
    every `.pyd`/`.dll` byte-identical to `C:\runtime\wheels\onnxruntime-*.whl`. Section 21's floor
    is 4 on amd64.
- **Usage**: `C:\opt\OrchestrANT\.venv\Scripts\python.exe` (or `uv run` from `TORCH_APP_DIR`) is a
  ready environment where `import onnxruntime, onnxruntime_genai, cv2, tvm, torch` all resolve to
  the source-built wheels plus the app's locked PyPI dependency set.

## Shared Windows behavior

`Get-BuildWorkspaceConfig` in `WindowsConfig.Common` reads the selected
`BUILD_WINDOWS_CONFIG` file and resolves the `WORKSPACE_ROOT_ENV` override from
that file or the environment. It returns the config, its path and the raw
workspace root; Ballett and OxidANT still call `Resolve-WorkspacePath` and keep
their own build-specific settings. Its fixture checks missing and malformed
files, override precedence, an empty value and a removed-override mutant.

`Resolve-BuildValue` owns raw explicit, ordered environment and default selection.
Source-build and container-image wrappers keep their distinct version-prefix rules.
`Get-CmakeBuildArgs` exports the common `cmake --build` argv, with optional
`-Target` before configuration and the established explicit or unlimited
parallel form. The caller still chooses the target and handles the build verdict.
When that package step throws, `Write-CPackGeneratorLog` puts the tail of every
`_CPack_Packages` log into the build log, since CPack itself only names the file.
Meson native and cross files share binary rendering. IREE and LiteRT share ordered
per-file ARM feature selection and application while keeping different minimum
architectures and source predicates. PE and COFF checks share machine names and layout parsing
through WindowsTargetArch.Common; Meson keeps its export and BSS-tail policy. Archive and offload
readers use its bounded ASCII signature check.
`WindowsMediaRuntime.Common` checks GStreamer roots for foreign ORT, GenAI and
DirectML DLLs before staging, then verifies the staged files against the chain.
Consumers can supply the image's fallback bin directory through `-GStreamerRoot`.
FFmpeg pkg-config edits and OpenCV probe diagnostics share indexed line selection through
WindowsSourceBuild.Common, while callers keep their match, context and failure policies.
`Get-MissingBuildChildPaths` shares required-child enumeration for FFmpeg's Vulkan SDK
files and the LiteRT wheel smoke's installed package directories. Each caller selects
leaf or directory checks and keeps its own fatal diagnostic.
MIGraphX licence copying calls its existing file-gap helper, preserving empty-list
behavior and its missing-file error rather than repeating the file scan.
TVM marker and Torch probe lists share empty-token handling through WindowsNative.Common.
Handoff transfers share context and curl execution;
source-build sccache sessions share lookup and command capture without changing
startup, upload-drain or completion policy. ONNX, GenAI, OpenCV and TVM share
`Test-CudaTargetUsable`: cross builds require the arm64 payload while native builds
use the detected CUDA environment; each builder keeps its own CPU-forcing knob and
project flags.

`Set-CompilerWrapperEnvironment` and `Remove-CompilerWrapperEnvironment` share the
canonical launcher names in `WindowsScripts.Shared`. Build sets its five launchers,
CMake clears its launchers including CUDA, and CodeQL removes its five variables.
An empty variable remains different from a removed variable. Packaging shares venv
cleanup, CMake shares environment/stat diagnostics, Flutter shares link cleanup and
the agentic loop shares lazy environment-to-config fallback. Caller ordering,
whitespace, retry, broken-link and trace-marker policies stay at the caller.

`WindowsCodeQL.Common` separates CLI acquisition, optional query-pack download,
traced database creation, per-language security-suite fallback and SARIF filtering.
Database creation and CLI download failures stop the run; query-pack download
warnings stay advisory. Analysis attempts continue across languages, but any
language whose suite and fallback both fail makes the final verdict fail. A reused
database keeps its original code-scanning scope and leaves sccache untouched.

`WindowsAst.Common` supplies the parsed AST and tokens to the PowerShell
complexity report and `TestHarness`. The harness still resolves relative paths
and fails on a missing script before parsing. Isolated runner fixtures that copy
the harness also copy its AST module into the matching `scripts/modules` tree.

`Test-UrlPortOpen` and the BuildKit sccache guard use one bounded socket probe in
`WindowsScripts.Shared`. It resolves once, tries every IPv4/IPv6 address concurrently,
and applies one millisecond deadline to resolution and connection attempts; URL parsing
keeps malformed endpoints closed without throwing.

`Write-DiagnosticResult` renders the existing verdict bytes, including ARM64's
separate detail line. The sccache write probe shares rename evidence, directory
rows and server shutdown while preserving staged-source retention versus temporary
source cleanup on failure. Cleanup uses literal paths so brackets remain filenames.
ONNX replay shares step projection and clipped traces with caller limits. New-host
setup shares maintenance logging and live-build guards before protected writes;
forced, report-only and skipped steps keep their own policy. Optional Vulkan file
verdicts share `Assert-VulkanArm64Library`; installation and verification still
run independently with their own paths, strict inputs and messages.

Free-threaded wheel proofs share DLL search-path `sitecustomize.py` generation while container proofs keep their directory-only rule and device proofs keep their existing-path rule. Lavapipe URLs, pin names, ICD names and loader prefixes read one architecture fact. Sccache probes share process-start settings, stop-before-configuration updates and post-flush log reads while retaining their caller-specific launch, wait and verdict policies. Docker test fixtures share literal reads and continuation folding; each suite retains its own parser and assertions.

CMake configure findings share `Get-CmakeCacheEntries` for raw lines, variable names, types and full values. Container CLI capture shares its native-call lifecycle while inspect keeps stderr-first diagnostics and ordinary probes discard stderr. Lavapipe registry writes share `Register-LavapipeIcd`; the image's amd64 condition and the host's elevation check stay with their callers.

The lavapipe, CUDA and TensorRT installers share module-path validation through `WindowsContainerImage.Bootstrap.psm1`. The merge Dockerfile keeps its flat installer mount and passes `-ModuleRoot` and `-ScriptDir` as separate roots for the mounted modules and `Import-Versions.ps1`; the NVIDIA installer RUNs mount the bootstrap module and pass their flat script root as `-ModuleRoot`.

LiteRT support grafts and CPython `pyconfig.h` staging share `Copy-SourceBuildFileIfAbsent`; each caller retains its own diagnostic.

Source-build failure catches share `Complete-SourceBuildFailure` to mark the active phase and print the caller-labeled summary. Callers keep their own rethrow, cleanup and trap policies.

FFmpeg codec Meson commands use `Invoke-WithProcessEnvironment` for `CC` and `CXX`, restoring even unset and empty caller values after either command fails without shadowing caller locals. GStreamer wrap-git and forced-libffi archives share one download, extraction and cleanup lifecycle; each caller keeps its own failure text and wrap-file policy. Build steps, gates and optional operations share timing and error capture, while their fatal, advisory and allowed-failure verdicts remain with the caller. Vulkan Validation Layers scopes `CL=/w` around dependency and layer builds with the same environment helper; `_CL_` remains unset because clang-cl appends it after source arguments. LLVM archiver and MASM resolution share bare-name then `.exe` lookup; archiver use stays optional while MASM is required at CMake argument construction. GPU passthrough diagnostics use `Resolve-DiagnosticDocker` so required Docker discovery keeps one candidate list; explicit caller paths remain untouched. MIGraphX install, ORT EP staging and license checks share leaf-file gap detection while keeping their own required-path lists. Free-threaded wheel, sccache and Bazel fixtures use `New-TestBatchTool` for command-file encoding and line endings while keeping each fake's argv, output and exit behavior. Torch and torchvision set the final ROCm GPU target and disable TheRock auto-detection through one helper at their original phase boundary.

Python application wheel writers share one requirements read, hash update and write only after a matching wheel is found; pure-build and store-wheel callers retain their own pin and artifact filters. App and uv modules share `Invoke-PythonAbiProbe`; app wheel selection and uv twin-store fallback keep their distinct failure policies. Agentic execution shares task counting and executor-batch progression while planner-only behavior, retry limits and fatal stop messages stay with their callers. The RDNA4 guard uses the shared active-device filter for its final verdict.

Required sibling imports bind into each owner's scope without forcing a reload.
Fixtures cover cold, private-warm and global-warm visibility plus fatal missing
companions. The sccache-write and OpenCV-video probe Dockerfiles mount their script
under `diagnostics` and exactly `WindowsDiagnostics.Common` plus
`WindowsScripts.Shared` under sibling `modules`. A mount-derived child-import
fixture removes a companion as a negative control; it does not run BuildKit or the
probe experiments.

The harness owns batch-tool construction, child-pwsh capture and literal-source
assertions. Retry suites keep tool-specific behavior in their shared fixture.
`Invoke-TestFunctionMutations` constructs each module before expecting the original
test body to fail, so malformed source or import failures cannot count as proof.
It forwards fixture state and restores module lifetime. Direct source arguments
share recipe construction; `-Throws` preserves tests of required exceptions. These tests exercise local
policies with stubs and isolated files, without validating an installed SDK,
compiler, GPU, live host service or container image.

`Expand-SourceTarball` owns the two 7-Zip passes. Its default rejects every failed
pass and retains the intermediate tar. `Expand-PinnedArchive` supplies the existing
MIGraphX dangerous-link classifier and requests tar removal; unrelated extraction
errors still throw. `SourceBuild.Archive.Tests.ps1` checks both policies with a
stub 7-Zip, including failure and cleanup mutants.

`Get-OrtGateDirectoryIndex` owns chain file hashing. GenAI retains recursive
`include/onnxruntime` and flat `lib`/`bin` scans with fatal read errors. G2 retains
recursive scans, its narrower filename pattern and unreadable-file sentinel.
Directory-index fixtures check those distinctions without compiling or loading ORT.

Flutter's plugin patcher shares its idempotent text policy. Artifact sync shares
robocopy setup and exit handling while the public caller keeps separate CMake and
Rust exclusions. Missing optional plugin text stays optional; copy exits at least
8 warn, both copies are attempted, and the native exit code is reset afterward.
The fixture suite exercises text and copy arguments, not real robocopy I/O.

The sccache write diagnostic shares root-directory startup, serial compilation,
unique compiled source tokens and first-match counters. Each mode keeps its
absent, empty or configured cache levels and its verdict. Missing counters stay
`-1`, and `/Fo` has no colon. Stubbed regressions and mutations check orchestration;
they do not establish real cache writes or BuildKit mount behavior.

Python CI suites import `WindowsPythonCi.DriverFixture.psm1` beside the harness.
It owns fake-tool setup, child status, call-log reset and plain error text. The
callers keep tool-specific scripts, summaries and path normalization. Transport
fixtures check arguments with spaces and colons, environment/location restoration,
failed exits and stale logs; the existing consumer suites retain their assertions.

The harness file-tree writer joins relative fixture paths with `Join-Path` so
Windows separators retain their directory meaning when structural suites run on
Linux. `Harness.Fixtures.Tests.ps1` keeps its nested path, bracket and content
checks; `Remove-TestDir` handles empty, missing and bracketed roots with literal
recursive cleanup. All cases remain included in the lifted-module mutation baselines.

Native GPU probes share process capture, timeout and process-tree cleanup in
`WindowsNative.Common.psm1`. Callers retain trimmed or exact output and inherited
or captured stderr; environment overrides affect the child only. JSON probes
share temporary-source cleanup and last-report parsing while preserving Python
arguments, stderr handling and failure diagnostics. A valid JSON report cannot
excuse a failed interpreter. Smoke compilation shares scratch and artifact
verdicts; required assertions still reach the aggregate and cross-target skips
remain visible. Cold nested-consumer tests cover module helper visibility.

Source builders share modules-before-ortmods leaf lookup without importing a
larger dependency tree. Shared child-directory discovery retains provider order,
caller filters and relative marker paths for GStreamer and Visual Studio; the
source-build module reexports it without forcing a reload. The same directory
lookup serves the ARM64 toolchain prerequisite check without changing warning
or strict-failure policy. TVM package staging, dist-info creation and wheel packing
share one owner; absent or multiple wheel outputs still fail. Bundle environment
renderers share their ordered input model while retaining batch and PowerShell
syntax. FFmpeg AMF and Vulkan listings share missing-entry verdicts and keep their
backend-specific symbol sets. Compiler, GPU and installed-image behavior still
requires the real chain and mandatory smoke gate. FFmpeg table queries must exit
successfully even when partial output matches; scratch allocation or cleanup
failures also fail the smoke operation.

Consumer helpers share build duration accounting, container-client attempts,
raw-byte tar transport, log pipelines, benchmark rows and delta rendering. Callers
keep fatal versus optional results, tar quoting, benchmark locale handling and
cross-runtime file masks. `Resolve-PathFromRoot` and
`ConvertTo-MsixSigningPassword` are exported by `WindowsScripts.Shared.psm1`;
Build-log directories and Rust Cargo target directories use the same rooted-path
resolver; external absolute paths stay external. Python app wrappers retain their
public names and signing callers retain their
empty or whitespace password policies. WasmOpt uses the shared SHA256 assertion;
a mismatch still deletes the archive and fails before extraction.

Isolation diagnostics carry `WindowsDiagnostics.Common.psm1` and
`WindowsScripts.Shared.psm1`. They share Docker lookup, native transport, control
checks and host evidence while retaining distinct verdicts. Host cleanup and
repair scripts carry `WindowsHostMaintenance.Common.psm1` with Shared; its logger,
filtered probes and live-build guards preserve each caller's protected operations
and fatal or advisory policy. `Test-HostSetup.ps1` also carries
`WindowsBuildKit.Common.psm1` for subnet checks. Malformed CIDR values fail the
host check; the shared subnet API keeps throwing by default. ONNX replay literal
counters now count all case-insensitive occurrences instead of always returning
zero; regex counters and classifier precedence retain their separate policies.
LLVM diagnostic modes share command parsing and first-line compiler identity
capture while keeping each mode's arguments, exact label spacing, suppressed stderr
and native exit status.

ROCm suites use the harness source reader for repository and rooted mutation
inputs. `Invoke-InTestScriptDir` parses before allocating a workspace, supplies the
absolute script path and cleans up when the body fails; reading never executes the
inspected source. Its fixtures cover malformed input and callback failure.

`Copy-TestModuleClosure` validates and copies a complete sibling import closure
for cold-import fixtures. Deliberately incomplete companion fixtures still name
their partial file set explicitly.

The harness also owns scoped fake-function restoration and recorded call state.
`Invoke-WithFunctionModule -ScriptPath` loads selected functions without running
top-level source; `-FixtureState` passes one object to initialization and the body,
including empty collections. `Invoke-WithTestFunction -FixtureState` binds the
same object as `$State` in the fake and passes it to the body without changing the
fake's arguments. Both reject mixed state and explicit argument arrays.
`Invoke-WithTestNativeCommand` shares argv recording and exit-code publication,
then restores the parent's exit state even when the fixture body throws.
`Invoke-InTestDir -Files` initializes a tree inside its cleanup scope. AST ancestry
supports nearest-first filtering and an exclusive stop; command assertions reject
missing, repeated, altered and unassigned sites. Suites using media wiring helpers
carry `WindowsMedia.WiringFixture.psm1` beside the harness. Regression and mutation
fixtures exercise these policies with independent expectations; they do not
replace container, compiler, certificate or GPU acceptance.


The Windows unit runner's discovery floor is 2,702 after a complete 2,729-test
run. Keep that floor close to the measured suite count as coverage grows;
missing or skipped suites fail rather than yielding a partial green result.

Shared harness mutations run `Harness.Fixtures.Tests.ps1` on Linux as well as
Windows. Its batch-writer cases inspect complete ASCII/CRLF bytes and apply real
content mutations. `Harness.BatchTools.Tests.ps1` retains native batch execution:
quoted argument forwarding, requested final exit, caller early exit and execution
mutation proofs. The normal Windows suite discovery includes both files. Linux
has no batch interpreter; it does not emulate, skip or claim native execution.

`New-TestBatchFixture`, `Assert-TestBatchFile` and
`Invoke-TestBatchToolMutationCases` in `TestHarness.psm1` own common construction,
byte verdicts and fault lifecycle. The native suite supplies execution assertions;
the portable suite supplies byte assertions. Mutation callbacks are captured
before `It` registration so its own body parameter cannot shadow the verdict.
A dedicated mutation removes the byte assertion and requires the writer mutants
to survive, making the outer suite fail instead of accepting an inert callback.

ORT dependency archives share the lowercase SHA1 pin check in the ONNX builder;
Dawn still verifies its SHA256 pin first, and each caller keeps its mismatch
diagnostic. Fixture archive hashes remain independent of the source helper.

Compiler-rt callers share `Expand-CompilerRtLibrary` and `Find-InstalledCompilerRtLibrary`
from `WindowsScripts.Shared`; source-build consumers reach both through their
existing module companion. The archive is hashed before tar lookup or extraction.
Native tar output remains separate from the selected library path. Source builds
fail on a missing library; Scoop retains advisory fetching and its independent
`WINDOWS_ARM64_STRICT` verdict. Both callers clean scratch on failure. `Find-FirstTreeFile` also owns recursive
first-file discovery for OpenSSL installation and GStreamer prerequisites; callers
retain advisory or fatal missing-file verdicts.

Source preparation shares remote-cache eligibility, cache executable discovery,
CPU defaults, portable ZIP extraction and cross-protoc preparation. Callers keep
launcher selection, diagnostics, minimum versions and cleanup choices. DLL closure
walks retain traversal order, import readers and system-library exclusions. Cross-bundle
closure delegates its multi-root breadth-first walk to the architecture graph with
explicit policies: the first indexed directory wins, machine checks precede traversal,
and indexed API sets and system descendants remain included.
`Get-RequiredBuildArtifact` retains caller filters, recursion and minimum/maximum
cardinality; finding matching bytes cannot bypass a required artifact verdict.
UV shares ABI probe transport while keeping fatal interpreter assertions separate
from optional twin-store selection. Required companions import without forced
reloads; malformed or missing companions fail before use.

`Invoke-WithProcessEnvironment` restores missing, defined-empty and existing
variables even if a setup write fails. GenieX log setup and hidden process launch
use that scope. The standalone agentic module instead applies sanitizer overrides
inside its existing child pwsh transport, retaining command logs and exit handling
without adding a vendored dependency. Silo probes share recursive read-only log
access, the wininit CIM query and identifier projection, and debugger transport through their existing
`WindowsSiloProbe.Common` companion. Probe-specific commands stay with each caller.
Host maintenance worker probes share `Get-HostMaintenanceBuildCtlPath`, while each
script retains its candidate order and PATH fallback policy.
Debugger output and stderr go to the caller log and raw exit status stays visible.
Attaches default to non-invasive; only the existing wait-object opt-in uses a
controlling attach. A supplied LSM process/handle pair skips debugger discovery
and optional debugger detail without reading an unset variable.

`New-TestDir -Files` initializes files inside the allocation cleanup scope;
suite-scoped directories still clean up in `AfterAll`. `Invoke-InTestDir -Prefix`
retains diagnostic names without leaking its prefix into lifted module parameters.
`New-TestBatchToolSetup` captures a fake tool's writer and policy for retry suites.
`Invoke-TestFunctionMutations -IncludeControl` runs the unmodified exercise first;
a baseline failure cannot count as a killed mutation. Module-argument factories
share temporary recipe workspaces; factory and import failures propagate before
mutation expectations. These fixtures cover local
policy and failure cleanup, not installed toolchains, ACLs or container builds.

`Get-DriveFreeSpaceGb` shares the optional-drive lookup and one-decimal reading
between initial, per-stage and host setup checks. A full disk returns zero; an
absent drive or null `Free` returns unknown. The initial check and host report
retain their skip policy, while per-stage checks warn and record an unreadable
drive. Thresholds, force overrides and refusal diagnostics remain with each caller.

`Invoke-BuildArtifactCopy` owns bounded robocopy transport and returns its raw
status. Build synchronization keeps its fatal threshold of 16 and exit reset;
Flutter keeps warning at 8, attempts both trees and resets afterward. Testing's
ASan and runtime-path scopes delegate restoration to `Invoke-WithProcessEnvironment`;
no-options and no-runtime-directory calls still invoke the body without a scope.

`Copy-SourceBuildFileTree` owns relative layout, parent creation and counted file
copying for LiteRT headers and LiteRT-LM support staging. Selected files outside
the source root and copy failures terminate. `Invoke-SourceFilePatchSet` owns ordered
patch invocation, changed counts and optional per-change callbacks; each source
builder keeps its file selection, transformations and minimum-count verdicts.

The harness shares temporary working-directory restoration and local download
fixtures. Temporary-directory cleanup uses literal paths, so bracketed diagnostic
prefixes cannot leave roots behind after a successful or failed body. Fake download transport records forwarded pins and signature options
before a caller hook runs, then writes its archive stand-in. Script-command
fixtures parse and enforce cardinality before returning executable command blocks.
Their failure and mutation cases verify local policy without fetching upstream
archives, copying a live build tree or running upstream compilers.
`WindowsTest.MutationCases.psm1` owns named mutation-check registration and
control execution for consumer operations and source preparation. Copy that
companion beside those suites and the harness; copy suites also carry
`WindowsConsumer.ArtifactFixtures.psm1`. Case bodies keep their independent
assertions, and invalid recipes or failed controls remain failed test results.

`Initialize-BuildDirectory` shares literal-root reset and directory creation for
Python app staging, GenAI's ORT shim and proven ORT payloads. Child directories
are created in caller order; reset and allocation failures terminate before a
payload can be copied or proved. App wrappers keep their public signatures and
work-directory defaults. The payload module binds its existing Shared companion
directly so a private earlier import cannot hide the operation.

`Write-BuildCommandOutput` shares streamed capture and logging for native builds
and CMake; whitespace remains in failure evidence and nonempty lines reach the
logger. Native execution retains one capture path for empty and nonempty argv.
CMake build and DLL smoke probes use the existing process-environment scope;
exceptions restore PATH, logging still sees the build environment, and native exit
codes reach each caller's verdict. Cross-target link probes still avoid execution.
Single-DLL and tree probes share load/export/free operations while retaining their
separate verdicts and minimums.
Copies of `WindowsSmokeTest.Common.psm1` carry `WindowsScripts.Shared.psm1`;
its required import fails immediately when that companion is absent.

`WindowsHarness.GitFixtures.psm1` owns checked git commands, repository creation,
local identity and staged commits for repository fixtures. Copy it beside suites
that import it and `TestHarness.psm1`. Commands preserve native output and fail
on nonzero status; file contents remain independent fixture inputs. Batch fixture
writers and source AST readers use the existing harness operations.
`WindowsHarness.TextFixtures.psm1` preserves native line serialization for fixture
file maps; `Invoke-InTestLineDir` owns their temporary workspace and cleanup.
Consumer execution suites carry `WindowsConsumer.ExecutionFixtures.psm1`
for environment case setup and their shared CMake stand-in. Graph suites carry
`WindowsSourceBuild.GraphFixture.psm1` for their PE closure fixture.
The named mutation companion also transports function source safely into child
probes. Those children terminate on inner errors so failed setup cannot produce
a green exit. `Consumer.NativeExecution.Tests.ps1` keeps actual batch transport
separate from the portable consumer suite. These checks do not establish installed
compiler behavior or live debugger acceptance.

## Pinned Windows ONNX Runtime sources

Pin suites share `Get-TestMediaPinContext` for the actual version, branch and
merge maps, retaining each caller's key and DLL checks. The source-pin ARG/ENV
mutations run the source-archive harness with its explicit
module closure and shared Dockerfile stage facts. They require both commit pins
in the ONNX compile stage, forwarded by the core branch and excluded from merge. Linux mutation shards need neither Pester nor Windows CIM; the broader
Pester parity contract remains in the full Windows suite. These checks establish
declarations and routing, not download, compiler or hardware acceptance.

The Windows core build pairs `ONNXRUNTIME_VERSION` with
`ONNXRUNTIME_WINDOWS_SOURCE_COMMIT` in `linux/scripts/01-core/versions.env`.
The driver forwards both pins only through the media-core branch; the Dockerfile
exports the commit to `Build-OnnxFromSource.ps1`. A direct stage invocation must
provide that commit too. Updating the version requires re-deriving the full
original release commit; an unchanged commit with a new version refuses.

`Invoke-OrtSourceClone` first uses the existing three-attempt Microsoft tag clone.
If that clone fails, it fetches the exact commit from our mirror
(`ONNXRUNTIME_MIRROR_REPO`, from `tool-pins.env`), then from `ROCm/onnxruntime`
([our mirrors](onnxruntime-single-source.md#our-mirrors)). It checks the commit out
detached and initializes the recursively pinned submodules at depth one.
The full HEAD commit and `VERSION_NUMBER` must match before any patch or build.
A successful primary clone with a mismatched identity refuses immediately;
the fallback cannot override that failure. Fetch, checkout and submodule failures
remain fatal. A mirror branch tip or a version string alone is never accepted.

`Test-PatchesApplyClean.ps1` uses the same pin and identity validators with a
sparse checkout. Its primary tag stays first; only a failed clone permits the
same original commit from our mirror, then ROCm's, without requiring a tag. Clone
errors and identity mismatches fail before caching or checking patches. The
checkout retains `core.autocrlf=false`, target checks and both Git and GNU patch
dry runs. A diagnostic `-Versions` release override also needs its matching
`ONNXRUNTIME_SOURCE_COMMIT`. Sparse patch checks prove no recursive-submodule,
compiler or hardware acceptance; full source builds retain their recursive path.
Both local suites carry `WindowsOrt.SourceFixture.psm1` and its Git/harness
companions; their shared release fixture preserves callback scope and payload paths.

The 1.31.1 pin is `6af1a932e2286d5c58166085d24c68783033edee`.
The historical [Apache OpenNLP Dependabot update](https://github.com/apache/opennlp/pull/1514)
records the full original Microsoft release commit; the own previously accepted
wheel reports its `6af1a93` short ID. A separate Git-object inspection verifies
the matching tree and all three declared submodule commits from their original
repositories. This is a recovery transport for unchanged source, not adoption of
the fork's development branch. It proves no current upstream-ref reachability,
compiler success, GPU inference or final-image acceptance.



### GenAI source recovery without a version change

The Windows GenAI builder uses the same identity-pinned clone helper, with
`VERSION_INFO` instead of the core's `VERSION_NUMBER`. Its original Microsoft
tag remains first. Only a failed clone permits fetching the exact
`ONNXRUNTIME_GENAI_WINDOWS_SOURCE_COMMIT` from our mirror
(`ONNXRUNTIME_GENAI_MIRROR_REPO`), then `CodeLinaro/onnxruntime-genai`;
the full commit and version must match before source patches or configuration.
The compile-only pin belongs to the GenAI stage and never enters the merge.

GenAI's extensions are also source-built: read the unique upstream
`cmake/deps.txt` row, require its original repository and complete lowercase
commit, then fetch that same commit recursively before CMake. The Microsoft
clone retains its bounded retries; only clone failure permits our mirror, then the CodeLinaro
fork. A mismatched successful primary checkout refuses without fallback.
`FETCHCONTENT_SOURCE_DIR_ONNXRUNTIME_EXTENSIONS` points to that verified tree;
no dependency is omitted and no runtime binary is substituted. Version 0.19.0
pins `e2e119c08b4379d038bcb5c75d9111328a9b86c1`; a real shallow recursive fetch
and Git object check passed on 2026-11-19. Disposable Git and metadata tests
do not establish CMake compilation, a complete lane or inference acceptance.

Version 0.19.0 retains original commit
`d01b2441a72d4e3223415b9b08474c6e65fbc028`, recorded by the
[Microsoft NuGet release](https://www.nuget.org/packages/Microsoft.ML.OnnxRuntimeGenAI/0.19.0).
A real shallow fetch and `git fsck --full` verified tree
`62d4f05814fd59e95bdeb57c1cefa0446c0ab9f3` and `VERSION_INFO=0.19.0`.
No fork branch, substitute runtime binary or newer release is selected.
Source transport, full final-source builds, CUDA-repeat hits, hosted CI and
physical device acceptance remain separate requirements.
