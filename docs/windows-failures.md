<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Windows failures

Part of [Failure modes](failure-modes.md): the Windows notes.

## Windows media merge: `a merge would leave a mixed install; pin one version`

**Symptom.** `Dockerfile.media-merge-builder:built` fails in seconds with `packaging is 26.3 in
...\media-core but 26.4 in ...\media-tvm`, although `PY_PACKAGING_VERSION` pins 26.3.

**Cause.** The branches were built hours apart. TVM's branch installed `scikit-build-core` and
`setuptools-scm` before it had `packaging`, so pip resolved their dependency to the newest release,
which came out between the two builds. On arm64 the cross path installs `wheel`, which also
pulls `packaging`. The merge gate is right to refuse.

**Fix.** Name the dependency in the same `Install-CpythonPipPin` call, so its pin applies.
`Build.PipPins.Tests.ps1` fails a call that installs one of these tools or `wheel` without `packaging`; extend its
`$toolDeps` map when another build tool pulls an unpinned dependency.

## Stevedore delegation reports no such image or an unknown task instance

The first v2 host setup registered its two SYSTEM tasks but its post-install
inventory failed on reconstructed display-table names. Containerd retained raw
digest-qualified names that nerdctl's repository/tag columns could not reproduce.
Read JSON `Name` and manifest `ID`, inspect each distinct immutable manifest and
preserve its returned configuration separately. Never skip the failed rows or
substitute the unrelated Docker namespace; native diagnostics remain failures.

The first normal-user preview then stopped with `The original scheduled-task
instance is unknown.` before querying the store. The hidden worker's
`GetInstances(0)` enumeration returned zero. Resolve the SYSTEM worker through
`GetRunningTasks(1)` with exact task path, unique instance and a nonempty GUID;
do not pass that flag to `GetInstances`. Require scheduler Ready state for
completion and refuse queued/running/unknown state before overlap or revocation.
Both failures preceded any v2 removal. Install the reviewed correction and retain
a fresh real preview/Apply receipt; unit tests do not prove protected deployment.
See [setup, operation and updates](windows-stevedore-and-docker.md#delegated-maintenance-and-new-hosts).

## Stevedore preview reports Container status is unknown for a created container

The real never-started disposable control returned an empty `State.Status`,
false activity flags, zero PID/exit status and empty error/timestamps. nerdctl's
[Docker compatibility conversion](https://github.com/containerd/nerdctl/blob/v2.4.2/pkg/inspecttypes/dockercompat/dockercompat.go)
leaves that state empty without a native process. Its
[inspector](https://github.com/containerd/nerdctl/blob/v2.4.2/pkg/containerinspector/containerinspector.go)
also emits a warning for a failed task lookup other than not-found, so a quiet
successful query is required. Normalize only the complete typed empty state for
selection; preserve the raw inspection and reject incomplete, active, nonempty
unknown or diagnostic-bearing replies. The canonical per-removal check uses the
same parser and refuses stderr even at native exit zero. Real preview/Apply,
preservation and free-space evidence remain separate from fixture tests.

## Docker's daemon refuses `D:\docker` with `windowsfilter is on an ReFS volume`

After `set-docker-data-root` points the data-root at `D:\docker`, the service fails with `D:\docker\windowsfilter is on an ReFS volume - ReFS volumes are not supported`, then `Failed to start service 'Docker Engine (docker)'`. Some windows-2025 runners give D: as ReFS, and windowsfilter refuses ReFS. The action stages an NTFS VHDX under the first free letter from R: to Y: and points the data-root there. The self-test accepts that root only when D: is ReFS; on an NTFS D: it still requires `D:\docker`.

## Windows GenAI clone reports repository not found after three attempts

The full NVIDIA run at `bd6bb3b2` exported ONNX, FFmpeg, OpenCV and Hailo,
then failed the `microsoft/onnxruntime-genai` clone before configuration.
Do not substitute a binary package or silently update GenAI. The Windows
builder retains the original release commit and checks its `VERSION_INFO`;
only a failed primary clone permits the exact commit from our mirror, then CodeLinaro.
See [the source transport contract](windows-sources-and-smoke.md#genai-source-recovery-without-a-version-change).
Transport recovery does not establish final-source producer or GPU acceptance.

## Windows: the layer store (hcsshim)

### `hcsshim::ActivateLayer 0x20` on an AMD Radeon host

**Symptom.** Windows-container layer commit/finalize dies `hcsshim::ActivateLayer 0x20` on an **AMD Radeon host** (buildkit `failed to import/reimport snapshot`, on ANY layer writing into an existing parent dir; docker-classic legacy dies `mkdir \\?\Volume{<GUID>}\C:.` invalid dir name) — BOTH lanes, process AND Hyper-V isolation

**Cause.** **RESOLVED: an ENABLED AMD RDNA4 dGPU (RX 9xxx + Adrenalin) locks freshly-written container layers** (upstream docker/for-win#14977, open; same-boot A/B-proven). Failed finalizes additionally WEDGE hcs state until a REBOOT (survives service bounces + vmcompute restart).

**Fix.** Probe with `Test-BuildCopy.ps1 -Heavy` (only a `-Heavy`-green verdict counts), then build inside the `Set-Rdna4Gpu.ps1 -Disable` window — `Build-Buildkit.ps1` enforces that via `Assert-NoActiveRdna4Gpu`. **After ANY red finalize, reboot before testing anything else**: a wedged host falsifies every later experiment. Full A/B history and the superseded verdict: [`windows-build-lanes.md`](windows-build-lanes.md#rdna4-dgpu-layer-lock-ab-history-and-diagnostics).

### `ExportLayer 0x3`, spawn flakes, `ExportLayer 0x70` — disk exhaustion in costume

**Symptom.** ANY weird hcsshim failure on the BK lane: `ExportLayer 0x3` (path not found) at finalize, spawn flakes (`'cmd.exe' is not recognized`), `ExportLayer 0x70` (disk full)

**Cause.** **Disk exhaustion in costume** — the bk image generations stack 30–40 GB per rebuild cycle; only 0x70 names the disease (all three on one day)

**Fix.** Check free disk FIRST. `buildctl prune --all` + `docker image prune -f` (non-admin); bk-* image generations need admin. Full playbook: docs/windows-build-lanes.md § Store GC.

### `ExportLayer 0x3` at finalize of a heavy media layer, disk is fine

**Symptom.** BK lane, disk is FINE: `failed to reimport snapshot: hcsshim::ExportLayer ... (0x3)` at finalize of a heavy media layer (GenAI/OpenCV class) — deterministic, every fresh snapshot, both finalize paths, survives host reboot

**Cause.** **ROOT CAUSE FOUND & FIXED: the runhcs shim's hardcoded `tearDownTimeout = 30s`** (`cmd/containerd-shim-runhcs-v1/task_hcs.go`) terminates the heavy-churn silo teardown mid-hive-flush (real duration: **117 s measured** for OpenCV), permanently poisoning the scratch vhdx. Calm exits (ONNX ninja, cpython, LiteRT, torch) finish teardown under 30 s and never tripped it.

**Fix.** Solved at the root by a patched runhcs shim, already deployed. **The part to remember is the maintenance:** every Stevedore/containerd update overwrites it, so `Publish-ShimPatch.ps1 -ReportOnly` belongs in your post-update routine — `Assert-ShimPatch` gates the BK lane on it by SHA256 — and one OpenCV canary should follow any update. `0x3` is deliberately excluded from the driver's transient-retry pattern: it must fail loudly. Root cause, constants and the rollback path: [`windows-build-lanes.md`](windows-build-lanes.md#defect-solved).

### Every RUN step reports `DONE 2841.2s` — the same number, whatever it runs

**Status: not seen since the last run.** The three complete chains (bk-20261010-121545, bk-20261011-184301, bk-20261011-233025) run a trivial RUN in 4.9 to 9.0 s, the healthy band of the playbook below, with the 5 min knob still deployed. Their one fixed cost is a different shape: ~120 s between a RUN's last line and its DONE, only in RUNs that started an sccache server (`windows-refactor-backlog.md` #179).

**Symptom.** BK lane, since the regression began: every RUN step on a `servercore` base finishes GREEN but takes **2841.2 s**, byte-identical across independent solves and independent of what the step does — `RUN echo probe > C:probe.txt` costs exactly as much as a real build step. Everything else in the solve is normal (COPY 5.1 s, export 1.7 s, unpack 5.2 s). Host is idle throughout: 4 % CPU, disk queue 0, no I/O.

**Cause.** **The container's shutdown/exit notification is lost, so the shim waits out its whole teardown timeout.** 2841.2 = ~141 s container boot + **2700 s = the 45 min `tearDownTimeout`** this repo patches in (`local-45min-deployed.patch`). The RUN itself *succeeds*: on a stuck container `docker logs` prints the command's own output and `docker top` shows no `cmd.exe` — the process ran and exited. Reproduced straight through **dockerd** (no shim, no buildkit), so it sits below both lanes in hcs/vmcompute — the Windows-Containers#547 family the entry above is about, but escalated from "filesystem-heavy containers only" to *every* container. `nanoserver:ltsc2025` starts and exits in ~2 s; only the servercore service stack is affected. Same shape of step took **7.7 s / 9.2 s** earlier, so it is a ~350× regression, and a reboot does not clear it. **It needs ltsc2025 AND process isolation together**, measured on the same host and day with the same Dockerfile: `servercore:ltsc2025` 441.3 s · **`servercore:ltsc2022` 1.8 s** · ltsc2025 under `--isolation=hyperv` 3.5 s · `nanoserver:ltsc2025` ~2 s. An older user-mode image on the identical 26200 kernel is fine, so "process isolation is broken here" is not the shape of it. That fits the silo-only artefacts — the `WcSandboxState\Hives\*_Delta` flush failures logged as Kernel-General 6, and the orphaned `bindflt` instances `ISSUE.md` already counted — and it is diagnosis only, not an escape: `buildkitd` v0.32 has no Hyper-V isolation option, and Hyper-V isolation is capped at 2 CPUs on this host.

**The 141 s half is named.** Inside the container, SCM logs `7022 The LSM service hung on starting` exactly 140.07 s after `RpcSs` comes up, and every other service starts within the same second afterwards. `LSM` (Local Session Manager) then sits in `START_PENDING` **forever** — a scan of all 121 services in a live container finds it as the *only* one not in RUNNING or STOPPED — and it reports `NOT_STOPPABLE, IGNORES_SHUTDOWN`. Under `--isolation=hyperv` the same image has LSM `RUNNING`. **But disabling LSM does not help:** an image committed with `LSM Start=4` (verify with `sc qc LSM`, not just `reg query` — a quoted key path passed through PowerShell to `reg.exe` silently creates a key named `LSM"`) published its output and then still sat in teardown for **>13 min** before that run was cut short by an unrelated force-remove — so the bound is ">13 min", not a completed 2841 s, but it is already 100× the 7.7 s baseline. LSM is a co-symptom, and it is not worth chasing economically: **2700 of the 2841 s are the timeout, so the teardown is the only lever that matters** — removing the whole 141 s boot stall would save 5 %.

**Fix.** The root cause was never found, and the defect has not come back (Status above). If it does, do not spend the day re-falsifying what is already falsified: Defender RTP (reproduces with RTP off), the Defender platform (unchanged on disk), CNI/HNS (ADD succeeds, IP+gateway match the host nat adapter; `--network none` stalls identically), disk space (515 GB free), disk health (`disk` event 51 fires only on *successful* teardowns), the RDNA4 dGPU (cleanly disabled, Code 22), the shim patch (SHA256 matches), the buildkitd GC policy (active — buildkitd reads `C:\ProgramData\buildkitd\buildkitd.toml` by default, so a missing `--config` in the service ImagePath is a non-issue), and any new KB or driver (nothing was installed that day). Post-mitigation falsifications: a Defender engine/SIU change (engine constant `1.1.26070.7` across good and bad periods; SIU updates landed just as frequently during the good window, the fast 03:53 build ran right after one), and **in-container Windows Update** (a layer with `wuauserv`+`UsoSvc` `Start=4` — reg output confirmed applied — still burns the full teardown cap on the next RUN); disabling `LSM` was falsified above. **The 141 s boot hang is NAMED (wait-stack captured).** LSM's service-start thread in the silo's `svchost -k DcomLaunch -p` sits in:

```
ntdll!NtWaitForSingleObject                                  <- never signalled
KERNELBASE!WaitForSingleObjectEx
lsm!CEventDispatcher::CEventListEntry::WaitForSessionEvent
lsm!CEventDispatcher::WaitForSessionState
lsm!CService::Start
lsm!ServiceMain
```

Two dumps 30 s apart carry the **byte-identical** stack and the thread reports **0.000 s user time** — a fully static wait, not slow progress. So LSM never completes `CService::Start` because a *session-state event* inside the silo is never signalled; SCM then times it out (event 7022) and the rest of the boot proceeds. Reproduce with `windows/scripts/diagnostics/Get-LsmWaitstack.ps1` (elevated; it grabs the next container start and dumps twice). Two notes from doing it: the script must find the silo through the process TREE (a new `wininit.exe` → its `services.exe` → their `svchost`s) because `Win32_Process.ExecutablePath`/`CommandLine` are empty for silo processes even elevated; and the dumps land SYSTEM-owned, so `icacls <dir>\*.dmp /grant <user>:R` before analysing them unelevated. `cdb.exe` ships inside the WinDbg store package (`…\Microsoft.WinDbg_*\amd64\cdb.exe`). **The waited object is identified, its signaller is not**: `Find-LsmEventHolder.ps1` reads R10 as described below and finds an auto-reset Event, `HandleCount 2`, whose only handle any process holds is LSM's own ([draft § The waited object](upstream/windows-containers-lsm-session-event-hang.md#the-waited-object)) — and one wrong way to try is recorded here because it looked convincing: reading the FIRST `KERNELBASE!WaitForSingleObjectEx` in the process names the **SCM dispatcher's own idle wait** (`sechost!ScDispatcherLoop`), which every service process has, not LSM's. Everything derived from that handle (`HandleCount 2`, "exactly one holder") described the wrong object and was retracted; the R10 re-read of the right object later measured the same two numbers. `kb`'s argument columns are home-space reconstructions and untrustworthy for a blocked wait; read **R10** of the thread whose stack actually shows `lsm!CService::Start` (the x64 syscall stub does `mov r10,rcx`, so R10 still holds argument 1). Silo handles also resolve as `Name <none>` from outside, so the `lsm!CEventDispatcher` frames stay the reliable pointer. This is the concrete, reportable core for microsoft/Windows-Containers#547, which so far only describes the symptom — ready-to-file draft: [`upstream/windows-containers-lsm-session-event-hang.md`](upstream/windows-containers-lsm-session-event-hang.md).

**Recurrence playbook — decode the timing before debugging anything.** The signature is *identical* RUN durations regardless of what the step does. A RUN that started an sccache server adds the host's TIME_WAIT on top of these: ~30 s with `TcpTimedWaitDelay` 30 s, ~120 s at the Windows default. That tail is #179 (`windows-host-setup.md` § C6), not the shim. On the current 5 min knob: **~10 s** healthy (0.9 to 3.3 s measured on the fork build `04a9bdaa`) · **~180 s** the shim is env-configurable but the containerd `Environment` value is gone (a Stevedore update wiped it — silent stock 30 s; `Set-ContainerdConfig.ps1` restores it) · **~450 s** knob active, defect present · **~2841 s** the 45 min constant build is back. Re-mitigate with `Publish-ShimPatch.ps1 -ShimPath out\shim-builds\containerd-shim-runhcs-v1-fork-04a9bdaa.exe -ServiceEnvironment CONTAINERD_SHIM_RUNHCS_V1_TEARDOWN_TIMEOUT=5m` (if the binary is lost: `Install-NewHost.ps1 -SkipCni -SkipGcPolicy -SkipDufs` rebuilds it from the pinned fork commit `04a9bdaa` and deploys it with the 5m knob; by hand: fork branch `feature/configurable-teardown-timeout`, `go build .\cmd\containerd-shim-runhcs-v1`). Confirm a suspected hang cheaply with `docker logs`/`docker top` on the stuck container — output present + no process = lost notification, not a hung command. And never conclude "wedge" from a killed probe: give any timing probe ≥15 min. Diagnose the rest with admin: `Get-ComputeProcess`, `fltmc instances -f bindflt` (the orphaned-instance signature from `hcsshim-teardown-timeout/ISSUE.md`), `ctr -n buildkit tasks ls`, the Hyper-V-Compute logs. **Do not judge a step by its console silence and kill `buildctl`** — that manufactures the `0xb7` debris two rows up; a 240 s timeout is what made this look like a hard wedge for a day. **The practical lever is the timeout, and 45 min was never the requirement:** the measured *legitimate* worst-case teardown on this host is **117 s** (`hcsshim-teardown-timeout/ISSUE.md`, OpenCV), so 2700 s is 23× the number it was raised to cover. Deploying the **`upstream-env` shim variant** — `Publish-ShimPatch.ps1 -ShimPath <fork build> -ServiceEnvironment CONTAINERD_SHIM_RUNHCS_V1_TEARDOWN_TIMEOUT=5m` (a later retune is `Set-ContainerdConfig.ps1 -TeardownTimeout <duration>` — no rebuild, no redeploy) — keeps ~2.5× headroom over the real worst case while capping the pathological case at 5 min, taking a RUN step from ~47 min to ~7 min without rebuilding the shim for every retune. **The value is a Go duration string and a bare number is not one:** `=300` fails `time.ParseDuration`, and the patch treats an unparseable value as unset, so it would silently give you the stock 30 s. The task-close timeout is then derived automatically to `2*5m+30s`. Force-terminating at the cap is known to be safe *here*: `docker stop` on a hung container returns in 91 s and the layer still exports (`exporting layers 1.7s`, `unpacking 5.2s`). Still an owner decision — it trades against the `ExportLayer 0x3` corruption the 45 min was raised to prevent. **Do not conclude the patch itself is obsolete:** checked three times, upstream `main` (56195bbd, 0e1f18b7, bd97a054) still hardcodes every 30 s constant, hcsshim#2855 sits unanswered, and Windows-Containers#547 is closed without a fix — dropping to stock re-opens the 0x3 A/B the moment the host is healthy again. Build the shim from the fork branch (`Kataglyphis/hcsshim@feature/configurable-teardown-timeout` — owner directive; code-identical to the in-tree patch, current-main base incl. the e6580439 leaked-layer-reader deadlock fix), not from the in-tree patch file.

### `hcsshim::ActivateLayer failed (0x20)` during build

**Symptom.** `hcsshim::ActivateLayer failed (0x20)` during build

**Cause.** Windows Defender scanning new layer files + containerd snapshot contention

**Fix.** Rule out the two other `0x20` entries first: an enabled RDNA4 GPU ([on an AMD Radeon host](#hcsshimactivatelayer-0x20-on-an-amd-radeon-host)) and `--isolation process` on a `docker build` ([on commit](#activatelayer-0x20-file-used-by-another-process-on-commit)). Then exclude the container stores from Windows Defender: `windows\scripts\host\Sync-DefenderExclusions.ps1` (elevated) applies the full set, `C:\ProgramData\containerd` and `C:\ProgramData\nerdctl` among them.

### A freshly committed layer cannot be bound for seconds

**Symptom.** The first onnx attempt fails while computing its cache key: `ActivateLayer` on `snapshots\<n>` answers `0x20`, file in use. The retry passes, but the stage log keeps the `ERROR:` line.

**Cause.** `<n>` is the layer `trt-sdk`'s `RUN` committed seconds earlier. The onnx `RUN` binds it (`--mount=type=bind,from=trt-sdk`) while it is still locked. Each new toolchain digest re-runs that `RUN`. A separate warm solve 4 s before did not help (run `20261213-220353`): the layer came from the cache and was still locked. The retry 15 s later works. The Defender exclusions were complete.

**Fix.** `trt-sdk` has no `RUN`: it is the TensorRT SDK image on the nvidia lane and the toolchain on the others. The toolchain's last stage creates the empty `C:\tensorrt` and `C:\tensorrt-bundle`, so the bind reads an exported layer. `BuildKit.SolveOrderParity` refuses a layer in `trt-sdk` and checks both directories.

**Open on the nvidia lane.** There `trt-sdk` is the exported `bk-windows-tensorrt-sdk-nvidia` image, and its top layer still answered `0x20` once, about 11 minutes after its unpack. No step in between touches it. The lock therefore is not only a fresh commit; the cause is unproven, and the retry still passes.

**Open on the rocm lane.** `rocm-1` binds `torch-rocm-wheels` (`--mount=type=bind,from=torch-rocm-wheels`). Its layer answered `0x20` seconds after the torchvision `RUN` committed it, and the driver's retry built the stage. The strict verdict still fails such a run, so it is graded again with `-NoCacheStage smoke-gate`.

### `ActivateLayer 0x20 "file used by another process"` on commit

**Symptom.** `hcsshim::ActivateLayer failed ... 0x20 "file used by another process"` on commit

**Cause.** `--isolation process` was used for a `docker build` — it cannot commit layers on this host

**Fix.** Never pass `--isolation process` to a `docker build`. Build through `windows/Build-Buildkit.ps1`: buildctl commits process-isolated layers, so every RUN gets all host CPUs (the `docker run --cpu-count N` + `docker commit` path went with `build.ps1`). Not Defender/Search/SysMain (all ruled out).

### `ImportLayer ... (0xb7) "already exists"` — deterministic, burns the retry budget

**Symptom.** BK lane: `failed to commit … during finalize: failed to reimport snapshot: hcsshim::ImportLayer failed in Win32: cannot create a file when that file already exists` (**0xb7**), DETERMINISTIC — identical snapshot IDs on every attempt, burns the driver's whole retry budget

**Cause.** **A half-committed snapshot is in the way.** Prime cause, measured: **killing `buildctl` mid-finalize leaves exactly this debris** (a chain was aborted deliberately at 23 GB free to escape the disk danger band, and the next run died three times on the same IDs). `prune` does NOT clear it — it is not a reclaimable BK cache record (495 MB returned, nothing relevant); the transient-retry engine cannot help either, because the failure is deterministic, not a flake.

**Fix.** **`-NoCache` on the affected stage only** — e.g. `.\windows\Build-Buildkit.ps1 -Gpu -Stages sdk -NoCache`. Re-running the RUN yields a NEW layer digest (its output is not bit-identical), hence fresh chain IDs downstream, and the poisoned snapshot is simply no longer in the path. **Verified:** the stage that had failed 3× exported cleanly, `Done in 00:17:10`. Prefer this over a `CACHE-BUST` comment edited into the RUN's script (the old technique): same effect, costs one stage re-run, leaves NO trace in the source. Only reach for a source-level cache-bust when the debris sits in a layer you cannot isolate with `-Stages`. Corollary: **prefer letting a doomed solve fail cleanly over killing it** — a clean finalize failure leaves no debris, a kill does.

### `ImportLayer ... (0xb7)` on the SAME chain-IDs across retries

**Symptom.** BK lane: `hcsshim::ImportLayer failed ... (0xb7) "already exists"` on the SAME chain-IDs across retries

**Cause.** Persistent snapshotter debris from an earlier low-disk finalize failure — NOT transient, `buildctl prune` cannot reach it (0B reclaimable). The step the log names need not hold it: the error sat beside a COPY, and changing that file left the IDs unchanged, because the debris was in a cached layer below.

**Fix.** If the IDs survive a content change, run `-Stages base -NoCache` (80 min, and it cleared this). Non-admin sidestep: cache-bust the layer above (any content change to the COPY'd/mounted file → new chain-IDs; live examples in the headers of `Install-ScoopTools.ps1` and `Install-Vcpkg.ps1`, the latter this exact 0xb7 case). Admin fix: prune/GC under the active gcpolicy.

### `failed to reimport snapshot` / `failed to write compressed diff` — the hcs-temp flake family

**Symptom.** BK lane: `failed to reimport snapshot` / `failed to write compressed diff` at finalize/export

**Cause.** hcs-temp flake family: realtime scanner racing `C:\WINDOWS\SystemTemp\hcs*` scratch, and/or low disk (<~25 GB free makes hcsshim "weird" before disk-full)

**Fix.** Auto-retried by the BK driver's transient pattern. Root remedies (applied): Defender exclusions for buildkitd/containerd + their ProgramData dirs; keep ≥40 GB free; gcpolicy active. ALWAYS check free disk first — disk-full mimics the same message.

### Finalize dies `unknown stream ID 9` on a Windows Update `.msu`

**Symptom.** BK lane: a RUN finishes, then finalize dies `failed to reimport snapshot: Files/Windows/SoftwareDistribution/Download/<id>/Windows11.0-KB…-x64.msu: unknown stream ID 9`, byte-identical on every retry (same snapshot IDs — the RUN result is cached, only the finalize re-runs)

**Cause.** **Windows Update ran INSIDE the build container** (servercore ships `wuauserv` + `UsoSvc`, trigger-started, and the container has network) and dropped an `.msu` into the update spool during the RUN; BuildKit's Windows layer writer cannot carry that file's alternate stream. Measured on the amd64 `media-core-onnx` stage (150 s RUN, KB5120233)

**Fix.** **Prevention, not cleanup:** `Disable-ContainerWindowsUpdate` (`WindowsSourceBuild.Common.psm1`) stops + disables both services and sets `NoAutoUpdate=1` as the first step of every build script (`Initialize-SourceBuildEnvironment`) and reports the spool count — an entry inherited from the parent image (1 item at RUN start on every media stage) is harmless, only a file written during the RUN lands in the diff. Nothing under `C:\Windows` is deleted by any script (protected-root rule). A layer that already carries a download is fixed by re-running its RUN with the guard in place (any module edit re-keys it); retrying the same cached RUN cannot help.

### `exporting layers` prints nothing for 20+ minutes

If a failed import names `Files/temp/qnn-sdk-extract/.../lib-safe/aarch64-android`
and reports disk-full, inspect the source-chain SDK scrub before repeating it.
The extraction is separate from the container profile's `%TEMP%`; unused
platform files must be removed in the creating RUN after runtime staging.
See [the QNN scratch policy](windows-build-resources.md#extracted-qnn-sdk-scratch).
Do not delete `hcs*` directories or snapshot-store files by hand.

**Symptom.** BK lane: `exporting layers` (or the following `unpacking to …`) prints NOTHING for 20+ minutes after a heavy amd64 layer (the LiteRT-LM Bazel output is the measured case) — or the merge fan-in `COPY --from=media-core C:\runtime C:\runtime` sits silent for 10–15 minutes on a step that took 5 s the run before — and every daemon — buildkitd, containerd, vmcompute, wcifs — sits at 0.00 s CPU, no shim/container process is left, and `buildctl debug workers` still answers in <1 s

**Cause.** **Not a hang — a slow, mostly kernel-side layer export/unpack.** Measured: `exporting layers 1216.3s done` after 20 idle-looking minutes, then `unpacking … 1277.0s done`, and the stage went `OK` at 58:08 (17 min of actual build); arm64 run 12: the fan-in COPY finished `DONE 847.4s` after 14 idle-looking minutes (run 11: 5.1 s), no eventlog entry, nothing written under the buildkitd root

**Fix.** **Wait.** Killing `buildctl` here is exactly the "mid-finalize" kill that manufactures the 0xb7 debris two rows up and costs a `-NoCache` re-run. Bound the wait (a watcher on the log's mtime) instead of judging by CPU: the export shows no user-mode activity by design.

### Every new `RUN` sits silent while C: gains hundreds of GB

**Symptom.** BK lane: a `RUN` header prints and nothing follows, for every step and every solve, even a trivial probe. No `containerd-shim-runhcs-v1` process exists, and `ctr -n buildkit containers ls` lists the waiting containers while `tasks ls` is empty. containerd does thousands of small file operations per second at little CPU. Free space on C: climbs by GB per minute, and one `rm-<n>` directory under `C:\ProgramData\containerd\root\io.containerd.snapshotter.v1.windows\snapshots` has a current LastWriteTime.

**Cause.** **containerd is deleting snapshots, and a new container waits for it.** A new container needs a fresh snapshot, and while the sweep ran none was created (the `rm-<n>` directory is the one in flight). Measured: containerd deleted about 440 GB, most likely the rocm runs' cache after buildkit's `[history]` retention (48 h, 10 entries) let go of it. New RUNs stalled from about 20:37 to 21:31, and `buildctl du` ended at 24 GB. Nothing failed: the waiting RUNs started on their own the second the sweep ended.

**Fix.** **Wait**, and do not kill `buildctl` (the 0xb7 row above). Watch C:'s free space: while it grows, the sweep is running, and the RUN starts when it stops. Afterwards the next chain solve is colder, because the sweep took the unpinned cache of earlier runs with it (tagged `bk-*` images are kept).

### A stage fails instantly with `exit code: 1` and zero container output

**Symptom.** BK lane: a stage fails instantly with `exit code: 1` and **ZERO container output** — no script banner, no stderr, deterministic across retries

**Cause.** **Two solves racing on the same freshly-invalidated ancestor stage.** Measured: a second `Build-Buildkit.ps1` was started while the main chain ran, right after a change to the `common` stage invalidated it for BOTH. Each solve tried to build the same new snapshot chain; one died before its process ever started, hence no output. NOT a script bug — a probe running the identical mounts, module import and `Initialize-SourceBuildScript` against the same base passed cleanly.

**Fix.** Do not run a second solve that shares an ancestor stage you just invalidated. `-ConcurrentAux` is safe because its two branches sit on an ALREADY-BUILT common ancestor. Wait for the running chain, then start the second build. If you must parallelise, first build the shared ancestor once on its own.

### A Python module imports nowhere though its distribution is installed

**Symptom.** In the `:winamd64` and `:winarm64` images, `C:\temp\cpython\PCbuild\amd64\python.exe -c "import Cython"` fails with `ModuleNotFoundError: No module named 'Cython.Shadow'`, while `pip list` shows Cython 3.3.0. `Cython\` holds `shadow.py`, `utils.py` and `stringiotree.py` where `cython-3.3.0.dist-info\record` names `Shadow.py`, `Utils.py` and `StringIOTree.py`. A `pip install --force-reinstall cython` in a container then leaves a lowercase `cython\` directory, and the import still fails.

**Cause.** **A Windows container layer that replaces a file a lower layer holds stores the name lowercased** ([invariant](windows-build-invariants.md#a-layer-that-replaces-a-lower-layers-file-stores-its-name-lowercased)), and the media fan-in replaced thousands. It COPYed media-core's whole site-packages and then media-tvm's. Both branches install the same Cython, numpy, pip, setuptools, wheel and packaging into the toolchain's CPython, so the second COPY lowercased every file of those six distributions, 451 RECORD entries, and the first COPY the toolchain's `README.txt`. Distributions only one branch carries (av, onnxruntime, tvm, iree) kept their names, and so did meson, which `built` installs later. Measured on the local stage images: `bk-windows-media-core` and `bk-windows-media-tvm` each import `Cython.Shadow`, and `bk-windows-media` is the first image that cannot. NTFS opens either spelling, so pip, `importlib.metadata` and every DLL load still work. CPython's import compares the directory listing exactly, and Cython is the one distribution of the six with CamelCase module files. The force-reinstall hits the same trap: pip moves the old `Cython\` away and creates it again in the same layer.

**Fix.** The fan-in now merges both trees in one `RUN` from bind mounts, never by `COPY` (`Merge-SitePackageTree` in `WindowsSitePackages.Common.psm1`). robocopy overwrites in place, so names survive. The merge stops when the branches carry one distribution at two versions, or when any RECORD entry is spelled otherwise on disk afterwards. Both branches install `cython==PY_CYTHON_VERSION`. The smoke gate's section 2 imports `Cython.Shadow` and runs the same RECORD check over the base interpreter. In an image built before the fix, `pip uninstall -y cython` in one `RUN` and `pip install cython==3.3.0` in the next restores it: a delete and a create in different layers keep the name. A venv never had the fault, since its files are new.

### A bind mount of a branch image lists its files but opens none

**Symptom.** The media fan-in's site-packages merge fails with robocopy `ERROR 3 (0x00000003) … The system cannot find the path specified` for every entry of `C:\bkmnt\site-packages\media-tvm`, files and directories alike, while the `media-core` tree beside it merges. The first attempt after the branch image was unpacked may fail earlier, with `failed to activate layer …: hcsshim::ActivateLayer failed in Win32: The process cannot access the file because it is being used by another process. (0x20)`, and the driver's retry then reaches the robocopy failure.

**Cause.** **Not established.** A RUN that bind-mounts the media-tvm *image* sees its listing (49 entries) but cannot open `cython.py`. Mounted alone or beside media-core, the result is the same. The same files open in a RUN on that image, and through a bind of a stage that adds one empty `RUN` layer on top. Measured with buildctl probes, after a drastic `buildctl prune` and a full chain rebuild. It held across a `-NoCacheStage media-tvm` rebuild (a new top layer) and a restart of containerd and buildkitd. The same merge had passed in three solves earlier.

**Fix.** The merge binds `media-core-view` and `media-tvm-view`, two stages that add `RUN cmd /c exit 0` on top of each branch image (`Dockerfile.media-merge-builder`). The `COPY --from=` steps keep reading the images themselves, which works. The view layer never reaches the image, since only the merged files are kept.

The same symptom was observed for a seven-file `C:\bkmods` COPY closure:
`WindowsSourceBuild.Common.psm1` was listed but not loadable before
Hailo and ONNX compilation, including after a successful cache-only cleanup.
A forced-fresh diagnostic COPY briefly restored reads but replaced two mutable
cache generations; it was not a durable fix. Use the [module source-view
invariant](windows-build-invariants.md#copied-module-stages-need-a-readable-view):
each shared, TVM-private, merge and ROCm module COPY stage ends with its own
empty `RUN`. Keep the final COPY before that view, keep compiler-cache mounts
and image tags intact, and validate actual reads separately from a directory
listing or a cached probe. Do not infer a kernel cause from the cleanup timing.

Later, LiteRT reproduced this failure despite an already-cached COPY
and final empty RUN. The actual toolchain control could read and import the
same seven modules through individual host-file mounts, also after inheriting
the first consumer layer. Both LiteRT build RUNs now use that narrow file
closure. Keep the other module views and compiler caches; neither a listing
nor these read/import probes establish full product or architecture acceptance.

The later `2c40a98d` CUDA repeat stopped at the same required-module import
before ONNX compilation. Its independent control could open none of the seven
cached-directory modules and opened, hashed and imported the identical seven
through direct file mounts. The media-core consumers now use that narrow
delivery too; TVM adds only its private module. No compiler-cache reset,
forced no-cache build or daemon restart is the repair. New-source full
qualification, builds and typed CUDA hits remain separate requirements.

---

## Windows: container networking

### Windows ONNX source returns HTTP 404 while other public repositories work

An inaccessible repository is not evidence of broken container DNS or a deleted
project. Check the exact URL and retain the failure. The Windows core pairs its
release with a full original commit; its bounded fallback checks the same commit,
version and recursive submodules from the maintained mirror before any patch.
See [pinned source recovery](windows-sources-and-smoke.md#pinned-windows-onnx-runtime-sources).
QNN separately needs its older header release; its verified local archive retains
CMake population and all original patches, with a SHA256 transport check.
See [the QNN header transport](windows-cross-builds.md#the-qnn-plugin-ep).

### QNN source patches fail with `different line endings` after a local Git archive

Windows Git can apply host `core.autocrlf` while exporting a source ZIP. That
changes LF source bytes and prevents the fork's original patches from applying.
The QNN archive command fixes `core.autocrlf=false` and `core.eol=lf` for that
invocation while retaining repository export attributes. Its regression uses
an enabled host conversion and a later HEAD to check the requested commit's
exact header bytes. A separate real CMake probe applies all six original patches
and reverses them to the canonical export; it proves no plugin compilation.


### `Could not resolve host: github.com` seconds into the first downloading RUN

**Symptom.** BK lane, seconds into the first downloading RUN: `Could not resolve host: github.com` / `git clone failed (exit 128)`

**Cause.** **The CNI `.conf` is missing** — buildkitd then gives the container NO NETWORK ADAPTER AT ALL (not a DNS fault). Confirm in 30 s with a probe RUN: `ipconfig` prints nothing and a raw TCP connect to a literal IP fails *"unreachable network"*; the containerd debug log shows the `HcsCreateComputeSystem` spec with no networking block. Usual cause: someone "converted" `0-containerd-nat.conf` → `.conflist` to fix nerdctl (it cost a launched chain). The subnet-drift guard does NOT catch this and stays green.

**Fix.** Restore it (admin): `pwsh -File windows\scripts\host\Set-ContainerdConfig.ps1` derives the `.conf` from the `.conflist` (never hand-edit a copy — [invariant](windows-build-invariants.md#the-cni-conf-is-derived-from-the-conflist-not-hand-edited)), then `Restart-Service buildkitd -Force`. **Keep BOTH files** — buildkitd needs `.conf`, nerdctl needs `.conflist`. `Build-Buildkit.ps1` now fail-fasts (`Get-CniConfFormIssue`) and `Test-HostSetup.ps1` FAILs on a missing `.conf`.

### `The remote name could not be resolved` — CNI nat subnet drift

**Symptom.** BK RUN steps: `The remote name could not be resolved` (and even direct-IP queries time out)

**Cause.** **CNI nat subnet drift**: dockerd restarts recreate the `nat` HNS network on a new subnet; the static CNI conf then hands out IPs whose gateway doesn't exist

**Fix.** Update `ipam.subnet`/`GW` in the authored `C:\Program Files\containerd\cni\conf\0-containerd-nat.conflist` to match the live `vEthernet (nat)` adapter (`ipconfig`), re-derive the `.conf` with `windows\scripts\host\Set-ContainerdConfig.ps1`, then `Restart-Service buildkitd -Force` (admin). `Build-Buildkit.ps1`'s preflight guard (`Get-CniNatSubnetDrift`) detects this and prints the fix.

### nerdctl DNS failure in build

**Symptom.** nerdctl DNS failure in build

**Cause.** BuildKit container can't resolve hostnames on Windows without a CNI nat CONFIG (`--dns` and `--network host` unsupported)

**Fix.** Fixed: install `0-containerd-nat.conf` into `C:\Program Files\containerd\cni\conf\` (nat.exe was already in ...\cni\bin) — buildkitd RUN steps then have full NAT+DNS. Today both forms are installed (the `.conflist` authored, the `.conf` derived by `Set-ContainerdConfig.ps1`). There is no docker.exe fallback: the classic driver has gone, and the Dockerfiles need BuildKit.

---

## Windows: buildkitd and the store

### A BK compile step freezes silently after `[output clipped, log limit 2MiB reached]`

**Symptom.** BK compile step freezes silently minutes in (0 % CPU, zombie ninja, no log growth) right after `[output clipped, log limit 2MiB reached]`

**Cause.** **buildkitd step-log clip deadlock** (Windows buildkitd v0.32): after the 2 MiB clip the stdio pipe stops being drained; every process blocks on its next write. ONNX's warning flood hits the clip in ~3 min

**Fix.** Set service env `BUILDKIT_STEP_LOG_MAX_SIZE=-1` + `BUILDKIT_STEP_LOG_MAX_SPEED=-1` on buildkitd (registry MultiString `Environment`), `Restart-Service buildkitd -Force`. See docs/windows-build-lanes.md § Getting it going, step 4. `Build-Buildkit.ps1` refuses to start without it (`Assert-BuildkitdStepLogEnv`; `-SkipStepLogGate` for one launch), and `Install-NewHost.ps1` sets it.

### `buildctl prune` returns `Total: 0B` no matter what you pass

**Symptom.** `buildctl prune` returns `Total: 0B` no matter what you pass

**Cause.** **CHECK `du -v` FOR `Shared: true` FIRST — that is almost always the answer.** `Shared` records are pinned by containerd IMAGE TAGS and NO prune flag can take them; prune only ever gets the `Private` slice, and `Reclaimable` describes the LEASE state, not what prune will hand back. **`reservedSpace` is a red herring for this symptom.** Otherwise: refs pinned by BUILD HISTORY (every record incl. failed attempts pins its refs indefinitely) and/or by named `bk-*` image generations

**Fix.** In order: **(1)** `buildctl du -v` and look for `Shared: true` — those records are pinned by containerd image tags and no prune flag can take them, so the lever is an admin `nerdctl --namespace buildkit rmi` of dead stage tags. **(2)** Non-admin: `buildctl prune --free-storage <MB>` — a minimum-free *target*, not an amount to delete; it takes the least recently used records first, which can be the chain's own base (next entry). **(3)** `prune-histories` second, never first. **(4)** Look for a superseded lineage, the big hidden reclaim. The full decision procedure with every measurement: [`windows-build-lanes.md`](windows-build-lanes.md#store-gc).

### After a `buildctl prune`, the next chain rebuilds `Dockerfile.base` from step 2

**Symptom.** A chain that was fully cached minutes earlier rebuilds `Dockerfile.base` from step 2/17 (about 65 min), every later stage misses, and free disk drops by 80+ GB until a stage gate refuses with `below the 40 GB floor`.

**Cause.** On this host any `buildctl prune` drops the solver's cache keys, whichever records it removes; the records themselves survive. A prune of eleven unrelated records by ID was followed by a base rebuild while base's records were all still present, and after a second prune by ID even the step 2-4 results of a run cancelled minutes earlier missed. Every superseded generation then stays on disk without a key that could reach it (three generations, 420 GB, before the cleanup). The rebuilt base reproduces its image digest (`dce07030…` twice), so the miss is not a changed input.

**Fix.** Treat every `buildctl prune` as a full chain rebuild (about 65 min for base alone) and reclaim only when that cost is accepted, never between the stages of a warm chain. When reclaiming, take everything superseded in one go: `inUse` there is an in-memory reference that `Restart-Service buildkitd` clears between runs, after which the old generations' records prune leaves first with `buildctl prune --filter id==<id>`, repeating until a pass removes nothing. Keep the current generation, which the `bk-*` tags hold; local copies of pushed tags go by admin `nerdctl --namespace buildkit rmi`, Stevedore's nerdctl by full path (next entry). A cache hit does not refresh `lastUsedAt`, so `--free-storage` and `--keep-duration` pick base's records first on a warm chain.

### The disk floor refuses the next stage after a toolchain rebuild

**Symptom.** The driver stops with `REFUSED: 49.8 GB free on C:, below the 55 GB floor` at `Dockerfile.media-builder:media-core-built-onnx`, right after the toolchain stage finished OK in about 760 s.

**Cause.** A `windows/generated/versions.env` edit changes the content of base's `COPY windows\generated\versions.env` (step 13/17). Base and every stage below it miss, the toolchain's FROM digest changes, and CPython and LLVM rebuild. Those rebuilds took C: from 72 GB to about 49 GB free; the previous run had both steps cached.

**Fix.** There is no quick fix. Reclaiming the superseded generations costs one chain rebuild (see the entry above) and needs an admin shell; the 55 GB floor stays. Prevention is open: a pin that only a media stage reads still invalidates base while it sits in the file base copies.

### Every delegated reclaim refuses `BuildKit is active or unknown.` with no build running

**Symptom.** `result.json` of `Invoke-StevedoreMaintenance.ps1 -Apply` ends with `BuildKit is active or unknown.`, while `buildctl debug histories` lists only `COMPLETE` builds. `buildctl du` marks a ref and its parents `inUse`. In the chain before, one stage had retried after `hcsshim::ActivateLayer failed … being used by another process. (0x20)`.

**Cause.** The failed layer mount leaked the ref in buildkitd's memory. No build holds it, yet no prune can free it.

**Fix.** Run `Invoke-StevedoreMaintenance.ps1 -Apply -RecurringOnly` again for the recurring policy. An installed one-shot refuses that mode; use [its separately approved Apply](windows-stevedore-and-docker.md#operation-and-logs) instead. An installation with the leak release restarts buildkitd once and goes on ([leaked BuildKit holds](windows-stevedore-and-docker.md#leaked-buildkit-holds)). An older installation needs the one elevated reinstall first.

### `nerdctl --namespace buildkit images` lists nothing in an admin shell

**Symptom.** `nerdctl namespace ls` shows `k8s.io` and `rancher-desktop-extensions`, the `buildkit` namespace has 0 images, and `rmi` of a `bk-*` tag fails `no such image`.

**Cause.** Rancher Desktop's `nerdctl.exe` precedes Stevedore's on `PATH` and talks to Rancher's Linux VM, not the Windows containerd that holds the `bk-*` images.

**Fix.** Call `& 'C:\Program Files\Stevedore\bin\nerdctl.exe' --namespace buildkit ...`; `Get-Command nerdctl -All` shows the order. Its image list prints `local/kataglyphis:bk-*` without the `docker.io/` prefix, so match tags on that form.

### `buildctl` local export dies `file already closed` on a Windows rootfs

**Symptom.** `buildctl` local export of a Windows image dies `error from receiver: write ...\Boot\Fonts\<font>.ttf: file already closed` (nondeterministic file; every layer had already committed)

**Cause.** The `type=local` exporter cannot receive a full Windows rootfs client-side — NOT a host/commit defect (measured on a host whose `type=image,...,unpack=true` export of the same solve was green)

**Fix.** Export `type=image` (what `Build-Buildkit.ps1` and `Test-BuildCopy.ps1` do) or the tar-stream `type=docker,dest=<file>` (`-FinalTar`); never judge host health from a `type=local` export of a Windows image.

---

## Windows: Stevedore and the docker service

### `cannot access containerd socket ... Zugriff verweigert` (non-admin)

**Symptom.** `nerdctl ...`: `cannot access containerd socket ... Zugriff verweigert` (non-admin)

**Cause.** containerd's pipe is admin-only (its service lacks `--group docker-users`, unlike dockerd/buildkitd)

**Fix.** Use `docker.exe` (dockerd pipe) or `buildctl` (buildkitd pipe) — both are docker-users-accessible. nerdctl needs an elevated shell.

### `runtime "com.docker.hcsshim.v1" binary not installed`

**Symptom.** Stevedore docker build: `runtime "com.docker.hcsshim.v1" binary not installed`

**Cause.** Service default runtime uses `hcsshim-v1` shim which isn't shipped

**Fix.** Change to `runhcs-v1`: `sc config stevedore binPath="..." --default-runtime=io.containerd.runhcs.v1"` (see docs/windows-stevedore-and-docker.md § Fix 2)

### `failed to create TTRPC connection`

**Symptom.** Stevedore docker build: `failed to create TTRPC connection`

**Cause.** Shim binary mismatch (runhcs copied as hcsshim)

**Fix.** Remove the bad shim copy: `del "C:\Program Files\Stevedore\bin\containerd-shim-hcsshim-v1.exe"`. Apply Fix 2 instead.

### Stevedore service won't start (1053 timeout)

**Symptom.** Stevedore service won't start (1053 timeout)

**Cause.** Windows Defender blocking dockerd.exe OR stale daemon.json from Docker Desktop

**Fix.** `Add-MpPreference -ExclusionProcess "dockerd.exe"` AND delete `C:\ProgramData\docker\config\daemon.json`

### `error getting credentials - err: exit status 1`

**Symptom.** `error getting credentials - err: exit status 1`

**Cause.** wincred credential helper fails because dockerd runs as SYSTEM without interactive session

**Fix.** Treat the helper failure as a failed registry setup even for a public image.
The containerd 2.4.2 transfer client logs a credential error and continues without
answering the pending authentication request ([source](https://github.com/containerd/containerd/blob/v2.4.2/core/transfer/registry/registry.go#L253-L256)).
The rootless Linux preflight stopped making progress before creating a
container; the same pinned Ubuntu image pulled in 17 seconds with a private empty
Docker configuration. This supports the credential-stream diagnosis; it does not
prove every registry stall has that cause.

For a pinned **public** base, use a per-run `DOCKER_CONFIG` containing
`{"auths":{}}`, and select the native Linux nerdctl rather than a Windows/Rancher
wrapper inherited through PATH. Keep the user's credential and context files
unchanged. Start a new client after the failed preparatory pull has ended; verify
its exact PID/command and that no build/container started before cancelling it.
Active builds and exports remain protected. Private registries still require their
normal authenticated configuration. See the [local proof workflow](gate-operations.md#preserved-local-proof-workflows).

### `failed to extract layer ... failed to find link target` pulling servercore

**Symptom.** `failed to extract layer ... failed to find link target` when pulling servercore

**Cause.** containerd windows snapshotter can't handle certain Windows reparse points in the layer

**Fix.** Use `docker.exe pull` instead of `nerdctl pull`. Docker Engine's layer extraction handles reparse points correctly.

---

## Windows: build content and toolchain

### The CUDA network installer exits 0xE0E00019

**Symptom.** The nvidia sdk layer fails 1.4 s into `Install-Cuda.ps1`: `CUDA installation failed with exit code: -522190823`. The installer writes no log.

**Cause.** The installer refuses an unknown `-s` subpackage name. 13.5 dropped `occupancy_calculator`, and `thrust` became an empty placeholder package. The CCCL headers now ship in `cccl`. Each `<nvi name=...>` in the unpacked installer (`7z x`) is a valid name.

**Fix.** The pinned list names `cccl` and neither of the other two. `Host.CudnnInstallation.Tests.ps1` holds the list, and the `cub.cuh` check after the install still catches a missing CCCL. Recheck the list against the unpacked installer on every CUDA bump.

### The ROCm tarball fails to extract: `No space left on device`

**Symptom.** The rocm sdk layer fails in `Install-Rocm.ps1` with `tar exited 1 extracting C:\temp\therock-dist-windows-multiarch-10.2.0.tar.gz` and a wall of `Write failed: No space left on device`, while the host still has over 100 GB free.

**Cause.** The multiarch tarball is 5.2 GB and its tree is 15.2 GB. Both sat in the RUN's 20 GB scratch at once ([§ The 20 GB RUN scratch](windows-build-resources.md#the-20-gb-run-scratch)).

**Fix.** The RUN mounts a cache at `C:\rocm-tarball-cache`, and `Install-Rocm.ps1 -TarballCacheDir` downloads there. Only the tree fills the scratch. A cached copy that matches the pin is reused, and another release's tarball is removed. `Rocm.TarballCache.Tests.ps1` holds the mount and the reuse.

### IREE fails to install: `No space left on device`

**Symptom.** The rocm `media-tvm-built` stage builds all 9,360 IREE steps, then its install stops: `file INSTALL cannot copy file ".../_mlir_libs/MLIRPythonSupport-mlir.lib" ... No space left on device`. The host still has 80 GB free.

**Cause.** CPython, TVM and IREE ran in one RUN, and their trees shared its 20 GB scratch. On rocm, IREE also builds the HIP driver and the rocm backend, so it is larger than on cpu or nvidia ([§ The 20 GB RUN scratch](windows-build-resources.md#the-20-gb-run-scratch)).

**Fix.** The stage has two RUNs. The first stops after TVM, and the second starts at IREE with a fresh scratch. `SourceBuild.IreeScratch.Tests.ps1` holds the split, and `BuildKit.MountStub.Tests.ps1` holds each RUN's module set.

### The WebGPU wheel check finds no `WebGpuExecutionProvider`

**Symptom.** The rocm onnx stage fails in phase 6: `WebGPU EP: the wheel lists [DnnlExecutionProvider, DmlExecutionProvider, XnnpackExecutionProvider, CPUExecutionProvider], no WebGpuExecutionProvider`, after the WebGPU EP compiled and linked.

**Cause.** The EP is ORT's static plugin. ORT 1.31.1's `get_execution_providers.cc` lists it only under `USE_WEBGPU && !ORT_USE_EP_API_ADAPTERS`, so `get_available_providers()` can never show a plugin.

**Fix.** The gates prove the plugin's registration with an unregister and a negative control, and the rocm-check binds its session through `get_ep_devices()` ([§ ONNX Runtime WebGPU EP](windows-rocm.md#onnx-runtime-webgpu-ep-rocm-lane-spike)). `Rocm.OrtWebGpu.Tests.ps1` and `Rocm.OrtWebGpu.Check.Tests.ps1` hold both.

### cl.exe rejects /Wcast-function-type-strict

**Symptom.** The nvidia opencv stage fails on its first CUDA object: `cl : Befehlszeile error D8021 : Ungültiges numerisches Argument /Wcast-function-type-strict`.

**Cause.** OpenCV 5.1's `ocv_add_modules_compiler_options` adds `-Wcast-function-type-strict` and `-Wimplicit-fallthrough` with `add_compile_options` when the compiler is clang. That reaches CUDA sources too, and nvcc's `-forward-unknown-to-host-compiler` hands both to its MSVC host compiler.

**Fix.** `001-cmake-clang-cl-compat.patch` wraps both in `$<$<NOT:$<COMPILE_LANGUAGE:CUDA>>:...>`. `SourceBuild.OpencvCudaFlags.Tests.ps1` holds it.

### ONNX GenAI: `no matching member function for call to 'emplace'` at `config.cpp`

**Symptom.** The GenAI object build stops at `src/config.cpp(3236,23)`, on `v_.snapshot_cache.emplace();`, with `requirement 'is_constructible_v<…SnapshotCache>' was not satisfied`. The driver logs `FAILED: [code=1] CMakeFiles/onnxruntime-genai-obj.dir/src/config.cpp.obj`, and the `-j1` retry fails the same way.

**Cause.** clang-cl (22.1.3 on the host, 23.1.7 in the image) rejects the zero-argument `std::optional<SnapshotCache>::emplace()` in the context of `config.h`, although `SnapshotCache` is default-constructible. A copy of the struct alone compiles, and the full header does not. The exact clang mechanism is not isolated.

**Fix.** `Install-GenaiSnapshotCachePatch` in `windows/scripts/build/Build-OnnxGenaiFromSource.ps1` rewrites that one statement to `v_.snapshot_cache = Config::Engine::DynamicBatching::SnapshotCache{};`, which builds the same value. It throws when the statement is spelled differently, so the patch cannot skip silently. Test: `windows/scripts/tests/SourceBuild.GenaiSnapshotCachePatch.Tests.ps1`.

### libvpl: `undefined symbol __declspec(dllimport) fread` at the FFmpeg configure step

**Symptom.** FFmpeg configure reports `ERROR: libvpl >= 2.6 not found`. Probing libvpl, `lld-link` then reports `undefined symbol __declspec(dllimport) fread`, and similar CRT symbols.

**Cause.** libvpl calls `cmake_policy(SET CMP0091 NEW)` before `project()`, while `MSVC` is still unset. `USE_MSVC_STATIC_RUNTIME=ON` is therefore ignored, and libvpl's objects link against the DLL CRT.

**Fix.** `windows/scripts/build/Build-FfmpegCodecs.ps1` also passes `-DCMAKE_POLICY_DEFAULT_CMP0091=NEW`. `SourceBuild.FfmpegLibvpl.Tests.ps1` checks that the flag is passed.

### FFmpeg `make install` fails with `unexpected EOF while looking for matching '"'`

**Symptom.** `make: *** [ffbuild/library.mak:154: install-libavutil-headers] Error 2`, with the shell reporting an unterminated quote. The build continues until the `.pc` gate reports that `libavutil.pc` is missing.

**Cause.** The quiet-mode install recipe prints one line per header with `printf`. For libavutil's 103 headers that line is about 11,900 characters, longer than the shell accepted here. The exact limit is not measured. The step was also `-Optional`, which turned the failure into a warning.

**Fix.** `make install V=1` keeps the plain `INSTALL_FILES` line (about 2,300 characters). The step is no longer `-Optional`, and on failure the driver runs `make -n install V=1` to show the recipe the shell could not parse. Test: `windows/scripts/tests/SourceBuild.FfmpegInstall.Tests.ps1` (mutation-checked).

### LiteRT-LM genrule: `python3: command not found` (exit 127)

**Symptom.** The `media-litert-built` stage stops in bazel's genrule `@@litert//ml_drift_delegate/delegate/serialization_weight_cache:generate_build_identifier` with `python3: command not found`, then `Exit 127`. The driver marks it not transient and does not retry.

**Cause.** LiteRT's BUILD runs a bare `python3` in its genrules. The genrule PATH holds the stage's CPython directory, `C:\temp\cpython\PCbuild\amd64`, but that directory contains only `python.exe`.

**Fix.** `Write-BazelPython3Shim` in `windows/scripts/build/Build-LitertLmBazel.ps1` writes `C:\bzl-tools\python3`: a `#!/bin/sh` script that `exec`s the stage's CPython with its arguments forwarded. It throws when that CPython is missing, and it runs before bazel starts. Test: `windows/scripts/tests/Build.LitertLmBazel.Tests.ps1` (mutation-checked). The test does not run a genrule; the LiteRT-LM build does.

### Highway under clang 22+ and 23: `requires target feature 'avx512f'`

**Symptom.** The `media-litert-built` stage stops compiling `support/preprocessor/pixel_convert.cc`: `ERROR: C:/llm/support/preprocessor/BUILD:410:11: Compiling support/preprocessor/pixel_convert.cc failed: (Exit 1): clang-cl.exe failed`. The compiler output holds `external/highway\hwy/ops/x86_512-inl.h(283,24): error: always_inline function '_mm512_set1_ps' requires target feature 'avx512f'`, then 15 more `avx512f` errors and `avx512bw` errors on other intrinsics. Bazel ends with `bazel build failed (1)`. The same errors came first with Highway 1.3.0 and again after the move to 1.4.0, with clang 23.1.7 in the toolchain.

**Cause.** LiteRT-LM v0.20.1 pins Highway 1.3.0 in its WORKSPACE. Highway 1.3.0 still assumes clang's `evex512` feature, which clang 22 removed, so its AVX-512 inline functions cannot be inlined into code built without `avx512f` (google/highway#2705). Highway 1.4.0 is the pin now, and clang 23.1.7 still rejects its AVX-512 intrinsics in the `pixel_convert.cc` build. I found no later upstream change for it. On the host, clang-cl 22.1.3 compiled a one-file probe on 1.4.0 (exit 0), but that probe does not include `pixel_convert.cc`, so it does not prove the container build.

**Fix.** `Get-LitertLmBazelArg` in `windows/scripts/build/Build-LitertLmBazel.ps1` disables Highway's AVX-512 targets, so Highway builds only its AVX2 path in LiteRT. The owner chose this; the exact set and the exception are in [the build invariants](windows-build-invariants.md#highways-avx-512-targets-the-one-disabled-set). `Set-LitertLmHighwayPin` (step 3/6) still rewrites LiteRT-LM's highway `http_archive` to Highway 1.4.0. The version and sha256 come from `versions.env` (`LITERT_LM_HIGHWAY_VERSION`, `LITERT_LM_HIGHWAY_SHA256`). It refuses a version that is not a release, a digest that is not 64 hex characters, and a WORKSPACE without exactly one highway block. Still rejected: a per-file `/clang:-mavx512f`, which lets the whole translation unit use AVX-512. Tests: `windows/scripts/tests/Build.LitertLmWorkspace.Tests.ps1` (the pin) and `windows/scripts/tests/Rocm.LitertLm.Tests.ps1` (the copt, mutation-checked). The tests do not compile Highway; the LiteRT-LM build does. Not measured: the speed of the AVX2 path in LiteRT.

### IREE's regenerate fails with `failed recompaction` on the cache mount

**Symptom.** The `media-tvm-built` stage stops in IREE's configure after `[1/2] Re-running CMake`: `ninja: error: failed recompaction: No such file or directory` in `_deps/nanobind-subbuild`, then `CMake step for nanobind failed: 1`. The three attempts fail the same way. Two later forms: the free-threaded twin re-configures the populated tree, and `ninja -C C:/iree-build -t restat build.ninja` prints the same line, then `CMake Generate step failed`; and in the main pass, `[1/N] Re-running CMake` cycles during the build end in `FAILED: [code=1] build.ninja`.

**Cause.** CMake 4.5 runs `ninja -t recompact` in each FetchContent subbuild after it generates. Ninja writes `.ninja_log.recompact` and renames it over `.ninja_log`. The IREE tree was the `iree-build-winamd64` cache mount, where that rename fails with `ERROR_PATH_NOT_FOUND`: the create-then-rename class in [Run-side wcifs symptoms](windows-build-lanes.md#run-side-wcifs-symptoms-process-isolation). The failing call was not observed in the subbuild. A minimal FetchContent project on the host (CMake 3.29, Ninja 1.12) does not fail. In the twin and main-pass forms the failing call is `ninja -t restat` on the main tree. Per the Ninja source, read in part, it recompacts a log once the log has grown. Not established: what starts the main-pass regeneration cycles.

**Fix.** The ninja logs moved into a fresh build root in the RUN's scratch, where renames work; only the bulk build dirs reach the cache mount, through junctions. The twin no longer empties the tree. With Python bindings, IREE's configure still passes `-DFETCHCONTENT_BASE_DIR=C:/temp/iree-deps`, so the subbuilds stay off the mount. Invariants: [FetchContent's base dir stays off the IREE cache mount](windows-build-invariants.md#fetchcontents-base-dir-stays-off-the-iree-cache-mount) and [the IREE build root keeps the ninja logs off the cache mount](windows-build-invariants.md#the-iree-build-root-keeps-the-ninja-logs-off-the-cache-mount). Tests: `SourceBuild.IreeScratch.Tests.ps1`, with mutation entries in `docs/scripts/mutations.json`. Not covered: a bulk dir missing from the list fails after the build, with its name. The next chain run through the wheels is the proof.

### sccache fails `os error 3` writing IREE's objects

**Symptom.** The `media-tvm-built` stage stops in IREE's main build. ninja prints `FAILED: [code=4294967294]` for objects under `build_tools\third_party\flatcc` and `llvm-project\…\PDL`. Each one follows `sccache: error: failed to persist temporary file: The system cannot find the path specified. (os error 3)`. The driver retries the build and it fails the same way, then the RUN ends with `buildctl failed (exit 1)`. Most objects of the same build compile.

**Cause.** The failing objects sit in nested directories that ninja creates during the build. Objects directly in directories that configure made compile fine. The IREE tree is the `iree-build-winamd64` cache mount, and its names were populated by an earlier RUN. The mount loses writes into those names, as [the disk-level note](windows-build-resources.md) records. Not established: why only some nested directories fail.

**Fix.** IREE builds in the RUN scratch: the media-tvm RUN mounts no `iree-build` cache, and `Resolve-IreeBuildDir` takes the tree under the source checkout. The fresh `r<8 hex>` directory per RUN did not help: run `20261213-202641` failed in `…iree_hal_local_elf_arch.objects.dir\arch\`, a directory that RUN created. `Test-SccacheMountPersist.ps1` replays sccache's write (`Dockerfile.implib-probe`, `PROBE_SCRIPT`). Every directory an earlier RUN left on the mount refused `MoveFileExW` with error 3; directories made fresh in the probe's RUN, direct or through a junction, did not. Not established: why one directory breaks inside the RUN that made it. Not covered: whether IREE fits the 20 GB scratch. The next chain run is the proof; if it runs out of space, IREE splits into separate RUNs. Test: `SourceBuild.IreeScratch.Tests.ps1` refuses an IREE cache mount on the RUN; mutation entry `lib.iree-scratch-cache-mounted`.

### `flutter pub get` fails `Rename failed … os error 3` in the final RUN

**Symptom.** The `final` stage stops in the flet client install (`Install-FletClient.ps1`). The RUN log shows `Rename failed, path = 'C:\flet-client-pub\_temp\dir…' (OS Error: The system cannot find the path specified, errno = 3)`, then `Failed to update packages.` and `flutter pub get --enforce-lockfile failed (exit 66)`. The RUN ends with `[bk:final] buildctl failed (exit 1)`.

**Cause.** `windows/Dockerfile` mounted `C:\flet-client-pub` as a cache mount and pointed `PUB_CACHE` at it. pub writes into `_temp` and renames each entry into the cache. On the mount, the state an earlier RUN left behind breaks that create-then-rename with `os error 3`, the same loss as [the disk-level note](windows-build-resources.md) records. Not established: which earlier RUN left the `_temp` tree.

**Fix.** The mount is gone. `PUB_CACHE` is `C:\temp\flet-pub`, the RUN's own scratch, the same move the IREE build made for its FetchContent. The cost: pub downloads its packages on every build; the lock pins the versions. Tests: `FletClient.Install.Tests.ps1` asserts the mount is absent and `PUB_CACHE` names the scratch path. Mutation entries: `flet-build.dockerfile-flet-pub-cache-mount-back` and `flet-build.dockerfile-flet-pub-cache-dir-back`. Not covered: whether the download time is acceptable for the warm lane. The next chain run past the final stage is the proof.

### The arm64 final RUN cannot find `C:\opt\OrchestrANT\.venv\Scripts\python.exe`

**Symptom.** On the arm64 chain, the `final` stage stops in the flet client install: `Invoke-FletTrim` reports that the term `C:\opt\OrchestrANT\.venv\Scripts\python.exe` is not recognized.

**Cause.** `windows/Dockerfile` ran the trim with the OrchestrANT venv's python. The torch stage creates that venv, and the cross lane drops the torch stage, so on arm64 `final` builds on media and the venv does not exist.

**Fix.** The trim runs with `$env:PYTHON_BUILD_BIN\python.exe`, the host CPython that the toolchain stage puts on every lane. The trim script needs only the standard library.

**Tests.** `FletClient.Install.Tests.ps1` asserts the call, that the Dockerfile names no OrchestrANT venv, and that the toolchain stage still sets `PYTHON_BUILD_BIN`. Mutant `flet-build.dockerfile-trim-python-venv-back`.

**Not covered.** A real arm64 `final` build; the next arm64 chain proves it.

### `Cannot process argument transformation on parameter 'ReleaseDir'` after the flet build

**Symptom.** After flutter's Windows and web builds, the final RUN stops with `Install-FletClient.ps1: Cannot process argument transformation on parameter 'ReleaseDir'. Cannot convert value to type System.String.` The RUN then fails with `did not complete successfully: exit code: 1`. The MSB8029 warnings come before it in the same RUN.

**Cause.** `Invoke-FletFlutter` and `Invoke-FletTrim` let the tools' stdout reach their caller. `Build-FletClient` returned those lines together with the Release path, so `$releaseDir` became an array. A `[string]` parameter refuses a multi-element array: a standalone repro gave three items without a sink and one with it. The pub failure above hid this, because it stopped the RUN before the build.

**Fix.** Both helpers end in `| Out-Host`, which [the native-output invariant](windows-build-invariants.md#a-functions-native-output-becomes-part-of-its-return-value) requires. The output still reaches the RUN log.

**Tests.** `FletClient.Install.Tests.ps1`, Describe `Build-FletClient with tools that print`: the real helpers run against stand-ins that print, and the test asserts that one path comes back. The older tests mock both helpers, so they never saw the leak. Mutation entries `flet-build.client-flutter-stdout-leaks-back` and `flet-build.client-trim-stdout-leaks-back` both bite.

**Not covered.** The real flutter output. The MSB8029 warnings: the build directory sits in the container's temp path, and the build still exited 0. Value-returning helpers in other `windows/scripts/` files that run native tools without a sink.

### `lld-link: error: no such file or directory` on a binding DLL's import library

**Symptom.** The `media-tvm-built` stage stops at IREE's link of `compiler/bindings/python/iree/compiler/_mlir_libs/nanobind-abi3-mlir.dll`: `FAILED: … nanobind-abi3-mlir.lib`, then `lld-link: error: no such file or directory`. The message names no path. A retry in the same RUN fails at the same link.

**Cause.** LLD writes an import library to a temporary file in the same directory and renames it over the target. The likely failure is that rename on the `iree-build-winamd64` cache mount, in the create-then-rename class of [Run-side wcifs symptoms](windows-build-lanes.md#run-side-wcifs-symptoms-process-isolation). Not established: why the static archives beside it (`lib\`, `llvm-project\lib`) write fine on the same mount, and why the `_mlir_libs` write fails only some of the time. The failing call was not observed.

**Fix.** `Set-IreeMlirLibsLocal` in `Build-IreeFromSource.ps1` makes both `_mlir_libs` dirs (IREE's bindings and MLIR's `python_packages`) junctions to `C:\temp\iree-mlir-libs\…`. It runs before the configure, when Python bindings are on. Invariant: [the binding import libraries go to a local dir through a junction](windows-build-invariants.md#the-binding-import-libraries-go-to-a-local-dir-through-a-junction). Tests: `SourceBuild.IreeScratch.Tests.ps1`. Not covered: the configure, link, install and wheel stage through the junction. The next chain run is the proof.

### The TVM wheel install prints pip's dependency `ERROR:`

**Symptom.** The `media-tvm-built` stage log has `ERROR: pip's dependency resolver does not currently take into account all the packages that are installed.` Below it come `apache-tvm 0.27.0 requires ml_dtypes, which is not installed.` and the same line for numpy. The build goes on, but the log breaks the no-`ERROR:` rule.

**Cause.** `Install-TvmNativePythonWheel` installs the apache-tvm wheel with `--no-deps`. pip then checks the environment. The wheel declares numpy and ml_dtypes, and neither was installed yet. ml_dtypes came after the wheel, as a best-effort install.

**Fix.** numpy and ml_dtypes install first, as required pins, before the `--no-deps` wheel install. cloudpickle and psutil stay best-effort. Tests: `SourceBuild.TvmRuntimeDeps.Tests.ps1`. Swapping the order, or adding `-Optional`, turns it red. Invariant: [apache-tvm's runtime deps install before its wheel](windows-build-invariants.md#apache-tvms-runtime-deps-install-before-its-wheel). Not covered: the text pip prints. The test checks the call order, not the output.

### A stop with no sccache server prints `sccache: error:`

**Symptom.** The first sccache use in a fresh container logs `sccache-prologue| sccache: error: couldn't connect to server`, then `caused by: No connection could be made … (os error 10061)`. The text is lowercase, but the chain's check reads it as an error.

**Cause.** `Start-SccacheServerSession` stops the server before it starts one. A fresh container has no server, so the stop is refused. The refusal is expected there, but it was printed as an error.

**Fix.** The stop call passes `-Quiet` to `Invoke-SccacheServerCommand`. A refusal with `couldn't connect to server` prints one line: `no server was running to stop`. Any other stop output prints as before. Tests: two `It` blocks in `SourceBuild.SccacheSession.Tests.ps1`. One checks that the refusal is not an error line. The other checks that a real stop failure still prints. Printing the refusal again, or swallowing all stop output, turns one of them red. Not covered: a server that runs but does not answer gives the same refusal, and this line reports it as "no server was running".

### The S3 check fails on a write that the endpoint reset mid-upload

- **Symptom.** `sccache-s3-check| FAIL: 1 write(s) to the S3 level failed, and this lane re-uploads none` ends the stage. The server log dump holds `opendal::services ERROR … service=s3 … written=21673980: write close failed Unexpected (temporary) … connection error: An existing connection was forcibly closed by the remote host`. The CPU chain run `20261211-120539` hit it in `media-merge` (GStreamer), at 11:44:01 UTC.
- **Cause.** The LAN S3 endpoint (Garage) reset one connection during a 21.7 MB PUT. sccache does not retry a streamed write, so that object never reached the S3 level. The L0 webdav copy is intact. An anonymous probe of the endpoint answered afterwards with HTTP 403, so it was up. The gate counts the RUN's failed writes and fails it on the first one; that is the designed behaviour.
- **Fix.** The drain re-uploads, as the Linux lane does. After the server stops, `Resolve-SccacheS3WriteFailure` reads the paths the server log names, fetches each object from the webdav level and PUTs it to S3 with a SigV4 request (`New-SccacheS3Request`, signed as `sccache-s3-level.sh` signs). The check passes only when every named object is back: `sccache-drain| re-uploaded <n> of <m> failed write(s) from the webdav level`. Otherwise it fails with `the re-upload did not recover them all`. The arm64 chain hit the same failure a second time (37 resets within 45 s, while an image upload ran); that made the owner choose the re-upload.
- **Tests.** `SourceBuild.SccacheS3Check.Tests.ps1`: the signature matches the Linux signer's on fixed inputs, and a missing object or a second reset still fails. Not covered: a real Garage endpoint; the next chain's drain line shows it.

### Console times carry a `Z` but are local time

- **Symptom.** A driver line reads `2026-12-11 12:45:13Z`, while sccache's lines for the same moment read `11:44:01Z`. On this host (W. Europe Standard Time) the two differ by one hour.
- **Cause.** `Write-StructuredLogEntry` stamped with `Get-Date -Format u`. That prints the local DateTime with a literal `Z`. sccache's own lines are UTC.
- **Fix.** The stamp is `[datetime]::UtcNow.ToString('u')` in `windows/scripts/modules/WindowsInstaller.Common.psm1`. Test: `Installer.StructuredLog.Tests.ps1`. With the old line, the test fails with `3600 s off the UTC clock`.
- **Note.** Logs written before this fix show local time under `Z`. Convert them from the host's zone before comparing them with sccache's UTC lines.

### `sccache-s3-check` reports zero compiles right after a FAIL

- **Symptom.** After a FAIL, the epilogue dumps the server log a second time, and a second check prints `sccache-s3-check| no compiles in this RUN; nothing to check`.
- **Cause.** `Invoke-GstSourceBuild`'s `catch` called `Complete-SccacheServerSession` again. The first call had stopped the server. The second call's `--show-stats`, in `Wait-SccacheUploadDrain`, started a fresh server, which reports zero counters. The check then passed as idle, and the stop ran twice.
- **Fix.** A session completes once. `Complete-SccacheServerSession` sets `$script:SccacheSessionCompleted` after it stops the server and returns early while the flag is set. `Start-SccacheServerSession` clears it (`windows/scripts/modules/WindowsSourceBuild.Common.psm1`). The flag is set after the stop, so a failure before the stop still leaves its stop and log dump to the catch.
- **Tests.** `SourceBuild.SccacheSession.Tests.ps1`, "a second completion in the same session neither stops nor probes the server again". Removing the guard fails it with `expected [1] but got [2]`.

### `ERROR: Subproject wayland is buildable: NO` in the GStreamer meson setup

- **Symptom.** The meson setup log of `Build-GstreamerFromSource.ps1` prints `wayland-protocols| ERROR: Subproject wayland is buildable: NO`. The build goes on, but the line contains `ERROR:`, which the acceptance check counts.
- **Cause.** `-Dwrap_mode=forcefallback` builds each missing dependency from a subproject. gst-plugins-bad looks up `wayland-protocols` in two places. The `wayland` feature gates the lookup in `gst-libs/gst/wayland`, but the Vulkan block (`gst-libs/gst/vulkan/meson.build`) looks up `wayland-client` and `wayland-protocols` with `required: false` whenever `vulkan-windowing` is `auto`, its default. The feature does not reach that block. The fallback then needs a `wayland` subproject that the GStreamer tree does not ship, so it fails with the ERROR line.
- **Fix.** Three arguments in `Get-GstMesonSetupArgs`: `-Dgst-plugins-bad:wayland=disabled`; `-Dgst-plugins-bad:vulkan-windowing=x11`, the only valid value that is neither `auto` nor `wayland`, so the Vulkan lookup is skipped (Windows still gets its win32 winsys); and `-Dgst-plugins-bad:va=disabled`, because libva's fallback fails on `win32/va_win32.h` and the `va` plugin is not built on Windows.
- **Tests.** `SourceBuild.GstreamerWayland.Tests.ps1` checks all three arguments; removing one fails it. Not covered: whether meson still runs the lookup. The next chain's setup log shows that.

### `Unknown option: "cairo:win32"` in the GStreamer meson setup

- **Symptom.** The meson setup log of `Build-GstreamerFromSource.ps1` prints `cairo| Exception: Unknown option: "cairo:win32".` and the feature summary shows `cairo : NO Unknown option`. The same setup prints `gst-devtools| Exception: Unknown option: "gst-devtools:dots-viewer"`.
- **Cause.** cairo 1.18.4 has no `win32` option. Its win32 backend is always built for a Windows host, so the argument could never switch it off. That backend crashes clang-cl (LLVM 22, `mmintrin.h` `__builtin_shufflevector`). gst-devtools names its option `dots_viewer`, with an underscore.
- **Fix.** Both invalid arguments are gone. cairo stays out by turning off each requester: `gst-plugins-good:cairo`, `gst-plugins-base:pango`, `gst-plugins-bad:analyticsoverlay`, `gst-plugins-bad:rsvg` and `gst-plugins-bad:ttml`, plus the top-level `python` (pygobject asks for pycairo) and `devtools` (GstValidateVideo asks for cairo). None of them shipped in the failed run, so the image should not change; the rebuild's install list confirms it. Dropping only the `win32` argument would not help, since that backend is built anyway.
- **Tests.** `SourceBuild.GstreamerCairoOff.Tests.ps1` checks each disable and fails if either invalid argument returns. The `gstreamer-cairo.*` mutation entries break each one. Not covered: an option name that does not exist in 1.29.2; a wrong name shows as an `Unknown option` line in the next setup log.

### `No match was found` for Pester or PSScriptAnalyzer in Windows CI

**Symptom.** A PowerShell quality or submodule-pin job stops during
`Install-Module` with `No match was found`; lint or Pester assertions never run.

**Cause.** PowerShell Gallery temporarily returned an empty module lookup. The
requested pinned versions still exist, and another job can succeed on the same
pin while this job fails.

**Fix.** The shared `WindowsCi.ModuleBootstrap.psm1` accepts an already installed
matching version, retries Gallery installation with terminating errors, and
verifies the version after each attempt. A final failure stays red; rerun the
job after checking the Gallery when the retry budget is exhausted.

### `fatal: remote helper 'https' aborted session` during Windows CI checkout

**Symptom.** The short-path Windows clone walks through
`third_party/ANTfrastructure/third_party/DocumANTation/.../third_party/ANTfrastructure`
until Git reports `fatal: remote helper 'https' aborted session`; the container
build never starts.

**Cause.** The clone treated the `submodules: true` input as `--recursive`.
That descends into a cyclic documentation subtree and eventually exceeds Git's
internal gitdir limit.

**Fix.** The shared short-path clone now distinguishes `true` (direct entries)
from `recursive` (nested entries). Use `recursive` only for lanes that need
nested source trees, and exclude irrelevant cyclic submodules when recursion is
required. The reusable Windows Python CI workflow exposes the same choice
through its `submodules` input. See [the action contract](../.github/actions/README.md#clone-into-short-path)
and [Python CI setup](python-ci.md#the-windows-build-driver).

### Windows media build crawls; `Building with ninja -j2`

**Symptom.** Windows media build crawls; `Building with ninja -j2` in the stage log (`logs\windows-build-logs\bk-<runid>-Dockerfile.media-builder-media-core-*.log`)

**Cause.** `-j2` is the FLOOR of `Get-BuildJobCount` (`max(2, min(cores, MEMORY_LIMIT_GB/4))`), so the container resolved a near-zero memory budget — BK RUN steps are process-isolated with all host CPUs, so this is memory-bound, not a CPU cap. *(Historical: on the classic lane the same line meant media-core had fallen back to a 2-CPU `docker build` instead of `Invoke-RunCommitStage`; that driver has gone.)*

**Fix.** Check the driver's `preseed: memory-limit-gb=<N> published` line and that the stage carries `SCCACHE_WEBDAV_ENDPOINT` — #51 publishes the budget to the WebDAV rather than as an ARG/ENV (both are cache keys), and a container that cannot read it falls back to CIM host RAM. Worked numbers: [`windows-build-resources.md`](windows-build-resources.md) § Media fan-out and memory budgeting.

### Rust smoke test: "rustup could not choose a version of cargo/rustc"

**Symptom.** Rust smoke test fails: "rustup could not choose a version of cargo/rustc"

**Cause.** A **toolchain-less** rustup (proxy shims in `CARGO_BIN` that resolve no toolchain) — e.g. `rustup-init --default-toolchain none`, or an image from before the Cargokit fix

**Fix.** rustup WITH a default toolchain (`RUST_VERSION`) IS the sole provider (`Install-RustToolchain.ps1`); `CARGO_BIN` on the rustup path is by design. Fix with `rustup default $env:RUST_VERSION`; never add a second provider (no scoop rust) ([`windows-build-invariants.md`](windows-build-invariants.md#rust-rustup-with-a-default-toolchain-is-the-sole-provider)).

### A GitLab download "succeeds" with HTTP 200 but is a few KB

**Symptom.** A download from gitlab.freedesktop.org / code.videolan.org "succeeds" (HTTP 200) but is a few KB and extraction fails — e.g. GStreamer wraps "downloaded but extraction into X failed"

**Cause.** **Anubis anti-scraper**: browser User-Agents without JS get an HTML challenge page as a 200 (the shared `Invoke-DownloadWithRetry` sends a browser UA). Second variant: `.git` left in a GitLab `/-/archive/` URL serves HTML even to curl. Both burned a merge run.

**Fix.** Both halves live in `Invoke-GstWrapProvisioning` (in `WindowsMeson.Common.psm1` — the merge-lane leaf mounted by `Dockerfile.media-merge-builder` only, so editing it costs the GStreamer layer and not the whole media chain): it fetches via `Invoke-WrapDownload` (curl-native UA + gzip/bzip2 magic-byte check) and strips `.git` from GitLab archive URLs in both branches. Diagnosis in 10 s: read the first bytes — `<!doctype html>` = challenge page, not a corrupt archive.

### `TVM: llvm-config.exe not found on PATH`

**Symptom.** tvm stage: `TVM: llvm-config.exe not found on PATH` (#47 gate)

**Cause.** Scoop LLVM never ships llvm-config or dev libs — TVM was silently USE_LLVM=OFF (no CPU codegen). NOT a broken PATH.

**Fix.** The self-heal in `Build-TvmFromSource.ps1` builds a pinned minimal LLVM from source ([`windows-build-invariants.md`](windows-build-invariants.md#tvm-builds-its-own-minimal-llvm--do-not-simplify-it-away)). On amd64 TVM links the patched toolchain's llvm-config, so the heal runs only under `-StockLlvm` and on the rocm `TVM_ROCM=1` spike. If the gate throws, check the heal's download/SHA pin for the current `LLVM_WINDOWS_VERSION` — do NOT fall back to the official /MT dev tarball or USE_LLVM=OFF.

### `TVM ROCm spike: C:\llvm-patched\bin\llvm-config.exe has no AMDGPU target`

**Symptom.** A `-Variant rocm` run, media-tvm RUN: `TVM ROCm spike: C:\llvm-patched\bin\llvm-config.exe has no AMDGPU target (targets-built: 'AArch64 X86') -- the rocm codegen cannot emit hsaco`, thrown before TVM configures. IREE, in the same RUN, never runs.

**Cause.** Earlier, TVM built its own AMDGPU-capable LLVM only when PATH had no llvm-config, and on amd64 the patched toolchain LLVM (`AArch64;X86`) is always on PATH.

**Fix.** Fixed in `Build-TvmFromSource.ps1` (`Get-TvmLlvmChoice`): on the spike a PATH llvm-config without AMDGPU counts as absent, and TVM builds a minimal LLVM with AMDGPU ([`windows-rocm.md` § IREE and TVM](windows-rocm.md#iree-and-tvm-on-the-rocm-lane)). If the message names `C:\llvm-patched`, the choice was bypassed; if it names `C:\temp\llvm-dev\install\bin\llvm-config.exe`, the minimal build ignored its target list. `-NoRocmSpikes` is the workaround.

### `TVM: no member named 'matchIntrinsicSignature' in namespace 'llvm::Intrinsic'`

**Symptom.** amd64 TVM compiler build: `codegen_llvm.cc(1119): error: no member named 'matchIntrinsicSignature' in namespace 'llvm::Intrinsic'` plus 7 more errors on `MatchIntrinsicTypes_*`, then `ninja: build stopped`. The arm64 lane is unaffected (runtime-only, no compiler).

**Cause.** TVM 0.26's `codegen_llvm.cc` uses `llvm::Intrinsic::matchIntrinsicSignature` / `MatchIntrinsicTypes_*` which were removed or renamed in LLVM 23.1.0. The forced `LLVM_WINDOWS_VERSION` bump from 22.1.8 to 23.1.0 (scoop reshaped the artifact, #135) broke the TVM compiler's LLVM API surface. The `llvm_module.cc` `LLJITBuilderState::ObjectLinkingLayerCreator` conversion also fails (API change).

**Fix.** Fixed (#134; rebuilt green): `TVM_COMMIT` in `versions.env` pins TVM to upstream `main` (`994e0216`), which carries the `TVM_LLVM_VERSION >= 230` guards, and `Build-TvmFromSource.ps1` prefers it over `TVM_REF`. TVM v0.27.0 ships those guards (#20189), and `TVM_COMMIT` now pins that tag's commit; it stays set, because a branch named `v0.27.0` shadows the tag ([`linux-cross-builds.md`](linux-cross-builds.md#tvm-is-pinned-by-commit-not-by-tag)). The arm64 lane needs no fix — it builds runtime-only and never compiles `codegen_llvm.cc`.

### `lld-link: error: undefined symbol` for template instantiations after a green compile

**Symptom.** Compile fully green, then `lld-link: error: undefined symbol` for template instantiations (`QkvToContext<...>`, `BiasSoftmaxImpl<double>`) at the DLL link — identical on every retry AND on a fresh cache mount

**Cause.** **the sccache nvcc path produced objects lacking arch/define-guarded instantiations during REAL compiles** — runs 10+11 with launcher failed identically, runs 5+12 bare-nvcc linked green. Poisoning is excluded on BOTH levels (run 11: fresh L0 mount; L2 turned out to hold only 9 probe entries — the chain's write-through never fed it). Minimal wrapped-vs-bare nm-diff repros (define-guard + arch-guard shapes; plain, ORT-ish and `--options-file` command lines, fresh disk-only cache) are all CLEAN — the loss needs real-ORT invocation complexity (untested: `-MD/-MF` depgen, `-forward-unknown-to-host-compiler`, quoted rsp defines, client concurrency). Same machinery also crashed the server on fused_moe (10054, upstream family #1098) and produced the `Severity::k0` phantom; arch-guard×preprocessing has upstream history (#2299)

**Fix.** Root-caused to sccache's dryrun quote-collapse (mozilla/sccache#2811, shipped in 0.18.0); the launcher is ON BY DEFAULT again (`ARG SCCACHE_CUDA_LAUNCHER="1"` in `Dockerfile.media-builder`'s onnx stage, `OPENCV_CUDA_LAUNCHER="1"` for OpenCV). The wiring site is unchanged — `Invoke-CmakeConfigure` adds `CMAKE_CUDA_COMPILER_LAUNCHER` only under `SCCACHE_CUDA_LAUNCHER=1`; opt out per run with `-BuildArg SCCACHE_CUDA_LAUNCHER=`. NEVER trust a new sccache with it without all THREE canaries: Test-CudaCache.ps1 + fused_moe compile + a full providers_cuda LINK (the miscompile is invisible until link). C/CXX launcher stays safe.

### meson cross: `Summary section 'Build environment' already have key 'host cpu'`, then `Subproject "subprojects/glib" required but not found`

**Symptom.** arm64 GStreamer merge (cross file + native file): `glib-2.86.3/meson.build:2777:0: Exception: Summary section 'Build environment' already have key 'host cpu'` right after glib's build-machine configure reached its summary, then `gstreamer| Subproject subprojects\glib-2.86.3 is buildable: NO (disabling)`, dozens of `Dependency 'libpcre2-8' is required but not found` re-tries, and finally `libnice-0.1.23/meson.build:214:4: Exception: Subproject "subprojects/glib" required but not found` → `gst-libs/gst/webrtc/nice/meson.build:16:14: ERROR: Subproject "subprojects/libnice" required but not found` (arm64 run 25). The host glib configured fine minutes earlier.

**Cause.** Three meson bugs around "build-only" subprojects (checked on 1.12.0 and `master`). Nothing in the monorepo asks for a build-machine glib; meson's gnome module does (`mkenums_simple` → `find_tool` → `dependency('glib-2.0', native: true, required: false)`), so under forcefallback glib's `meson.build` runs a second time for the build machine. (1) `Interpreter.summary` is keyed by NAME and shared across interpreters → the second run throws at its `summary({'host cpu': …})`. (2) `do_subproject`'s failure paths call `disabled_subproject(subp_name, exception=e)` without `for_machine` (default HOST) → the failed build-machine holder **overwrites the healthy host glib holder** — that is the poison: libnice's anonymous `dependency('', fallback: ['glib', 'libglib_dep'])` reaches glib by NAME and inherits the failure (the `gio-2.0` lookup survives through the override table), and every later `native: true` request re-runs the whole failing configure because the BUILD key never got the disabled entry. (3) `configure_file` writes to the unprefixed `self.subdir` while targets/include dirs of a build-only subproject live under `build.<subdir>` → the build machine's `glibconfig.h`/`config.h`/`fficonfig.h` overwrite the host's, and a build-machine compile cannot find them (run 27). Not a toolchain problem — the build-machine sanity checks link x64 via `/vctoolsdir`+`/winsdkdir` and its libffi assembles with the x64 `cl`/`ml64` named in the native file (backlog #128 runs 23–27 for the earlier costumes of this chain).

**Fix.** `Invoke-MesonBuildSubprojectPatch` (in `WindowsMeson.Common.psm1`, the merge-lane leaf above) patches the pip-installed `mesonbuild/interpreter/interpreter.py` before `meson setup`: `for_machine=for_machine` at both `disabled_subproject` failure sites, and the project prefix on `configure_file`'s output path and returned File. Bug (1) is deliberately left alone — a build-machine glib that configures is one that compiles (5772 targets) into more unprefixed paths, and nothing consumes it; with (2) fixed its failure is recorded under BUILD only, with (3) fixed it clobbers nothing, gnome's `find_tool` falls through to the host override as designed, and libnice/webrtc configure against the host glib. Idempotent by marker; THROWS when a site count is off so a newer meson cannot silently skip it and resurface as the libnice error two hours later. Fixture test `SourceBuild.MesonBuildSubprojectPatch.Tests.ps1`; upstream draft `out/upstream-issue-meson-summary-build-subproject.md` (all three). If you see this on a meson newer than 1.12.0, check whether upstream fixed it before re-anchoring the regexes.

### Windows base: scoop cannot install a pinned tool, 404 on the installer

**Symptom.** `Dockerfile.base` dies in the scoop layer, ~14 minutes in (i.e. after the Visual
Studio Build Tools layer), with `The remote server returned an error: (404) Not Found.` naming an
installer URL, then `Where-Object: Cannot bind argument to parameter 'AppName' because it is an
empty string` — scoop's own follow-on error, not the cause. Both halves of this hit
twenty minutes apart.

**Cause.** The pin names a version whose WINDOWS artifact does not exist. Two distinct ways in:

- **The upstream reshaped the artifact.** LLVM changed its Windows packaging at 23.1.0 from `.exe`
  to `.msi`, and the scoop `main/llvm` manifest followed within the hour. `scoop install app@<ver>`
  synthesises its URL from the CURRENT manifest's autoupdate template, so the still-valid 22.1.8
  pin began asking for `LLVM-22.1.8-win64.msi`, which was never published. Measured:
  `LLVM-22.1.8-win64.exe` 206 / `.msi` 404; `LLVM-23.1.0-win64.exe` 404 / `.msi` 206. **A pin can
  go uninstallable without the pinned version changing.**
- **The upstream versions per platform and the key is shared.** LunarG publishes the Vulkan SDK per
  platform and Windows lags: `https://vulkan.lunarg.com/sdk/latest.json` read
  `{"linux":"1.4.357.1","mac":"1.4.357.1","windows":"1.4.357.0"}`. `VULKAN_VERSION` feeds the linux
  base/sdk AND the windows scoop layer, and the bump tool resolved it from `latest/linux.txt`.

**Fix.** Check the artifact, not the version number:
```bash
curl -sS -o NUL -w '%{http_code}' -L --max-time 30 -r 0-0 <installer-url>   # 206 = there, 404 = not
curl -s https://raw.githubusercontent.com/ScoopInstaller/Main/master/bucket/<app>.json | grep -A2 autoupdate
```
`spec_vulkan` in `bump_versions.py` now reads `latest.json` and pins the OLDEST platform this repo
installs — a shared key can only carry a version that exists on every lane consuming it — and
prints the disagreement. `Build-Buildkit.ps1`'s Vulkan preseed probes the installer URL before any
solve and throws on 404 ONLY (403/5xx/timeouts stay fail-open, so a LunarG outage cannot block a
build the container could still complete). Note the preseed had ALREADY warned "host download
failed (exit 22)" and fallen through by design; a 404 is a wrong pin, not an outage.

### AArch64 cross compile aborts with `error: fixup value out of range`

**Symptom.** A cross TU aborts with `error: fixup value out of range`, or with
`error: value evaluated as <N> is out of range.` — no source location, no fixup kind, no
instruction. Appeared with clang-cl 23.1.0; 22.1.8 compiled the same tree. Observed in OpenCV's
CPU-dispatch TUs and in the bundled protobuf.

**Cause — ONE defect, reaching two passes that both pick an encoding from an ESTIMATE of block
offsets and are then contradicted by the assembler.** Under async EH (`/EHa`, which OpenCV passes)
`AsmPrinter` emits a NOP after an `EH_LABEL` whose next instruction can fault, but
`getInstSizeInBytes` reports `EH_LABEL` as a zero-size meta-instruction — so every MIR-level
block-size estimate is 4 bytes short per label. `AArch64CompressJumpTables` then picks a 1-byte
jump-table entry for a span that does not fit (1), and `BranchRelaxation` leaves a branch that
cannot reach its target (2).

**This entry has now been wrong twice, in opposite directions; both corrections are kept because
each wrong version was acted on.** First it said "one signature at two sites" with a shared
cause — refuted, and the investigation split. Later it said the two were *unrelated*,
that (2) was [llvm#202716](https://github.com/llvm/llvm-project/pull/202716) and that only a
toolchain move to LLVM `main` would retire `/Ob1` — **also wrong**. A census is recorded as settling it — 1,869 objects
green with BOTH workarounds off, on pinned 23.1.0 plus only the two `getInstSizeInBytes` patches,
a compiler containing no llvm#202716 — but it was run by hand and **left no log**, so it is a
claim, not evidence. It was acted on anyway: #135 closed with the patched toolchain
as the default and both workarounds removed (below). Full evidence in
[`windows-backlog-archive-2026-08-26.md`](windows-backlog-archive-2026-08-26.md) § #135.

1. **Jump-table entry width** → `value evaluated as <N> is out of range`.
   `AArch64CompressJumpTables` selects 1-byte entries whenever `span>>2` fits in 8 bits — a
   ceiling of 255×4 = 1020 bytes. Every `N` measured here sits JUST past it: 256 (= 1024 B, four
   bytes over), then 258, 259, 260, 262, 272, 281, 284. Offender class: the bundled libprotobuf
   (descriptor.cc, generated_message_reflection.cc, wire_format.cc), which is known-fragile on
   windows-arm64 — but **read that citation carefully**
   ([protobuf#24758](https://github.com/protocolbuffers/protobuf/issues/24758) is a LOOSER match
   than it looks: Ruby/upb, not `descriptor.cc`, and its symptom is
   `Failed to evaluate function length in SEH unwind info`, i.e.
   [llvm#47432](https://github.com/llvm/llvm-project/issues/47432) — the same bug this page already
   warns about under `-align-all-*`, and NOT the jump-table overflow). It was closed as an LLVM
   bug with nothing to fix in protobuf, which is the useful precedent: **the offender library is
   the trigger, not the defect.**
   **Root cause, FOUND — FIXED by the patched toolchain (llvm#219275 +
   #219276, `BUILD_PATCHED_LLVM=1`, now the default).** `EH_LABEL` under `/EHa`
   emits a 4-byte nop counted as zero by `getInstSizeInBytes`; the pass is sound
   *given correct instruction sizes*. The workarounds (`+force-32bit-jump-tables`
   and per-TU `/Ob1`) have been REMOVED from `Build-OpencvFromSource.ps1`. The
   stock scoop clang-cl still has the bug — use `-StockLlvm` only for patch
   debugging.
2. **Branch relaxation** → `fixup value out of range`. In `median_blur.dispatch.cpp`, `/O2`
   collapses the whole baseline median filter into ONE function — `cv::cpu_baseline::medianBlur`,
   8,465 instructions ≈ 33,860 bytes — and inside it

   ```asm
   tbnz  w9, #31, .LBB546_847
   ```

   has to reach a block ~32,916 bytes away (counted from the emitted listing, instructions × 4).
   `tbz`/`tbnz` carry a 14-bit displacement: ±32,768 bytes. **It misses by roughly 150 bytes** —
   a hair, not an order of magnitude. LLVM's `BranchRelaxation` pass exists to catch exactly this
   and rewrite the branch; it did not, because its layout estimate came out short.
   **Root cause: the same EH_LABEL undercount as (1)** — ~150 bytes is 37 labels at 4 bytes each.
   Retired by the same two patches on pinned 23.1.0; measured with `/Ob1` off, this TU
   compiles clean.
   *Superseded claim, kept because it was acted on:* this once read "root cause FOUND, fixed
   upstream by [`c6e184686cd7`](https://github.com/llvm/llvm-project/pull/202716), only a toolchain
   move to `main` retires `/Ob1`". The census compiler contains no such commit, so #202716 is not
   the cause here. What the earlier `branch-relax-tbz.mir` revert actually showed was that the
   commit is load-bearing for *upstream's own test* — never evidence about
   `median_blur.dispatch.cpp`.

**Fix — HISTORICAL (both removed; the patched toolchain above is the fix): two
settings, one per site, both cross-lane only.**

* **(1)** `-Xclang -target-feature -Xclang +force-32bit-jump-tables`, whole build. This
  **disables the compression pass** — `if (ST.force32BitJumpTables() && !MF->getFunction().hasMinSize()) return false;`
  (AArch64CompressJumpTables.cpp, 23.1.0) — so every table keeps 4-byte entries:
  `.word .LBB0_2-.Ltmp0` / `ldrsw`, ±2 GB, instead of `.hword (.LBB0_2-.LBB0_2)>>2` / `ldrh`.
  Cost on a reproducer: 4522 → 4650 bytes of object, ~2.8 %, all of it jump-table DATA; full
  `/O2` retained.
* **(2)** `/Ob1` on the two offending TUs — `median_blur.dispatch.cpp` and
  `multiview_calibration.cpp` — were appended to their `build.ninja` FLAGS lines by
  `Build-OpencvFromSource.ps1`. It does **not** lower the optimisation level: every kernel keeps
  `/O2`, vectorisation and unrolling. It stops the inliner from gluing file-static helpers into
  one oversized function; on `median_blur` the largest function drops 33,860 → 10,620 bytes, i.e.
  3.1× headroom under the ceiling instead of a 148-byte miss. `-mllvm -inline-threshold=100` and
  `=25` do NOT achieve this (measured, both still fail): those helpers have a single call site and
  are inlined regardless of threshold.

  **Get the list by census, not one rebuild at a time.** `NINJA_KEEP_GOING=1` (honoured by
  `Invoke-NinjaBuildWithRetry`) turns the stage into `ninja -k 0`, so one run compiles all 1,870
  objects and reports EVERY offender instead of stopping at the first. That is how the list above
  was closed at two. It matters again only if the patched toolchain is dropped: the ceiling is a
  property of what the inliner produces, so a new offender is one source change away. (No
  Dockerfile declares `NINJA_KEEP_GOING` as an ARG, so `-BuildArg NINJA_KEEP_GOING=1` is silently
  dropped.)

**`+force-32bit-jump-tables` and `-mllvm -aarch64-enable-compress-jump-tables=false` are the same
thing** — byte-identical `.asm` from clang-cl 23.1.0, verified locally. An earlier
version of this page claimed the feature "keeps the pass enabled with its `adr` check intact"
while the `-mllvm` flag removes it, and used that difference to explain (2). Both halves were
wrong. With the pass off, the `adr` that materialises a table base is self-relative (`.Ltmp0:`
sits on the `adr` itself, displacement 0) and cannot go out of range. The target feature is
preferred only because it is a supported spelling where `-mllvm` is a debug knob.

**Do NOT** reach for these — each one cost a run:

* **`-fno-jump-tables` for (2)**: no jump table is involved; it fails identically (measured).
* **`-align-all-*`** to nudge an estimate: the padding makes the function length unevaluable for
  the Windows SEH unwind writer and clang-cl dies with `Failed to evaluate function length in SEH
  unwind info` ([llvm#122707](https://github.com/llvm/llvm-project/issues/122707), a duplicate of
  [llvm#47432](https://github.com/llvm/llvm-project/issues/47432)).
* **`/Od` or `/O1`** to dodge a pass: they move the failure to the next TU (measured three times)
  and cost code quality on a lane whose point is a real build. A 148-byte miss flips on ANY
  perturbation, which is exactly why blunt flags keep appearing to "work".
* **`-max-jump-table-size`**: caps the entry COUNT while the ceiling is a BYTE SPAN. Accepted by
  the driver, no effect.

**Diagnose it in minutes, not in build-hours.** The message carries no location because it comes
from the MC layer, after codegen. `/FA` makes clang-cl assemble its own listing, which puts a
`file:line` and the offending instruction on the error:

```pwsh
clang-cl.exe --target=aarch64-pc-windows-msvc /O2 /c /FA /Fat.asm /Fot.obj t.cpp
```

**One trap on 23.1.0: that listing does not round-trip.** A catch funclet's block address prints
as `add x0, x0, .LBB0_903` with the `:lo12:` specifier MISSING, so LLVM's own assembler stops
there with `expected compatible register, symbol or integer in range [0, 4095]` — before reaching
the fixup you are chasing. Direct object emission is unaffected (it gets the specifier right), so
repair the listing and assemble that instead:

```pwsh
(Get-Content t.asm) -replace '^\s*add\s+(x\d+),\s*(x\d+),\s*(\.L\S+)\s*$', "`tadd`t`$1, `$2, :lo12:`$3" | Set-Content t2.s
clang.exe --target=aarch64-pc-windows-msvc -c t2.s -o t2.obj    # the error now has a line number
```

That printing bug reproduces in 15 lines — one `try`/`catch` with a body big enough to push the
continuation block past 4 KB — and deserves its own upstream report.

Work against a LOCAL toolchain, not the container: it turns 4-minute lane runs into 2-second
experiments.

```pwsh
curl -sSfL -o llvm.tar.xz https://github.com/llvm/llvm-project/releases/download/llvmorg-<ver>/clang+llvm-<ver>-x86_64-pc-windows-msvc.tar.xz
tar -xf llvm.tar.xz
```

Then read the listing: `.byte`/`.hword`/`.word` says which jump-table width was chosen, `adr` vs
`adrp` says how a base is reached, and the instruction count between a branch and its target
label — ×4 for bytes — says whether relaxation failed and by how much.

**Deciding whether a new stock compiler can replace the patched toolchain.** Do not answer that from a lane
run, and do not answer it from a synthetic reproducer — a 148-byte miss flips on any perturbation,
so a hand-written test case proves nothing about these TUs.
[`Invoke-LlvmAarch64Layout.ps1`](../windows/scripts/diagnostics/Invoke-LlvmAarch64Layout.ps1) is
the A/B: it freezes the five real offenders as preprocessed `.i` files (`-Capture`, once per
OpenCV bump) and then compiles them with the workaround OFF against any candidate `clang-cl`.
Because a frozen `.i` has no `#include`s left, the run phase needs no OpenCV tree, no VsDevCmd and
no container — only a compiler that can target `aarch64-pc-windows-msvc`.
Its plan builder separates token selection and workaround removal from each
compiler run; the run phase validates corpus hashes before it grades candidates.

It **gates every verdict on its own control arms**: the stock compiler must still reproduce the
abort with the workaround off, and must still compile clean with it on. If either fails the run
reports `INVALID` and exits 2, because a green candidate under a broken control is not evidence —
it is a stale corpus. A `FIXED` verdict is necessary and **not sufficient**: the frozen set is a
census taken at one commit, and the ceiling is a property of what the inliner produces, so
dropping the patched toolchain (`BUILD_PATCHED_LLVM=1`) still requires a full arm64 OpenCV build
over all ~1,870 objects. Its command-line surgery — in particular that
*both* spellings of the jump-table workaround are stripped, so the "off" arm is genuinely off — is
pinned by `windows/scripts/tests/Diagnostics.Llvm135Repro.Tests.ps1` against the real ninja
command line.

### A source build produces UNPATCHED sources and says `SKIP: ... (already applied)`

**Symptom.** `Invoke-SourcePatch` reports `SKIP: <patch> (already applied)` for every
patch on a fresh source tree, the build succeeds, and the artefact behaves as though
no patch was ever applied. No error anywhere.

**Cause.** `Invoke-SourcePatch` falls back to `patch.exe` when the source tree is not
a git repo, and it passed the patch file as a POSITIONAL argument until fixed.
To GNU `patch` a bare path is the file *to be patched*, not the patch — so it read an
empty patch from stdin, changed nothing and **exited 0**. The helper's reverse-check
reads exit 0 as "already applied" and skips. Measured against a file containing only
the word `placeholder`: both the forward and the reverse dry-run returned 0 and
printed nothing. With `-i` the same call returns 1 and prints `Hunk #1 FAILED`.

Only non-git trees were affected. OpenCV and opencv_contrib are git clones and take
the `git apply` path, where the positional form is correct — which is why this sat
undiscovered until the LLVM release tarball became the first non-git consumer.

**Fix.** Already applied: the three `patch.exe` scriptblocks in
`WindowsSourceBuild.Patches.psm1` now pass `-i $PatchFile`.

**The transferable lesson.** This was caught only because
`Build-LlvmFromSource.ps1` asserts on the PATCHED CONTENT afterwards
(`if ($text -notmatch 'eh-asynch') { throw ... }`), not on the patch step's exit
code. A source build whose patch silently vanishing would matter should check the
result, not the return value — otherwise you ship a compiler that reports the right
version, passes the provenance gate, and still has the bug you patched out.

### `atlbase.h` not found when building LLVM in the container

**Symptom.** `DIASupport.h(25): fatal error C1083: ... "atlbase.h"` partway through an
LLVM source build.

**Cause.** LLVM's PDB/DIA support needs ATL, which the container's VS Build Tools
installation does not include.

**Fix.** `-DLLVM_ENABLE_DIA_SDK=OFF` (already in `Build-LlvmFromSource.ps1`). DIA
only powers PDB symbolisation in the LLVM tools; the compiler itself needs none of it.

### A build script dies with `The term ... is not recognized`, in the container only

**Symptom.** A build script dies with `FATAL ERROR: The term 'Resolve-BuildMachineMsvcTool' is not
recognized as a name of a cmdlet, function, script file, or executable program.` — well into a
compile stage, on the build host only. The same script runs fine on a dev box.

**Cause.** The function exists and is exported by its owning module, but the script reaches that
module INDIRECTLY through `WindowsSourceBuild.Common`'s re-export list, and the name was never
added there. Module-internal use never needs an export entry; a direct script call does. On a dev
box the whole modules directory is on disk and earlier imports pollute the session, so nothing
fails. `Export-ModuleMember` also silently ignores names with no matching function, so the reverse
mistake is equally quiet. This class has cost two incidents (#113/verify12, and #134 two hours into
arm64 run 37).

**Fix.** Exporting is TWO edits: `Export-ModuleMember` in the owning module AND the re-export list
in `WindowsSourceBuild.Common.psm1`. `Modules.ScriptCallClosure.Tests.ps1` proves in a fresh pwsh —
importing only what the script itself imports — that every module function a build script CALLS
resolves; `Modules.ReExport.Tests.ps1` checks the other direction. Neither replaces the other, and
the check takes seconds where the build takes hours.

### `Test-Elevated` is not recognized during host lavapipe setup

**Symptom.** A Windows consumer finishes its container build and verified lavapipe
downloads, then its host Vulkan test fails with `The term 'Test-Elevated' is not recognized`.

**Cause.** `Install-LavapipeHost.ps1` imported `WindowsContainerImage.Common.psm1`,
whose own import of `WindowsScripts.Shared.psm1` was private to the module. The host
script could not call the shared elevation predicate.

**Fix.** The host entry imports `WindowsScripts.Shared.psm1` directly without `-Force`;
it keeps elevated-only ICD registration. `Lavapipe.HostVisibility.Tests.ps1` checks the
host import AST and probes the shared export in a cold PowerShell process; removing
the direct import makes its mutation check fail.

### A Windows portable bundle fails because `Bundle` is missing

**Symptom.** Packaging finishes its licence checks, then the build fails with
`The property 'Bundle' cannot be found on this object`.

**Cause.** A successful `New-PortableBundle` package checker wrote its proof line to
the success stream. PowerShell returned that string together with the bundle object.

**Fix.** Route the package-check callback through `Out-Host`, as the CMake runner
already does. Keep checker failures fatal. `CrossBundle.PackageCheck.Tests.ps1` rejects
output contamination and swallowed failures; separate licence suites check package bytes.

### A bundle mutation baseline fails before applying its edit

**Symptom.** Linux preflight reports an unmutated baseline failure from Windows
path assertions or a fake `cmake.cmd` install.

**Cause.** The callback mutation selected the whole Windows-specific bundle suite.

**Fix.** Use the cold, host-portable `CrossBundle.PackageCheck.Tests.ps1` with the
shared install fixture. Both output and rejection mutants must fail there on Linux
and Windows. Keep the native batch cases in full Windows discovery.

### A consumer's CMake says clang-cl "is not able to compile a simple test program"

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

### CodeQL `database create` hangs for hours at near-zero CPU

**Symptom.** A Windows `-CodeQL` run (`Invoke-BuildCodeQL`) sits in `database create` for hours
with seconds of CPU. The phase watchdog now kills it and names the phase
(`CodeQL database create did not finish within … min`). Inside the container, a `cargo metadata`
started by CodeQL's Rust extractor, or a traced build step, waits beside an `sccache.exe` that
has no arguments.

**Cause.** The image sets `SCCACHE_IDLE_TIMEOUT=0`, so sccache's server never exits. A client
started under the CodeQL tracer spawns the server, the server keeps the client's output pipe
open, and the caller waits for an end-of-file that never comes. Killing the server releases one
call, and the next call starts a new server and blocks again (OmniAccelerANT). A
cache hit would also hide the compile from the extractor.

**Fix.** `Invoke-BuildCodeQL` now turns sccache off for the traced build:
`Disable-SccacheForTrace` clears `RUSTC_WRAPPER`, `CC_WRAPPER`, `CXX_WRAPPER` and both CMake
launcher variables and sets `KATAGLYPHIS_NO_SCCACHE=1`, which `Initialize-BuildCacheEnvironment`
and `Get-SccacheStatsText` honour. A consumer that wires sccache itself must honour the marker
too, including a preset's `COMPILER_CACHE=sccache` (pass `-DCOMPILER_CACHE=`).

### A Windows chain stops in seconds at `[bk:publish-gate:bk-windows-…]`

**Symptom.** Right after its preflight, before the stage you expected, `Build-Buildkit.ps1` fails
in a stage labelled `publish-gate:<tag>` with `LEAK [Process] SCCACHE_WEBDAV_ENDPOINT=…` in the
log and `<tag> was not built by this run and failed the publish gate … Rebuild it`.

**Cause.** The run inherits a parent image it did not build (its `-Stages` leaves out the stage
that produces it), and that image predates the fix, so its config ENV still carries the
endpoint. Every stage built on it would inherit it, up to the published image.

**Fix.** Put the producing stage in `-Stages` (after that fix: `toolchain` and everything after
it) and start a fresh driver process; never resume a run that was started before the fix:
[`windows-build-resources.md` § An image this run did not build](windows-build-resources.md#an-image-this-run-did-not-build).

### A declaration that masks its command's exit status

`local x="$(cmd)"` returns **`local`'s** status, not `cmd`'s. Under `set -e` the
failure is invisible and `x` silently holds `""`.

Live example, fixed — `_gst_monorepo_install`
(`03-media/build/gstreamer/common/build-gstreamer-monorepo.sh`):

```sh
local gst_stage="$(mktemp -d "/tmp/gst-stage.XXXXXX")"
```

`/tmp` is a tmpfs on every `Dockerfile.media` RUN, so a full tmpfs makes `mktemp`
fail. With `gst_stage` empty the whole staging design inverts:

| line | intended | with an empty value |
| --- | --- | --- |
| `meson install --destdir "${gst_stage}"` | stage into a temp tree | `--destdir ''` → installs into the **live root**, running target post-install scripts there |
| `[ -d "${gst_stage}${GSTREAMER_PREFIX}" ]` | is anything staged? | `[ -d /opt/gstreamer ]` → always true |
| `[ -d "${gst_stage}/usr/local" ]` | as above | `[ -d /usr/local ]` → always true |
| `rm -rf "${gst_stage}"` | drop the staging tree | `rm -rf ''` → no-op |

The sting: the only line reaching the build log is the same
`WARNING: GStreamer cross-install had errors` a healthy cross run prints, so the
broken run is **indistinguishable in the log**.

**The gate.** `verify_masked_assignments.py` (preflight slug `masked-decls`)
fails on any NEW `local`/`export`/`declare`/`readonly` declaration containing a
command substitution; the pre-existing sites (54 when frozen) are
listed in `masked-assignments.allow`, keyed by file+variable so a site does not re-flag
when something above it moves. Fixing one means deleting its line.

Two reasons shellcheck alone was not enough: SC2155 does **not** fire on
`local x="${y:-$(cmd)}"` (verified), and `lint-shell.sh` gates at `-S error`,
where a warning can never fail the build.

**The fix shape:**

```sh
local x
x="$(cmd)" || return 1
```

### RV1-FREETYPE: riscv64 OpenCV freetype/harfbuzz

RV1-FREETYPE — FIXED; the coming rebuild is the
final validator. History (investigation, still true):
riscv64 had no TARGET harfbuzz dev surface at configure time —
pass-2 (FROM gstreamer, libfreetype-dev pre-satisfied) got only
the RUNTIME libharfbuzz0b — so ocv_check_modules(HARFBUZZ
harfbuzz) resolved a HOST harfbuzz (find_library fall-through
under CMAKE_FIND_ROOT_PATH_MODE_LIBRARY=BOTH) → "file in wrong
format" at link. The ports dev package stays banned
(libharfbuzz-dev:riscv64 → Depends: libglib2.0-dev = RV1-GST-PC
poison), so install-deps.sh now stages a PIC STATIC target
harfbuzz (HB_HAVE_FREETYPE=ON, hb-ft glue included) at
/usr/<triplet> with a cmake-generated absolute-prefix
harfbuzz.pc whose freetype dep is promoted to Requires: pkg-config
then emits `-lharfbuzz -lfreetype`, so HARFBUZZ_LIBRARIES becomes
[libharfbuzz.a, target libfreetype.so] and the module link
(<objects> FREETYPE_LIBRARIES HARFBUZZ_LIBRARIES) still resolves
the archive's FT_* refs under -Wl,--no-undefined — a DSO BEFORE
the archive alone does NOT (proven by a local link experiment
objects+ft.so+hb.a fails; +ft.so after the archive
links clean). Determinism, both passes:
* our pkgconfig dir is prepended to PKG_CONFIG_PATH, which
outranks PKG_CONFIG_LIBDIR — pass-2 puts /opt/gstreamer
first in PKG_CONFIG_PATH and its meson-subproject harfbuzz
may export a competing harfbuzz.pc; ours must win;
* the pkgcfg_lib_* cache vars FindPkgConfig/ocv_check_modules
resolve libraries through are pre-seeded with absolute
TARGET paths, so no find_library ever runs, let alone falls
through to a host lib (OCV-FF1's determinism discipline,
pinned by file path instead of -L ordering).
Static harfbuzz keeps the runtime surface: the only new NEEDED
is libfreetype.so.6, which validate-media-runtime's
so-package-map already resolves to libfreetype6 (and the
gstreamer stack pulls it in on riscv64 today anyway). If
install-deps could NOT stage the static harfbuzz, keep the
module hard-OFF rather than let detection wander back to host
libs — absence then still surfaces as the wheel smoke's
riscv64-only opencv-freetype warning, and after a green rebuild
that warning's "expected on riscv64" status is STALE (parity
follow-up for the orchestrator).

### GenAI extensions clone fails while the root source is available

The 82c0d0b5 NVIDIA run passed ONNX, FFmpeg, OpenCV and
Hailo, then CMake failed to clone `microsoft/onnxruntime-extensions` with
terminal prompts disabled. Host GitHub reads returned 404 too. Recovering
the GenAI root alone does not recover this nested FetchContent dependency.
The builder now fetches the exact extensions commit from upstream deps.txt,
tries the original repository first and uses the same commit in CodeLinaro
only after clone failure. Its explicit FetchContent source keeps the normal
extensions build. Wrong or ambiguous pins and failed recursive fetches fail.
See [the source contract](windows-sources-and-smoke.md#genai-source-recovery-without-a-version-change).

### A half-fetched dependency that every retry inherits

`ONNX Runtime CPU build failed after 3 attempts` on media-riscv64,
with the same CMake error each time:

```
add_subdirectory: The source directory
  .../_deps/dawn-src/third_party/spirv-headers/src
does not contain a CMakeLists.txt file.
```

Dawn's dependency fetch was interrupted, leaving the directory present but
EMPTY. `_deps` is in the image layer, not a cache mount, so a fresh run recovers
— but the three retries inside one RUN all inherited the ruin, so the retry
bought nothing. amd64 and arm64 passed the identical build; only the riscv64 run
hit the transient failure.

`30-build-native.sh` now drops any `*-src/third_party/*/src` that carries no
`CMakeLists.txt` before each attempt. A retry that inherits the state that broke
the previous attempt is not a retry.

### `GitLab is currently unable to handle this request due to load` clones Eigen

The Windows media-litert and media-core hailo branches failed with
`Failed to clone repository` after `Had to git clone more than once: 3 times`.
Eigen lives only on GitLab, and GitLab shed load for minutes. CMake's
`ExternalProject` retries three times within a second.

`Build-LitertFromSource.ps1` now clones the commit tflite's `eigen.cmake` pins
through `Invoke-GitClone -MaxAttempts 8` (about three minutes of backoff) and
passes `FETCHCONTENT_SOURCE_DIR_EIGEN` to both configure passes. HailoRT's
externals take the same budget. A longer outage still fails the build; resume
the chain from the media stage.

### RVV changed what the optimizer can prove

media-riscv64 failed, after the RVA23 switch, in vvdec:

```
thirdparty/simde/x86/ssse3.h:370: error: 'r_.simde__m128i_private::i8'
may be used uninitialized [-Werror=maybe-uninitialized]   → vvdec_x86_simd
```

SIMDe emulates x86 intrinsics on non-x86, so a riscv64 cross build really does
compile that header. `-Wmaybe-uninitialized` is optimization-dependent, and
enabling vector plus Zba/Zbb changes what the optimizer can prove — a diagnostic
that did not fire before the ISA change now does, in upstream third-party code.

`install-vvdec.sh` waives it exactly where the same file already waives
`-Wno-error=unused-but-set-variable`. The waiver is scoped to vvdec, not global:
this is a false-positive class in one dependency, not a reason to stop treating
warnings as errors elsewhere.

Expect more of this shape as the vector baseline lands. Waive per component,
never tree-wide, and record why here.

### `webrtcbin`'s action signals never reply; `ffi_prep_cif` returns `FFI_BAD_TYPEDEF`

`create-offer`, `get-stats` and `create-data-channel` on `webrtcbin` do nothing,
not even the `closed` error a `webrtcbin` in NULL state must answer with. Signals
without arguments still work. GLib's generic marshaller runs every signal with
arguments through libffi, and `ffi-7.dll` exported its `ffi_type_*` descriptors
as zeros: `ffi_type_sint32 size=0 align=0 type=0`, so `ffi_prep_cif` failed and
`g_cclosure_marshal_generic` returned without calling the handler. The build log
shows the cause as 60 `lld-link: warning: duplicate symbol: ffi_type_*` lines at
`Linking target subprojects/libffi/src/ffi-7.dll`, a warning only because of
`/FORCE:MULTIPLE`. Mechanism and fix:
[`windows-build-matrix.md` § libffi's type exports](windows-build-matrix.md#libffis-type-exports).
`Assert-LibffiTypeExport` now fails the build on it.

### `dtlsconnection ... unexpected eof while reading` at the first DTLS step

Signalling and ICE complete, then both peers fail with `ssl error:
...:error:0A000126:SSL routines::unexpected eof while reading:ssl\record\rec_layer_d1.c:254`
from `gst_dtls_enc_change_state`, and the consumer reports `Connection state
failed`. OpenSSL 4.0 takes the empty read GStreamer 1.29.2's DTLS BIO returns as
end of file:
[`windows-build-matrix.md` § DTLS with OpenSSL 4](windows-build-matrix.md#dtls-with-openssl-4).
If it comes back after a `GSTREAMER_VERSION` bump, check that the build log still
says the patch applied or that upstream carries it.

### `static_assert failed: 'unexpected size'` from `std::find` under clang-cl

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

### Native crash fixture: NMake does not support platform x64

`CrashDump.Native.Tests.ps1` uses `-A x64` for its real MSVC fixture. If CMake
selects NMake on a host without Visual Studio, configuration fails before the
fixture is compiled. Check the installed compiler and selected CMake generator;
run the full suite in the [required host environment](mistral-vibe-glm-setup.md#prerequisites).
Retain the failed local result until the real fixture passes there or in CI.

### A Windows test exits `0xC0000005` with no gtest line and no dump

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

### A regex patch inserts the same header after every include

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

### clang-format rewrite reports an unset clangFormatSource

When clang-format is absent from PATH and both common LLVM installation paths,
older formatting helpers could report an uninitialized `clangFormatSource`
variable under strict mode. Shared executable lookup now reports that
clang-format is missing. Install the formatter or expose its executable on PATH;
mandatory checks still fail, while advisory checks retain their skip diagnostic.

### `$cdb` is unset during a manual LSM handle scan

`Find-LsmEventHolder.ps1 -LsmPid ... -Handle ...` could fail under StrictMode
when optional debugger detail read `$cdb`, initialized only by automatic discovery.
Initialize that optional state before the branch. Manual mode now scans the supplied
process/handle pair without requiring cdb; automatic discovery retains its debugger
steps. The regression exercises the actual branches without attaching to a process.

### A smoke check fails and names no finding

`[FAIL] ORT TensorRT EP finds every TensorRT DLL it loads in TENSORRT_ROOT\current\bin : missing from the shipped TensorRT runtime: `,
with nothing after the colon, on a complete TensorRT runtime. An `if`/`else` that yields no output assigns
PowerShell's empty result; bound to `Assert-Test -Finding`, that becomes `$null`, and `@($null).Count` is 1.
`Assert-Test` treats a `$null` finding list as empty, and a finding list built from `if`/`else` is wrapped in
`@()` around the whole statement. `Smoke.FindingVerdict.Tests.ps1` and `lib.smoke-finding-empty-if-result` hold it.

### `the GIL was re-enabled, first by iree._runtime_libs._runtime` on an ARM64 device

The ARM64 bundle's free-threaded step loads every `cp3XYt` twin with the GIL off. IREE's cross twin
configured nanobind without free-threading. CMake 4.4.5's FindPython queries no interpreter on the cross
lane and sets `Python_SOABI` empty, which also hides a `-DPython_SOABI` cache value, so nanobind's
`NB_ABI` had no trailing `t`. The twin now passes `SKBUILD_SOABI`, which nanobind reads first, and fails
its configure without a `nanobind-static-*-ft` library
([windows-builds.md](consumer-image-contract.md#the-free-threaded-wheels) has the measurements).

### `Failed building wheel for iree-base-runtime`: `gcc: fatal error: no input files` on a Linux cross twin

The arm64 or riscv64 app wheelhouse links `_runtime.cpython-315t-<triple>.so` with no inputs, after the CMake
install copied `_runtime.cpython-315-<triple>.so`. It is the same CMake 4.4.5 cause as the ARM64 entry above: nanobind
kept the GIL pass's cached `NB_SUFFIX`. `_iree_free_threaded_rebuild` drops it, passes `SKBUILD_SOABI` and fails its
rebuild when `build.ninja` builds no `nanobind-static-*-ft` library.

### `qemu: uncaught target signal 6 (Aborted)` in rustup on the arm64 package stage

The package stage reinstalls Rust natively for arm64 and riscv64 under qemu-user. rustup 1.29 aborts during a
download, in `rustup-init` or in `rustup component add rustfmt`, and three retries can all abort. Its default TLS
backend does it: in the arm64 wrapper, the rustls backend aborted 3 of 6 component installs and the curl backend
none of 18. `ensure_native_rust_toolchain` runs the installer with `RUSTUP_USE_CURL=1`. rustup warns that the curl
backend is deprecated; it still works in 1.29.3.

### `no unique successful free-threaded WebGPU factory proof (riscv64)` on a proved factory

The riscv64 runtime smoke passes the native and GIL WebGPU factories, then fails the free-threaded one. Under
qemu-riscv64, ORT writes `Unknown CPU vendor` to stderr before the proof. The probe captured stderr with stdout, so
the warning headed the `FTS WEBGPU` row, and the check wants the row to start with `WEBGPU-FACTORY OK:`. The probe
now reads the proof from stdout alone and shows stderr only when the proof fails.

### `content digest sha256:…: not found` when the runtime lane pushes a wrapper

The wrapper built and passed its smoke, and the push fails in 2 s right after `nerdctl image convert --zstd --oci`.
nerdctl 2.4's in-place convert, with the source tag as the target, loses the source manifest when no other image
holds its content. The wrapper is built from an OCI layout, so nothing does, and the tag is left on a missing blob.
`_runtime_zstd_convert` converts to `<tag>-zstd`, tags that back and removes it. Rebuild the wrapper; the broken
local tag cannot be pushed.

### `torch owns no compiled module, so its wheel is no binary build` on the riscv64 torch twin

The media stage's store check then says the twin is missing, and the twin pass logs `torch wheel lacks torch/_C*.so`.
scikit-build-core sets `Python_FIND_ABI=ANY;ANY;ANY;ON` for a `3.Xt` interpreter. CMake 4.4.5's cross FindPython
fails with any set `FIND_ABI`. torch then reports `missing components: Development.Module NumPy` and turns
`BUILD_PYTHON` off, so the wheel has no `_C`. The twin unsets both `FIND_ABI` values and fails without
`BUILD_PYTHON:BOOL=ON` in the CMake cache.

### riscv64 OpenCV: `jpeglib.h: fatal error: jconfig.h: No such file or directory` in `3rdparty/libtiff`

OpenCV reports `Could NOT find TIFF` and builds its bundled libtiff, which reads the host's `jpeglib.h`. The
cause is the best-effort riscv64 deps install: after a libtiff security update, apt 3's solver printed
`libtiff-dev:riscv64 : Depends: libtiff6:riscv64 (= …) but it is not going to be installed`. Named together
with `libtiff6`, which also moves the amd64 copy in step, it resolves, and so does `--solver internal`.
`opencv/install-deps.sh` names `libtiff6` for riscv64.

### `onnxinference` exits `0xC0000005` on an ARM64 device

`Program "gst-launch-1.0.exe" ended with non-zero exit code: -1073741819`, 0.1 s into the bundle
gate's onnxinference step, while the DirectML MatMul step runs the same chain ORT from Python. A
native exit used to throw before the gate kept the output. `Assert-GstOnnxInferenceRun` now
keeps it and, on a failure, reruns the frames without `onnxinference`, the full pipeline with
`ORC_CODE=backup` and with `GST_DEBUG=onnx*:6`, so the next device run names the failing
element. The cause is open until that run.
### QNN configure loses a completed CUDA build to a transient protoc download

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

### The wrapper requires an in-tree GPU provider after the plugin move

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

### A plugin module with both exports fails its export check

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

### A ROCm Python bundle stops on `capi/libmigraphx-ep.so: libonnxruntime.so.1`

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

### TVM imports but pip reports apache-tvm-ffi 0.1.dev1 below its requirement

A tagless vendored checkout can make setuptools-scm label the pinned release as
a development version. On Windows, use the shared FFI source-version selector
and the distribution-specific SCM override for both the GIL install and twin
build. Do not substitute a PyPI binary or merely suppress the warning. Require
the installed/archive metadata gate as well as the existing imports.
[Details and proof limits](windows-build-resources.md#tvm-ffi-wheel-versions-in-tagless-checkouts).

### GCC warns in a SYSTEM header anyway: `-Wstringop-overflow` at the LTO link

**Symptom.** A third-party library added as SYSTEM still shows warnings from its headers, but only in an LTO
build: BeschleunigerBallett's profiling job logged 8 `spdlog/fmt/bundled/format.h:1209: -Wstringop-overflow=`
after spdlog became a SYSTEM subdirectory, while its GCC test job logged none.

**Cause.** SYSTEM silences the front end's diagnostics. `-Wstringop-overflow` and its kin come from GCC's middle
end, which at an LTO link runs again over the inlined code with no memory of which header it came from.

**Fix.** Build that library with `INTERPROCEDURAL_OPTIMIZATION OFF` (BeschleunigerBallett does for spdlog), or
count those warnings as the library's in a warning ratchet; do not drop SYSTEM.

### VP8 loopback decodes nothing: `rtpvp8depay2` starts without a keyframe

**Symptom.** The smoke gate fails `WebRTC loopback: webrtcsink -> webrtcsrc decodes 60 VP8 frames`, or the `:winamd64` consumer gets no frames in 90 s. `vp8dec` shows no output. A lost packet can log `Waiting for start of picture` from `rtpvp8depay2`, and the stream stays dark after it. With `decodebin3`, `Test-Vp8DepayLoss.ps1` gives `frames=0` at 2 % and 10 % packet loss.

**Cause.** Not yet proven. The depayloader passes inter frames before any keyframe, which the patch fixes at stream start. The loss stall is still open. Ruled out: the `request-keyframe` default. A chain built with it (`cpu-chain-console-20261212-011721.txt`) fails the same smoke test. The lab numbers that favoured it (`Test-Vp8DepayLoss.ps1`) did not carry into the chain. Open suspects: the sender (`webrtcsink` with `keyframe-mode=disabled`, `keyframe-max-dist=2000`, CBR at a 150 ms buffer) and the `DISCONT` flag after each reset. Proof: a probe, not yet run.

**Fix.** The gst-plugins-rs patch `windows/scripts/patches/gst-plugins-rs/001-vp8depay-keyframe-first.patch`, applied by `Build-GstreamerFromSource.ps1` (Phase 8b) before cargo, makes the stream-start change. Before the stream's first keyframe, the depayloader drops inter frames and requests one upstream; a `seen_keyframe` flag keeps `reset()` from re-arming that wait. `request-keyframe` keeps its upstream default. [`Test-GstRsPatchUnit.ps1`](windows-script-reference.md#test-gstrspatchunitps1) is red on the reverted depayloader and green with the patch. The WebRTC wiring test and mutation `gst.webrtc-vp8-stream-start-wait` guard the wait. This fix does not clear the smoke failure; [the swallowed EOS](#the-vp8-smoke-consumer-never-ends-rtpbasedepay2-swallows-the-downstream-eos) does.

**Not covered.** The loss path and the sender's answer to a keyframe request: the unit probe checks only the stream-start wait, and the pipeline is covered by the smoke gate and `Test-Vp8DepayLoss.ps1`, not by the unit probe ([upstream-windows-patches.md](upstream-windows-patches.md)).

### The VP8 smoke consumer never ends: `rtpbasedepay2` swallows the downstream EOS

**Symptom.** The smoke gate's `WebRTC loopback: webrtcsink -> webrtcsrc decodes 60 VP8 frames` times out, although the frames were decoded. With `multiqueue:5`, `multiqueue0:queue_0` logs `starting EOS drop` at frame 60. After that it logs a `Dropping EOS buffer` and `committed EOS drop` pair for every frame until the timeout. No pad logs an EOS event. The same run passes with the C `rtpvp8depay` (`GST_PLUGIN_FEATURE_RANK=rtpvp8depay2:0`), and H.264 passes.

**Cause.** The consumer ends on a flow return, not an event: `identity eos-after=60` returns `GST_FLOW_EOS`. decodebin3's multiqueue passes that return upstream and waits for an EOS event. Only `rtpjitterbuffer` sends that event, and only when its own push returns EOS. `RtpBaseDepay2::finish_pending_buffers` in gst-plugins-rs logs a failed push and returns `Ok`. So the jitterbuffer keeps pushing frames, and the multiqueue drops them. The C base depayloader returns the push result, and so does the Rust payloader base. Upstream `main` still swallows it.

**Fix.** `windows/scripts/patches/gst-plugins-rs/002-basedepay-return-push-error.patch` returns the push error from `finish_pending_buffers`. Every Rust `*depay2` element now passes EOS, FLUSHING and NOT_LINKED upstream, as the C depayloaders do. The patch applies alone and after 001.

**Tests.** `test_vp8_depay_returns_downstream_eos`, in the patch, pushes a keyframe into an EOS sink pad and expects `Err(Eos)`. [`Test-GstRsPatchUnit.ps1`](windows-script-reference.md#test-gstrspatchunitps1) reverts each fix in turn, and only that fix's tests fail. A wiring It in `SourceBuild.GstreamerWebRtc.Tests.ps1` and two mutation entries guard the build call and the patch text.

**Not covered.** Ctrl+C with `gst-launch-1.0 -e` still ends no `webrtcsrc` consumer, because `webrtcsrc` answers every non-navigation event with true and forwards none. A producer whose source ends tears the session down instead of sending EOS. So the smoke gate keeps ending its consumer with `identity eos-after`.

### `Signalling error: Error: send failed because receiver is gone` after the loopback's EOS

**Symptom.** A WebRTC loopback consumer decodes its frames and reaches EOS. While the pipeline goes to NULL, it logs `ERROR: from element /GstPipeline:pipeline0/GstWebRTCSrc:webrtcsrc0: GStreamer encountered a general stream error.` with `Signalling error: Error: send failed because receiver is gone`, and `gst-launch-1.0` exits 1. It happened in 1 run of 30 on an idle host and 5 of 25 under load.

**Cause.** gst-plugins-rs' signaller sends each message from a spawned task. webrtcsrc's `unprepare()` calls `end_session()` and then `stop()` at once. `stop()` closes the message channel. If the runtime's one worker has not run the end-session task yet, that task finds the channel closed and emits the signaller's `error` signal. webrtcsrc turns it into an element error, and the end-session message is lost.

**Fix.** `windows/scripts/patches/gst-plugins-rs/003-signaller-queue-before-stop.patch` puts every message into the queue with `try_send` before the call returns. `stop()` drains that queue, so the end-session message goes out and nothing fails. A failed `try_send` still emits the error from the runtime, as before. The smoke gate's loopback passes only a consumer that exits 0, so a relapse fails the gate.

**Tests.** `test_end_session_right_before_stop`, in the patch, holds the runtime's one worker, then calls `end_session()` and `stop()`. It expects no error and exactly the end-session message in the queue. With the old signaller it fails on `["Error: send failed because receiver is gone"]`. [`Test-GstRsPatchUnit.ps1`](windows-script-reference.md#test-gstrspatchunitps1) proves both sides. `SourceBuild.GstreamerWebRtc.Tests.ps1` checks the wiring, the patch text and that the gate fails an exit 1.

**Not covered.** The websocket send loop and a live signalling server: the test injects the channel. The smoke gate's two loopbacks cover the live path.
