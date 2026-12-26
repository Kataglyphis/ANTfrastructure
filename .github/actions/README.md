# Reusable GitHub composite actions

Composite actions that every Kataglyphis repository shares. Call them with the full path:

```yaml
- name: Cleanup disk space
  uses: Kataglyphis/ANTfrastructure/.github/actions/cleanup-disk-space@develop
```

Every call names `develop`, by owner directive, and the workflow lint refuses every other ref, a commit too
([rule](../../docs/consumer-workflow-refs.md)). `main` lags behind: its `versions.env` still names the retired
`:latest-cross`.

## Available actions

### `retry-disk-refusal`

A job cannot re-roll its own runner, and GitHub has no job-level retry. So this is a true re-run,
started from outside the run once it has ended. `prepare-linux-ci-host` stops below `min-free-gb`
after its cleanup and before the pull, with the annotation title `runner-disk-refusal`. A repository's own
`retry-disk-refusal.yml`, triggered by `workflow_run`, reads the finished attempt's failed jobs and
re-runs one that carries exactly that title, through the one-job endpoint; each following attempt's
completion handles the next refused job, up to `max-attempts` (default 4). Any other failure stays
failed and is never re-run. `workflow_run` needs a file per repository and its lane names, because a
hub token has no write access elsewhere: copy
[`retry-disk-refusal.yml`](../workflows/retry-disk-refusal.yml) and name your lanes. The names are GitHub filter
patterns, not literal text: escape `+ ? * [ ] ! \` with a backslash, single-quoted in YAML (`'Linux x64 · build \+
test'`). An unescaped `+` repeats the character before it, so the filter never matched and the retry never ran; a
`[` that opens no a-z, A-Z or 0-9 range is invalid and starts a phantom run on every completed workflow. The
workflow lint's `run-filter` check fails both. Its token needs
`actions: write` and `checks: read`. Limits: a job that `needs` a refused job and ran anyway re-runs
with it, and a step that prints that exact annotation itself would count as a refusal. A new runner
may be small again; past `max-attempts` the run stays red with a warning.
`disk-refusal-selftest.yml` with `prove` on shows it on a real run, as run 41745244593 did. Dispatch it
from a throwaway branch: on `develop` the input is ignored, since the develop-red watch reads a dispatch
there as red. Suites: `test-select-disk-cleanup.sh`, `test-check-disk-floor.sh`, `test-retry-disk-refusal.sh`.

### `cleanup-disk-space`
Frees space on **Windows** runners for large container images, such as the ~54 GB `:winamd64`. Removes Visual
Studio, the whole `hostedtoolcache`, dotnet, SDKs, DB engines, host toolchains and caches, prunes Docker, and prints
each drive's free space before and after. Pure PowerShell, without dependencies. A failed removal never fails the job.

Input `mode`: `foreground` (default) deletes now. `background` starts the same
deletions as a detached process and returns; it leaves out the TEMP purge and the
Docker prune, which would race the steps running beside it. `wait` blocks until
that run has ended and prints its log (`Wait-DiskCleanup.ps1`); with none running
it does nothing. `hide` deletes nothing. It takes every `PATH` entry under a directory
the other modes delete off `PATH` for the job's later steps (`Hide-CleanupRoots.ps1`),
which is what `prepare-windows-container-host` runs by default. Under its
`cleanup: after-pull`, `run-in-windows-container` waits for the background run after
its container run. A job that runs host steps before its first container run, or has
none, calls this action with `mode: wait` itself.

### `bench-history`
Compares one benchmark result (`criterion`, `google-benchmark`, `flutter-frame` or
`orchestrant-bench`) with the median of up to `keep` (20) earlier default-branch results, read
through the Actions API, and writes the table into the step summary. Inputs: `key` (one per
benchmark set and arch), `format`, `result`, and `metrics`, a JSON object of metric globs with
`direction` and optional `"gate": true`. A gated metric that doubles fails once 3 earlier results
exist; a missing result fails. The result is stored as artifact `bench-history-<key>` for 90
days. In a private repository the calling job needs `actions: read`.
[`cpp-and-python-tooling.md` § Benchmark history](../../docs/cpp-and-python-tooling.md#benchmark-history).

### `frontend-perf-report`
After a Flutter app's `flutter drive --profile` performance test, this hands the timings to
`bench-history` above as `flutter-frame`, keyed by `key` (one per app and arch), and only the
average and 90th-percentile build times gate. `timings` defaults to `logs/perf/frontend.json`; a
legacy `out/perf/frontend.json` is moved there first when only it exists.
[`cpp-and-python-tooling.md` § Frontend frame timings](../../docs/cpp-and-python-tooling.md#frontend-frame-timings).

### `install-deps`
Prepares a Linux runner's toolchain PATH: cargo/rustup (installs a stable
default toolchain when missing), the Vulkan SDK bin dir (input
`vulkan-version` — pass it explicitly; the default can drift from
ANTfrastructure's `versions.env`, which composite actions cannot read, and has
drifted before), plus packaging utilities. `require-rust` (default `'true'`)
controls the rustc gate: with `'false'` the Rust toolchain block is skipped
with a notice instead of failing, so uv-only consumers can use the action on
runners without Rust. Optional: `run-setup-script: true` runs the consuming
repo's `scripts/linux/setup-dependencies.sh` (skipped with a warning when
absent); `install-uv: true` installs the Astral uv package manager.

### `prepare-windows-container-host`
The prologue of every containerised Windows job: long paths, checkout,
short-path clone, data-root move, disk cleanup, registry login, image pull
(transient registry errors retried), disk report. Inputs: `target-arch` (`amd64` default, or `arm64` for a cross lane),
`image` (optional — defaults to the family Windows image; see "The two images"
below), `image-arm64` (optional — defaults to the arm64 cross bundle, pulled
instead of `image` under `target-arch: arm64`), `registry`, `registry-username`,
`registry-password`, `checkout`, `fetch-depth`, `submodules`,
`short-path-target`, `exclude-submodules`, `token`, `data-root`,
`required-free-gb`, `free-disk-space`, `cleanup`, `measure-data-root`.
Outputs: `image` (the ref that was pulled), `data-root`, `workspace`, `cleanup`
(the mode that ran), `pull-seconds`.

`cleanup` says whether and when `cleanup-disk-space` runs:
- `hide` (the default) deletes nothing and takes the cleanup's directories off `PATH`.
- `after-pull` deletes in the background beside the first container run.
- `before` deletes ahead of the pull, the old path, 9.8-13.1 min longer.
- `off` changes nothing.

Empty follows `free-disk-space`. The pull never touches C: once the
data-root is on D:. Measured per mode:
[`docs/windows-container-build-performance.md` § The prologue on hosted runners](../../docs/windows-container-build-performance.md#the-prologue-on-hosted-runners).

`submodules` reaches the checkout only when `short-path-target` is empty — with
a short-path clone the checkout takes none and the clone brings the tree in, so
the clone honors the same three modes: `true` initializes direct submodules,
`recursive` also descends into nested submodules, and `false` skips them. Choose
`recursive` only when the lane needs nested sources; for the hub that adds
DocumANTation's LaTeX submodules. Omitting the input preserves the
previous path-specific behavior: the short-path clone recurses, while a plain
`actions/checkout` initializes direct submodules. A lane that mounts
`GITHUB_WORKSPACE` instead of a short path sets `short-path-target: ''` and
chooses `true` or `recursive` by the sources it uses.
This repo's `python-ci-windows.yml` exposes that choice to consumers.
`measure-data-root: 'true'` adds the data-root's
size on disk to the report after the pull — off by default because it walks
every layer file the import wrote, on when proving *where* the image landed is
worth the minute.

Windows twin of `prepare-linux-ci-host`. Measured 2026-08-11: four inline lanes
repeated six-to-seven steps, and each of the three traps in them had
already cost a lane — MAX_PATH on a deep submodule chain, the image not fitting
on C:, and a disk shortfall surfacing 20 minutes into the pull instead of
immediately.

Use the `workspace` output for artifact paths. With a short-path clone the build
runs *outside* `GITHUB_WORKSPACE`, so a relative path silently matches nothing in
the submodule-less checkout — and `if-no-files-found: error` then reports a
missing build rather than a wrong path. The same applies to `hashFiles()`, which
only sees inside `GITHUB_WORKSPACE`: probe with a step instead.

It stops after the pull on purpose: what follows differs per lane. Since
2026-09-25 the hub's reusable `container-ci-windows.yml` wraps this action and
`run-in-windows-container` for a lane whose logic lives in one build script
(OxidANT's and AccelerANTgine's x64 and arm64 lanes, BeschleunigerBallett's arm64
one); a lane with more steps than that calls the actions itself
(BeschleunigerBallett's and OmniAccelerANT's `windows-x64.yml`). For an arm64 cross lane,
`test-artifact-dir` and `test-command` (CON43) carry staged tests to the `windows-11-arm`
run job, arch-gated like the product (`test-arch-gate-min-inspected: 0` for a pure-Python test
tree). The lane must print one
`TESTS: passed=<n> failed=<n> skipped=<n>` line, which `windows/scripts/build/Invoke-StagedTests.ps1`
writes. See
[`docs/windows-cross-builds.md` § Consumer cross lanes](../../docs/windows-cross-builds.md#consumer-cross-lanes-container-ci-windowsyml).

### `set-docker-data-root`
Points the Docker daemon's data-root at another drive **before the image is
pulled**, so a multi-GB Windows image lands where there is room. Inputs:
`data-root` (default `D:\docker`), `service-name`, `required-free-gb`,
`ready-timeout-seconds`. Outputs: `data-root`, `free-gb`.

Why it exists, measured on a windows-2025 runner 2026-08-11:

```
DriveLetter FreeGB SizeGB FileSystemLabel
          C  29.90 149.40 Windows
          D 219.50 220.00 Temp
```

Docker on Windows keeps its data-root under the system drive, and the winamd64
image needs ~54 GB to import — more than C: has. `cleanup-disk-space` claws C:
back to ~68 GB by deleting Visual Studio and the tool caches, which works but is
destructive and slow, and leaves a 220 GB drive at 219.5 GB free.

Order matters: run it **before** the pull. Changing the data-root makes images
under the old one invisible — harmless on a fresh runner, wasteful after a pull.
It merges into any existing `daemon.json` rather than overwriting it, so runner
defaults (mirrors, log options) survive. On a self-hosted runner set `data-root`
to somewhere persistent; `D:` on a hosted runner is the ephemeral temp disk and
is wiped between jobs.

Some windows-2025 runners give D: as ReFS, which windowsfilter refuses. The action
then stages an NTFS VHDX under the first free letter from R: to Y:, and `data-root`
names that root (for example `R:\docker`).

### `assert-docker-disk-space`
Resolves the Docker daemon's data-root and fails FAST when its drive has less
free space than a large image import needs, instead of letting `docker pull`
grind ~40 minutes into hcsshim::ImportLayer "not enough space on the disk
(0x70)". Inputs: `required-free-gb` (required), `fallback-data-root`,
`probe-attempts`, `probe-interval-seconds`. Outputs: `data-root`, `free-gb`.

Complements `set-docker-data-root`: move the data-root first, then assert the
drive it now lives on is big enough.

Do not simplify the probe back to a one-shot `docker info --format
'{{.DockerRootDir}}' 2>$null`. On runner image win25-vs2026/20260728.188 that
returns an empty string and a non-zero exit (it printed the path on
20260714.173), `2>$null` hides the reason, and the GitHub pwsh wrapper's
trailing `exit $LASTEXITCODE` turns the failed QUERY into the STEP's result -
a real pipeline died of exactly that on 2026-08-05 with the gate itself happy.

### `clone-into-short-path`
Clones the repo and submodules into a short directory (default `/d/ws`) because
actions/checkout cannot on Windows with a deep submodule chain: the workspace is
`D:\a\<repo>\<repo>` before any content, and `.git/modules/.../config` then
passes 260 characters, which `core.longpaths` does not reliably bypass for
child clones. Also rewrites `git@github.com:` submodule URLs to token HTTPS,
since a hosted runner has no SSH key. Inputs: `token` (required), `target`,
`repository`, `ref`, `submodules`, `exclude-submodules` (submodule names to skip
with everything beneath them, one per line). A `ref` the plain clone lacks (a
pull_request's merge commit, or `refs/pull/<n>/merge` by name) is fetched from
origin first; output `fetched` says whether that happened, and the self-test
asserts it on every pull_request touching the action. The by-name fetch runs only while its PR is open.
The `submodules` modes match `actions/checkout`: `true` updates direct entries,
`recursive` updates nested entries as well, and `false` leaves them uninitialized.

### `run-pester-suite`
Installs a PINNED Pester and runs a suite through `Invoke-PesterSuite.ps1`, printing
each failed test's path, message and stack. Pinning matters because Pester 3.x and 5.x are different
dialects: a 3.4 suite (`Should Be 0`) does not parse under Pester 5 or 6. Below 5.0.0
it calls `Invoke-Pester -PassThru -Quiet`; from 5.0.0 on it runs a Pester
configuration with `Run.Exit` off, and a file that fails discovery or its top-level
`BeforeAll` fails the step with that error. A run whose `TotalCount` is 0 FAILS: a
path that matches no suite (missing, renamed, or never checked out) would otherwise
exit 0 with `FailedCount` 0, green having run nothing. So does a run in which no test
passed. Inputs: `path` (required), `version` (default: the hub's `PESTER_VERSION`); both reach the
script through the environment. Cases: `windows/scripts/tests/Ci.PesterActionExit.Tests.ps1`
(stubbed) and `Ci.PesterAction.Tests.ps1` (genuine Pester).

### `setup-pinned-python`
Installs the Python minor that `versions.env` pins. By default it reads the hub's file at the called
ref. A job with a hub submodule passes
`versions-env: third_party/ANTfrastructure/linux/scripts/01-core/versions.env`, so a new Python
comes with the pin bump that tests it. `architecture: x64` gives a Windows arm64 runner x64 Python.
Outputs: `version` (major.minor) and `uv-version` for `setup-uv`. A missing file or pin fails.
Cases: `linux/scripts/tests/test-setup-pinned-python.sh`.

### `requested-lanes`
Which of a repository's on-request lanes a push asks for, for a workflow such as
OmniAccelerANT's `on-request.yml` that calls each lane only when asked. It reads
every `[ci <word>]` in the messages of the pushed commits (not only the head's),
plus the words of `request` (a dispatch input), case-insensitively. A lane
`<os>-<arch>` answers to `all`, `<os>-<arch>`, `<os>` and `<arch>`: `[ci windows]`
picks `windows-x64` and `windows-arm64`, `[ci arm64]` both arm64 lanes, and a word
that names no lane is a warning. Inputs: `lanes` (required, the workflow file names
without `.yml`), `request`. Output: `lanes`, the chosen ones between single spaces
with one at each end, for `contains(needs.<job>.outputs.lanes, ' <lane> ')`. The rule
it serves: [`docs/branch-and-release-strategy.md`](../../docs/branch-and-release-strategy.md);
its cases: `linux/scripts/tests/test-requested-lanes.sh`.

### `nightly-verdict`
The `Nightly verdict` of a `nightly.yml` that starts with `nightly-gate.yml`. Call it in a job
named `Nightly verdict` with `if: always()` that needs the gate and every lane. It fails when the
gate or a lane failed or was cancelled. A lane its own `if:` left out passes. A moved `develop`
with no lane run is red. When `develop` did
not move, it copies the earlier run's conclusion. Inputs: `needs` (required, the job's
`toJSON(needs)`), `gate` (default `changed`, the gate's job id).
[Nightly](../../docs/branch-and-release-strategy.md#nightly) explains why `main` requires
it, and `test-nightly-verdict.sh` under `linux/scripts/tests/` holds the cases.

### `upload-codeql-sarif`
Probes for CodeQL SARIF results with a *step* and uploads them, instead of
gating on `hashFiles()`. Inputs: `workspace` (required - the absolute path of
the tree the build actually ran in), `results-dir` (default `codeql-results`,
relative to `workspace`), `category`. Output: `found` (`'true'` when at least
one `.sarif` was present).

`hashFiles()` only sees inside `GITHUB_WORKSPACE`. A Windows lane builds in a
short-path clone (see `clone-into-short-path` /
`prepare-windows-container-host`), so the results land *outside* that tree and
`hashFiles()` silently reports nothing - a green job that uploaded no alerts.
Note also the `checkout_path` this action passes on: `upload-sarif` defaults it
to `github.workspace`, which under a short-path clone is the wrong tree and
leaves alerts unable to anchor to source.

### `deploy-over-ftp`
Publishes a built tree over FTP: the upstream `SamKirkland/FTP-Deploy-Action`
pinned by digest in ONE place, one make-the-tree-readable step, and one failure
policy. Inputs: `server`, `username`, `password`, `local-dir` (all required),
plus `server-dir`, `protocol`, `port`, `dry-run`, `log-level` and `timeout`,
which are empty by default because the upstream action declares no defaults and
maps empty to `undefined` - which is what lets the library apply its own.
Outputs: `outcome`, `file-count`.

**A failed publish always fails the job.** There is no best-effort input and no
`continue-on-error` a caller can reach: the action cannot tell a dropped socket
from an expired password, so tolerating one tolerates the other, and a lane that
has quietly stopped publishing is the defect this exists to surface. The
`continue-on-error: true` on the upload step is not tolerance - it is what lets
the "Re-raise a failed publish" step turn a raw non-zero exit into an annotation
that names the cause, and that step exits 1 on anything but `success`.

The preflight closes three ways the eleven raw call sites this replaces can lose
a site or a lane, all read off the pinned bundle: the library DELETES every
server file absent locally, so publishing an empty tree unpublishes the site
(and "empty" is counted with the library's own excludes, so a tree holding only
`node_modules/` counts as empty); it writes its sync-state file INTO `local-dir`
before connecting, so a container-written tree fails the upload even after
`chmod -R 755`; and it throws on a `local-dir` or `server-dir` without a
trailing slash. Full inventory, the reasoning and what was measured:
[`../../docs/ftp-deploys.md`](../../docs/ftp-deploys.md).

`actions-selftest.yml` checks its call statically on every run and runs it only
as a dry run on request - see **Testing these actions**.


## The two images, and the one place they are named

Every containerised lane in the family runs in exactly two images:
`${IMAGE_REGISTRY_PREFIX}:${CI_IMAGE_LINUX_TAG}` for Linux and
`${IMAGE_REGISTRY_PREFIX}:${CI_IMAGE_WINDOWS_TAG}` for Windows, all three keys
from `linux/scripts/01-core/versions.env`. That file is the owner of the
convention. The Windows arm64 cross lanes run in the
arm64 bundle, `${IMAGE_REGISTRY_PREFIX}:${CI_IMAGE_WINDOWS_ARM64_TAG}`. A Linux lane
can ask for an [add-on](../../docs/addon-images.md#a-ci-lane-in-an-add-on).

Workflow YAML cannot read it, so the four container actions (`prepare-*` and
`run-in-*`) carry the composed reference as the **default** of their `image`
input, and the two Windows
ones carry the bundle as the default of `image-arm64`, which `target-arch: arm64`
selects. **Omit `image:`** (and `image-arm64:`) and your lane is on the family
tag by construction; there is nothing to retype and nothing to keep in sync.
Pass one only for a deliberate single-arch or experimental run.

The defaults are copies, and copies are not trusted here:
`linux/scripts/verify_ci_image_refs.py` (run by `lint-workflows.sh`, preflight
slug `workflow-lint`) asserts each default equals what versions.env composes,
rejects any `kataglyphis_beschleuniger` tag under `.github/` that is not
canonical for its platform, and rejects a Linux action handed the Windows
reference or the reverse. It takes a consumer repository root as its argument,
so a consumer lints its own workflows against the same convention:

```bash
bash third_party/ANTfrastructure/linux/scripts/lint-workflows.sh .
```

Windows lanes additionally pin `runs-on: windows-2025` rather than
`windows-latest`. The two resolve to the same runner image today; the alias is
the one that can move under a green build with no commit to blame.

### `prepare-linux-ci-host`
The prologue every containerised Linux job repeats: free runner disk, refuse a
runner still below `min-free-gb`, check out (submodules recursive, full history
by default), log in to the registry and `docker pull` the image with retries and
a per-attempt timeout.
Inputs: `image` ([shared defaults](#the-two-images-and-the-one-place-they-are-named)),
`addon`, `registry`, `registry-username`,
`registry-password` (login is skipped when empty, so fork PRs without secrets
still pull public images), `fetch-depth`, `submodules`, `checkout`,
`free-disk-space` (`true`, `fast` or `false`), `fast-floor-gb`, `min-free-gb`, `pull-first`, `pull-attempts`,
`pull-timeout-seconds`, `max-concurrent-downloads` (empty by default: docker keeps its 3
parallel layer downloads; a number is merged into `daemon.json` and the daemon restarted before
the pull, a measurement since 2026-10-17). Outputs: `image`, `pull-seconds`, `cleanup-seconds`.

The order is cleanup, then the free-disk check (`min-free-gb`,
default 110), then the pull. `pull-first` (default `'true'`) logs in and starts
the pull in the background after that check, and waits for it after the
checkout, so the checkout overlaps the unpack. The cleanup does not overlap it:
the check needs the space the cleanup frees, and `docker-images` (`docker image
prune --all`) would run beside a pull in progress. So a job starts later by the
cleanup's own time: 2-3 min for the full set on x64 under the old order.
`pull-first: 'false'` runs the steps one after another.
`free-disk-space` defaults to `'true'`, the full set, so every lane has the room its build trees need. `fast` is the quick part of the cleanup (.NET, Haskell, swap); a `fast` caller with less than `fast-floor-gb` (default 100) free before the cleanup gets the full set.
The first x86-64-v3 amd64 `:latest` measured 12.5 GB compressed and 38.4 GB unpacked.
The last step prints `df -BG /`, the free disk after the pull, and never fails the job.
Together they took the x64 prologue from 444 to 311 s and the arm64 one from 323
to 229 s, measured beside the Windows prologue in the page
`prepare-windows-container-host` links above. Those runs used the older order, with
the pull overlapping the cleanup; the current order is not measured yet.

Written for **fan-out**: a pipeline that splits its builds across parallel
jobs pays this prologue once per job, so the four steps stop being
boilerplate in one place and become boilerplate in ten - and drift between
those copies (a different retry count, a missing submodule flag) produces
failures that reproduce in only one lane.

### `setup-riscv64-cross`
Lets an amd64 Linux lane cross-build for riscv64 and run the tests under QEMU
(CON48). Registers the pinned `tonistiigi/binfmt` riscv64 handler with the `F`
flag, so containers execute riscv64 binaries without a qemu inside them, and
builds a sysroot from the family image's riscv64 child
(`linux/scripts/02-toolchain/riscv64-sysroot.sh`). Run it after
`prepare-linux-ci-host`, so the sysroot matches the pulled amd64 image's index.
Inputs: `image`, `mount-target` (default `/opt/riscv64-sysroot`),
`binfmt-image`, `sysroot`, `sysroot-mode` (`skopeo`, the default, fetches only
the child's layer blobs and extracts the allowlist; `export` pulls the child into
docker and exports it). Outputs: `docker-args` (the read-only mount and
`RISCV64_SYSROOT`), `sysroot`. Inside the container a lane sources
`linux/scripts/lib/riscv64-cross.sh` and calls `riscv64_cross_env`. The reusable
`container-ci-riscv64.yml` wraps it with the compiler cache and one container
step: [`docs/riscv64-cross-test-lanes.md`](../../docs/riscv64-cross-test-lanes.md).
Not in the self-test, which would pull the riscv64 child on every action change:
`riscv64-sysroot-probe.yml` runs it in both modes on dispatch.

### `clean-host-package-check`
Installs a lane's Linux packages on the bare runner and starts them. The image has every library that they link, so
only a host without them shows a missing one. Run it on `ubuntu-26.04` or `ubuntu-26.04-arm`, the image's base, after
the lane. Every command runs with `LD_BIND_NOW=1` and finds this hub at `$ANTFRASTRUCTURE_DIR`
([background](../../docs/linux-build-basics.md#linux-packages-that-run-outside-the-image)). Inputs:

- `artifact`: the upload with the packages. `subdir`: where they are in it, such as `packages` for a Python lane's `dist/`.
- `deb`, `deb-command`: installed with apt, which resolves `Depends` as on a user's machine. Each installed ELF must
  pass `ldd`.
- `tarball`, `tarball-command`: unpacked anywhere, and run in its top directory.
- `appimage`, `appimage-command`: its path is in `$APPIMAGE`. It runs through `APPIMAGE_EXTRACT_AND_RUN`.
- `apt-packages`: such as `mesa-vulkan-drivers`.
- `host-libraries`: globs of sonames that stay the host's on purpose, such as `libcamera.so.*`.
- `scan-elves`: `false` leaves the proof to the commands, as for a Python app whose chain ORT resolves by `preload.list`.

### `upload-gpu-candidate`
Uploads a build's GPU packages, and a receipt of their bytes ([how](../../docs/gpu-hand-receipts.md#upload-a-candidate)).
Inputs: `name`, `packages` (each line a path or glob of regular files), `gpu-platform`, `gpu-vendor`, `gpu-arch`, and
`package-layout` for Windows. Outputs: `artifact-id`, `artifact-digest`.

### `run-in-linux-container`
Runs a bash command inside a Linux container image (`docker run --rm`).
Inputs: `image` and `addon` as for `prepare-linux-ci-host`; `script` (verbatim), `workdir`,
`log-file` (tee target), `extra-args` (verbatim extra `docker run` args).
Every run gets `KATAGLYPHIS_IN_CONTAINER=1`, which the consumers' entry scripts
read to refuse a host run; a caller's own `-e` in `extra-args` comes later and wins.
`linux/scripts/tests/test-ci-container-marker.sh` runs both `docker run` lines against a stub.

> **Warning — script injection surface:** `script`, `extra-args` and
> `log-file` are substituted **verbatim** into the action's `run:` block.
> Never feed untrusted text (PR titles/bodies, fork branch names, issue
> content, ...) into these inputs — it would execute as shell on the runner.
> The Windows sibling delivers its payload via environment variables and does
> not share this surface.

### `compiler-cache-restore` / `compiler-cache-save`
Keep a Linux container lane's compiler cache across runs. `run-in-linux-container`
starts every step in a fresh `--rm` container, so `/var/cache/sccache`
dies with it. Restore brings the newest cache of a lane back from
`actions/cache` into a runner directory and creates the mount points; save
stores it again under a per-run key.

```yaml
- id: cc
  uses: Kataglyphis/ANTfrastructure/.github/actions/compiler-cache-restore@develop
  with:
    key: x64-clang
- uses: Kataglyphis/ANTfrastructure/.github/actions/run-in-linux-container@develop
  with:
    extra-args: --platform linux/amd64 ${{ steps.cc.outputs.docker-args }}
    script: bash -lc 'bash scripts/linux/ci-build.sh'
- if: always()
  uses: Kataglyphis/ANTfrastructure/.github/actions/compiler-cache-save@develop
  with:
    key: x64-clang
```

Restore inputs: `key` (the lane id; lanes that share one share a cache), `mounts`
(space-separated `<subdir>:<container path>`, default the image's sccache dir),
`env` (space-separated `NAME=value`, default `SCCACHE_CACHE_SIZE=2G`). A lane that
still needs ccache adds `ccache:/var/cache/ccache` and `CCACHE_MAXSIZE` itself.
Outputs: `docker-args`, `path`, `restored-key`.

Save inputs:
- `key`.
- `enabled`: `auto`, the default, saves on pushes and scheduled runs on the default branch only. Pull
  requests, dispatches and pushes to other branches (a release push to `main`) restore
  the default branch's entry without spending quota.
- `path`: the directory to save; the default is what restore prepared.
- `token`: lists and deletes cache entries.

Save outputs: `saved` and `pruned`.

Before it saves, save deletes the key's entries from older runs on the same ref,
so every key holds one entry. **The saving job needs `permissions: actions: write`**
for that. Without it the step warns and saves anyway, and the superseded entries
stay until GitHub's quota eviction, which can take another key's only entry. An
empty or missing directory deletes nothing.

A repository has 10 GB of cache: budget one key per preset that is worth it, and see
[`docs/build-cache-tiers.md`](../../docs/build-cache-tiers.md#keeping-the-compiler-cache-across-ci-runs).
Linux only. A Windows container lane uses `container-ci-windows.yml`'s
`compiler-cache-key` input instead, because sccache cannot write to a mounted
directory there, and prunes with `compiler-cache-prune`.

### `compiler-cache-pack`
Packs a compiler cache into one stream before a save and unpacks it after a restore. The cache actions and
`container-ci-windows.yml` call it themselves:
[`docs/ci-compiler-cache-pack.md`](../../docs/ci-compiler-cache-pack.md).

### `compiler-cache-prune`
Deletes a compiler-cache key's entries from older runs on the same ref, the step
`compiler-cache-save` runs before it saves. It is for a lane that saves elsewhere:
`container-ci-windows.yml` saves its `compiler-cache-key` itself and cannot delete,
because a reusable workflow's job cannot grant more than every caller does. Run it
from a later job of the caller:

```yaml
prune-compiler-cache:
  needs: build
  if: ${{ always() && github.event_name == 'push' }}
  runs-on: ubuntu-26.04
  permissions:
    actions: write
  steps:
    - uses: Kataglyphis/ANTfrastructure/.github/actions/compiler-cache-prune@develop
      with:
        key: x64-windows
```

Inputs:
- `key`.
- `token`: the default is the job's `github.token`.
- `require-saved`: `true`, the default, deletes only once this run's own entry exists, so a
  build that died before its save keeps the older one.

Output: `pruned`. It deletes only entries from runs older than the current one, never
another ref's. Without `actions: write` it warns instead of failing.

### `run-in-windows-container`
Runs PowerShell inside a Windows container image. Exactly one of `command`
(pwsh `-Command`) or `file` (pwsh `-File`, with `file-args` — ONE argv element
per line) must be set; the payload travels via `env:` so secret values never
pass through the PowerShell parser (an apostrophe in a secret used to be a
`ParserError`). `extra-args` is also one-argv-per-line (unlike the Linux
sibling's verbatim fragment — Windows argv must stay literal). Other inputs:
`target-arch` (`amd64` default; `arm64` runs `image-arm64`, the cross bundle —
pass the same value the prepare step got), `image` (optional — defaults to the
family Windows image), `image-arm64` (optional — defaults to the arm64 bundle),
`cpus` (default: all runner CPUs, min 2), `memory` (default `16g`),
`mount-source`/`mount-target` (default `D:\ws` → `C:\ws`), `isolation` (default
`process`: a hosted runner has no nested virtualization, so a `hyperv` container
is refused). Values containing newlines cannot be expressed in the per-line
inputs.

## Testing these actions

`.github/workflows/actions-selftest.yml` is all that stands between an edit here
and the consumers, which call these actions at `@develop`: the submodule pin does
not freeze them. It `uses:` most of the directories here and fires on any change
under `.github/actions/`. What a green run proves:

**`deploy-over-ftp` is covered statically, and at runtime only on request.** Its
self-test step names every input, so actionlint checks the call site on every
run, and it runs only when the workflow is dispatched with `ftp-dry-run: true` -
then in the library's dry-run mode against the docs server, which connects and
diffs but uploads nothing. The real upload is exercised by the hub's own
`build-docs.yml`, whose publish job every docs site goes through (the hub's
`docs.yml` and `python-ci-linux.yml` among its callers).

**Statically, on every run and locally.** actionlint reads the metadata of a
locally-`uses:`d action and checks the call site: an input name the action does
not declare, a *required* input left out, and a `steps.<id>.outputs.<name>` the
action does not declare are all errors. The self-test therefore passes **every
declared input** of every action and **reads every declared output**, so
renaming or deleting either fails `linux/scripts/lint-workflows.sh` (preflight
slug `workflow-lint`) here rather than in a consumer. `if:` does not matter -
actionlint grades a step it will never run, so the dispatch-gated jobs still carry
their contract on every push.

**Can actionlint lint `action.yml` itself?** No - not at the pinned 1.7.12.
Handed an action file as an argument it parses it as a *workflow* and reports
`"on" section is missing`, then one `unexpected key` per top-level key. Being
`uses:`d from a workflow is the only way into its scope, and the self-test is
what supplies that. The actions' own `run:` blocks are therefore still
ungraded - no shellcheck over the bash ones, no parse check on the pwsh ones.

**At runtime, only on GitHub.** The jobs really run the actions and assert on
specific values, never on "the step exited 0". Not covered, deliberately: every
FAILURE path (asserting one needs `continue-on-error` in the *self-test*, which
it does not use - `deploy-over-ftp` uses one internally, for a different reason
its own section explains), the `image` input of the four container actions
(omitted per the doctrine above - `verify_ci_image_refs.py` guards it better),
the SARIF upload branch and the Windows container lane (both opt-in; see the
workflow header for why).

## Adding a new reusable action
Create `.github/actions/<name>/action.yml` here, keep it self-contained (no
hard-coded consumer paths unless input-gated), and reference it cross-repo as
above. No gate enforces two more steps:

1. **Add a `### <name>` section above.** `AGENTS.md` names this file as the full
   list of the actions consumers call, so a directory with no section here is
   invisible to the only place that claims to be complete. `doc-links`'
   index-coverage check does the equivalent job for `docs/*.md` and does not
   reach `.github/`.
2. **Add it to `.github/workflows/actions-selftest.yml`**, passing every declared
   input and reading every declared output. That call site makes actionlint hold
   the action's contract on every push; without it, a renamed input is found by a
   consumer.
