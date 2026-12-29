<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Windows failures

Part of [Failure modes](failure-modes.md): the Windows notes on Stevedore, networking and buildkitd. The other Windows notes have [their own pages](failure-modes.md#common-failure-modes--symptom-lookup).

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

**Fix.** Re-derive the `.conf` with `Set-ContainerdConfig.ps1` (admin) and restart buildkitd; keep both files. The procedure: [`windows-host-setup.md` § A5](windows-host-setup.md#a5-cni-nat-conf-required--run-steps-have-no-network-without-it).

### `The remote name could not be resolved` — CNI nat subnet drift

**Symptom.** BK RUN steps: `The remote name could not be resolved` (and even direct-IP queries time out)

**Cause.** **CNI nat subnet drift**: dockerd restarts recreate the `nat` HNS network on a new subnet; the static CNI conf then hands out IPs whose gateway doesn't exist

**Fix.** Update `ipam.subnet`/`GW` in the authored `C:\Program Files\containerd\cni\conf\0-containerd-nat.conflist` to match the live `vEthernet (nat)` adapter (`ipconfig`), re-derive the `.conf` with `windows\scripts\host\Set-ContainerdConfig.ps1`, then `Restart-Service buildkitd -Force` (admin). `Build-Buildkit.ps1`'s preflight guard (`Get-CniNatSubnetDrift`) detects this and prints the fix.

### nerdctl DNS failure in build

**Symptom.** nerdctl DNS failure in build

**Cause.** BuildKit container can't resolve hostnames on Windows without a CNI nat CONFIG (`--dns` and `--network host` unsupported)

**Fix.** Fixed: install `0-containerd-nat.conf` into `C:\Program Files\containerd\cni\conf\` (nat.exe was already in ...\cni\bin) — buildkitd RUN steps then have full NAT+DNS. Today both forms are installed (the `.conflist` authored, the `.conf` derived by `Set-ContainerdConfig.ps1`). There is no docker.exe fallback: the classic driver has gone, and the Dockerfiles need BuildKit.

---

### An image pull hangs before the first byte

`nerdctl pull` stands still, with no error and no progress, while `curl` reaches the registry. `~/.docker/config.json` in WSL
names a `credsStore`, often `wincred.exe`, and `nerdctl` waits for that Windows program. Public images need no login, so
give the pull an empty configuration:

```bash
mkdir -p ~/.cache/empty-docker-config && echo '{}' > ~/.cache/empty-docker-config/config.json
DOCKER_CONFIG=~/.cache/empty-docker-config nerdctl pull ghcr.io/kataglyphis/kataglyphis_beschleuniger:latest
```

Leave the real file as it is: Docker on Windows may need it.

---

## Windows: buildkitd and the store

### A BK compile step freezes silently after `[output clipped, log limit 2MiB reached]`

**Symptom.** BK compile step freezes silently minutes in (0 % CPU, zombie ninja, no log growth) right after `[output clipped, log limit 2MiB reached]`

**Cause.** **Not the clip.** BuildKit drops a step's log bytes past 2 MiB and never blocks the writer (`util/progress/logs/logs.go`); a RUN that printed about 10 MiB through `buildctl` on the Windows host finished with no hang. The clip only hides everything the step prints after it, so a stall that comes later looks as if it began at the clip. No other cause was found for the first freeze; a later ONNX stall at 0 % CPU was sccache's nvcc launcher ([#2808](https://github.com/mozilla/sccache/issues/2808), fixed in 0.18.0). ONNX's warning flood reaches the clip in ~3 min

**Fix.** Lift the clip so the log shows where the step really stopped: set service env `BUILDKIT_STEP_LOG_MAX_SIZE=-1` + `BUILDKIT_STEP_LOG_MAX_SPEED=-1` on buildkitd (registry MultiString `Environment`), `Restart-Service buildkitd -Force`. See docs/windows-build-lanes.md § Getting it going, step 4. `Build-Buildkit.ps1` refuses to start without it (`Assert-BuildkitdStepLogEnv`; `-SkipStepLogGate` for one launch), and `Install-NewHost.ps1` sets it.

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

**Fix.** Run `Invoke-StevedoreMaintenance.ps1 -Apply -RecurringOnly` again for the recurring policy. An installed one-shot refuses that mode; use [its separately approved Apply](windows-delegated-one-shot.md#preview-and-apply) instead. An installation with the leak release restarts buildkitd once and goes on ([leaked BuildKit holds](windows-stevedore-and-docker.md#leaked-buildkit-holds)). An older installation needs the one elevated reinstall first.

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

**Cause.** Stevedore older than 3.3.1 defaults to the `hcsshim-v1` runtime, whose shim it does not ship

**Fix.** Install the current Stevedore (see docs/windows-stevedore-and-docker.md § Fix 2)

### `failed to create TTRPC connection`

**Symptom.** Stevedore docker build: `failed to create TTRPC connection`

**Cause.** Shim binary mismatch (runhcs copied as hcsshim)

**Fix.** Remove the bad shim copy: `del "C:\Program Files\Stevedore\bin\containerd-shim-hcsshim-v1.exe"`, then install Stevedore 3.3.1 or later (Fix 2).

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
