<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Stevedore and docker on Windows — setup fixes and service recovery

Post-install fixes for a Stevedore host, plus the registry-auth, networking and
service-recovery problems that are properties of *docker on Windows* rather
than of this repo's chain.

For an ordered bring-up of a brand-new host start at
[`windows-host-setup.md`](windows-host-setup.md) — this page is the reference it
points into.

## Stevedore disk inventory

Without elevation, read the storage through the delegated preview in
[the next section](#delegated-maintenance-and-new-hosts); it needs no UAC prompt. From an
elevated PowerShell 7 session, the read-only inventory shows the same store directly:

```pwsh
.\windows\scripts\host\Get-StevedoreInventory.ps1
```

It reports filesystem free space, BuildKit disk usage, and the images and
containers in the BuildKit containerd namespace. One JSON row per container shows its id,
image, status and labels. A 25-character id belongs to a BuildKit build step, not to a
`nerdctl run`; the delegated worker refuses ids it cannot classify. `nerdctl` needs elevation on
the reference host. Use `-StevedoreNamespace`, `-BuildkitAddress`,
`-ContainerdAddress`, `-NerdctlPath` and `-BuildctlPath` for a different host;
the defaults point to the Stevedore installation and named pipes. A failed probe
returns a nonzero exit code, so a partial inventory is not a complete report.
Shared layers can remain pinned by image tags, while pruning build cache can
make later builds slower. Cleanup targets use GiB; the canonical script rounds up
to decimal MB for BuildKit. Its exit code alone does not prove enough space is free. Review the [store GC guidance](windows-build-lanes.md)
and the [sanctioned cleanup tool](windows-script-reference.md#clear-diskspaceps1) before
removing anything.

## Delegated maintenance and new hosts

The owner approves the delegation once per host, from an Administrator shell. After that the
selected ordinary user can read the container build storage and reclaim it without a UAC prompt.
An agent working as that user may run the recurring policy on its own; the installation is the
approval. An exceptional one-shot plan names exact reviewed identities. It needs separate Apply
approval from an elevated Owner shell. Two fixed SYSTEM tasks under `\ANTfrastructureMaintenanceV2\`
do the recurring work. A plan registers the conditional third task `ReclaimBuildStorageOneShot`.
The reader can start only the two recurring tasks; its third-task ACE is read-only. Only an
elevated Owner shell can start the third. Fixed actions and tag selectors cannot change. This
grants no general administrator token and no way to hand SYSTEM a command.

### What the tasks read

`InspectBuildStorage` only reads. Its receipt holds:

- free and total bytes of the store's drive;
- BuildKit usage per record type, with the private idle bytes a prune can free;
- every image and container in the `buildkit` containerd namespace, with full identities;
- the installed one-shot identities, if any, beside the images they still match;
- `one_shot_approval_sha256`, the canonical identity hash fixed into the conditional task action;
- `run_id` and `one_shot_preview_approval_sha256`, which bind this exact preview and its later Apply;
- the renamed store husks under `ProgramData`, each with its verdict and reason;
- the ladder preview: projected selections after earlier rows, or why a step would be skipped.
  `ladder_estimate` marks this estimate; every Apply step replans from fresh storage;
- `Issues`: what it could not classify. A report lists it; a reclaim run stops on it.

The inventory reads nerdctl's raw JSON `Name` and manifest `ID`. It then inspects each distinct
manifest on its own to bind the configuration ID. Display-table names lose digest-qualified
aliases, and a configuration ID is not a manifest selector. Every query must succeed: a nonzero
exit or any text on stderr refuses the whole snapshot.

### The reclaim ladder

A reclaim worker works through four steps. Each step plans from the newest snapshot.
`ReclaimBuildStorage` refuses every installed plan. With a plan, only the conditional
`ReclaimBuildStorageOneShot` task may run the first step and then the same remaining ladder.

1. One-shot, only when the installation carries a reviewed plan. Each entry is an exact
   `Tag + Manifest + Config` tuple. Tag comparison ignores only a leading `docker.io/`; removal keeps
   the raw inventory tag. An absent tag is skipped. Changed IDs, duplicate normalized matches and
   kept-container references refuse the run. Only stopped disposable referrers join the plan, and
   the canonical worker removes them before the images. An applied one-shot refreshes the husk list.
   A later, separately approved run skips identities that are already gone.
2. Leftovers, whenever present. These are stopped BuildKit build-step containers, stopped
   containers labelled disposable, and eligible store husks. Nothing needs them.
3. Cache, whenever idle cache is left. It prunes every unused private regular record. The call is
   `Clear-DiskSpace.ps1 -StevedoreOnly -RegularCache -AllUnusedCache`. A prune with
   `--free-storage` stops early; one left 445 GB of idle cache. With no idle cache left the step
   is skipped, so an exhausted prune never repeats. Running after the one-shot lets it reclaim
   records that the removed images release.
4. Media branches, only below 150 GiB free. A completed media-branch image goes only
   when its merged media image exists and no kept container uses it. Rebuilding one takes hours,
   so this recurring step comes last.

The target is 150 GiB because a cold `Dockerfile.base` solve drains about 115 GB before its
export. `Get-DelegatedFreeTargetGB` holds the number, and the driver's `base` floor is 130 GB.

Every step runs the same way. A preview goes first, then an idle check and a fresh snapshot that
must still match the plan. Then the step applies, and an after-snapshot follows. Immediately before
each removal, the canonical selector rechecks Config by inspection and Manifest by a fresh image
listing. Every kept image, container, cache mount and husk must be unchanged, and every selected
husk gone. Any difference
fails the run. The receipt lists each step as applied or skipped, with the reason. Each step is
recorded as `started` before it runs. If it throws, `result.json` keeps that start and every
receipt before it. Exit zero means the ladder finished. `target_met` says whether 150 GiB is free.
A preview reports it too. Check the next build's own floor yourself.

### Leaked BuildKit holds

A layer mount can fail inside a solve with `hcsshim::ActivateLayer … being used by another
process`. Its ref and the ref's parents then stay `inUse` after every build has finished. Every
snapshot refuses with `BuildKit is active or unknown.`, and no prune frees those records. Only
a buildkitd restart drops them.

A reclaim run checks for this first. Records are held, every history is finished, no client runs
and every other record is well formed: then it restarts buildkitd once. It waits until
`buildctl debug workers` answers and records `buildkit_restarted` in `result.json`. A preview
never restarts anything.

The seven media-branch stage names are `windows-media-core-onnx`, `windows-media-core-ffmpeg`,
`windows-media-core-opencv`, `windows-media-core-hailo`, `windows-media-core`,
`windows-media-litert` and `windows-media-tvm`. They count under `local/kataglyphis:bk-`. An
optional `-nvidia` or `-rocm` lane suffix may follow, then an optional `-arm64`. A branch matches
the merged image with the same suffixes. A merged image is a retention condition, not proof that
the product works.

### Build-step containers

BuildKit's containerd executor creates one container per `RUN` step. It has a 25-character
lowercase id, no image and no labels. A build that ends abnormally can leave one behind, stopped.
The tasks remove such a stopped container as a leftover. Any other unlabelled container stays
protected. An id outside containerd's grammar refuses the run, so no id can read as an option.

nerdctl can report an empty `State.Status` when no task exists. The tasks accept that only with
typed false `Running`, `Paused` and `Restarting`, a zero `Pid` and `ExitCode`, and empty `Error`,
`StartedAt` and `FinishedAt`. Selection then derives `created`; the raw fields stay in the receipt.

### Store husks

A store reset renames the old store to `<name>.bak-<yyyyMMdd-HHmmss>`, for `containerd`,
`buildkitd` or `docker`. The old layers keep their space until the husk is deleted. A husk goes
only when all of these hold:

- the stamp in its name is at least 7 days old, so a reset can still be undone;
- SYSTEM or Administrators owns it, because an ordinary user can create a look-alike in `ProgramData`;
- it is a real directory, not a link or a file;
- its contents are readable, and a Docker husk holds no named volumes.

A husk whose contents cannot be listed is kept. The verdict is taken again right before the
delete. The delete walks the tree node by node. It unlinks each junction and symbolic link and
never enters one, because image layers hold junctions to host paths. Only the husk's root is
opened by path. Every other directory is opened relative to its held parent. A mount point set on
a directory after its listing makes that open fail. It never leads out of the husk. Only
`Clear-DiskSpace.ps1 -StoreHusksOnly` deletes husks, for the tasks and for an administrator alike.
A failed husk delete ends the run red.

### What stays protected

- Current Final, Torch, merged Media, SDK, TensorRT SDK, toolchain and base tags, and parent handoffs
  stay out of the recurring selector. ROCm Llama/MigraphX and every unrelated tag stay out too.
- Volumes, bind-mounted host data and compiler-cache mounts.
- Any container that is running, unlabelled outside the build-step shape, or unknown.

Only an installed one-shot plan may name an otherwise protected tag, and only by its exact reviewed
identity. It never widens the recurring media-branch expression.

The tasks never force a removal, run `--all`, restart a service or containerd, stop a container or
cancel a build. An in-use or unknown cache record refuses the run. The tasks have no timer. An
agent requests them before a build that needs space, never beside one. Idle checks are
observations, not a global lock: coordinate other sessions.

### One-time setup on each host

Finish [Windows host bring-up](windows-host-setup.md) first: Stevedore, BuildKit GC, CNI and the
endpoints. Use PowerShell 7 in this checkout. The installer copies a hashed payload and its own
PowerShell runtime to `C:\Program Files\ANTfrastructure Maintenance v2`. It never schedules a file
in the writable checkout, and it downloads nothing.

Inspect the plan in an ordinary shell:

```pwsh
pwsh -NoProfile -File .\windows\scripts\host\Install-StevedoreMaintenance.ps1 -Replace
```

Then run once from Administrator PowerShell 7:

```pwsh
pwsh -NoProfile -File .\windows\scripts\host\Install-StevedoreMaintenance.ps1 -Apply -Replace
```

For an exceptional one-shot, add the same reviewed plan to preview and Apply. Replace the uppercase
placeholder with the exact `bundle_sha256` returned by the preview:

```pwsh
pwsh -NoProfile -File .\windows\scripts\host\Install-StevedoreMaintenance.ps1 -Replace -OneShotPlanPath .\logs\one-shot-images.json
pwsh -NoProfile -File .\windows\scripts\host\Install-StevedoreMaintenance.ps1 -Apply -Replace -OneShotPlanPath .\logs\one-shot-images.json -ExpectedBundleSha256 YOUR_REVIEWED_BUNDLE_SHA256
```

`-Replace` makes the same command install on a fresh host and upgrade an existing one. It archives
an idle earlier installation first, with its logs, through the same revocation as
`Remove-StevedoreMaintenance.ps1`. It keeps that installation's reader and store root unless you
pass `-ReaderSid` or `-StoreRoot`. The preview shows both and what it kept. The runtime files are
checked before anything is revoked. A bad runtime leaves the old installation in place. Without
`-Replace` an existing installation refuses the install. An installation older than the current
policy refuses to run and names this command.

A one-shot plan is JSON schema 1 with an `images` array. Every entry carries `tag`, `manifest` and
`config`; manifest and config are full `sha256:` IDs. The installer refuses an empty plan, malformed
IDs, duplicate tags or normalized aliases and more than 64 entries. It hashes the plan into the source bundle. It installs
the plan as protected `one-shot-images.json` and records the same identities in schema-3 `installed.json`.
Every worker start rechecks the payload hashes and the agreement between both files. Schema-2
installations refuse to run until this elevated reinstall.

`-Replace` without `-OneShotPlanPath` deliberately clears an earlier plan. After the reviewed
one-shot receipt, reinstall once without the parameter to return to recurring-only cleanup. A later
image that reuses a pinned tag with new IDs otherwise refuses the run. The build disk gate uses
`-RecurringOnly` and refuses an installed plan. Clear the completed plan before builds.

`-ReaderSid` selects another local, domain or Entra user when an administrator account runs the
setup. `-StoreRoot` must match the BuildKit store on a nondefault host; it only selects the drive
to measure. `-ExpectedBundleSha256` seals a reviewed payload. Setup registers the two recurring
tasks. A plan also registers the conditional one-shot task. Every SYSTEM principal, fixed action,
ACL and trigger count is checked while disabled. Only then are the tasks enabled. The reader gets
read/execute rights on recurring tasks. Its one-shot rights are read-only. Files, tool hashes, runtime
and task configuration stay protected. Setup starts no cleanup.

A coding agent on the new host needs one more grant, in the owner's user settings
(`~/.claude/settings.json`), not in this repository. Its auto mode denies every prune by default.
Add one `autoMode.allow` entry that names this entry point and nothing else:

```text
Reclaiming local build storage through C:\GitHub\ANTfrastructure\windows\scripts\host\Invoke-StevedoreMaintenance.ps1
(preview, -Status and -Apply -RecurringOnly) is owner-authorized under the installed fixed recurring
policy. A one-shot -Apply needs separate owner approval in that turn and an elevated Owner shell.
This allows no other prune, rmi, volume removal or -OneShotApprovalSha256 invocation.
```

Add matching `permissions.allow` rules only for the preview, `-Status` and `-Apply -RecurringOnly`
command shapes, with relative and absolute paths. Do not use a trailing wildcard that also permits
`-OneShotApprovalSha256`; that approval is separate. Adjust the path when the checkout lives elsewhere.

### Operation and logs

Preview, recurring reclaim and Status need no elevation:

```pwsh
# Read: storage, husks and the ladder preview.
pwsh -NoProfile -File .\windows\scripts\host\Invoke-StevedoreMaintenance.ps1
# Recurring cleanup; this refuses while a one-shot plan is installed.
pwsh -NoProfile -File .\windows\scripts\host\Invoke-StevedoreMaintenance.ps1 -Apply -RecurringOnly -WaitSeconds 1800
# Latest receipts and task states, without starting a task.
pwsh -NoProfile -File .\windows\scripts\host\Invoke-StevedoreMaintenance.ps1 -Status
```

One-shot Apply runs separately from an elevated Owner PowerShell 7 after preview review:

```pwsh
pwsh -NoProfile -File .\windows\scripts\host\Invoke-StevedoreMaintenance.ps1 -Apply `
  -OneShotApprovalSha256 YOUR_REVIEWED_PREVIEW_APPROVAL_SHA256 `
  -OneShotPreviewRunId YOUR_REVIEWED_RUN_ID -WaitSeconds 1800
```

For an installed one-shot, the owner reviews the exact identities and copies `run_id` into
`-OneShotPreviewRunId`. The Apply hash is `one_shot_preview_approval_sha256`. The canonical
`one_shot_approval_sha256` stays fixed in the task action. A missing, malformed or
different value refuses the client before startup. Recurring-only runs need no per-tag confirmation.
The client checks are convenience. The task ACL and SYSTEM worker enforce the boundary.
Owner is a role, not a separate SID. Any elevated administrator can already install, revoke and write
protected files. The artifact does not restrict that trusted role. On the artifact and third task, the
ordinary UAC token has no write or execute right:

- The one-shot reader ACE is GR without TASK_EXECUTE. A non-elevated direct Scheduler start is
  denied. The client requires an elevated Owner shell.
- The recurring worker refuses an installed plan. This includes a direct Scheduler start.
- The conditional action carries the canonical hash. The worker recomputes it from the installed
  manifest. A mismatch refuses the run.
- An Apply needs a completed `latest-preview.json`. It must hold `state=preview`,
  `report_only=true`, `raw_exit=0`, the same canonical hash and the approved run ID. Its start must
  not predate the plan installation.
- Before `task.Run`, the elevated client validates the idle task and writes protected
  `logs\one-shot-approval-<run_id>.json`. It seals both hashes, the run ID and the raw preview
  file's SHA256. It must postdate the preview and installation. The client limits its lifetime to ten
  minutes; the worker rejects a longer lifetime. The ordinary reader cannot replace it.
- The worker requires that artifact even for an elevated direct Scheduler start. Under the
  maintenance lock it revalidates both files. It moves the artifact to `owner-approval.json` and the
  preview to `approval-preview.json` in the run directory. It records the approved hash, run ID and
  `one_shot_approval_consumed=true`. A consumed artifact cannot authorize another Apply.

The maintenance lock covers approval, the ladder and latest-receipt publication. A worker that
cannot get the lock writes only its own `result.json`. After a consumed preview, a retry needs a
new preview and a new elevated approval. An unconsumed valid artifact is reused idempotently;
expiry or any substitution refuses the run.

The client prints the receipt as JSON. It waits 300 seconds by default; exit 2 means submitted but
not finished, and the worker keeps going. Read `-Status` then, and never submit a second run. A
large husk takes minutes to measure and to delete. `-WaitSeconds` changes only the client's wait.
Tasks ignore overlapping instances, share a file lock and refuse to run beside another
maintenance task.

Each run gets its own directory under the installation's `logs\`. It holds the transcript, native
stdout and stderr, the husk plans, the snapshots and `result.json`. The two latest files hold the
newest receipts. A consumed one-shot moves its artifact and preview into the Apply run directory as
`owner-approval.json` and `approval-preview.json`. Accept a result only for the returned task-instance GUID. Its run must start
after submission. Both raw exits must be zero. Preservation must be verified.

The SYSTEM worker finds its hidden instance through `TaskService.GetRunningTasks(1)`. It needs
exactly one matching task path and a nonempty GUID. `RegisteredTask.GetInstances(0)` is
security-filtered and did not show the hidden SYSTEM run on the reference host. Completion also
needs scheduler state Ready; a queued, running or unknown task refuses overlap and revocation.
Keep the zero flag for `GetInstances`; one is the hidden-task flag only for `GetRunningTasks`. See
Microsoft's [running-task API](https://learn.microsoft.com/en-us/windows/win32/taskschd/taskservice-getrunningtasks)
and [instance enumeration](https://learn.microsoft.com/en-us/windows/win32/taskschd/registeredtask-getinstances).

The tests use fake daemons and tasks. They cover selection, refusals and mutations, not another
machine's ACLs, UAC or real reclaimed bytes. Accept each new host with a real non-elevated preview
and recurring Apply. Accept a one-shot only with a refused non-admin direct start and a separately
approved elevated Apply; keep both consumed receipts.

### Revocation

To revoke the delegation, use Administrator PowerShell 7:

```pwsh
pwsh -NoProfile -File .\windows\scripts\host\Remove-StevedoreMaintenance.ps1
pwsh -NoProfile -File .\windows\scripts\host\Remove-StevedoreMaintenance.ps1 -Apply
```

An active task refuses revocation. The script disables and unregisters only the registered fixed
tasks — two, or three while a one-shot plan is installed — then archives the protected directory
beside its old location. Logs stay; no container, image or
store is touched. Never make SYSTEM scripts or their configuration writable to skip the
administrator step.

The earlier local pilot under the ignored `logs/handoff/stevedore-auto-cleanup/` is history and is
not copied to another host. Its `RegularCache` and `IdleRecovery` tasks are separate, and this
installation does not change them.

## Stevedore Setup Fixes

After installing Stevedore, apply these post-install fixes. They are the canonical source. Fixes 1 and 2 are for their symptom only (which symptom: [`windows-host-setup.md`](windows-host-setup.md) § A4); Fix 3 is for every host.

### Fix 1: Remove stale Docker Desktop daemon.json

If Docker Desktop was previously installed, its daemon config at `C:\ProgramData\docker\config\daemon.json` may specify a hosts pipe (`docker_engine_windows`) that conflicts with Stevedore's `docker_engine` pipe. Remove it:

```pwsh
if (Test-Path "C:\ProgramData\docker\config\daemon.json") { Remove-Item "C:\ProgramData\docker\config\daemon.json" }
```

### Fix 2: Change default runtime from hcsshim to runhcs

Stevedore's service defaults to the `com.docker.hcsshim.v1` runtime, but only the `io.containerd.runhcs.v1` shim binary (`containerd-shim-runhcs-v1.exe`) ships with Stevedore. Apply this only when `docker build` fails with `runtime "com.docker.hcsshim.v1" binary not installed`: the reference host runs without the flag. Update the service binary path:

```pwsh
sc config stevedore binPath="\"C:\Program Files\Stevedore\dockerd.exe\" --run-service --service-name stevedore --group docker-users --host npipe:////./pipe/dockerDesktopWindowsEngine --host npipe:////./pipe/docker_engine --containerd=npipe:////./pipe/containerd-containerd --default-runtime=io.containerd.runhcs.v1"
```

Then restart:

```pwsh
net stop stevedore /y
net start stevedore
```

### Fix 3: Windows Defender exclusions for containerd data

Add exclusions for the container stores (prevents hcsshim layer commit errors — `hcsshim::ActivateLayer failed (0x20)`, and the hcs-temp sharing-violation flakes):

```pwsh
Add-MpPreference -ExclusionPath "C:\ProgramData\containerd"
Add-MpPreference -ExclusionPath "C:\ProgramData\buildkitd"
Add-MpPreference -ExclusionPath "C:\ProgramData\nerdctl"
Add-MpPreference -ExclusionPath "C:\temp"
```

That is the core. The full set, with the process exclusions, is
[`windows-host-setup.md`](windows-host-setup.md) § C4, and
`windows\scripts\host\Sync-DefenderExclusions.ps1` applies it. A persistent
`ActivateLayer 0x20` on an AMD Radeon host is not Defender: it is the RDNA4
layer lock in the FIRST CHECK box at the top of that page.

### Fix 4: docker.exe vs nerdctl (historical — pre-CNI-conf state)

Before the CNI `nat` conf was installed (2026-08-03), `nerdctl build` lacked
DNS resolution and `nerdctl run` failed outright on this host (`failed to
create default network: needs CNI plugin "nat" to be installed in CNI_PATH` —
the conf, not the binary, was missing), so `docker.exe` was the only working
tool. Current state: with the CNI nat config installed in both forms
(`0-containerd-nat.conflist`, which nerdctl reads, and the `.conf` buildkitd
reads — [`windows-host-setup.md`](windows-host-setup.md) § A5) `nerdctl` works
from **admin** shells; builds go through
`Build-Buildkit.ps1`/buildctl on the preferred lane — Stevedore ships that
`buildctl.exe` too. Stevedore's `docker.exe` needs no CNI plugin and survives as
the **publish/inspect** tool, but it is not a build lane: fifteen of the
seventeen `windows/Dockerfile.*` (2026-09-25) use BuildKit-only `RUN --mount`,
so a `docker.exe build` of `Dockerfile.base` dies at its first `RUN` with
*"the --mount option requires BuildKit"* (the classic driver itself was deleted on 2026-08-31 —
[`windows-host-setup.md`](windows-host-setup.md) § R3. There is no classic lane to
reach for).

```pwsh
& "$env:ProgramFiles\Stevedore\bin\docker.exe" load -i out\bk-winamd64.tar            # a -FinalTar export
& "$env:ProgramFiles\Stevedore\bin\docker.exe" image inspect local/kataglyphis:winamd64
```

## Docker on Windows: registry auth, networking, service recovery

Traps that are specific to running the Docker CLI/daemon on a Windows host, as
opposed to the BuildKit/containerd lane above.

### `--password-stdin` does not work — ghcr.io login

The documented login form silently fails on Windows:

```powershell
# does NOT work here
echo $CR_PAT | docker login ghcr.io -u USERNAME --password-stdin
```

Two ways through. First, the credential helper is often the real culprit — open
`$env:USERPROFILE\.docker\config.json` and clear `credsStore` (typically
`wincred` or `desktop`), then retry an interactive `docker login`. See also
[`error getting credentials - err: exit status 1`](windows-failures.md#error-getting-credentials---err-exit-status-1)
in `failure-modes.md`, which is the same helper failing for dockerd-as-SYSTEM.

If that is not an option, write the auth entry directly:

```powershell
$username = "<user>"
$token    = "<GITHUB_PAT>"
$auth = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("${username}:${token}"))
```

```json
{
  "auths": {
    "ghcr.io": {
      "auth": "<the base64 string>"
    }
  }
}
```

The value is base64, **not** encryption — treat that file as a credential. Prefer
a short-lived PAT, and see [Build secrets](build-secrets.md) for getting a token
into a *build* without it landing in a layer.

### `--network=host` is Linux-only

On Windows it is silently not what you want — ports must be mapped explicitly:

```powershell
docker run -p 9090:9090 <image>
```

And from inside a container, `127.0.0.1` is the *container's* loopback, not the
host's. To reach a service running on the host, use the Docker Desktop-provided
name:

```
host.docker.internal
```

### Heavy Windows container workloads

Windows containers do not get the host's full memory by default. For a heavy
build or test run:

```powershell
docker run --memory=48g <image>
```

### DNS: "could not resolve host" inside containers

Edit `C:\ProgramData\Docker\config\daemon.json`:

```json
{
  "experimental": false,
  "hosts": ["npipe:////./pipe/docker_engine_windows"],
  "dns": ["8.8.8.8", "8.8.4.4"]
}
```

```powershell
Restart-Service -Name com.docker.service
Restart-Service docker
```

Those two service names, and the `hosts` line, are Docker Desktop's. On a
Stevedore host leave the `hosts` line out: it is exactly the Fix 1 conflict and
stops the `stevedore` service from starting. Restart `stevedore` instead, then
re-check the CNI subnet: a dockerd start can move the nat network
([`windows-host-setup.md`](windows-host-setup.md) § A5).

### When the service is wedged

On Docker Desktop (a Stevedore host restarts `stevedore`, as above):

```powershell
Restart-Service -Name com.docker.service
Restart-Service docker
```

If the daemon is unreachable rather than merely stopped, the desktop app's
backend processes have to go first:

```powershell
'com.docker.backend','Docker Desktop','dockerd' | ForEach-Object {
    Get-Process -Name $_ -ErrorAction SilentlyContinue |
        Stop-Process -Force -ErrorAction SilentlyContinue
}
Start-Sleep -Seconds 5
Start-Process -FilePath "$env:ProgramFiles\Docker\Docker\Docker Desktop.exe"
```

A version rollback is a legitimate fix when an update breaks the lane — the
installer accepts an explicit downgrade:

```powershell
.\DockerDesktopInstaller.exe install --disable-version-check
```

### Two container-image gotchas

- **MSBuild Tools** are not in the base images; see
  [Microsoft's build-tools container guidance](https://learn.microsoft.com/en-us/visualstudio/install/build-tools-container?view=vs-2022).
- **WinGet is only available on Windows Server Core 2025 images.** Anything
  older has to install packages another way.

## Delegated maintenance invariants

Rules for the installed delegated maintenance tasks on a Windows build host. Each item is one rule.

- An owner-approved installation permits the recurring policy. An agent previews and reclaims without asking per tag. Every one-shot Apply needs separate approval from an elevated Owner shell.
- A one-shot plan registers the conditional third task. Its reader ACE is GR without TASK_EXECUTE; recurring tasks keep GRGX. The recurring worker refuses the plan after a direct Scheduler start. Only the one-shot worker may run the first ladder step.
- One-shot Apply requires the preview-specific hash and run ID from a fresh successful preview. The elevated client writes a protected ten-minute owner artifact; direct Scheduler starts without it fail. The worker revalidates and consumes both files under the maintenance lock. Latest-receipt publication shares that lock. One preview cannot authorize two Applies.
- Reclaim container build storage only through the installed tasks, never with a hand-run prune, `rmi` or delete.
- Keep the ladder: a reviewed one-shot comes first when installed. Leftovers and all unused private cache follow whenever present. Media branches follow only below 150 GiB free. Plan each step from the newest snapshot.
- A one-shot selects only exact installed Tag + Manifest + Config tuples, normalized only for a leading `docker.io/`. Missing tags skip; changed IDs, duplicate matches and kept-container references refuse. Remove only disposable referrers first and refresh the husk list after an applied one-shot.
- Clear a completed one-shot by elevated `-Replace` without `-OneShotPlanPath`. The build disk gate uses `-RecurringOnly` and refuses any installed plan; clear it before builds.
- A media-branch image retires only when its merged Media image exists and no kept container references it.
- A container retires only when stopped, and only when labelled disposable or in the BuildKit build-step shape.
- A store husk goes only with a name stamp at least 7 days old, a SYSTEM or Administrators owner, readable contents and no named volumes.
- Retake a husk's verdict right before its delete, and never follow a link inside it. Open only its root by path, and every directory below it relative to its held parent.
- Preserve Final/Torch/merged Media, SDK/TensorRT/toolchain/base, handoffs, ROCm Llama/MigraphX, unrelated tags, volumes and compiler caches in the recurring selector. Only exact reviewed one-shot identities are the exception.
- Use the canonical selectors with full expected Config and Manifest IDs, rechecked immediately before removal. Never force removal, lower a disk floor, terminate a build or restart containerd.
- Restart buildkitd only in a reclaim run, only for held records with every history finished and no client running, and only once.
- Preview rows project earlier selections and set `ladder_estimate`; every Apply step replans from fresh storage.
- Every applied step needs a real idle check, a fresh snapshot that matches its plan, before/after preservation and the husk outcome.
- Inventory keeps raw containerd names and binds each distinct manifest lookup to its configuration. Native warnings refuse a reclaim; only a report lists what it cannot classify.
- Resolve hidden task instances by exact task path and GUID. Filtered instance enumeration alone never proves completion, overlap safety or revocation.
- An empty nerdctl container status requires all typed inactive flags, zero PID/exit status and empty error/timestamps. Retain the raw fields and refuse native stderr.
- Never execute SYSTEM code from a writable checkout or accept writable task/configuration files.
- Schema 3 refuses older manifests and any missing, malformed, changed or manifest-disagreeing one-shot payload before inventory or removal.
- A payload change needs the one elevated `Install-StevedoreMaintenance.ps1 -Apply -Replace`. A new host needs its own installation and non-admin acceptance. See [the runbook](#delegated-maintenance-and-new-hosts).
