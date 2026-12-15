# Changelog

> **Older entries** are archived, newest archive first:
> [`2026-12-06 … 2026-12-08`](docs/changelog-archive-2026-12-08.md) ·
> [`2026-11-18 … 2026-12-06`](docs/changelog-archive-2026-12-06.md) ·
> [`2026-11-15 … 2026-11-17`](docs/changelog-archive-2026-11-17.md) ·
> [`2026-11-13 … 2026-11-14`](docs/changelog-archive-2026-11-14.md) ·
> [`2026-11-07 … 2026-11-12`](docs/changelog-archive-2026-11-12.md) ·
> [`2026-11-05 … 2026-11-06`](docs/changelog-archive-2026-11-06.md) ·
> [`2026-11-05`](docs/changelog-archive-2026-11-05.md) ·
> [`2026-10-23 … 2026-11-04`](docs/changelog-archive-2026-11-04.md) ·
> [`2026-10-20 … 2026-10-22`](docs/changelog-archive-2026-10-22.md) ·
> [`2026-10-19`](docs/changelog-archive-2026-10-19.md) ·
> [`2026-10-13 … 2026-10-18`](docs/changelog-archive-2026-10-18.md) ·
> [`2026-10-08 … 2026-10-12`](docs/changelog-archive-2026-10-12.md) ·
> [`2026-10-01 … 2026-10-07`](docs/changelog-archive-2026-10-07.md) ·
> [`2026-09-22 … 2026-09-30`](docs/changelog-archive-2026-09-30.md) ·
> [`2026-09-08 … 2026-09-21`](docs/changelog-archive-2026-09-21.md) ·
> [`2026-08-29 … 2026-09-07`](docs/changelog-archive-2026-09-07.md) ·
> [`2026-08-14 … 2026-08-28`](docs/changelog-archive-2026-08-28.md) ·
> [`through 2026-08-13`](docs/changelog-archive-2026-08-13.md).
> Archive when this file passes ~700 lines; never delete. Cut on a DATE boundary.

## 2026-12-15 — The daily reclaim removes finished work clones and watches the Windows drive from WSL

- `reclaim-build-space.sh --work-clones` (new `linux/host-config/reclaim-work-clones.sh`) removes a clone in `~/.cache/*/` (or `--clone-root`) only when it is merged into origin's default branch or deleted on origin, clean, pushed, unwritten for 3 days, used by no process and mounted by no running container. Its own `<name>-sccache` and `<name>-build` volumes go with it. Origin is read with `ls-remote` and a quarantined fetch under a timeout; a failure keeps the clone. `~/GitHub` is never touched.
- `--windows` (new `linux/host-config/reclaim-windows-space.sh`) acts below 100 GB free on `/mnt/c`: `Clear-DiskSpace.ps1 -UserScopeOnly`, then unused Windows container cache and images through `docker.exe` when its engine runs Windows containers. A Windows build or a running Windows container skips it; it never compacts the WSL disk or stops WSL. It logs to the journal and to `claude-logs`.
- `Clear-DiskSpace.ps1` gains `-UserScopeOnly`, `-BuildTreeRoot`, `-BuildTreeLeaf` and `-BuildTreeOlderThanDays`; a build tree is aged by its newest file.
- The timer runs both steps (`--min-free-gb=300 --work-clones --windows`). New suites `test-reclaim-work-clones.sh`, `test-reclaim-windows-space.sh` and `DiskCleanup.UserScope.Tests.ps1`; new mutants. Docs: the new [`automatic-reclaim.md`](docs/automatic-reclaim.md), linked from [`linux-host-setup.md` § B7a](docs/linux-host-setup.md#b7a-automatic-reclaim).

## 2026-12-14 — The chain autopilot

- New `linux/scripts/chain-autopilot.sh` (owner directive): builds develop's tip one arch at a time, and publishes each green wrapper while the next chain runs.
- Pushes only `:latest-<arch>`, after a digest pin and the image-env gate; the index moves only over one commit's arches, through every manifest gate.
- New suite `test-chain-autopilot.sh`; ten mutants. Docs: [`linux-cross-builds.md` § The chain autopilot](docs/linux-cross-builds.md#the-chain-autopilot).

## 2026-12-15 — Two mutation recipes hidden by duplicate keys are their own entries again

- Two objects in `docs/scripts/mutations.json` each held two recipes. JSON keeps the last value of a repeated key, so `lib.onnx-wasm-launcher-env-in-this-shell` and `lib.mgx-image-no-ccache-mount` never ran. Each is its own object again.
- `lib.onnx-wasm-launcher-env-in-this-shell` names today's `compiler_cache_launcher_env || exit $?` line. Proven: both bite.

## 2026-12-15 — CI containers and the consumer hooks carry `KATAGLYPHIS_IN_CONTAINER=1`

- The consumers' build, test, lint and package entry scripts now refuse a host run unless `KATAGLYPHIS_IN_CONTAINER=1`. `run-in-ci-image.sh` sets it locally; two hub paths still ran those scripts without it.
- **CI.** The `run-in-linux-container` action passes `-e KATAGLYPHIS_IN_CONTAINER=1` in both `docker run` lines, before `extra-args`, so a caller's own `-e` wins. That covers `python-ci-linux.yml`'s `ci_static_analysis.sh`, `ci_tests.sh`, `ci_build_docs.sh` and `ci_packaging.sh`, `build-docs.yml`, `container-ci-riscv64.yml`, and every consumer lane that calls the action. `mutation-gates.yml` passes it on its `in-image: true` path only. `lint-gates.yml` runs the hub's aggregator on the bare runner and gets no marker.
- **The consumer pre-push hook.** When the repo has `scripts/linux/run-in-container.sh`, the hook runs `bash scripts/linux/run-in-container.sh bash scripts/linux/run-lint-gates.sh`. Without a wrapper it passes the aggregator by its path inside the repository and `.` as the root; a hub outside the repository stops the push by name. A repo without the runner keeps the host run.
- **The consumer pre-commit hook** takes the same route: `bash scripts/linux/run-in-container.sh bash scripts/linux/run-lint-gates.sh --staged --index <index>`. The index, which `git commit -a` keeps in a lock file, goes by its path inside the repository. An index outside the repository, as in a linked worktree, stops the commit by name. New `linux/scripts/lib/consumer-hook-container.sh` holds the path check both hooks share. `lint-gates.hook-fixture-mutation-workspace` follows the fixture list it mutates.
- Tests: new suite `test-ci-container-marker.sh` (both `docker run` lines over a stub docker, the caller's override, the four entry steps of `python-ci-linux.yml`); new section `container` in `test-consumer-hooks.sh` (a guarded wrapper, a failing container run, the bare aggregator, a hub outside the repository) and `commit_container` (the index of a plain commit and of `git commit -a`, a failing container run, a linked worktree, the bare aggregator, a hub outside the repository), `paths` (the helper alone, through a symlinked root, a sibling that starts like the root); `test-mutation-workflow.sh` holds the marker to the image path; `actions-selftest.yml` checks it inside a real container on GitHub. 17 new mutants (`actions.container-marker-*`, `linux-lane.ci-tests-step-in-the-image`, `mutations.workflow-*-marker`, `lint-gates.hook-push-container-*`, `lint-gates.hook-commit-container-*`, `lint-gates.hook-container-*`).
- Not covered: `scripts/linux/pre-push-checks.sh` still runs on the host, and the Windows container action passes no marker.

## 2026-12-14 — The build guard counts real build processes, not text in a command line

- `reclaim-build-space.sh` skipped the amd64 chain's preflight reclaim because a shell whose `-c` string named `build-cross-chain.sh` matched `pgrep -f`. `apply-host-config.sh` refused on ShellCheck argument lists the same way.
- `_disk_guard_build_procs` in `01-core/disk-guard.sh` keeps `pgrep -f` as a prefilter, then reads each match's argv from `/proc`: the program must be a build script (run directly or by `bash`/`env`), or `buildctl`/`nerdctl` with a build verb. A live chain pidfile counts; a stale or garbage one does not; a missing `chain-lifecycle.sh` counts as busy. `apply-host-config.sh` now uses it. `install-nerdctl-full.sh` keeps its text match, because the binfmt suite runs it as a lone copied file.
- Proven: the new `test-build-guard-procs.sh` with real fixture processes, `test-reclaim-build-space.sh` against a real stub chain, and seven new `lib.build-guard-*` mutants that each turn the suite red. Not covered: processes of another user.

## 2026-12-14 — cerbero compiles through sccache

- cerbero 1.29.2 names `ccache` itself: `config/android.config` puts it in front of `CC` and `CXX`, and `build.py` sets `CMAKE_*_COMPILER_LAUNCHER=ccache`. `build-android-from-source.sh` now writes a shim named `ccache` that execs the resolver's launcher, and puts its dir first on `PATH` for the cerbero run only. The shim refuses ccache's own commands (`-s`, `-z`, `--version`) with exit 2. `use_ccache` follows the shim, not `/usr/bin/ccache`; under `USE_SCCACHE=0` there is no shim and `use_ccache` is off.
- cerbero's cargo inherits the environment, so the run calls `setup_sccache` after it unsets `RUSTC_WRAPPER`: gst-plugins-rs compiles through the same launcher.
- The five Android library RUNs drop the ccache mount together; nothing writes it, and the parity gate holds.
- Proven: the new `test-cerbero-compiler-cache.sh` (31 assertions) and eight mutants. On this host, the shim with sccache 0.21.0 and cerbero's Android flags gave a hit on the second compile, identical objects and 0 non-cacheable calls. Not proven: a real cerbero build, its hit rate, and gst-plugins-rs through the wrapper; the next Android chain run shows them.

## 2026-12-14 — sccache is mandatory; nothing falls back to ccache

- Owner decision: sccache is the only compiler cache on the Linux lane. `compiler_cache_launcher` prints the sccache launcher, or fails with an ERROR when sccache is absent or its server does not answer. `USE_SCCACHE=0` stays the deliberate opt-out: the resolver prints nothing and the stage builds uncached, with a warning. `ensure_ccache_env` is gone.
- Every call site takes the required policy (`|| return $?`, or `|| exit $?` in `build-gcc.sh` and `build-clang.sh`); the `|| true`, `|| x=""` and `|| printf ccache` forms are gone, and so are the callers' own `|| true` around `setup_ccache`, `setup_sccache` and `media_common_init`'s cache setup. `media_compiler_launcher`, the Vulkan SDK and `append_cmake_cache_linker_args` fail when the resolver is not loaded.
- `compiler-cache.sh`: `setup_ccache` keeps its name for its callers but wires only sccache, `setup_sccache` fails without sccache, and `_resolve_compiler_cache_launcher` has no ccache answer. IREE, ONNX Runtime, hailo, the riscv64 Flutter engine, opencv's CUDA wrap and the GPU helper lost their ccache branches; the app wheelhouse no longer installs ccache.
- The ccache cache mounts are gone from every RUN except two where ccache is the tool itself: emcc in the ONNX Runtime web build (sccache cannot cache emcc) and cerbero in the Android GStreamer build (cerbero supports only ccache). The four other Android library stages keep it too, since the parity gate holds all five identical. The images still ship ccache for their consumers.
- The last ccache users outside emcc and cerbero move too. `Dockerfile.amd`'s MIGraphX RUN loses its ccache mount, which no compile used. `compiler-cache-restore` and `container-ci-riscv64.yml` default to the sccache mount and cap alone. A consumer that passes its own `mounts` or `env` keeps them. The backend repair profile in `gpu_source_profile.py` re-binds `Dockerfile.amd`'s hash to the new bytes; that was a mount change, and no HIP build ran for it. Proven: the new `test-compiler-cache-action-defaults.sh`, the updated `migraphx_image_tests.py`, and five new mutants that each turn their suite red.
- ONNX Runtime's cache now turns on with `USE_CCACHE` alone; a missing ccache binary used to keep sccache off that build. The Meson files fail when the resolver is missing or fails; only the opt-out leaves Meson on plain `CC`/`CXX`.
- `test-compiler-cache-launcher.sh` now accepts only the required policy at every resolver and env call; new cases and mutants pin the failing resolver, the opt-out, the standalone resolver, the Meson files, the riscv64 engine and the compiling RUNs' mounts.


## 2026-12-14 — Linux installs the hub's sccache, and emcc compiles through it

- `sccache-release.yml` published `sccache-v0.21.0-3d067ce-iwithsysroot`; its `SHA256SUMS` matches all four archives here. Linux now installs it: new key `SCCACHE_LINUX_DOWNLOAD_BASE` (the hub's releases), `SCCACHE_LINUX_VERSION` = `SCCACHE_BUILD_ID`, and the three Linux sha256 pins. Windows keeps mozilla's 0.21.0 zip through `SCCACHE_DOWNLOAD_BASE`: its banner check would reject the hub id, and emcc does not run there.
- Renovate now watches only `SCCACHE_WINDOWS_VERSION`; `spec_sccache` moves the Windows zip alone, and the Linux pins are in `bump_versions.py`'s `MANUAL` list until mozilla ships the fix (BACKLOG).
- `install-sccache.sh` takes a hub build id and a `/sccache-v` base, and its read-back folds `0.21.0+3d067ce.iwithsysroot` to the pin.
- `40-build-wasm.sh` sets `EM_COMPILER_WRAPPER` to `compiler_cache_launcher`'s answer. The ccache dir, its S3 archive and `sccache_s3_fetch` / `sccache_s3_store` are gone; the archive `ccache/onnxruntime-web-<ORT_VERSION>.tar.gz` stays in the bucket, unread.
- Tests: new cases in `test-install-sccache.sh`, `test-sccache-hub-build.sh` and `test-onnx-wasm-passes.sh`; six mutants.
- Proven here: the released x86_64 binary prints `0.21.0+3d067ce.iwithsysroot`. emsdk 4.0.23's emcc through `sccache-launcher.sh` and that binary gave byte-identical objects and archives, a hit on the second compile, and no non-cacheable call. Not proven: a real ORT web build in the image. The next media RUN's `sccache-stats|` line proves it.

## 2026-12-14 — The hub's sccache build becomes v0.21.0 with -iwithsysroot

- mozilla's v0.21.0 marks every emcc compile non-cacheable: its clang parser does not know `-iwithsysroot`, which emcc passes behind `-Xclang`. `shared/upstream/sccache/patches/` now holds a one-line fix (a `take_arg!` preprocessor path argument plus a parser test), also proposed upstream.
- `SCCACHE_SOURCE_REV` moves to the `v0.21.0` tag's commit and `SCCACHE_BUILD_ID` to `0.21.0-3d067ce-iwithsysroot`. The #2809 ptxas patch left `patches/`; mozilla ships it since 0.20, and it no longer applies.
- New suite `test-sccache-hub-build.sh` and three mutants: the id names the rev, each patch is a `git am` patch, and the flag reaches the cache key.
- Proven: the patched build compiles with `build-sccache.sh` here, and emsdk 4.0.23's emcc through it gave a byte-identical object, a hit on the second compile and a CMake configure with no non-cacheable call. Not proven: the published release, and a real ORT web build through it. The images still install mozilla's release until `sccache-release.yml` has run and `versions.env` points at it.

## 2026-12-14 — `Compact-WslDisk.ps1` returns a WSL distro's freed space to Windows

- A host's C: fell to 4 GB free while its distro's `ext4.vhdx` held 766 GB. Removing about 400 GB of stale build trees freed the space inside WSL only: the file was not sparse, because `.wslconfig`'s `sparseVhd=true` applies only to new distros. Setting the flag and running `fstrim` returned about 6 GB, since blocks the guest had already discarded are never released again. A one-time compact took the file from 702 GB to 274 GB allocated.
- New `windows/scripts/host/Compact-WslDisk.ps1` does that compact. It resolves the distro's vhdx from the `Lxss` registry key (`-Distro`, default: the default distro), shuts WSL down and waits with a deadline, checks the free space, then clears the sparse flag, runs `diskpart compact vdisk` and sets the file sparse again. It logs to `-LogDir`, prints the allocated size and free space at each step, and takes `-WhatIf`. It treats a native tool's stderr as output, so wsl's "Sparse VHDs are experimental" note no longer stops Windows PowerShell 5.1.
- It runs under Windows PowerShell 5.1, so it omits `#requires -Version 7.0` (`repository-family.md`).
- New module `WindowsHostElevation.Common.psm1`, also 5.1-parsable, owns the elevation check: `Assert-HostAdministrator -Message`. `Compact-WslDisk.ps1` and `Clear-DiskSpace.ps1` import it; `Clear-DiskSpace.ps1` throws the same message as before. Proven by the new suite `WindowsHostElevation.Common.Tests.ps1`; 4 new mutants bite (`host.elevation-guard-*`).
- `rancher-desktop-linux-containers.md` § Getting disk space back from WSL replaces "The virtual disk only grows": find the space, free it in the guest, return it to Windows. `INDEX.md` and `windows-disk-usage.md` point there.
- Proven: new suite `Host.WslDiskCompact.Tests.ps1` (registry resolution, the free-space guard, stderr and exit codes, the wait deadline); `Bootstrap.Ps51Compat.Tests.ps1` now also keeps this script 5.1-parsable and refuses `??`, `&&` and `||` in both of its scripts; 8 new mutants bite (`host.wsl-compact-*`); a `-WhatIf` run and a parse under Windows PowerShell 5.1.
- Not proven: a compact by the script itself; the procedure it automates was run by hand.

## 2026-12-14 — The build-space reclaim removes stale build trees from `-build` volumes

- Finished one-off build trees in the C++ consumers' `/build` volume had filled a host's disk, and no step reached them: the `volumes` step removes only a whole unused volume, and only below the floor.
- `reclaim-build-space.sh` runs a new first step, `stale_build_trees`, at any free space. In every named volume whose name ends in `-build` (or each `--build-volume=NAME`), it removes a top-level entry when nothing anywhere under it was written for `--build-tree-age-days` (default 3), and logs each removal with its size. It also runs beside unrelated containers, such as a long-running service: a volume a running container mounts keeps its trees, and every tree stays when the mounts cannot be read. A build process still stops every step, and a running container still stops the floor-driven ones. `--dry-run` prints `would remove`.
- The floor-driven `volumes` step now also keeps every `-build` volume, next to the compile-cache names it already kept (`sccache`, `ccache`, `cargo`, `uv-cache`, `-uv`), so a full disk never wipes a whole build volume.
- Proven: new cases in `test-reclaim-build-space.sh` (old, fresh and deep-fresh trees, a volume mounted by name or by a path inside it, an unrelated container, unreadable mounts, a non-`-build` volume, `--build-volume`, the age flag, dry run, a met floor, kept build and cache volumes); 14 new mutants bite (`host.reclaim-build-trees-*`, `host.reclaim-build-process-stops-every-step`, `host.reclaim-container-skips-floor-steps`, `host.reclaim-keeps-build-volumes`).
- Not proven: a run against a real nerdctl store; this change enables no timer.

## 2026-12-14 — run-in-ci-image.sh runs every local container with both sccache levels

- The owner wants every local run in the container with sccache, disk level plus S3 level. The C++ consumers' wrappers passed no `--secret-file`, so their local runs had no S3 level, and their disk level died with the container unless the wrapper mounted a volume.
- **S3 level by default.** Without `--secret-file`, the runner mounts the host's key file (`KATAGLYPHIS_SCCACHE_S3_FILE`, else `~/.config/kataglyphis/sccache-s3.env`) when it exists. A key file that is not mode 600 fails the run, as `--secret-file` does. `--no-s3-level` or `KATAGLYPHIS_SCCACHE_S3=off` leaves it out. `--secret-file` together with `--no-s3-level` is refused. Through Rancher's distro the key file is skipped with a notice; an explicit `--secret-file` there is still refused.
- With the level on, the container starts the sccache server with it before the command. Otherwise the first compile would autostart a server without it, and the drain would fail the run.
- **Disk level by default.** With no caller volume at `SCCACHE_DIR` (default `/var/cache/sccache`), the runner mounts the named volume `<checkout directory, lowercased>-sccache` there. `--no-sccache-volume` leaves it out.
- **`RUSTC_WRAPPER` by default.** Without a caller's `--env RUSTC_WRAPPER=…`, the container points it at the image's `/opt/scripts/core/sccache-launcher.sh`, else at the checkout's `third_party/ANTfrastructure/linux/scripts/01-core/sccache-launcher.sh`. The images ship it empty. cc-rs wraps its C compiles only in a `RUSTC_WRAPPER` named `sccache`, so a build script's C stays uncached, not broken. `--env RUSTC_WRAPPER=` keeps it empty.
- **`KATAGLYPHIS_IN_CONTAINER=1` by default**, which the consumers' host-run guards read; a caller's value wins.
- Every run prints `run-in-ci-image.sh: sccache: disk level …, S3 level on|off (<reason>), RUSTC_WRAPPER …; KATAGLYPHIS_IN_CONTAINER=…` before the command.
- `sccache_s3_host_key_file` in `sccache-s3-level.sh` owns the key file's path. `init-sccache.sh`, `set-sccache-s3-level.sh` and `cross-stage-build.sh` call it instead of repeating the literal.
- New suite `test-run-in-ci-image-defaults.sh`. `test-run-in-ci-image-secret.sh` and `test-run-in-ci-image-wsl.sh` cover the auto mount, both opt-outs, the mode refusal, the Rancher skip and an explicit `--secret-file` that wins. The runner suites point `KATAGLYPHIS_SCCACHE_S3_FILE` at a path of their own, so a host key file does not leak into them. 18 new mutants.
- Consumers need only the pin bump. A wrapper's own `--volume <repo>-sccache:/var/cache/sccache` and `--env KATAGLYPHIS_IN_CONTAINER=1` still work, and both can go.

## 2026-12-14 — A full sccache cache that misses names its cap

- A C++ consumer's clang debug lane had 0 hits in 584 compiles on run after run, with `Cache size` at its 1,200 MiB cap; the stats said only "cache may be dead".
- Cause: one cold run of that lane leaves 1,688 MiB, so LRU evicts the build's first entries before the run ends and the saved archive holds only its tail. Hash keys were stable: uncapped, a second cold build in a fresh container hit 574 of 586; under the 1,200 MiB cap it hit 0, as in CI.
- `dump_compiler_cache_stats` reads exact sizes from sccache's JSON stats and, for a cache within 10 % of its cap that served under half the requests, warns that the cap is below the working set.
- New suite `test-sccache-cap-bound.sh`; six mutants. `build-cache-tiers.md` explains the mechanism, `sccache-standard.md` lists the trap.

## 2026-12-14 — Media final installs the OpenMP OpenBLAS before it proves the free-threaded torch

- The amd64 chain's media stage failed in `finalize-media.sh`: the free-threaded proof of `torch-2.15.0+openblas` (cp315t) could not load `libopenblas.so.0`. The chain's `+openblas` torch is never auditwheel-repaired, and only `setup-torch-venv.sh` in the package stage installed `libopenblas0-openmp`.
- `openblas_torch_runtime_install` (`platform.sh`) is now the one helper. It installs `libopenblas0-openmp` and selects it with `openblas_select_openmp`, and only when a wheel store holds a `+openblas` torch. Media final's `install-deps.sh` calls it for `/opt/wheels` and `/opt/wheels-free-threaded`, and fails the stage if it fails. `setup-torch-venv.sh` calls the same helper instead of its own copy. ROCm, arm64 and riscv64 install nothing.
- The non-free-threaded torch is not loaded in media final: `smoke-media.sh` imports torch only from `/opt/venv`, which the package stage builds.
- Proven: new cases in `test-openblas-torch.sh`, which cover the free-threaded store alone, a ROCm wheel, a failed apt install, the order in `finalize-media.sh` and the fatal exit. Five new mutants turn it red, and two are re-anchored. Not proven: a media run; the next amd64 chain proves it.

## 2026-12-14 — The hub runs its own nightly model: a pull request runs the cheap gates, develop its full round nightly

- New `nightly.yml` (*Nightly · develop when it moved*): daily at 01:07 UTC, before every consumer's, and on dispatch with `force`. It calls the local `nightly-gate.yml`, then `linux-x64.yml`, `docs.yml` and `windows-x64.yml` when `develop` moved, and ends in the `Nightly verdict` job through the local `nightly-verdict` action. The docs lane `needs:` the Linux lane, so a red round publishes nothing.
- `linux-x64.yml` and `docs.yml` take `workflow_call` and lose their push to `develop`. `linux-x64.yml` loses its push to `main` as well, since the nightly run graded that commit; `docs.yml` keeps it for the `main` site. On a pull request, preflight, the nine mutation shards and the site skip by a job-level `if:`; `submodule-cycles` and `Type-check Sphinx configuration` still run. `docs.yml` passes `publish-on-schedule: true`, so the nightly run publishes the develop site.
- `windows-x64.yml` (PowerShell lint, Pester, patch drift; no build) becomes a nightly lane: `workflow_call` and dispatch only, no push and no pull request. Nothing on `main` needed its push.
- `docs.yml` and `llm-stack-serving.yml` cancel a pull request's run when a newer push supersedes it. Every other run gets its own concurrency group, so no publish and no `develop` run is ever cancelled.
- Trigger fixes: `llm-stack-serving.yml` pushes only on `develop` and `main`, `ansible.yml` takes pull requests into `develop` and `main` only, `retry-disk-refusal.yml` retries the nightly run, and `develop-red.yml` watches hourly instead of twice an hour.
- `branch-and-release-strategy.md` § The hub's own nightly run, `ci-build-triggers.md`, `gate-operations.md`, `project-info.md` and the README badges say so.
- Proven: new suite `test-hub-nightly.sh`, and `Lint.AnalyzerPin.Tests.ps1` now pins the nightly call of the Windows lane instead of its push and PR paths; 14 new mutants bite (`linux-lane.hub-*`, `windows-lane.hub-*`, `docs-site.hub-*`, `release.hub-nightly-*`).
- Not proven: a real scheduled run. `develop`'s required checks still list preflight, the nine mutation shards and the docs site, which a pull request no longer reports: they must leave the protection before this merges.

## 2026-12-14 — The drain finds sccache 0.21's failed S3 writes again

- The amd64 compiler stage failed its S3 check: 31 of 11752 writes failed, and the drain re-put "0 of 0".
- sccache 0.21 logs a failed write only at `debug` and opendal's `warn`; the hub's empty `SCCACHE_LOG` kept errors only.
- The S3 server now starts with `opendal::services=warn` added to its filter. The drain re-puts only `write … failed` paths, and fails when the log names fewer than the stats count.
- Proven against the real 0.21.0 and a fake S3 that answers 503: before, FAIL with 0 of 0; after, 3 of 3 re-put and the check passes.
- Four `sccache.s3-*` mutants; one existing mutant follows the new call.

## 2026-12-14 — The nightly gate: cheap gates on develop, a nightly round when develop moved, `Nightly verdict` for `main`

- New reusable `nightly-gate.yml` and `linux/scripts/nightly-changed.sh`. The gate lists the caller's earlier completed runs on `develop` through the Actions API, leaves out this run and cancelled runs, and outputs `run`, `previous-sha` and `previous-conclusion`. `run` is `true` with no earlier run, with `force`, off `develop`, or when the newest earlier run graded another commit. A failed read fails the job.
- New action `nightly-verdict` (`linux/scripts/nightly-verdict.sh`) for the `Nightly verdict` job: red on a failed or cancelled gate or lane and on a moved `develop` whose every lane was skipped, and an unmoved `develop` copies the earlier conclusion.
- `compiler-cache-save` with `enabled: auto`, and `container-ci-windows.yml`'s cache save, also save on a scheduled run of the default branch.
- `build-docs.yml` and `docs-pages.yml` take `publish-on-schedule` (default `false`). `await-green-runs.sh` takes `AWAIT_EVENT` (default `push`); `build-docs.yml` passes `schedule` in a scheduled run and `push` otherwise, so a dispatch still waits on the commit's push runs.
- Additive: no caller changes, and no repository's triggers change here. `branch-and-release-strategy.md` describes the model (local verification before a merge into `develop`, the nightly run, the `main` ruleset), `adopting-in-a-new-project.md` holds the `nightly.yml` template, `ci-build-triggers.md` says no consumer runs it yet.
- Proven: new suites `test-nightly-changed.sh`, `test-nightly-verdict.sh` and `test-compiler-cache-save.sh`, new cases in `test-await-green-runs.sh` and `test-docs-site.sh`; 22 new mutants bite (`release.nightly-*`, `actions.compiler-cache-save-schedule`, `windows-lane.compiler-cache-save-schedule`, `docs-site.await-green-event*`, `docs-site.build-docs-*-schedule`, `docs-site.docs-pages-publish-on-schedule`).
- Not proven: a real scheduled run, the API's ordering of the runs list, and a ruleset holding against `git push <sha>:main`. The hub's own nightly run proves them.

## 2026-12-14 — Renovate clones the hub's docs submodule

- Lock maintenance #733 failed its artifact update: `docs/uv.lock` takes the Sphinx theme by path from `third_party/DocumANTation`, which Renovate did not clone.
- `.github/renovate.json` sets `cloneSubmodules`; the shared preset does not, so consumers clone nothing extra.
- New suite `test-renovate-submodule-locks.sh` ties a locked path source inside a submodule to that setting; two mutants.

## 2026-12-14 — The OpenVINO plugin EP moves to 1.9.0, which builds against ONNX Runtime 1.31

- `ORT_OPENVINO_EP_VERSION` 1.8.1 → 1.9.0, with its archive sha256. The amd64 media build failed in `onnxruntime-ep-openvino`: 1.8.1's `ov_factory.cc` uses `Ort::Experimental::EpContextConfig`, which ONNX Runtime 1.31.1 names `Ort::EpContextConfig`; 1.9.0 uses the new name. Its `deps.cmake` pins (GSL, JSON, googletest) and the OpenVINO 2026.4 floor are unchanged. Its new protobuf and ONNX fetch (`cmake/onnx_proto.cmake`) only runs when `OVEP_PLUGIN_PRODUCTION_BUILD` is OFF; our build sets it ON.
- Not proven: the plugin build itself; the next amd64 media run proves it.

## 2026-12-14 — The target Cargo receipts no longer depend on the image's environment

- `target_cargo_pipeline_tests.py` runs its bash captures without `TARGET_ARCH`, `TARGETARCH`, `CC`, `CXX`, `CHILD_STATE` and `BINDING` from the caller. The receipts freeze `declare -p`, and the current family image exports `TARGET_ARCH`, so all 1728 receipts read `declare -x` and the suite failed unmutated, taking its 43 mutation entries with it.
- Proven: the suite passes in the image with `TARGET_ARCH` exported and with it unset; all 43 `lib.target-cargo-*` entries bite.

## 2026-12-14 — The QNN cache mount is shared, and no call site names ccache

- The five QNN-resolving RUNs of `Dockerfile.media` mount `qnn-sdk-<arch>` with `sharing=shared`. With `locked`, the amd64 chain's `onnxruntime-gpu` and `onnxruntime-genai-verify` steps waited 14 to 16 minutes each behind litert, tvm and the app wheelhouse, which hold the mount for their whole build, though QNN is off on amd64. `qnn_pinned_community_zip` now fetches into `qairt-<v>.zip.<pid>.part` and renames only a verified download onto the zip; a failed fetch leaves no file.
- `append_cmake_cache_linker_args` takes the resolver's pick even where no `ccache` binary exists, pins nothing when the resolver finds no cache, and no longer hides the resolver's warning or falls back to `ccache` by name. A caller without `common.sh` fails loudly.
- IREE's wheelhouse does the same: no `ccache` fallback, ccache's size and sloppiness only when the resolver picked ccache, and the log names the real launcher instead of "IREE ccache ON". A failed cache setup stops the build. ccache's limit is read with `ccache --get-config max_size`; the old `awk` never matched `ccache -p`.
- Proven: `test-iree-compiler-cache.sh` (new), new cases in `test-cmake-compiler-cache-pin.sh` and `test-qnn-community-zip.sh`, and eight mutants that each turn their suite red. Not proven: a chain run with the shared mount; the next amd64 media run should show both onnxruntime steps finishing in seconds.

## 2026-12-13 — The markdown builder: a clean start page, family links and an API reference

- The README start page keeps the title and the tagline as its hero. The header logo (the sidebar shows it) and the generated badge block (GitHub keeps it) are dropped.
- A link into a family submodule, such as `third_party/ANTfrastructure/docs/INDEX.md`, lands on that page of the repository's own docs site when DocumANTation's `family.json` says the site publishes it, else on its GitHub URL on `develop`. Until the hub's DocumANTation pin carries `family.json`, every such link goes to GitHub.
- `build-docs.yml` and `docs-pages.yml` take `api: rustdoc|dartdoc` with `builder: markdown`. The hub's driver builds the reference into the site's `api/`, the sidebar gets an "API reference" entry, and the link gate and the sidebar check cover it. `docs-site.sh plan` refuses `api` with another builder or value.
- Suites: `stage_markdown_site_tests.py`, `test-docs-site.sh` and `test-docs-sidebars.sh -k callers`, with eighteen `docs-site.*` mutation recipes.

## 2026-12-13 — FuzzTest: the Abseil floor fails the configure, NOMINMAX on FuzzTest's Windows targets, IWYU reads compiler-rt's headers

- `kataglyphis_add_fuzztest` reads the `absl_TAG` in FuzzTest's `cmake/BuildDependencies.cmake` and the populated Abseil's `ABSL_LTS_RELEASE_VERSION` and `ABSL_LTS_RELEASE_PATCH_LEVEL`. It fails the configure when that Abseil is older or is not an LTS, when no `abseil-cpp` was populated, and when FuzzTest pins no LTS. Before, an older Abseil (the first declaration wins) failed only at generate, as a missing `absl::` target. The public functions, both options, the ASan match and the `-O1` macro are unchanged.
- On Windows it defines `NOMINMAX` (PRIVATE) on every compiled target in FuzzTest's tree: a FuzzTest `main` source includes `windows.h` before `std::min`. A consumer no longer needs a global define.
- `code_quality_run_iwyu` passes `-idirafter <clang++ -print-resource-dir>/include` after `--`, before `CODE_QUALITY_IWYU_ARGS`. The image's IWYU (clang 19) has no compiler-rt `sanitizer/*.h`, so an ASan fuzz unit stopped with a fatal error and turned a consumer's static analysis red. Without `clang++` on `PATH` nothing is added.
- Proven: the new compiler-less `test-cmake-fuzztest.sh`, and two new cases in `test-code-quality-iwyu.sh`, the one without `clang++` in a private `PATH` sandbox. These mutants bite: `lib.fuzztest-abseil-floor-compare`, `lib.fuzztest-abseil-floor-unreadable`, `lib.fuzztest-abseil-floor-unpopulated`, `lib.fuzztest-abseil-floor-non-lts`, `lib.fuzztest-abseil-floor-wired`, `lib.fuzztest-windows-nominmax`, `lib.iwyu-reads-compiler-rt-headers` and `lib.iwyu-resource-include-needs-clang`.
- Not proven: a real FuzzTest configure, a clang-cl build without the global `NOMINMAX`, and IWYU over a real ASan unit. The consumer PRs that adopt this commit prove them.

## 2026-12-13 — Fallback fonts from a read-only store, and the GCC 16.2 span crash reduced

- `test-fetch-fallback-fonts.sh` covers a lock-sized store: 16 fonts of two families place with every download refused and no cache made under a read-only parent, and a store file with a wrong SHA-256 gives way to the verified cache copy. Three mutants (`fallback-fonts.store-first`, `store-verified`, `no-cache-when-stored`) are caught; the store cases share one offline fetch helper.
- The GCC 16.2 `std::span` member entry in `linux-cross-failures.md` gains the reduced case inside the consumer tree, the flags it needs, and the standalone trigger: the span-taking `vertex` functions reached through `Mesh`.

## 2026-12-14 — The CPU torch's oneDNN check reads what torch built with

- The amd64 chain's media stage built the CPU torch for 71 minutes, then failed its own check: `CMakeCache.txt lacks USE_MKLDNN:BOOL=ON`. Torch 2.15 configures through scikit-build-core and `cmake/EnvVarForwarding.cmake`, which stores a forwarded `USE_*` as a STRING (`USE_MKLDNN:STRING=1`); the cache keeps it even when a dependent option drops it.
- `_torch_assert_openblas_omp` now reads oneDNN from `build/env_forwarded.txt`, the effective values torch records at the end of configure. The BLAS and libgomp lines still come from the cache.
- Cases in `test-torch-rocm-build.sh` for the 2.15 layout, a dropped option and a missing record; two mutants.

## 2026-12-13 — CPython staging and the media apt reset keep the cross indexes and the gcc hold

- With #724 the arm64 sources file survives into the Python step, but an earlier layer wiped `/var/lib/apt/lists`. `_python_cross_enable_multiarch_apt` ran `apt-get update` only when it wrote the file, so `libbz2-dev:arm64` and the other target dev packages were unknown and the compiler stage failed.
- The target part is now `_python_cross_target_apt_index`: it updates whenever the arch has no index in the lists dir, file or no file.
- New suite `test-python-cross-apt-index.sh`, three mutants.
- The media stage then failed in the torch wheel step: `libgfortran5` wanted `1ubuntu1.1` against the foreign `libgcc-s1` at `1ubuntu1`. Dockerfile.media's apt reset deleted all of `/etc/apt/preferences.d`, the gcc hold included. It now keeps `000-cross-gcc-multiarch.pref`; new suite `test-media-keeps-gcc-hold.sh`, two mutants.
- The torch wheel step then failed to extract the pinned torch tarball: root in the rootless build cannot chown to its uid 454766. `torch_fetch_source` extracts with `--no-same-owner`; a case in `test-torch-wheelhouse.sh`, one mutant.

## 2026-12-13 — Four docs say what the C++ consumers adopt

- `windows-container-build-performance.md`: OmniAccelerANT, OxidANT and AccelerANTgine leave root selection to `Invoke-RepoContainerBuild.ps1` through `-ExcludeRootEntries`, AccelerANTgine also through `-ExcludeRootPatterns`. The old sentence said that was all they passed; they also pass `-InboundExclude`, and OmniAccelerANT and OxidANT `-KeepDirs`.
- `windows-sources-and-smoke.md`: a consumer config names its workspace variable in `Build.WorkspaceRootEnv`, as Ballett's and OxidANT's do. A config without it makes `Get-BuildWorkspaceConfig` read every environment variable as the root (CON348 follow-up b).
- `cmake/README.md`: `include(CrashDump)` belongs in the top-level `CMakeLists.txt`. Included lower, it leaves a sibling directory's executables without the handler and says nothing (CON348 follow-up a).
- `shared-script-libraries.md`: the harness list names `t_suite_init`, `t_mktemp`, `t_logged` and `t_fn_src`; `t_summary` removes every `t_mktemp` path. A suite may run under `set -euo pipefail`, as many hub suites do; the old text said suites never set `-e`.

## 2026-12-13 — The arm64 run job can borrow the hub's Vulkan loader

- `container-ci-windows.yml` takes `vulkan-loader`, off by default. Set, the run job fetches the hub's installer in a sparse checkout of `develop` and runs `Install-LavapipeHost.ps1 -Arch arm64 -LoaderOnly` before `run-command`. `GITHUB_PATH` hands the loader to `run-command`, the installed setup's command and `test-command`. The version and SHA256 come from `versions.env`, so no caller copies a LunarG URL or hash.
- `-LoaderOnly` (`Install-LavapipeHost.ps1`, `Install-LavapipeRuntime`) skips Mesa: no 7-Zip, no ICD, no driver variable and no HKLM registration, so the runner still has no Vulkan device. Without the switch nothing changes.
- Tests: `test-container-ci-windows-vulkan-loader.sh` reads the input and the steps, `Lavapipe.HostLoaderOnly.Tests.ps1` runs the host script over stub modules, and `Lavapipe.Acquisition.Tests.ps1` has three loader-only cases. Twelve recipes back them. Not proven: a `windows-11-arm` run, since no caller sets the input yet.

## 2026-12-13 — Build space is reclaimed automatically

- The owner asked for an automatic reclaim of build space and chose its scope. The new `linux/host-config/reclaim-build-space.sh` runs from a daily timer at 04:00, and only when less than 300 GB is free. It removes, cheapest first: old handoff folders, untagged images, unused volumes, the BuildKit layer cache through `prune-safe.sh` (keep 120 GB), local images ghcr.io still serves, and cache exports nothing wrote to for 14 days. It stops at the floor.
- It keeps the cachemounts, compile-cache and compose volumes, and every image ghcr.io does not serve. While a build or container runs, it changes nothing.
- The chain preflight calls it when the run, the runtime lane included, would not fit.
- `disk-hogs.sh` reported "Chain running: no" beside a running chain, because it only looked for `kataglyphis-*` units. It now uses the same process check and says "Build running".
- `apply-host-config.sh` installs the timer, and `verify-host-config.sh` reports it when it is missing.
- The ghcr manifest query is now one function, `_runtime_registry_head`, shared by the runtime push and the reclaim.
- New suite `test-reclaim-build-space.sh`, and preflight cases in `test-storage-sdk-refactors.sh`. 19 mutants, all caught. A dry run on this host kept the chain's local `:base` and `:cross-compiler-amd64`, which ghcr.io does not serve, and would remove the published `:latest`.

## 2026-12-13 — One Windows driver for the CMake products

- `windows/scripts/build/Invoke-CmakeProductBuild.ps1` over `WindowsCMakeProduct.Common.psm1` builds a CMake product on Windows from its `scripts\windows\Build-Windows.config.psd1` (CON350). It runs the configurations, the gates, the portable bundle, PE hardening, the staged cross tests and the MSIX. A consumer that adopts it keeps a thin `Build-Windows.ps1` and a module of named hook functions ([`docs/cmake-product-build.md`](docs/cmake-product-build.md)). The C++ consumers still run their own `Build-Windows.ps1` until their PRs land.
- Changed for a consumer that adopts the driver: the step names in its log and summary JSON. Every configuration is `Configure/Build: <preset>`, plus ` (cross, <arch>)` on a cross build, where a consumer's Release step was `Release build/package: …` or `ClangCL Release Build`. The tidy step is `clang-tidy (Src)`, and the arch in `Portable bundle (<arch>)`, `PE hardening (<arch>)` and `Stage tests (<arch>)` is `amd64` or `arm64`, never `x64`. The consumer PRs follow these names in anything that matches a step.
- The settings are checked before the log opens: an unknown key, a configuration `Build.Order` does not list, a staged suite built after `Build.ProductRow`, `Msix` without `Bundle` or `Hooks.MsixStage` and a section without a key it needs each throw. `Assert-ConfigKeySet` (`WindowsConfig.Common`) names the file and the key's full path.
- `Get-WebDavEnvironmentSettings` (`WindowsWebDav.Common`) reads the WebDAV values from the `WEBDAV_*` environment, so no driver takes them as plain-text parameters.
- `New-StagedTestTree` and `Copy-StagedTestSources` (`WindowsCrossBundle.Common`) stage a cross test tree: the suites, their DLL closure, the runner and `tests.json`. `allowed_skips` is written whenever the row has the key, so an empty list still refuses every skip.
- `Invoke-StagedTests.ps1` reads `debug_crt`: it resolves that arch's debug CRT and `ucrtbased.dll` on the runner before the first test, and puts them first on PATH only while that entry runs. A run job that supplies them itself keeps working.
- Fixed: `Get-BuildWorkspaceConfig` joined every environment value into the workspace path when neither `WORKSPACE_ROOT_ENV` nor `Build.WorkspaceRootEnv` named a variable. Callers that set one were not affected.
- Tests: `CmakeProductBuild.Tests.ps1`, `CrossBundle.StagedTree.Tests.ps1`, `StagedTests.DebugCrt.Tests.ps1` and the harness-style `WindowsConfig.KeySet.Tests.ps1` and `WindowsWebDav.Environment.Tests.ps1` run on Linux, so the Linux mutation shards, which carry no Pester, run all 30 mutation recipes. `WindowsConfig.Common.Tests.ps1` and `WindowsWebDav.Common.Tests.ps1` cover `Assert-ConfigKeySet`, the unnamed workspace variable and `Get-WebDavEnvironmentSettings` as well, so both modules stay above their 90% Pester coverage floor. Not yet proven: the Windows lane of this change, and either consumer's lanes on the driver.

## 2026-12-13 — The base presets get a preflight slug and one spelling (CON349, CON352)

- The owner accepted all five CON352 unifications. The base now gives `kataglyphis-linux-debug-tsan-clang` the directory `build-tsan-clang/`, `kataglyphis-linux-release-clang` `build/`, and `kataglyphis-windows-relwithdebinfo-clang-cl` `build-clangcl-relwithdebinfo/`. `kataglyphis-test` and `cmake/README.md` name the test presets `test-<configure preset>`, and a consumer no longer overrides `COMPILER_CACHE`, so the GNU presets cache through sccache too. The consumer adoption PRs carry the renames.
- The new preflight slug `cmake-presets` runs `linux/scripts/verify-cmake-presets.sh`. The base must read as CMake reads it, hold only hidden `kataglyphis-*` presets, and break no graph rule of `WindowsCMakePresets.Common.psm1`. The gate needs `pwsh`, and without it the gate fails.
- The gate registry now credits a gate with the subject it loads: a PowerShell module it passes to `Import-Module`, or the `.json` it reads by default. So the `cmake-presets.*` recipes credit that slug, and the `mutation-family:cmake-presets` row in `gate-proofs.allow` is gone. A `.json` a gate only names stays someone else's.
- The consumer inventory drops `flutter-permission-handler`: the repository no longer exists, so every run failed at its clone before grading anyone. It declares the three onnxruntime source mirrors, which the fleet reuse scan counts as active owned repositories. The declared list now names 22 repositories.
- The module keeps its 95 % coverage floor in `Invoke-Tests.ps1`, and `$minTests` stays as develop has it (owner).
- Proven in the CI image: `test-cmake-presets-gate.sh`, `test-cmake-presets-base.sh` (the TSan preset now configures into `build-tsan-clang/`), `test-gate-registry.sh` with a case for the new rule, and the resolver harness over the regenerated golden census. All 35 `cmake-presets.*` and the three new `gate-registry.*` recipes are caught. Not proven: the hub's Windows lane, and either consumer on the renamed presets.

## 2026-12-13 — Hidden CMake base presets for the C++ consumers (CON349)

- `cmake/presets/KataglyphisPresets.json` holds 27 hidden `kataglyphis-*` configure presets and the `kataglyphis-test` test preset. A C++ consumer includes it, keeps every visible preset and inherits per preset ([`cmake/README.md`](cmake/README.md#presets)). The two consumers had carried the same generator, compiler, cache and build-type blocks twice.
- Coverage stays off unless a preset inherits `kataglyphis-coverage`; no composed base turns it on (owner).
- `WindowsCMakePresets.Common.psm1` reads a presets file with its includes, applies CMake's inheritance rules and prints the census, one line per resolved field of every visible preset. A move onto the bases must leave that census unchanged. It reads every field of presets version 10. A string `architecture` or `toolset` counts as the value, and CMake inherits the value and the strategy apart. `cmakeExecutable` and the package `configFile` are not inherited, as in CMake 4.4.
- The shared suite `shared/windows/tests/CMakePresets.Integrity.Tests.ps1` grades a consumer's graph and its `Build-Windows.config.psd1` rows. Consumers run it from the submodule instead of keeping a copy. Its repo-root lookup is now `Resolve-ConsumerRepoRoot` in `WindowsRepoHygiene.Common`, which the pin and generated-artifacts suites use too.
- The consumer inventory has a `cmake-presets` class, and the hub's Windows lane runs on a change under `cmake/presets/`.
- Proven here, in the CI image: the Pester suite (14 tests, 98.9 % command coverage of the module), the harness twin, the shared-suite runner over passing, broken, Linux-only and psd1-less consumers, and `test-cmake-presets-base.sh` against real CMake. Under each of the 28 `cmake-presets.*` mutants and the two repo-root mutants, its suite goes red. PSScriptAnalyzer and the strict complexity report find nothing in the touched PowerShell. Both consumers' presets, rewritten onto the bases in a scratch copy, gave a census identical to their current one.
- Not proven: the hub's Windows lane with the new suites, and either consumer's move, build or CI run on the bases. `$minTests` in `Invoke-Tests.ps1` stays as it is.

## 2026-12-13 — The gcc pin restores the indexes of installed arches

- The amd64 chain on develop after #720 still stopped in the compiler stage. The toolchain step builds arm64 first, then riscv64, and the switch to riscv64 pruned the arm64 sources while `libgcc-s1:arm64` stayed installed. With no arm64 index, no version was common to every arch, so the pin fell back to `1ubuntu1.1`, which riscv64 lacks.
- `cross_pin_foreign_libgcc` now restores the sources of every installed arch it compares, through `cross_ensure_installed_foreign_arch_sources`, and runs `apt-get update` before it reads the versions.
- Reproduced in a container of the base image (arm64, then riscv64); two new cases in `test-cross-apt.sh`.

## 2026-12-13 — Cross builds hold gcc at the version every arch has

- Every chain run stopped in the compiler stage: amd64 offers `libgcc-s1` `16-20260322-1ubuntu1.1`, and the riscv64 index does not, because the riscv64 build of that security upload failed on Launchpad. The update fixes CVE-2026-102010 in libstdc++'s pb_ds headers; `libgcc-s1` only gets a new version.
- `cross_pin_foreign_libgcc` now takes the newest version the host and every foreign index offer. While one lags, it moves the host's `gcc-16` packages down to it, holds `src:gcc-16` there with an apt preference, and lifts the hold once all indexes catch up. Five new cases in `test-cross-apt.sh`, red on develop; six mutants are caught.
- Proven in a container of the base image (amd64 `1ubuntu1.1`) in riscv64 cross mode: the target install passes, both arches hold `1ubuntu1`, a later host install and a `dist-upgrade` leave gcc-16 alone, and `dpkg --audit` is clean. Not yet proven: a chain run.

## 2026-12-13 — riscv64 wheels build their Rust extension for riscv64

- With #717 in, OrchestrANT's riscv64 wheel built, but its smoke failed: `_oxidant.cpython-315-riscv64-linux-gnu.so` was an x86-64 ELF (run 49109941948). The cross packaging set no Cargo target, so setuptools_rust built for the host.
- `packaging_cross_env` now exports `CARGO_BUILD_TARGET=riscv64gc-unknown-linux-gnu` and `PYO3_CROSS_PYTHON_VERSION`. `test-python-ci-packaging-arm.sh` asserts both on each wheel build and keeps them out of every uv call; two mutants are caught.
- Proven locally on OrchestrANT #57's tree in the family image with a riscv64 sysroot: `_oxidant` is a RISC-V ELF, and the wheel smoke loads all 102 compiled modules under QEMU. Not yet proven: a riscv64 lane run with this fix.

## 2026-12-13 — Docs hard cut, wave 1: the hub's gates, AGENTS.md and front pages

- `doc-prose`: the `AGENTS.md` targets fall to 3000 words in the hub and 1500 in a consumer, and every graded page gets a `words` metric with a 3000-word ceiling. The census row `* | words | 3000` turns the ceiling on; a page over it has a row that may only fall. A consumer census without that row only reports its long pages, so a pin bump turns nothing red, until `--seed-words` records them. The hub census is seeded: 60 pages are over the ceiling.
- `agents-drift`: `[agents] units` and `workflows` in `quality-report.toml` name the page that carries section 1's or section 5's list; the section must then link it. Without the table nothing changes.
- 21 new mutation recipes prove the new checks. With the four recipes the change moved, all 26 run here are caught.
- The hub `AGENTS.md` is rules and commands only, 5089 to 2988 words, with a "Common tasks" table and a new "Rules for every family repository" section for consumers to link. Mechanism details it still carried moved to `dependency-pins-and-lockfiles.md`, `gate-operations.md` and `consumer-workflow-refs.md`.
- `docs/INDEX.md` lists one row per page, 6738 to 2019 words. `repository-family.md`, `writing-docs.md` (the budgets), `readme-and-docs-gates.md` and the consumer templates follow the cut; `decisions.md` records the owner's four decisions of this day, and CON348 and CON349 hold waves 2 and 3.

## 2026-12-13 — The deb proof accepts the launchers the builder writes

- Since the Flet launcher line (`9cfe5d2ff`), every console-script launcher had more lines than `isolated_entry_ready` accepted. The preload startup proof then failed for every bundle. With #716 in, OrchestrANT's x64 `.deb` step still looked for a package that owns the `/opt/gcc` copies and failed: `no installed package provides libgcc_s.so.1, libstdc++.so.6` (OrchestrANT run 49109918876).
- The launcher text is now one function, `entry_launcher`, with `gst_launcher_env` beside it; its output is byte for byte the old one. The check now reads the blocks in the writer's order. `test-python-app-launchers.sh` runs the check on all four variants the builder writes, and its five mutants are caught.
- Proven on that run's own bundle: the three launchers pass, the proof holds on both glibc paths on this host, and the two preloads need no package. Not yet proven: an x64 lane run with this fix.

## 2026-12-13 — riscv64 wheels pass pip the sysconfig platform

- The riscv64 packaging step set `_PYTHON_HOST_PLATFORM` to `linux_riscv64`. setuptools_rust split that on `-` and failed with `IndexError` (OrchestrANT run 49058482054). The pip build now gets `linux-riscv64`, and the wheel tag stays `linux_riscv64`. Not yet proven on a riscv64 lane run.

## 2026-12-13 — An unowned preloaded copy is the bundle's own

- The Debian dependency step no longer declares a package for a startup copy that no package owns, when the bundle preloads that soname and the preload startup is proven. Other unowned copies still fail closed. The x64 lane on hub `ba7b6235` failed on `libgcc_s.so.1, libstdc++.so.6`, which the ld cache maps to our `/opt` toolchain.

## 2026-12-12 — A TVM built without LLVM fails the codegen smoke

- `smoke-torch-venv.sh` printed `TVM-CODEGEN SKIP` for a TVM built with `USE_LLVM=OFF`, and the gate stayed green. That case now fails. A missing import and a runtime-only build still skip.
- `test-smoke-arch-parity.sh` has a case for the OFF build. The mutant that restores the skip goes red on it (`smoke-tvm-codegen.no-llvm-fails`).
- Not proven: which shipped arch builds TVM without LLVM today. The riscv64 run of 2026-12-11 stopped in apt before TVM, so its log shows nothing either way.

## 2026-12-11 — run-in-ci-image.sh mounts the sccache key file and drains the S3 level

- `--secret-file FILE` mounts the host's sccache key file read-only at `/run/secrets/sccache_s3`, where the image's compile launcher reads the S3 level. The file must exist and be mode 600; the runner refuses anything else before it calls the engine.
- With the option, the command runs in a subshell and the run ends with `/opt/scripts/core/sccache-s3-level.sh drain`, so uploads still queued in the server reach the bucket. A failed drain fails the run. Without the option the run is unchanged.
- `tests/test-run-in-ci-image-secret.sh` covers the mount, the drain and both refusals over a fake engine.
## 2026-12-11 — Our GCC runtime wins the loader on arm64 (000-gcc.conf)

- `configure-runtime.sh` wrote `gcc.conf`. On arm64 that sorts after the distro's `aarch64-linux-gnu.conf`, so the distro's `libgcc_s` and `libstdc++` could win the ld.so lookup. It now writes `000-gcc.conf`. A stale `gcc.conf` left in an older image only repeats the same dirs, and it sorts behind the 000 file. On amd64 the distro's `x86_64-linux-gnu.conf` already sorts after it.
- The SONAME probe (SHIPPED-TRUTH D) read no GCC dir. It also walked its trees in one `readlink -f` call, and this host's `readlink` (uutils coreutils 0.10.0) stops at the first missing path, so every tree after an absent one went unread. Each path now gets its own call. Whether the image's `readlink` behaves the same was not checked.
- Proven: `test-soname-precedence.sh` gives a sandboxed distro `libstdc++` winner a BAD verdict, with an absent tree before the GCC dir. The `000-` test lists `gcc`. Mutants that revert the name, drop the probe dirs or go back to one `readlink` call each go red.
- Not proven: an arm64 or riscv64 image with the new conf and probe. No image was built.

## 2026-12-11 — The libgcc pin follows the host candidate, and host installs pin first

- Chain run `20261211-203211-d3031fad` passed base, compiler, sdk and flutter for riscv64, then failed in the media stage. In the onnxruntime `--step cpu` step an apt install conflicted: the amd64 host had `libgcc-s1` `16-20260322-1ubuntu1.1` from the media stage's apt update, and the riscv64 copy stayed at `16-20260322-1ubuntu1`. `Multi-Arch: same` forbids that pair.
- The pin read only the host's installed version, so a later host install that moved the host copy broke the foreign copies again. It now pins to the newer of installed and candidate, covers every installed foreign copy as well as the target, and `install_host_packages` pins before each host install in a cross build.
- The riscv64 ports index has no `libgcc-s1` `1.1` yet; arm64 has it. A riscv64 pin therefore fails until ports publishes it, and the stage stops with that message instead of an apt conflict. The riscv64 chain cannot pass before then.
- Proven here: `test-cross-apt.sh` (122 assertions, with the candidate, foreign-copy and host-install cases). Six pin mutants went red: ignore the candidate, candidate always, target only, pin uninstalled, no host pin, swallowed pin failure.
- Not proven: a riscv64 media stage after ports publishes the copy, and an arm64 chain under the new pin. Both need a chain run, and a run needs the owner's yes for the disk guard.

## 2026-12-11 — The cross LLVM configure pins the target's libxml2

- Chain run `20261211-192652-4c60416a` failed at the arm64 `lib/liblldb.so` link: `ld.bfd` refused the build host's x86-64 `libxml2.so`. The real cause was earlier. The arm64 `libxml2-dev` install had failed in apt, so no arm64 copy existed, and `FindLibXml2` fell back to the host's.
- The apt cause: the arm64 `resolute-security` index publishes `libgcc-s1` `16-20260322-1ubuntu1.1`. amd64 and riscv64 still have `16-20260322-1ubuntu1`, and `Multi-Arch: same` forbids the mismatch. Run `20261211-201627-7974a8b0` failed the same way.
- An earlier run (`20261211-133811-af5cbe0a`) installed the arm64 libxml2 without an apt error and linked it. That fits this cause.
- `_llvm_cross_libxml2_cmake_args` pins `LIBXML2_LIBRARY` and `LIBXML2_INCLUDE_DIR` to the target triplet's copy and dies when that copy is missing. The cross setup passes it into the superset argv. The pin does not fix apt; it turns the silent host fallback into a stop.
- Verified in a throwaway container with `apt-get -s` (nothing installed): the arm64 set fails as the chain does. With `libgcc-s1:arm64` and `gcc-16-base:arm64` pinned to `16-20260322-1ubuntu1`, it resolves. Pinning `libc6` is not needed.
- Decided by the owner: the pin. `cross_pin_foreign_libgcc` (`01-core/cross-apt.sh`) runs after the apt update in `install_target_packages`, before the batch. It pins `libgcc-s1` and its gcc base to the build host's version, read at run time, so no version literal enters the script.
- Proven here: `test-llvm-cross-stanza.sh` (69 assertions) and `test-cross-apt.sh` (111 assertions, including the pin's cases and its call-site order). Four libxml2 mutants and four pin mutants went red. Not proven: the arm64 link and the libcamera link; the next chain run reaches them.

## 2026-12-11 — The riscv64 libcamera Python binding links the target libpython

- Chain run `20261211-080637-4483be89` failed in the media stage: `_libcamera.so` linked `/usr/local/lib/libpython3.15.so`, which is not riscv64 (`ld.lld: incompatible with elf64-littleriscv`).
- `build-libcamera.sh` passes `-Dpython.build_config` in cross builds, the target config gstreamer already uses (`gst-python-build-config.py`); `Dockerfile.media` mounts that one helper into the libcamera step.
- The first note blamed a sysconfig read; that was a guess. Meson takes `python-3.15-embed.pc` from the cross file's `pkg_config_libdir`, and that list starts with the build host's `/usr/local/lib/pkgconfig`. The libcamera step now puts the target Python's pkg-config dir first (`cross_meson_pkg_config_libdir_python_first`, used through `_meson_cross_pkg_config_libdir`). `cross_target_python_library` accepts only a target-machine library, and `_resolve_first_path` skips build-host candidates in cross builds; `cross_pkg_config_libdir` still lists the host dirs for host tools.
- The libcamera step pins `PYTHON_CROSS_ACTIVE_ROOT` to the target stage and fails before Meson when no target Python is ready. The old exit-0 skip of the Python wheel is a failure now.
- Proven here: `test-cross-python-library-arch.sh` (eight assertions; both pkg-config order mutants went red). Not proven: the libcamera link itself, which only a full chain run reaches.

## 2026-12-11 — Android SDK installs through the Android CLI

- The pinned cmdline-tools build (`17093898`) runs `sdkmanager` as a launcher for the `android` CLI. `sdkmanager --licenses` now exits zero with a notice that the option is no longer needed, so the old `All SDK package licenses accepted` gate failed all six attempts although the tool had exited zero.
- `android-sdk.sh` installs with `android --no-metrics --sdk=… sdk install`, an empty stdin, and a scratch `HOME` removed after each install. `verify_sdk_license` requires `licenses/android-sdk-license` to exist and be non-empty.
- The CLI exits zero for an unknown package, so the retry loop does not see that failure. The component check at the end of the stage fails it.
- Owner-authorized exception to the sha256 rule: the CLI fetches its latest build from `dl.google.com` on its first run, unpinned. Named in AGENTS.md; mechanism in [the install policy](docs/linux-cross-builds.md#android-sdk-install-policy).
- Proven here: the stubbed-CLI suite `test-android-sdk-retry.sh`, and the CLI installing `platform-tools` on the host with the script's flags, with the license record and `adb` present. Not proven: an android stage built in a container, and the first-run fetch from an empty `HOME`.

## 2026-12-11 — GCC module compiles can import their big headers as header units

`linux/scripts/gcc_header_unit_launcher.py` runs as the compiler launcher of a GNU build. For each module compile it builds the headers of a JSON map once per flag set, and gives the compile a copy of its module mapper that names them, so the textual includes become imports. `cmake/GccHeaderUnits.cmake` (`kataglyphis_enable_gcc_header_units`) routes the compiles through it. Flags that differ only per target, googletest include directories and `-fPIE` are left out of the key. Calling the function before `enable_language(CXX)` now stops the configure instead of skipping the launcher. `docs/gcc-header-units.md` has the map format and the traps. The suite is `linux/scripts/tests/gcc_header_unit_launcher_tests.py`, run by `test-gcc-header-unit-launcher.sh`.

## 2026-12-10 — The global tar override is 8.1.0, the release Renovate declares

- `tar` in `renovate-npm/package.json` moves from 8.0.3 to 8.1.0, the version Renovate 45.25.3 declares itself. The lock changes only the tar entry. `npm ci` under the pinned Node 24.23.0 installs it, and `npm audit --package-lock-only` reports the same seven moderate findings before and after.

## 2026-12-10 — The Renovate CLI pin moves to 45.25.3

- `RENOVATE_VERSION`, `renovate-npm/package.json` and its lock move together, to the release npm reports as latest. The lock is regenerated under the pinned Node 24.23.0 with `npm install --package-lock-only --ignore-scripts`. `npm audit` reports the same four advisories before and after. Every override stays; `dependency-pins-and-lockfiles.md` says what each still does.
## 2026-12-10 — A stalled supervisor fails its job instead of hanging the run

- `lib-ordered-jobs.sh` fails a job whose supervisor stops making progress past `OJ_TIMEOUT` plus a 60 s grace, with rc 124 and `made no progress`, instead of spinning forever. `test-ordered-jobs-stall.sh` stops one supervisor and asserts the run ends; without the guard it fails after 60 s. The mutant is `ordered-jobs.stall-guard`; the mechanism is in `docs/gate-operations.md`.
- Not reproduced: an earlier full run stalled while reaping, and its trigger is not confirmed. The guard bounds that wait; the reaping suite passed (23 assertions) in the 32-job run.

## 2026-12-10 — Cross compiles go through the compiler-cache resolver

- The engine's gn step asks `compiler_cache_launcher`, the resolver every other stage uses. Sccache gets its path written into the engine's `BUILD.gn`, and ccache keeps upstream's prefix. An unknown answer fails the build.
- `linux/Dockerfile.flutter`'s riscv64 RUN binds each core file its builder sources, plus `versions.env`, both cache directories and the S3 secret, and drains the S3 level after the build. A loader test sources that closure under `nounset`; the whole-directory bind is gone.
- The CPython cross configures take the same launcher in `build_python.sh`. The native build stays bare. Each cross variant's stage ends with the sysconfig scrub and verify.
- Proven: the Flutter suite with a stubbed resolver, the new CPython suite (36 assertions), and their mutants went red. Not proven: any compile through the launcher on a chain. The last chain's flutter stage was a BuildKit cache hit, so the next run from this tree rebuilds the RUN. Windows is untouched; CON229 stays open.
- Gate fixes on the CPython and Flutter cross paths: the launcher-env calls in `build_python.sh` and `riscv64-engine-lib.sh` return the resolver's status (`|| return $?`) and keep its stderr; the riscv64 Flutter RUN ends with the S3 drain; the cross sysconfig check shares the one cache rule with the native verifier.
- The CPython cross RUN binds `sudo-policy.sh` beside `common.sh`, so the closure tests count three toolchain closures and twelve in all (were two and eleven).
- Copied RUN blocks, allowlisted with the owner's OK: the riscv64 engine and the CPython cross RUN share 142 shingles, the web-lane producer and the engine 18, and the android and toolchain pair went from 43 to 49 for the CPython RUN's new binds. All bind the compiler-cache resolver's closure file by file, the same mount idiom. One shared stage would remove the copies; not done.
- Web-lane tools (android stage): the cross producer compiles through `setup_sccache`; its cache key records the wrapper `setup_sccache` exports, and the stage binds the S3 and server-address helpers, mounts the shared ccache and sccache caches and the S3 secret, and drains before the RUN ends. Proven: the web-lane suite passes. Not proven: an android chain build.

## 2026-12-10 — sccache bypasses are annotated and counted, and the cmake job ends with its cache stats

The launcher annotates the first bypass of a build and logs each one in `${TMPDIR:-/tmp}/sccache-fallbacks.log`. `dump_compiler_cache_stats` now prints `Cache size` beside `Max cache size` and the bypass count, then clears the count. `cmake_build_main` clears the bypass count before its build, calls the dump at the job end (also when the build fails), and still returns the build's status. Consumers get it with their next submodule pin. The cache cap is unchanged: the `Cache size` line is the measurement a cap change needs.

## 2026-12-10 — sccache is the standard on every host: both levels, a pinned installer, GCC included

- `cmake/Cache.cmake`: GNU compilers keep sccache, through the guarded launcher. The GNU-to-ccache rule is gone; an explicit `COMPILER_CACHE=ccache` still wins.
- `linux/scripts/01-core/sccache-s3-level.sh` reads the host's key file (`~/.config/kataglyphis/sccache-s3.env`) when no mount or `SCCACHE_S3_SECRET_FILE` is set. Host builds did not read that file before.
- `linux/host-config/install-sccache.sh` installs the pinned release per user (`~/.local/bin`, or `SCCACHE_INSTALL_DIR`) through `install_sccache_pinned`. That function now downloads into a private `mktemp -d` directory, not fixed `/tmp` names.
- `linux/host-config/init-sccache.sh` runs the host setup in one command: the pinned binary, `SCCACHE_DIR`, the key (asked for without echo), and the probe, which must report `S3 level: ok`.
- `linux/scripts/02-toolchain/probe-sccache.sh` logs its server to `${XDG_STATE_HOME:-$HOME/.local/state}/kataglyphis/sccache-probe.log`, not the fixed `/tmp/sccache-probe.log`. With no such directory it names no log.
- The probe's summary line says `compiled through sccache` and `not seen by sccache`, not `cached` and `compiled-but-uncached`. sccache's stats count a miss as a compile, so `cached` claimed a stored entry the probe never checked. The S3 verdict stays the storage proof.
- `sccache_start_server` checks its socket by connecting, not with `sccache --show-stats`. A stopped server leaves its socket file behind, and the old check took that for a running server, so the start skipped the S3 level. The check predates this PR; the probe's restart made it visible.
- `docs/sccache-standard.md` is the per-host checklist. Not covered: Windows on Arm, and a live bucket check from every host but the build host. The GCC build ran in the BB image, since the build host has no GCC.


## 2026-12-10 — The riscv64 Flutter debug build names the web SDK; a warm checkout skips the engine hooks

- The debug gn step passes `--full-dart-sdk`. Without it, `flutter/web_sdk:flutter_web_sdk_archive` is not in the ninja graph and the stage fails on the first build. Profile and release do not take it.
- `re_checkout` runs `git checkout` with `core.hooksPath=/dev/null`. The first gclient sync leaves that path in the cached checkout, and its `post-checkout` needs `vpython3` before depot_tools is on `PATH`, so every rebuild on a warm cache failed at checkout.
- Proven on the warm engine cache with the final library: checkout, gclient sync, debug gn with the full SDK, and every debug ninja target known. Not proven: the compile and the chain.

## 2026-12-10 — The static lane resolves Sphinx in a caller's `conf.py`

The quality env pins Sphinx at the docs lock's version, so ty resolves `import sphinx.builders.linkcheck` in a consumer's `conf.py`, and a consumer can import Sphinx at the top level again. Before the change the strict lane failed that import with `import-not-found` (exit 2); after it, the same check passes (exit 0). A pin test keeps the quality and docs versions equal.

## 2026-12-10 — The GL dispatch libraries install retries a partial apt index

`linux/scripts/install-gl-dispatch-libs.sh` installs `libegl1 libgl1 libglx0 libopengl0` and runs `apt-get update` and the install up to three times, 15 s apart. The mutation shard of PR #694 failed the bare pair on a runner with a partial index: `E: Unable to locate package libegl1`. `linux-x64.yml` (two steps) and `python-refactor.yml` call the script; `test-install-gl-dispatch-libs.sh` stubs `sudo` and `apt-get`.

## 2026-12-10 — CON78 closes on its proofs; the entry moves here from BACKLOG

Owner decision 2026-12-10. The TheRock 10.1 images are proved on both lanes:

- **Windows, steps 4–6:** `:winamd64-rocm` published on 2026-10-09 from hub `c0969e22` (`07a67a43e`).
- **Linux, steps 0–3:** read in the published `:latest-rocm` on 2026-10-12 (`56b37bc99`).
- **The HIP/MSVC `<cmath>` overlay is retired** (`c5466f587`): TheRock's clang ships as AMD builds it.

The full entry text, steps 0–6, stays in git: `BACKLOG.md` at `67f0c0f34`.

## 2026-12-10 — The self-test fetches a PR's merge ref only while the PR is open

- Runs 48400165498 and 48408456946 (PR #621) failed in `clone-into-short-path (exclusion logic)`: `refs/pull/621/merge` is removed once a PR closes or merges, so the by-name fetch exited 128. A `pull request state` step now reads the PR. The by-name clone and its shape check run only while the PR is `open`; otherwise a notice says they were skipped.
- `linux-clone` takes `pull-requests: read`; the top-level block stays `contents: read`. `.github/actions/README.md` says when the by-name fetch runs. `docs/scripts/doc-prose.census` is lowered to match (`verify_doc_prose.py --write`).

## 2026-12-10 — renovate-npm pins css-what 8.1.0 (Dependabot #24–#26)

- The three moderate `css-what` alerts sit in `renovate-npm`'s lock: `node-html-parser` 9.0.7 → `css-select` 5.2.2 → `css-what` 6.2.2. An override takes `css-what` to 8.1.0.
- Remove the override when `node-html-parser` moves to `css-select` 7.

## 2026-12-10 — CON264 closes on the x86-64-v3 state, without its before and after numbers

Owner decision 2026-12-10: the item closes on the state it has. The chain built the baseline on 2026-11-27, and the runtime smoke of `:latest` passes its x86-64-v3 facts. The before and after numbers are not taken. Not covered: clang's default and Rust; Windows is CON265.
>
## 2026-12-10 — `:latest` keeps no `/opt/android` on arm64 or riscv64 (CON342)

Owner decision 2026-12-09: the directory goes on arm64 and riscv64 too. `prune-host-payload.sh` removes `/opt/android` there, where it used to keep the marker. The readers already take a missing directory as payload-off (`smoke-runtime-image.sh`, `runtime-consumer-contract.sh`). amd64 is unchanged. Proof: the next arm64 and riscv64 chain, with `:latest` checked for no `/opt/android`.

## 2026-12-09 — The host cleanup is the full set on every lane

- Owner decision ("immer voll"): `prepare-linux-ci-host` defaults `free-disk-space` to `'true'`, was `'fast'`.
  `'fast'` stays for a probe that measures the quick tier; `ci-host-speed-probe.yml` keeps it. The
  `fast-floor-gb` escalation still applies to a `'fast'` caller.
- `python-ci-linux.yml` passed `'fast'` on every row but riscv64 and GPU hosts. `container-ci-riscv64.yml` and
  `riscv64-sysroot-probe.yml` passed it outside export mode. All three now pass `'true'`.
- x64 runners already took the full set, since they start below the 100 GB floor. The change is for arm64: 99.1 GB
  free after the pull against 93.3 GB under the fast tier (run 41715667182).

## 2026-12-09 — `prepare-linux-ci-host` cleans up before its free-disk check and the pull

- Owner decision (option A): the disk cleanup runs first, then the `min-free-gb` check, then the background
  pull, which now overlaps only the checkout. The 110 GB default is unchanged.
- The refusal left `select-disk-cleanup.sh`, which only picks the mode now. `check-disk-floor.sh` refuses after
  the cleanup, in every `free-disk-space` mode, with the same `runner-disk-refusal` title and exit 3, so
  `retry-disk-refusal` reads it unchanged. Both share `disk-floor-lib.sh`. On the public runner the refusal
  fired at 87 GB free, before the cleanup that could lift it.
- The full cleanup takes `docker-images: true`, which runs `docker image prune --all` before the pull. The fast
  cleanup keeps its settings.
- Suites green in the family image: `test-select-disk-cleanup` (29), `test-check-disk-floor` (10, new),
  `test-retry-disk-refusal` (16), `test-prepare-linux-pull` (11). Not proven: the GitHub runner's behaviour, and
  how much later a job starts, until a CI run measures it. The mutation gate bites the 13 entries this change
  adds or moves. Gates green: doc prose, doc links, doc dupes, code dupes, readme length, gate registry. Not
  run here: workflow lint, because actionlint is not in the family image.
## 2026-12-09 — The DL3022 ignore for the engine store COPY (develop red, preflight)

- `linux/Dockerfile.package` puts `# hadolint ignore=DL3022` above the `FLUTTER_ENGINE_FROM` COPY: the stage is an ARG, which hadolint cannot resolve (its default, `flutter-engine-none`, is defined above). A comment only, so the build is unchanged; `dockerfile-lint` passes.
- The reviewed-bytes pin for `linux/Dockerfile.package` in `linux/scripts/local-proof/gpu_source_profile.py` follows the change; the owner approved the new value on 2026-12-09.

## 2026-12-09 — The reviewed hash of `Dockerfile.package` follows the Android add-on (CON342)

- `Dockerfile.package` lost its Android block when the stack moved to `:latest-android`. The reviewed-bytes table in
  `gpu_source_profile.py` takes the new hash, so `test-gpu-source-profile.sh` is green on develop again.

## 2026-12-09 — The preflight and mutation jobs run under the pinned Python (follow-up to #651)

- `linux-x64.yml` sets up the `versions.env` Python with `actions/setup-python` in its preflight and mutation jobs, as `mutation-gates.yml` does. `preflight.sh` accepts only that minor, and the runner image has none on `PATH`, so after #651 merged every mutation shard and the preflight step stopped with "no working Python found".

## 2026-12-09 — CON256 (k): the AMD module's empty RUNPATH entry is fixed in the plugin build

- `35-build-migraphx-plugin-ep.sh` configures the MIGraphX plugin with `CMAKE_BUILD_WITH_INSTALL_RPATH=ON` and `CMAKE_INSTALL_RPATH_USE_LINK_PATH=ON`. CMake no longer pads the build-tree RUNPATH with an empty entry, which glibc reads as the current directory; the same directories stay.
- Proved on a fixture through the script's real `mgxep_compile` in the family image, with CMake 4.4.5 (the image) and 4.5.1 (the pin): the unmodified step ends its RUNPATH with `:`, the fixed step does not. `test-migraphx-plugin-ep.sh` asserts the flags and the RUNPATH and goes red on the old script.
- Not proved: a ROCm build and the chain. The next `:latest-rocm` module's RUNPATH is the proof, and CON256 stays open for it.

## 2026-12-09 — libsecret-1.so.0 ships with the Flet client (CON104)

- `python-app-bundle.sh` copies the image's `libsecret-1.so.0` into `runtime/lib` before the ELF closure, beside the GTK libraries. No bundled ELF NEEDs it, so the closure would never copy it. The closure adds what it needs: `libgcrypt.so.20` and `libgpg-error.so.0`. Its copies row joins `closure-copies.tsv` after the closure, so `gtk-runtime.py` stages its LGPL-2.1 text, as for GTK. The launchers set no library path for it.
- `test-python-app-flet-client.sh` (71 assertions, was 61): the staging runs before the closure and its row after it, before the GTK runtime stage. The function copies a fixture byte for byte and refuses a directory without the library. `test-gtk-runtime.sh` (54, was 48): a libsecret row gets its LGPL-2.1 text, and a bundle without the row gets none.
- Checked on this host with the real `elf-closure.sh --copies`, `gtk-runtime.py` stage and verify: 13 libraries beside libsecret, notice rows for libsecret-1-0, libgcrypt20 and libgpg-error0, verify passes. `readelf` and `ldd` resolve libsecret's non-base libraries from the bundle.
- Not proven: the closure inside a built image, the deb's `Depends`, and a launch of the Flet client with libsecret present.

## 2026-12-09 — A RUN with an unreachable S3 level fails

- A RUN whose secret configures the S3 level now fails at its drain when the endpoint takes no TCP connection. It used to build on disk alone. The owner chose the failure, the same rule the host already follows.
- The `off` state is gone; the server start records `degraded <reason>`. `KATAGLYPHIS_SCCACHE_S3=off` on the host stays the only opt-out.
- The readiness case that expected a disk-only start now runs against a listening endpoint. The S3-level suite proves the failed drain, and the mutant `lib.sccache-s3-unreachable-fails-the-run` replaces the old decision mutant.

## 2026-12-09 — CON198: the Linux GStreamer tensor-inference assessment

- `docs/gstreamer-tensor-inference.md` records which inference elements the Linux images carry, what the CPU smoke proves, the GPU route, what is missing and the options. Nothing is installed and no image changed.
- Upstream NNStreamer's ONNX Runtime `tensor_filter` backend is CPU-only. The pinned GStreamer 1.29.2 has no GPU provider on `onnxinference`: the `hip`, `migraphx` and `dml` values exist only on GStreamer main.
- Choosing an integration stays open with the consumer and the owner.

## 2026-12-09 — The ACL commit pin, the beeware digests, the Python-pin mutants, and the closure rule

- The Arm Compute Library checkout is pinned to the commit behind its tag. `ACL_COMMIT` sits beside `ACL_VERSION`, the build refuses any other commit, and the `acl-pin` gate checks the wiring.
- The fifteen beeware source-dep assets for our Android CPython are pinned by digest (`CPYTHON_ANDROID_DEP_*`). Five licences join the table, and 0BSD gets an empty obligation set, as `blessing` has.
- Three mutants guard the Python pins: the WebDAV type gate, the static Python gate and the report's uv count. Each one turns its suite red.
- The consumer contract calls Flet's 3.14.10 a transition, not an exception: it moves to the `versions.env` Python with our own build.
- Every whole-directory bind mount is named per entry in `build-cache-tiers.md` § 1, and a new one needs a row there.
- The S3 check has one opt-out on both lanes, `KATAGLYPHIS_SCCACHE_S3=off` on the host. `KATAGLYPHIS_SCCACHE_S3_ENFORCE` is retired: a failed S3 level fails the RUN on Linux and Windows alike, and Windows gains the off switch it lacked.
- The retired name leaves the Windows RUN secrets and its mount from 16 Dockerfile RUNs, so the next Windows build re-keys those RUNs once.
- The opt-out guards are retargeted to the code that replaces it, and the guards of the removed code are retired. `lib.sccache-s3-check-no-former-opt-out` and `sccache.s3-no-enforce-secret` are new.
- The sha256 rule in `AGENTS.md` names a second exception: a git source pinned by its full commit, as `ACL_COMMIT` is. The riscv64 Flutter engine stays the other.

## 2026-12-09 — The GPU pins, the header-discovery locale, the CON263 load limit, and a lint fix

- CON307: `normalize-ort-run-paths.sh` is the packaging pass that drops the empty run path entries of ORT's libraries once, as the last RUN of `Dockerfile.torch`'s final stage (owner decision of 2026-12-09). Local proof on copies of the amd64 `:latest`: the run-path gate fails 2 (the GenAI copies) instead of 6. The chain proof and the G1 stamp decision stay open (BACKLOG CON307).

- The gate scripts take the Python minor from `versions.env` (`PYTHON_VERSION`) and name no other: `preflight.sh` refuses an older interpreter instead of falling back to it, and the quality environment syncs to the pin.
- The pin change had left two preflight suites red: `test-python-ci-defaults.sh` extracted the old block, and `cross-build-verification.md` cited its old lines. Both follow the new block now (`preflight.sh:30-51`).
- The repair pins for `Dockerfile.amd` and `Dockerfile.package` follow the CON256 change, as the owner approved. The gpu-source-profile suites and their 17 mutants pass.
- The type-check gates take their Python minor from versions.env: the quality report, the WebDAV gate and the python-static fixtures. The WebDAV suite proves the flag comes from the file.
- The type-check gate is clean on the 3.15 target: the flet mirror's handler and entry point are annotated, the engine-pin resolver narrows before it calls `_var`, and the WebGPU runtime test casts its loaders, since the 3.15 stubs drop `load_module`. The gate had been red since CON70's commits.
- The cap of the shared S3 level (`CAP_GB`) goes from 100 to 300 GiB, with the bucket quota at 310 GiB and the layout capacity above it. The VPS has about 130 GB free, so the free-space floor (`MIN_FREE_GB` 25) bounds the bucket before the cap does. Owner step on the VPS: [README § 4](linux/sccache-s3/README.md#4-the-size-cap).
- The ORT Web probe asks `requestAdapter()` a second time when the first call finds no adapter. A fresh page's first call answers `null`, which sent the host to the CPU. `test-ort-web-loader-chrome.sh` went from 6 of 29 assertions failing to 29 of 29 on the host.
- `test-header-discovery.sh` pins `LC_ALL=C` (C collation), so its golden receipts hold under any locale (`1d6fd7ebb`).
- The secret scan without network, per image arch: [`docs/gitleaks-offline-evaluation.md`](docs/gitleaks-offline-evaluation.md) (CON222). riscv64 has no gitleaks and no pinned asset, so `lint-secrets.sh` refuses to run there; the contract line that said it bootstraps online is corrected.
- The five backend repair pins in `gpu_source_profile.py` match the live bytes, and their production-hash test binds each pin to its file (`c137bb9c6`).
- `bench-torch-cpu.py` refuses a 1-minute load above 1.0; it was 0.5. Its guard test asserts the ceiling (`2b7c04a41`).
- `gpu_source_profile_tests.py` drops the `json` import that ruff F401 flagged on develop (`f7df03ece`).
- The runtime smoke refuses a shared `libllguidance*` in the GenAI install: `check_genai_llguidance_absent` (`check-ort-runtime.sh`) runs after the run-path check, and `test-genai-llguidance-absent.sh` covers it. A chain build proves the shipped install (CON328).

- CON265: GenAI's llguidance crates take the Windows x64 Rust floor (`-C target-cpu=x86-64-v3` through the target-scoped `CARGO_TARGET_X86_64_PC_WINDOWS_MSVC_RUSTFLAGS`), as gst-plugins-rs does. Not built.
- CON265: LiteRT-LM's Rust crates take the amd64 floor through rules_rust's `--@rules_rust//rust/settings:extra_rustc_flag=-Ctarget-cpu=x86-64-v3` in the target configuration (owner decision 2026-12-09). Not built.
- CON229: the gst-plugins-rs cargo build takes the cache wrapper (`RUSTC_WRAPPER`, `CARGO_INCREMENTAL=0`) with the real clang-cl in CC and CXX, as the other Rust builds do (owner decision 2026-12-09). The cdylibs stay uncached. Not built.
- `test-python-types.sh` keeps its own persistent `UV_CACHE_DIR`. The mutation runner gives each run an empty `XDG_CACHE_HOME`, so every run re-downloaded the locked quality environment from PyPI (a port wait), and the shared `~/.cache/uv` lock held by other uv users stalled runs on a loaded host (CON347).
- The validation rule: checks run in the family image or on this host before a GitHub runner is
  awaited. AGENTS.md § Validation states it; docs/consumer-image-contract.md § Run it locally first gives the mechanism.
- TVM's cross sysconfig export uses the wheelhouse's copy-and-synthesise helper, `cross_target_sysconfig_export`, in its own dir under `tvm_dir`; the staged stdlib no longer shadows the pinned interpreter's on `PYTHONPATH` (CON146).

- CON194, local proof in the family images, no source change: the two CON194 suites pass in `:latest`, and
  `python-relocate.py scrub` on a copy of a real uv-managed python-build-standalone 3.15.2 tree drops
  `/tools/deps/lib` from both TCL libraries. The fresh-bundle proof waits for the next image rebuild.

- CON187: the shared resolver starts no sccache server under `SCCACHE_DISABLE=1`: `compiler_cache_sccache_ready` and
  `setup_sccache` return before `--start-server`. `test-compiler-cache-launcher.sh` pins both, and two of its cases fail
  with the guards removed. The launcher, resolver, drain and capture suites pass as root and uid 1001 in the family
  image. The GPU-digest proof stays open for the next chain.
- A host with the shared S3 file builds only with its S3 level. The build polls the endpoint every 5 s for `KATAGLYPHIS_SCCACHE_S3_HOST_WAIT` (120 s by default), then stops and names the host:port and the opt-out `KATAGLYPHIS_SCCACHE_S3=off`; a file with a bad mode or a missing name stops it too. A probe in a RUN starts its server through the S3-aware start, and `PROBE_STRICT=1` fails unless its S3 verdict is ok.
- The `LD_LIBRARY_PATH` lines in `Dockerfile.amd`, `Dockerfile.nvidia` and `Dockerfile.package` add their separating colon only when the inherited value is set. An empty entry means the working directory to `ld.so`, so it must never appear (CON256).
- `build_python.sh` restores the compiler in the CPython sysconfig after `make altinstall`, and fails the native build when a cache launcher name survives there (`sysconfig-scrub.sh`). A host build with `CC='sccache gcc'` had named the launcher in the sysconfig module, its JSON twin and the config Makefile.
