<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Windows failures: stalled steps and unreadable files

Part of [Failure modes](failure-modes.md): the stalled steps and unreadable files.

## Every RUN step reports `DONE 2841.2s` — the same number, whatever it runs

**Status: not seen since the last run.** The three complete chains (bk-20261010-121545, bk-20261011-184301, bk-20261011-233025) run a trivial RUN in 4.9 to 9.0 s, the healthy band of the playbook below, with the 5 min knob still deployed. Their one fixed cost is a different shape: ~120 s between a RUN's last line and its DONE, only in RUNs that started an sccache server (`windows-refactor-backlog.md` #179).

**Symptom.** BK lane, since the regression began: every RUN step on a `servercore` base finishes GREEN but takes **2841.2 s**, byte-identical across independent solves and independent of what the step does — `RUN echo probe > C:probe.txt` costs exactly as much as a real build step. Everything else in the solve is normal (COPY 5.1 s, export 1.7 s, unpack 5.2 s). Host is idle throughout: 4 % CPU, disk queue 0, no I/O.

**Cause.** **The container's shutdown/exit notification is lost, so the shim waits out its whole teardown timeout.** 2841.2 = ~141 s container boot + **2700 s = the 45 min `tearDownTimeout`** this repo patches in (`local-45min-deployed.patch`). The RUN itself *succeeds*: on a stuck container `docker logs` prints the command's own output and `docker top` shows no `cmd.exe`. The process ran and exited. Reproduced straight through **dockerd** (no shim, no buildkit), so it sits below both lanes in hcs/vmcompute. The Windows-Containers#547 family the entry above is about, but escalated from "filesystem-heavy containers only" to *every* container. `nanoserver:ltsc2025` starts and exits in ~2 s. Only the servercore service stack is affected. Same shape of step took **7.7 s / 9.2 s** earlier, so it is a ~350× regression, and a reboot does not clear it. **It needs ltsc2025 AND process isolation together**, measured on the same host and day with the same Dockerfile: `servercore:ltsc2025` 441.3 s · **`servercore:ltsc2022` 1.8 s** · ltsc2025 under `--isolation=hyperv` 3.5 s · `nanoserver:ltsc2025` ~2 s. An older user-mode image on the identical 26200 kernel is fine, so "process isolation is broken here" is not the shape of it. That fits the silo-only artefacts — the `WcSandboxState\Hives\*_Delta` flush failures logged as Kernel-General 6, and the orphaned `bindflt` instances `ISSUE.md` already counted. And it is diagnosis only, not an escape: `buildkitd` v0.32 has no Hyper-V isolation option, and Hyper-V isolation is capped at 2 CPUs on this host.

**The 141 s half is named.** Inside the container, SCM logs `7022 The LSM service hung on starting` exactly 140.07 s after `RpcSs` comes up, and every other service starts within the same second afterwards. `LSM` (Local Session Manager) then sits in `START_PENDING` **forever**. A scan of all 121 services in a live container finds it as the *only* one not in RUNNING or STOPPED. And it reports `NOT_STOPPABLE, IGNORES_SHUTDOWN`. Under `--isolation=hyperv` the same image has LSM `RUNNING`. **But disabling LSM does not help:** an image committed with `LSM Start=4` (verify with `sc qc LSM`, not just `reg query` — a quoted key path passed through PowerShell to `reg.exe` silently creates a key named `LSM"`) published its output and then still sat in teardown for **>13 min** before that run was cut short by an unrelated force-remove. So the bound is ">13 min", not a completed 2841 s, but it is already 100× the 7.7 s baseline. LSM is a co-symptom, and it is not worth chasing economically: **2700 of the 2841 s are the timeout, so the teardown is the only lever that matters**. Removing the whole 141 s boot stall would save 5 %.

**Fix.** The root cause was never found, and the defect has not come back (Status above). If it does, do not spend the day re-falsifying what is already falsified: Defender RTP (reproduces with RTP off), the Defender platform (unchanged on disk), CNI/HNS (ADD succeeds, IP+gateway match the host nat adapter; `--network none` stalls identically), disk space (515 GB free), disk health (`disk` event 51 fires only on *successful* teardowns), the RDNA4 dGPU (cleanly disabled, Code 22), the shim patch (SHA256 matches), the buildkitd GC policy (active — buildkitd reads `C:\ProgramData\buildkitd\buildkitd.toml` by default, so a missing `--config` in the service ImagePath is a non-issue), and any new KB or driver (nothing was installed that day). Post-mitigation falsifications: a Defender engine/SIU change (engine constant `1.1.26070.7` across good and bad periods; SIU updates landed just as frequently during the good window, the fast 03:53 build ran right after one), and **in-container Windows Update** (a layer with `wuauserv`+`UsoSvc` `Start=4` — reg output confirmed applied — still burns the full teardown cap on the next RUN); disabling `LSM` was falsified above. **The 141 s boot hang is NAMED (wait-stack captured).** LSM's service-start thread in the silo's `svchost -k DcomLaunch -p` sits in:

```
ntdll!NtWaitForSingleObject                                  <- never signalled
KERNELBASE!WaitForSingleObjectEx
lsm!CEventDispatcher::CEventListEntry::WaitForSessionEvent
lsm!CEventDispatcher::WaitForSessionState
lsm!CService::Start
lsm!ServiceMain
```

Two dumps 30 s apart carry the **byte-identical** stack and the thread reports **0.000 s user time**. A fully static wait, not slow progress. So LSM never completes `CService::Start` because a *session-state event* inside the silo is never signalled; SCM then times it out (event 7022) and the rest of the boot proceeds. Reproduce with `windows/scripts/diagnostics/Get-LsmWaitstack.ps1` (elevated; it grabs the next container start and dumps twice). Two notes from doing it: the script must find the silo through the process TREE (a new `wininit.exe` → its `services.exe` → their `svchost`s) because `Win32_Process.ExecutablePath`/`CommandLine` are empty for silo processes even elevated. And the dumps land SYSTEM-owned, so `icacls <dir>\*.dmp /grant <user>:R` before analysing them unelevated. `cdb.exe` ships inside the WinDbg store package (`…\Microsoft.WinDbg_*\amd64\cdb.exe`). **The waited object is identified, its signaller is not**: `Find-LsmEventHolder.ps1` reads R10 as described below and finds an auto-reset Event, `HandleCount 2`, whose only handle any process holds is LSM's own ([draft § The waited object](upstream/windows-containers-lsm-session-event-hang.md#the-waited-object)). And one wrong way to try is recorded here because it looked convincing: reading the FIRST `KERNELBASE!WaitForSingleObjectEx` in the process names the **SCM dispatcher's own idle wait** (`sechost!ScDispatcherLoop`), which every service process has, not LSM's. Everything derived from that handle (`HandleCount 2`, "exactly one holder") described the wrong object and was retracted. The R10 re-read of the right object later measured the same two numbers. `kb`'s argument columns are home-space reconstructions and untrustworthy for a blocked wait. Read **R10** of the thread whose stack actually shows `lsm!CService::Start` (the x64 syscall stub does `mov r10,rcx`, so R10 still holds argument 1). Silo handles also resolve as `Name <none>` from outside, so the `lsm!CEventDispatcher` frames stay the reliable pointer. This is the concrete, reportable core for microsoft/Windows-Containers#547, which so far only describes the symptom. Ready-to-file draft: [`upstream/windows-containers-lsm-session-event-hang.md`](upstream/windows-containers-lsm-session-event-hang.md).

**Recurrence playbook. Decode the timing before debugging anything.** The signature is *identical* RUN durations regardless of what the step does. A RUN that started an sccache server adds the host's TIME_WAIT on top: ~30 s with `TcpTimedWaitDelay` 30 s, ~120 s at the Windows default. That tail is #179 (`windows-host-setup.md` § C6), not the shim. Healthy is **~10 s**. The ~180 s, ~450 s and ~2841 s tails belonged to the patched shim retired on 2026-12-18, when Windows build 26300.10253's stock shim exported OpenCV cleanly ([`windows-build-lanes.md`](windows-build-lanes.md#defect-solved)); if one comes back on a stock shim, the OS regressed. Confirm a suspected hang cheaply with `docker logs`/`docker top` on the stuck container. Output present + no process = lost notification, not a hung command. And never conclude "wedge" from a killed probe: give any timing probe ≥15 min. Diagnose the rest with admin: `Get-ComputeProcess`, `fltmc instances -f bindflt`, `ctr -n buildkit tasks ls`, the Hyper-V-Compute logs. **Do not judge a step by its console silence and kill `buildctl`**. That manufactures the `0xb7` debris two rows up. A 240 s timeout is what made this look like a hard wedge for a day.

## Every new `RUN` sits silent while C: gains hundreds of GB

**Symptom.** BK lane: a `RUN` header prints and nothing follows, for every step and every solve, even a trivial probe. No `containerd-shim-runhcs-v1` process exists, and `ctr -n buildkit containers ls` lists the waiting containers while `tasks ls` is empty. containerd does thousands of small file operations per second at little CPU. Free space on C: climbs by GB per minute, and one `rm-<n>` directory under `C:\ProgramData\containerd\root\io.containerd.snapshotter.v1.windows\snapshots` has a current LastWriteTime.

**Cause.** **containerd is deleting snapshots, and a new container waits for it.** A new container needs a fresh snapshot, and while the sweep ran none was created (the `rm-<n>` directory is the one in flight). Measured: containerd deleted about 440 GB, most likely the rocm runs' cache after buildkit's `[history]` retention (48 h, 10 entries) let go of it. New RUNs stalled from about 20:37 to 21:31, and `buildctl du` ended at 24 GB. Nothing failed: the waiting RUNs started on their own the second the sweep ended.

**Fix.** **Wait**, and do not kill `buildctl` (the 0xb7 row above). Watch C:'s free space: while it grows, the sweep is running, and the RUN starts when it stops. Afterwards the next chain solve is colder, because the sweep took the unpinned cache of earlier runs with it (tagged `bk-*` images are kept).

## A stage fails instantly with `exit code: 1` and zero container output

**Symptom.** BK lane: a stage fails instantly with `exit code: 1` and **ZERO container output** — no script banner, no stderr, deterministic across retries

**Cause.** **Two solves racing on the same freshly-invalidated ancestor stage.** Measured: a second `Build-Buildkit.ps1` was started while the main chain ran, right after a change to the `common` stage invalidated it for BOTH. Each solve tried to build the same new snapshot chain; one died before its process ever started, hence no output. NOT a script bug — a probe running the identical mounts, module import and `Initialize-SourceBuildScript` against the same base passed cleanly.

**Fix.** Do not run a second solve that shares an ancestor stage you just invalidated. `-ConcurrentAux` is safe because its two branches sit on an ALREADY-BUILT common ancestor. Wait for the running chain, then start the second build. If you must parallelise, first build the shared ancestor once on its own.

## A Python module imports nowhere though its distribution is installed

**Symptom.** In the `:winamd64` and `:winarm64` images, `C:\temp\cpython\PCbuild\amd64\python.exe -c "import Cython"` fails with `ModuleNotFoundError: No module named 'Cython.Shadow'`, while `pip list` shows Cython 3.3.0. `Cython\` holds `shadow.py`, `utils.py` and `stringiotree.py` where `cython-3.3.0.dist-info\record` names `Shadow.py`, `Utils.py` and `StringIOTree.py`. A `pip install --force-reinstall cython` in a container then leaves a lowercase `cython\` directory, and the import still fails.

**Cause.** **A Windows container layer that replaces a file a lower layer holds stores the name lowercased** ([invariant](windows-build-invariants.md#a-layer-that-replaces-a-lower-layers-file-stores-its-name-lowercased)), and the media fan-in replaced thousands. It COPYed media-core's whole site-packages and then media-tvm's. Both branches install the same Cython, numpy, pip, setuptools, wheel and packaging into the toolchain's CPython, so the second COPY lowercased every file of those six distributions, 451 RECORD entries, and the first COPY the toolchain's `README.txt`. Distributions only one branch carries (av, onnxruntime, tvm, iree) kept their names, and so did meson, which `built` installs later. Measured on the local stage images: `bk-windows-media-core` and `bk-windows-media-tvm` each import `Cython.Shadow`, and `bk-windows-media` is the first image that cannot. NTFS opens either spelling, so pip, `importlib.metadata` and every DLL load still work. CPython's import compares the directory listing exactly, and Cython is the one distribution of the six with CamelCase module files. The force-reinstall hits the same trap: pip moves the old `Cython\` away and creates it again in the same layer.

**Fix.** The fan-in now merges both trees in one `RUN` from bind mounts, never by `COPY` (`Merge-SitePackageTree` in `WindowsSitePackages.Common.psm1`). robocopy overwrites in place, so names survive. The merge stops when the branches carry one distribution at two versions, or when any RECORD entry is spelled otherwise on disk afterwards. Both branches install `cython==PY_CYTHON_VERSION`. The smoke gate's section 2 imports `Cython.Shadow` and runs the same RECORD check over the base interpreter. In an image built before the fix, `pip uninstall -y cython` in one `RUN` and `pip install cython==3.3.0` in the next restores it: a delete and a create in different layers keep the name. A venv never had the fault, since its files are new.

## A bind mount of a branch image lists its files but opens none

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
