<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Windows failures: the layer store (hcsshim)

Part of [Failure modes](failure-modes.md): the layer-store errors.

## `hcsshim::ActivateLayer 0x20` on an AMD Radeon host

**Symptom.** Windows-container layer commit/finalize dies `hcsshim::ActivateLayer 0x20` on an **AMD Radeon host** (buildkit `failed to import/reimport snapshot`, on ANY layer writing into an existing parent dir; docker-classic legacy dies `mkdir \\?\Volume{<GUID>}\C:.` invalid dir name) — BOTH lanes, process AND Hyper-V isolation

**Cause.** An enabled AMD RDNA4 GPU (RX 9xxx, AI PRO R9700) on an AMD driver older than Adrenalin 26.11.2 locks freshly written container layers (docker/for-win#14977, closed as fixed in 26.11.2). Failed finalizes also WEDGE hcs state until a REBOOT (survives service bounces + vmcompute restart). On Adrenalin 26.20 with the GPU enabled, process-isolated `docker run` and BuildKit RUN steps pass.

**Fix.** Update the AMD driver to Adrenalin 26.11.2 or newer and keep the GPU enabled. `Build-Buildkit.ps1` refuses to start while an enabled RDNA4 GPU runs an older driver (`Assert-Rdna4DriverFloor`). The gate reads Adrenalin's release from `CNVersion` under `HKLM:\SOFTWARE\AMD\CN`, not the display device's 32.0.x driver package version, which is a different numbering. A missing `CNVersion`, as a driver without Adrenalin may leave, also refuses: prove the host with `Test-BuildCopy.ps1 -Heavy`, then pass `-SkipRdna4Gate`, which skips only this gate. The gate does not cover a GPU name outside its RDNA4 pattern, nor a later driver that brings the defect back. **After ANY red finalize, reboot before testing anything else**: a wedged host falsifies every later experiment. The A/B history: [`windows-build-lanes.md`](windows-build-lanes.md#rdna4-dgpu-layer-lock-ab-history-and-diagnostics).

## `ExportLayer 0x3`, spawn flakes, `ExportLayer 0x70` — disk exhaustion in costume

**Symptom.** ANY weird hcsshim failure on the BK lane: `ExportLayer 0x3` (path not found) at finalize, spawn flakes (`'cmd.exe' is not recognized`), `ExportLayer 0x70` (disk full)

**Cause.** **Disk exhaustion in costume** — the bk image generations stack 30–40 GB per rebuild cycle; only 0x70 names the disease (all three on one day)

**Fix.** Check free disk FIRST. `buildctl prune --all` + `docker image prune -f` (non-admin); bk-* image generations need admin. Full playbook: docs/windows-build-lanes.md § Store GC.

## `ExportLayer 0x3` at finalize of a heavy media layer, disk is fine

**Symptom.** BK lane, disk is FINE: `failed to reimport snapshot: hcsshim::ExportLayer ... (0x3)` at finalize of a heavy media layer (GenAI/OpenCV class) — deterministic, every fresh snapshot, both finalize paths, survives host reboot

**Cause.** **ROOT CAUSE FOUND & FIXED: the runhcs shim's hardcoded `tearDownTimeout = 30s`** (`cmd/containerd-shim-runhcs-v1/task_hcs.go`) terminates the heavy-churn silo teardown mid-hive-flush (real duration: **117 s measured** for OpenCV), permanently poisoning the scratch vhdx. Calm exits (ONNX ninja, cpython, LiteRT, torch) finish teardown under 30 s and never tripped it.

**Fix.** Solved at the root by a patched runhcs shim, already deployed. **The part to remember is the maintenance:** every Stevedore/containerd update overwrites it, so `Publish-ShimPatch.ps1 -ReportOnly` belongs in your post-update routine — `Assert-ShimPatch` gates the BK lane on it by SHA256 — and one OpenCV canary should follow any update. `0x3` is deliberately excluded from the driver's transient-retry pattern: it must fail loudly. Root cause, constants and the rollback path: [`windows-build-lanes.md`](windows-build-lanes.md#defect-solved).

## `hcsshim::ActivateLayer failed (0x20)` during build

**Symptom.** `hcsshim::ActivateLayer failed (0x20)` during build

**Cause.** Windows Defender scanning new layer files + containerd snapshot contention

**Fix.** Rule out the two other `0x20` entries first: an enabled RDNA4 GPU on an AMD driver older than 26.11.2 ([on an AMD Radeon host](#hcsshimactivatelayer-0x20-on-an-amd-radeon-host)) and `--isolation process` on a `docker build` ([on commit](#activatelayer-0x20-file-used-by-another-process-on-commit)). Then exclude the container stores from Windows Defender: `windows\scripts\host\Sync-DefenderExclusions.ps1` (elevated) applies the full set, `C:\ProgramData\containerd` and `C:\ProgramData\nerdctl` among them.

## A freshly committed layer cannot be bound for seconds

**Symptom.** The first onnx attempt fails while computing its cache key: `ActivateLayer` on `snapshots\<n>` answers `0x20`, file in use. The retry passes, but the stage log keeps the `ERROR:` line.

**Cause.** `<n>` is the layer `trt-sdk`'s `RUN` committed seconds earlier. The onnx `RUN` binds it (`--mount=type=bind,from=trt-sdk`) while it is still locked. Each new toolchain digest re-runs that `RUN`. A warm solve 4 s before did not help: the cached layer was still locked. The retry 15 s later works. The Defender exclusions were complete.

**Fix.** `trt-sdk` has no `RUN`: it is the TensorRT SDK image on the nvidia lane and the toolchain on the others. The toolchain's last stage creates the empty `C:\tensorrt` and `C:\tensorrt-bundle`, so the bind reads an exported layer. `BuildKit.SolveOrderParity` refuses a layer in `trt-sdk` and checks both directories.

**Open on the nvidia lane.** There `trt-sdk` is the exported `bk-windows-tensorrt-sdk-nvidia` image, and its top layer still answered `0x20` once, about 11 minutes after its unpack. No step in between touches it. The lock therefore is not only a fresh commit; the cause is unproven, and the retry still passes.

**Open on the rocm lane.** `rocm-1` binds `torch-rocm-wheels` (`--mount=type=bind,from=torch-rocm-wheels`). Its layer answered `0x20` seconds after the torchvision `RUN` committed it, and the driver's retry built the stage. The strict verdict still fails such a run, so it is graded again with `-NoCacheStage smoke-gate`.

## `ActivateLayer 0x20 "file used by another process"` on commit

**Symptom.** `hcsshim::ActivateLayer failed ... 0x20 "file used by another process"` on commit

**Cause.** `--isolation process` was used for a `docker build` — it cannot commit layers on this host

**Fix.** Never pass `--isolation process` to a `docker build`. Build through `windows/Build-Buildkit.ps1`: buildctl commits process-isolated layers, so every RUN gets all host CPUs (the `docker run --cpu-count N` + `docker commit` path went with `build.ps1`). Not Defender/Search/SysMain (all ruled out).

## `ImportLayer ... (0xb7) "already exists"` — deterministic, burns the retry budget

**Symptom.** BK lane: `failed to commit … during finalize: failed to reimport snapshot: hcsshim::ImportLayer failed in Win32: cannot create a file when that file already exists` (**0xb7**), DETERMINISTIC — identical snapshot IDs on every attempt, burns the driver's whole retry budget

**Cause.** **A half-committed snapshot is in the way.** Prime cause, measured: **killing `buildctl` mid-finalize leaves exactly this debris** (a chain was aborted deliberately at 23 GB free to escape the disk danger band, and the next run died three times on the same IDs). `prune` does NOT clear it — it is not a reclaimable BK cache record (495 MB returned, nothing relevant); the transient-retry engine cannot help either, because the failure is deterministic, not a flake.

**Fix.** **`-NoCache` on the affected stage only** — e.g. `.\windows\Build-Buildkit.ps1 -Gpu -Stages sdk -NoCache`. Re-running the RUN yields a NEW layer digest (its output is not bit-identical), hence fresh chain IDs downstream, and the poisoned snapshot is simply no longer in the path. **Verified:** the stage that had failed 3× exported cleanly, `Done in 00:17:10`. Prefer this over a `CACHE-BUST` comment edited into the RUN's script (the old technique): same effect, costs one stage re-run, leaves NO trace in the source. Only reach for a source-level cache-bust when the debris sits in a layer you cannot isolate with `-Stages`. Corollary: **prefer letting a doomed solve fail cleanly over killing it** — a clean finalize failure leaves no debris, a kill does.

## `ImportLayer ... (0xb7)` on the SAME chain-IDs across retries

**Symptom.** BK lane: `hcsshim::ImportLayer failed ... (0xb7) "already exists"` on the SAME chain-IDs across retries

**Cause.** Persistent snapshotter debris from an earlier low-disk finalize failure — NOT transient, `buildctl prune` cannot reach it (0B reclaimable). The step the log names need not hold it: the error sat beside a COPY, and changing that file left the IDs unchanged, because the debris was in a cached layer below.

**Fix.** If the IDs survive a content change, run `-Stages base -NoCache` (80 min, and it cleared this). Non-admin sidestep: cache-bust the layer above (any content change to the COPY'd/mounted file → new chain-IDs; live examples in the headers of `Install-ScoopTools.ps1` and `Install-Vcpkg.ps1`, the latter this exact 0xb7 case). Admin fix: prune/GC under the active gcpolicy.

## `failed to reimport snapshot` / `failed to write compressed diff` — the hcs-temp flake family

**Symptom.** BK lane: `failed to reimport snapshot` / `failed to write compressed diff` at finalize/export

**Cause.** hcs-temp flake family: realtime scanner racing `C:\WINDOWS\SystemTemp\hcs*` scratch, and/or low disk (<~25 GB free makes hcsshim "weird" before disk-full)

**Fix.** Auto-retried by the BK driver's transient pattern. Root remedies (applied): Defender exclusions for buildkitd/containerd + their ProgramData dirs; keep ≥40 GB free; gcpolicy active. ALWAYS check free disk first — disk-full mimics the same message.

## Finalize dies `unknown stream ID 9` on a Windows Update `.msu`

**Symptom.** BK lane: a RUN finishes, then finalize dies `failed to reimport snapshot: Files/Windows/SoftwareDistribution/Download/<id>/Windows11.0-KB…-x64.msu: unknown stream ID 9`, byte-identical on every retry (same snapshot IDs — the RUN result is cached, only the finalize re-runs)

**Cause.** **Windows Update ran INSIDE the build container** (servercore ships `wuauserv` + `UsoSvc`, trigger-started, and the container has network) and dropped an `.msu` into the update spool during the RUN; BuildKit's Windows layer writer cannot carry that file's alternate stream. Measured on the amd64 `media-core-onnx` stage (150 s RUN, KB5120233)

**Fix.** **Prevention, not cleanup:** `Disable-ContainerWindowsUpdate` (`WindowsSourceBuild.Common.psm1`) stops + disables both services and sets `NoAutoUpdate=1` as the first step of every build script (`Initialize-SourceBuildEnvironment`) and reports the spool count — an entry inherited from the parent image (1 item at RUN start on every media stage) is harmless, only a file written during the RUN lands in the diff. Nothing under `C:\Windows` is deleted by any script (protected-root rule). A layer that already carries a download is fixed by re-running its RUN with the guard in place (any module edit re-keys it); retrying the same cached RUN cannot help.

## `exporting layers` prints nothing for 20+ minutes

If a failed import names `Files/temp/qnn-sdk-extract/.../lib-safe/aarch64-android`
and reports disk-full, inspect the source-chain SDK scrub before repeating it.
The extraction is separate from the container profile's `%TEMP%`; unused
platform files must be removed in the creating RUN after runtime staging.
See [the QNN scratch policy](windows-build-resources.md#extracted-qnn-sdk-scratch).
Do not delete `hcs*` directories or snapshot-store files by hand.

**Symptom.** BK lane: `exporting layers` (or the following `unpacking to …`) prints NOTHING for 20+ minutes after a heavy amd64 layer (the LiteRT-LM Bazel output is the measured case) — or the merge fan-in `COPY --from=media-core C:\runtime C:\runtime` sits silent for 10–15 minutes on a step that took 5 s the run before — and every daemon — buildkitd, containerd, vmcompute, wcifs — sits at 0.00 s CPU, no shim/container process is left, and `buildctl debug workers` still answers in <1 s

**Cause.** **Not a hang — a slow, mostly kernel-side layer export/unpack.** Measured: `exporting layers 1216.3s done` after 20 idle-looking minutes, then `unpacking … 1277.0s done`, and the stage went `OK` at 58:08 (17 min of actual build); arm64 run 12: the fan-in COPY finished `DONE 847.4s` after 14 idle-looking minutes (run 11: 5.1 s), no eventlog entry, nothing written under the buildkitd root

**Fix.** **Wait.** Killing `buildctl` here is exactly the "mid-finalize" kill that manufactures the 0xb7 debris two rows up and costs a `-NoCache` re-run. Bound the wait (a watcher on the log's mtime) instead of judging by CPU: the export shows no user-mode activity by design.
