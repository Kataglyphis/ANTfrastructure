# Windows diagnostic probes

Part of [Windows builds](windows-builds.md): the probes under `windows/scripts/diagnostics/`, each
individually linkable. The rest of the Windows scripts: [Windows script reference](windows-script-reference.md).

Read [`windows-build-invariants.md`](windows-build-invariants.md#when-a-probe-says-the-product-is-broken-suspect-the-probe-first)
before trusting any verdict here: three probes lied before one told the truth.

## `Test-ImplibMountWrite.ps1`

Replays the failing nanobind import-library link on the IREE cache mount: the real object files, the attribute variants and the junction variant. It runs in `windows/Dockerfile.implib-probe`, the only probe Dockerfile besides `Dockerfile.probe` that can share the media-tvm RUN's cache id. Run it with `Invoke-DiagnosticProbe.ps1 -Dockerfile Dockerfile.implib-probe -BaseImage local/kataglyphis:bk-windows-toolchain`, and never while a chain runs. It has no unit test: its `[ OK ]` and `[FAIL]` lines are the verdict. It reproduces the mount write; the chain run proves the fix ([its failure](windows-compile-failures.md#lld-link-error-no-such-file-or-directory-on-a-binding-dlls-import-library)).

## `Test-PyavClangToolchain.ps1`

Runs the FFmpeg script's `Get-PyavCompilerEnvironment` and `Assert-LldLinkedModule` on the host, with the clang-cl that Visual Studio's Build Tools ship. A setuptools extension builds with clang-cl and lld-link, imports, and passes the gate; an arm64 object comes out as `0xAA64`. It links arm64 only where the ARM64 MSVC libraries exist, and says so when it skips that. It does not cover sccache, Cython output or FFmpeg's headers; the chain's PyAV step does. Run it with `pwsh -File windows/scripts/diagnostics/Test-PyavClangToolchain.ps1`; its `VERDICT` line is the result.

## `Test-RustLldLinker.ps1`

Builds a Rust bin, a cdylib and a build script with `lld-link` as cargo's linker, as `Dockerfile.base` sets it, outside a VS dev shell. It passes when every output runs and none carries MSVC's Rich header. `-Linker link.exe` is the control run, and it must fail. It does not cover arm64, sccache or C code that cc-rs compiles. Run it with `pwsh -File windows/scripts/diagnostics/Test-RustLldLinker.ps1`; its `VERDICT` line is the result.

## `Get-RichHeaderCensus.ps1`

Counts every `.exe`, `.dll` and `.pyd` of an image outside `C:\Windows` by tree, split by whether MSVC's `link.exe` wrote a Rich header, and lists each file that has one. It says which binaries the chain still links with MSVC and which come prebuilt. It reads no static libraries or object files. Run it with `Invoke-DiagnosticProbe.ps1 -ProbeScript Get-RichHeaderCensus.ps1 -BaseImage docker.io/local/kataglyphis:bk-winamd64 -VerdictPattern '^CENSUS done' -LogName rich-census.log`; the `CENSUS` and `RICH` lines are in that log.

## `Test-VsGeneratorClangCl.ps1`

Builds an exe and a DLL with CMake's Visual Studio generator and no toolset, as Flutter runs it, once plain and once under a `Directory.Build.rsp` with `/p:PlatformToolset=ClangCL`. The plain outputs must carry MSVC's Rich header; the rsp outputs must come from the image's clang-cl and lld-link and carry none. It does not build Flutter's own project files. Run it with `Invoke-DiagnosticProbe.ps1 -ProbeScript Test-VsGeneratorClangCl.ps1 -BaseImage docker.io/local/kataglyphis:bk-winamd64 -VerdictPattern 'VSGEN' -LogName vsgen-clangcl.log`.

## `Test-LlvmAssemblers.ps1`

It and `Test-NvccClangCl.ps1` grade each pair through `WindowsToolchainProbe.Common.psm1`. Assembles ORT's MLAS amd64 `.asm` with ml64 and llvm-ml, and each arm64 kernel of KleidiAI and MLAS through armasm64 and its GNU twin through clang, at the pinned sources. It clones ORT through `Invoke-OrtSourceClone`, which checks out `ONNXRUNTIME_WINDOWS_SOURCE_COMMIT` and falls back to the `ONNXRUNTIME_MIRROR_REPO` that `Dockerfile.probe` mounts from `tool-pins.env`. It takes KleidiAI through `Save-OrtKleidiaiArchive`, which holds the tarball to the SHA1 in that tree's `cmake/deps.txt`, as the chain's ORT build does. It prints `SAME` when the disassembly and exported symbols match, otherwise `DIFFERENT` or which side fails. It runs no kernel. Run it with `Invoke-DiagnosticProbe.ps1 -ProbeScript Test-LlvmAssemblers.ps1 -BaseImage docker.io/local/kataglyphis:bk-winamd64 -VerdictPattern 'ASM-SUMMARY' -LogName llvm-asm.log`.

## `Test-NvccClangCl.ps1`

Compiles a plain kernel, a thrust sort and a CUB block reduce with nvcc twice: `-ccbin cl` and `-ccbin clang-cl -allow-unsupported-compiler`. A pair is `SAME` when both build, the SASS matches and the clang-cl object links with lld-link. It also reports whether clang's own CUDA frontend builds each source. It runs no kernel. Run it with `Invoke-DiagnosticProbe.ps1 -ProbeScript Test-NvccClangCl.ps1 -BaseImage docker.io/local/kataglyphis:bk-winamd64-nvidia -VerdictPattern 'NVCC-SUMMARY' -LogName nvcc-clangcl.log`.

## `Test-GstRsPatchUnit.ps1`

Proves the gst-plugins-rs patches in the media-merge image. It applies every patch in `windows/scripts/patches/gst-plugins-rs`, then runs the lib tests of each fix's crate (`gst-plugin-rtp` or `gst-plugin-webrtc`) once per fix with only that fix's file reverted: exactly that fix's tests must fail, on assertions. When a fix's test module sits in the fixed file, the reverted file keeps that module. A last run of each crate with every fix must pass every test, with no warnings in the changed files. On a cargo error it prints the first error with its `Caused by` chain. It runs in `windows/Dockerfile.probe`; run it with `Invoke-DiagnosticProbe.ps1 -ProbeScript Test-GstRsPatchUnit.ps1 -BaseImage docker.io/local/kataglyphis:bk-windows-media -VerdictPattern '\[unit\]' -LogName gst-rs-patch-unit.log`. It does not cover the sender's answer to a keyframe request, the signaller's websocket send loop, nor the pipeline. The failures it proves: [the keyframe wait](windows-media-failures.md#vp8-loopback-decodes-nothing-rtpvp8depay2-starts-without-a-keyframe), [the swallowed EOS](windows-media-failures.md#the-vp8-smoke-consumer-never-ends-rtpbasedepay2-swallows-the-downstream-eos) and [the signaller's teardown race](windows-media-failures.md#signalling-error-error-send-failed-because-receiver-is-gone-after-the-loopbacks-eos).

## `Get-DiskUsageReport.ps1`

Read-only report of where the space on C: goes: drive totals, top folders, container stores,
VHDX sizes, shadow copies and the WinSxS analysis. Run it elevated; `-OutFile` writes the report
to a file, `-SkipDism` skips the slow WinSxS step. It deletes nothing. The procedure and the
protected roots are in [windows-disk-usage.md](windows-disk-usage.md).

## `Measure-BuildWarnings.ps1`

Counts compiler warnings in a build log grouped by diagnostic family; `-Baseline` prints the four
known upstream floods against their pre-suppression counts with a verdict per family. Run it after a
chain to PROVE the targeted `-Wno-` flags (OpenCV/ONNX/TVM) and IREE's
`_SILENCE_NONFLOATING_COMPLEX_DEPRECATION_WARNING` still earn their place: 16 % of one chain log was
upstream warnings, and buildkitd clips a RUN step at 2 MiB, then deadlocks it.
The baseline renderer is separate from the streaming count; it still folds
`-Wdeprecated-copy-with-user-provided-copy` into the deprecated-copy flood.

## `Measure-WarningStream.ps1`

Streams a build log in bounded batches, counts clang and MSVC warning classes,
and keeps the first signal lines after removing BuildKit's progress prefix.
The parser and summary are separate so the diagnostic can be checked with
strict complexity limits; its fixture covers both the counts and CLI output.

## `Test-BuildCopy.ps1`

The committed build probe (assets `windows/scripts/diagnostics/probe-build-copy/`):
`FROM servercore` + `RUN` + `COPY`, BK lane exporting `type=image,...,unpack=true` (the real lane's
output path), per-lane exit codes. `-Heavy` adds the heavyweight-RUN finalize lane (the shape the
RDNA4 interaction kills), `-Docker` the classic-builder lane. **Run `-Heavy` before trusting a new
Windows host**: only a `-Heavy`-green verdict counts (light lanes stayed green while the chain died). No admin.
The module-free versions.env reader only passes a digest-pinned base when both the LTSC and
base digest fields exist. BuildKit and classic docker obtain their different base-argument
forms from the same resolver; a fixture checks both forms and incomplete pins.

## `Find-LsmEventHolder.ps1`

The elevated silo diagnostic finds the LSM thread in a new container, reads the waited event
handle from R10, then reports every process holding the same kernel object. Discovery is a
separate step so a fake debugger fixture checks thread binding and the no-silo refusal without
starting a container. Its stack capture shares the debugger transport with the silo-process
diagnostic; the fixture checks the exact command and saved-log path. See [the LSM failure mode](failure-modes.md) for why the first service
process wait is misleading.

The hang it diagnoses no longer reproduces on host build 26300.10253
([Windows-Containers#647](https://github.com/microsoft/Windows-Containers/issues/647), closed), so on
this host it finds no LSM wait and throws its "hang window missed" error. It stays for a regression.

## `Test-Rdna4LayerLock.ps1`

RDNA4 layer-lock A/B (ELEVATED): probes RUN-layer finalize with the dGPU enabled, then disabled
(auto re-enables in a finally). Verdicts: GONE / PRESENT / INCONCLUSIVE. **Re-run after every
Adrenalin or Windows update**: a GONE verdict is the signal to retire the toggle workflow +
`Assert-NoActiveRdna4Gpu` gate (docker/for-win#14977 tracked upstream).

## `Test-CudaCache.ps1`

CUDA-cache probe (non-admin, ~2 min, safe beside a live build): a tiny buildctl solve FROM the local
toolchain image compiles one `.cu` TWICE through sccache against the live WebDAV endpoint. Exit 0
only when the first compile MISSED (a per-run nonce in code; a comment nonce is stripped by preprocessing)
and the recompile HIT (per-component: CUDA/Device/PTX/CUBIN), which only a store write can serve.
Verified on `bk-windows-toolchain-nvidia`: 4 misses, then 4 hits. **Run after every sccache bump**: the launcher's
value rests on this property.

## `Invoke-SccacheCudaLlmDeadlock.ps1`

**Obsolete.** It reproduced the sccache nvcc server deadlock for
mozilla/sccache#2808 by setting `SCCACHE_REPRO_CUDA_LLM=1`, which made `Build-OnnxFromSource.ps1`
skip patch 006 so the sccache CUDA launcher stayed on for `onnxruntime_providers_cuda_llm`. Patch 006
and that knob were retired: the fused_moe family goes through the launcher on every
build, and the ARG stays declared in `Dockerfile.media-builder` only so old commands do not silently
no-op; nothing reads it. #2808 is closed, fixed in the sccache 0.18.0 release this lane pins
([`upstream-windows-patches.md`](upstream-windows-patches.md)). A run today is an ordinary `-Gpu`
media-core rebuild. It still refuses to start while another `buildctl` is running.

## `Test-GeniexNpuDriver.ps1`

Diagnoses why GenieX's Hexagon NPU path fails on a Snapdragon X Windows host. Checks the **active**
CDSP `libcdsprpc.dll` (matched to the Hexagon NPU device's installed driver version; the DriverStore
keeps stale copies that would otherwise produce false verdicts) for the `dspqueue_*` symbols GenieX
v0.5.0's bundled llama.cpp `ggml-hexagon` backend dlsyms. A driver predating 2026 exports only the
legacy FastRPC API and fails with `ggml-hex: failed to dlsym dspqueue_create` /
`Device 'HTP0' not found`. Reporting only; never throws on a negative result. See
[`geniex-local-ai-setup.md`](geniex-local-ai-setup.md) § The NPU problem.
Active-copy discovery is isolated from the symbol report. A fake PnP and DriverStore fixture
checks version matching and preserves the advisory result when discovery fails.
