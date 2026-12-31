<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Linux and cross-lane failures

Part of [Failure modes](failure-modes.md): the Linux and cross-lane notes.

## Linux and cross-lane

### Segfault in `llvm::AArch64::resolveCPUAlias` during `import tvm`

**Symptom.** The ROCm runtime smoke `app wheel smoke FAILED`; `python -m orchestrant.smoke`
exits 139 after `rocSHMEM Could not open libnuma`, with `tvm::TargetTag::AddTag` →
`llvm::AArch64::resolveCPUAlias` → `__strlen_evex` on the stack. It fails in about two of three
runs, so one green runtime proves nothing.

**Cause.** Torch-ROCm loads `_rocm_sdk_core/lib/llvm/lib/libLLVM.so.23.0git` process-wide.
`LD_DEBUG=bindings` showed 117 references inside our `libLLVM.so.23.1`, which TVM linked,
bound to that copy; TVM then read ROCm's CPU tables.

**Fix.** TVM links a private static LLVM
([`linux-cross-builds.md`](linux-cross-builds.md#tvm-links-a-private-static-llvm)).

### Container preflight reports groups surviving KILL with only zombies

**Symptom.** `ordered job process -<pgid> did not disappear after KILL`, while the group's
remaining members have state `Z` and PPID1. The complete source check cannot pass cleanup.

**Cause.** The container starts a timeout wrapper as PID1 without an orphan reaper. Killed
grandchildren become adopted zombies; signals cannot remove them, so `kill -0` still sees the
group. In the observed local run, 1,482 adopted zombies kept 250 failed-cleanup groups visible.

**Fix.** Keep the logs, stop only the owned unit, and replay the frozen source with the
engine's `--init`; nerdctl needs host `tini` on PATH. Never weaken the group-disappearance
check. The transport regression checks the init argument, not the engine's reaper.

### Isolated preflight cannot write its report bind

**Symptom.** The nonroot worker cannot write `/evidence`; `os.access` at its actual UID returns
false, and only the root-written prerequisite file appears. Partial stdout is insufficient evidence.

**Cause.** A reconstructed engine invocation omitted the canonical runner's temporary report
permission. Rootless container UID1000 differs from the host bind owner, even with matching names.

**Fix.** Preserve the failed attempt, then invoke `run-isolated-preflight.py` directly. Its report
bind is writable before launch and restored to0755 after cleanup. The explicit-image and retained
SDK-cache options keep reuse inside this path. The engine fixture rejects a non-writable report
bind; it does not model every host ACL or replace checking the real worker's write access.

### PowerShell mutation baseline aborts with a truncated assembly identity

A previously green, unmodified suite may exit 134 at PowerShell startup with
`System.IO.FileLoadException`, while the same direct command passes. Parallel Unix processes can
share a corrupt .NET startup profile; see [the evidence, scope and permanent cache guard](gate-operations.md#preserved-local-proof-workflows).
Preserve the failed output and profile if present. Use the versioned mutation runner's per-command
XDG cache isolation and repeat the complete proof from a new committed snapshot. A direct replay
or targeted pass does not convert the failed full run into a pass.

### Interrupted test run leaves a child alive

**Symptom.** `an interrupted run left its suite's child running`, or the
`script-tests.reap-on-interrupt` mutation reports a failing unmutated baseline.

**Cause.** A suite could publish its own child PID before the scheduler recorded
its process group. An interrupt in that window missed the worker. Competing
shutdown paths can also interrupt a nested runner's exit cleanup.

**Fix.** Use the scheduler's registered-worker startup gate and owned cleanup
path. Reproduce with `test-run-tests-reaping.sh`; its publication barrier exposes
the race without relying on machine load. Keep the child-death assertions and
verify nested runners as well as the outer job.

If the suite passes in preflight but a mutation baseline times out, look for a child
holding the transport's stdout or stderr pipe, or a supervisor alive beside an
`ordered-jobs.*/*.timeout` marker. `test-mutation-pipe-reaping.sh` and
`test-ordered-jobs-watchdog-fds.sh` cover both; the cleanup rules are in
[parallel gate workers](gate-operations.md#the-gates-run-side-by-side).

### A reaping fixture's runner tree lives on under PID 1

**Symptom.** `ps -u $USER -o pid,ppid,args | awk '$2==1'` lists
`<TMPDIR>/tmp.X/tmp.Y/tests/run-tests.sh` above `test-e-nested.sh` and
`nested/tests/run-tests.sh`, hours after a preflight, hook or mutation run.

**Cause.** `test-run-tests-reaping.sh` starts its fixture runners with `setsid`,
outside every group its own runner kills. A mutant of the fixture's reaping
(`ordered-jobs.reap-job-group`) leaves the fixture's per-suite group alive. A failed
`_require_*` check calls `t_summary`, which deletes the private `TMPDIR` and with
it the `*.pid` and `*.group` records the EXIT trap reads.

**Fix.** The suite keeps each runner's session in memory; its EXIT trap's
`t_kill_sessions` kills every group left in one. Its
last case breaks a runner on purpose and asserts that the session is empty. A
SIGKILL of the suite still skips the trap.

### `ld.lld: ... /usr/local/lib/libpython3.15.so is incompatible with elf64-littleriscv`

**Symptom.** The libcamera `_libcamera.so` link names the build host's x86-64 libpython.

**Cause.** pkg-config searches `PKG_CONFIG_PATH` before the cross file's `pkg_config_libdir`. The media stage's `PKG_CONFIG_PATH` names the build host's `/usr/local/lib/pkgconfig`, so its amd64 `python-3.15.pc` wins. It names libpython only while [`LIBPYTHON` leaks](#could-not-run-sizeof-test-binary), but its headers are always amd64's.

**Fix.** `cross_prepend_target_python_pkg_config_path` puts the target's pkg-config dir first; the libcamera step also fails before Meson when no target Python is ready. See [shared-script-libraries.md § Shared cross-Python path lookup](shared-script-libraries.md#shared-cross-python-path-lookup).

### `libxml2.so: error adding symbols: file in wrong format` in the arm64 LLVM link

**Symptom.** Without the pin: the arm64 cross LLVM build fails at `lib/liblldb.so`, and the install step then reports `file INSTALL cannot find` for `libLLVMTableGen.a`. With the pin: `no target libxml2 at /usr/lib/aarch64-linux-gnu/libxml2.so`, when the arm64 `libxml2-dev` install failed.

**Cause.** The arm64 `libxml2-dev` install failed, so no arm64 `libxml2.so` existed. `FindLibXml2` then fell back to the build host's x86-64 copy, and the link line named it.

**Fix.** `_llvm_cross_libxml2_cmake_args` in `linux/scripts/02-toolchain/llvm-cross.sh` pins `LIBXML2_LIBRARY` and `LIBXML2_INCLUDE_DIR` to the target triplet's copy. CMake keeps a pre-set `LIBXML2_LIBRARY` and skips its search. A missing target copy stops the build.

### `libxml2-dev:arm64 : Depends: liblzma-dev:arm64 but it is not going to be installed`

**Symptom.** `install_target_packages` reports `zlib1g-dev:arm64`, `libzstd-dev:arm64` and `libxml2-dev:arm64` as missing. apt lists `libgcc-s1:arm64` as available only in `16-20260322-1ubuntu1.1` and `16-20260322-1ubuntu1`.

**Cause.** The arm64 `resolute-security` index publishes `libgcc-s1` `16-20260322-1ubuntu1.1`. The amd64 index does not, and the host keeps `16-20260322-1ubuntu1`. `Multi-Arch: same` requires equal versions, so apt cannot install the arm64 copy next to the amd64 one.

**Fix.** `cross_pin_foreign_libgcc` in `linux/scripts/01-core/cross-apt.sh` pins each installed foreign `libgcc-s1`, and the target's, with its `gcc-N-base`, to the newer of the host's installed and candidate `libgcc-s1`. It runs before each target install, and `install_host_packages` runs it before each host install in a cross build. A pin whose version the foreign index lacks stops the stage with that message.

### `Breaks: libgcc-s1 (!= …)` in the riscv64 media stage

**Symptom.** The riscv64 media stage stops in the onnxruntime `--step cpu` step with `E: Unable to satisfy dependencies`. The solver reports `libgcc-s1:riscv64 : Breaks: libgcc-s1 (!= 16-20260322-1ubuntu1) but 16-20260322-1ubuntu1.1 is to be installed`.

**Cause.** The media stage's apt update gave the amd64 host `libgcc-s1` `16-20260322-1ubuntu1.1`. The riscv64 copy, installed earlier, stays at `16-20260322-1ubuntu1`, because the riscv64 `resolute-security` index has no `libgcc-s1` yet. `Multi-Arch: same` forbids the pair, so no host install that needs 1.1 can run.

**Fix.** `cross_pin_foreign_libgcc` takes the newest host version that every foreign index offers. While one lags, it moves the host's packages of the gcc source down to the newest version every index has and holds them there with `/etc/apt/preferences.d/000-cross-gcc-multiarch.pref` (`Package: src:gcc-16`) and says so on stderr. So no host install moves gcc past the foreign copies. Once every index offers the candidate, the next pin follows it and removes the file. Check the index with `curl -s http://ports.ubuntu.com/ubuntu-ports/dists/resolute-security/main/binary-riscv64/Packages.gz | gunzip | grep -A8 '^Package: libgcc-s1$'`. The pin reads the index of every installed arch. A target switch prunes the sources of the arch before it, so the pin first restores them with `cross_ensure_installed_foreign_arch_sources` and runs `apt-get update`. CPython cross staging has the same trap one layer later: the restored file outlives the wiped lists, so `_python_cross_target_apt_index` checks for the arch's index, not the file. A stage that resets apt must keep the hold file too: Dockerfile.media's reset deletes every other preference, but not `000-cross-gcc-multiarch.pref`.

### `exec format error` on a foreign-arch build

**Symptom.** `exec format error`

**Cause.** QEMU/binfmt not registered after host reboot

**Fix.** `linux/scripts/setup-rootless-binfmt.sh` — NOT the tonistiigi container: that installs into the wrong namespace under rootless nerdctl (see *Host prerequisite: QEMU/binfmt* in `docs/linux-cross-builds.md`)

### Flutter cannot extract the Gradle wrapper in the package stage

**Symptom.** `install-flet-client.sh` stops with `tar: gradle/wrapper: Cannot change ownership to uid 397546` and `Flutter could not download and/or extract ... gradle-wrapper.tgz`.

**Cause.** Flutter runs as root, so GNU tar restores the archive's owner ids, which rootless BuildKit cannot map.

**Fix.** `fc_flutter` runs Flutter with `TAR_OPTIONS=--no-same-owner`; `test-flet-client.sh` checks every call.

### `no space left on device`

**Symptom.** `no space left on device`

**Cause.** Disk full from cached images/artifacts

**Fix.** Use the [authorized cleanup controller](linux-host-setup.md#b7-reclaiming-disk-without-losing-the-compile-caches) and keep compiler/source cache mounts, required images and, during a live build, 100 GB of regular layers. Specific obsolete published local images require an idle engine and fresh immutable registry/config verification; never use broad system/builder prune. Otherwise keep the failed run and the measured gap. The ROCm runtime needs at least 300 GiB before output or alias allocation; a parent plan may need more, never less. Smoke/wrapper overlap multiplies context storage; the [serial host option](local-proof-workflows.md#ordinary-local-runtime) runs the smoke first, gates intact.

### `No space left on device` in a Windows RUN while the host has space

**Symptom.** A Windows BuildKit step fails with `No space left on device` or
`There is not enough space on the disk`, and the driver's resource summary shows
tens of GB free on the build drive.

**Cause.** The RUN's own sandbox of about 20 GB is full, not the host disk.

**Fix.** Move the step's large tree onto a cache mount, as IREE's build tree is:
[`windows-build-resources.md` § The 20 GB RUN scratch](windows-build-resources.md#the-20-gb-run-scratch).

### A build that only read a cache mount leaves it empty

**Symptom.** A filled `sccache-<arch>` mount is empty after a build that read it.

**Cause.** The build passed `--no-cache`.

**Fix.** A per-run `FRESH_RUN_ID` ([why](build-cache-tiers.md#the-no-cache-flag-empties-cache-mounts)).

### Stale downstream images

**Symptom.** Stale downstream images

**Cause.** Base image rebuilt but downstream not refreshed

**Fix.** Use `--verify-chain` or rebuild from replaced stage

### `no active session` / `grpc: the client connection is closing` mid-chain

**Symptom.** `no active session` / `grpc: the client connection is closing` / `DeadlineExceeded` mid-chain (cache reads, layer export, pushes)

**Cause.** buildkitd session rot after ~1-2 h of parallel load (BKD1, bit 6×)

**Fix.** Let the worker retries absorb one-offs; on a repeat: stop chain → `systemctl --user restart buildkit.service` → relaunch (cache mounts provably survive; builds fast-forward)

### `no buildkit host is available` after a WSL distro restart

**Symptom.** After a WSL distro restart, a chain stops with `no buildkit host is available`.

**Cause.** `buildkit.service` is installed but not enabled, so it does not start at boot. The
setup tool enables a unit only if it is healthy 3 s after its first start.

**Fix.** `systemctl --user enable --now buildkit.service`. `install-nerdctl-full.sh` enables it,
and `verify-host-config.sh` fails while it is off
([B3c](linux-host-setup.md#b3c-install-rootless-into-homelocal-no-sudo)).

### A chain in WSL dies at `The system will power off now!`

**Symptom.** A chain started with `run-user-unit.sh` stops mid-stage. The journal shows
`The system will power off now!` soon after the last `wsl.exe` session closed.

**Cause.** WSL's `instanceIdleTimeout` stops an idle distro. Running user units do not count.

**Fix.** Set `instanceIdleTimeout=-1` under `[general]` in `%USERPROFILE%\.wslconfig`. It takes
effect after `wsl --shutdown` or a reboot; until then, keep a `wsl.exe` session open. The
autostart task checks it.

### `registry_pin_ref` fails on a fresh push

**Symptom.** `registry_pin_ref` fails on fresh push

**Cause.** Registry hasn't propagated the new manifest

**Fix.** Now uses `retry()` with 5 attempts; wait a few seconds and retry

### Terminal freeze during a long build

**Symptom.** Terminal freeze during long build

**Cause.** Build output overwhelms terminal

**Fix.** Start it with `linux/scripts/run-user-unit.sh`

### A RUN logs a failure, ends `DONE`, and a later `COPY` reports `"/opt/armnn": not found`

**Cause.** Bash ignores `set -e` in an `&&` member that is not last, so the sccache drain's 0 became the armnn RUN's status.

**Fix.** `;` between the steps; the `run-and-lists` gate holds it ([gate-history.md](gate-history.md#run-and-list-errexit-run-and-lists)).

### Arm NN configure: `source_group missing source group name`

**Cause.** `cmake/Utils.cmake` passes an unquoted group name, empty for `profiling/common/src`; CMake 4.5 rejects it, and no policy restores 4.4's reading.

**Fix.** `patches/armnn/001-quote-source-group-name.patch`, applied by `build-armnn.sh`, quotes it.

### LiteRT configure: `fatal: expected flush after ref listing`

**Symptom.** Every LiteRT/TFLite cmake configure fails cloning eigen; all three android lanes down inside one window

**Cause.** `tools/cmake/modules/eigen.cmake` declares a single `GIT_REPOSITORY` (`gitlab.com/libeigen/eigen`), so a momentary gitlab outage is a total outage

**Fix.** `03-media/build/litert/android/litert-eigen-fetch.sh`, sourced by both LiteRT build scripts, sets two knobs of upstream's `OverridableFetchContent` and keeps upstream's tag:

- `GIT_REPOSITORY_AND_TAG_TO_URL_eigen=ON` turns the clone into an archive download of the *same* commit;
- `<content>_MATCH`/`_REPLACE` rewrite that archive URL. A `;` in the replacement makes it a cmake **list**, which `ExternalProject` downloads "in turn until one succeeds".

The regex yields both URLs, mirror first, and keeps the SHA256 `eigen.cmake` declares. An unmatched URL is left as it is.

### `logging.sh: line NNN: action: unbound variable` instead of the real error

**Symptom.** A stage dies and the log's only diagnostic is
`.../01-core/logging.sh: line 119: action: unbound variable`; the failed command is nowhere.

**Cause.** `_install_trap` defined `on_err` as a nested function that read its
action (`err` or `warn`) from the installer's `local action`, through **dynamic
scope**. An ERR trap fires after the installer returned, so under `set -u` the
handler aborted on its first line. The abort **replaced** the real error, and
the action never ran: `install_err_trap` never exited 1, `install_warn_trap`
never printed.

**Fix.** `on_err` is a top-level function. `_install_trap` bakes the action into
the trap string with `printf -v '%q'` at install time, while `LINENO` and
`BASH_COMMAND` stay escaped and expand when the trap fires
(`test-logging-err-trap.sh`).

### A fault-injection test passes and proves nothing (`grep` is ugrep)

**Symptom.** A regression suite stays green when you break what it guards. Its
fault-injection stub never fires, and a pattern matching nothing looks like a
run with no fault injected.

**Cause.** The pattern began with `--` and was handed to `grep` positionally.
`grep` on this host is **ugrep**, which parses a leading-`--` pattern as a
command-line option instead of as the pattern. Found in
`linux/scripts/tests/test-iree-wheelhouse-stages.sh`, whose header claimed five
`|| return 1` call sites were covered when two were.

**Fix.** Pass the pattern behind `-e`: `grep -qE -e "$pat"`. A test counts only once
it is shown to go red
([`cross-build-verification.md`](cross-build-verification.md#the-linuxscriptstests-suites)).

### Shared harness mutations fail with `xdg-open` on batch fixtures

**Symptom.** The three `lib.harness-lifted-*` mutations fail their unmodified
baseline on Linux. `Harness.Fixtures.Tests.ps1` reports `xdg-open` errors for
`.cmd` files and missing expected native output.

**Cause.** Native batch execution cases were added to a shared harness suite
that Linux mutation jobs also run. PowerShell on Linux cannot execute Windows
batch files, so even an unmodified writer fails those execution assertions.

**Fix.** The shared suite verifies complete ASCII/CRLF bytes, ordering and real
writer mutations. All original native execution assertions remain unchanged in
`Harness.BatchTools.Tests.ps1`, discovered by the Windows runner. The shared
suite passes all 28 cases without skips; its three lifted-fixture mutations still
fail as intended. These Linux proofs do not establish native batch execution.

### Extracted fixture helpers disappear only on the CI runner

**Symptom.** Compiler-verdict and runtime-transport suites pass locally but fail
unmutated in Linux CI, with missing verdict accounting or incomplete probe
results. Mutation jobs correctly reject these failing baselines.

**Cause.** Optional helper discovery used `rg`, which was absent on the runner.
The condition skipped the shared helper definitions after command-not-found;
negative assertions that accepted any nonzero status also treated missing tools
as a successful no-match. A related harness fixture joined Windows relative
paths with .NET `Path.Combine`, which leaves backslashes literal on Linux while
the PowerShell reader normalizes them.

**Fix.** Fixture source discovery and searches use portable grep. Negative probes
require status `1`, so errors and absent commands cannot pass. A restricted-PATH
regression runs all six affected Linux suites without ripgrep and verifies their
full assertion counts. The shared PowerShell file-tree writer uses `Join-Path`;
its unchanged full fixture suite and three lifecycle mutations run on Linux.
These checks prove local fixture portability, not native compiler or Windows
container behavior.

### `GENAI-BIND SKIP` reported green while the native binding is broken

**Symptom.** The runtime-image smoke prints
`GENAI-BIND SKIP: onnxruntime_genai is not installed` and the run stays green —
on an image where that wheel IS installed and only its native library refuses to
load.

**Cause.** The smoke collapsed two unrelated situations into one exit code
(3 = skip): "this arch ships no genai wheel", which is benign and is the
ARCH-PARITY table's business, and "the distribution is installed but importing
it raises", which is a defect. Nothing else in the chain can see the second one:
`smoke-torch-venv.sh`'s `installed_version()` falls back to
`importlib.metadata` when the import raises, so it cheerfully reports the pinned
version of a package that cannot be imported, and the ARCH-PARITY table reads
only dist-info directory names. A riscv64 binding with an unresolved
`__atomic_*` or a missing `NEEDED` would have shipped behind three green gates. The
lane this was found on is written up in
[`gen1-riscv64-genai.md`](gen1-riscv64-genai.md).

**Fix.** Fixed in `smoke_genai_py` (`06-packaging/smoke-common.sh`):
on an import failure the program asks `importlib.metadata` whether the
DISTRIBUTION is present. Present → exit 1 with
`GENAI-BIND FAIL: … is INSTALLED but not importable`, pointing at the `.so`'s
NEEDED/undefined symbols; absent → the SKIP. Transferable form: an exit code
meaning "there was nothing to test" must not be reachable from a state meaning
"the thing under test is broken".

### The documented `GENAI_ALLOW_RISCV64` back-out does not reach the smoke

**Symptom.** A lane toggle is set in `versions.env`, the build honours it, and
the runtime-image smoke still reddens by asserting the component the toggle
switched OFF. Exporting the variable in the host shell before running the smoke
changes nothing.

**Cause.** Two boundaries, and the value crossed neither of them. As far as the
host shell is concerned a `nerdctl run` begins with an empty environment, so
exporting the toggle before the smoke is invisible inside the container. And the
ARG/ENV that carries it is declared on a BUILDER stage, while the final stage of
`Dockerfile.media` descends from a different parent — so the shipped image holds
no copy of it either. The baked `smoke-torch-venv.sh` therefore read the toggle
as unset every time and took its default arm: the escape hatch the docs promised
had never once worked. Depth on this particular toggle:
[`gen1-riscv64-genai.md`](gen1-riscv64-genai.md).

**Fix.** Fixed: `smoke-runtime-image.sh` reads the value host-side
out of `versions.env` (`_rt_versions_env_pin`, empty on a miss = "not asserted")
and forwards it with an explicit `-e` on the `nerdctl run`, so the smoke asserts
the policy the build was configured with. **A new toggle has to be checked on
both hops** — build ARG into the SHIPPED stage, host env into the container —
and a verifier should read a marker the producer actually wrote rather than
re-derive the decision: a producer defaulting `:-false` against a verifier
defaulting `:-true` disagrees in the failing direction.

### An unresolved `NEEDED` in a library that nothing scans

**Symptom.** Nothing at all, which is the point. A shipped `.so` carries a
dependency that cannot be resolved, every gate is green, and the failure surfaces
as an import or `dlopen` error on the target.

**Cause.** `03-media/runtime/validate-media-runtime.sh` hunts unresolved
`NEEDED` entries over `ARTIFACTS` (the gst / libcamera / ffmpeg binaries) plus
the GStreamer plugin directory. Its `LIB_DIRS` sweep is a DIFFERENT check — ELF
**machine** only, and advisory. An install prefix in neither list is scanned by
nobody; `/usr/local/lib/onnxruntime-genai/lib` was in neither before the fix.
The concrete thing that hid behind it: GenAI's CMake, unlike upstream
onnxruntime's, carries no libatomic probe, so a riscv64 build can need
`-latomic` and only say so at load time. That lane:
[`gen1-riscv64-genai.md`](gen1-riscv64-genai.md).

**Fix.** Fixed — the prefix joined `LIB_DIRS` (resolution root plus
the advisory arch sweep) AND its `lib/` is now walked by `scan_plugin_directory`
(misnamed but generic, so it was reused rather than copied), feeding the
existing missing-soname machinery. A `[ -d ]` guard makes it a no-op when the
lane is off.

### A prune step deletes the wheel a later step requires

**Symptom.** Again nothing yet — the step that would have broken was disarmed by
an unrelated accident. `install_project_environment` prunes conflicting wheels
before `build_uv_sync_args` goes looking for the local ones, and one prune glob
matched a wheel the later step requires.

**Cause.** `03-media/runtime/assemble-torch-app.sh`'s
`prune_conflicting_onnx_wheels` carried a `*genai*.whl` glob on its DEFAULT
`ONNX_PACKAGE=onnxruntime` arm. Far too broad: it also names the plain CPU genai
wheel this media lane now produces for every architecture, which the uv-sync
step and the ARCH-PARITY table both rely on being present. Had the deletion
succeeded, the earlier GENAI-DRIFT bug would have returned — absent a local
wheel, the resolver quietly prefers the app lock's PyPI build. It survived only
because `/opt/wheels` happens to be mounted read-only, so the removal errored and
`|| true` discarded that error; flipping the mount to writable would have broken
all three architectures at once. Full narrative:
[`gen1-riscv64-genai.md`](gen1-riscv64-genai.md).

**Fix.** Fixed by narrowing the glob to the GPU-flavoured variants
the arm actually means (`*genai_cuda-*`, `*genai_rocm-*`, `*genai_directml-*`),
beside its `*_gpu-*` / `*_migraphx-*` neighbours.

### The disk guard aims at the wrong number

**Symptom.** The chain prunes at 40G free between stages, reports success, and the
NEXT stage refuses anyway: `[ERROR] runtime lane refused: 56G free, ~120G needed`
(six manual prunes; the Flutter ship build, attempt 1).

**Cause.** Two different numbers. `CROSS_DISK_GUARD_GB` (40) is a floor for *this*
stage; the runtime lane needs the sum of every arch's growth ([`build-cache-tiers.md` § 3.2](build-cache-tiers.md#the-lane-entry-gate-sums-the-arches)), and
`--only runtime` additionally pulls the three `cross-android-<arch>` images
(~40G uncompressed each) as its artifact source. A guard that reclaims to a fixed
floor is therefore satisfied exactly when the lane is not.

**Fix.** `_chain_stage_disk_guard` in `build-cross-chain.sh` reclaims to what
comes *next* (`_chain_runtime_lane_need_gb`), and the launch-time preflight warns
when the run will enter the lane with less than stage cost + lane need.

**When the guard reclaims nothing.** `buildctl du` showing every regular record
`Reclaimable: false` is not a full cache — it is killed chains' leaked *leases*
(351 records / 251 GB pinned, `prune-safe.sh` freed 0). Leases die
with the daemon: `systemctl --user restart buildkit.service` (no build running),
then `PRUNE_KEEP_GB=<N> linux/host-config/prune-safe.sh`. `--keep-storage` bounds
the WHOLE store, and the non-candidates (cache mounts ~166G + `source.local` ~10G)
count toward it; now the script and the chain's fallback add
them, so `<N>` is GB of layer cache, not of the store. Local
`:latest-<arch>` images are re-pullable and not build inputs; `nerdctl rmi`
them last. Restarting the daemon is the BKD1 remedy above wearing a disk costume.

### `BROKEN lib/gst-plugins/libgstnvvideoconvert.so -> libnvbufsurface.so.1.0.0` on the arm64 package stage

The second arm64 package stage of the nvidia chain failed DeepStream's soname
closure with 105 rows and `FOREIGN-TRT … libnvinfer.so.11`. Two causes, both the Jetson route's:
the Jetson `.deb`'s libraries carry no RUNPATH, because L4T puts `/usr/lib/aarch64-linux-gnu/tegra`
on `ld.so.conf`, while the amd64 `.deb`'s carry `RUNPATH=…/deepstream-9.2/lib:/usr/local/cuda/lib64`
and the image keeps DeepStream's lib dir off `ld.so.conf` (`libnvv4l2.so` carries the SONAME
`libv4l2.so.0`); and the cross components linked TensorRT 11, because the sysflags'
`-L/usr/lib/aarch64-linux-gnu` (TensorRT 11's dev links) preceded the SDK's `-L` on the compiler
word. `ds_sbsa_runpaths` now sets the RUNPATH on every file without one and rewrites the bare
`libcufft.so` NEEDED to `libcufft.so.12`; the SDK's `-L` comes first; the three VPI consumers are
excused on arm64 only. A file list from an L4T package is built for an `ld.so.conf` the SBSA image
does not have: check RUNPATHs before trusting the closure.

The third stage left 24 rows, most `-> libnvdsbufferpool.so.1.0.0`, and four elements
(`nvstreammux`, `nvvideoconvert`, `nvmultistreamtiler`, `nvstreamdemux`) reported
`does not register … (got '/nonexistent')`: the SBSA container ships `libnvdsbufferpool.so` under
its bare name, so the staged copy resolved for nothing that NEEDs its SONAME. Three more rows were
bare `libcublas.so`, `libnppial.so` and `libnppist.so`, and four excuses (UCX, Maxine, the bare
bufferpool name) were STALE on a `.deb` that ships none of those files. The stage now copies the
bufferpool under its SONAME, rewrites every bare NEEDED to the target CUDA dev link's SONAME, and
keeps the amd64-only excuses off arm64 (`deepstream.sbsa-bufferpool-soname`,
`deepstream.sbsa-bare-cuda-needs`, `deepstream.sbsa-amd64-excuses`). A plugin whose element
"does not register" with `/nonexistent` as its origin has an unresolved NEEDED; read the closure
rows above it first.

The fourth stage left 15 rows and every element registering: nine were
`libnvdsgst_deepstream_bins.so -> libnvdsgst_<plugin>.so`, its siblings in `gst-plugins/`, which a
RUNPATH naming `lib/` alone cannot reach (the amd64 Makefiles write `-rpath=$ORIGIN:…/lib`); the
other six were still bare `libcufft.so`, `libcublas.so`, `libnppial.so` and `libnppist.so`, because
the staged arm64 runtime holds only cudart's dev link, so the SONAME lookup found nothing to
rewrite to. The RUNPATH now starts with `$ORIGIN`, and the lookup falls back to the host toolkit of
the same CUDA version, whose SONAMEs are the target's (`deepstream.sbsa-origin-runpath`,
`deepstream.sbsa-host-cuda-sonames`). A grep that reads a closure verdict must match `BROKEN`
itself: a filter on `ok` matched `msgbr**ok**er` and hid fourteen of the fifteen rows.

### `no GStreamer plugin directory at /opt/gstreamer/lib/aarch64-linux-gnu/gstreamer-1.0`

The first arm64 package stage of the nvidia chain died in the DeepStream step after
media had passed. `ds_stage_runtime` derived the plugin directory from
`dpkg-architecture -qDEB_HOST_MULTIARCH`, amd64's layout, where the native GStreamer installs
into `lib/x86_64-linux-gnu`. The cross-built arm64 GStreamer installs into `lib/` and has no
triplet directory at all. Both layouts carry the `lib/multiarch` link, which is what the image's
`GST_PLUGIN_PATH` names and the registry scans (`Scanning plugins in:
/opt/gstreamer/lib/multiarch/gstreamer-1.0` in both media logs), so the DeepStream link now lands
there. A plugin path taken from the host's multiarch triplet is an amd64 assumption; take it from
the link or from the installed `.pc`.

### `zconf.h: No such file or directory` in civetweb under the SBSA DeepStream build

**Symptom.** The nvidia chain's arm64 media stage, cross-built on the amd64 host, dies in
the DeepStream RUN: `src/civetweb.c:452:10: fatal error: zconf.h: No such file or directory`,
then `[deepstream] ERROR: civetweb failed`. `zlib.h` was found. The next run, past civetweb,
died in the first component: `cp: cannot create regular file
'/usr/lib/aarch64-linux-gnu/tegra/': Not a directory`.

**Cause.** The source-built cross GCC's sysroot is `/usr/aarch64-linux-gnu`: it searches
`/usr/aarch64-linux-gnu/include` and never `/usr/include` or `/usr/include/aarch64-linux-gnu`,
where apt puts the `:arm64` dev headers (`zlib1g-dev`, `libssl-dev`, ...). The Meson cross
file adds both dirs with `-idirafter` (`cross-meson.sh` says why); DeepStream's Makefile
builds (civetweb, then every component) got no such flag. A first fix put the multiarch dir on
`CPATH`, which the probe in the gpu image showed is not enough: the headers are under
`/usr/include` itself.

The second symptom is the Makefiles' `TARGET_DEVICE=aarch64` branches: they install into and
link against L4T's `/usr/lib/aarch64-linux-gnu/tegra`, which only a Jetson has.
The third: `aarch64-linux-gnu-ld.bfd: cannot find -lcuda` in `nvll_osd`. amd64 finds the
driver stub through `LIBRARY_PATH`, which GCC honours only as a native compiler; the cross
driver needs an explicit `-L` for `<cuda view>/lib64/stubs`.
The fourth: `skipping incompatible dsexample_lib/libdsexample.a` then `cannot find -ldsexample`
in `gst-dsexample`, whose `dsexample_lib/Makefile` spells `gcc` instead of `$(CC)`.
The fifth: `cannot find -lgstnvdsseimeta` in `gst-nvmultistream2`. Nothing builds that
library; the amd64 `.deb` ships it, the Jetson `.deb` and the SBSA container's DeepStream tree do
not, and the container's own `libnvdsgst_multistream.so` needs it from the Tegra dir, so it is the
fourth staged SBSA copy (`DEEPSTREAM_SBSA_LIBGSTNVDSSEIMETA_SHA256`).

**Fix.** `ds_cross_setup` appends `-idirafter /usr/include/<triplet> -idirafter /usr/include
-L/usr/lib/<triplet>` to the cross compiler strings every Makefile build receives
(`DS_CROSS_SYSFLAGS`), `zlib1g-dev` is a named build package, and a failed civetweb prints its
error lines before its tail. Every component make gets `LIB_INSTALL_DIR=<DeepStream lib>/`, and
for the build `/usr/lib/<triplet>/tegra` is a link to that dir, removed before the stage ends
(`ds_link_tegra_dir`), and under cross the components' link flags name the CUDA view's `lib64`
and `lib64/stubs`, and `ds_patch_literal_compiler` swaps that one literal `gcc` for `$(CC)` on the
fetched tree (a moved anchor fails the fetch). `test-deepstream.sh` holds all of it;
`deepstream.cross-multiarch-headers` proves the include pair. Proven in the gpu-arm64 image:
a zlib+OpenSSL probe compiles and links to an AArch64 ELF with exactly these flags.

### The cross-sbsa packages vanish between the repo RUN and the install

**Symptom.** The nvidia chain's arm64 gpu stage, cross-built on the amd64 host
with `CROSS_NVIDIA_SBSA=1` beside the amd64 lane (`--parallel-archs`), logs
`CUDA cross repo enabled for TARGET_ARCH=arm64: ubuntu2604/cross-linux-sbsa` in
its repo RUN and then dies in the next one with
`E: Unable to locate package cuda-cross-sbsa-13-4` for the whole cross set,
while NVIDIA's repo serves every one of them. Alone, the same lane passes.

**Cause.** `/var/lib/apt` is a BuildKit cache mount, and `Dockerfile.nvidia`
keyed it by the BUILD arch alone, so both lanes shared `apt-lib-amd64`. apt's
`update` deletes the list files of sources it is not configured with
(`APT::Get::List-Cleanup`); the amd64 lane's repo RUN ran its update a few
seconds after the arm64 lane's and erased the cross-linux-sbsa list. `sharing=locked`
serialises the RUNs; it does not keep one RUN's lists from the next. The
second half: BuildKit keys a RUN without its cache mounts' contents or ids, so
re-keying the mount alone left the repo RUN `CACHED` and the next RUN with an
EMPTY `/var/lib/apt`, and every package was "unable to locate".

**Fix.** Two: the three apt mounts of `Dockerfile.nvidia` are keyed by the
target too (`apt-lib-${TARGETARCH}-${TARGET_ARCH}`), as every other
Dockerfile's are, and `install-cuda-stack.sh` runs `apt-get update` before its
first install, as `install-tensorrt.sh` already did. `test-cuda-cross-sbsa.sh`
refuses a build-arch-only id and an install without the update;
`cuda-stack.apt-lists-keyed-by-target` and `cuda-stack.installer-refreshes-apt-lists`
prove both. The rule: a RUN that installs packages refreshes the lists itself;
a cache mount carries nothing a RUN may rely on.

### A renamed or dropped distro package kills a stage hours in

**Symptom.** A media or toolchain stage dies hours into a rebuild with
`E: Unable to locate package <name>`, or an `install_target_packages ... || true`
swallows it and the feature vanishes from the shipped image.

**Cause.** Ubuntu renames and drops binary packages between releases, and this
tree pins a rolling one (`UBUNTU_CODENAME` in `versions.env`). 26.04 renamed
`libfreetype6-dev` to `libfreetype-dev`, replaced `libopenexr-3-dev` with
`libopenexr-dev`, and `libvvdec-dev` never existed on ports at all.

**Fix.** `linux/scripts/verify_package_names.py`, wired into `preflight.sh` as
the `pkg-names` check. It extracts every distro package name **`linux/scripts/**`**
asks for and resolves each against the live Ubuntu indices for the pinned codename
(`archive.ubuntu.com` for amd64, `ports.ubuntu.com` for arm64/riscv64) before a build starts.

What it reads, and how a verdict is reached:

- Sources: `install_target_packages` / `install_optional_target_packages` /
  `install_host_packages` / `install_deps_preamble` / `apt_install` call sites,
  bare `apt-get install` lines, `*_packages` and `*_pkgs` array literals,
  `append_unique_packages` / `append_available_packages` in
  `01-core/package-lists.sh`, the `_CPYTHON_EXT_DEV_PKG_TABLE` rows in
  `01-core/cpython-dev-packages.sh`, and the soname map at
  `03-media/runtime/so-package-map.txt`. Names occur one or several per line;
  `--list` prints exactly what was extracted.
- **UNGUARDED** requests FAIL the gate: a missing name aborts the whole apt
  transaction and kills the stage. **GUARDED** ones (`|| true`, a `||`
  fallback chain, a self-filtering helper, an enclosing apt probe) only WARN:
  they cost one apt round-trip per run.
- A name apt can still install through `Provides:` counts as present but is
  reported: a virtual name disappears the next time the provider is renamed.
- Names from a non-Ubuntu repo (NVIDIA/ROCm/TensorRT) are UNVERIFIABLE, never
  dead; that file list lives in the script.
- An array no installer ever consumes is reported as unchecked, not silently
  dropped — that is what keeps sdkmanager component lists out of the verdict.
- **Not covered:** package names written directly in a `Dockerfile` RUN
  (`Dockerfile.toolchain`'s `binutils-dev` is the only one today), and anything
  a script assembles at runtime rather than spelling out.

**Offline is a SKIP, never a pass.** Indices are cached per codename with a
6h TTL (`PKG_NAMES_TTL`, `PKG_NAMES_CACHE_DIR`): ~13s cold, ~1.5s warm. With no
network and no cache the check says so loudly and exits 0; with a stale cache it
verifies anyway and says the cache was stale.

**The transferable lesson.** The gate carries its own extraction self-check —
known package names that MUST be found (a several-per-line array row, a
backslash-continued call, a `package-lists.sh` helper) and decoys that must NOT
be (an sdkmanager component, a table column, a word from an `echo` string). Break
the extractor and the check exits 2 before it ever reports green. A scanner has to
prove it is still scanning.

### apt-get update fails with `Mirror sync in progress?`

**Symptom.** `apt-get update` reports `File has unexpected size`, then `E: Some
index files failed to download`. **Cause.** A mirror mid-sync; `Acquire::Retries`
skips size mismatches. **Fix.** `apt_update_retry` (`01-core/ubuntu-mirror.sh`)
tries five times, 30 to 240 s apart, then fails. The
[`apt-update-retry` gate](shell-and-container-gates.md#apt-update-routing-apt-update-retry)
holds every update under `linux/` to it.

### apt: `libc6:i386` install is unsatisfiable after an archive/ports drift

**Symptom.** The android stage dies a few seconds into the SDK install, on every
arch, with:

```
E: Unable to satisfy dependencies. Reached two conflicting assignments:
   1. libgcc-s1:arm64 is selected for install
   2. libgcc-s1:arm64 Depends libc6:arm64 (>= 2.35)
      but none of the choices are installable:
      - libc6:arm64 is selected for removal because:
        1. libc6:i386=2.43-2ubuntu2.4 is selected for install
        2. libc6:arm64 Breaks libc6:i386 (!= 2.43-2ubuntu2.3)
```

The arch named varies by lane: `arm64` on the riscv64 image, `riscv64` on the
arm64 one, both on amd64.

**Cause.** Two facts combine. The compiler base installs `libc6` for BOTH
foreign arches, but `Dockerfile.media`'s apt reset wipes all sources and writes
only the build host's and the current target's. When archive.ubuntu.com
publishes a libc6 update before ports.ubuntu.com (measured: i386 2.4
on archive, arm64/riscv64 still 2.3 on ports), the freshly installed
`libc6:i386` Breaks the frozen foreign copies — and apt cannot upgrade an arch
it has no source for. The mirrors were back in sync minutes later; the failure
mode is the drift, not the package.

**Fix.** `cross_ensure_installed_foreign_arch_sources`
(`01-core/cross-apt.sh`), called from `android-sdk.sh` before `apt-get update`:
it writes a per-arch ports source for every installed foreign arch that has
none, so apt moves all libc6 arches to the new version together. Guarded by
`test-cross-apt.sh`, including a whole-line wiring check — the first mutation
run showed a substring check over the file still passes with the call deleted,
because the helper's name appears in a comment.

The reverse drift, ports ahead of the archive, reads `libc6:i386 : Depends:
libc-gconv-modules-extra:i386 ... not going to be installed`. The install names
that package itself; apt stays on the older version.

**Retry.** Re-run the stage (`--from-stage android`).

### Windows CPython zlib-ng loses AVX-512 features

**Symptom.** ClangCL reports that zlib-ng intrinsics require `avx512f`, `avx512bw`
or `avx512vl` while compiling CPython in the toolchain stage. The enclosing
`patched-llvm` stage name does not mean LLVM itself failed.

**Cause.** A global `-march=x86-64-v3` takes precedence over the upstream project's
per-file `/arch:AVX512`. Reordering those two switches cannot fix that precedence.

**Fix.** The checked-in CPython props apply the floor immediately before `ClCompile`
using each item's ISA metadata: v3 normally, v4 for existing AVX512 items, with
inherited VNNI/VPCLMUL options. Retain the x64/ClangCL guards; do not remove optimized
files or raise the global baseline. See [Windows x64 ISA floors](amd64-x86-64-v3-baseline.md#windows-x64).
The portable XML-wiring suite and native compiler probe have separate coverage;
full CPython and lane acceptance still require their actual build results.

### A from-source CPython silently drops an extension module

**Symptom.** `import ssl` / `import sqlite3` / `import lzma` raises
`ModuleNotFoundError` inside a shipped image, or an interactive `python3` has no
line editing. The toolchain stage was green: `make -k || true` skips an extension
whose dev header was missing at configure time and says so only in passing.

**Case in point:** `libsqlite3-dev` reached the host closure only through GUI
dev packages, and the cross-target list forgot it.

**One table, two consumers.** `01-core/cpython-dev-packages.sh` holds every row
as `<dev-package> <required|optional> <ext-module>...`, and nothing else may keep
a second list:

| consumer | reads | verdict |
| --- | --- | --- |
| `package-lists.sh base_image_os_packages` | `cpython_ext_dev_packages` | the HOST closure installs the same set |
| `build_python.sh _python_cross_stage_target_dev_pkgs` | `cpython_ext_dev_packages` + `cpython_ext_dev_packages_required` | one atomic apt install, then a per-package `dpkg-query`; a missing REQUIRED package is **fatal** |
| `build_python.sh _python_dynload_audit` | `cpython_ext_modules` | audits each staged `lib-dynload`; a missing `.so` **warns**, on every row |

The class column governs the *package*, not the `.so`. The audit only warns,
because only a cross rebuild can price a fatal row there. The free-threaded trees are the
exception: they ship as the image's runtime interpreter, so a missing `_ssl`,
`_hashlib`, `_sqlite3`, `zlib`, `_bz2`, `_lzma` or `_ctypes` is fatal there
([`consumer-image-contract.md` § The free-threaded Python](consumer-image-contract.md#the-free-threaded-python)).

**The parsing trap.** `build_python.sh` runs under `IFS=$'\n\t'`, where an
unpinned `read` does not split on spaces: a row naming two modules
(`libssl-dev required _ssl _hashlib`) would arrive as one word. Every accessor in
the table file therefore pins `IFS=' '` on its `read`, and
`tests/test-cpython-ext-table.sh` runs `cpython_ext_modules` and
`cpython_ext_dev_packages` under both values of `IFS`.

**What only a real build shows.** Whether `_zstd`, `readline`, `_curses`, `_uuid`
and `_decimal` land in `lib-dynload` on arm64 and riscv64. The toolchain smoke's
own stdlib battery turns a broken interpreter red.

### `Could not run sizeof test binary`

**Symptom.** Meson stops with this error while it configures numpy for the
free-threaded Python. Only riscv64 does. A wheel Meson built with the image's GIL
Python fails outside the image:
`ImportError: libpython3.15.so.1.0: cannot open shared object file`.

**Cause.** CPython's configure links libpython into everything built against it when
`ANDROID_API_LEVEL` is set, and `versions.env` exports it. The loader does not search
`/opt/python-freethreaded/lib`, and Meson's modules look only in the image's `/usr/local/lib`.

**Fix.** `build_python.sh` unsets the name, and its sysconfig gate refuses a
`LIBPYTHON` that is not empty. The torch stage's `free-threaded-sysconfig-tools.py fix`
cures both Pythons of an older toolchain. Their `-embed` files keep the library they need.
Rebuild each wheel whose modules name libpython in `readelf -d`. Never
put the folder on the loader's path for more than the
[seed's uv](riscv64-uv-cache-seed.md#fix): it also holds a `libpython3.so`.

### The delete guard denies its own legitimate work

`.claude/hooks/guard-destructive-deletes.py` matched a delete VERB and a
PROTECTED PATH independently, anywhere in the command. So any command that both
deleted something harmless and merely *mentioned* a system path was denied:

```
rm -rf scratch && cc -o x /opt/gcc-16.2.0/bin/gcc     # denied: "a system directory"
```

The `/opt` here is a compiler, not a delete target. Two earlier variants had the same
shape: `--rm` matching `\brm\b`, and `sed 's/^/  /'` reading as the filesystem root.

<a id="delete-guard-scope"></a>
**The fix.** Split the command on `;`, `&&`, `||`, `|` and newlines, never inside
a quoted span (`_split_outside_quotes`), and run the
protected-path patterns only on the segments that actually carry a delete verb.
A preceding `cd` target is carried into later segments, so `cd /usr && rm -rf *`
still denies — the relative delete cannot escape the directory it was given.

**The transferable lesson.** A guard whose two halves are matched independently
across a whole command is not checking a relationship, it is checking
co-occurrence. Bind the dangerous verb to its own argument. Both
directions are pinned in `test-delete-guard.sh` — widening the scope
back to the whole command turns the allow-cases red, and dropping the `cd`
tracking turns the deny-cases red; the recorded mutation,
`delete-guard.quote-aware-split`, pins the quote-aware split.

### OpenCV: `std::complex` breaks on a shadowed `complex.h`

The riscv64 `opencv-gst` stage dies compiling `modules/core/src/hal_internal.cpp`:

```
error: expected unqualified-id before '_Complex' [-Wtemplate-body]
  540 |     int ldsrc1 = (int)(src1_step / sizeof(std::complex<fptype>));
```

The caret sits on `complex` inside `std::complex`, because `complex` is a macro
by then. `hal_internal.cpp` includes the **C** header at line 50, under
`HAVE_LAPACK`, and `precomp.hpp` has already pulled in `<complex>` — so the class
is declared correctly and only later *uses* of the token expand.

In C++, `<complex.h>` is supposed to reach libstdc++'s wrapper, which includes
glibc's header and then removes the damage:

```c
# include_next <complex.h>
# ifdef _GLIBCXX_COMPLEX
#  undef complex          // <- the guarantee
# endif
```

glibc's own `/usr/include/complex.h` has `#define complex _Complex` with no
`__cplusplus` guard, so whoever wins the lookup decides whether C++ still works.
CMake passes OpenCV `-isystem /usr/include`, and `-isystem` is searched before
the compiler's C++ directories — so glibc's header wins and the `#undef` never
happens. Measured with the riscv64 cross g++:

| flags | `<complex.h>` resolves to | `complex` macro |
| --- | --- | --- |
| none | `…/riscv64-linux-gnu/include/c++/16.2.0/complex.h` | not defined |
| `--sysroot=/ -isystem /usr/include` | `/usr/include/complex.h` | `#define complex _Complex` |

Reproduced in three lines — `#include <complex>`, `#include <complex.h>`, then
one `std::complex<float>` — and it fails on every target compiler once the flag
is present, so this is not architecture-specific in nature.

**The fix.** OpenCV 5.1.0 removed the include (opencv#29455, entry 20 on
[upstreamable-patches.md](upstreamable-patches.md)), so the `-I` shim that once
restored libstdc++'s `#undef` is gone. The shadowed lookup itself is not: nothing
in `hal_internal.cpp` reaches `<complex.h>` any more, and LAPACK's `lapack.h`
takes C++ `<complex>` unless `HAVE_LAPACK_CONFIG_H` is set.

**The guard.** Before a cross configure, `_opencv_assert_no_cxx_complex_h` in
`build-opencv.sh` scans `modules/` and `opencv_contrib/modules/` for an
`#include <complex.h>` in a `.cpp`, `.cc`, `.hpp` or `.h` file and stops the
build on one. `test-opencv-riscv64-seams.sh` proves it. It does not see an
include in `3rdparty/` (C code, which wants the macro), an include reached
through a system header such as a `lapacke_config.h` built with
`HAVE_LAPACK_CONFIG_H`, or a native build.

**Why it surfaced only then.** It was not a regression. The run before never
compiled this file: libcamera failed earlier on an unrelated link error, and
BuildKit builds those stages in parallel, so the whole lane died first.

**Still open:** *which* CMake package contributes `-isystem /usr/include` on
riscv64 and not on the other lanes. `ZLIB_INCLUDE_DIR=/usr/include` is passed on
every cross arch and all three resolve zlib identically, so that alone does not
explain it. Finding the injector would remove the flag at the source.

### A smoke that never passed and always excused itself

`validate-media-runtime.sh` carried a "QEMU Cross-Arch Binary Smoke" that ran
each built binary under qemu-user and, on failure, printed:

```
WARN: /usr/bin/qemu-riscv64 gst-launch-1.0 --help failed
      (may be expected for cross builds without full sysroot)
```

Three things were wrong with it at once, and each alone would have been enough:

- **Both branches were `echo`s.** No counter, no variable, no exit code — there
  was no path from that loop to a failure. The ELF block directly above it does
  it properly: it counts `core_mismatches` and `exit 1`s.
- **The excuse covered every case it could ever see.** The block only ran under
  `cross_build_is_active`, so "may be expected for cross builds" applied to
  100% of its invocations. That is not a diagnosis, it is a blanket.
- **The failure was mechanically guaranteed.** qemu-user needs the target's
  `ld.so` and libraries via `-L` or `QEMU_LD_PREFIX`; neither was passed, and
  `QEMU_LD_PREFIX` appears nowhere in the repo. Every binary died in the dynamic
  loader before `main` — exactly the "full sysroot" the message names, which
  makes it a fixable bug, not an expected condition.

Final score before removal: **7 failures, 0 passes**, across arm64 and riscv64
in one run.

**Removed rather than repaired.** Repairing it needs a multi-hour
media build to prove the sysroot prefix actually works, and shipping an
unproven-but-now-fatal gate is how you lose the next run. Functional coverage
already exists where it belongs: the runtime-image smoke boots the real per-arch
image and gates the manifest on it — that is what caught the riscv64 venv gap
the same day.

**The transferable lesson.** A check whose failure branch is always excused
teaches its readers that WARN lines are noise, which is worse than having no
check: it costs attention on every run and buys nothing. When you find one, the
question is not "how do I make this pass" but "what would it take to make this
able to fail" — and if you cannot answer that today, delete it and say where the
real coverage lives.

---

### A trailing conditional fails the whole script

The runtime build died on amd64 in `setup-torch-venv.sh` with
`exit code: 1` and no error text — the last lines were a healthy
`uv pip install --no-deps ml_dtypes` / `Checked 1 package in 2ms`. The cause was
one line at the END of `reconcile_local_wheels` in `assemble-torch-app.sh`:

```bash
  [ "${have_torch_family}" = "true" ] && _backfill_torch_runtime_deps
}
```

A function returns the status of its last statement. With no local torch wheel
(amd64 and arm64 take torch from `uv sync`) the test is false, so the function
returns `1`, and the caller under `set -euo pipefail` exits silently. Only riscv64,
which has a local torch wheel, would have passed.

Two things let it through:

- **`set -e` is not tripped by the list itself.** `a && b` is exempt from
  `-e`, but its status becomes the function's, and the bare call
  `reconcile_local_wheels` in the caller is not exempt.
- **The characterisation test ran without `set -e` and never looked at `$?`.**
  It pinned the `uv` calls the function makes, and a return status is not a `uv` call.

Fix: an `if ... fi` (or `|| true` when the right-hand side is genuinely
optional). The test harness now runs the function under `set -eu` and asserts
`0` for a non-torch wheel set; against the broken revision that case fails
(`expected '0', got '1'`).

**Where else this hides.** Most functions that end in `cond && cmd` are deliberate
*predicates* (`[ -n "${_t}" ] && [ "${_t}" != "${_b}" ]`) whose callers use them
in `if`/`||`. The bug needs an *action* on the right-hand side and a *bare* call
site under `set -e`. A regex on the function cannot tell them apart, so the gate
`trailing-conditional`
(`linux/scripts/verify_trailing_conditional.py`) flags every function that ends
on a conditional and freezes the reviewed predicates in
`linux/scripts/trailing-conditional.allow`:
[code-quality-tooling.md § Trailing-conditional returns](shell-and-container-gates.md#trailing-conditional-returns-trailing-conditional).
It cannot see call sites, so a function-level test must still assert the exit
status on the "nothing to do" path, not only the calls it makes.

### The copied Rust toolchain is the builder's arch

**Symptom.** The arm64 package stage dies with `exit code: 127` and *no*
`command not found` line — the last output is `Keeping existing
/usr/local/cargo/bin/rustup (rustup toolchain wins over PATH lookup)`. In the shipped arm64 image:

```
$ rustc --version
bash: /usr/local/cargo/bin/rustc: cannot execute: required file not found
$ ls /usr/local/rustup/toolchains
1.98.0-x86_64-unknown-linux-gnu  nightly-2026-06-28-x86_64-unknown-linux-gnu
$ du -sh /usr/local/rustup      # 2.0G
```

**Cause.** `Dockerfile.package` COPYs `/usr/local/{rustup,cargo}` from
`artifact-source`, the **amd64 host** image of the cross chain
(`--platform=${ARTIFACT_PLATFORM}`). Everything else it copies is a *target* tree
(`/opt/gcc-<v>`, `/opt/llvm-target`, `/opt/opencv5`), but the Rust toolchain is the
builder's x86_64 install with `aarch64`/`riscv64gc` *targets* added: right for a
cross-compiler, unrunnable in a native arm64 image. Every arm64/riscv64 runtime image
shipped 2 GB of dead x86_64 binaries ahead of `/usr/bin` on `PATH`, so `cargo` was
broken rather than falling back to Ubuntu's.

**Why nothing caught it.** Three layers, each blind:

- `wire_cargo_symlinks` checked `-x` (true for a foreign ELF) and kept the shims.
- `report_rust_provenance`'s hard gate reads `RUST_VERSION`, which did not reach
  the script at first; it printed `NOTE: RUST_VERSION unset; cannot verify`.
- The runtime smoke's ADV/HAVE table (`_advert_verdicts`) turned an *unreadable*
  actual value into `SKIP`, so `rustc --version` failing under `2>/dev/null` was
  reported as "could not read", not as a mismatch. That arm is fatal now (`UNREAD`); see docs/cross-build-verification.md, gate A.

**Why 127 with no message.** A `rustc --version 2>/dev/null | awk` assignment under `set -e`:
[a packaging script dies with no message](#a-packaging-script-dies-with-no-message).

**Fix.** `setup-package-image.sh` `ensure_native_rust_toolchain` (before
`wire_cargo_symlinks`): if `${RUSTUP_HOME}/toolchains/` holds no
`*-<own triple>` dir, wipe `${RUSTUP_HOME}` and `${CARGO_HOME}` but its `registry`
cache mount, and run the toolchain stage's `install-rust.sh` with
`BUILD_MODE=native` and `RUST_INSTALL_CARGO_C=0`. cargo-c under QEMU would cost an
hour, so `wire_cargo_symlinks` links the `cargo-c` apt package, one minor version
behind the pin. amd64 is a no-op. The native install takes the same pinned stable,
clippy, rustfmt, `wasm32-unknown-unknown` and nightly as amd64. `prune-host-payload.sh`
empties the foreign toolchain in `artifact-source` before the COPY, so the 745 MB
x86_64 layer no longer ships; this function installs over an empty tree ([why](artifact-copy-completeness.md#the-host-payload-stays-with-the-host-that-runs-it)).

**Guards.** `check_rust_toolchain` in `smoke-runtime-image.sh` runs
`rustc --version` in the shipped image, requires the `RUST_VERSION` pin and the
active toolchain's own host triple, and requires `cargo-cbuild`
(`tests/test-runtime-image-gates.sh`). Any *host* tree copied from artifact-source
is the same class, `/opt/flutter` among them
([Bootstrapping Flutter in the package stage](artifact-copy-completeness.md#bootstrapping-flutter-in-the-package-stage)). The
general audit for that class is `check_manifest_tree_arch`: it reads the ELF
machine of everything under every tree in `runtime-artifacts.manifest` and fails
when a foreign image carries builder-arch objects —
docs/artifact-copy-completeness.md#the-shipped-trees-must-carry-the-images-own-arch

---

### A packaging script dies with no message

**Symptom.** A `Dockerfile.package` / `Dockerfile.torch` RUN ends with
`did not complete successfully: exit code: N` and the last line of output is an
ordinary progress line. Nothing names a command, a line, or a reason. Seen
twice in one run: the arm64 package stage (`exit code: 127`,
last line `Keeping existing /usr/local/cargo/bin/rustup`) and the amd64 torch
stage (`exit code: 1`, last line `Checked 1 package in 2ms`).

**Cause.** `set -e` exits silently by design. The three image-side scripts —
`setup-package-image.sh`, `setup-torch-venv.sh`, `assemble-torch-app.sh` — are
several hundred lines of small functions, so the failing command can be any of
them, and the usual suspects say nothing on the way out:

* a command substitution under `pipefail` whose stderr is discarded
  (`_got="$(rustc --version 2>/dev/null | awk …)"` — an unrunnable foreign-arch
  `rustc` produces exit 127 and not one byte of output);
* a helper whose last command is a failed test, which becomes the helper's own
  return value (see *A trailing conditional fails the whole script*);
* any `uv`/`git` call that fails with its diagnostics already consumed.

**Fix.** The three scripts run `set -Eeuo pipefail` and `install_err_trap`
(`01-core/logging.sh`), so a `set -e` death now prints
`[ERROR] Command failed (line N): <the command>` before it exits. `-E` is the
load-bearing flag: without `errtrace` the trap is not inherited by shell
functions, which is where all the work happens. `Dockerfile.torch` COPYs
`logging.sh` into `/opt/scripts/core/` for this.

The probe that produced the arm64 127 also names its own failure now: an
unrunnable `${CARGO_HOME}/bin/rustc` reports `does not execute` and points at
`ensure_native_rust_toolchain`.

**Reading it.** The trap reports the line of the *failing command*, not of the
caller. Match it against the script in the image
(`nerdctl run --rm <image> sed -n '<N>p' /opt/scripts/packaging/<script>`;
`assemble-torch-app.sh` lives in `/opt/scripts/03-media/final/`), because the
line numbers move with every edit to the file.

### A dry-run timer hangs after its command finished

**Symptom.** A runtime dry run prints its build command but a captured-output test
never returns. Mutation baselines reach their timeout even though the graph suite
passes elsewhere.

**Cause.** The timer started a heartbeat even for dry runs. A termination signal
between `sleep ... &` and a separate child-PID assignment could leave the sleep
alive with stdout/stderr inherited. The parent command finished, but its output
pipe remained open until the sleep ended.

**Fix.** Dry runs start no heartbeat. Live heartbeat cleanup uses the shell's
current background PID directly and waits for the child after terminating it.
`test-runtime-heartbeat.sh` injects a signal at the old assignment boundary and
kills its bounded test group on every exit. Graph fixtures isolate their context
cache and use a synthetic immutable parent; no container CLI call is permitted.
These fixtures prove lifecycle and command construction, not image execution.

### A callee invoked in an `if !` condition runs with errexit off

**Symptom.** A multi-hour builder fails, the chain carries on, and the stage
reports success. Nothing in the log says the exit code was thrown away.

**Cause.** Bash suspends `errexit` for the entire **dynamic extent** of a
command used as a condition — the callee's body, and everything it calls. So a
function written to rely on `set -e` for its aborts raises nothing when it is
reached through `if ! f …`, `f && …`, `f || …` or a condition-context
substitution. `gcc.sh` reaches `build_canadian_native_gcc_for` exactly that
way, and inside it the invocation of `build-gcc.sh` was a plain command: its
non-zero exit was discarded, and the missing native GCC only surfaced arches
later.

**Fix.** Inside such a function every failure has to be raised **explicitly**.
Both cross-GCC callers now invoke `_gcc_invoke_cross_builder` with an explicit
`|| die` for builder failure. The launcher retains the builder's exit status;
Canadian compiler variables and configure cache answers remain on that caller.
Installed-tool checks keep their own explicit failures. The Canadian link-probe
skip remains the only opt-in nonfatal path. `test-gcc-errexit-contract.sh` pins
Bash's conditional behavior and the structural fatal guard;
`test-gcc-cross-launch.sh` exercises both callers with fake tools, including a
failed ordinary cross build with stale installed executables. These tests do not
compile GCC or validate real ELF files.

The same rule applies to parallel result collection: `_parallel_arch_collect` is
called through `||`, so it must propagate a failed `parallel_loop_harvest` explicitly.
Worker-pin reads check both `cat` status and a nonempty value before updating parent
pins or built flags. `test-parallel-loop.sh` covers read errors, partial output with
failure and empty files through the real conditional call path.

### A checksum probe that cannot reach the server reads as "nothing to verify"

**Symptom.** The build prints `No sha512.sum found on server; continuing.` and
goes green. The tarball it just unpacked was verified by nothing.

**Cause.** The GCC tarball is fetched **mirror-first** (`ftpmirror`) for speed,
while both proofs — `sha512.sum` and the detached `.sig` — exist only on
`gcc.gnu.org`. Verification was gated on a `wget --spider` probe of that host,
so *any* non-200 answer — outage, 5xx, DNS — took the "the server has no
checksum" branch and returned 0. The one event the mirror exists to survive was
also the event that silently disarmed the integrity check on the mirror's bytes.

**Fix.** In `build-gcc.sh`, an unreachable *or* absent `sha512.sum` now goes
through `_gcc_sha_unverified_or_die`, as does a `sha512.sum` that downloads but
carries no entry for this tarball; a `sha512.sum` that probes but fails to
download was already fatal. The `.sig` path routes through
`_gcc_gpg_require_or_warn`, so `GCC_REQUIRE_GPG=1` makes a missing signature
fatal too. `tests/test-gcc-tarball-verification.sh` extracts the helpers —
`build-gcc.sh` is a top-level script, so they cannot be sourced — and drives
each branch with the probe stubbed.

### A soname with no map entry is resolved by an `apt-cache` prefix guess

**Symptom.** Nothing visible. `validate-media-runtime.sh` reports a missing
soname as resolved, the media runtime installs *a* package, and the wrong (or
wrongly versioned) library ships.

**Cause.** Three hand-maintained truths claim to say which apt package provides
a media runtime library, and only one of them is reachable at build time:

1. the codec-lib baseline in `06-packaging/setup-torch-venv.sh` ::
   `_install_cv2_runtime_apt` — the torch stage's fallback install list when the
   ffmpeg manifest is absent;
2. the SONAME→package map `03-media/runtime/so-package-map.txt`, which
   `validate-media-runtime.sh` uses to resolve a missing soname deterministically;
3. `/opt/ffmpeg/runtime-apt-packages.txt` (`emit_runtime_apt_manifest` in
   `build-ffmpeg.sh`) — the ground truth, which exists only *inside* a built
   image, so no static check can reach it.

Where (2) has no entry, resolution degrades to `dpkg-query` and then to
`apt-cache search "^${base}[0-9]" | head -1` — an arbitrary first hit. And
`known_so_packages_load` is last-wins, so a duplicate soname naming a
*different* package is a silent override rather than an error. A baseline bump
(`libx265-215` → `libx265-2xx`) that forgets the map degrades exactly that one
library to guessing, and says nothing.

**Fix.** `tests/test-codec-so-map-convergence.sh` freezes the statically
checkable convergence of (1) and (2): the map is well-formed
(`SONAME<TAB>package`, `*` family keys allowed), no soname maps to two different
packages, and every versioned runtime lib package hardcoded in the baseline
appears as a mapping target. `KNOWN_UNMAPPED` is a **ratchet**, not an excuse
list — it records the divergence that already existed, because
inventing map entries would mean inventing sonames, and it fails in both
directions so the list can only shrink honestly. Truth (3) stays out of a static
test's reach; that is stated rather than papered over. ONNX Runtime is denied in
code (`ort_is_denied_soname`, `ort-runtime-gate.sh`), so a missing or edited map
cannot reopen the path where the guess pulled a distro
`libonnxruntime1.x`.

### The NVIDIA apt keyring 404s on `ubunturesolute`

**Symptom.** `Dockerfile.nvidia` dies in its first RUN fetching `.../compute/cuda/repos/ubunturesolute/<arch>/cuda-keyring_1.1-1_all.deb` (404).

**Cause.** NVIDIA's repository path is the Ubuntu version digits (`ubuntu2604`), not the codename.

**Fix.** `setup-cuda-repo.sh` builds it from `UBUNTU_VERSION`. A keyring SHA in `versions.env` names one repository's file; move both pins together when the Ubuntu base moves.

### apt `gpgv` exits 111 after a `COPY --link` into `/tmp`

**Symptom.** apt reports `Could not execute 'gpgv' to verify signature` / `repository is not signed` in a stage that verified fine before.

**Cause.** `COPY --link` into `/tmp` resets the directory to 0755 (a plain `COPY` does not). apt's `_apt` user can no longer write its temp files.

**Fix.** Restore `chmod 1777 /tmp` after the copy, as `Dockerfile.nvidia` does; `test-layer-order.sh` asserts that every Dockerfile with a `--link` copy into `/tmp` also runs `chmod 1777 /tmp` (per file; it does not check the order).

### nvcc rejects the image's GCC 16

**Symptom.** `#error -- unsupported GNU version!` from nvcc's `host_config.h`; or, after working around it with `CUDAHOSTCXX=g++-15`, `GLIBCXX_3.4.xx not found` at link time.

**Cause.** nvcc checks the host compiler's version. Pairing CUDA objects built by GCC 15 with a GCC 16 libstdc++ is what produced the `GLIBCXX` errors.

**Fix.** Keep GCC 16 and set `NVCC_PREPEND_FLAGS=-allow-unsupported-compiler` (`Dockerfile.media`, `Dockerfile.package`). Never downgrade the host compiler.

### A CUDA compile is `Killed` though average memory looked fine

**Symptom.** A bare `Killed` in the ONNX Runtime GPU step; the kernel log shows `cicc` at 3-6 GB.

**Cause.** Heavy CUDA translation units are staggered, so the average RSS hides the peak.

**Fix.** `CUDA_MB_PER_CICC` (default 3500) sizes the GPU [job count](build-resource-monitoring.md#the-cuda-steps-job-count) against the peak. Raise it before adding swap.

### GCC 16.2 segfaults in a module unit's constructor over a `std::span` member

**Symptom.** `internal compiler error: Segmentation fault` at the end of a constructor's mem-initializer list
in a C++23 module implementation unit, on x64 and arm64 alike, while clang builds the same tree.

**Cause.** The exported class held two `std::span<const unsigned int>` data members, and the unit imported
modules whose functions take that span type too. Vector members and a `std::span<const Vertex>` member compile;
the two `std::span<const unsigned int>` members alone crash. The reduced and standalone cases are
below.

**Fix.** Hold such a view as a pointer and a count and build the `std::span` in the getter.
To bisect on a small host, build one object with `ninja -j1 <object>` in a container started with
`--memory 4g --memory-swap 4g`, so an overrun kills the container only; a `ulimit -v` cap is no signal, since a
module unit that includes `vulkan.hpp` parses at about 3.3 GB.

**Reproduced in the image, and reduced inside the tree.** The failing CI command for `GltfLoader.cpp` fails the same way under the image's `g++` at the commit before the fix. The fixed tree compiles with the same flags, so it is the control. The reduced case below keeps the real `device` and `model` modules. Its span members are the trigger: pointer members compile.

```cpp
// GltfLoader.ixx, after the module header
import kataglyphis.vulkan.device;
import kataglyphis.vulkan.model;
export namespace Kataglyphis {
class GltfLoader {
  public:
    GltfLoader(std::shared_ptr<VulkanDevice> device, vk::CommandPool command_pool);
    GltfLoader() = default;
    std::shared_ptr<Model> uploadParsed();
  private:
    std::shared_ptr<VulkanDevice> device;
    vk::CommandPool command_pool;
    std::span<const unsigned int> indices;
    std::span<const unsigned int> materialIndex;
};
}
```

```cpp
// GltfLoader.cpp
module kataglyphis.vulkan.gltf_loader;
import kataglyphis.vulkan.device;
import kataglyphis.vulkan.model;
namespace Kataglyphis {
GltfLoader::GltfLoader(std::shared_ptr<VulkanDevice> device, vk::CommandPool command_pool)
  : device(std::move(device)), command_pool(command_pool)
{}
}
```

Compile the interface, then the unit, each with the standard and Vulkan headers in its global module fragment, and with `-std=gnu++23 -O0 -g -fmodules-ts -fno-exceptions -D_GLIBCXX_ASSERTIONS -DSPDLOG_NO_EXCEPTIONS -DVULKAN_HPP_NO_EXCEPTIONS -DVULKAN_HPP_DISPATCH_LOADER_DYNAMIC=1` and the Vulkan and spdlog include paths. The ICE stays with warnings suppressed, with or without `--coverage`, and without the optimisation and hardening flags. The `device` and `model` modules were built with the CI flags. Standalone: the trigger is the span-taking `vertex` functions, reached through `Mesh`. The real `Mesh`, `ObjectDescription` and `Model` class bodies, with stubs for the other modules, reproduce it. A pointer-typed `vertex` does not.

### UBSan calls `_mm_loadl_epi64` misaligned in a GCC module importer

**Symptom.** GCC with `-fsanitize=alignment` reports `load of misaligned address ... for type '__m64_u', which
requires 8 byte alignment` at `emmintrin.h:713`. The load is unaligned by design: nlohmann's `copy_plain_halves`, in
AccelerANTgine's module build.

**Cause.** A GCC bug in C++ modules, not in the headers: `__m64_u` carries `__aligned__(1)`, and the same load passes
in a plain translation unit. The header sits in a module's global module fragment and loads through a non-const
pointer to an `aligned(1)` vector typedef. An importer that inlines that load checks it at 8 bytes. GCC 15.2 and
16.2 both do it. The report below is ready to paste into GCC's Bugzilla (component `c++`, keyword `modules`).

#### GCC Bugzilla report text (CON275)

```text
Summary: [modules] aligned(1) on a vector typedef is lost in an importer: -fsanitize=alignment reports a misaligned load

A function defined in a header in a module's global module fragment loads through a
non-const pointer to a vector typedef with aligned(1). Inlined into an importer, UBSan
checks the load at the vector's natural 8 bytes. The same header used without modules
passes. x86's mmintrin.h has this shape (__m64_u, used by _mm_loadl_epi64), so any
module importer of SSE code under UBSan reports it.

Versions: GCC 16.2.0 (x86_64-pc-linux-gnu, configured --enable-languages=c,c++,fortran
--disable-multilib --enable-checking=release --with-arch=x86-64-v3) and
GCC 15.2.0 (Ubuntu 15.2.0-16ubuntu1).

--- v.h
typedef int v2u __attribute__((vector_size(8), aligned(1)));
inline v2u load(const void *p) { return *(v2u *)p; }

--- m.cc
module;
#include "v.h"
export module m;
export inline int first(const char *p) { return load(p)[0]; }

--- main.cc
import m;
int main() {
  alignas(8) char buf[16] = {};
  return first(buf + 1);
}

--- commands
g++ -std=c++20 -fmodules -fsanitize=alignment -fno-sanitize-recover=all -c m.cc
g++ -std=c++20 -fmodules -fsanitize=alignment -fno-sanitize-recover=all -c main.cc
g++ -fsanitize=alignment -fno-sanitize-recover=all m.o main.o -o a && ./a

Actual:
v.h:2:49: runtime error: load of misaligned address 0x7ffcf11b8421 for type 'v2u',
which requires 8 byte alignment

Expected: no report, since alignof(v2u) is 1. Without modules (main.cc includes v.h and
calls load(buf + 1)[0]) there is none. With `*(const v2u *)p` there is none either.
```

**Fix.** Until GCC fixes it, build the consumer's nlohmann with `JSON_NO_SIMD` under GCC with UBSan
(AccelerANTgine d66ef9d). Or keep `-fsanitize=alignment` off for module importers of SSE code.

### Every ASan GPU test leaks under `setup_loader_term_phys_devs` on a new runner image

**Symptom.** LeakSanitizer fails every Vulkan test of an ASan build on llvmpipe in the Linux image: one direct
leak in a `pthread_once` frame of an `<unknown module>`, under the loader's `setup_loader_term_phys_devs` and
`terminator_EnumeratePhysicalDevices`, plus indirect leaks from that module's threads. BeschleunigerBallett's x64
clang job hit it on a new GitHub `ubuntu-26.04` runner image, with an unchanged container image.

**Cause.** On that runner one of the image's other ICDs finds a DRM node (Mesa's PowerVR ICD stops warning that
it found none), allocates while the loader enumerates devices and keeps it, with its threads' memory, to exit;
the loader has unloaded it by then, so LSan names no module and a module suppression cannot match.

**Fix.** Load lavapipe only in the llvmpipe run: `VK_LOADER_DRIVERS_SELECT='*lvp*'` unless the caller names an ICD
(BeschleunigerBallett's `run-ctest.sh --virtual-display`). A suppression of the loader frame
(`leak:setup_loader_term_phys_devs`) removes only the direct block: the threads' blocks are still reported as
indirect leaks.
The hub's `ctest-run.sh` and `cargo_test.sh` now set that default where no GPU device node exists ([`ctest-run.sh`](shared-script-libraries.md#ctest-runsh--run-a-cmake-projects-test-suite-in-a-container)).

### A Linux AMD package returns fewer, drifting detections on MIGraphX

**Symptom.** `compare_detector_parity.py` fails with `detection counts differ`; the MIGraphX run's top score is
far below the CPU's, and a second run in the same session gives other numbers again. `migraphx-driver verify`
and the MIGraphX Python binding give correct, repeatable results for the same model. Seen on an
RX 9070 XT with ORT v1.31.0 and MIGraphX 2.18.0.

**Cause.** ORT's MIGraphX provider binds a partition output whose MIGraphX shape is a strided view onto ORT's
dense buffer (BACKLOG CON225). It needs a partition that ends in a `Slice`/`Reshape` view, which this model
gets because the EP leaves `GridSample` on the CPU.

**Fix.** The EP patches `003-migraphx-gridsample.patch` and `004-migraphx-refuse-nonstandard-output.patch`, in the rocm image since its media build and proven: every Linux AMD package
built on that image passes `compare_detector_parity.py` on the RX 9070 XT. Before blaming the provider, put `/opt/rocm/core-10.1/lib` and `extras-10/lib`
on the loader path: a missing `libmigraphx_c.so.3` fails at provider load, not with wrong numbers.

### A chain passes every gate and then stops at `image-acceptance: commit the hub tooling before creating an acceptance receipt`

**Symptom.** The runtime lane's smoke reports `0 failure(s)`, the candidate index is pushed, and the run ends
with that one line and `runtime stage failed`; the public tag does not move. Seen on a rocm chain
that had run three hours.

**Cause.** The acceptance receipt records the clean hub SHA the image was accepted with, so
`image-acceptance.py` refuses a dirty working tree. Any edit in the checkout while the chain runs, in the
chain's closure or not, dirties the tree it will read hours later. The build stages do not care; the receipt
does.

**Fix.** Commit or stash before the lane reaches acceptance, then promote the pushed candidate without
rebuilding: `build-runtime-manifest.sh --manifest-only --push` with the run's image and arches reuses the
wrappers and runs acceptance again ([image-acceptance.md](image-acceptance.md)). Work on the hub in a second
checkout or worktree while a chain runs here.

### A media artifact is built and verified, and the merged image does not carry it

**Symptom.** A new output of a `Dockerfile.media` fan-out branch (first seen with the plugin MIGraphX EP,
`/usr/local/lib/onnxruntime-ep-amdgpu`) passes its own `verify-media-artifacts.sh` stage, the
media stage goes green, and the pinned media image has no such directory. The chain then finds out hours
later, in the wrapper's runtime gate, or not at all when the path is only `observe`d.

**Cause.** The media stage merges its branches by explicit `COPY --link --from=<branch>` lines; an output
nobody lists stays in the branch image. The branch's verify stage runs inside the branch, so it cannot see
the gap. A GPU-only output needs an empty placeholder tree on the chains that do not build it, or that COPY
fails there: `ensure_onnx_gpu_placeholder_output_dir` does it for `onnxruntime-gpu`, the plugin's skip branch
for its own tree.

**Fix.** Every new branch output gets its COPY in the merge stage and a placeholder on every chain, pinned by
a suite and a mutation recipe (`onnx-ep-amdgpu.merge-copy-present`). Prove a new path on the PINNED media
image (`nerdctl run … ls <path>`), not on the branch's log.

### An AppImage starts a bundled helper instead of the application

**Symptom.** The payload files pass verification, but AppRun exits before the
application produces its profile. The DEB payload runs directly while its
installed `/usr/bin` wrapper may have the same wrong target.

**Cause.** Automatic bundle discovery selects the first executable alphabetically;
a native helper can precede the application. The actual Rust package launched
`kataglyphis-rust-hip-probe` rather than `oxidant`.

**Fix.** Set `APP_PACKAGING_BINARY_NAME` to the application before invoking the
shared packagers, then rebuild and verify the finished launchers. The explicit
selection must exist as a regular executable; a typo must fail. Direct payload
execution does not prove the installed DEB wrapper or AppRun target.

### An AppImage GPU profile times out while the DEB passes

**Symptom.** OmniAccelerANT's `profile-gpu-packages.sh` passes the tarball and the DEB, then stops without
a message after the AppImage's CPU profile; its `appimage/gpu-profile_*.json` is 0 bytes and `timeout`
returned 124. Seen on an RX 9070 XT (ROCm 10.1, MIGraphX 2.18.0) with bytes identical to the DEB's.

**Cause.** comgr keys its kernel cache (`~/.cache/comgr`) on `TMPDIR`, and the AppImage lane launches with a
fresh `TMPDIR` for its isolated extraction, so every AppImage run compiles the detector's kernels again.
Measured with the extracted AppImage run directly: a fresh `TMPDIR` took 370 s and wrote 275 cache
entries, the default `/tmp` took 84 s and wrote none. The 180 s launch timeout could never cover it.

**Fix.** OmniAccelerANT allows 45 minutes per start (`PROFILE_GPU_TIMEOUT` overrides it). A lane
that wants the cache has to keep `TMPDIR` stable between runs; the isolation stays.

### An exception through std::call_once segfaults in libunwind

**Symptom.** A process dies with SIGSEGV where a library should have reported an error. The
backtrace runs `pthread_once` → `_Unwind_Resume` (GCC's `libgcc_s`) → `__gcc_personality_v0`
→ `__libunwind_Unwind_GetLanguageSpecificData` (`libunwind.so.8`) → address 0. Seen in `nvinfer`, whose TensorRT engine build threw inside `std::call_once`.

**Cause.** Two unwinders in one process. `libunwind.so.8` exports the `_Unwind_*` symbols
too, and it was ahead of `libgcc_s.so.1` in the lookup scope: `libgstreamer-1.0` and
`libcamera-base` both link it for their backtrace support. glibc's `pthread_once` cleanup
resumes the exception through `libgcc_s` directly, whose personality routine then calls
libunwind's getter with a `libgcc_s` context. Measured with a ten-line `std::call_once` that
throws and catches: it crashes when `libunwind.so.8` is loaded first (also when
`libcamera-base` is `dlopen()`ed `RTLD_LOCAL` first), and passes otherwise. A C host such as
`gst-launch-1.0` or Python always loads `libgstreamer` before any C++ library.

**Fix.** GStreamer core and libcamera build without libunwind
(`-Dgstreamer:libunwind=disabled`, libcamera's `-Dlibunwind=disabled`), in every variant (owner
decision: everywhere, not only where DeepStream runs). Their backtraces fall back
to glibc's `backtrace()`. Both halves are measured:

- **GStreamer.** GStreamer 1.29.2 core rebuilt that way: the same `nvinfer` failure reports
  TensorRT's error and an element error instead of a segfault.
- **libcamera** (`build-libcamera.sh` run twice in a container FROM the published
  `:latest` amd64, v0.7.2, GCC 16.2). Without the flag meson finds `libunwind 1.8.3` and
  `libcamera-base.so.0.7.2` NEEDs `libunwind.so.8`; a C host that `dlopen()`s it first (either
  `RTLD_GLOBAL` or `RTLD_LOCAL`) and then a C++ library whose `std::call_once` throws dies with
  SIGSEGV (rc 139). With the flag the NEEDED list has `libgcc_s.so.1` instead and the exception
  is caught. A C++ executable that loads it later passes either way: its own `libgcc_s` is
  already first.

What else in the image needs `libunwind.so.8` (readelf over every ELF, all three arches): under `/opt` and `/usr/local` only those two libraries, directly or through them.
Outside it, distro packages only: `Xvfb` (amd64, arm64) and gperftools' `libprofiler` and
`libtcmalloc*` (amd64). Those are Ubuntu's builds; a C host that preloads `libprofiler` brings the
hazard back. The runtime smoke's `check_no_libunwind_closure` fails any shipped file under `/opt`
or `/usr/local` that needs it, and `tests/test-no-libunwind.sh` pins both flags and that verdict.
`libunwind-dev` stays installed (several `install-deps.sh` and the runtime image ship it), so
the flags are the guard: do not set them back to `auto` to "get better backtraces".
A Flutter 3.50 runner has the same class, with the engine as the second unwinder
([its entry](#a-flutter-350-linux-app-aborts-at-its-first-c-exception)).

### A Flutter app on ROCm aborts with filesystem_error

**Symptom.** A Linux Flutter bundle started with an AMD GPU device prints
`terminate called after throwing an instance of 'std::filesystem::__cxx11::filesystem_error'`,
then `terminate called recursively`, and aborts. The backtrace runs `migraphx_target_create`
→ `dlopen(libmigraphx_gpu)` → `libhipblaslt`'s `__hipRegisterFatBinary` → `kpack_load_code_object`
(`librocm_kpack`) → `__cxa_throw` → `_Unwind_RaiseException` in **`libflutter_linux_gtk.so`**.
The same model on the same card passes in a binary without Flutter.

**Cause.** The same class as the entry above: two unwinders in one process. The Flutter engine
exports its own `_Unwind_*`, and as the program's direct dependency it precedes `libgcc_s.so.1`
in the lookup scope. Its unwinder finds no handler for the exception ROCm throws and catches
internally, so `__cxa_throw` calls `std::terminate`. A preloaded `libgcc_s.so.1` moves the
lookup to GCC's unwinder, and the same bundle then runs MIGraphX and matches the CPU detections.

**Fix.** `bundle-loader.sh --gcc-unwinder` makes the launcher preload the bundle's own
`libgcc_s.so.1`: through `LD_PRELOAD` on the host glibc path, which keeps a caller's entries
behind it, and through the bundled loader's `--preload` otherwise, so host children inherit
nothing. A bundle without a regular `libgcc_s.so.1` refuses the option, and a launcher built
under the other policy must be restaged. The closure suite proves the lookup owner on both
paths with a stand-in library; it does not reproduce ROCm or prove inference. The engine's
exports break every C++ exception in a 3.50 runner, not only ROCm's:
[the entry below](#a-flutter-350-linux-app-aborts-at-its-first-c-exception) fixes the order at link time.

### A Flutter 3.50 Linux app aborts at its first C++ exception

**Symptom.** A Linux Flutter app dies with SIGABRT at its first C++ exception, even one the
throwing library catches itself. stderr shows `terminate called after throwing an instance of`,
then `terminate called recursively`. The core's stack runs `__cxa_throw` (libstdc++) →
`_Unwind_RaiseException` (`libflutter_linux_gtk.so`) → `__gxx_personality_v0` →
`__cxa_call_terminate` → `abort`. An integration test then reports `did not complete` for that
test and every later one, with nothing in its log. Seen first in OmniAccelerANT, when GenAI refused
a missing model directory with an exception it catches itself. A Rust panic in an FFI library dies
the same way.

**Cause.** Two unwinders in one process. Flutter 3.50's engine links LLVM libunwind statically
and exports 31 of its symbols: ten `_Unwind_*` functions, four `__unw_*` and the `unw_*` API.
`_Unwind_GetIPInfo` and `_Unwind_Backtrace` are not among them. Flutter 3.47.9 exports none. The
runner lists `libflutter_linux_gtk.so` first among its libraries, so the global lookup binds
libstdc++'s `_Unwind_RaiseException` to the engine. libstdc++'s personality routine then reads the
instruction pointer through `_Unwind_GetIPInfo`, which only libgcc_s defines, from a context the
engine's unwinder built. It finds no handler and terminates. Rust's personality calls
`_Unwind_GetIPInfo` too.

Measured with ten lines of C++ that throw and catch a `std::runtime_error`, linked with
`--no-as-needed` against the real 3.50.1 engine (release and debug, Ubuntu GCC 15.2). It aborts
with rc 134 when `libflutter_linux_gtk.so` comes first in NEEDED, and catches when
`libgcc_s.so.1` comes first. Against 3.47.9's engine both orders catch.

**Fix.** Link `libgcc_s` ahead of the engine. In the runner's `linux/CMakeLists.txt`, include the
hub's `KataglyphisFlutterUnwinder` module and call `kataglyphis_flutter_unwinder_first(${BINARY_NAME})`
before `target_link_libraries(${BINARY_NAME} PRIVATE flutter)`. It adds `gcc_s` inside
`--push-state,--no-as-needed`, so `libgcc_s.so.1` leads the NEEDED list. A call after `flutter`
fails the configure. Then run `05-frameworks/flutter/check-flutter-unwinder-order.sh` on the built
runner: it fails when anything defines `_Unwind_RaiseException` ahead of libgcc_s in `ldd`'s load
order. Both are described with [the Flutter gates](cpp-and-python-tooling.md#the-flutter-linux-unwinder-order).
With the module, the same ten lines catch against the real 3.50.1 engine. OmniAccelerANT carried
the fix first.

Upstream hides the symbols on master (flutter/flutter#196451, which closed #196402), but neither
3.50.1 nor the 3.51 beta carries it. [The cherry-pick request](../linux/upstream/flutter-unwinder-cherry-pick/ISSUE.md)
is prepared, not posted. The [`libunwind.so.8` entry](#an-exception-through-stdcall_once-segfaults-in-libunwind)
is the same class with another culprit.

### lavapipe segfaults building an acceleration structure on arm64

**Symptom.** A Vulkan test on lavapipe (Mesa's CPU device) dies with SIGSEGV as soon as a draw
builds an acceleration structure; the core shows a 4-lane `st1` in `rs_scatter_smem`. Seen on
arm64; amd64 passes.

**Cause.** Mesa 26.0.8's lavapipe compiles its BVH radix sort (`lvp_acceleration_structure.c`,
`subgroup_size_log2 = 3`) for 8-lane subgroups. llvmpipe's subgroup is its vector width / 32:
256 bits (8 lanes) on AVX2, but 128 (4 lanes) on arm64 NEON and on riscv64. The scatter then
writes through garbage addresses. Measured with `vulkaninfo` in the published
`:latest`: `subgroupSize` 8 on amd64, 4 on arm64 and riscv64, and 8 on all three with
`LP_NATIVE_VECTOR_WIDTH=256`.

**Fix.** The package image sets `ENV LP_NATIVE_VECTOR_WIDTH=256` on every arch, and the
runtime smoke's `check_lavapipe_subgroup` fails an image whose variable or lavapipe subgroup is
anything else. Retire both once the image's Mesa carries upstream ebcfbe60, which
deletes that sort.

### llvmpipe segfaults at one vector width on a shader cache another width wrote

**Symptom.** A Vulkan process on lavapipe with `LP_NATIVE_VECTOR_WIDTH=128` dies with SIGSEGV
(exit 139) right after it creates its device. It does so only after a process at another width ran
under the same `HOME`, such as one at the image's 256. Alone, or first, it runs clean. Each crash
leaves a core file of several hundred MB in its working directory. Seen on arm64 in
BeschleunigerBallett: OxidANT's `headless_render` at 128 after a C++ golden at 256, in one container.

**Cause.** Mesa's on-disk shader cache does not key llvmpipe's entries on the vector width (Mesa 26.0
with LLVM 21.1.8 in the Linux image). The cache lives in `MESA_SHADER_CACHE_DIR`, else in
`~/.cache/mesa_shader_cache`. The 128-bit process therefore loads code built for 256-bit vectors.

**Fix.** Give a process that overrides the width a cache of its own (`MESA_SHADER_CACHE_DIR=<dir>`)
or none (`MESA_SHADER_CACHE_DISABLE=true`). Either ended the crash. BeschleunigerBallett's
`compare-renderer-pixels.sh` turns the cache off for its 128-bit run.

### ORT Web missing from the amd64 image: emcc's configure says `Could NOT find Iconv`

**Symptom.** Every emcc configure probe of the ORT Web WASM build fails, for example `Could NOT find Iconv`, and the image ships no ORT Web.

**Cause.** On a cold emscripten cache, emcc builds its system libraries with `-Werror`. sccache 0.21 appends `-fdiagnostics-color=always`, which clang leaves unused on a plain `.s` input, so the probe fails.

**Fix.** The launcher adds `-Wno-unused-command-line-argument` to such a call ([launcher](build-cache-tiers.md#sccache-failure-classes-the-launcher-must-bypass)). ORT Web is mandatory on amd64, so a failed WASM build fails media.

### em++ fails with `Compiler not supported` and an empty name

**Symptom.** Every ORT Web em++ compile logs `sccache: caused by: Compiler not supported: ""`, and media fails with `object(s) built without the cache`.

**Cause.** sccache 0.21 probes an unknown em++ with `em++ -E`. emcc's own sccache, under `EM_COMPILER_WRAPPER`, inherits the server's `SCCACHE_START_SERVER=1` and exits, so the probe names no compiler.

**Fix.** The hub sccache's patch `0003` ([hub sccache](../shared/upstream/sccache/README.md)); the launcher stays in front of em++ ([layering](build-cache-tiers.md#emcc-and-em-behind-the-launcher)).

### `tree-arch: /usr/local/lib/onnxruntime-cpu ships 107 EM164 object(s)` on arm64

**Symptom.** The nvidia runtime-image smoke fails arm64 with one row, `e.g.
…/onnxruntime-cpu/lib/hexagon-v66/unsigned/libCalculator_skel.so`, after every build gate passed. amd64 is green: QNN is arm64-only.

**Cause.** The QNN EP stages the HTP backend's Hexagon skeletons (QDSP6, ELF machine 164) beside
the backend libraries, and the tree-arch scanner read them as builder-arch objects.

**Fix.** The scanner skips `hexagon-v<nn>/` dirs and labels machine 164 `QDSP6`
([qnn-linux.md](qnn-linux.md#the-hexagon-skeletons-are-dsp-payload)). The same smoke warns
(non-fatal) that `libgstnv*.so` cannot load: they need the driver's `libcuda.so.1`, which
nvidia-container-toolkit injects on a GPU host; the five are recorded per arch in
`_PARITY_GST_KNOWN_BROKEN`, and the package stage proves they register against the stub.

### `rustup component add` aborts under qemu-user

**Symptom.** The arm64 package stage dies in `setup-package-image.sh` with
`qemu: uncaught target signal 6 (Aborted) - core dumped` and
`install-rust.sh: line 82: … Aborted (core dumped) rustup component add rustfmt`, right after
`info: downloading component rustfmt`; the same step passed in the three runs before.

**Cause.** rustup downloads and unpacks on several threads, and a qemu-user process can abort
mid-download; nothing in the image or the pins changed between the green and the red run.

**Fix.** `rustup_required` in `install-rust.sh` runs each required `rustup … add` up to three
times, five seconds apart, and fails the installer after the third; the optional adds keep
`try_rustup`. A run that fails all three attempts is not this transient: read the lines above it.

### `rustup-init script does not match pinned RUSTUP_INIT_SHA256`

**Cause.** `install-rust.sh` fetched `https://sh.rustup.rs`, which serves the newest rustup's
script.

**Fix.** It now fetches rust-lang/rustup's `RUSTUP_VERSION` tag, whose file never changes, and
exports `RUSTUP_VERSION` so that rustup installs. A tag mismatch is tampering: never re-pin.

### Headless Chrome prints nothing under qemu-user

**Symptom.** In an emulated arm64 container, `chrome --headless --dump-dom <url>` prints
nothing and exits 134; stderr shows `qemu: uncaught target signal 5 (Trace/breakpoint trap)
- core dumped`. The package stage's Chrome check fails this way when it builds arm64 under QEMU.

**Cause.** Chrome forks its renderers from a zygote, and the forked children die under
qemu-user. Measured with Chrome for Testing 154: `--no-zygote` renders the page in
21 s.

**Fix.** Start Chrome through `/usr/local/bin/chrome` (`$CHROME_EXECUTABLE`), which passes
`--no-zygote`:
[`consumer-image-contract.md`](consumer-image-contract.md#why-the-wrapper-passes---no-sandbox-and---no-zygote).

### Chrome stops with `No usable sandbox!`

**Symptom.** `FATAL:content/browser/zygote_host/zygote_host_impl_linux.cc:129] No usable
sandbox! If you are running on Ubuntu 23.10+ …`, exit 134, as uid 1001 in a container.

**Cause.** The renderer sandbox needs user namespaces or a setuid-root helper. The image ships
no setuid helper, and the host decides about user namespaces. Measured: the bare
binary started on amd64 under Rancher Desktop and died this way on arm64 under qemu-user.

**Fix.** The same wrapper passes `--no-sandbox`:
[`consumer-image-contract.md`](consumer-image-contract.md#why-the-wrapper-passes---no-sandbox-and---no-zygote).

### An arm64 app dies in `ndk_translation` on an API 30 emulator

**Symptom.** An arm64-v8a APK installs on an x86_64 Android 11 (API 30) emulator, the Flutter
engine starts, then the process dies with SIGILL. logcat shows `ndk_translation: Undefined
instruction 0x7ee1b800`, and the tombstone ends in `libndk_translation.so`
`DecodeSimdScalarTwoRegMisc`.

**Cause.** API 30's ARM translator (`ndk_translation` 0.2.2) lacks some ARMv8.0 instructions;
`0x7ee1b800` is scalar `FCVTZU`. Seen with OmniAccelerANT's release APK.

**Fix.** An API 35 system image, whose translator runs the same APK. The image pins it:
[`consumer-image-contract.md`](consumer-image-contract.md#the-android-emulator-runs-on-amd64-with-kvm).
<a id="vulkan-env-names-an-arch-specific-sdk-dir"></a>
### The Vulkan variables name an arch-specific SDK dir

**Symptom.** After the entrypoint, `env | grep /opt/vulkan/` names `/opt/vulkan/<version>/<arch>`
rather than `/opt/vulkan/active`. Natively that is the right SDK; a riscv64 test under QEMU in
the amd64 image then loses Vulkan, both in CMake and in the loader
([the two messages](riscv64-cross-test-lanes.md#traps-each-found-by-a-failing-run)).

**Cause.** The entrypoint, not the login shell, sources LunarG's `setup-env.sh`. That script
sets `VULKAN_SDK` to `$(readlink -f <its dir>)/$(uname -m)`, so in the amd64 image every
variable derived from it names `/opt/vulkan/<version>/x86_64`: `VULKAN_SDK`,
`VK_ADD_LAYER_PATH`, `PATH`, `LD_LIBRARY_PATH`, `PKG_CONFIG_PATH`, `CMAKE_PREFIX_PATH`.
Measured in the published `:latest` amd64 child; with `--entrypoint bash` the
image ENV's `/opt/vulkan/active` survives. Under `QEMU_LD_PREFIX` a riscv64 process re-roots
an absolute path into the riscv64 sysroot, which has no `x86_64` dir, so it falls through to
the amd64 files. `/opt/vulkan/active` exists in both and names each one's own SDK.

**Fix.** `vulkan_env_prefer_active_link` (`01-core/vulkan-env.sh`) rewrites every component
under the link's target back to `<root>/active`, without duplicates; `vulkan_env_source` and
the entrypoint call it. Native runs are unchanged, since the link resolves to the same
dir. The runtime smoke's boot probe fails an image that still prints a `/opt/vulkan/<version>/`
component (`vkarch=`), and requires `VK_ADD_LAYER_PATH` (`vkadd=yes`) as its proof that the
entrypoint sourced `setup-env.sh`. The current `:latest` carries the fix: after its
entrypoint every Vulkan variable names `/opt/vulkan/active` (checked), so
`riscv64_cross_env` no longer sets `VULKAN_SDK` and `VK_ADD_LAYER_PATH` itself.

### A lane's `ARCH` arrives as `x86_64`

**Symptom.** `docker run -e ARCH=x64 … bash -lc '… --arch "${ARCH}"'` hands the script
`x86_64` (`aarch64` on arm64); OxidANT's `package-linux.sh` refused both (OxidANT 134e46e).

**Cause.** Not the login shell: the entrypoint sources LunarG's `setup-env.sh`, whose first line
is `ARCH="$(uname -m)"`. An `ARCH` already in the environment stays exported with the new value.

**Fix.** `vulkan_env_source_script` and the entrypoint put the caller's `ARCH` back after
sourcing, or unset it when the caller had none (CON133; lands with the next image).

### A command dies with `Illegal instruction` on amd64

**Symptom.** A binary from the amd64 image, or from a package built in it, ends with
`Illegal instruction` (SIGILL, exit 132) on one machine and runs on another. Through the entrypoint
the message is `this image is built for x86-64-v3 (AVX2, FMA, BMI2) and this CPU does not provide it`.

**Cause.** The image is compiled for `x86-64-v3`. The CPU lacks AVX2, FMA or BMI2: Intel
before Haswell, AMD before Excavator, older Celeron, Pentium and Atom parts, or an emulator without
AVX2.

**Fix.** None in the image: run it on a newer CPU. `ld.so --help` lists the levels a CPU supports.
[`amd64-x86-64-v3-baseline.md`](amd64-x86-64-v3-baseline.md) (lands with the first chain after the switch).

### The core registry blacklists `libgstvalidatessim.so`

**Symptom.** `gst-inspect-1.0 -b` lists `libgstvalidatessim.so`, and
`gst-inspect-1.0 <path>/validate/libgstvalidatessim.so` says it "appears to be a GStreamer
plugin, but it failed to initialize". No `Failed to load plugin` line, no missing symbol
(`ldd -r` is clean). amd64 only: cross builds disable gst-devtools.

**Cause.** gst-devtools installs its validate plugins under `<libdir>/gstreamer-1.0/validate/`,
and the core registry scans plugin directories recursively, so it loads them too. The SSIM
plugin's `plugin_init` returns FALSE when gst-validate is not initialized, and the registry
blacklists a plugin whose init fails. Under `gst-validate-1.0`, which keeps its own registry, it
loads and works.

**Fix.** `patches/gstreamer/007-validate-ssim-register-outside-validate.patch` returns TRUE
there instead, registering nothing, like the gapplication plugin already does
([`upstream-patches-gstreamer.md` § 22](upstream-patches-gstreamer.md#22-gst-devtools-the-ssim-validate-plugin-fails-init-outside-gst-validate)).
The runtime smoke's plugin-health check now fails on any blacklisted plugin that
`_PARITY_GST_KNOWN_BROKEN` does not document, and `check_gst_validate_ssim` runs the override
under gst-validate on amd64.

### GStreamer scan reports UNKNOWN after Broken pipe

**Symptom.** A plugin scan contains `GST_SCAN_DONE`, but the smoke reports `UNKNOWN` and
`printf: write error: Broken pipe` instead of the gtk4/Wayland diagnostic.

**Cause.** `grep -q` closed a `printf` pipeline early. Under `pipefail`, the writer's
failed status overrode the matched marker.

**Fix.** Search the captured scan without a pipeline. The long-trailer case in
`test-smoke-arch-parity.sh` keeps this verdict from regressing; see
[`cross-build-verification.md`](cross-build-verification.md#smoke-media-the-mandatory-plugin-gate-and-its-build-sandbox-deferrals).

### DeepStream: `nvstreammux` stops the pipeline with `reason error (-5)` and no message

**Symptom.** Any pipeline through `nvstreammux` fails at preroll; the only error is
`h264parse0: Internal data stream error … streaming stopped, reason error (-5)`.

**Cause.** The legacy mux, NVIDIA's prebuilt default, reads `GstMapInfo.data` after
`gst_buffer_unmap()`, and GStreamer ≥ 1.28 clears it on unmap.

**Fix.** `USE_NEW_NVSTREAMMUX=yes`, which the image sets with DeepStream:
[`linux-accelerator-images.md` § nvstreammux: the new one only](linux-accelerator-images.md#nvstreammux-the-new-one-only).

### DeepStream: `Unable to load library: libnvinfer_builder_resource_sm75.so.10.16.1`

**Symptom.** `nvinfer` cannot build an engine: `IBuilder::buildSerializedNetwork: Error Code 6:
API Usage Error (Unable to load library: libnvinfer_builder_resource_sm75.so.10.16.1 …)`.

**Cause.** TensorRT 10 `dlopen()`s its builder resources by file name, and `ld.so.cache`
holds them only under their `do_not_link_against_*` SONAME.

**Fix.** The links `deepstream.sh` puts into `/usr/lib/<triplet>/`:
[`linux-accelerator-images.md` § TensorRT builder resources, by file name](linux-accelerator-images.md#tensorrt-builder-resources-by-file-name).

### DeepStream: `nvv4l2decoder`: `/dev/nvidia0` "isn't a v4l2 driver"

**Symptom.** `Error getting capabilities for device '/dev/nvidia0': It isn't a v4l2 driver`,
then `Failed to open decoder`.

**Cause.** The distro `libv4l2` did not load NVIDIA's NVDEC plugin, which it looks for only in
its own plugin directory.

**Fix.** The plugin link `deepstream.sh stage-runtime` makes:
[`linux-accelerator-images.md` § NVDEC through the distro libv4l2](linux-accelerator-images.md#nvdec-through-the-distro-libv4l2).

### nerdctl build reports `OCI layout cannot have empty digest`

**Symptom.** A local named-context solve stops before its first RUN with this error.

**Cause.** The exported Ubuntu layout can point at a multi-platform index.
[nerdctl 2.4.1](https://github.com/containerd/nerdctl/blob/v2.4.1/pkg/cmd/builder/build.go#L610)
scans only direct image-manifest descriptors and selects none from that wrapper.

**Fix.** The selected-context cache probe derives a new single-amd64 layout from
the pinned input, verifies its config platform and all referenced/copied bytes,
and preserves the original. The failed first probe remains failed. This proves
neither compiler reuse nor image/GPU acceptance.

### A no-push wrapper build cannot find its own android image

**Symptom.** In `Dockerfile.torch`'s `wheels-source` stage: `cross-android-...: not found`; with an OCI context added, `unable to get info about digest ... content sha256:...: not found`; extracting with `nerdctl cp`, `cannot use cp with stopped containers in rootless mode`.

**Cause.** The android tag exists only in containerd's store, which BuildKit's OCI worker cannot see. nerdctl maps every `oci-layout://` context onto one store id, so a second one makes one unresolvable. Rootless nerdctl refuses `cp` from a stopped container.

**Fix.** `runtime_wheels_context_dir` extracts `/opt/wheels` with `nerdctl export | tar` into a directory context named `runtime_wheels`; a digest-pinned reference as its key reaches the registry and fails `not found`. Never pass two `oci-layout://` contexts to one nerdctl build. `RUNTIME_WHEELS_SOURCE=export` instead reads the android layout in its own build, after proving it is the same image ([both deliveries](linux-cross-builds.md#the-wrappers-wheelhouse-two-deliveries)).

### The torch RUN idles for minutes before `uv venv`

**Symptom.** The wrapper's torch RUN (the one that mounts `wheels-source`) writes nothing for minutes. The first `/opt/venv` file is dated 161 / 565 / 661 s (amd64 / arm64 / riscv64) after the `COPY setup-torch-venv.sh` layer, where the lane the day before was 96 / 1 / 2 s with the same scripts.

**Cause.** Likely, not proven: to bind-mount `/opt/wheels`, BuildKit must hold the whole android snapshot (about 12.7 GB). When a prune evicted it after the package build, the wrapper pulls it again. A lock on a `sharing=locked` apt cache mount would look the same.

**Fix.** `RUNTIME_WHEELS_SOURCE=export` stages the wheelhouse before the package build, so the wrapper needs no snapshot. To tell the causes apart: [the recipe](cross-build-verification.md#measuring-the-torch-runs-wait-before-uv-venv).

### `RUNTIME_WHEELS_SOURCE=export` stops a runtime lane

**Symptom.** One of:
- `RUNTIME_WHEELS_SOURCE=<x>: expected auto, image or export` (exit 2, at chain or lane start);
- `the android layout <dir> holds <digest>, but the lane names <ref>`;
- `needs ARTIFACT_CONTEXT_MODE=oci to prove the layout is <ref>`;
- `no wheel in <dir>/opt/wheels, exported from <ref>`;
- `the wheelhouse staged for <arch> at <dir> is missing or changed since its export`;
- from BuildKit, `target stage "wheels-export" could not be found`.

**Cause.** Export mode refuses anything that would change where the wheels come from, or mount bytes it did not seal. In order: a typo; a `--no-push` layout naming several manifests or not the pinned one; a directory artifact with no digest; an android image without a wheelhouse; a staged directory changed after the export; a `--wrapper-dockerfile` without the export stage.

**Fix.** `RUNTIME_WHEELS_SOURCE=image` needs none of these; nothing falls back on its own. Never re-export the layout from the ref the error names: the package copies from that layout ([why](linux-cross-builds.md#the-wrappers-wheelhouse-two-deliveries)).

### A `--no-push` runtime lane refuses its android pin

**Symptom.** `--no-push without this run's android layout`, `the android layout <dir> names <digests>, not one`, `RUNTIME_ANDROID_PIN_<arch> is <pin>`, `but the android layout <dir> holds <digest>`, or `no local image holds <pin>`.

**Cause.** That lane reads only this run's android ([why](linux-cross-builds.md#the-wrappers-wheelhouse-two-deliveries)), and its layout is missing (a resume, `CROSS_LOCAL_CONTEXT_HANDOFF=0`), ambiguous or not the pin's, or containerd lost the image.

**Fix.** Rebuild android in the same `--no-push` run.

### A no-push wrapper build resolves its android pin in the registry

**Symptom.** A `--no-push` wrapper build fails in seconds, after its package build read the same digest: `failed to resolve image: <repo>@sha256:<digest>: not found`.

**Cause.** `nerdctl image inspect` finds `<repo>@sha256` by digest; `nerdctl create` resolves only a stored name and pulls the rest. An unpushed android has only its tag.

**Fix.** `runtime_android_store_ref` names the tag once its digest equals the pin, else fails.

### A GPU venv ships two onnxruntime distributions

**Symptom.** ARCH-PARITY: `MORE THAN ONE onnxruntime distribution` (`onnxruntime_gpu` and `onnxruntime_webgpu`); the build log has `rm: cannot remove '/opt/wheels/...': Read-only file system`.

**Cause.** `/opt/wheels` is a bind mount, read-only by default, and the variant prune's `rm -f ... || true` swallowed the error.

**Fix.** `Dockerfile.torch` mounts it `rw` (BuildKit discards the writes after the RUN) and the prune has no `|| true`. CPU images never showed this because they carry no `_gpu` wheel. Now the ORT census at the end of `install_project_environment` fails the torch stage on two owners, before any smoke runs.

### The torch stage fails with `ORT-CENSUS FAIL`

**Symptom.** The torch stage stops with lines like these:
- `ORT-CENSUS FAIL onnxruntime-ep-webgpu 0.4.0 at C:\opt\OrchestrANT\.venv\Lib\site-packages is not a chain wheel: the store C:\runtime\wheels has no wheel of that name and version`
- `... 52 file(s) differ from the chain wheel's bytes, e.g. ...`
- `the onnxruntime import package has 2 owners (...), expected exactly one`
- on Linux, before `uv sync`: `ERROR: no chain ONNX Runtime wheel in /opt/wheels for ONNX_PACKAGE=...`
- on Windows, before `uv sync`: `uv.lock pins onnxruntime-genai, ... and C:\runtime\wheels has no chain wheel of that family`

It comes from Linux `assemble-torch-app.sh`, from Windows `Build-TorchApp.ps1` (install or verify, including the rocm-1 stage), or from smoke section 21's app-verify assertion.

**Cause.** Every ONNX Runtime in the app venv must be a chain wheel ([`onnxruntime-single-source.md`](onnxruntime-single-source.md)). `linux/scripts/03-media/runtime/ort-venv-census.py` runs in the venv's own interpreter (`python -I`); `Build-TorchApp.ps1` reads the shared script staged beside it at `C:\temp\scripts\ort-venv-census.py` and feeds it to the same interpreter. It treats as ORT every distribution named `onnxruntime` or `onnxruntime-*` and every one that ships files into `onnxruntime`, `onnxruntime_genai` or `onnxruntime_extensions`, so `ort-nightly` counts. Each must be byte-identical to the store wheel of its name and version: every payload file with the same SHA256, and nothing installed that the wheel lacks. Name and version are not enough, because PyPI publishes onnxruntime 1.31.0 for cp314 too. It also requires one owner of `onnxruntime`, the import resolving to that owner, no unowned file in those package directories, and a `ORT-CENSUS PASS` line: exit 0 without one is a failure.

Known filesystem, ZIP and metadata errors become `ORT-CENSUS FAIL` findings. Unexpected implementation errors propagate with a traceback and nonzero exit; neither path can produce the required `ORT-CENSUS PASS`.

**Fix.** Put the flavour into the chain store; never install it from PyPI and never exempt it.
- The reconcile already uninstalls every candidate `--purge-list` names before it force-installs the store, so a foreign one was installed after the reconcile. The rocm lane's PyPI `onnxruntime-ep-webgpu` was exactly that, until the WebGPU EP moved into the chain ORT.
- A missing chain wheel is a media-stage problem. On Linux the cross ORT wheel is built only when `cross_target_python_dev_ready`.
- On nvidia the chain GenAI is `onnxruntime-genai-cuda` or `-trt-rtx`, not `onnxruntime-genai`. ARCH-PARITY, VENV-SET and the GEN1 binding check count any `onnxruntime-genai(-<flavour>)` as the GenAI (`_pkg_count`, `genai_dist_version`); do not add an `onnxruntime-genai` arm to `_venv_pkg_exempt`, which would read STALE on every image that ships the plain name.

**Not covered here:** whether the store wheel itself was compiled by the chain (the image census), files installed outside site-packages, and ORT vendored under another distribution and package name.

### The torch stage fails with `CHAIN-WHEEL FAIL`

**Symptom.** The Linux torch stage stops after the torch pins with lines like these:
- `CHAIN-WHEEL FAIL onnxruntime-genai: the venv has 0.15.2 from an index; the chain staged onnxruntime_genai-0.15.2-cp314-cp314-linux_x86_64.whl (0.15.2)`
- `CHAIN-WHEEL FAIL ai-edge-litert: not in the venv; the chain staged ai_edge_litert-2.2.0-...whl (2.2.0)`
- then `CHAIN-WHEEL FAIL: N staged wheel(s) are not what the venv imports`

**Cause.** `assert_chain_wheels_installed` in `assemble-torch-app.sh` requires every wheel in `/opt/wheels` to be the installed distribution of its name, read from the `direct_url.json` uv writes (`file:///opt/wheels/<file>`). Same name and version are not enough: OrchestrANT's lock names PyPI builds of ai-edge-litert, onnxruntime-genai and IREE, and a PyPI build of the same version is not the chain's. Exempt: TVM (optional, its install may fail), OpenCV when the source-built bindings are staged (removed on purpose), and IREE on riscv64 (non-fatal there). The lock cannot name `/opt/wheels` itself: off the image `uv lock` stops with `Failed to read --find-links directory: /opt/wheels`, and no PEP 508 marker tells the image from a dev host ([`linux-cross-builds.md` § The chain wheels and the app's lock](linux-cross-builds.md#the-chain-wheels-and-the-apps-lock)).

**Fix.** Find who installed the PyPI build after `reconcile_local_wheels`, the one place that installs the store. The sync must name the family in `--no-install-package` (`collect_locked_local_skip_packages`, and the GenAI arm of `build_uv_sync_args`); a family missing there lets the lock install it. `enforce_torch_version_pins` reinstalling torch over a staged torch wheel reads the same way. Never exempt the wheel.

### A build or smoke stops on an ONNX Runtime that is not the chain's

**Symptom.** One of:
- Windows, at the end of a consumer build: `ORT gate (<consumer>): N finding(s), the build reached an ONNX Runtime other than the chain's`, after `FAIL:` lines naming a file, a record path or a log line.
- Linux, the same place: `ORT-GATE FAIL (<consumer>): ...` lines, then `ORT-GATE FAILED`.
- `no build record names the chain ONNX Runtime ...`: the consumer built without ORT at all. On Windows FFmpeg that is a missing chain header.
- The smoke: `ORT census: STAMP ...\ort-provenance\<consumer>.json -- missing, or not naming this image's chain core lib`.
- Linux OpenCV after cmake: `configure log: ... DNN: Downloading ONNX Runtime`, `ONNXRT_ROOT_DIR=...3rdparty/onnxruntime...`, or `no 'ONNX Runtime: YES (ver X)'`; before cmake, `OpenCV must build against the chain ONNX Runtime at /usr/local/lib/onnxruntime-cpu`.
- Linux apt or loader: `FAIL: this apt install would pull a distro ONNX Runtime`, `FAIL: a distro ONNX Runtime is installed beside the chain build`, `FAIL: a loader path reaches an ONNX Runtime that is not the chain build`.

**Cause.** A consumer compiled, linked, fetched or loaded an ORT that is not the chain build. An upstream bump that re-enabled a download is the usual source. The STAMP case means the consumer's layer predates the build gate or ran against another ORT build. On Linux, Ubuntu's `gstreamer1.0-plugins-bad` depends on `libonnxruntime1.x`, which is how apt once pulled a distro ORT (12 packages, 62.9 MB).

**Fix.** Remove the source, never loosen the gate: restore the pre-set, `ORT_HOME` or fetch block the consumer lost; drop the package that drags a distro ORT in; replace a stray copy with a link to the chain file. For STAMP, rebuild that consumer's stage. Which gate sits where, and what each message means: [`onnxruntime-single-source.md` § Failure messages](onnxruntime-single-source.md#failure-messages).

### The AMD GPU environment shadows the qualified source LLVM

**Symptom.** The SDK selects the pinned native tools, but the following GPU
stage PATH puts `/usr/lib/llvm-23/bin` before them.

**Cause.** The AMD environment prepended both the distro LLVM directory and
ROCm tools to its inherited PATH after source-backend construction.

**Fix.** Keep source MIGraphX first, preserve the complete inherited PATH and
append ROCm tools. Do not replace the selected native compiler with an apt
driver. Executable-resolution fixtures cover this order; actual GPU image and
consumer acceptance remain separate. See [the normal AMD entry](linux-accelerator-images.md#migraphx-source-backend-preparation).

### The compiler stage selects distro Clang after building the pinned release

**Symptom.** The installed-defaults probe reports Ubuntu Clang 23.1.6 when the
producer pin is 23.1.5, even though the source build completed.

**Cause.** The old alternatives helper searched major-only distro paths and missed
the unified source install at `/opt/llvm-target-amd64`. Its smoke checked only
the major/minor channel, hiding the wrong patch release.

**Fix.** Pass the explicit native source prefix to the alternatives helper and
rebuild the compiler stage with the full-version smoke. Preserve the failed image;
do not admit it as an SDK parent. The late selection fix reuses the expensive source
layers. See [compiler selection and probe limits](cross-build-verification.md#native-compiler-selection).

### SDK verification loses Clang after successful LLVM materialization

**Symptom.** The real SDK NEEDED walk and Vulkan installation pass, then verification
fails `Required tool is missing: clang`. The qualified parent compiler was correct.

**Cause.** Materialization copied the native LLVM tree to `/opt/llvm-target` and
deleted its architecture prefix, which PATH, alternatives and the native loader
configuration still referenced. A correct generic tree alone cannot satisfy them.

**Fix.** Restore the selected architecture name as an alias after materialization
and retain the distinct native host tree when selecting a foreign target. Keep
the parent qualification and failed SDK receipts separate; retry the normal SDK
with the repaired script and unchanged verification. See [prefix ownership and
fixture limits](artifact-copy-completeness.md#sdk-materialization-preserves-build-host-and-target-paths).

### SDK Cross-Clang wrapper cannot load the source LLVM symbols

**Symptom.** Materialization and Vulkan setup complete, then SDK verification fails
`/usr/bin/clang-23: undefined symbol: LLVMInitializeAArch64TargetInfo, version LLVM_23.1`.

**Cause.** The wrapper selector preferred the major-suffixed apt driver even though
the native source prefix existed. The intentional source-first loader cache then
supplied the source LLVM DSO to that distro binary. The old native build carried
only its host backend, while cross wrappers also need the configured CPU targets.

**Fix.** Select the native source compiler before considering a bootstrap fallback,
refuse incomplete source prefixes, build its configured cross backends and publish
wrappers after those builds complete. Require
the normal compiler's exact wrapper pins and target object/link/QEMU smokes before
SDK retry. Preserve the original native-tool and loader receipts at their stated
scope. The source loader priority stays in place; see [Clang cross wrappers](linux-cross-builds.md#clang-cross-wrappers).

### Cross-Clang objects pass but the final compiler link smoke fails

**Symptom.** Both foreign Clang drivers report the exact source pin and emit target
objects, but the required dynamic link fails. Older common smokes discarded its stderr.

**Cause.** The foreign wrapper used `/usr/<triplet>` as the sysroot even though source
GNU uses `/`. Debian's libc/libm linker scripts contain absolute target paths; the extra
sysroot makes the linker search for them beneath the target tree again. Actual same-image
baseline failures and GNU-root C/C++ dynamic/static/QEMU controls established this cause.

**Fix.** Use `/` in the normal wrappers and retain the foreign staged-tree existence guard.
Preserve the failed normal producer, candidate absence and original log.
The common smoke now retains actual linker stderr and the raw failure status. Use the
[versioned diagnostic prefix and linker controls](local-proof-workflows.md#failed-compiler-linker-diagnostics)
to compare the baked wrapper with GNU's reported sysroot on the same image bytes.
A successful object or diagnostic override cannot qualify the normal wrapper. Establish
the actual linker error before changing source, then rebuild with the required smoke intact.

If that rebuilt image passes its baked link smoke but the external image probe fails with
`Wrapper does not bind the source driver and target contract`, inspect the retained wrapper
scripts and probe's expected roots. An old host probe may still require `/usr/<triplet>`.
Update the versioned probe and independent refusal fixtures to require `/`, preserve the failed
invocation and rerun against the same immutable image with fresh output and actual input hashes.
A successful old fixture does not qualify the image; no compiler rebuild follows from a stale
host expectation alone.

### A local native OCI handoff duplicates its verified parent layers

**Cause.** Saving a child image into another OCI directory writes its compressed ancestor
layers again. Repeating a large native parent can consume the fixed build reserve even when
compiler caches and tagged images must be preserved.

**Fix.** Use the versioned SDK handoff's
[verified parent layer sharing](local-proof-workflows.md#verified-parent-layer-reuse).
It hashes the parent again, links only immutable layer files into a fresh context and extracts
new child metadata with `tar --skip-old-files`. The sealer checks both transport statuses,
worker hashes, unchanged post-link identities and the complete native blob/ancestry contract.
A different filesystem, symlink, changed source metadata or failed transport must fail; keep
the original evidence and use a fresh destination after fixing the cause. The normal disk
admission and cleanup identity protections remain required.

### A completed SDK fails a compiler-profile qualification on LLVM prefixes

**Cause.** SDK materialization moves the selected native tree to `/opt/llvm-target` and
preserves `llvm-target-amd64` as an alias. The native probe reports resolved paths. The
full compiler profile describes a different component with three target-native trees.

**Fix.** Use the explicit SDK invocation profile in the
[versioned qualifier and native OCI handoff](local-proof-workflows.md#sdk-component-qualification).
Keep the original compiler plan and successful producer intact. Require actual native tools,
exact pins, both shell modes, two wrapper scripts, C/C++ execution, loader selection and all
compiler ancestor layers. A parent-container replay or a renamed compiler plan does not
qualify the built SDK; retain any failed invocation before using fresh output.

### Source Clang works but the default LLVM soname still selects the distro

**Symptom.** `ldd` of the explicit source Clang uses its own LLVM through RUNPATH,
but `ldconfig -p` lists the distro copy first for the same soname.

**Cause.** Executable selection and per-binary RUNPATH did not publish the source
library directory to the default loader cache.

**Fix.** Use the shared loader publisher for the late `000-llvm-native.conf` and
run the native schema-2 cache-priority gate. Keep the runtime package's existing
`000-llvm-target.conf` publication and its required companion. Cache selection
is separate from actual SDK linking and runtime acceptance.

### Native LLVM utilities remain on the distro after Clang selection is fixed

**Symptom.** Clang reports the source pin, but `llvm-config --version` reports
Ubuntu's newer patch and most native utility paths still resolve under `/usr`.

**Cause.** Four compiler alternatives were changed without adding the complete
native source bin tree to the final compiler image PATH.

**Fix.** Put that tree behind the pinned Python and GNU bins after Python setup,
and retain the baked native tool-selection probe. This reuses the expensive source
RUNs and preserves ordinary GNU aliases. The failed wider SDK admission remains
separate from the passing six-compiler check; see
[selection scope](cross-build-verification.md#native-compiler-selection).

### The wrapper smoke fails `clang --version` after a partial rebuild

**Symptom.** `COMPILER FAIL [clang-version]: clang --version: 23.1.0 (expected 23.1.1)` when only the later stages were rebuilt.

**Cause.** The lower stages were built before a pin wave; the runtime lane asserts today's `versions.env`.

**Fix.** Rebuild from the stage the pin belongs to. To finish a chain on its own older pins, export the payload pins (`LLVM_RELEASE`, `ONNXRUNTIME_VERSION`, ...) for the runtime run only; the runtime base installs its own and needs today's.

### `fatal error: sanitizer/common_interface_defs.h: No such file or directory` on arm64/riscv64

**Symptom.** A `-fsanitize=address` build in the arm64 or riscv64 image stops on that
header (abseil's `dynamic_annotations.h` includes it). Past it, the link cannot find
`libasan`/`libubsan`. The same build passes in the amd64 image. Now the
chain stops earlier instead, with one of `libsanitizer installed no headers/libasan
for <triplet>` (compiler stage), `ERROR: /opt/gcc-16.2.0 lacks the sanitizer
runtime: ...` (android swap) or `COMPILER FAIL [gcc-sanitizers]` (wrapper smoke).

**Cause.** The arm64 and riscv64 `cc` is the Canadian-native GCC, and `build-gcc.sh`
built only libgcc, libstdc++ and libatomic for any `--target` build.

**Fix.** Rebuild the chain from the compiler stage; `build-gcc.sh` now builds
libsanitizer when host == target. A partial rebuild on older images fails on
purpose: `--from-stage sdk|media|android` at the android swap, and a runtime-lane run
on the published android images at the wrapper smoke. Mechanism, gates and cost:
[`cross-build-verification.md#the-native-gcc-ships-libsanitizer`](cross-build-verification.md#the-native-gcc-ships-libsanitizer).

### A Jetson GPU container sees no GPU

**Symptom.** `unresolvable CDI devices nvidia.com/gpu=all`; or `NvRmMemInitNvmap failed: error Permission denied` then `No CUDA GPUs are available`; or `OCI runtime create failed: unknown version specified`.

**Cause.** Rootless nerdctl on Tegra: the CDI spec is hidden by rootlesskit's `/run`, the GPU nodes belong to the host `video` group a rootless process drops, and Ubuntu's `crun` is too old for containerd 2.x.

**Fix.** The three flags and the crun install: [`linux-host-setup.md` § B2b](linux-host-setup.md#b2b-a-gpu-container-on-a-jetson-with-rootless-nerdctl).

### A USB camera delivers half its frame rate

**Symptom.** A V4L2 capture sits at exactly 15 fps while the camera advertises 30.

**Cause.** `CAP_PROP_BUFFERSIZE=1`: with one V4L2 buffer the camera cannot capture while the last frame is dequeued.

**Fix.** Leave the buffer count alone and hand on only the newest frame from a capture thread, as [`linux/jetson-webcam/app.py`](../linux/jetson-webcam/app.py) does.

### A push leaves the repo bare: `core.bare and core.worktree do not make sense`

Every git command prints the warning above, `git status` stops with
`fatal: unable to set up work tree using invalid config`, and `git check-attr` finds
nothing. The gitdir's `[core]` section ends in `bare = true`.

**Cause 1: hook variables.** Git exports `GIT_DIR`, `GIT_WORK_TREE`, `GIT_INDEX_FILE` and
`GIT_PREFIX` to hooks. Pre-push mutation fixtures ran `git -C <tmp> init` with them set
and re-initialised the real gitdir, guessed bare when its path does not end in `/.git`.
Pre-push now clears them, mutation-tested as `mutations.push-clears-git-env`.

**Cause 2: an empty fixture path.** A loaded host left `CB="$(_fam_repo ...)"` empty, so
`git -C ""` acted on the real checkout: a local `main`, a commit deleting every file, a
switched `HEAD`, `core.bare = true`. A `git` shim the harness puts
on `PATH` refuses `-C ""` and fails the suite, renovate fixtures fail on an empty path, and
`run-tests.sh` fails a suite whose report finds `core.bare` or `HEAD` changed.

**Fix.** `git config --file <gitdir>/config core.bare false` (`<gitdir>` from the checkout's
`.git` file), then switch back and delete any stray branch.

### A push stalls on a Chrome suite, then fails with a vacuous bite

`git push` sits for five minutes and more, then prints
`baseline test already fails unmutated (vacuous bite)` for a `test-docs-sidebars.sh`,
`test-check-live-site.sh` or `test-webgpu-canvas-readback.sh` recipe, with a node timer
stack in the excerpt. CI is green on the same commit.

**Cause.** Chrome waited on the host's locked GNOME keyring, so every page over HTTP stalled
and the suite's cases timed out. `launch()` now passes `--password-store=basic`
([docs-sites.md](docs-sites.md#a-locked-keyring-stalls-every-http-page)).

**Fix.** Chrome suites now run before a push. Only a suite that needs a real WebGPU adapter goes to CI,
through `--delegate-webgpu`, which prints the count. It does the same for a `pwsh` recipe on a host without `pwsh`. Run them here only
through the image; see
[the pre-push hook](mutation-gate.md#the-pre-push-hook).

### A cross-built Rust tool links the build host's libbz2

**Symptom.** A `cargo install --target riscv64gc-unknown-linux-gnu` of wasm-pack dies
at the link: `riscv64-linux-gnu-ld.bfd: cannot find -lbz2`, after `skipping
incompatible /usr/lib/x86_64-linux-gnu/libbz2.so`. Reproduced in the
probe for the cross-built web-lane tools; `lzma-sys` fails the same way.

**Cause.** `setup_linux_cross_env` exports `PKG_CONFIG_ALLOW_CROSS=1`. The build
scripts of `bzip2-sys` and `lzma-sys` probe pkg-config (`bzip2`, `liblzma`) first,
find the build host's `.pc` file, and hand its x86-64 library to the target link.
Natively the same probe is deterministic but depends on which `-dev` packages the
stage happens to carry.

**Fix.** Force the vendored static C for the cross and native paths: `BZIP2_NO_PKG_CONFIG=1`,
`LZMA_API_STATIC=1`, and `ZSTD_SYS_USE_PKG_CONFIG` unset (`wlt_c_env` in
`06-packaging/web-lane-tools.sh`). The C environment is part of the tools' cache
key, and their gate refuses any `NEEDED` outside libc's own family, so a regression
fails the build instead of shipping. `WEB_LANE_TOOLS_SOURCE=legacy` is exempt on
purpose: it is the old build verbatim, pkg-config probe and all.
docs/consumer-image-contract.md#building-the-web-lane-tools-from-source

### Native Rust/Dart fixture compilation fails inside sccache

**Symptom.** `test-ort-plugin-rust.sh` fails its real Dart/HIP probe compiles with
`sccache: error: failed to execute compile` and `Compiler not supported: "failed
to write temporary file"`. The Rust policy/module tests may already have passed.

**Cause.** The shared fixture compiler invoked bare sccache, bypassing the
canonical launcher's cache-internal retry and direct-compiler fallback. This
routing defect is reproduced independently; the underlying daemon temporary-file
failure does not by itself establish a stale TMPDIR or any other server cause.

**Fix.** Import the canonical cache owner, require its launcher APIs, initialize
the parent-shell address and resolve the guarded launcher in
`isolated-helper-compile.sh`. Keep optimized C and ASAN C++ flags, raw compiler
errors and captured command/cache statuses. Guard the required environment call
explicitly before resolution; the launcher-policy suite checks that boundary too.
A policy scanner must canonicalize its root before excluding test paths, with a
planted bare-call control proving the scan observes production inputs.
Run the cache-routing controls plus
the original clock and Rust/Dart suites; a fake cache failure proves routing,
not daemon health, cache performance or application inference.

### HailoRT's configure is slow while the cache looks healthy

**Symptom.** arm64's Hailo `RUN` spends most of its time before CMake generates
(384 s of 595 s in one lane), yet every compile the cache counts is a
hit. The nested `external/protobuf-build/CMakeCache.txt` has no
`CMAKE_CXX_COMPILER_LAUNCHER`. Now a build can stop instead, with
`[hailo] ERROR: the nested build compiled N objects and the cache saw R requests`
or `... no longer spawns its nested build through 'env -i HOME=$ENV{HOME} ...'`.

**Cause.** HailoRT compiles a host protobuf inside its own configure, under
`env -i`. The launcher environment `setup_ccache` exports never reaches that
build, whatever the resolver decides. Two shapes seen while fixing it:

- `sccache --show-stats` fails with `Mismatch of client/server versions?` (`tag
  for enum is not valid`). A clean `PATH` puts `/bin` first and finds the distro
  sccache 0.13; when no server answered it, it started a 0.13 server on the socket
  the pinned 0.17 client then talks to.
- The probe sees 0 requests after another user's run in the same container.
  `SCCACHE_ERROR_LOG` is `/tmp/sccache.log` for every user, and under
  `fs.protected_regular=2` the second user, root included, cannot open the first
  user's file, so its server does not start.

**Fix.** `HAILO_NESTED_CACHE=carry`, the default, carries the cache environment
and the parent's own `sccache` into that build, and its gate stops a `carry`
build the cache did not reach. `HAILO_NESTED_CACHE=off` is the pre-carry build. Run the probe in a fresh container, or give each user its own
`SCCACHE_ERROR_LOG`.
[The carrier and its gate](hailo-support.md#the-nested-build-cache-and-pyhailort-two-switches).

### android LiteRT: `headers do not match LITECORE_SHA256` after an HTTP 403

**Symptom.** `[android-litert 2/2]` fails on the LiteCore checksum, though no archive arrived.

**Cause.** Samsung's portal answers HTTP 403 for the pinned archive, and the helper called every failure a checksum mismatch.

**Fix.** `LITERT_SAMSUNG_DISPATCH=0` skips the fetch; at 1 the message names the download or the checksum ([the switch](qnn-linux.md#the-samsung-exynos-dispatch-is-off)).

### LiteRT wheel: `'tensorflow/python/lib/core/pybind11_lib.h' file not found`

**Symptom.** `[litert 3/4]` builds the libraries, then the wheel fails in `interpreter_wrapper_pybind11.cc`.

**Cause.** v2.5.0's CMake fetches single TensorFlow headers, and its list lacks this one.

**Fix.** Patch 002 adds it at the hash LiteRT's Bazel shim pins ([entry 126](upstream-patches-ml.md#126-litert-the-cmake-header-list-lacks-pybind11_libh)).

### android GenAI: `Expected the ONNX Runtime library to be found at …/jni/arm64-v8a/libonnxruntime.so`

**Symptom.** GenAI's CMake configure stops there in the android-onnx stage.

**Cause.** On Android, GenAI's `cmake/ortlib.cmake` reads `ORT_HOME` as an ORT AAR: `headers/` and
`jni/<ANDROID_ABI>/`, not `include/` and `lib/`.

**Fix.** `genai_android_stage_ort` (`build-genai-android.sh`) stages that layout.

### Cerbero: `Checksum for … spandsp-0.0.6.tar.gz is 'eed29aa6…'`

**Symptom.** `android-gstreamer` stops at `Recipe 'spandsp' failed at the build step 'fetch'`, on
every arch, with a checksum that is not the recipe's `cc053ac6…`.

**Cause.** The recipe's host `www.soft-switch.org` redirects to an unrelated site since October 2026,
and curl saves that site's HTML page under the tarball's name. The checksum did its job.

**Fix.** `cerbero_redirect_source_host` (`build-android-from-source.sh`) rewrites a dead host in every
recipe that names it. For spandsp the replacement is `https://gstreamer.freedesktop.org/src/mirror/`,
which serves the 2014 tarball with the recipe's checksum. Before adding a redirect for another dead
host, download from the replacement and compare its sha256 with the recipe's `tarball_checksum`, and
never edit the checksum to match what came back.

### Cerbero: a fetch hangs for hours on a stalled mirror

An `android-gstreamer` fetch sits at one recipe while the other arches pass it, and its
`curl` holds an open socket that sends no further byte. Cerbero's curl line has `--connect-timeout 20` and `--retry 2` but no stall
timeout, so a mirror that stops sending never fails and nothing retries or falls over to the
freedesktop mirror.

`cerbero_fetch_package_retry` now writes `speed-time = 60` and `speed-limit = 1024` into a
`.curlrc` under `CERBERO_HOME` and exports `CURL_HOME` to it: curl reads that file for every
call without `-q`, cerbero's included, and ends a transfer under 1 KB/s for 60 s, which
cerbero's own retry and mirror list then handle. A hung fetch in a running build is ended by
`kill -TERM` on that one `curl` (not the chain); cerbero retries the URL and then its mirror.

### Cerbero: a checksum fails once

**Symptom.** One arch's `android-gstreamer` stops at `Recipe '<name>' failed at the build step 'fetch'`
with a wrong checksum, while the other arches fetched the same file. Once, riscv64 got
`41516c51…` for `sqlite-amalgamation-3490100.zip`. Fetched again by hand, the file had the recipe's
checksum, with and without Cerbero's user agent.

**Cause.** The host answered one request with something else under HTTP 200. Cerbero tries its
`extra_mirrors` only when a download itself fails. A checksum failure moves the file aside as
`.failed-checksum` and is fatal on the first try (`cerbero/build/source.py`, `fetch` and `verify`).

**Fix.** `cerbero_fetch_package_retry` runs `fetch-package gstreamer-1.0` up to three times, 30 s apart,
before `package`. Only downloads repeat, and the checksum stays the gate. A host that is gone for good
fails all three tries; see the spandsp entry above for that case.

### `sccache-evict.service` fails with `sort: write failed: 'standard output': Broken pipe`

**Symptom.** The hourly size cap fails after about two minutes, `journalctl -t sccache-evict` shows no
`deleted … objects` line, and the bucket stays over `CAP_GB` and keeps growing.

**Cause.** The `awk` that picks the objects left with `exit` once it had enough. `sort` then died of SIGPIPE, and
`set -o pipefail` ended the script before `s5cmd run`. Under the cap the script exits earlier, so nothing showed
until the bucket first needed evicting.

**Fix.** `awk` reads to the end of the list and only stops printing. Install the script again
([size cap](../linux/sccache-s3/README.md#4-the-size-cap)); the next run works off the backlog. `test-sccache-evict.sh`
holds this. A run of 230,000 objects took 21 minutes, and `df` falls only after Garage's GC has followed the bucket
size, so check `garage stats` before reading a flat `df` as a failed run.

### `disk-guard.sh`: `write error: Broken pipe` in a chain run as a systemd unit

**Symptom.** A chain started through `run-user-unit.sh` logs `write error: Broken pipe` from the disk guard's image listing.

**Cause.** The listing was piped into `head -1`. A systemd unit ignores SIGPIPE, so the producer outlived the closed pipe and its next `printf` failed.

**Fix.** `_disk_guard_image_candidates` reads the listing whole and stops after its count; `test-disk-guard.sh` runs it with SIGPIPE ignored. A script a unit may run never closes a pipe early.

### `sccache-evict` warns `no reads recorded from Garage's request log`

**Symptom.** An eviction logs `0 read records` and the `warning` line, or `Garage's request log is
unreadable`. The retention window in the log is short, and the heavy stages miss after every eviction.

**Cause.** The eviction went by upload date, so the most used objects went first. Either Garage logs below
`info` (`RUST_LOG` in `garage.service`), its lines reach the journal under another unit than `garage.service`,
or `journalctl` failed.

**Fix.** `journalctl -u garage -n 20 | grep 'GET /sccache/'` during a build must print lines. Restore
`RUST_LOG=garage=info`; the next run reads from its cursor
([size cap](../linux/sccache-s3/README.md#4-the-size-cap)). `test-sccache-evict.sh` holds the parsing.

### `Using ccache: /usr/bin/ccache` in a build that should use sccache

**Symptom.** A CMake step prints `-- Using ccache: /usr/bin/ccache` while the log says
`[CACHE] CMAKE_C_COMPILER_LAUNCHER=/opt/scripts/core/sccache-launcher.sh`, and the step's
`sccache-stats|` line counts far fewer requests than it compiled. Now the build
stops instead: `ERROR: [CACHE] <build dir>: CMAKE_CXX_COMPILER_LAUNCHER is /usr/bin/ccache, not
/opt/scripts/core/sccache-launcher.sh; a subproject replaced the compiler cache`.

**Cause.** A fetched subproject (pthreadpool and XNNPACK, under ONNX Runtime, LiteRT and
PyTorch) finds ccache itself and FORCEs it into the launcher cache entries, which beats both the
environment and a `-D` launcher.

**Fix.** Pass the configure `append_cmake_compiler_cache_pin`'s defines, which add
`CCACHE_BINARY`, and gate it with `cmake_assert_compiler_cache_pin`.
[The trap and the gate](build-cache-tiers.md#a-subproject-that-forces-its-own-launcher).

### `import hailo_platform` fails: `_pyhailort` is a 4 KB module

**Symptom.** In an image built before the `HAILO_PYHAILORT_IPO` switch, or with
`HAILO_PYHAILORT_IPO=upstream`: `import hailo_platform` fails, and
`_pyhailort.cpython-314-<arch>-linux-gnu.so` is about 4 KB. `readelf --dyn-syms`
lists no `PyInit__pyhailort`, only a `__gnu_lto_slim` object. The build date does
not say which build an image had; the module does. With the switch at its default,
`off`, the build stops instead: `[hailo] ERROR: ... does not export PyInit__pyhailort`.

**Cause.** Upstream forces IPO in pyhailort's CMake. GCC writes slim LTO objects,
and lld, the linker `setup_lld_linker` selects, cannot read them, so the link
yields a module with no code.

**Fix.** `HAILO_PYHAILORT_IPO=off`, the default, patches the forced IPO out of
the cached source. [pyhailort](hailo-support.md#pyhailort).

### `cmake --list-presets`: `Unrecognized "version" field`

**Symptom.** On the host, not in a container:

```
CMake Error: Could not read presets from C:/GitHub/BeschleunigerBallett:
Error: @2,13: Unrecognized "version" field
```

**Cause.** BeschleunigerBallett's `CMakePresets.json` is `"version": 10`, which CMake reads
from 4.1 on; the host's CMake is older (3.29 on the dev box).

**Fix.** Configure in the family image, whose CMake is the `versions.env` pin, or on Windows
through the repository's `Build-Windows-Container.ps1`. The presets themselves can still be
read from the file.

### `cmake --preset`: `File not found` for `KataglyphisPresets.json`

**Symptom.** Every preset command in a C++ consumer stops before it configures:

```
CMake Error: Could not read presets from /workspace:
File not found: /workspace/third_party/ANTfrastructure/cmake/presets/KataglyphisPresets.json
```

**Cause.** The consumer's `CMakePresets.json` includes the hub's base presets. The hub
submodule is not checked out, or its pin predates the base file.

**Fix.** Run `git submodule update --init third_party/ANTfrastructure`. A pin older than the
base file needs the bump that came with the consumer's move onto it
([`cmake/README.md`](../cmake/README.md#presets)).

### `set: pipefail\r: invalid option name`

**Symptom.** A script from a Windows checkout stops at its first line in the container, and
the message names neither the file nor line endings.

**Cause.** The checkout wrote the script with CRLF (`core.autocrlf=true`), so bash reads the
`\r` as part of the option name.

**Fix.** Pin shell scripts to LF in `.gitattributes` (`*.sh text eol=lf`, as here). git does
not rewrite an existing checkout, so once per clone:

```bash
git ls-files -z '*.sh' | xargs -0 rm -f && git checkout -- .
```

The hub's `crlf-guard` gate fails a tracked shell script whose working-tree bytes carry CR.

### A Flutter web app's `/icons/` 404 on Apache

**Symptom.** `manifest.json`'s `icons/Icon-192.png` answers 404 on the live site while the deploy lists it as uploaded, and `/icons/apache_pb.png` answers 200. **Cause.** Apache's default `Alias /icons/` serves its own directory, and `.htaccess` cannot undo it. **Fix.** Keep the icons in another directory (`web/app-icons/`); the web artefacts gate fails `web/icons/` on a site with a `web/.htaccess` ([`code-quality-tooling.md`](cpp-and-python-tooling.md#the-flutter-web-artefacts-gate)).

### Emoji draw as empty boxes on a self-hosted Flutter web app

**Symptom.** Emoji and symbols draw as boxes; the console says `Connecting to 'https://fonts.gstatic.com/s/notocoloremoji/...' violates ... "connect-src 'self' blob:"`. **Cause.** `--no-web-resources-cdn` does not cover the engine's fallback fonts, which it fetches from fonts.gstatic.com. **Fix.** Serve them from the site ([`linux/webserver/README.md`](../linux/webserver/README.md#fallback-fonts-from-the-site)).

### `env: 'vpython3': No such file or directory` in the riscv64 engine checkout

**Symptom.** The riscv64 flutter stage fails in `re_checkout` on a rebuild, after an earlier run got as far as gn.

**Cause.** The first gclient sync sets `core.hooksPath` to `engine/src/flutter/tools/githooks` in the cached checkout. Its `post-checkout` runs `vpython3` before `re_depot_tools` puts depot_tools on `PATH`.

**Fix.** `re_checkout` runs its checkout with `core.hooksPath=/dev/null`. The regression case is `re_checkout lands on the commit when a cached checkout carries a hooksPath` in `linux/scripts/tests/test-riscv64-flutter-engine.sh`.
