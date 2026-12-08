<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Other failures: GPU, toolchain, CI and cache

Part of [Failure modes](failure-modes.md): the GPU, toolchain, CI and cache notes.

## Forgejo mirror refuses a history: `gitmodulesUrl: disallowed submodule url`

A migration or a fetch fails, and git reports `gitmodulesUrl: disallowed submodule url` for a `.gitmodules` URL. In BeschleunigerBallett the URL is `https://github.com:gabime/spdlog.git`, a colon where the slash belongs, in an old version of the file. GitHub accepts that history. A setting in the git configuration does not lift the check, because Forgejo passes its own options on each call. See [forgejo-local-mirror.md](forgejo-local-mirror.md#why-git-runs-through-a-shim).

## Rootless container cannot write a bind mount: `Permission denied`

A container process started with a fixed uid, such as `--user 1000:1000`, fails with `Permission denied` when it writes to a host directory. Your user owns that directory, and the container uid maps to another host uid. Run the step as `--user root`, which maps to your user. See [linux-host-setup.md](linux-host-setup.md#b3d-running-containers-rootless-what-breaks).

## OpenCV CUDA configure: `CUDA_CUDA_LIBRARY (ADVANCED)` linked by `opencv_cudacodec` is NOTFOUND

`CMake Generate step failed` in the nvidia Media OpenCV step, with `CUDA_CUDA_LIBRARY` NOTFOUND even though the
argument list carries `-DCUDA_CUDA_LIBRARY=…/stubs/libcuda.so`, means the classic FindCUDA dropped the stub. A
`-DCUDA_TOOLKIT_ROOT_DIR` on a first configure differs from FindCUDA's unset internal marker, so it clears its library
cache entries, and the build has no driver `libcuda` to find instead. Name the root through the `CUDA_TOOLKIT_ROOT`
environment variable, as `opencv-cuda-cache.sh` does
([OpenCV classic FindCUDA](build-cache-tiers.md#nvcc--hipcc)).

## A download by artifact ID right after its upload finds the run's other artifacts

`Unable to download artifact(s): None of the provided artifact IDs were found`, after `Found N artifact(s)`, in the
`actions/download-artifact` step that follows the `upload-artifact` which produced the ID, means the run's artifact
listing had not caught up with the finalized upload. A ~320 MB AccelerANTgine GPU archive missed it in two of three
runs, so a job rerun helps only sometimes. Wait before such a download in the same job (AccelerANTgine's
`linux-gpu-candidate.yml` waits 90 s), or download in a later job; the check after it must still fail on a missing
archive, so never add `continue-on-error`.

## ONNX Runtime clone asks for a GitHub username

`fatal: could not read Username for 'https://github.com': No such device or address` while
cloning ONNX Runtime, GenAI or onnxruntime-extensions means GitHub answers 404 for the
repository; an anonymous clone of a missing repository asks for credentials. Since about
2026-11-17 Microsoft's three repositories are offline. Do not add credentials or retry. The
Media and Android fetch now verify the pinned commit and fall back to fork networks
([source pins](onnxruntime-single-source.md#source-pins-and-fork-fallback)); `[ort-source]`
lines name the source that served each commit. A refusal naming a stale pin means a version
bump needs a new commit in `source-pins.txt`.

## Consumer pattern limits flag the native plugin header's status helper

The conservative `throwing_filesystem_calls` consumer scan can flag the file-status overload
of `std::filesystem::is_symlink(entry)` in an exact imported native header. The queried
`entry` is already a `file_status`; the canonical fallback compares its type directly and
retains the distinction between absent optional modules and dangling bundle links. Update
the exact Hub pin and mirror together, preserving the consumer's zero budget and scan scope.
The native policy and broken-link controls check resolution; no GPU or package proof follows.

## Workflow lint identifies an independent source copy as editor

**Symptom.** Full preflight rejects repository `editor` as undeclared in
`.github/consumers.json`, while the original checkout has the expected repository name.

**Cause.** A local independent clone replaces its origin with the source checkout's
filesystem path. Copying that Git metadata into isolated preflight makes workflow
selection use the directory basename instead of the original repository identity.

**Fix.** Prepare a fresh copy with `preserve-consumer-sources.py`, which retains
configured origin URLs and their order after cloning from local objects. Inspect
the copied origin before replaying workflow checks. Existing copies keep their
recorded metadata; original receipts remain unchanged. Origin metadata does not
authenticate the source or establish workflow acceptance. See
[working consumer sources](local-proof-workflows.md#working-consumer-sources).

## Torch stage: `verify_ort_profile.py is missing ... check out the hub submodule before building`

**Symptom.** `uv sync` of the app fails in `Dockerfile.torch` with that message from OrchestrANT's
`setup.py` (2026-11-24, Windows amd64).

**Cause.** Since OrchestrANT `3abd84e` (hub CON288/CON289) its build copies hub modules from
`third_party/ANTfrastructure`; the torch stage cloned the app without submodules.

**Fix.** `New-TorchAppCheckout` runs `submodule update --init --depth 1 third_party/ANTfrastructure`
after the checkout, without `--recursive`; `TorchApp.Checkout.Tests.ps1` holds it. The Linux
lane's `fetch_app_tree` (`assemble-torch-app.sh`) clones the same way.

## Local Docker-loaded GPU image does not resolve by repository@digest

**Symptom.** The 2026-11-14 GPU4 image is loaded and visible under its local tag,
but `nerdctl run` or `image inspect` on its reported repository@manifest fails
resolution. Inspection of its config ID as an image selector also fails.

**Cause.** The installed local engine resolves this Docker-loaded image by its
immutable manifest ID. A reported RepoDigest does not establish a registered
digest-qualified local image name, and the inspected config ID is another digest.

**Fix.** Query the local tag, validate its unique manifest and config, then
independently inspect the manifest ID and require both identities to match before
passing that ID to the bounded native GPU export. Keep failures fatal. The real
read-only selector replay on GPU4 passes and its command fixtures refuse wrong
cardinality/config/manifest and failed lookups. Native export bytes, SDK ancestry
and disk admission remain separate; Media retains repository@digest together with
its native context. Selector resolution proves neither a completed export nor
runtime loading, full licences or hardware inference. See [the versioned handoff](local-proof-workflows.md#native-gpu-to-media-handoff).

## MIGraphX core cannot find ROCm SQLite

**Symptom.** Ordinary GPU4 completes and loads its local image, but a real cold
`ctypes.CDLL` of its source core fails with `librocm_sysdeps_sqlite3.so` missing.

**Cause.** The core's actual ELF NEEDED entry names the vendor soname. Its file
exists under `/opt/rocm/core-10.1/lib/rocm_sysdeps/lib`, while the shared publisher
only discovers HIP/MIGraphX directories. The loader cache lists distro SQLite
under a different soname; the source backend needs the recorded vendor library.

**Fix.** Discover the exact SQLite soname through the shared publisher, preserve
source-first ordering and ASAN exclusion, publish the complete configuration and
run `ldconfig`. The normal producer must then load all seven installed source
entry libraries, checking containment and recorded hashes before success.
The new gate fails on the unchanged image and passes in a disposable corrected
publisher replay, including two independent cold source-library mappings.
Keep the original failure, maps, statuses and checked container absence. This
replay does not accept the original image. Exact repaired source `8c4e13b0` now
passes its complete 6,246-mutation/42-group preflight with sealed cleanup and
independent absence; an ordinary rebuild, full licences and final consumers
remain required. The next build still needs fresh unchanged 180-GiB admission. See [the gate's scope](linux-accelerator-images.md#source-backend-entry-library-loads).

## MIGraphX install refused: Repeated normalized install path

The ordinary ROCm GPU3 run on 2026-11-14 completed all rocMLIR and MIGraphX
backend build targets, installed them, then failed `stage-backend-install.py`
with `MIGraphX install refused: Repeated normalized install path`. CMake can
record one exact installed filename more than once; that is not a second payload.
Coalesce exact manifest rows while retaining normalized-alias, complete-tree,
nonempty-file, contained-symlink, native-ELF and original-notice checks.

This installation also puts private core/frontend/target libraries under
`lib/migraphx/lib`, beside public libraries in `lib`. Require every selected
library exactly once across those two directories and retain both directories
before distro paths in the GPU/runtime environment and shared `000-rocm.conf`.
The fixtures cover those layouts and failure controls, not actual loader ABI,
complete binary licence closure or GPU inference. A fresh ordinary GPU build and
the subsequent Media/runtime and finished-consumer proofs remain required.

## Compiler planner refuses a fourth OCI transport delta

The default compiler-plan profile accepts only the original three LLVM changes.
A source tree that also carries the reviewed OCI seeding transport therefore
refuses that legacy input boundary. Use the explicit [native-AMDGPU planning
profile](local-proof-workflows.md#native-amdgpu-compiler-planning), which checks
the fixed transport ancestor and records all four deltas. Keep the original
input reference and failed attempt; a refreshed control hash alone cannot
turn that additional change into an unchanged input or establish a cache hit.

## Early HIP compilation succeeds but ELF inspection fails

The device-only driver can emit a `__CLANG_OFFLOAD_BUNDLE__` container even when
compilation returns zero. The required probe requests `--no-gpu-bundle-output`
and rejects non-ELF bytes with an explicit diagnostic before preserving a
passed object. Keep the failed build and original compiler streams. A
header-free output-format control is not a normal ROCm compatibility proof.
The [reviewed alternate GPU source](local-proof-workflows.md#ordinary-sdk-and-gpu-stage-launch)
can apply only this exact probe repair while retaining a qualified SDK; it
requires a new complete source proof and never changes a running producer.

## Linux HIP rejects amdgpu-internalize-symbols

When the own source Clang reports `Unknown command line argument
'-amdgpu-internalize-symbols'` at the first MIGraphX HIP object, inspect its
`llvm-config --targets-built`. The ordinary build on 2026-11-14 had only the
three CPU backends. Native LLVM must include AMDGPU; preserve the own pinned
compiler and rebuild/qualify the compiler, SDK and GPU stages. The required
[early HIP check](linux-accelerator-images.md#early-hip-device-compiler-check)
now compiles a device object before the expensive source dependencies. Backend
metadata and successful rocMLIR/CMake checks do not prove actual HIP codegen or
GPU inference. Keep raw failed-build and cache evidence.

## Live configure snapshot refuses changing inputs

Use the actual normal GPU invocation, matching live build-image or outer RUN PID and its private relative build directory. Missing, linked, oversized or changed inputs, a reused output or a changed process start fail before a passed observation. Preserve partial evidence and choose a fresh output for a later attempt. The producer is never repaired or paused by this reader. See [live configure snapshots](local-proof-workflows.md#live-configure-snapshots).

## Unchanged compiler inputs still rebuild after changing the local cache namespace

A new image repository or `BUILDKIT_CACHE_DIR` selects a different stage-cache path. Byte-identical GNU mounts establish only equal input boundaries; without the old index in that path the normal driver emits no local `--cache-from`. Preserve a completed producer's cache with [the versioned transfer helper](local-proof-workflows.md#local-buildkit-cache-transfer), select the actual driver path and retain a dry run proving that import before starting the next build. Hard-link only immutable blobs and copy mutable metadata separately. Do not edit a live plan or cache export, restart a running producer for hits, or report source equality as an observed cache hit.

## Cache diagnostic fixture inherits the capture socket

The compiler-cache report fixture can fail under the normal command capturer because
`SCCACHE_SERVER_UDS` already points at that command's private socket. The production helper
correctly honors the caller, while the fixture expects an automatically selected default.
Clear socket and port only in the fixture's automatic-address child, with deliberately
inherited values as a control. A separate explicit-socket case must retain the chosen
address in the diagnostic. Keep the real parent capture socket and its statistics intact.
Pass controlled values as arguments and export them directly inside the fixture child.
Temporary assignments before a function call can expose the outer binding again when unset.
The fixture and mutation prove this isolation; they do not start a real cache server.

## Live compiler-cache reader rejects a changed log inode

The bounded reader refuses a missing, linked, oversized or replaced `sccache.log`. Keep that failure and inspect the original producer; do not create or replace its log to obtain a receipt. A normal MIGraphX RUN uses the explicit MIGraphX reader profile and actual build-image PID, rather than a compiler label. A partial timeout cannot prove complete retention. See [live cache log retention](local-proof-workflows.md#live-cache-log-retention).

## Ordinary GPU launch refuses its SDK parent

`Actual SDK OCI required`, `SDK qualification identity differs` or `Compiler descriptors or diffIDs differ` comes from the versioned normal GPU admission driver. Supply the stopped native SDK OCI receipt and its original SDK invocation, with the same clean, fully checked source. The driver rehashes both layouts and revalidates the independent SDK qualification and local engine identity before the ordinary AMD Dockerfile starts. A compiler-only receipt, changed alias, metadata-only match or component probe cannot satisfy this boundary. See [ordinary stage launch](local-proof-workflows.md#ordinary-sdk-and-gpu-stage-launch).

**Start from the error message.** Every entry below is keyed by what you
actually see, then names the cause and the fix. All of them were hit live in
this repo; the dates are when.

Two neighbours, so you land on the right page:

- **A rule you must not break** while editing the Windows chain →
  [`windows-build-invariants.md`](windows-build-invariants.md).
- **A host that was never set up correctly** (rather than one that broke) →
  [`windows-host-setup.md`](windows-host-setup.md) for Windows,
  [`linux-host-setup.md`](linux-host-setup.md) for Linux.

> Several rows here point at *deeper* write-ups in
> [`windows-builds.md`](windows-builds.md) and its sibling pages. This page is
> the triage index: enough to recognise the failure and act, with a link when
> the full history matters.

## cuDNN link/run skips despite installed SDK files

The NVIDIA smoke at `adea396e` printed three unset-variable errors for
`$cudnnHeaders`, `$cudnnLibs` and `$cudnnDlls`, then skipped the host API
control while reporting 318 passed/0 failed/3 skipped. The broad artifact
checks passed, but their helper returns assertions, not file lists. Resolve
the exact main files directly with `Find-FirstTreeFile` and fail on missing
inputs. `cudnnGetVersion` needs no GPU, so absent container GPU access does
not justify this skip. See [the smoke contract](windows-builds.md#smoke-testing).

## Doc-link mutation baselines fail when host TMPDIR sits under repository logs

The fixtures that deliberately contain no Git metadata still let Git discover a
parent checkout. With host TMPDIR under this repository's ignored logs, the
2026-11-13 normal hook reported stale pointer rows and a mismatched scan floor;
the isolated image source proof passed. This is a real invalid fixture baseline,
not a mutation bite.

Run host test jobs with a fresh on-disk TMPDIR outside all Git checkouts, such as
a task-specific directory under ~/.cache. The identical staged patch and normal
hooks then pass all affected mutations. Retain the earlier failure; do not skip
the test, narrow the gate or change global Git configuration.

## probe-sccache reports NOCACHE despite recorded cache hits and misses

The older activity sampler added every row containing cache hits or writes,
including hit percentages, timing averages, error counts and per-language
subtotals. A falling hit percentage could outweigh a successful cacheable miss
and report no activity. The isolated 2026-11-13 base probe retained four actual
compiles, two hits and two misses alongside that contradictory advisory.

Count only aggregate integer executed-request, hit and write rows. Independent
fixtures preserve the original failure and reject percentages, fractional
values, timings, subtotals and errors as activity. Retain raw stats failures.
The fixture is not a real compiler-cache or image acceptance receipt; repeat the
actual probe and check its container against the expected image.

## A compiling RUN fails with `sccache-s3-check| FAIL`

**Symptom.** A Linux RUN fails at its last command, `sccache-s3-level.sh drain`, or a Windows
source build throws from `Complete-SccacheServerSession`, after its compiles succeeded:
`sccache-s3-check| FAIL: <reason> (KATAGLYPHIS_SCCACHE_S3_ENFORCE=0 turns this into a warning)`.

**Cause.** The RUN was given the shared S3 level, compiled, and did not use it. The reason names
how. `AccessDenied` after `did not start with it` is a wrong or revoked key. `cannot chain levels`
is sccache older than 0.18, or no `SCCACHE_SERVER_UDS`. The other reasons: stats without levels,
stats that do not parse, a silent level 1, or failed S3 writes. Before, each only warned.

**Fix.** Read the reason and the `sccache-log|` or `sccache-drain|` lines above it. Fix a key on
the host, an old sccache by its pin in `versions.env`, failed writes at the bucket. To build while
the bucket is broken, set `KATAGLYPHIS_SCCACHE_S3_ENFORCE=0`. A Linux RUN reads it as a line of the
host's `sccache-s3.env` secret. The Windows BuildKit driver reads it as a host setting and hands it
to every sccache RUN as a secret. Never delete the drain or the session call to get past it.
See [build-cache-tiers.md § The S3 level check](build-cache-tiers.md#the-s3-level-check).

## A retained Linux image inspects successfully, but the parser unit says image not available

The retained ROCm image in the 2026-11-12 parser build was inspectable through
its local tag, RepoDigest and config ID. The RepoDigest and prefixed config-ID
spellings nevertheless failed at `nerdctl run --pull never` before a container
started; both failed units and successful cleanup receipts are retained.

The existing local tag started the same image. Inspect that tag first, record
its expected manifest/config identity, then compare the actual container's
`Image` field with the expected manifest. The successful parser runs passed
that comparison. This local reference-resolution observation does not permit
accepting an unrelated image or treating a running component as final image
acceptance.

## Media finalization requires a WebGPU receipt for a skipped GPU build

**Symptom.** The default-amd64 media solve reaches `finalize-media.sh`, then reports
`onnxruntime-gpu/ort-webgpu-build.json` missing while checking an empty wheel manifest.

**Cause.** The optional GPU build was skipped, but its pre-created wheel directories
still produced empty GIL/FT census files. Delivery treated those placeholders as
evidence of a built prefix. Seen 2026-11-11; the first solve remains failed.

**Fix.** The shared delivery API recognizes only directories and empty top-level
census files as an unbuilt prefix, without creating a receipt. Payloads, unknown
files, nested census files, existing receipts and symlinks still require valid proof.
The actual check/follow fixture covers both interpreter stores and refuses damaged
built prefixes. [WebGPU delivery](linux-accelerator-images.md#native-webgpu-static-plugin)
describes the boundary; a successful fixture is not final-image acceptance.

## A native child returns ECHILD while running under Dart

**Symptom.** A Rust child runner succeeds alone but loses the native child's exit status when
called through Dart FFI. On 2026-11-11, the actual Dart3.13.7/Rust1.99.1 Linux probe lost all
64 statuses; its required-success invocation exited1. A separate failure-control invocation
reproduced the same64 ECHILD errors. In the final matrix the idle-reaper control retained all64
statuses, while the active reaper again lost all64. None exercised HIP or a finished app.

**Cause.** Dart's Linux process handler calls process-wide `wait`, so an active Dart process
reaper can collect children created by native libraries too. See the
[upstream handler](https://github.com/dart-lang/sdk/blob/main/runtime/bin/process_linux.cc).
Waiting for one PID in Rust does not reserve that status against another thread's wait.

**Action.** Keep the generic `shared/rust/bounded_process.rs` limited to callers that own
child reaping. The prepared `isolated_helper.rs` instead carries `isolated_helper.c` and `.h`:
a control-only supervisor reaps the fresh executable worker and sends its raw status through
a private pipe. It accepts an externally reaped supervisor only after the complete validated
worker packet and EOF; the parent never signals a supervisor's numeric PID. Both parent-death
guards, descriptor isolation, exec errno and timeout kill/reap remain required. HIP still starts
only after worker `execve` and retains normal process teardown. Kernel-blocked waits still need
an owning unit bound. Native fake-HIP fixtures now run the canonical executable through this
transport with ASan/LSan: eight cleanup/error/argument paths preserve their expected exits,
and the intentional17-byte leak must emit its real report and exit86 after normal teardown.
A separate compiled early-exit86 fixture is refused despite matching raw statuses. The local
default seccomp profile passes this real probe; no generic isolation opt-out is required.
These are fake ABI cases,
not a real driver or GPU. Cargo wiring and finished-package/hardware acceptance remain open.

Repeat with `bash linux/scripts/probe-rust-child-under-dart.sh NEW_OUTPUT`. Default mode now
checks the prepared transport and requires observed external supervisor reaping with all64
successful workers, plus raw exit/signal/timeout/exec-error controls. `--expect-status-loss`
selects the original runner and records its failure only; `--idle-reaper` isolates the active
Dart child. The later native-worker matrix retains64 statuses with34 observed external reaps,
while the original control loses64. All raw status/timeout/exec and fake-HIP controls run
before the Dart child is stopped; their30-second probe bound is below its60-second natural
lifetime. An earlier probe ran the raw controls after Dart cleanup, so its active-reaper
coverage applied only to the64 ownership calls. Preserve that scope correction with its proof. Run inside a bounded owned-container unit with independent
cleanup; none of these source fixtures establishes GPU, package or installed-bridge acceptance.

**Concurrent supervisor startup.** Initial `_Fork` supervisors left some workers waiting on
libc futexes until timeout in the16-caller test. Eager symbol binding did not fix it. Ordinary
`fork` for the initial supervisor restores the required libc state and passes the same test;
only its single-threaded control process uses `_Fork` for the immediate worker exec. The
[glibc process contract](https://sourceware.org/glibc/manual/latest/html_node/Creating-a-Process.html)
explains the different state repair. The observed waits are consistent with inherited abort-lock
readers before `sigaction(SIGABRT)`, as suggested by glibc's
[signal wrapper](https://github.com/bminor/glibc/blob/master/signal/sigaction.c) and
[abort lock](https://github.com/bminor/glibc/blob/master/stdlib/abort.c); the fixture does not
identify a libc build-specific source line. Preserve the failed sources and process snapshots.

## systemd expands a Bash array before starting a detector

**Symptom.** A user unit exits127 with `env: '': No such file or directory`; its journal reports
`Invalid environment variable name evaluates to an empty string: DETECTOR_EVIDENCE_CLEAN[@]`.

**Cause.** systemd expands variables in command arguments before `bash -c` sees the quoted array.
The detector never starts, even though the host shell passed the intended arguments.

**Fix.** Pass `systemd-run --expand-environment=no` for literal shell expressions. Keep the
failed unit and log; use a new unit and output directory for the corrected attempt. Seen 2026-11-11;
the corrected native CPU detector completed both runs and its per-run operator profile passed.

## A timed-out container starter leaves the detector running

**Symptom.** The native DEIM GPU user unit reached its 900-second RuntimeMax, reported `Result=timeout`
and `MainPID=0`, but its exact container and detector process continued. Neither detections nor a
complete profile had been written. Seen 2026-11-11; this failed source probe proves no GPU parity.

**Cause.** The engine placed its payload outside the nerdctl starter's systemd unit. Terminating
the starter therefore did not terminate the container, even though the unit was terminal.

**Recovery.** Verify the saved CID against the owned container, stop that exact container, then
check exited/PID0 and disappearance of the recorded host processes. Preserve the stopped failed
container, cache, unit and logs for analysis. Do not restart based only on an observation timeout.
Before another long probe, install `cleanup-owned-containers.py` as the unit's independent
`ExecStopPost` hook, using the invocation's fresh label/token and CID file. It shares ownership
checks with `run-isolated-preflight.py`, verifies absence or stopped/PID0 and can retain a failed
filesystem. A unit bound alone is insufficient; real GPU inference still requires separate proof.
See [preserved tools](code-quality-tooling.md#preserved-local-proof-workflows).

## ARM64 onnxinference crashes after requesting an unavailable ORT API

Device run42521429496 at d63c982d reported API31 requested, ORT1.17.1/API17 loaded
and exit0xC0000005; the same frames without onnxinference passed. The exported ZIP
had no chain `onnxruntime.dll` beside `gst-launch-1.0.exe`. Windows searches the
system directory before PATH ([loader order](https://learn.microsoft.com/en-us/windows/win32/dlls/dynamic-link-library-search-order)),
so a PATH-only bundle can select the client's Windows ML copy. Export now uses
the shared chain-staging helper to put the core, bridge and DirectML beside the
executables in the ZIP, without changing the source image. Existing paths refuse
duplicate archive members. See [device verification](windows-cross-builds.md#verification).
ZIP/PE fixtures prove transport; the real device run must still prove execution.
The later cb2b8db6 device run42525202720 passes onnxinference; its sole remaining
failure is the older published IREE twin. Use the digest acceptance input in
`windows-arm64.yml` to grade a newly built image before changing the public tag.

## ARM64 CTest discovery ends with `LeakSanitizer has encountered a fatal error`

The 2026-11-10 NVIDIA ARM consumer attempt finished its C++ build, then
`commitTestSuite --gtest_list_tests` listed tests and exited 1 under qemu-user.
CTest returned 8 before executing tests; its 300-second discovery timeout did not
expire. The failed receipt and log are retained under
`logs/image-acceptance/20261110-013045-b0a6f8cb-arm64/`.
LSan needs ptrace, which this emulation route cannot provide; see the
[sanitizer scope](cross-build-verification.md#the-native-gcc-ships-libsanitizer) and
[upstream report](https://github.com/google/sanitizers/issues/1413).
Run the unchanged consumer plan on a compatible ARM execution host.
Disabling leak detection changes coverage and cannot establish the original acceptance.
The image compiler battery's explicit emulation skip does not excuse a failed consumer.

## TensorRT protobuf compiler-option scope is not verified

The full NVIDIA run at `6737933a` completed ONNX CUDA compilation, both wheels
and QNN staging, then stopped before TensorRT configuration. The scope gate
correctly found unprotected protobuf warning arguments. The old `[^)]*` block
matcher ended at the closing parenthesis in the `/wd4334` comment, leaving later
options outside the rewrite. Simplified fixtures had missed that input shape.

The repair consumes complete line comments before matching a command's closing
parenthesis, preserves their text and ignores commented command examples. It
validates all four blocks and every argument before the shared patch API writes
the file; rejected input remains unchanged. Fixtures cover LF/CRLF, later flags,
mixed arguments and comments. Twelve affected mutations bite, and the actual
SHA-pinned protobuf 21.12 input plus a native RC/C++ control pass. These controls
do not prove the complete TensorRT plugin, the CUDA repeat or GPU inference.
See [the plugin lane](windows-cross-builds.md#the-cuda-and-tensorrt-plugin-eps).

## ARM64 TensorRT nvcc rejects `--target=aarch64-linux-gnu`

Linux run `20261109-102131-e69f48d7` selected target CXX but published CUDAHOSTCXX
from native g++ first. CMake 4.4.5 prefers that environment setting over the later
host-compiler define. Call target setup before `cuda_cross_load`, and stop on
setup failure. Real compiler controls reproduce the old failure and fixed
AArch64 output; the [plugin build](linux-accelerator-images.md#the-plugin-tensorrt-ep)
still needs its full image and consumer proofs.

## MIGraphX sessions fail ASan with `new-delete-type-mismatch`

**Symptom.** Session destruction reports `ReleaseNodeComputeInfos` deleting a 40-byte allocation
as the 32-byte `OrtNodeComputeInfo` C base. A normal, unsanitized inference can appear successful.

**Cause.** The pinned plugin allocates two derived node types and deletes their nonvirtual C
base. A private virtual owner fixes typed destruction, but its C base moves: callbacks must
adjust that base pointer before entering the upstream reinterpret-cast macros.

**Fix.** Rebuild the plugin with `001-node-compute-info-lifetime.patch`; keep all six adjusting
callback casts and ASan's allocation/type checks. The source patch suite includes the original
failure as a mandatory control. Existing modules and accepted image receipts do not acquire
this fix from a source edit; verify the newly built module and later media/consumer artifacts.
See [node ownership](linux-accelerator-images.md#node-compute-info-ownership).

## MIGraphX factory teardown leaks its kernel registry

**Symptom.** The rebuilt node cleanup passes, but a real ASan probe still reports 1470 bytes
in 15 allocations associated with the registry and its two copy kernels.

**Cause.** The pinned factory retains a raw `OrtKernelRegistry*` after successful creation,
without releasing its ownership when the factory dies.

**Fix.** Apply `002-kernel-registry-lifetime.patch` after the node patch. Keep the owned registry
after the data-transfer member and protect creation with the same mutex on every caller.
The compiled source fixture requires an original LeakSanitizer failure, clean fixed teardown,
a successful retry after a failed creation and one registry for concurrent callers. Real
module/consumer execution must pass separately, with leak detection enabled.
See [registry ownership](linux-accelerator-images.md#kernel-registry-ownership).

## CUDA sccache repeats report `multiple input files`

ORT's separated `SHELL:--std c++20` reaches the pinned parser as another input.
Keep both source branches joined through `003-cuda-standard-sccache.patch` and
retain the source-drift postcondition. A private real replay proves the old
refusal and 12 corrected subcompilation hits; one internal step stays uncached.
See [cache measurements and limits](build-cache-tiers.md#nvcc--hipcc).

## The rocm torch sees the GPU, then fails with `hipErrorInvalidImage`

download.pytorch.org's `rocm7.x` torch brought its own ROCm (`rocm-sdk` in the venv)
and no gfx1036 kernels, so the iGPU enumerated and every kernel launch failed. The
torch is now the chain's build against `/opt/rocm` for `ROCM_GFX_TARGETS`.
`assert_rocm_torch` fails a torch whose arch list misses a target or that loads a
ROCm from outside `/opt/rocm`. See
[the one-ROCm rule](linux-accelerator-images.md#the-rocm-image-ships-one-rocm-ours).

## A cross-built plugin passes closure despite `ldd: not a dynamic executable`

The old helper only searched stdout for `not found`, discarding ldd's failed
status and stderr. A native ldd cannot grade the ARM64 TensorRT module.
Retain inspector failures and use the target loader under bounded QEMU with
the explicit chain and SDK search paths. This lists dependencies without
initializing the plugin; see [the closure scope](linux-accelerator-images.md#the-plugin-tensorrt-ep).

## TensorRT plugin reports throws with exceptions disabled

The full Windows NVIDIA run at `93019e36` compiled protobuf's resources, then
clang-cl rejected the TensorRT plugin's C++ sources with `cannot use 'throw'
with exceptions disabled`. Its actual compile command had no `/EHsc`.
`Get-OrtPluginEpCmakeArgs` replaced `CMAKE_CXX_FLAGS` with warning options and
dropped the platform exception default. Keep `/EHsc` in the shared C++ policy
so the ORT C++ API retains its throwing semantics. Argument fixtures cover the
forwarded policy; a complete plugin build and GPU execution need separate proof.
See [the plugin lane](windows-cross-builds.md#the-cuda-and-tensorrt-plugin-eps).

## Compiler planner rejects llvm-gnu-unique

An older planner reports an invalid profile choice or expects the earlier
expensive-input report shape. Use the versioned GNU_UNIQUE planner and its
complete companion closure. It reads compiler6's preserved comparison and
refuses a different source or any extra input; changing the old reference or
falling back to an earlier profile cannot admit the new repair.
See [the exact compiler profile](local-proof-workflows.md#gnu_unique-compiler-planning).

## The docs lock check asks for setuptools

**Symptom.** `docs/uv.lock is missing or stale`, right after `Failed to build sphinx-kataglyphis-theme`,
`No solution found when resolving: setuptools>=83.0.0` and `the network was disabled`.

**Cause.** No setuptools bound is at fault, and the image's own setuptools already meets it. uv reads a
dynamic-version theme's dependencies from `pyproject.toml` and builds nothing, provided the lock records no
version. A lock that disagrees (`version = "0.1.0"` left from a static-version pin) makes uv build the theme to
find out, and an isolated build offline has no setuptools to download. `check_docs_lock` names that disagreement.

**Fix.** `uv lock --project docs` and commit the one-line change with the gitlink that caused it. Do not add
`--no-build-isolation` or lower the theme's bound: the check would still read the lock as stale.

### Consumer-hook empty-directory cases inherit a parent repository

`test-consumer-hooks.sh` can fail its three final "not a git checkout" assertions
when TMPDIR belongs to a real checkout. Git walks from the empty fixture to that
ancestor and runs the gates instead of refusing the missing repository.

The suite now initializes an owned parent repository and exports a discovery
ceiling using Git's canonical root spelling. Child consumer repositories remain
discoverable; empty-directory cases stop before their parent. A valid mutation
removes the export and must break those existing assertions on both platforms.
The image-runner fixture uses that same native spelling before its path crosses
Git's configuration boundary; Windows must still match the complete diagnostic.
These tests grade hook wiring with stubbed downloaded linters, not the linters
themselves or a complete preflight result.

### QNN query receipts differ between filesystems

`test-qnn-runtime-query.sh` can fail its original 120-case receipt comparison
while the other QNN assertions pass. In the 2026-11-20 rootless preflight,
40 cases selected `target/lib` instead of the recorded `target/deep` after an
injected query failure. Both contained matching files, and the fixture inherited
the filesystem's unsorted enumeration before the production fallback took its
first match.

The fixture captures the real `find` output in a private per-process file and
sorts that output under `LC_ALL=C`, preserving the tool's raw status before the
configured fault is returned. Its argument trace and all original receipt bytes
remain checked. The suite also forces reverse tool output; a valid mutation
that removes the fixture sort must break those same receipts. These synthetic
checks cover query, transport and status policies. Real SDK staging, provider
loading and device inference require their own evidence.

### QNN Community test fails with a spaced PATH

The last `test-qnn-community-zip.sh` case reports empty output, no `rc=0` and zero fake downloads,
while the same unchanged suite passes with a Linux-only PATH. Its old `_run` word-split a string
of environment assignments; a PATH entry such as `Program Files` became another `env` argument
before Bash could run the resolver. The fixture now supplies per-call bindings as individually
quoted environment values and tests both plain and spaced PATH/cache/extract directories.
All original selection cases remain covered; three valid unquoting mutations reject the broken
transport on the deliberately spaced case. Fake download/extraction tests do not grade real SDK
downloads, installation or inference. A diagnostic clean-PATH pass does not replace a failed full
preflight result.


### IREE AVX512 ukernel says it was compiled without avx512f

**Symptom.** `conv_nchwc_x86_64_avx512_base.c` fails on `_mm512_loadu_ps`, `_mm512_fmadd_ps` or `_mm512_storeu_ps`. Its command contains both `/clang:-march=x86-64-v3` and `/arch:AVX512`.

**Cause.** clang-cl forwards the explicit baseline `-march` after interpreting its MSVC-style architecture option. Moving the arguments does not restore the missing AVX512 features.

**Fix.** `Set-IreeX86KernelCmakeFlags` adds the five explicit clang-cl AVX512-base feature flags to upstream's dispatched target options before configuration. GNU/MSVC options and all other targets remain unchanged. Missing, changed or partially patched input fails; repeated patching is byte-identical. Keep the baseline and the kernels enabled. The small compiler reproduction does not prove the shipped Windows compiler, complete IREE, runtime dispatch or GPU execution; those still need their actual builds and acceptance checks.
