<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Windows failures: GPU SDKs and ML runtimes

Part of [Failure modes](failure-modes.md): the GPU SDK and ML runtime notes.

## The CUDA network installer exits 0xE0E00019

**Symptom.** The nvidia sdk layer fails 1.4 s into `Install-Cuda.ps1`: `CUDA installation failed with exit code: -522190823`. The installer writes no log.

**Cause.** The installer refuses an unknown `-s` subpackage name. 13.5 dropped `occupancy_calculator`, and `thrust` became an empty placeholder package. The CCCL headers now ship in `cccl`. Each `<nvi name=...>` in the unpacked installer (`7z x`) is a valid name.

**Fix.** The pinned list names `cccl` and neither of the other two. `Host.CudnnInstallation.Tests.ps1` holds the list, and the `cub.cuh` check after the install still catches a missing CCCL. Recheck the list against the unpacked installer on every CUDA bump.

## The ROCm tarball fails to extract: `No space left on device`

**Symptom.** The rocm sdk layer fails in `Install-Rocm.ps1` with `tar exited 1 extracting C:\temp\therock-dist-windows-multiarch-10.2.0.tar.gz` and a wall of `Write failed: No space left on device`, while the host still has over 100 GB free.

**Cause.** The multiarch tarball is 5.2 GB and its tree is 15.2 GB. Both sat in the RUN's 20 GB scratch at once ([§ The 20 GB RUN scratch](windows-build-resources.md#the-20-gb-run-scratch)).

**Fix.** The RUN mounts a cache at `C:\rocm-tarball-cache`, and `Install-Rocm.ps1 -TarballCacheDir` downloads there. Only the tree fills the scratch. A cached copy that matches the pin is reused, and another release's tarball is removed. `Rocm.TarballCache.Tests.ps1` holds the mount and the reuse.

## IREE fails to install: `No space left on device`

**Symptom.** The rocm `media-tvm-built` stage builds all 9,360 IREE steps, then its install stops: `file INSTALL cannot copy file ".../_mlir_libs/MLIRPythonSupport-mlir.lib" ... No space left on device`. The host still has 80 GB free.

**Cause.** CPython, TVM and IREE ran in one RUN, and their trees shared its 20 GB scratch. On rocm, IREE also builds the HIP driver and the rocm backend, so it is larger than on cpu or nvidia ([§ The 20 GB RUN scratch](windows-build-resources.md#the-20-gb-run-scratch)).

**Fix.** The stage has two RUNs. The first stops after TVM, and the second starts at IREE with a fresh scratch. `SourceBuild.IreeScratch.Tests.ps1` holds the split, and `BuildKit.MountStub.Tests.ps1` holds each RUN's module set.

## The WebGPU wheel check finds no `WebGpuExecutionProvider`

**Symptom.** The rocm onnx stage fails in phase 6: `WebGPU EP: the wheel lists [DnnlExecutionProvider, DmlExecutionProvider, XnnpackExecutionProvider, CPUExecutionProvider], no WebGpuExecutionProvider`, after the WebGPU EP compiled and linked.

**Cause.** The EP is ORT's static plugin. ORT 1.31.1's `get_execution_providers.cc` lists it only under `USE_WEBGPU && !ORT_USE_EP_API_ADAPTERS`, so `get_available_providers()` can never show a plugin.

**Fix.** The gates prove the plugin's registration with an unregister and a negative control, and the rocm-check binds its session through `get_ep_devices()` ([§ ONNX Runtime WebGPU EP](windows-rocm.md#onnx-runtime-webgpu-ep-rocm-lane-spike)). `Rocm.OrtWebGpu.Tests.ps1` and `Rocm.OrtWebGpu.Check.Tests.ps1` hold both.

## ONNX GenAI: `no matching member function for call to 'emplace'` at `config.cpp`

**Symptom.** The GenAI object build stops at `src/config.cpp(3236,23)`, on `v_.snapshot_cache.emplace();`, with `requirement 'is_constructible_v<…SnapshotCache>' was not satisfied`. The driver logs `FAILED: [code=1] CMakeFiles/onnxruntime-genai-obj.dir/src/config.cpp.obj`, and the `-j1` retry fails the same way.

**Cause.** clang-cl (22.1.3 on the host, 23.1.7 in the image) rejects the zero-argument `std::optional<SnapshotCache>::emplace()` in the context of `config.h`, although `SnapshotCache` is default-constructible. A copy of the struct alone compiles, and the full header does not. The exact clang mechanism is not isolated.

**Fix.** `Install-GenaiSnapshotCachePatch` in `windows/scripts/build/Build-OnnxGenaiFromSource.ps1` rewrites that one statement to `v_.snapshot_cache = Config::Engine::DynamicBatching::SnapshotCache{};`, which builds the same value. It throws when the statement is spelled differently, so the patch cannot skip silently. Test: `windows/scripts/tests/SourceBuild.GenaiSnapshotCachePatch.Tests.ps1`.

## LiteRT-LM genrule: `python3: command not found` (exit 127)

**Symptom.** The `media-litert-built` stage stops in bazel's genrule `@@litert//ml_drift_delegate/delegate/serialization_weight_cache:generate_build_identifier` with `python3: command not found`, then `Exit 127`. The driver marks it not transient and does not retry.

**Cause.** LiteRT's BUILD runs a bare `python3` in its genrules. The genrule PATH holds the stage's CPython directory, `C:\temp\cpython\PCbuild\amd64`, but that directory contains only `python.exe`.

**Fix.** `Write-BazelPython3Shim` in `windows/scripts/build/Build-LitertLmBazel.ps1` writes `C:\bzl-tools\python3`: a `#!/bin/sh` script that `exec`s the stage's CPython with its arguments forwarded. It throws when that CPython is missing, and it runs before bazel starts. Test: `windows/scripts/tests/Build.LitertLmBazel.Tests.ps1` (mutation-checked). The test does not run a genrule; the LiteRT-LM build does.

## IREE's regenerate fails with `failed recompaction` on the cache mount

**Symptom.** The `media-tvm-built` stage stops in IREE's configure after `[1/2] Re-running CMake`: `ninja: error: failed recompaction: No such file or directory` in `_deps/nanobind-subbuild`, then `CMake step for nanobind failed: 1`. The three attempts fail the same way. Two later forms: the free-threaded twin re-configures the populated tree, and `ninja -C C:/iree-build -t restat build.ninja` prints the same line, then `CMake Generate step failed`; and in the main pass, `[1/N] Re-running CMake` cycles during the build end in `FAILED: [code=1] build.ninja`.

**Cause.** CMake 4.5 runs `ninja -t recompact` in each FetchContent subbuild after it generates. Ninja writes `.ninja_log.recompact` and renames it over `.ninja_log`. The IREE tree was the `iree-build-winamd64` cache mount, where that rename fails with `ERROR_PATH_NOT_FOUND`: the create-then-rename class in [Run-side wcifs symptoms](windows-build-lanes.md#run-side-wcifs-symptoms-process-isolation). The failing call was not observed in the subbuild. A minimal FetchContent project on the host (CMake 3.29, Ninja 1.12) does not fail. In the twin and main-pass forms the failing call is `ninja -t restat` on the main tree. Per the Ninja source, read in part, it recompacts a log once the log has grown. Not established: what starts the main-pass regeneration cycles.

**Fix.** The ninja logs moved into a fresh build root in the RUN's scratch, where renames work; only the bulk build dirs reach the cache mount, through junctions. The twin no longer empties the tree. With Python bindings, IREE's configure still passes `-DFETCHCONTENT_BASE_DIR=C:/temp/iree-deps`, so the subbuilds stay off the mount. Invariants: [FetchContent's base dir stays off the IREE cache mount](windows-build-invariants.md#fetchcontents-base-dir-stays-off-the-iree-cache-mount) and [the IREE build root keeps the ninja logs off the cache mount](windows-build-invariants.md#the-iree-build-root-keeps-the-ninja-logs-off-the-cache-mount). Tests: `SourceBuild.IreeScratch.Tests.ps1` on both hosts and the real junctions in `SourceBuild.IreeJunction.Tests.ps1` on Windows, with mutation entries in `docs/scripts/mutations.json`. Not covered: a bulk dir missing from the list fails after the build, with its name. The next chain run through the wheels is the proof.

## The TVM wheel install prints pip's dependency `ERROR:`

**Symptom.** The `media-tvm-built` stage log has `ERROR: pip's dependency resolver does not currently take into account all the packages that are installed.` Below it come `apache-tvm 0.27.0 requires ml_dtypes, which is not installed.` and the same line for numpy. The build goes on, but the log breaks the no-`ERROR:` rule.

**Cause.** `Install-TvmNativePythonWheel` installs the apache-tvm wheel with `--no-deps`. pip then checks the environment. The wheel declares numpy and ml_dtypes, and neither was installed yet. ml_dtypes came after the wheel, as a best-effort install.

**Fix.** numpy and ml_dtypes install first, as required pins, before the `--no-deps` wheel install. cloudpickle and psutil stay best-effort. Tests: `SourceBuild.TvmRuntimeDeps.Tests.ps1`. Swapping the order, or adding `-Optional`, turns it red. Invariant: [apache-tvm's runtime deps install before its wheel](windows-build-invariants.md#apache-tvms-runtime-deps-install-before-its-wheel). Not covered: the text pip prints. The test checks the call order, not the output.

## `TVM: llvm-config.exe not found on PATH`

**Symptom.** tvm stage: `TVM: llvm-config.exe not found on PATH` (#47 gate)

**Cause.** Scoop LLVM never ships llvm-config or dev libs — TVM was silently USE_LLVM=OFF (no CPU codegen). NOT a broken PATH.

**Fix.** The self-heal in `Build-TvmFromSource.ps1` builds a pinned minimal LLVM from source ([`windows-build-invariants.md`](windows-build-invariants.md#tvm-builds-its-own-minimal-llvm--do-not-simplify-it-away)). On amd64 TVM links the patched toolchain's llvm-config, so the heal runs only under `-StockLlvm` and on the rocm `TVM_ROCM=1` spike. If the gate throws, check the heal's download/SHA pin for the current `LLVM_WINDOWS_VERSION` — do NOT fall back to the official /MT dev tarball or USE_LLVM=OFF.

## `TVM ROCm spike: C:\llvm-patched\bin\llvm-config.exe has no AMDGPU target`

**Symptom.** A `-Variant rocm` run, media-tvm RUN: `TVM ROCm spike: C:\llvm-patched\bin\llvm-config.exe has no AMDGPU target (targets-built: 'AArch64 X86') -- the rocm codegen cannot emit hsaco`, thrown before TVM configures. IREE, in the same RUN, never runs.

**Cause.** Earlier, TVM built its own AMDGPU-capable LLVM only when PATH had no llvm-config, and on amd64 the patched toolchain LLVM (`AArch64;X86`) is always on PATH.

**Fix.** Fixed in `Build-TvmFromSource.ps1` (`Get-TvmLlvmChoice`): on the spike a PATH llvm-config without AMDGPU counts as absent, and TVM builds a minimal LLVM with AMDGPU ([`windows-rocm.md` § IREE and TVM](windows-rocm.md#iree-and-tvm-on-the-rocm-lane)). If the message names `C:\llvm-patched`, the choice was bypassed; if it names `C:\temp\llvm-dev\install\bin\llvm-config.exe`, the minimal build ignored its target list. `-NoRocmSpikes` is the workaround.

## `TVM: no member named 'matchIntrinsicSignature' in namespace 'llvm::Intrinsic'`

**Symptom.** amd64 TVM compiler build: `codegen_llvm.cc(1119): error: no member named 'matchIntrinsicSignature' in namespace 'llvm::Intrinsic'` plus 7 more errors on `MatchIntrinsicTypes_*`, then `ninja: build stopped`. The arm64 lane is unaffected (runtime-only, no compiler).

**Cause.** TVM 0.26's `codegen_llvm.cc` uses `llvm::Intrinsic::matchIntrinsicSignature` / `MatchIntrinsicTypes_*` which were removed or renamed in LLVM 23.1.0. The forced `LLVM_WINDOWS_VERSION` bump from 22.1.8 to 23.1.0 (scoop reshaped the artifact, #135) broke the TVM compiler's LLVM API surface. The `llvm_module.cc` `LLJITBuilderState::ObjectLinkingLayerCreator` conversion also fails (API change).

**Fix.** Fixed (#134; rebuilt green): `TVM_COMMIT` in `versions.env` pins TVM to upstream `main` (`994e0216`), which carries the `TVM_LLVM_VERSION >= 230` guards, and `Build-TvmFromSource.ps1` prefers it over `TVM_REF`. TVM v0.27.0 ships those guards (#20189), and `TVM_COMMIT` now pins that tag's commit; it stays set, because a branch named `v0.27.0` shadows the tag ([`linux-cross-builds.md`](linux-cross-builds.md#tvm-is-pinned-by-commit-not-by-tag)). The arm64 lane needs no fix — it builds runtime-only and never compiles `codegen_llvm.cc`.

## GenAI extensions clone fails while the root source is available

The 82c0d0b5 NVIDIA run passed ONNX, FFmpeg, OpenCV and
Hailo, then CMake failed to clone `microsoft/onnxruntime-extensions` with
terminal prompts disabled. Host GitHub reads returned 404 too. Recovering
the GenAI root alone does not recover this nested FetchContent dependency.
The builder now fetches the exact extensions commit from upstream deps.txt,
tries the original repository first and uses the same commit in CodeLinaro
only after clone failure. Its explicit FetchContent source keeps the normal
extensions build. Wrong or ambiguous pins and failed recursive fetches fail.
See [the source contract](windows-sources-and-smoke.md#genai-source-recovery-without-a-version-change).

## `the GIL was re-enabled, first by iree._runtime_libs._runtime` on an ARM64 device

The ARM64 bundle's free-threaded step loads every `cp3XYt` twin with the GIL off. IREE's cross twin
configured nanobind without free-threading. CMake 4.4.5's FindPython queries no interpreter on the cross
lane and sets `Python_SOABI` empty, which also hides a `-DPython_SOABI` cache value, so nanobind's
`NB_ABI` had no trailing `t`. The twin now passes `SKBUILD_SOABI`, which nanobind reads first, and fails
its configure without a `nanobind-static-*-ft` library
([windows-builds.md](consumer-image-contract.md#the-free-threaded-wheels) has the measurements).

## `Failed building wheel for iree-base-runtime`: `gcc: fatal error: no input files` on a Linux cross twin

The arm64 or riscv64 app wheelhouse links `_runtime.cpython-315t-<triple>.so` with no inputs, after the CMake
install copied `_runtime.cpython-315-<triple>.so`. It is the same CMake 4.4.5 cause as the ARM64 entry above: nanobind
kept the GIL pass's cached `NB_SUFFIX`. `_iree_free_threaded_rebuild` drops it, passes `SKBUILD_SOABI` and fails its
rebuild when `build.ninja` builds no `nanobind-static-*-ft` library.

## `no unique successful free-threaded WebGPU factory proof (riscv64)` on a proved factory

The riscv64 runtime smoke passes the native and GIL WebGPU factories, then fails the free-threaded one. Under
qemu-riscv64, ORT writes `Unknown CPU vendor` to stderr before the proof. The probe captured stderr with stdout, so
the warning headed the `FTS WEBGPU` row, and the check wants the row to start with `WEBGPU-FACTORY OK:`. The probe
now reads the proof from stdout alone and shows stderr only when the proof fails.

## `torch owns no compiled module, so its wheel is no binary build` on the riscv64 torch twin

The media stage's store check then says the twin is missing, and the twin pass logs `torch wheel lacks torch/_C*.so`.
scikit-build-core sets `Python_FIND_ABI=ANY;ANY;ANY;ON` for a `3.Xt` interpreter. CMake 4.4.5's cross FindPython
fails with any set `FIND_ABI`. torch then reports `missing components: Development.Module NumPy` and turns
`BUILD_PYTHON` off, so the wheel has no `_C`. The twin unsets both `FIND_ABI` values and fails without
`BUILD_PYTHON:BOOL=ON` in the CMake cache.

## `onnxinference` exits `0xC0000005` on an ARM64 device

`Program "gst-launch-1.0.exe" ended with non-zero exit code: -1073741819`, 0.1 s into the bundle
gate's onnxinference step, while the DirectML MatMul step runs the same chain ORT from Python. A
native exit used to throw before the gate kept the output. `Assert-GstOnnxInferenceRun` now
keeps it and, on a failure, reruns the frames without `onnxinference`, the full pipeline with
`ORC_CODE=backup` and with `GST_DEBUG=onnx*:6`, so the next device run names the failing
element. The cause is open until that run.

## QNN configure loses a completed CUDA build to a transient protoc download

**Symptom.** NVIDIA ARM64 media run `20261109-002505-d3b3c0b7` completed the preceding CUDA
compilation, then QNN `--update` failed downloading `protoc-21.12-linux-x86_64.zip` with GitHub
HTTP 504. The QAIRT zip had passed its SHA256 check. The shared GPU RUN failed, so this produced
no final ARM64 media image, runtime wrapper or acceptance receipt.

**Fix.** `qnnep_configure` uses the existing retry helper for three attempts with ten-second delays.
It preserves every attempt in the tee log and returns the last raw configure status after exhaustion;
headers and compilation remain unreachable on failure. The compile command runs once. The fork's
dependency hashes remain authoritative; an unrelated host `protoc` cannot replace its pinned version.
`test-qnn-plugin-ep.sh` and eight mutations prove the command boundaries, logs, limits and failures.
These fixtures execute fake tools, with no CMake, download, image rebuild or device inference.
The canonical failed-build cache salvage runs before a new chain; its completion does not repair
the failed RUN. See [the QNN build](qnn-linux.md#the-plugin-ep) for its fresh-worktree requirement.

## The wrapper requires an in-tree GPU provider after the plugin move

**Symptom.** `ONNX Runtime does NOT have MIGraphXExecutionProvider!` in the Torch wrapper after the
ROCm media and Android stages pass, or a TensorRT availability assertion names `TensorrtExecutionProvider`.
Seen in ROCm run `20261108-161535-562db2ce`; the concurrent package smoke passed, but no new wrapper existed.

**Cause.** `verify_project_environment` still checked the removed in-tree providers. The AMD venv now uses
the CPU ORT wheel and a separate plugin. Registering that plugin is not a GPU-less replacement: its factory
calls `hipGetDeviceCount` and fails with HIP error 100 when the build container has no GPU.

**Fix.** `verify_ort_plugin_library` loads the selected plugin with `ctypes.CDLL` and requires
`CreateEpFactories` and `ReleaseEpFactory`; the Torch HIP/CUDA checks remain. The fixture suite
`test-app-venv-plugin-eps.sh` rejects missing or invalid modules, missing exports and invalid roots, and
exercises both selected call sites with no in-tree provider. This proves loading and exports, not
registration or inference. After the active chain finishes, rerun ROCm from `runtime`; manifest-only
promotion cannot repair a run that produced no new wrapper.

## A plugin module with both exports fails its export check

**Symptom.** `ERROR: …/libonnxruntime_ep_tensorrt.so does not export CreateEpFactories` (and
`ReleaseEpFactory`) from `plugin_ep_exports_ok` or the verify stage, while `readelf --dyn-syms`
on the same file lists both. The MIGraphX and QNN plugins pass the same check.

**Cause.** `readelf … | grep -qE ' CreateEpFactories…$'` under `set -o pipefail`. `grep -q` exits at
its first match; `readelf` is still writing the rest of ~4000 dynamic symbols into a closed pipe,
dies of SIGPIPE (141), and `pipefail` makes the pipeline fail. The small plugins have a few hundred
symbols, so `readelf` finishes before `grep` closes the pipe and the trap never fires (shell safety
class 2, the `printf | grep -q` form).

**Fix.** `plugin_ep_module_has_export` (`plugin-ep-exports.sh`, the one probe the plugin builds and the verify stage share) reads the whole table:
`grep -E … >/dev/null`, never `grep -q`. The suites hold it with a `readelf` stand-in that names the
first export early and then writes 200 000 lines; the recipes `onnx-ep-amdgpu.exports-grep-reads-whole-table`
and `onnx-ep-tensorrt.verify-exports-grep-reads-whole-table` prove the stand-in bites.

## A ROCm Python bundle stops on `capi/libmigraphx-ep.so: libonnxruntime.so.1`

**Symptom.** The `== ELF closure` step of `python-app-bundle.sh` in `:latest-rocm` ends with
`ERROR: 1 library reference(s) resolve neither inside the bundle nor to the system allowlist:`
and `runtime/lib/python3.15/site-packages/onnxruntime/capi/libmigraphx-ep.so: libonnxruntime.so.1`.
Or G6 reports `UNRESOLVED … libmigraphx-ep.so -- no libonnxruntime.so.1 on its ld.so search path`.

**Cause.** AMD's plugin names `libonnxruntime.so.1` in `DT_NEEDED`, but the wheel's core sits in
`capi` under its full version. The module is `--protect`ed (byte for byte the image's), so the
closure may not patch an `$ORIGIN` RUNPATH into it, and its own RUNPATH names image paths, which are
dead on the target. Nothing in the bundle answered the name.

**Fix.** The builder copies the chain's CPU core to `capi/libonnxruntime.so.1`, checks its sha256, and
states `capi` as the launchers' library path to the closure, `bundle-loader.sh` and G6
([python-app-bundles.md](python-app-bundles.md#linux-gpu-bundles)). Never patch the module, never
`--allow-unresolved` the core, never exempt the census finding. A hub pin older than that fix
keeps failing here; bump it.

## TVM imports but pip reports apache-tvm-ffi 0.1.dev1 below its requirement

A tagless vendored checkout can make setuptools-scm label the pinned release as
a development version. On Windows, use the shared FFI source-version selector
and the distribution-specific SCM override for both the GIL install and twin
build. Do not substitute a PyPI binary or merely suppress the warning. Require
the installed/archive metadata gate as well as the existing imports.
[Details and proof limits](windows-build-resources.md#tvm-ffi-wheel-versions-in-tagless-checkouts).
