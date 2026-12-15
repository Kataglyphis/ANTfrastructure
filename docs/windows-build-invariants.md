<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Windows build invariants (do not regress)

Load-bearing fixes for the Windows lane. Preserve them or builds slow down,
ship broken, or start lying about their own results. **Every entry here was
found live** — the date in a heading's body is when it cost a build.

These are agent-behavioral rules: what you must not do when editing the
Windows chain. They are deliberately separate from the *reference* data
(component matrix, script tables, build sequences), which lives in
[`windows-builds.md`](windows-builds.md), and from the *symptom lookup*, which
lives in [`failure-modes.md`](failure-modes.md).

> **Editing one of these?** The rule and its evidence travel together. If you
> change a mechanism, update the entry in the same commit — a rule whose
> evidence no longer matches the code is worse than no rule.

Required entry-script import loops list concrete `.psm1` filenames, then join
those filenames to their module directory. The cold script-call closure gate
recognises those declarations; basename interpolation hid OrtPayload in
run42525202620 (#250), even though a warm runtime could import it. Keep required
imports unforced and fail on missing companions. Cold closure failure details
stay on one line so the CI renderer cannot drop the missing function names.

An entry script that reads `$scriptAssetRoot` defines the canonical resolver at
top level before that use, even when a dot-sourced builder initializes the same
variable. `ScriptAssetRoot.Parity.Tests.ps1` checks local definitions and canonical
source form; it does not prove successful source builds or compiler-cache hits.

An explicit `media-merge` selection reuses all three completed branch images.
Keep their publish gates before the merge, its disk and retry policy, and the
compiler-cache preflight. ROCm closure checks must treat this selection as media
so it cannot inherit stale MIGraphX/Llama/Torch parents. A partial branch list
refuses even a merge-only request. Ordinary `media` retains the full fan-out;
reused source/digest provenance and complete acceptance remain separate evidence.
Preserve a unique label for every reused-parent gate; sharing the final gate's
label truncates its earlier stage logs and replaces timing entries. Parent
probes retain the ordinary publication disk floor; label changes must not
reclassify those probes as compilation.

CPython x64 ClangCL floors are applied immediately before `ClCompile`, after upstream
per-file ISA metadata is known. Ordinary files retain v3; existing AVX512 files retain
v4 plus their VNNI/VPCLMUL additions. Preserve ARM64 exclusion and every selected source.
An early global `-march` overrides `/arch:AVX512` and breaks zlib-ng; a global v4 would
raise the runtime CPU requirement. XML wiring tests do not prove native compilation.

## Contents

**Shell and PowerShell discipline**

- [pwsh 7 everywhere — no `powershell.exe`, no `cmd` SHELL](#pwsh-7-everywhere--no-powershellexe-no-cmd-shell)
- [Never cross a pwsh process boundary with an array parameter](#never-cross-a-pwsh-process-boundary-with-an-array-parameter)
- [Never put double quotes inside shell-form `RUN` lines](#never-put-double-quotes-inside-shell-form-run-lines)
- [`Import-Module -Force` only at entry-script top level](#import-module--force-only-at-entry-script-top-level)
- [Never splat a string array of `-Param`-shaped tokens](#never-splat-a-string-array-of--param-shaped-tokens)
- [Four more pwsh traps: bareword comma-attributes, switch-name collisions, glued parameter tokens, null env restores](#four-more-pwsh-traps-bareword-comma-attributes-switch-name-collisions-glued-parameter-tokens-null-env-restores)
- [A variable set inside a scriptblock argument is gone after the call](#a-variable-set-inside-a-scriptblock-argument-is-gone-after-the-call)
- [A function's native output becomes part of its return value](#a-functions-native-output-becomes-part-of-its-return-value)
- [Windows stage scripts must end with an explicit `exit 0`](#windows-stage-scripts-must-end-with-an-explicit-exit-0)
- [Production scripts run under `Set-StrictMode -Version Latest`](#production-scripts-run-under-set-strictmode--version-latest)

**Gates that must stay armed**

- [Every BK chain ends with a mandatory smoke gate](#every-bk-chain-ends-with-a-mandatory-smoke-gate)
- [Never rewrite upstream sources with a bare `string(REPLACE)`](#never-rewrite-upstream-sources-with-a-bare-stringreplace)
- [AVX-512/AMX flags never go in global CXX flags](#avx-512amx-flags-never-go-in-global-cxx-flags)
- [Highway's AVX-512 targets: the one disabled set](#highways-avx-512-targets-the-one-disabled-set)
- [The mandatory GStreamer plugin set is a contract, never `auto`](#the-mandatory-gstreamer-plugin-set-is-a-contract-never-auto)
- [A missing stage artifact is a THROW, not a warning](#a-missing-stage-artifact-is-a-throw-not-a-warning)
- [The host gets artifacts, never CMake state](#the-host-gets-artifacts-never-cmake-state)
- [ONNX Runtime has exactly one source: the chain (owner rule 2026-09-23)](#onnx-runtime-has-exactly-one-source-the-chain-owner-rule-2026-09-23)
- [A build-host setting is an ARG, never ENV — the publish gate refuses one](#a-build-host-setting-is-an-arg-never-env--the-publish-gate-refuses-one)

**Diagnosing: probes and evidence**

- [When a probe says the product is broken, suspect the probe first](#when-a-probe-says-the-product-is-broken-suspect-the-probe-first)
- [Reproducing the ENVIRONMENT is not reproducing the FAILURE](#reproducing-the-environment-is-not-reproducing-the-failure)
- [A probe can destroy its own experiment](#a-probe-can-destroy-its-own-experiment)
- [Aggregate evidence has a shelf life](#aggregate-evidence-has-a-shelf-life)

**Logs**

- [A daemon's log is only as durable as its last flush](#a-daemons-log-is-only-as-durable-as-its-last-flush)
- [Never put a log inside a directory another tool prunes](#never-put-a-log-inside-a-directory-another-tool-prunes)
- [A build log written inside the build dir dies with the solve](#a-build-log-written-inside-the-build-dir-dies-with-the-solve)
- [Never swallow logs — display may truncate, persistence must not](#never-swallow-logs--display-may-truncate-persistence-must-not)

**Layers, scratch and image size**

- [Scratch must be scrubbed INSIDE the layer that created it](#scratch-must-be-scrubbed-inside-the-layer-that-created-it)
- [A committed layer can never be shrunk later](#a-committed-layer-can-never-be-shrunk-later)
- [Preserve committed line endings when editing a COPY'd `.psm1`/`.ps1`](#preserve-committed-line-endings-when-editing-a-copyd-psm1ps1)
- [Windows images have a hard 125-layer cap](#windows-images-have-a-hard-125-layer-cap)
- [A layer that replaces a lower layer's file stores its name lowercased](#a-layer-that-replaces-a-lower-layers-file-stores-its-name-lowercased)
- [`docker commit` inherits the container's `Cmd`](#docker-commit-inherits-the-containers-cmd)

**Lanes, isolation and CPU**

- [media-core builds via run+commit — never re-add `--isolation process`](#media-core-builds-via-runcommit--never-re-add---isolation-process)
- [Parallelism is memory-bounded, not CPU-bounded](#parallelism-is-memory-bounded-not-cpu-bounded)
- [`buildctl` builds (non-admin), `nerdctl` runs and inspects (admin)](#buildctl-builds-non-admin-nerdctl-runs-and-inspects-admin)
- [Never pass a command to `nerdctl run` of an image with an ENTRYPOINT](#never-pass-a-command-to-nerdctl-run-of-an-image-with-an-entrypoint)
- [`Invoke-BkStage -MaxAttempts` — the media merge stage passes 5](#invoke-bkstage--maxattempts--the-media-merge-stage-passes-5)
- [The classic lane's fallback needs a RUNNING dockerd](#the-classic-lanes-fallback-needs-a-running-dockerd)
- [Two BK-driver guards to know before debugging around them](#two-bk-driver-guards-to-know-before-debugging-around-them)

**Container networking (CNI)**

- [The CNI nat config must exist as BOTH `.conf` AND `.conflist`](#the-cni-nat-config-must-exist-as-both-conf-and-conflist)
- [The CNI `.conf` is DERIVED from the `.conflist`, not hand-edited](#the-cni-conf-is-derived-from-the-conflist-not-hand-edited)

**Build inputs and toolchain**

- [TVM builds its OWN minimal LLVM — do not "simplify" it away](#tvm-builds-its-own-minimal-llvm--do-not-simplify-it-away)
- [freedesktop/videolan GitLab downloads must go through `Invoke-WrapDownload`](#freedesktopvideolan-gitlab-downloads-must-go-through-invoke-wrapdownload)
- [graphene needs `-Dgraphene:sse2=false` plus the meson.build patch](#graphene-needs--dgraphenesse2false-plus-the-mesonbuild-patch)
- [In `RUN --mount=...,from=<stage>` the SOURCE path is Unix-style](#in-run---mountfromstage-the-source-path-is-unix-style)
- [A whole-directory `modules` mount puts EVERY module in the cache key](#a-whole-directory-modules-mount-puts-every-module-in-the-cache-key)
- [A file bind mount the image lacks leaves a directory behind](#a-file-bind-mount-the-image-lacks-leaves-a-directory-behind)
- [FetchContent's base dir stays off the IREE cache mount](#fetchcontents-base-dir-stays-off-the-iree-cache-mount)
- [The IREE build root keeps the ninja logs off the cache mount](#the-iree-build-root-keeps-the-ninja-logs-off-the-cache-mount)
- [The binding import libraries go to a local dir through a junction](#the-binding-import-libraries-go-to-a-local-dir-through-a-junction)
- [apache-tvm's runtime deps install before its wheel](#apache-tvms-runtime-deps-install-before-its-wheel)
- [The "unreferenced" `windows/scripts` modules are external-consumer API](#the-unreferenced-windowsscripts-modules-are-external-consumer-api)
- [Rust: rustup WITH a default toolchain is the sole provider](#rust-rustup-with-a-default-toolchain-is-the-sole-provider)
- [`versions.env` is the single source of truth](#versionsenv-is-the-single-source-of-truth)
- [CMake cross configures must carry the ASM language target too](#cmake-cross-configures-must-carry-the-asm-language-target-too)
- [vcpkg ships zlib ONLY](#vcpkg-ships-zlib-only)
- [Python bindings plumbing is load-bearing](#python-bindings-plumbing-is-load-bearing)


---

## Shell and PowerShell discipline

### pwsh 7 everywhere — no `powershell.exe`, no `cmd` SHELL

**pwsh (PowerShell 7) everywhere — owner policy 2026-08-04.** Every SHELL
directive, every in-container exec, every script runs pwsh 7. The ONLY
sanctioned Windows PowerShell 5.1 context is the single bootstrap RUN in
`Dockerfile.base` that installs pwsh itself (nothing else may run in that
window). Never add `powershell`/`powershell.exe` invocations or `cmd`
SHELL directives; `cmd.exe /c` may appear only inside
`Invoke-ShieldedNative` and the documented bespoke sites.

### Never cross a pwsh process boundary with an array parameter

**Never cross a pwsh process boundary with an array parameter.** `& pwsh
-File script.ps1 -Param 'a','b'` delivers ONE literal string INCLUDING the
quote characters, not a two-element array. Cost (2026-08-18): the deadlock
repro's `-BuildArg` pair reached buildctl as one mangled undeclared ARG
name, buildctl silently discarded it, and an 88-minute repro measured
nothing while reporting success. Invoke repo scripts DIRECTLY (`&
'windows\Build-Buildkit.ps1' …`) when already in pwsh 7;
`Build-Buildkit.ps1` now throws on non-identifier `-BuildArg` keys so the
flattened form fails loudly instead of vanishing downstream.

### Never put double quotes inside shell-form `RUN` lines

**Never put DOUBLE QUOTES inside shell-form RUN lines in the Windows
Dockerfiles.** The dockerfile frontend strips embedded `"` from the command
string before it reaches the pwsh SHELL (three incidents on 2026-08-04:
`"$env:TEMP\*"` became bare `$env:TEMP\*` → ParserError; the pwsh-written
Directory.Build.props lost its XML attribute quotes → MSB4024). Use single
quotes / `''`-doubling / string concatenation instead; XML attributes may
legally use single quotes.

### `Import-Module -Force` only at entry-script top level

**`Import-Module X -Force` is safe ONLY at ENTRY-script top level — never in
a module, and never in a script that gets `&`-invoked FROM module scope.**
A forced re-import from module context unloads the caller's top-level copy
and rebinds it into the module's private session state (probed 2026-08-05:
`Import-Versions.ps1`'s `Import-Module Shared -Force`, run via
Import-CanonicalVersions, made `Resolve-DirectoryPath` CommandNotFound at
gstreamer top level and killed the merge-warm solve). Required nested imports use `Import-Module $path -ErrorAction Stop` without
`-Force`. A `Get-Module` guard can see an instance loaded privately by another
module even though its functions are absent from the current owner scope. An
unforced import binds that same instance into the owner without unloading other
callers. Missing required companions must terminate even when the caller uses
`ErrorActionPreference=Continue`. Cold, private-warm and global-warm fixture
cases preserve command visibility and function identity.
Regression pin: import Shared→Installer→SourceBuild.Common, run
Import-CanonicalVersions, then `Get-Command Resolve-DirectoryPath` must still
resolve.
**The "REPO-COMPLETE since 2026-08-05" claim that stood here was WRONG, and
it cost a 53-minute compile on 2026-08-21.** Every leaf builder
(`Build-OnnxFromSource.ps1`, `Build-OpencvFromSource.ps1`, and the FFmpeg,
GStreamer, TVM, LiteRT and IREE builders, …) still opened with
`Import-Module $modulePath -Force` — and those are precisely "scripts `&`-invoked from module scope": the chain
runs them in-process via `& (Join-Path $ScriptDir $stage.Script)`. ONNX built
green for 53 min; the chain tail then died on `The term
'Stop-LingeringBuildProcess' is not recognized`, because `-Force` had removed
the module instance `Invoke-SourceBuildChain` was still running inside.
**Read the asymmetry in the log — it is the fingerprint of this bug:** the
EXPORTED call one line earlier (`Write-SccacheStats`) succeeded, because
exported names resolve through the global command table, while the UNEXPORTED
helper existed only in the destroyed scope. A prose rule with no gate is a
suggestion: `windows/scripts/tests/Modules.ForceImportScope.Tests.ps1` now
discovers the leaves from the `$stages` tables and fails on any `-Force`
among them (with a rot guard, so it cannot pass vacuously).

### Never splat a string array of `-Param`-shaped tokens

**Never splat a string ARRAY containing `-Param`-shaped tokens onto a
PowerShell script/function — array splatting binds strictly BY POSITION.**
`& $script @('-ResumeFrom','OpenCV')` delivers `-ResumeFrom` as the VALUE of
parameter 1 (silently wrong without CmdletBinding, "positional parameter
cannot be found" with it) — this killed the opencv warm solve on 2026-08-04
and reproduces identically on host pwsh 7.6. Route such argv through a child
process instead (`& pwsh -NoProfile -File $script @argv` — native argv is
re-parsed into named parameters; `Invoke-BkWarm.ps1` is the reference), or splat a
HASHTABLE. Splatting arrays onto native executables stays fine.

### Four more pwsh traps: bareword comma-attributes, switch-name collisions, glued parameter tokens, null env restores

**Four more pwsh traps — (a) and (b) found live 2026-08-10 in
`Test-BuildCopy.ps1`, (c) and (d) on 2026-08-25 in the arm64 target-cpython
and LiteRT stages (regression pins: `windows/scripts/tests/Native.ArgQuoting.Tests.ps1`
for (a)–(c), which are AST traps in `Invoke-Lint.ps1`, and
`SourceBuild.HostArchLibEnv.Tests.ps1` for (d)):**
(c) A parameter token glued to its argument PARSES: `Get-PeFileMachine
-Path$staged.FullName` is a parameter literally NAMED `Path$staged` (the
`.FullName` becomes a positional argument) and dies at runtime with "A
parameter cannot be found that matches parameter name 'Path$staged'";
`-Path(Join-Path ...)` binds the paren expression positionally, right only by
accident. Four such calls survived a refactor, the parse gate and 662 tests and
surfaced 90 s into the arm64 regression. Native tools are exempt — for
clang-cl/nasm the glued token IS the syntax (`-Fotiny.o`, `-I<dir>`) — the
detector inspects Verb-Noun commands with an approved verb plus `Assert-*`.
(d) **Restoring a captured `$null` with `[Environment]::SetEnvironmentVariable`
does not unset the variable.** PowerShell binds `$null` to the `string`
parameter as `''`, and pwsh 7.6 then leaves `NAME=` DEFINED-EMPTY in the
process block (`Test-Path env:NAME` → True, and every native child inherits
it as *set*). Measured 2026-08-25, arm64 runs 16/17: the LiteRT stage never
enters VsDevCmd, so `LIB` is unset there and lld-link auto-detects the MSVC/SDK
directories — until the host-flatc pass "restored" `LIB=` and the very next
target try-compile died with `could not open 'kernel32.lib'` (IREE/TVM restore
a real value and never noticed). Save-and-restore code must branch:
`if ($null -eq $saved) { Remove-Item Env:NAME } else { SetEnvironmentVariable }`
(`[NullString]::Value` also works); pin:
`windows/scripts/tests/SourceBuild.HostArchLibEnv.Tests.ps1`.
(a) a BAREWORD comma-attribute native argument
(`buildctl --output type=local,dest=$outDir`) parses as an ArrayLiteral and
the exe receives the VERBATIM SOURCE TEXT — no variable expansion, no comma
split (buildctl exported into a directory literally named `$outDir`).
Double-quote the whole attribute string (`--output "type=image,name=$tag"`).
(b) Variable names are case-insensitive, so a local
`$docker = "...\docker.exe"` in a script declaring `[switch]$Docker` assigns
to the switch-typed PARAMETER variable and throws `Cannot convert ... String
to ... SwitchParameter` at runtime — the probe's docker lane had never
executed. Never reuse a switch parameter's name for a local variable.

### A variable set inside a scriptblock argument is gone after the call

A scriptblock passed to a command (`Invoke-WithProcessEnvironment -ScriptBlock { … }`, `& { … }`) runs in a
child scope; only `ForEach-Object` and `Where-Object` dot-source theirs. Wrapping a `try`/`finally` into such a
call turned `$vvlPrefix` into a child-scope local, and the arm64 merge died after 40 minutes on `The variable
'$vvlPrefix' cannot be retrieved because it has not been set` (2026-10-28; amd64 never reaches that branch).
Assign what the code after the call reads before the call. `Get-ScriptBlockScopeLeakViolation` is an AST trap
in `Invoke-Lint.ps1`; it does not follow names across files, dot-sourced helpers or loop variables.

### A function's native output becomes part of its return value

Everything a function writes to the output stream is returned with its `return` value. A native tool or a
helper that passes one through (`Invoke-NinjaBuildWithRetry`, `pip`) inside a function whose result a caller
keeps must end in `| Out-Host`, or the caller receives an array. The ROCm TVM branch returned ninja's whole
LLVM log as its `llvm-config` path, and `cmd.exe` refused the command line built from it (2026-10-29); the
nvidia and CPU lanes find `llvm-config` on PATH and never build that LLVM. `SourceBuild.NinjaReturnLeak.Tests.ps1`
fails a value-returning function that leaves `Invoke-NinjaBuildWithRetry` uncaptured while a caller keeps its
result; it does not cover other native calls. `FletClient.Install.Tests.ps1` runs the flet helpers against stand-ins that print, since the final stage broke on this class. `New-PortableBundle` also routes successful
package-check output to the host. Its callback tests require one returned bundle object
and preserve checker exceptions; they do not validate MSI or ZIP contents. Keep their
mutation baseline host-portable and import its shared fixture directly. The native
Windows CMake/batch suite remains separately discovered by Windows CI.

A host script is different: the owner runs it elevated, and the agent reads its `*>&1` log, which
`Out-Host` bypasses. There, end the pipeline in `| ForEach-Object { Write-Host $_ }`, and a table in
`| Out-String -Stream | ForEach-Object { Write-Host $_ }`. `Host.OutputStreams.Tests.ps1` fails any
`| Out-Host` in a host-run script under `windows/scripts/host`. A script a Dockerfile runs is exempt,
because the build log captures `Out-Host`.

### Windows stage scripts must end with an explicit `exit 0`

**Windows stage scripts must end with an explicit `exit 0`.** `pwsh -File` propagates the LAST native command's exit code: a fully green LiteRT-LM build was declared failed because the final cleanup `rmdir` exited 145 (`ERROR_DIR_NOT_EMPTY`). Real failures throw (EAP=Stop + gates); reaching the end IS success — say so explicitly.

### Production scripts run under `Set-StrictMode -Version Latest`

**Every entry script gets `Set-StrictMode -Version Latest`, and adding it is a
BUG HUNT, not a formality (2026-08-31).** Adding it to seven scripts surfaced
four latent defects — three of them on NORMAL SUCCESS PATHS. Two traps account
for all four, and both are about `.Count`/`.Sum` on a pipeline result:
**(a) `@()`-wrap a pipeline result before touching `.Count`** — on pwsh 7.6.5 a
one-element result is the scalar (`.Count` throws) and an empty result is
`AutomationNull` (`.Count` throws too), so the working and the empty case both
fail while only the two-or-more case passes. `Set-TensorrtTree.ps1`'s
`$dllDirs` hit exactly this on its success path (TensorRT 10+/11 keep the DLLs
in `bin` only, so precisely one dir survives the filter), and
`Copy-CudaRuntime.ps1`'s `$roots` would have re-broken the arm64/CPU merge
lane that the 2026-08-23 degrade-cleanly fix unblocked.
**(b) `Measure-Object -Property` emits NOTHING for empty input**, so an inline
`(… | Measure-Object Length -Sum).Sum` throws on an empty directory — bind the
result first (`Clear-SccacheMount.ps1`, empty cache dir).
**StrictMode is INHERITED across `&`-invocation, so a script can already be
under it without saying so.** `Debug-LitertlmLink.ps1`'s
`(Get-Command 'llvm-nm.exe' -EA SilentlyContinue).Source` was a LIVE bug for
that reason: its only caller, `Build-LitertLmFromSource.ps1`, sets
StrictMode, and a missing `llvm-nm` — the case the code was written to
handle — threw instead. Deliberately EXCLUDED: modules and dot-sourced
scripts (`WindowsFlutter.Common`, `WindowsContainerLog.Common`,
`Initialize-CiEnvironment.ps1`, `Export-LitertLmBridge.ps1`). A module does
not inherit its caller's strict mode, and a dot-sourced script leaks it into
every caller — in-repo and external — so those are behaviour changes, not
hygiene.

---

## Gates that must stay armed

### Every BK chain ends with a mandatory smoke gate

**Every BK chain ends with a MANDATORY smoke gate — do not route around it.**
`Build-Buildkit.ps1` solves `windows/Dockerfile.smoke-gate` against the
finished image after `final`, and a failure fails the chain (backlog #44).
It is the only smoke gate since the classic driver's deletion on 2026-08-31
(mechanism and gating history: `docs/windows-builds.md` § Smoke Testing).
Three rules when touching it: it
must run **through `entrypoint.cmd`** (a bare `RUN` bypasses ENTRYPOINT and
loses VsDevCmd + the ASAN runtime dir);
it **bind-mounts** the current script rather than the image's baked copy, so a
smoke-test fix is re-verifiable without an image rebuild; and it enforces
**coverage floors** (`-SmokeMinPassed`/`-SmokeMaxSkipped`, exit 3), because a
run that asserted nothing used to print "All smoke tests passed!" and exit 0.
`-SkipSmokeGate` is for chain iteration only.
Required cuDNN SDK inputs cannot become a skip. Resolve the exact main files
with the shared recursive finder and retain native host-API execution or
cross-target link/PE checking; see `windows-builds.md` § Smoke Testing.
**On `-TargetArch arm64` the gate is arch-SPLIT (2026-08-24).**
`Test-Container.ps1` mostly verifies by EXECUTING the staged binaries,
and Windows x64 has no ARM64 emulation — so the payload sections keep floor 0
on arm64 and the driver reports them `NOT APPLICABLE`, never "passed", while
the host-toolchain and static sections (1-6, 14-16, 19 arch-filtered:
`TORCH_APP_DIR` dropped, 23 without the torch-baked script, and 25, the ORT
census) RUN with their OWN floor column, and the healthcheck
likewise runs its host-tool checks, skipping only payload execution.
Sections 14/15 compile FOR the target and assert the produced PE machine
instead of running (ASAN skipped there — LLVM's win-x64 package ships no
aarch64-windows ASAN runtime). The arm64 floor values and the measured green
runs live in `docs/windows-builds.md` § Smoke Testing. **Never lower the
amd64 floors** toward the arm64 column: a reduced `-SmokeMinPassed` would
leave a number a later amd64 change could quietly be measured against, which
is exactly how this gate became decorative once before. The cross lane's
execution-side verification is `Test-TargetArch.ps1` (PE machine type over
`C:\runtime` AND the fanned-in site-packages, `.lib` archives included,
inside the merge stage, with its own floor, `ARCH_GATE_MIN_INSPECTED` = 580
on arm64) plus the fact that every
artifact linked at all — neither proves the code RUNS, and nothing available
on this host can.

### Never rewrite upstream sources with a bare `string(REPLACE)`

**Never rewrite upstream sources with a bare `string(REPLACE)`.** Use
`patch_replace_required` / `patch_regex_replace_required` from
`patches/litert-lm/patch-assert.cmake`, which `FATAL_ERROR`s when the pattern
matched nothing (backlog #56). The old pattern printed "Patched …"
unconditionally, so an upstream reformat silently restored the defect the
patch existed to fix — for sentencepiece's duplicate `ABSL_FLAG(minloglevel)`
that means a link-clean `litert_lm_main.exe` that aborts on every run.
`Patches.CmakeNoOpGuards.Tests.ps1` fails any unguarded replace; a genuine
non-source replace opts out with a `patch-assert-exempt` marker AND a reason.

### AVX-512/AMX flags never go in global CXX flags

IREE's dispatched x86 AVX512-base target also needs explicit clang-cl `/clang:-mavx512{f,vl,cd,bw,dq}` options. The global `/clang:-march=x86-64-v3` takes precedence over upstream `/arch:AVX512` in either order. `Set-IreeX86KernelCmakeFlags` adds only that target's CLANG_CL branch before native and cross-host configuration; GNU and MSVC choices stay intact. A missing or changed source block fails; a repeat application preserves the bytes. Do not remove the global baseline, enable extra ISA features globally or disable the kernels to make the build pass.

**AVX-512/AMX flags NEVER go in global CXX flags (final polarity, settled 2026-08-03).** Globally, clang may emit AVX-512 anywhere — the in-tree protoc AND `onnxruntime.dll`'s static initializers both crashed with `STATUS_ILLEGAL_INSTRUCTION` at run/load time on the AVX2-only build host (the import assert catches this). But entirely without the flags, MLAS's arch TUs fail to COMPILE (clang-cl gates intrinsics behind target features; MSVC doesn't). The settled design: `Build-OnnxFromSource.ps1` appends `Get-WindowsTargetKernelSimdFlags -Arch` per-TU (the name this line carried until 2026-08-24, `Get-WindowsX86Avx512Flags`, was a zero-caller compat shim until its deletion on 2026-08-26) to exactly the MLAS arch `FLAGS =` lines in build.ninja post-configure (runtime-dispatched kernels — the only code allowed to assume the features) and **asserts the tagged count against `Get-MlasKernelTuMinimum` — a THROW, not a log**. Two field lessons shape that floor: on aarch64 the x86 pattern matches nothing and a no-match patch *succeeds* (why the pattern is arch-parameterized), and on 2026-08-24 the amd64 lane broke with the floor PRESENT but too low — ORT v1.29.0 added six AVX-512 TUs outside `intrinsics/`, the stale pattern still matched 5 ≥ floor 4, and five kernels failed to compile. Floor rule: **it must be high enough that the previous broken state trips it** (now 8, against the 11 that v1.29.0 matched; the stale pattern's 5 fails loudly). When bumping `ONNXRUNTIME_VERSION`, re-measure BOTH arches' patterns against the new MLAS tree — the 1.29 bump re-measured only aarch64 and amd64 paid for it. Don't "simplify" in either direction.

### Highway's AVX-512 targets: the one disabled set

LiteRT's bazel build passes `--copt=-DHWY_DISABLED_TARGETS=(HWY_AVX10_2|HWY_AVX3_SPR|HWY_AVX3_ZEN4|HWY_AVX3_DL|HWY_AVX3)` on every lane. This is the one exception to "disable the kernels to make the build pass" above, decided by the owner: clang 23 cannot inline Highway 1.4.0's AVX-512 intrinsics in LiteRT's sources, and the build fails without it. Only this set, and only in `Get-LitertLmBazelArg`. The Highway pin and the x86-64-v3 floor stay. Why, and the trade-off: [the Highway entry](windows-media-failures.md#highway-under-clang-22-and-23-requires-target-feature-avx512f).

### The mandatory GStreamer plugin set is a contract, never `auto`

**The mandatory GStreamer plugin set is a CONTRACT, never `auto` (2026-08-07).** `Get-RequiredGstPlugin` (`WindowsGstPlugins.Common.psm1`) is the SINGLE definition of which integrations must exist — `libav`, `opencv`, `onnx`, `webrtc`, `nice`, `tflite` since 2026-08-25 (#128), plus WebRTC's run-time set `dtls`, `srtp`, `sctp`, `rtpmanager`, `openh264` and the gst-plugins-rs `rswebrtc`/`rsrtp` since 2026-10-05 (CON28), and `vpx` since 2026-11-04 (CON183), the same fourteen on BOTH lanes — enforced at four points that must never disagree: the pkg-config pre-flight in `Build-GstreamerFromSource.ps1`, meson features set to `enabled` (meson's `auto` means **skip silently** — never use it; tflite's flag is presence-driven `-Dgst-plugins-bad:tflite=enabled`), a post-install gate that throws (by exact DLL name, `gst<name>.dll`), and smoke-test assertions that fail, ending in a WebRTC loopback. Any arch filtering lives in the CONTRACT, never in a caller — teaching only one enforcement point about an arch would recreate the 2026-07-11 regression. `tensorfilter` is an NNStreamer element, not a GStreamer plugin — never add it to the set. Deliberate exception: `-SkipPluginGate`, which marks the image unshippable. The root causes, per-plugin mechanisms and the hardened export-marker gate: `docs/windows-build-matrix.md` § Mandatory GStreamer plugins (the contract); the cross-lane arch conditionals: `docs/windows-cross-builds.md` § The merge stage on arm64.

### A missing stage artifact is a THROW, not a warning

**A missing stage artifact is a THROW, not a warning.** media-litert once "completed" without `litert_lm_main.exe` (configure had failed; the script only warned) and the degraded image would have shipped through merge/final. Every stage's terminal artifact check must throw (debug escape hatches env-gated, e.g. `LITERTLM_KEEP_BUILD_TREE`).

### The host gets artifacts, never CMake state

**`Sync-FastLocalArtifactsToHost` must keep `CMakeCache.txt` in `/XF` and `CMakeFiles` in `/XD` (2026-09-06).** The Flutter lane builds in a container-local fast root and robocopies the result back onto the bind-mounted host build tree (`Sync-FastLocalArtifactsToHost` in `windows/scripts/modules/WindowsFlutter.Common.psm1` — consumer API, no in-repo caller). A `CMakeCache.txt` is bound to the directory and the generator that wrote it, so copying one back poisons the NEXT run: `flutter build windows --config-only` reconfigures the host tree with the Visual Studio generator, finds the scratch cache and aborts — *"The current CMakeCache.txt directory C:/ws-mnt/build/windows/x64/CMakeCache.txt is different than the directory c:/kataglyphis_fast_build/build/windows/x64 where CMakeCache.txt was created"*, followed by *"Does not match the generator used previously: Ninja"*. `CMakeFiles` is excluded for the same reason. It hid for weeks because the consumer swallowed the exit code and still reported every step green, so the step failed on **every** run without anyone seeing it. Widen the copy with artifacts whenever a consumer needs one; never let build STATE cross back.

A failed copy fails the step. A robocopy exit of 8 or more on either tree throws once both trees were tried, because a file left behind keeps the previous build on the host. `Sync-BuildArtifacts` still only warns on exit 8, since it mirrors a live tree.

### ONNX Runtime has exactly one source: the chain (owner rule 2026-09-23)

**Every ONNX Runtime consumer uses the ORT this chain builds: `Build-OnnxFromSource.ps1` →
`ONNX_ROOT`, plus its wheel in `C:\runtime\wheels`. Never a NuGet package, a PyPI wheel, a
release zip, a plugin-EP wheel, a pyke build or Windows ML's System32 copy — no exceptions.**
Two consumers broke this unseen until 2026-09-23. OpenCV's dnn fetched
`onnxruntime-win-x64-1.25.1.zip` at configure time, and GenAI's `ortlib.cmake` restored
`Microsoft.ML.OnnxRuntime.DirectML` 1.24.4 from a feed; neither was hash-pinned. The image
looked clean both times, because neither copy's DLLs shipped. That is why a gate on the
shipped bytes alone is not enough.

Do not regress any of these:

- **OpenCV** keeps `-DHAVE_ONNXRUNTIME=ON`, the nested-header shim and its CMake hook
  directory. **GenAI** keeps `ORT_HOME` and both `FETCHCONTENT_SOURCE_DIR_*` pointed at the
  empty dir, and never sets `USE_WINML` (it replaces `ORT_HOME` with a Windows ML NuGet ORT).
- **Every consumer build ends in `Assert-ChainOrtOnly`** (G2), with at least one log, before
  its tree is removed: OpenCV, GenAI, FFmpeg, GStreamer and the AMD GPU EP.
  `WindowsOrtProvenance.Build.psm1` reaches those five RUNs as a per-file mount at
  `C:\bkmnt\ortmods\` only. Never put it in `buildmods`, `migraphxmods`,
  `WindowsSourceBuild.Common` or `Build-MediaCoreAll.ps1`, and never merge it into the
  census module: one edit would re-key five compile RUNs.
- **Smoke section 25 (the ORT census) and its STAMP assertion stay armed** on every lane,
  the arm64 bundle included. An exemption goes into `$ortCensusExemption` with a reason, and
  an in-box Windows ML ORT is never exempted (`INBOX` refuses it). Never delete or patch
  files under `C:\Windows` in a layer (fix11 refuses a line doing so to an ORT or Windows
  ML file); a base that ships one keeps the previous `WINDOWS_BASE_DIGEST`:
  [§ The in-box ONNX Runtime](onnxruntime-single-source.md#the-in-box-onnx-runtime-windows-ml).
  Its `$script:OrtPathMarker` matches a whole NUL-terminated source path, never the bare
  directory, which `oxidant.dll` carries as a string:
  [§ What "the chain ORT" is](onnxruntime-single-source.md#what-the-chain-ort-is).
  A PE that exports `OrtGetApiBase` (not as a forwarder) is an ORT instance under any name:
  [§ An ORT under another name](onnxruntime-single-source.md#an-ort-under-another-name).
- **Section 19's crate-env row and section 21's DirectML and chain-wheel checks** run on
  every amd64 lane, with no lane condition above them.
- **`WindowsOnnx.Common` refuses NuGet ORT**, and the WebGPU EP is the static plugin in the chain
  onnxruntime.dll, never installed as a plugin wheel.
- **ORT provider DLLs stay in `ONNX_ROOT\bin` beside `onnxruntime.dll`**, where the core loads
  them from. `Move-OrtProviderBesideCore` moves each `onnxruntime_providers_*` out of `lib` after
  the install, and the image smoke (`Test-Container.ps1`) fails any left there. Import libraries
  stay in `lib`. Consumer layout:
  [consumer-image-contract.md](consumer-image-contract.md#native-dll-provenance).
- **Renaming a gate function** means updating `F11_GATE_CALLS` in
  `linux/scripts/verify-critical-fixes.sh` in the same change. fix11 also greps this
  heading verbatim, so do not reword it.

The six guards, every consumer, the stamp contract and what each guard does NOT cover:
[`onnxruntime-single-source.md`](onnxruntime-single-source.md). The Linux side of the rule
is [§ The rules on Linux](onnxruntime-single-source.md#the-rules-on-linux).

### A build-host setting is an ARG, never ENV — the publish gate refuses one

**Anything that describes the BUILD HOST reaches a RUN as an ARG and never lands in an
ENV (2026-09-23).** `:winamd64` shipped `SCCACHE_WEBDAV_ENDPOINT=http://<webdav-lan-ip>:5000`
from four ENV blocks, and on every consumer runner sccache 0.18 died on the unreachable
endpoint, so CMake reported clang-cl broken. Do not regress any of these:

- **The cache's endpoints, bucket, region, chain and key are env secret mounts, never an
  ARG or ENV (2026-10-20).** BuildKit writes an ARG's value into the image history, so an
  ARG is a leak too; the static lint refuses one, and the history gate refuses an image
  whose history names one. Every compiling RUN mounts all eight (`Get-BkSccacheSecretMount`),
  the base's preseed RUN the WebDAV one as `VULKAN_PRESEED_ENDPOINT`. Never "restore" one
  as an empty ENV: that is the shape that leaked. `SCCACHE_FORCE_LOCAL`, which names no
  host, stays an ARG with no default.
- **A new compiling RUN** (one mounting both `C:\sccache` and `C:\sccache-logs`) mounts
  `id=sccache_webdav_endpoint,env=SCCACHE_WEBDAV_ENDPOINT`, or the static lint fails it —
  without it the RUN compiles uncached and says nothing.
- **The publish gate stays armed at all three points**: on every `BASE_IMAGE` a stage
  inherits that the run did not build (in `Invoke-BkStage`, before the solve), on the
  fresh toolchain, and on the final image after the smoke gate and before any export or
  push. `-SkipSmokeGate` skips none of them. An ENV crosses FROM, so a parent built
  before a fix carries the leak into every stage after it; restart a chain across such
  a fix, never resume one. Never give the gate an ARG after FROM or route it through the
  entrypoint; either changes the environment it grades.
- **The same holds for any future build-host knob** — a LAN mirror, a proxy, a cache
  server: a secret mount, never an ARG or ENV. The gates refuse a LAN address in any ENV
  value and in the image history.

The table of which sccache variables ship and why, the four gates and what they cannot
see (other hostnames, files):
[`windows-build-resources.md` § What the published image carries](windows-build-resources.md#what-the-published-image-carries).

---

## Diagnosing: probes and evidence

### When a probe says the product is broken, suspect the probe first

**When a probe says the product is broken, suspect the probe first — and
always run a known-good control.** Three probes lied on 2026-08-14 before one
told the truth, each looking exactly like a product defect:
(1) a hand-rolled `[DllImport("kernel32")] LoadLibraryW(string)` marshals
`string` as **ANSI** by default, so a UTF-16 API answered "module not found"
(126) for all 14 TensorRT DLLs — the repo's `Assert-DllLoads`
(`WindowsSmokeTest.Common.psm1`) has always declared
`CharSet=CharSet.Unicode`; **use the existing helper, don't re-declare
P/Invoke**. (2) A hand-written probe Dockerfile without `# escape=\`` let the
default `\` escape eat the `s` in `target=C:\sccache`, so a cache mount
silently did not exist. (3) `/Fo:C:\x.obj` (colon) makes sccache build
`C:\:C:\x.obj` and fail with a misleading "failed to zip up compiler outputs";
MSVC syntax is `/Fo<path>`. In each case the control is what exposed it — a
`VCRUNTIME140.dll` that obviously loads in an MSVC-built image, a mount that
should exist. **A probe with no control cannot distinguish "broken product"
from "broken probe".**

The cross-wheel fixture exposed another boundary on 2026-10-22: its wheel helper
returned forward slashes that PowerShell accepted, but CMD `COPY` rejected the
existing source. Normalize with `[IO.Path]::GetFullPath` at that command boundary;
the original copy fails and the normalized control succeeds. The affected suite
still checks the real cross-build platform argument, including its mutation.

### Reproducing the ENVIRONMENT is not reproducing the FAILURE

**A probe that reproduces the ENVIRONMENT does not necessarily reproduce the
FAILURE — and until it does, it can clear nothing.** `Test-SccacheWrite.ps1`
ran the real image, the real cache mount ids and the real ENV, and for two days
every configuration it pronounced clean then failed in the next 90-minute
build: a repaired cache tree, a fresh `SCCACHE_DIR`, the multilevel chain,
16-way concurrency, 239-character paths. It was not lying — its writes really
did succeed. It was simply too SMALL: the defect needs ~250 objects written
into a directory a PREVIOUS container populated, and every section until then
wrote a single object. Two rules from that: (a) treat a green probe as a hypothesis to test
in a real build, never as clearance — only per-stage `--show-stats` numbers
from a build settled anything here; (b) when a probe and the product disagree,
the next move is to make the probe BIGGER along the dimension you have not
varied, not to trust it. See backlog #99 for the full list of dead hypotheses.

### A probe can destroy its own experiment

**A probe can destroy its own experiment — read the setup output, not just the
verdict.** The same script sweeps anything in the cache root that is not a hex
bucket off the mount as debris; that quietly deleted the inheritance fixture a
later section depended on, and the run reported "0 files inherited" — which
reads as "the cache mount lost 250 objects", i.e. exactly backwards.
The directory listing printed at the top of the log is what exposed it. Keep
fixtures on an explicit allow-list (`$probeOwned`), and when a probe's result
is surprising, check what the probe DID to the system before believing what it
says about the system.

### Aggregate evidence has a shelf life

**Aggregate evidence has a SHELF LIFE — check the newest sample's timestamp
against the last fix.** The log forensics concluded "sccache has never
worked" from 0 hits / 189,861 failed writes across 94 stat blocks. Every one
of those samples predated the dufs SYSTEM-service migration on the same day,
and no run since had exercised sccache — a direct probe showed
miss → store → HIT with 0 write errors. Confident conclusions about a state
that no longer exists are the failure mode of corpus-wide aggregation; date
the newest sample before trusting the aggregate.

---

## Logs

### Log stamps are UTC, never `Get-Date -Format u`

Stamp a structured log line with `[datetime]::UtcNow`. `Get-Date -Format u` prints local time under a `Z`, and sccache's own lines are UTC, so a local stamp is off by the host's offset. [Incident](windows-compile-failures.md#console-times-carry-a-z-but-are-local-time).

### A session's completion runs once

`Complete-SccacheServerSession` runs once per session. A second call restarts the server the first one stopped, reads zero counters, and passes its check as idle. [Incident](windows-compile-failures.md#sccache-s3-check-reports-zero-compiles-right-after-a-fail).

### A daemon's log is only as durable as its last flush

The standalone OpenCV GStreamer plugin writes its component stats, then calls
`Complete-SccacheServerSession` before deleting its source. Its automatic server
start must append to the preceding GStreamer log; an explicit
`Start-SccacheServerSession` would truncate that evidence. The structural suite
`SourceBuild.OpencvPluginCache.Tests.ps1` proves call order, not runtime flushes.

Never pass `--no-cache` to a retained cache-log export, even with `readonly`:
BuildKit 0.33 resets cache-mount associations before that command executes.
Use a consumed per-run ARG nonce to force the copy without discarding the mount.

**A daemon's log is only as durable as its last flush — stop the server before
the RUN ends.** `SCCACHE_ERROR_LOG` is written by the sccache SERVER, and
`SCCACHE_IDLE_TIMEOUT=0` means it never exits on its own, so BuildKit tears
the RUN's process tree down with the log still buffered and nothing reaches
the mount. `Complete-SourceBuildChain` now calls `sccache --stop-server` as
the chain epilogue (after every `Write-SccacheStatsToStderr`, which needs a
live server), which also flushes the async webdav write-through tail.
`Invoke-SourceBuildChain`'s prologue is the other half: it stops the server,
**truncates the error log**, and starts the server explicitly from `C:\`. The
truncation is not tidiness — the log lives on a SHARED mount and only appends,
so the epilogue's dump was replaying a PREVIOUS run's failures verbatim
(50,928 lines / 12,413 error lines) and cost a full false alarm before anyone
compared its timestamps to the run's start time. Dump `-Last N`, never
`-First N`, on any log that accumulates.
**Diagnostic value of this one:** the path, the level and the mount were all
correct for days while three separate hypotheses were chased — LRU pruning,
wrong location, unset `SCCACHE_LOG` — because a hand probe that waits a few
seconds with the server alive ALWAYS saw content, and a real build never did.
When a log is empty only after real runs, suspect lifetime before correctness.

### Never put a log inside a directory another tool prunes

**Never put a log inside a directory some OTHER tool owns and prunes.**
`SCCACHE_ERROR_LOG` was set to `C:\sccache\logs\sccache-error.log` — inside
`SCCACHE_DIR`, the directory sccache itself manages by LRU. The dir-creation
code runs, the cache mount persists (236 MB of content survived), and the
`logs\` directory is gone anyway: sccache pruned it. **That is why sccache's
own error log was unobtainable through an entire multi-day investigation** —
it was deleted by design, not lost by accident, and its absence is what left
the genai write failures undiagnosable (backlog #90). It now lives on its
**own** cache mount — `C:\sccache-logs` (`id=sccache-logs-winamd64`), mounted
next to the sccache mount on every compiling RUN — and is listed in
`windows/buildkitd.toml`'s tier-0 inventory, which must stay in step with that
budget. Sibling rule to the one below: a log must live where nothing else has
a delete policy over it.

### A build log written inside the build dir dies with the solve

**A build log written inside the build dir DIES WITH THE SOLVE — always use
`Get-PersistentBuildLogPath`.** When a vertex fails, BuildKit discards the
container filesystem, so a log at `$buildDir\x-build.log` is gone exactly
when it is needed and the only diagnosis left is the 50-line tail
`Invoke-NinjaBuildWithRetry` prints. The helper
(`WindowsSourceBuild.Common.psm1`) therefore puts logs on the persistent
**`C:\sccache-logs`** mount (derived from `SCCACHE_ERROR_LOG`'s parent, so the
two cannot drift apart) with one `.prev` generation, falling back to the build
dir only when no mount exists. **Never `$SCCACHE_DIR\logs`** — it wrote build
logs straight into sccache's own LRU-managed cache ROOT, which is the same
mistake #90 had already fixed for the error log; corrected 2026-08-16. Pass the result as `-LogFile`; never hand-roll the path, and never
omit `-LogFile` (the ONNX GenAI builder did, and produced no ninja log at all).
This lived as ONE inline block in `Build-OnnxFromSource.ps1` for months while
opencv/iree/tvm/litert silently lost their logs — hence a shared helper
(backlog #43). Corollary of the owner's standing "never swallow logs" rule.

### Never swallow logs — display may truncate, persistence must not

**NEVER swallow logs — display may truncate, persistence must not (owner
directive 2026-08-10).** Every tool that shows `-Last N` lines Tee's the
FULL stream to `out\build-logs\` first and prints the path; sccache's
server error log persists on its OWN cache mount
(`SCCACHE_ERROR_LOG=C:\sccache-logs\sccache-error.log` in
Dockerfile.media-builder — NOT inside `SCCACHE_DIR`, see #90 — the 2026-08-10 nvcc-decomposition postmortem had
only client-side 10054s because the server died with its logs); build
stats go to STDERR (survives the step-log clip); and
`BUILDKIT_STEP_LOG_MAX_SIZE=-1`/`MAX_SPEED=-1` on the buildkitd service is
a REQUIRED host setting — a Stevedore reinstall/repair wipes the service
env silently (found empty 2026-08-10; that clip hid guard verdicts and
stats for three runs). `Build-Buildkit.ps1` refuses to launch without
`MAX_SIZE=-1` (`Assert-BuildkitdStepLogEnv`; `-SkipStepLogGate` skips it for
one launch). Verify with `Install-NewHost.ps1 -ReportOnly`;
re-apply + `Restart-Service buildkitd` only between builds.

---

## Layers, scratch and image size

### Scratch must be scrubbed INSIDE the layer that created it

**Scratch must be scrubbed INSIDE the layer that created it — image layers
are additive.** Deleting package-manager scratch (NuGet restore, pip cache,
`%TEMP%`, INetCache) from a LATER layer only writes a whiteout; the bytes
still ship. Until 2026-08-07 only the last media-core partition scrubbed, so
the onnx/opencv/ffmpeg/litert/tvm/gstreamer layers each carried their own
forever. Every chain wrapper now takes `-ScrubAfter` and every heavy RUN in
the BK lane passes it; the shared epilogue is `Complete-SourceBuildChain`.
Safe because `Clear-BuildScratch` targets `$env:TEMP` (the container profile
temp) — `Install-Vs.ps1` repoints `$env:TEMP` to `C:\temp` but only inside its
own process in the base layer, so `C:\temp\cpython` and the mounted
script/patch trees are never touched. **Check that before widening it
further**: a scrub of `C:\temp` would delete the CPython tree the merge stage
fans in.

The default QNN extraction at `TEMP_DIR/qnn-sdk-extract` is a separate required
scrub after all selected source components have copied their runtime payloads.
Remove only that leaf, retain the cached SDK archive and CPython tree, and fail
before export on a relative root, reparse metadata, a removal error or a remaining
extraction tree. Other container-profile scratch remains best-effort.

### A committed layer can never be shrunk later

**A committed layer can never be shrunk later, so scrub INSIDE the container.** The BK lane — the only lane since 2026-08-31 — passes `-ScrubAfter` to the media branch and merge/GStreamer runs (`Clear-BuildScratch`: pip cache, `~\.nuget`, `%TEMP%`, INetCache). It was added there first; the classic lane went without it until 2026-08-07 and shipped debris the BK lane's images did not. Source trees are a separate mechanism — each leaf script calls `Remove-SourceBuildTree` itself. The toolchain stage is excluded on purpose: its CPython tree at `C:\temp\cpython` IS the deliverable.

### Preserve committed line endings when editing a COPY'd `.psm1`/`.ps1`

**Preserve committed line endings when editing a COPY'd `.psm1`/`.ps1`.** Media modules are LF, some build scripts CRLF; `core.autocrlf=true` plus some editors can flip a whole file, busting the media layer cache. `.gitattributes` pins these `-text`; after editing, confirm `git diff` shows only your change, not a whole-file EOL flip.

### Windows images have a hard 125-layer cap

**Windows images have a HARD 125-layer cap — it binds any image LOADED INTO DOCKER, whichever builder produced it.** The final stage died with `max depth exceeded` on 2026-08-03 because the merge Dockerfile carried ~28 separate `ENV` lines, one layer apiece, under the since-deleted classic builder. BuildKit keeps metadata in the image config, so a BK solve spends layers only on `RUN`/`COPY`/`ADD` — but `-FinalTar` hands the result to `docker load`, which enforces the ceiling again. Rule: in every windows Dockerfile, consolidate ENV/metadata into single instructions (see `Dockerfile.media-merge-builder`'s one big ENV, layers 114→86). When adding stages/instructions, check headroom: `docker inspect <tag> --format '{{len .RootFS.Layers}}'` chain-wide; the final image currently sits at **~75 layers** (settled 2026-08-28 by counting the inherited chain's RUN+COPY+ADD+ENV instructions: base 16 + nvidia 3 + toolchain 4 + media-merge 15 + torch 3 + final 2 = 43, plus 20 ENV layers and ~12 from the servercore base = ~75). The earlier "~108/125" figure was the pre-ENV-consolidation count — the merge-builder's 28 ENV lines → 5 blocks alone removed ~23 layers.

### A layer that replaces a lower layer's file stores its name lowercased

**A Windows container layer that deletes or moves away a file or directory a lower layer holds, then creates the same name again, stores the new entry lowercased.** Measured 2026-10-07 in buildctl solves on servercore ltsc2025 (BuildKit v0.33.0, containerd v2.4): `Diff.py` came back as `diff.py`, and a moved-away `DirUp` as `dirup`. An in-place overwrite keeps the name. So do a rename, a delete and recreate of a file the same layer created, and a delete and a create in two different layers. BuildKit's `COPY` replaces every file it overwrites, so a `COPY` lowercases each file that already exists at its destination. Directories it merges into keep their names.

NTFS opens either spelling, so nothing notices, until CPython's import, which compares the directory listing exactly. The fan-in's two site-packages COPYs shipped `Cython\shadow.py`, and `import Cython` failed in the published image ([failure mode](windows-stall-failures.md#a-python-module-imports-nowhere-though-its-distribution-is-installed)). Rules:

- **Never fan two trees that share files into one path with `COPY`.** Merge them in one `RUN` from bind mounts with an in-place copy, as the media fan-in does with `Merge-SitePackageTree`. Bind a stage with one `RUN` layer over the branch image, not the image itself ([failure mode](windows-stall-failures.md#a-bind-mount-of-a-branch-image-lists-its-files-but-opens-none)).
- **Install a Python distribution once, in the layer that needs it.** A `pip install --force-reinstall`, or an upgrade over a lower layer's install, moves the old package away and creates it again, so its top-level names come back lowercased.
- **The RECORD check is the gate.** `Find-RecordCaseMismatch` runs at the end of the merge and in the smoke gate's section 2 over the base interpreter.

### `docker commit` inherits the container's `Cmd`

> **HISTORICAL since 2026-08-31** — no run+commit site remains in the repo
> (`build.ps1` and `Invoke-RunCommitStage` are deleted). Kept because nothing
> gates this: a re-introduced `docker commit` would repeat it silently.

**`docker commit` inherits the container's `Cmd` — always commit with `--change 'CMD ["pwsh"]'` (classic lane, fixed 2026-08-07).** The run+commit stages launched the container with a build-script argv, and `commit` captured it as the image's `CMD`: `local/kataglyphis:windows-media` and `windows-torch` shipped a `CMD` that RE-RUNS the GStreamer build, so `docker run -it local/kataglyphis:windows-media` starts recompiling over `C:\runtime` instead of opening a shell. The FINAL image was never affected (a Dockerfile `ENTRYPOINT` resets an inherited `CMD`), which is why it hid for months. Any new run+commit site must carry the same `--change`.

---

## Lanes, isolation and CPU

### media-core builds via run+commit — never re-add `--isolation process`

> **HISTORICAL since 2026-08-31** — `Invoke-RunCommitStage` was deleted with
> `build.ps1`; media-core is a plain BK solve at full CPU count. The
> `docker build` finding below is still true of this host, and the re-test
> pointer is still a valid hand run.

**media-core built via run+commit for CPU parallelism — never re-add `--isolation process`.** `docker build` is 2-CPU-capped here and process isolation **cannot commit layers** (`hcsshim::ActivateLayer 0x20`, reproduced even for a 100 MB dummy). media-core therefore ran as `docker run --isolation hyperv --cpu-count $MediaCoreCpus` + `docker commit` (`Invoke-RunCommitStage`) — the only way to get >2 CPUs *and* a committable image. Regression symptom of the era: `-j2` in `out\windows-build-logs\media-core.log`, or `ActivateLayer` on any commit. Full rationale: `docs/windows-build-lanes.md` § Build isolation and CPU parallelism. **Before assuming this is still needed after a Docker/Windows/base-image upgrade, re-check with `windows/scripts/diagnostics/Test-ProcessIsolationCommit.ps1`** — if it reports `BUG GONE`, process isolation for `docker build` is usable again and the workaround can be retired (see [`windows-build-lanes.md`](windows-build-lanes.md) § Re-testing process isolation on new versions).

### Parallelism is memory-bounded, not CPU-bounded

**Parallelism is memory-bounded, not CPU-bounded — and the defaults ARE the max.** `Get-BuildJobCount = min(ProcessorCount, MEMORY_LIMIT_GB / MemGBPerJob)`; every BK RUN is process-isolated and sees all host logical processors (32 here). ONNX is tuned to ~4 GB/job (its CUDA/AVX-512 TUs are the RAM-heaviest; the `-j2` incremental retry absorbs the occasional OOM) → ~`-j10` at the auto-detected `-MediaMemoryGb 39` (`61 GB usable − 22 GB host reserve`). **Do not "optimize" by raising the memory cap or cutting `-HostReserveGb`**: the verified maximum envelope for this host (32 CPUs / 39 GB; media-core bottomed the host at 0.2 GB free and survived; 53 GB deadlocked it) is documented in `docs/windows-build-resources.md` § Maximum resource envelope — average CPU of ~35–45 % during compiles is the expected memory-bound signature, not a tuning failure. **You cannot reach `-j32` on ONNX**: 32 heavy TUs need ~128+ GB — RAM per job, not core count, is the ceiling; the real speed levers are more physical RAM and the sccache WebDAV remote. **The local L0 disk tier is DISABLED BY DEFAULT since 2026-08-16 — and the fault is BuildKit, not sccache.** A BuildKit cache mount on Windows loses writes once its directory holds objects an EARLIER RUN wrote: 158 of 250 failed on the mount vs 0 of 250 into a plain container directory, same program, same moment; a FRESH directory on the same mount takes all 250. That is why opencv/genai (which inherit onnx's cache dir) failed ~100 % of writes while onnx, filling its own, failed 1.9 %. `SCCACHE_MULTILEVEL_CHAIN` is an ARG with no default in every compiling stage (unset means WebDAV only); restore `disk,webdav` with `-BuildArg SCCACHE_MULTILEVEL_CHAIN=disk,webdav` only after re-verifying against a newer buildkit (recipe: `Test-SccacheWrite.ps1` in `docs/windows-builds.md`; full measurement: `docs/windows-backlog-archive-2026-08-17.md` § P0d, #99). Do not "fix" this in sccache.

### `buildctl` builds (non-admin), `nerdctl` runs and inspects (admin)

**BOTH lanes are supported: `buildctl` (NON-ADMIN) builds the chain, `nerdctl`
(ADMIN, always) runs/inspects/administers — and can build too.** Verified
2026-08-07: `nerdctl build` with `BUILDKIT_HOST=npipe:////./pipe/buildkitd`
produced and stored an image; `nerdctl run --network nat` gets a routable IP.
**The admin requirement is upstream, not a misconfiguration** — nerdctl opens
`\\.\pipe\containerd-containerd` for EVERY subcommand (even
`build --output type=tar`), and containerd has no `--group` equivalent to
buildkitd's `--group docker-users`; checked against its full flag set and
default config, `--address` only moves the pipe. Do NOT attempt pipe-ACL
hacks (recreated on every restart; containerd access is machine-admin) and do
NOT re-litigate this — the legitimate route is an upstream containerd feature
request. The chain keeps using `buildctl` deliberately: `nerdctl build` is a
wrapper around the same buildkitd, does not expose the load-bearing
`--opt image-resolve-mode=local`, and would force every unattended build to
run elevated. Always pass `--namespace buildkit` (the `bk-*` images live
there). Recipes + traps: `docs/windows-build-lanes.md` § nerdctl lane.

### Never pass a command to `nerdctl run` of an image with an ENTRYPOINT

**Never pass a command to a nerdctl `run` of an image that has an
`ENTRYPOINT`** — it is appended as entrypoint ARGUMENTS, not substituted. On
`bk-winamd64` that exits `255` instantly and leaves a container whose
`rm -f` then BLOCKS for up to 45 minutes, because the patched shim waits for
a teardown instead of force-terminating (right for builds, painful
interactively). Use no command (the final image's `entrypoint.cmd` starts
pwsh itself) or `--entrypoint`. Zombie recovery, safe only when the container
did no real filesystem work:
`Get-Process containerd-shim-runhcs-v1,CExecSvc | Stop-Process -Force` then
`rm -f` again. Exit `3221225786` = `0xC000013A` = the container was Ctrl+C'd.

### `Invoke-BkStage -MaxAttempts` — the media merge stage passes 5

**`Invoke-BkStage -MaxAttempts` defaults to 3; the media MERGE stage passes
5.** It fans in three branch images, so it does far more mount work than any
other stage and flakes proportionally — 2026-08-06 it burned its whole
3-attempt budget (two `failed to mount {windows-layer}` failures, green only
on the last try). Retries are cheap: completed RUN vertices stay cached, only
the failed finalize/export re-runs. Raise the per-stage budget rather than
the global default.
The fake-buildctl retry fixture exercises default three, media five and a
fifth-attempt failure; stage argument preparation must keep the bound on the
retry loop and pass it to `Invoke-TransientCooldown`.

### The classic lane's fallback needs a RUNNING dockerd

> **HISTORICAL since 2026-08-26** — this no longer guards a usable lane; `build.ps1`
> was retired then and deleted 2026-08-31 (rationale:
> [windows-build-lanes.md](windows-build-lanes.md)). Kept
> because the *host* observation below is still true and still bites `docker.exe`
> publish/inspect work: a Stevedore host can have `docker` on PATH with the daemon
> Stopped. Heading unchanged on purpose — it is a live anchor target.

**The classic docker lane's "always-working fallback" needs a RUNNING
daemon, and on a Stevedore host that daemon is the `stevedore` SERVICE.**
`stevedore` IS dockerd (`...\Stevedore\dockerd.exe --run-service
--service-name stevedore --host npipe:...dockerDesktopWindowsEngine
--containerd=npipe:...`). Found **Stopped** on 2026-08-07 while the BuildKit
lane ran happily — i.e. the documented fallback was unavailable and nothing
said so. `docker.exe` sitting on PATH proves nothing — and since 2026-08-31
**nothing fail-fasts on it**: `Assert-DockerDaemon` was deleted with
`build.ps1`. `Test-HostSetup.ps1` reports the service state (WARN:
"docker.exe publish/inspect unavailable"), which is the only check left.
Starting it is NOT a safe reflex:
a dockerd start recreates the nat HNS network and can move the subnet out
from under `0-containerd-nat.conf`, leaving BuildKit containers with
unroutable IPs — so start it deliberately, then RE-CHECK the CNI subnet
(`Build-Buildkit.ps1` fail-fasts on that drift with the exact fix).

### Two BK-driver guards to know before debugging around them

**Two guards added 2026-08-07 that change how the BK driver behaves — know they exist before debugging around them.** (1) `Invoke-TransientCooldown` now takes `-PreviousTail` and **refuses to retry a byte-identical failure**: a flake changes between attempts, a poisoned snapshot does not, and the old behaviour burned the whole retry budget on `ImportLayer 0xb7`. The comparison strips buildkit's per-line elapsed-time prefixes, which differ every attempt. One class is retried even when identical: snapshot-mount contention (`failed to mount {windows-layer`, `failed to calculate checksum of ref`; `-RetryDespiteIdenticalPattern`), measured to go green on a later attempt. (2) `Invoke-BkStage` gates **disk per stage** with a stage-aware floor (`Get-StageDiskFloorGb`: 60 GB for the CUDA sdk, 55 for the ONNX solve, 40–45 for the rest; recalibrated since the first table's 80 GB media floor refused a good rebuild — [`windows-build-lanes.md` § Driver preflight gates and isolation policy](windows-build-lanes.md#driver-preflight-gates-and-isolation-policy)) because the start-of-run check passed at 164 GB while the chain still walked to 23 GB inside one heavy stage. Both honour the existing override switches; both were BK-only when added, and since 2026-08-31 there is no other driver to differ from.

---

## Container networking (CNI)

### The CNI nat config must exist as BOTH `.conf` AND `.conflist`

**The CNI nat config must exist as BOTH `0-containerd-nat.conf` AND
`0-containerd-nat.conflist` — the two clients disagree and each breaks
silently without its own file. NEVER "convert" one into the other.**
- **buildkitd needs the `.conf`.** Without it, RUN steps get **no network
  adapter at all** — not a DNS problem: measured 2026-08-07 with a probe
  container, `ipconfig` was EMPTY and a raw TCP connect to a literal GitHub IP
  returned *"unreachable network"*; the containerd debug log showed the
  `HcsCreateComputeSystem` spec for `buildkitsandbox` with Storage,
  MappedDirectories and MappedPipes but **no networking block**. Surfaces as
  `Could not resolve host: github.com` at the first downloading RUN.
- **nerdctl needs the `.conflist`.** It indexes `plugins[0]` with no length
  check and dies `index out of range [0] with length 0`, in `network create`
  (`netutil_windows.go:40`) AND in `run` (`container_network_manager.go:857`).
  Upstream nerdctl bug (it should return an error), worth reporting.

**This entry previously said the opposite** ("containerd and BuildKit read
either") and that error cost a launched chain on 2026-08-07: the `.conf` was
converted away to fix nerdctl, which silently killed buildkitd's networking,
and nothing caught it because no chain build ran in between. Restoring the
`.conf` beside the `.conflist` + `Restart-Service buildkitd -Force` fixed it
on the spot (IPv4 172.31.44.107, GW 172.31.32.1, DNS `<router-lan-ip>`,
github.com resolved). `Build-Buildkit.ps1` now fail-fasts via
`Get-CniConfFormIssue`. **When you edit one file, edit both** — nothing
detects the two drifting apart in CONTENT, only absence.

Two guards, two different failures, do not conflate them:
`Get-CniNatSubnetDrift` judges only subnet-vs-adapter drift and reads
`.conflist` then `.conf` (its "file absent = nothing to judge" contract means
a conf under any other name silently disables it — and it passed green the
entire time the lane had no network). `Get-CniConfFormIssue` judges presence
of the form each client needs. ALWAYS re-run a network canary after touching
either file — it is load-bearing for every media compile via sccache.

### The CNI `.conf` is DERIVED from the `.conflist`, not hand-edited

**The CNI `.conf` is DERIVED from the `.conflist`, not hand-edited (2026-08-07).** `Set-ContainerdConfig.ps1` rewrites it via `ConvertFrom-CniConfList` whenever the two differ, so the two forms the clients each require cannot drift in content. Edit the **`.conflist`** and re-run that script; a multi-plugin conflist is refused rather than truncated to `plugins[0]`.

---

## Build inputs and toolchain

### TVM builds its OWN minimal LLVM — do not "simplify" it away

**TVM builds its OWN minimal LLVM (#47, 2026-08-17) — do not "simplify" it
away.** Scoop's LLVM (official Windows installer) ships NO `llvm-config.exe`
and no dev libs anywhere (probed: 0 hits), so every earlier Windows TVM was
silently `USE_LLVM=OFF` — no CPU codegen, `tvm.build` for llvm targets dies
at runtime. The official `clang+llvm-*-windows-msvc` dev tarball is NOT the
fix: its static libs are /MT and want `xml2s.lib`, fatally mismatched
against this /MD chain (verified by one link attempt). The heal in
`Build-TvmFromSource.ps1` builds a SHA-pinned llvm-project from source
(targets from `Get-TvmLlvmTargetList`: `X86;AArch64;NVPTX`, plus `AMDGPU` on the
ROCm spike; no xml2/zlib/tests, `LLVM_ENABLE_DIA_SDK=OFF` — no ATL in these
Build Tools, RTTI ON, full-`:FILEPATH` archiver) and passes
`USE_LLVM=<path>/llvm-config.exe`. Since the patched toolchain LLVM
(`C:\llvm-patched`, `AArch64;X86`) sits first on PATH on amd64, TVM links that one,
and the heal runs only under `-StockLlvm` and on the rocm lane's `TVM_ROCM=1`
spike, where `Get-TvmLlvmChoice` treats a PATH llvm-config without AMDGPU as absent.
Keep the heal: it is the spike's only AMDGPU-capable LLVM. The ~6 min sccache-warm
figure is for the `X86;AArch64;NVPTX` build; with AMDGPU it is unmeasured.

### freedesktop/videolan GitLab downloads must go through `Invoke-WrapDownload`

**freedesktop/videolan GitLab downloads MUST go through
`Invoke-WrapDownload`** (curl-native UA + gzip/bzip2 magic-byte check, in
`WindowsMeson.Common.psm1` since #134 — a merge-lane leaf module, NOT in the
shared `buildmods` closure) — the Anubis anti-scraper in front of
those hosts answers browser UAs without JS with an HTTP-200 HTML challenge
page, which is exactly what the shared `Invoke-DownloadWithRetry` sends by default.
SourceForge does the same to that agent, so `Install-Nsis.ps1` passes
`-UserAgent 'kataglyphis-build'`; Anubis needs curl's own agent, so the wraps keep their helper.
Also strip `.git` from GitLab `/-/archive/` URLs (with it, GitLab serves
HTML even to curl). Both burned a merge run each on 2026-08-17; do not
"unify" wrap fetching back onto the shared helper.

### graphene needs `-Dgraphene:sse2=false` plus the meson.build patch

**graphene builds only with `-Dgraphene:sse2=false` plus the post-setup
meson.build patch** dropping its `-Werror=undef` (it outranks our c_args —
last flag wins; clang-cl defines no `__GNUC__`, and its MSVC SIMD path
calls SSE4.1 intrinsics unguarded). graphene entered the build for the
FIRST time when #88 made every wrap actually arrive — expect more
first-ever subprojects to surface clang-cl corners after wrap fixes.

### In `RUN --mount=...,from=<stage>` the SOURCE path is Unix-style

**In `RUN --mount=...,from=<stage>` the SOURCE path is Unix-style with NO
drive letter, even on Windows containers.** `source=C:\bkmods` is normalised
to `/C:/bkmods` and fails the solve with `failed to calculate checksum of ref
...: "/C:/bkmods": not found` — it is a PARSE-time/cache-key failure, so it
dies the moment the stage is reached, not inside the container. Write
`source=/bkmods`; the COPY that populates the stage keeps the Windows form
(`C:\bkmods`), and `target=` stays Windows-shaped too. Only the from-stage
source is Unix. Cost a chain launch on 2026-08-07 (`buildmods` closure stage
in Dockerfile.media-builder / .media-merge-builder). Verify a from-stage
mount with a `Test-Path` assertion through it, NOT with `Get-ChildItem` — an
empty mount lists cleanly and exits 0, so a bare listing proves nothing.

### Copied module stages need a readable view

End every stage that copies a narrow module closure into `C:\bkmods` with
`RUN cmd /c exit 0`, after its last `COPY`. This includes shared media,
TVM-private, merge, MIGraphX and llama module stages. Media-core and both LiteRT
build RUNs mount the same seven shared modules as individual checkout files;
TVM adds its private leaf module. Other consumers retain their source views.
Do not replace direct delivery with a cached directory view or a whole host
module-directory mount.
An external-image module stage still redeclares
`ARG WINDOWS_TARGET_ARCH=amd64` before its view `RUN`; the TVM-private stage
inherits that scope from the shared module stage. Product stages retain their
existing parents, so these intermediate
layers do not enter delivered image ancestry. Do not widen a closure or replace
the workaround with `--no-cache`, a compiler-cache reset or a daemon restart.

On 2026-11-17 the seven cached modules were listed but could not be opened
before Hailo and ONNX compilation. The failure recurred after a successful
regular-only cleanup that retained all image tags and compiler-cache IDs.
An empty source-view layer made the same module bytes readable; the kernel
cause and a causal link to pruning remain unproven. The structural suite checks
all five module stages and the final instruction order; only an engine probe
and subsequent real builds establish mounted-file readability and image acceptance.
The portable [mount harness](../windows/scripts/tests/BuildKit.MountStub.Tests.ps1)
executes the view mutations on Linux and Windows; the Pester module-closure
suite remains part of the complete Windows run. ROCm structure checks read
module COPYs from their named source stage and pin defaults from the compiling
stage; arguments or comments between FROM and COPY do not end a closure.

On 2026-11-19 the complete NVIDIA run failed before LiteRT compilation even
with the cached COPY and final view RUN present. An engine control reproduced
the unreadable view on the actual pinned toolchain. Delivering the identical
seven modules per file allowed reads and imports, including in an inherited
RUN. Both `Build-LitertAll.ps1` and `Build-LitertWheelBazel.ps1` therefore use
direct file mounts at `C:\bkmnt\modules`; all other source views remain.
The portable harness checks both complete closures and rejects the cached
directory form. These structural and read/import controls do not prove a
complete LiteRT build, all architectures or a kernel cause.
The portable `Rocm.Structure.Tests.ps1` and full Windows ROCm suites call the
same structural helpers; real Windows DLL tests remain in the full suites.

The later current `2c40a98d` CUDA diagnostic repeat failed before ONNX
compilation on the same shared view. An isolated cached/direct comparison on
its pinned NVIDIA toolchain found all seven directory-mounted modules unreadable
and read, hashed and imported the identical seven per-file modules successfully.
The comparison mounted no compiler caches. All five media-core RUNs now use
that same direct closure, and TVM adds only `WindowsTvm.Common.psm1`.
Product parents, pins, compiler settings and cache identities stay unchanged.
The structural gate covers all eight media RUNs; read controls do not prove
the new full products, TVM execution or typed CUDA cache hits.

### A whole-directory `modules` mount puts EVERY module in the cache key

**Never bind-mount `windows/scripts/modules` as a DIRECTORY — mount the
per-file closure the script imports (2026-08-31).** Every file under a
directory mount is part of that RUN's cache key, so one host-only `.psm1` edit
re-keys the whole vertex. `Dockerfile.toolchain-builder`'s `patched-llvm` RUN
did exactly this, and it is the DEFAULT toolchain target (`-StockLlvm` is the
opt-out, #135): editing *any* module — `WindowsBuildDriver.Common.psm1`
included, which no container ever loads — re-paid a full LLVM 23.1.0 compile
plus every media lane derived from that image. That RUN now mounts the six
modules `Build-LlvmFromSource.ps1` actually imports, and
`BuildKit.ModuleClosure.Tests.ps1` fails any windows Dockerfile that
re-introduces the directory form. `Dockerfile.probe` is exempt BY DESIGN
(`PROBE_NONCE` busts its layer regardless, and it dispatches arbitrary
diagnostic scripts — its own header says so). Corollary: "a module edit is
cheap" is a claim about the MOUNTS, not about the module.

### A file bind mount the image lacks leaves a directory behind

**Bind-mount a file into `C:\temp\scripts` only where the stage already has
that file; otherwise `COPY` it.** On a Windows container the mount point for a
missing target is created as a directory and stays in the layer. Every stage
above inherits it, and `Dockerfile`'s `COPY windows\scripts\modules` then fails
with `cannot replace to directory ...\WindowsContainerImage.Bootstrap.psm1 with
file`. `Dockerfile.nvidia` mounted that module, which `Dockerfile.base` does
not copy, so the CPU lane stayed green and the nvidia chain failed in final
after five hours (2026-10-29). A `COPY` costs the same cache as the mount: the
file's bytes key the layer either way. `BuildKit.MountStub.Tests.ps1` grades
every mount under `C:\temp\scripts` against base's copies and the stage's own.

### FetchContent's base dir stays off the IREE cache mount

The IREE configure never points FetchContent's base dir at the cache mount. A FetchContent subbuild renames its ninja log over itself. On a cache mount that rename fails with `ERROR_PATH_NOT_FOUND`. `Build-IreeFromSource.ps1` sets `$script:IreeFetchBase` outside `$script:IreeBuildMount`. The source-tree cleanup removes it. The incident: [IREE's regenerate fails with `failed recompaction`](windows-gpu-ml-failures.md#irees-regenerate-fails-with-failed-recompaction-on-the-cache-mount). `SourceBuild.IreeScratch.Tests.ps1` holds the path.

### The IREE build root keeps the ninja logs off the cache mount

The build root is `C:\temp\iree-build`, a fresh directory in the RUN's scratch. Its top-level build dirs (`$script:IreeBulkDirs`) are junctions into the media-tvm cache mount. The objects stay out of the 20 GB scratch that way. Each RUN links them into its own fresh `$script:IreeBulkRun` directory on the mount. A name an earlier RUN populated loses sccache's writes there ([the failure entry](windows-compile-failures.md#sccache-fails-os-error-3-writing-irees-objects)). Ninja renames its log and deps log over themselves. That rename fails on the mount, so both logs stay in the root. The twin reconfigures the same root. It reuses the GIL pass's objects and does not empty the tree. `Assert-IreeBulkOnMount` runs after the build. It names a bulk dir that is not on the mount. `SourceBuild.IreeScratch.Tests.ps1` holds the list, the order, the junctions and the per-RUN name. Background: [the recompaction failure](windows-gpu-ml-failures.md#irees-regenerate-fails-with-failed-recompaction-on-the-cache-mount).

### The binding import libraries go to a local dir through a junction

**The import library of a binding DLL is never written into `_mlir_libs` on the cache mount.** `Set-IreeMlirLibsLocal` in `Build-IreeFromSource.ps1` makes each `_mlir_libs` dir a junction to a container-local target. It runs before the configure, because CMake creates files in those dirs. It stops on a dir that already holds files. The incident: [the import library fails to write on the mount](windows-compile-failures.md#lld-link-error-no-such-file-or-directory-on-a-binding-dlls-import-library). `SourceBuild.IreeScratch.Tests.ps1` holds the order and the junction.

### The flet pub cache stays off the cache mount

`PUB_CACHE` in the final RUN names the RUN's scratch (`C:\temp\flet-pub`), never a cache mount. pub's create-then-rename fails on the mount, the class in the entries above. `FletClient.Install.Tests.ps1` asserts the mount is absent and the scratch path is set. The incident: [the failure entry](windows-script-failures.md#flutter-pub-get-fails-rename-failed--os-error-3-in-the-final-run).

### apache-tvm's runtime deps install before its wheel

`Install-TvmNativePythonWheel` installs numpy and ml_dtypes as required pins before the `--no-deps` apache-tvm install. A later install lets pip report the gap as `ERROR:`, which breaks the no-`ERROR:` rule for stage logs. The incident: [the TVM wheel install prints pip's dependency `ERROR:`](windows-gpu-ml-failures.md#the-tvm-wheel-install-prints-pips-dependency-error). `SourceBuild.TvmRuntimeDeps.Tests.ps1` pins the order.

### The "unreferenced" `windows/scripts` modules are external-consumer API

**The "unreferenced" `windows/scripts` modules are EXTERNAL-CONSUMER API —
never delete (owner decision 2026-08-04).** Flutter/CMake/CodeQL/MSIX/
Slang/Vulkan/PerfBaseline/WasmOpt/AppRunner/ContainerBuild.Reuse/Uv/
Build.Common/WebDav/Toolchain/Config/Formatting/**ContainerLog** (verified
live 2026-08-21: OxidANT's container scripts import it —
Invoke-StevedoreBuild + rust-build/test-all — vendored into
BeschleunigerBallett and OmniAccelerANT) plus `scripts/rust/` and
`scripts/python/` are the shared build framework other Kataglyphis repos
consume (this repo IS the upstream). One exception, by owner decision
2026-10-05: `scripts/rust/Build-Windows.ps1` had no consumer and is gone.
OxidANT owns its Windows Rust build, and the script's one shared piece,
`Get-ANTfrastructurePin`, lives in `WindowsScripts.Shared.psm1`. Repo-internal reference audits will
flag them as dead — they are library surface. Keep them lint-clean; do not
rename exported functions without checking external consumers. Their
build-cache cost is zero **only while every mount stays per-file** (§ A
whole-directory `modules` mount puts EVERY module in the cache key).
**Applied 2026-08-31, do not re-litigate:** the driver-cleanup wave kept
`Get-LlvmMasmCmakeArg` (zero in-repo callers) and four
`WindowsSourceBuild.Common` re-exports on this rule alone — the audit that
flags them next will be the same audit, not new evidence.

**`WindowsOnnx.Common` and `WindowsMediaRuntime.Common` stay exported but are
chain-only (2026-09-23).** AccelerANTgine imports both by name and calls
`Copy-MediaRuntimeBundle`, so neither is deleted; neither can reach a NuGet ONNX
Runtime any more:
- `Install-OptionalNuGetPackage` refuses any id matching `onnxruntime` or
  `Microsoft.(Windows.)AI.MachineLearning` before nuget runs. After any other
  install it fails when a package directory in the output holds ORT: as a
  dependency, bundled under another id, or left by an earlier run.
- `Get-OnnxPackageLayout` keeps its parameters and throws, pointing at
  `Get-OnnxChainLayout`. That function describes the chain install:
  `ONNX_ROOT\bin\onnxruntime.dll` for the target machine, and `ONNX_GENAI_ROOT` with
  `lib\` (or `bin\`) `onnxruntime-genai.dll` and no ORT file of its own. A NuGet tree
  or a release zip throws on both halves.
- `Copy-MediaRuntimeBundle` stages the chain directories last, so the chain's
  `onnxruntime.dll` and `DirectML.dll` win every name collision, never walks
  `runtimes\<rid>\native`, throws on an ORT, GenAI or DirectML DLL in any other
  directory, and then requires every staged DLL in that family to carry the
  chain's bytes.

Whether the bytes under `ONNX_ROOT` really are the chain build is the ORT census's
question, not these modules'
([`onnxruntime-single-source.md`](onnxruntime-single-source.md)).

### Rust: rustup WITH a default toolchain is the sole provider

**Rust: rustup WITH a default toolchain is the sole provider — never a toolchain-less rustup, never a second provider (no scoop rust).** Polarity INVERTED by the Flutter-Cargokit fix: Cargokit (flutter_rust_bridge-style plugins) hard-requires rustup and aborts with "rustup not found in PATH." otherwise, so `Install-RustToolchain.ps1` runs `rustup-init -y --default-toolchain <RUST_VERSION> --profile minimal` (pinned since 2026-10-05) and `Install-ScoopTools.ps1` installs NO rust. `CARGO_BIN` (= `...\.cargo\bin`, the rustup proxy dir) sits ahead of scoop's shims on PATH **by design**. The failure the old "never rustup" rule guarded against was narrower than the rule: a **toolchain-less** rustup (`--default-toolchain none`) drops proxy shims that resolve no toolchain ("no default toolchain configured"); installed WITH a default they resolve correctly. Do not re-add `scoop install main/rust` alongside — one provider only. Details: `docs/windows-build-matrix.md` § Rust toolchain.

### `versions.env` is the single source of truth

**`versions.env` is the single source of truth.** `Build-Buildkit.ps1` forwards the pins a stage declares as `--build-arg` (the media branches' through `Get-MediaBranchVersionArg`), and anything else a script reads falls back to the `versions.env` the base baked or a RUN bind-mounts — the driver's filtered `windows/generated/versions.env`, so a Linux-only pin bump leaves the chain cached (CON87, [`windows-script-reference.md` § `Import-Versions.ps1`](windows-script-reference.md#import-versionsps1)); the smoke test and scripts derive expected values from it (e.g. CMake URL from `CMAKE_VERSION`; `LLVM_RELEASE` pins the LINUX clang, `LLVM_WINDOWS_VERSION` the Windows one — separate on purpose). Don't hardcode versions in scripts or Dockerfiles. **Anything that produces or shapes compiled output belongs here**; tools the build merely invokes may float, and `Install-ScoopTools.ps1` splits its installs into exactly those two blocks.

### CMake cross configures must carry the ASM language target too

**CMake cross configures must carry the ASM language target too (2026-08-24).** `Get-CMakeCrossArgs` (`WindowsTargetArch.Common.psm1`) sets `CMAKE_ASM_COMPILER_TARGET`/`CMAKE_ASM_FLAGS_INIT` alongside the C/CXX pair, and it OWNS them — never hand a project ad-hoc ASM cross flags. Before it did, any project enabling the ASM language assembled with clang's X64 default target — signature: `brackets expression not supported on this target` on aarch64 `.S` sources — and an aarch64 `-march` handed to that x86-targeted driver was misread as a CPU name (`unknown target CPU 'armv8.2-a+fp16'`), which sent the first diagnosis chasing a nonexistent driver gap. amd64 is untouched: the cross args stay empty there.

### vcpkg ships zlib ONLY

**vcpkg ships zlib ONLY (protobuf removed 2026-08-03).** Nothing consumed vcpkg protobuf — every source build brings its own (ONNX `_deps`, LiteRT-LM's `protobuf_external` + downloaded version-matched protoc), and LiteRT-LM even had to hide vcpkg's protobuf headers to avoid version skew. Don't re-add it "for convenience"; it costs ~15 min of base build and creates header-leak hazards.

### Python bindings plumbing is load-bearing

TVM-FFI native GIL and twin builds use the shared cross-lane version selector
and a distribution-specific SCM override. Verify actual installed/archive
metadata before accepting the build; an import alone can hide an incompatible
development version. Restore the process environment on every exit.
[Mechanism and coverage](windows-build-resources.md#tvm-ffi-wheel-versions-in-tagless-checkouts).

**Python bindings plumbing is load-bearing (added 2026-07-13; full detail in `docs/windows-sources-and-smoke.md` § What is verified: native vs. Python).** (1) The `sitecustomize.py` shim written by `Initialize-PythonPlatformTag` fixes clang-built CPython's win32 platform misreport (pip pulls 32-bit wheels without it) AND registers native DLL dirs (`os.add_dll_directory`; python ignores PATH for pyd deps) — never remove it. (2) OpenCV must keep `WITH_MSMF=OFF` **and** `WITH_OBSENSOR=OFF`: both hard-import Media Foundation, absent on Server Core — either ON makes videoio and the cv2 pyd unloadable. (3) Always `@()`-wrap `Save-PythonWheel` results: PS unwraps a 1-element array so `[0]` becomes the first *character* and pip once installed the PyPI package literally named `c`. (4) Binding asserts go through `Test-PythonImport` (cmd.exe-shielded): tvm writes warnings to stderr on successful imports, which raw `&` under EAP=Stop turns into false failures. (5) Wheels live at `C:\runtime\wheels` (`PYTHON_WHEELS`); the OrchestrANT torch step resolves the app's LATEST tag per build and its wheel-smoke suite gates the final docker build — both amd64-lane facts. On arm64 (#120, 2026-08-24) the target CPython ships at `C:\runtime\python` (source-built, `PCbuild\build.bat -e -p ARM64`, ClangCL props, PE `0xAA64` verified in-stage) and the wheel store holds the `onnxruntime`/`onnxruntime_genai_directml`/`av` wheels tagged `cp314-win_arm64` plus `cv2.cp314-win_arm64.pyd` in the target site-packages — **staged, never installed or imported** (nothing here can run aarch64). Load-bearing rules on that lane: the HOST interpreter runs every build and the TARGET import lib is linked (`Get-TargetBuildPython` — `.Exe` host, `.Lib` target; never conflate them); wheels go through `Invoke-PythonWheelBuild -CrossStage` (one call for both lanes: on cross it appends the target `--plat-name`, stages, and runs `Assert-WheelTargetArch` — PE machine + `EXT_SUFFIX` name tag of every member; natively it installs + import-asserts); the shim pins `EXT_SUFFIX` to the target while `get_platform()` stays host — two different facts (what this interpreter *builds* vs what pip may *download*); ORT/GenAI take `Python_*` hints (GenAI additionally the legacy `PYTHON_*` trio for vendored pybind11) — `Python3_*` is silently ignored, see `SourceBuild.FindPythonPrefix.Tests.ps1`. The GenAI wheel's ORT requirement is rewritten to plain `onnxruntime` before packing (both lanes, #126): upstream's `setup.py.in` derives `onnxruntime-directml`/`-gpu` from the package name, but our combined ORT wheel is named `onnxruntime` — unpatched, the edge is unsatisfiable on arm64 (no `win_arm64` `onnxruntime-directml` exists) and pulls a second ORT over ours on amd64. The cross merge then stages the target's runtime deps (`Copy-TargetPythonDeps.ps1`: host pip `download --platform win_arm64 --python-version 3.15` for what the bundle does not provide; gate: every wheel pure or `win_arm64`, every `Requires-Dist` resolves inside `C:\runtime\wheels`) and the arch gate walks every PE's import table (`Test-TargetArch.ps1 -ImportWalk`, #127: each import must resolve to a bundle DLL, an `api-ms-`/System32 name — CRT DLLs excluded from System32 on cross — the driver allowlist, or the client-OS list `-ClientOsPattern` for DLLs a Windows client SKU ships but Server Core does not: `dsound`, `mf*`, `winspool.drv`). Its first run (arm64 run 13) found 13 real unresolved imports — the OpenSSL runtime DLLs nobody installed, the client-OS set, and `vcruntime140_threads.dll` — so treat a green walk as the gate it is, not decoration. It is a hard gate on cross lanes only: on the native lane the deliverable is the image, whose PATH carries the host CPython, scoop's OpenSSL and the toolkits, so the same walk reports (amd64: 186× `python314.dll` + 8× `python3.dll` from the host interpreter outside the roots, 6× `libcrypto/libssl-4-x64`) and never throws. (6) PyAV is built from sdist against OUR FFmpeg (`setup.py --ffmpeg-dir`) — PyPI's `av` wheel is unloadable on Server Core (bundled avdevice imports desktop-only `AVICAP32.dll`); in headless code request software encoders by name (`mpeg4`) — the generic `h264` alias resolves to the hardware `h264_d3d12va`. (7) IREE (media-tvm branch, TVM→IREE chain) is a shallow-submodule git clone (release tarballs lack LLVM); its wheels come from the ninja build tree's synthesized `compiler/`+`runtime` pip dirs with `--no-build-isolation` — plain `pip wheel` of the repo would rebuild all of LLVM in an isolated tree. Native tools at `IREE_ROOT` (`C:\runtime\iree`); CUDA HAL/target need no nvcc (PTX via NVPTX, driver dlopens nvcuda.dll).

## Script, test and packaging invariants

Rules for the Windows scripts, their Pester suites and the Windows packages. Each row is one rule; break none of them.

- Windows ONNX source recovery must retain the full release commit, matching version file and recursively pinned submodules. A mirror branch or successful download alone is insufficient. QNN header recovery preserves its separate release and CMake patch population through a verified local source archive.
- Windows mutation recipes use harness-only suites. Linux mutation shards do not install Pester. Source-pin ARG/ENV checks retain exact compile-stage scope through the shared Dockerfile facts.
- Sparse ONNX patch checks share source identity validation. Keep their original-commit fallback and both patch dry runs fatal. Source and patch suites carry WindowsOrt.SourceFixture.psm1 with its Git and harness companions.
- GenAI source recovery shares the pinned clone helper with its explicit VERSION_INFO. Keep its original commit and compile-only forwarding before patches.
- Its extensions retain the exact upstream deps.txt commit, recursive checkout and fatal identity checks before their explicit FetchContent source argument. A mirror tip never substitutes for that commit.
- Windows vendor-specific DirectML defaults use the shared DXGI selector only when no explicit adapter is set. Enumeration does not prove inference.
- Windows GPU MSI/MSIX payload checks share the installer extraction and process cleanup helpers. Extraction does not prove installation.
- Windows ShellCheck warning scans keep each command below 24,000 characters and merge every batch's JSON findings. Preserve `-x` in each call.
- Windows module visibility suites share the cold-import probe. Keep child failures and parent-session isolation observable.
- ARM64 device-gate exports carry required module siblings. Prove cold imports from the exported directory before device execution.
- Exported ARM64 bundles stage chain ORT DLLs beside their executables. Reject duplicate ZIP paths and preserve the source image tree.
- ARM64 candidate acceptance validates a digest before pulling, binds the ZIP and CI attempt to the actual image, and preserves failing device statuses and receipts before tag promotion.
- Required entry-script import loops list concrete .psm1 filenames so the cold script-call gate can discover the complete closure.
- Entry scripts that read `$scriptAssetRoot` declare the canonical resolver at top level, including when a dot-sourced builder also initializes it.
- Windows structural tests use the harness AST readers, command binder and Dockerfile stage parser. Parse errors must fail before inspecting declarations. Copy `WindowsAst.Common.psm1` beside any copied harness module tree.
- Every static Windows patch keeps its actual upstream mapping and source pin in the patch-drift gate. Torchvision's host adapter targets PyTorch's `cpp_extension.py`.
- Required patch acceptance rejects unchecked upstreams after exact-commit fallback. CPack diagnostics use the shared batch logger without duplication exceptions. Their mutation cases use the portable harness without Pester.
- Windows probe transports share child cleanup and report parsing. Retain stderr, timeout, exit and assertion accounting policies.
- Windows diagnostic and host scripts carry their shared module companions. Keep required failures fatal and advisory failures visible.
- NVIDIA cuDNN smoke resolves exact main SDK files through the shared recursive finder and fails on missing inputs. Preserve native host-API execution and cross-target link/PE checks.
- Windows disk probes distinguish zero from unknown. Shared lavapipe acquisition retains caller PE, registry and environment verdicts.
- Host lavapipe setup imports WindowsScripts.Shared directly and unforced for Test-Elevated. A private image-module import cannot satisfy the entry script. Keep ICD registration elevated-only.
- Source file-tree staging and patch sweeps share transport and accounting. Keep caller selection, ordering and fatal minimums.
- Stateful Windows fixtures use the harness binding APIs. Preserve collection identity, fake argv and nested-function restoration.
- Required Windows siblings import unforced into their owner scope and fail on missing companions. Test cold, private-warm and global-warm visibility.
- Windows compiler-wrapper setup and removal share the canonical variable list. Emptying an environment variable and removing it remain distinct.
- Windows native-DLL manifests share `WindowsNativeProvenance.Common.psm1`. A mismatch, missing text or unlisted closure DLL fails, and a manifest does not prove GPU inference.
- Windows source builders share Meson binaries, ARM per-file feature selection, handoff transfers and sccache commands. Retain caller flags and failure policy.
- IREE x86 dispatched AVX512 kernels retain explicit clang-cl feature flags beside the global x86-64-v3 floor. Never promote those flags to global C/C++ options. Patch before native and cross-host configuration and refuse unknown source layouts.
- CPython applies x64 ClangCL ISA floors after per-file metadata: ordinary files retain v3, upstream AVX512 files retain v4 and their VNNI/VPCLMUL options. ARM64 stays untouched.
- Windows source builders share required-child path enumeration for FFmpeg's Vulkan SDK and the LiteRT wheel smoke. Preserve leaf versus directory checks and each caller's fatal diagnostic.
- Source-chain scrubbing must remove the default QNN SDK extraction after runtime staging, preserve cached archives and CPython, and fail on unsafe paths or incomplete removal.
- Windows MIGraphX applies the shared explicit-zero MaxPool correction to the pinned primary source before dependencies. Keep average/max pads explicit, LP-norm folding and the narrow patch mount.
- Windows AMD EP builds carry both canonical Linux-owned lifetime patches in the EP RUN. Retain all six C-base callback adjustments, typed node deletion and synchronized registry ownership before configuration.
- Windows call assertion suites carry WindowsHarness.CallAssertions.psm1 beside TestHarness.psm1. Preserve sequence counts, argument boundaries, unique calls and source order.
- Windows mutation recipes use harness suites. Linux shards do not install Pester. Keep fixture cleanup scoped to each case.
- Windows mutation fixtures share module lifetime. Import or parse failures cannot satisfy an expected assertion failure.
- Captured child diagnostics share ANSI and continuation-gutter normalization. Native and portable Torch refusal tests share WindowsTorchRocm.RefusalFixture.psm1. Refusal assertions retain raw status, reason and pre-download checks. Census-path fixtures clear inherited twin-wheel overrides and run under both host platforms. Preserve all native sync cases and the shared wheel-store fixture.
- Windows script workspaces share AST validation before allocation and cleanup. Log and Cargo paths use the canonical rooted-path resolver.
- Windows build drivers share config-file and workspace-root selection. Callers still validate the resolved path.
- Windows source-copy mutation suites share AST loop selection and fixture execution. Callers keep their source lists and assertions.
- Windows parameter-default and Dockerfile build-mount tests share their harness assertions. Preserve parsed stages, required arguments and caller-selected filename exclusivity.
- Windows Slang consumers snapshot pinned WGSL before compilation and use the shared parity assertion for every fresh manifest output after CRLF/LF normalization.
- Windows suites share `New-TestDir -Prefix` and `Assert-Throws -MessagePattern`. Suite-scoped directories retain their `AfterAll` cleanup.
- Shared harness mutation suites stay host-portable. Native batch execution remains in the separately discovered Windows suite.
- Windows ORT provider staging validates requested DLL names and their presence before changing the destination. Unrelated SDK DLLs remain opt-in.
- Child Windows test reports create the requested result directory, including in isolated mutation mirrors, and failures to write remain fatal. Mutation recipes call that runner directly without shell-specific directory setup.
- Windows packages that carry the VC++ runtime ship its notice. Copied `WindowsCrossBundle.Common.psm1` carries `WindowsMsvcRuntimeNotice.Common.psm1`, `WindowsMsiLicense.Common.psm1` and `cmake/msvc-runtime-notice.txt` in the hub layout.
- Standalone `WindowsIcon.Common.psm1` carries `WindowsMsix.Common.psm1` and `WindowsScripts.Shared.psm1`. Its PNG decoder rejects corrupt or invisible inputs.
- Windows EXE icons use the shared CMake, Rust or Python resource helpers. Test actual x64 and ARM64 PE resources and retain the Linux PE-tool setup in preflight and mutation jobs.
- Portable bundle package checks log to the host and propagate failures. Return only the bundle object and keep their shared callback mutation fixtures host-portable.
- MSI license checks map each unique File-table ID through its sequence to the embedded Media cabinet before verifying the real text. Copied callers carry `WindowsMsiLicense.Common.psm1` and the Python verifier.
- Batch installed-path mapping reads the MSI tables once and retains the exact anchored path checks for every requested file.
- Windows ORT license staging matches the shipped DLL's SHA256 against exactly one wheel before copying both original texts. Copied `WindowsOrtLicense.Common.psm1` carries its provenance, MSI and Python-wheel companions.
- When selected Windows ORT providers are supplied, their bytes must match that same wheel before its texts are copied.
- Finished-package binary checks use streaming exact hashes, not text-license normalization. Copied `WindowsPackageBinary.Common.psm1` carries the MSI module and both Python verifiers, and MSI members map through the File and Media tables.
- Python app packages that contain Windows ORT must compare the installed texts with the matched wheel and check them in ZIP, MSI and MSIX. Apps without ORT remain supported.
- Windows media staging rejects foreign ORT, GenAI and DirectML DLLs before copying and checks staged bytes against the chain.
- Windows formatting preserves distinct C/C++ fallback and tracked-only Dart policies. Copied source-build suites carry their retry and media wiring fixture companions.
- Windows TVM-FFI builds share the cross-lane version selector, scope the SCM override to that distribution and verify installed GIL and saved twin metadata. Restore the environment on failure.
- Windows TCP reachability shares one bounded dual-stack socket probe. Malformed URLs stay closed and the socket helper stays private.
- Silo probes share wininit discovery, debugger transport and recursive read grants. Preserve attach policy, raw status and manual handle mode.
- Windows native logging and DLL smoke probes share transport. Preserve blank failure evidence, loader cleanup and caller coverage minimums. Smoke module copies carry Shared.
- MSIX smoke consumers share the archive manifest reader. Missing or malformed manifests stay fatal and archive handles close on every path.
- Windows container drivers pass root-only source exclusions to the shared runner. Never rebuild the inbound list locally or use recursive tar exclusions for root-only skips.
- Windows archives share extraction lifecycle. Strict failures remain the default and pinned link exceptions stay explicit.
- Windows Python CI build, packaging and installed-wheel drivers share the summary, log-close and fatal-step verdict in `Complete-CiBuildSession`. Preserve that order and verdict.
- Windows Pester coverage must measure one file and executed commands in each of its named modules, including Vulkan validation at 80%. Missing or empty reports, missing targets and scores below the module floor fail the test run.
- Consumer Windows PowerShell lint jobs report complexity over the same selected path and upload JSON. Enable strict verdicts with `complexity-strict` after the consumer meets the limits. PowerShell-only repos call `powershell-quality.yml` with `strict: true` when clean.
- Windows CI installs Pester and PSScriptAnalyzer through `WindowsCi.ModuleBootstrap.psm1`. Reuse an installed matching version, retry transient Gallery lookup failures, and verify the requested exact or minimum version. Exhausted retries and missing installed modules remain fatal.
- The short-path Windows checkout preserves the submodule mode: `true` initializes direct submodules, `recursive` also initializes nested ones, and `false` skips them. No family repo below this hub may vendor it again: smile and awesome-beamer did, through DocumANTation, until 2026-10-28, and no recursive clone could end. Consumers below the hub call its workflows with `hub-checkout: true`. The `submodule-cycles` job in `linux-x64.yml` fails a submodule at any depth that vendors the hub. See [the action contract](../.github/actions/README.md#clone-into-short-path).
- The host lavapipe entry imports its shared elevation predicate in its own scope. Check that boundary with `pwsh windows/scripts/tests/Invoke-Tests.ps1 -Only Lavapipe.HostVisibility.Tests.ps1 -ResultFile logs/test-results/lavapipe-host-visibility.json` before changing its imports.
- ROCm installers called from flat BuildKit mounts receive `-ModuleRoot` explicitly. Direct checkout calls default to `windows/scripts`. See [`windows-rocm.md`](windows-rocm.md).
- Copied Windows module stages keep a no-op `RUN` after their last `COPY`, including the TVM-private and ROCm closures. External-image views redeclare `WINDOWS_TARGET_ARCH` before their `RUN`. Keep these source views outside delivered image ancestry and retain narrow per-file closures. Every media-core and LiteRT RUN delivers the same seven shared modules as individual file mounts. TVM adds only its private leaf module. A cached module view can remain unreadable. See the [readable module view rule](#copied-module-stages-need-a-readable-view).
- TensorRT's protobuf repair preserves comments and treats their parentheses as text. Validate all four scoped blocks and every option before writing. Unsupported input remains fatal.
- CMD fixture `COPY` calls take native Windows paths at that boundary, even when the shared test helper emits forward slashes. Prove the copy before trusting its build result.
- Convert GiB admission targets to rounded-up decimal MB at the BuildKit CLI boundary. `* 1024` understates the target.
- The full native suite requires host x64 MSVC and a Visual Studio CMake generator for its real crash fixture. Missing prerequisites remain a failed run. The test runner writes each parent run's JSON summary to ignored `logs/windows-tests/`.
