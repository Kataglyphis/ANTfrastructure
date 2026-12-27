<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Windows failures: compile, link and sccache

Part of [Failure modes](failure-modes.md): the compile, link and sccache notes.

## cl.exe rejects /Wcast-function-type-strict

**Symptom.** The nvidia opencv stage fails on its first CUDA object: `cl : Befehlszeile error D8021 : Ungültiges numerisches Argument /Wcast-function-type-strict`.

**Cause.** OpenCV 5.1's `ocv_add_modules_compiler_options` adds `-Wcast-function-type-strict` and `-Wimplicit-fallthrough` with `add_compile_options` when the compiler is clang. That reaches CUDA sources too, and nvcc's `-forward-unknown-to-host-compiler` hands both to its MSVC host compiler.

**Fix.** `001-cmake-clang-cl-compat.patch` wraps both in `$<$<NOT:$<COMPILE_LANGUAGE:CUDA>>:...>`. `SourceBuild.OpencvCudaFlags.Tests.ps1` holds it.

## sccache fails `os error 3` writing IREE's objects

**Symptom.** The `media-tvm-built` stage stops in IREE's main build. ninja prints `FAILED: [code=4294967294]` for objects under `build_tools\third_party\flatcc` and `llvm-project\…\PDL`. Each one follows `sccache: error: failed to persist temporary file: The system cannot find the path specified. (os error 3)`. The driver retries the build and it fails the same way, then the RUN ends with `buildctl failed (exit 1)`. Most objects of the same build compile.

**Cause.** The failing objects sit in nested directories that ninja creates during the build. Objects directly in directories that configure made compile fine. The IREE tree is the `iree-build-winamd64` cache mount, and its names were populated by an earlier RUN. The mount loses writes into those names, as [the disk-level note](windows-build-resources.md) records. Not established: why only some nested directories fail.

**Fix.** IREE builds in the RUN scratch: the media-tvm RUN mounts no `iree-build` cache, and `Resolve-IreeBuildDir` takes the tree under the source checkout. The fresh `r<8 hex>` directory per RUN did not help: a run failed in `…iree_hal_local_elf_arch.objects.dir\arch\`, a directory that RUN created. `Test-SccacheMountPersist.ps1` replays sccache's write (`Dockerfile.implib-probe`, `PROBE_SCRIPT`). Every directory an earlier RUN left on the mount refused `MoveFileExW` with error 3; directories made fresh in the probe's RUN, direct or through a junction, did not. Not established: why one directory breaks inside the RUN that made it. Not covered: whether IREE fits the 20 GB scratch. The next chain run is the proof; if it runs out of space, IREE splits into separate RUNs. Test: `SourceBuild.IreeScratch.Tests.ps1` refuses an IREE cache mount on the RUN; mutation entry `lib.iree-scratch-cache-mounted`.

## `lld-link: error: no such file or directory` on a binding DLL's import library

**Symptom.** The `media-tvm-built` stage stops at IREE's link of `compiler/bindings/python/iree/compiler/_mlir_libs/nanobind-abi3-mlir.dll`: `FAILED: … nanobind-abi3-mlir.lib`, then `lld-link: error: no such file or directory`. The message names no path. A retry in the same RUN fails at the same link.

**Cause.** LLD writes an import library to a temporary file in the same directory and renames it over the target. The likely failure is that rename on the `iree-build-winamd64` cache mount, in the create-then-rename class of [Run-side wcifs symptoms](windows-build-lanes.md#run-side-wcifs-symptoms-process-isolation). Not established: why the static archives beside it (`lib\`, `llvm-project\lib`) write fine on the same mount, and why the `_mlir_libs` write fails only some of the time. The failing call was not observed.

**Fix.** `Set-IreeMlirLibsLocal` in `Build-IreeFromSource.ps1` makes both `_mlir_libs` dirs (IREE's bindings and MLIR's `python_packages`) junctions to `C:\temp\iree-mlir-libs\…`. It runs before the configure, when Python bindings are on. Invariant: [the binding import libraries go to a local dir through a junction](windows-build-invariants.md#the-binding-import-libraries-go-to-a-local-dir-through-a-junction). Tests: `SourceBuild.IreeScratch.Tests.ps1`. Not covered: the configure, link, install and wheel stage through the junction. The next chain run is the proof.

## A stop with no sccache server prints `sccache: error:`

**Symptom.** The first sccache use in a fresh container logs `sccache-prologue| sccache: error: couldn't connect to server`, then `caused by: No connection could be made … (os error 10061)`. The text is lowercase, but the chain's check reads it as an error.

**Cause.** `Start-SccacheServerSession` stops the server before it starts one. A fresh container has no server, so the stop is refused. The refusal is expected there, but it was printed as an error.

**Fix.** The stop call passes `-Quiet` to `Invoke-SccacheServerCommand`. A refusal with `couldn't connect to server` prints one line: `no server was running to stop`. Any other stop output prints as before. Tests: two `It` blocks in `SourceBuild.SccacheSession.Tests.ps1`. One checks that the refusal is not an error line. The other checks that a real stop failure still prints. Printing the refusal again, or swallowing all stop output, turns one of them red. Not covered: a server that runs but does not answer gives the same refusal, and this line reports it as "no server was running".

## The S3 check fails on a write that the endpoint reset mid-upload

- **Symptom.** `sccache-s3-check| FAIL: 1 write(s) to the S3 level failed, and this lane re-uploads none` ends the stage. The server log dump holds `opendal::services ERROR … service=s3 … written=21673980: write close failed Unexpected (temporary) … connection error: An existing connection was forcibly closed by the remote host`. The CPU chain run `20261211-120539` hit it in `media-merge` (GStreamer), at 11:44:01 UTC.
- **Cause.** The LAN S3 endpoint (Garage) reset one connection during a 21.7 MB PUT. sccache does not retry a streamed write, so that object never reached the S3 level. The L0 webdav copy is intact. An anonymous probe of the endpoint answered afterwards with HTTP 403, so it was up. The gate counts the RUN's failed writes and fails it on the first one; that is the designed behaviour.
- **Fix.** The drain re-uploads, as the Linux lane does. After the server stops, `Resolve-SccacheS3WriteFailure` reads the paths the server log names, fetches each object from the webdav level and PUTs it to S3 with a SigV4 request (`New-SccacheS3Request`, signed as `sccache-s3-level.sh` signs). The check passes only when every named object is back: `sccache-drain| re-uploaded <n> of <m> failed write(s) from the webdav level`. Otherwise it fails with `the re-upload did not recover them all`. The arm64 chain hit the same failure a second time (37 resets within 45 s, while an image upload ran); that made the owner choose the re-upload.
- **Likely real cause, found later.** Not the endpoint: uploads from a Windows host break the same way when the uplink is full, because Windows gives up on lost packets after about 19 s. The host value `TcpMaxDataRetransmissions` = 8 is meant to prevent it: [sccache-standard](sccache-standard.md#keep-uploads-alive-on-a-busy-uplink-windows). This chain run itself was not measured.
- **Tests.** `SourceBuild.SccacheS3Check.Tests.ps1`: the signature matches the Linux signer's on fixed inputs, and a missing object or a second reset still fails. Not covered: a real Garage endpoint; the next chain's drain line shows it.

## Console times carry a `Z` but are local time

- **Symptom.** A driver line reads `2026-12-11 12:45:13Z`, while sccache's lines for the same moment read `11:44:01Z`. On this host (W. Europe Standard Time) the two differ by one hour.
- **Cause.** `Write-StructuredLogEntry` stamped with `Get-Date -Format u`. That prints the local DateTime with a literal `Z`. sccache's own lines are UTC.
- **Fix.** The stamp is `[datetime]::UtcNow.ToString('u')` in `windows/scripts/modules/WindowsInstaller.Common.psm1`. Test: `Installer.StructuredLog.Tests.ps1`. With the old line, the test fails with `3600 s off the UTC clock`.
- **Note.** Logs written before this fix show local time under `Z`. Convert them from the host's zone before comparing them with sccache's UTC lines.

## `sccache-s3-check` reports zero compiles right after a FAIL

- **Symptom.** After a FAIL, the epilogue dumps the server log a second time, and a second check prints `sccache-s3-check| no compiles in this RUN; nothing to check`.
- **Cause.** `Invoke-GstSourceBuild`'s `catch` called `Complete-SccacheServerSession` again. The first call had stopped the server. The second call's `--show-stats`, in `Wait-SccacheUploadDrain`, started a fresh server, which reports zero counters. The check then passed as idle, and the stop ran twice.
- **Fix.** A session completes once. `Complete-SccacheServerSession` sets `$script:SccacheSessionCompleted` after it stops the server and returns early while the flag is set. `Start-SccacheServerSession` clears it (`windows/scripts/modules/WindowsSourceBuild.Common.psm1`). The flag is set after the stop, so a failure before the stop still leaves its stop and log dump to the catch.
- **Tests.** `SourceBuild.SccacheSession.Tests.ps1`, "a second completion in the same session neither stops nor probes the server again". Removing the guard fails it with `expected [1] but got [2]`.

## `lld-link: error: undefined symbol` for template instantiations after a green compile

**Symptom.** Compile fully green, then `lld-link: error: undefined symbol` for template instantiations (`QkvToContext<...>`, `BiasSoftmaxImpl<double>`) at the DLL link — identical on every retry AND on a fresh cache mount

**Cause.** **the sccache nvcc path produced objects lacking arch/define-guarded instantiations during REAL compiles** — runs 10+11 with launcher failed identically, runs 5+12 bare-nvcc linked green. Poisoning is excluded on BOTH levels (run 11: fresh L0 mount; L2 turned out to hold only 9 probe entries — the chain's write-through never fed it). Minimal wrapped-vs-bare nm-diff repros (define-guard + arch-guard shapes; plain, ORT-ish and `--options-file` command lines, fresh disk-only cache) are all CLEAN — the loss needs real-ORT invocation complexity (untested: `-MD/-MF` depgen, `-forward-unknown-to-host-compiler`, quoted rsp defines, client concurrency). Same machinery also crashed the server on fused_moe (10054, upstream family #1098) and produced the `Severity::k0` phantom; arch-guard×preprocessing has upstream history (#2299)

**Fix.** Root-caused to sccache's dryrun quote-collapse (mozilla/sccache#2811, shipped in 0.18.0). `Get-SourceCmakeLauncherArgs` hands every CMake configure the CUDA launcher beside C and C++, with no opt-in and no per-run opt-out; `Build.CiCompilerCache.Tests.ps1` holds `SCCACHE_WINDOWS_VERSION` at 0.19.0 or later. NEVER trust a new sccache without all THREE canaries: Test-CudaCache.ps1 + fused_moe compile + a full providers_cuda LINK (the miscompile is invisible until link).

## `atlbase.h` not found when building LLVM in the container

**Symptom.** `DIASupport.h(25): fatal error C1083: ... "atlbase.h"` partway through an
LLVM source build.

**Cause.** LLVM's PDB/DIA support needs ATL, which the container's VS Build Tools
installation does not include.

**Fix.** `-DLLVM_ENABLE_DIA_SDK=OFF` (already in `Build-LlvmFromSource.ps1`). DIA
only powers PDB symbolisation in the LLVM tools; the compiler itself needs none of it.

## A consumer's CMake says clang-cl "is not able to compile a simple test program"

**Symptom.** A consumer's Windows CI lane, building inside `:winamd64`, stops at CMake's compiler
check: `The C compiler "clang-cl.exe" is not able to compile a simple test program`. Each
`sccache` client in the check's log waits 10-12 s and exits 2; the sccache server log (if you
can find it) says `tcp connect error`. The lane's own output may show none of this: consumer
wrappers ran `$null = Invoke-ContainerBuild`, which discarded the build's stdout until fixed.
Seen on AccelerANTgine and OmniAccelerANT (runs 35921977157, 35912798986).

**Cause.** The published image carried the build host's `SCCACHE_WEBDAV_ENDPOINT` (a LAN address)
in its ENV. The consumer's wiring turns the sccache launchers on whenever sccache is on PATH;
sccache 0.18 checks its storage when the server starts, cannot reach the endpoint from a runner,
and exits, so every compile behind the launcher fails.

**Fix.** A hub that includes the fix removes an unreachable endpoint before it wires the
launchers (`Clear-UnreachableSccacheEndpoint`, one WARN), so bumping the hub pin is enough on an
old image. Images built from that hub no longer carry the variable, and three gates refuse one
that does: [`windows-build-resources.md` § What the published image carries](windows-build-resources.md#what-the-published-image-carries).
By hand on an old hub: clear `SCCACHE_WEBDAV_ENDPOINT` in the container before the build.

## `static_assert failed: 'unexpected size'` from `std::find` under clang-cl

**Symptom.** A clang-cl build stops in the STL's `<xutility>` at `_Find_vectorized` with
`unexpected size`, at a `find`, `count`, `remove`, `remove_copy` or `replace` (or its
`ranges::` form) over a struct with a defaulted `operator==`. BeschleunigerBallett run
36052511207 stopped there on a 24-byte key.

**Cause.** The image's MSVC STL 14.51 (19.51.36231) takes its vectorized path for every
type clang calls trivially equality-comparable, then asserts the type is 1, 2, 4 or 8
bytes (microsoft/STL#6294). Fixed upstream by microsoft/STL#6298 (merged), not
yet in a VC Tools release the image ships.

**Fix.** `find_if` with a predicate, which is a plain loop; or a hand-written `operator==`,
which is not trivially comparable. Drop the workaround once the image's VC Tools carry the
fix.

## Native crash fixture: NMake does not support platform x64

`CrashDump.Native.Tests.ps1` uses `-A x64` for its real MSVC fixture. If CMake
selects NMake on a host without Visual Studio, configuration fails before the
fixture is compiled. Check the installed compiler and selected CMake generator;
run the full suite in the [required host environment](mistral-vibe-glm-setup.md#prerequisites).
Retain the failed local result until the real fixture passes there or in CI.

## A Windows test exits `0xC0000005` with no gtest line and no dump

**Symptom.** A GoogleTest executable on a Windows runner ends with exit code `-1073741819`
(`0xC0000005`, access violation) and prints no `[  FAILED  ]` line; a rerun often passes.
BeschleunigerBallett's arm64 lavapipe suites showed it (#97), and a WER
`LocalDumps` key set in the job left no dump.

**Cause.** gtest catches an SEH exception on the main thread and reports it as a failure, so
a raw exit code means another thread crashed: a worker of the engine or of the Vulkan
driver. GitHub's runners queue WER reports (`ForceQueue=1`) and set AeDebug to `-`, so
`LocalDumps` writes nothing there.

**Fix.** Link the hub's handler with `kataglyphis_add_crash_dump(<exe>)`
([`cmake/README.md`](../cmake/README.md#what-is-here)) and set `KATAGLYPHIS_CRASH_DUMP_DIR` for
the test step. The crashing process then prints the exception, the faulting thread's frames
as `module+0xRVA` and the path of its minidump on stderr, and still exits with the original
code. Upload the dump with the executable's PDB; `llvm-symbolizer --obj=<exe> 0x<base+RVA>`
names a frame in that executable. On arm64 lavapipe, suspect `LP_NATIVE_VECTOR_WIDTH=256` first: a
frame with no module is llvmpipe's JIT code (`BACKLOG.md` CON44). The Windows lavapipe (26.3.0 on)
no longer sets it; the Linux image still does while its Mesa predates 26.3.

## A regex patch inserts the same header after every include

**Symptom.** GStreamer's OpenCV 5 port adds repeated `geometry.hpp` or other
required headers when an upstream file already has several OpenCV includes.

**Cause.** The fourth argument of static `[regex]::Replace(text, pattern,
replacement, 1)` is regex options, not a replacement count. The value `1` enables
case-insensitive matching and replaces every match.

**Fix.** `ConvertTo-GstOpenCv5Text` constructs a case-insensitive regex instance
and calls its count-limited `Replace` overload. It inserts each required header
once after the first OpenCV include, retains existing headers and remains
idempotent. `SourceBuild.PatchQuiet.Tests.ps1` covers multi-include input and a
replace-all mutant; it does not compile GStreamer or OpenCV.

## clang-format rewrite reports an unset clangFormatSource

When clang-format is absent from PATH and both common LLVM installation paths,
older formatting helpers could report an uninitialized `clangFormatSource`
variable under strict mode. Shared executable lookup now reports that
clang-format is missing. Install the formatter or expose its executable on PATH;
mandatory checks still fail, while advisory checks retain their skip diagnostic.

## `$cdb` is unset during a manual LSM handle scan

`Find-LsmEventHolder.ps1 -LsmPid ... -Handle ...` could fail under StrictMode
when optional debugger detail read `$cdb`, initialized only by automatic discovery.
Initialize that optional state before the branch. Manual mode now scans the supplied
process/handle pair without requiring cdb; automatic discovery retains its debugger
steps. The regression exercises the actual branches without attaching to a process.
