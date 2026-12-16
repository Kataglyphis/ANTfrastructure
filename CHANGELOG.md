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

## 2026-12-16 — The 2026-12-15 batch passes the gates develop's merge broke

- `lib/git-hooks-check.sh` and `lib/needs-verdict.sh` source `log-bootstrap.sh`, as every `lib/` module must; the verdict jobs' sparse checkouts carry it.
- `pester-lane` gets its row in the slug table of `cross-build-verification.md`.
- `merge_append_only.py` and `test-merge-append-only.sh` pass the full ruff ruleset and the type check.
- Two develop gaps: the nvidia `cuda-repo-cleanup` RUN and the slim package RUN mount `platform.sh` beside `ubuntu-mirror.sh`, and the slim RUN mounts the `asset_mirror` secret (`test-layer-order`, `test-asset-mirror`); the `Dockerfile.package` pin in `gpu_source_profile.py` follows the 48G cache cap.

## 2026-12-15 — The cross chain pushes only with `--push`

- A dev host started `build-cross-chain.sh --target-arches arm64 --to-stage runtime` without `--no-push`; it would have pushed stage tags to ghcr and was stopped in time. Pushing was the default.
- A build run now names `--push` or `--no-push` (or `CROSS_NO_PUSH=1`), or stops before it builds; both together stop too. `--describe-chain` and `--verify-chain` need neither. `--push` keeps the old default byte for byte. No CI workflow runs the chain, so CI is unchanged.
- Callers: `chain-latest.sh` passes `--push`, the autopilot already passes `--no-push`, `make cross-build`/`cross-stage` take `CHAIN_PUSH`. No consumer calls the chain.
- `test-chain-push-optin.sh` (real entry point, dry runs), seven mutants (`lib.chain-push-*`, `lib.chain-latest-opts-in-push`); [`linux-cross-builds.md` § Push and publish rules](docs/linux-cross-builds.md#push-and-publish-rules).

## 2026-12-15 — The comment-size and code-dupes gates pass again after #811

- `TestHarness.psm1` loses the stale two-line comment above `New-TestToolShim`; its why, the colon split under `pwsh -File`, stays in the one line left.
- `WindowsWslc.Maintenance.Tests.ps1` writes its session disks with `Write-TestFileTree`, the shared fixture helper, instead of a copied directory loop.
- The `packaging.ort-loader-resolved-root` mutant finds the joined `if` that #812 left in `verify_ort_loader_trace.py`, so the pre-push staleness check passes again.

## 2026-12-15 — `python-static --strict` reports no ruff finding

- The nine findings the strict report listed are fixed: three import blocks sorted (I001), four `noqa: E402` that no gate enables removed (RUF100), `Pattern` from `re` (UP035) and one nested `if` joined (SIM102). No behaviour changes.
- Headings in this file that had lost their blank line get it back.

## 2026-12-15 — Three Windows-flavoured suites pass on Linux too

- `WindowsWslc.Maintenance`, `WindowsSlang.Common` and `CrossBundle.Common` failed 15 cases on Linux, all in their fixtures: `.cmd` fakes, `\`-joined paths and two Win32-only calls.
- `New-FakeToolShim` writes an executable sh shim off Windows (`-PassThru` returns its path); the new `New-TestPwshTool` makes a fake native command from a pwsh body. The slangc, cmake and wslc fakes use them.
- Expected paths come from `Join-Path`, which is what the modules build. `Enable-WslcSparseDisk` calls `fsutil` through the new private `Set-WslcSparseFlag`; the suite mocks it and `Get-FileAllocatedBytes`. A real fsutil and `GetCompressedFileSizeW` are no longer exercised by the suite.
- The Wslc suite drops its `runs on the Windows lane` marker, so its 14 mutants run on the Linux shards.

## 2026-12-15 — The compiler cache cap is 48G on every Linux arch

- `buildctl du` showed the `sccache-amd64` mount full at 32.4 GB; the amd64 media log at develop `5a479554e` warned `cache full (29450 of 30720 MiB)`, and opencv (1306) and the ROCm torch wheelhouse (467) missed on objects LRU had evicted, which the run at `4601580fe` hit again. riscv64 used 8.4 GB, arm64 5.4 GB.
- `CCACHE_MAXSIZE` and `SCCACHE_CACHE_SIZE` move from 30G to 48G in `Dockerfile.base` (ENV and `config.toml`), `Dockerfile.package` and the Hailo `RUN`; `compiler-cache.sh`'s defaults move from 10G to 48G and own the value, and `base-image.sh`'s fallback follows. The `Dockerfile.base` edit rebuilds the whole chain once.
- `test-compiler-cache.sh` pins base's ENV, its `config.toml` size and `base-image.sh`'s fallback to the library; three mutants (`sccache.cap-*`); [`build-cache-tiers.md` § The compiler cache cap](docs/build-cache-tiers.md#the-compiler-cache-cap).

## 2026-12-15 — ORT Web builds through sccache and is mandatory on amd64

- The amd64 media runs at develop `5a479554e` and `4601580fe` shipped without ORT Web: every emcc configure probe of the WASM build failed (`Could NOT find Iconv`), and the step only warned. Cause: on a cold emscripten cache emcc builds its system libraries with `-Werror`, and sccache 0.21 appends `-fdiagnostics-color=always`, which clang leaves unused on a plain `.s` input (`emscripten_tempret.s`).
- `sccache-launcher.sh` adds `-Wno-unused-command-line-argument` to a clang call with a `.s` input. `ort_web_require_on_amd64` makes ORT Web mandatory on amd64 and refuses `ORT_WEB_REQUIRED=0` there; the delivery check runs on every amd64 media build.
- Proven in a CPU-limited container from the sdk image with emsdk 4.0.23: the cold-cache configure failed before and found Threads and Iconv after, with no compilation failure in sccache. The next amd64 chain proves the full WASM build. Four launcher cases, three cache-driver cases; nine new mutants and two re-anchored ones.


## 2026-12-15 — Pins: ruff 0.17.6 → 0.17.7

- `RUFF_VERSION` in `tool-pins.env` and the quality project's `"ruff==0.17.7"`, re-locked with the pinned uv 0.13.7;
  the SBOM row and both licence footers are regenerated.
- 0.17.7 reports nothing 0.17.6 did not: the full-ruleset sweep of `lint-python.sh` stays clean on all tracked files,
  and `python-static.sh --strict` lists the same nine Ruff findings on both versions.
- The consumers' copies follow in their own repos, or the consumer-pins gate fails there: OrchestrANT's
  `pyproject.toml` and ruff-pre-commit `rev:`, DocumANTation's `pyproject.toml`.

## 2026-12-15 — A clone without git hooks is named before it commits

- Subagent clones had no `core.hooksPath`, so their commits and pushes ran no gate, and nothing said so. A clone does not inherit the setting `make hooks` writes.
- `lib/git-hooks-check.sh` finds the hooks git would run (`core.hooksPath`, else the common `.git/hooks`) and looks for an executable `pre-commit`. `run-in-ci-image.sh` and `preflight.sh` refuse a hub clone without one and print the `git config` line; `run-in-ci-image.sh` on a consumer root warns once, as `run-lint-gates.sh` does. CI (`CI` set), the CI image container and a root that is no clone skip the check.
- `test-git-hooks-check.sh` (a copied hub over a fake engine, a consumer clone, the helper), nine mutants (`host.hooks-*`, `host.run-image-hooks-*`); [`gate-operations.md` § Where the gates run](docs/gate-operations.md#where-the-gates-run).

## 2026-12-15 — The riscv64 libcamera binding takes the target python .pc from PKG_CONFIG_PATH

- The riscv64 media stage of the develop chain failed again in libcamera: `ld.lld: error: /usr/local/lib/libpython3.15.so is incompatible with elf64-littleriscv`. The red build log was gone; `buildctl debug logs` recovered the step from BuildKit's build history.
- The 2026-12-11 note had the mechanism wrong. pkg-config searches `PKG_CONFIG_PATH` before `PKG_CONFIG_LIBDIR`, and the media stage's `PKG_CONFIG_PATH` names `/usr/local/lib/pkgconfig`, so reordering the cross file's `pkg_config_libdir` changed nothing.
- `cross_prepend_target_python_pkg_config_path` (`01-core/cross-python.sh`) puts the target Python's pkg-config dir first in `PKG_CONFIG_PATH`. libcamera calls it; the GStreamer monorepo's inline copy now calls it too. `cross_meson_pkg_config_libdir_python_first` and the `_meson_cross_pkg_config_libdir` hook are gone.
- Proven here: a Meson 1.12.1 cross setup in the `:latest` image with a staged target tree. Before the fix the python dependency took `-I/usr/local/lib/pkgconfig/../../include/python3.15`; after it, the target tree's. `test-cross-python-library-arch.sh` (12 assertions) runs a real pkg-config against both orders; the call-removal and append-instead-of-prepend mutants went red. Not proven: the riscv64 `_libcamera.so` link, which the next riscv64 chain run reaches.

## 2026-12-15 — Parallel branches merge CHANGELOG.md and mutations.json without a conflict

- Every pair of parallel pull requests conflicted in `CHANGELOG.md`, `docs/scripts/mutations.json` and the totals line of `docs/mutation-gate.md`, and a hand resolution left the totals stale until CI failed the `doc-numbers.*` mutants as vacuous bites.
- `merge=append-only` (`docs/scripts/merge_append_only.py`, registered by `make hooks`) keeps both sides' lines, ours first, when both insert after the same base line, and merges the rest of the file as git would. The manifest must still parse strictly, each entry one side's version of its id, every id once. Anything else stays a normal conflict.
- The new `pre-merge-commit` hook runs `test-doc-numbers.sh` when a merge changes the manifest, and stops a merge whose totals went stale.
- `test-merge-append-only.sh`, 14 mutants (`doc-numbers.merge-*`); [`parallel-branch-merges.md`](docs/parallel-branch-merges.md).

## 2026-12-15 — Every shebang file is pinned LF

- On a Windows clone (`core.autocrlf=true`) at develop `4601580fe`, run in the CI image, `test-onnx-wasm-passes.sh` failed 5/58 and `test-onnx-web-cache.sh` 25/79 with `env: $'python3\r': No such file or directory`. The extension-less python3 fixture `tests/fixtures/webgpu-native/node` had no LF attribute, so it was checked out CRLF. The same image ran both suites green from a WSL clone. That blocked the pre-push mutants `lib.onnx-webgpu-wasm-*` and `lib.onnx-wasm-proof-docker-*` on that host.
- `.gitattributes` pins the 43 unpinned `#!` files LF (`shared/python/**/*.py`, `linux/**/*.js`, `linux/**/*.sh.tpl`, the fixture). Preflight's `crlf-guard` now runs `verify-shell-eol.sh --shebang-attrs`, which fails on any tracked `#!` file that resolves neither `eol=lf` nor `-text`. It fails on the Linux runner too; consumers' calls are unchanged.
- Five `test-crlf-guard.sh` cases, one of them a `core.autocrlf=true` clone; four mutants (`crlf-guard.shebang-*`); [`gate-reports.md` § Every shebang file is pinned LF](docs/gate-reports.md#every-shebang-file-is-pinned-lf).

## 2026-12-15 — A hub pull request runs preflight and its own mutants, judged by `PR verdict`

- PR #755 (437bf875e) left a pull request only the cheap jobs, and PR #745 then merged a hadolint SC2283 red and six `lib.iree-*` survivors unseen.
- `linux-x64.yml` runs `preflight` on a pull request again, adds `pr-mutations` (`verify_mutations.py --push-range "origin/<base>...HEAD"`, the pre-push hook's selection) and an always-run `PR verdict` job over both and `submodule-cycles`, through `linux/scripts/pr-verdict.sh`. The nine shards stay nightly and unsampled. Owner decision: the one sampled CI run, scoped to the changed files ([the pull request check](docs/mutation-gate.md#the-pull-request-check)).
- `pr-verdict.sh` and `nightly-verdict.sh` share `lib/needs-verdict.sh`. `test-pr-verdict.sh`, the PR cases of `test-hub-nightly.sh`, fifteen new mutants (`linux-lane.pr-*`, `linux-lane.needs-verdict-*`, `linux-lane.hub-preflight-on-pr`); `linux-lane.hub-preflight-not-on-pr` is gone with the behaviour it pinned. The sharded section of `mutation-gate.md` drops its incident history, which this file keeps.

## 2026-12-15 — An object built without sccache fails the step

- The amd64 media log at develop `5a479554e` printed `Cache errors` 33, 6 and 25 and 16 "ran without the cache" compiles in green steps. On the host, with the pinned sccache 0.21.0, CMake and meson configure probes reproduce both: a probe for a missing header or a flag GCC lacks counts a cache error, and meson's `find_library` query (`-c --print-search-dirs`, no object) or a failing input counted a bypass. None of them lost a cache entry.
- `sccache-launcher.sh` now counts a bypass only when the direct run wrote its `-o` object, and logs the object with sccache's reason. `dump_compiler_cache_stats` names each one and returns 1, also on a cache read error; the media EXIT trap and `cmake_build_main` turn that into a red step. No budget, no allowlist.
- Proven on the host only; the next chain run proves the media steps. Three launcher cases, four report cases, one `cmake-build` case; six mutants (`sccache.bypass-*`, `sccache.report-fails-*`, `sccache.media-exit-report-fails-green-step`, `sccache.cmake-build-report-propagates`); [`build-cache-tiers.md` § What counts as a bypass](docs/build-cache-tiers.md#what-counts-as-a-bypass).

## 2026-12-15 — A Windows-only Pester test needs the Windows-lane marker

- Six `lib.iree-*` mutants survived on Linux shards: their killing assertions sat in an `if ($IsWindows)` block of a suite without the marker, so Linux skipped them.
- New preflight slug `pester-lane` (`verify_pester_lane.py`) fails on an `It`, `Describe` or `Context` only Windows runs in an unmarked suite, with file, line and the fix. It runs in the pre-commit hook's fast tier.
- It found six more suites. `Build.CargoRetry`, `CrashDump.Native`, `PythonApp.Msi`, `Msi.InstalledPath` and `WindowsGoogletest.Common` test Windows-only behaviour and no recipe names them, so they carry the marker. `Msi.LicenseMapping`'s two real-MSI tests move to the marked `Msi.LicenseTable.Tests.ps1`, so its 12 recipes stay on the Linux shards. `SourceBuild.IreeScratch` is fixed in #804, which this change builds on.
- `test-pester-lane.sh`, 14 recipes `pester-lane.*`; [`mutation-gate-windows-lane.md` § The lane-marker gate](docs/mutation-gate-windows-lane.md#the-lane-marker-gate-pester-lane).

## 2026-12-15 — Six IREE scratch mutants bite on Linux again

- The linux-x64 mutation shard 2 failed six `lib.iree-scratch-*` and `lib.iree-bulk-*` entries as survivors. Their cases in `SourceBuild.IreeScratch.Tests.ps1` sat behind `if ($IsWindows)` since the bulk dirs became junctions, so on Linux the suite passed with each guarantee removed.
- A portable case now drives `Resolve-IreeBuildDir` and `Clear-IreeBuildTree` against a stale mount and root. A `New-Item` stub records each junction, since off Windows `New-Item -ItemType Junction` makes nothing and reports no error. Five entries bite there.
- The real-junction cases moved to `SourceBuild.IreeJunction.Tests.ps1`, marked for [the Windows lane](docs/mutation-gate.md#the-windows-lane): `LinkType` reads `Junction` only on Windows. `lib.iree-bulk-check-counts-junctions` names that suite. All six bite in the CI image and on the Windows host.

## 2026-12-15 — The sccache seed no longer empties the cache it reads

- The first dry run of `seed-sccache-s3.sh` on the build host found 0 objects and left the chain's
  `sccache-amd64` and `sccache-arm64` cachemounts empty. Its builds passed `--no-cache`, and BuildKit
  0.35 resets every cache mount such a build touches. A probe on the host showed it: each `--no-cache`
  build got a new, empty record for the same id, with or without `ro`.
- The seed now forces its RUN with a per-run `SEED_RUN_ID` ARG instead, the nonce the Windows probes
  use. It refuses an arch whose `sccache-<arch>` record is missing or under 1 MiB, and an empty mounted
  cache fails the RUN. Five new mutants.
- `linux/sccache-s3/README.md` states the 300 GiB cap and 310 GiB quota the eviction unit sets.

## 2026-12-15 — A Linux host can seed the shared sccache bucket

- `linux/host-config/seed-sccache-s3.sh` is the Linux counterpart of `Copy-SccacheCacheToS3.ps1`.
  It reads the `sccache-<arch>` cachemounts in a read-only build, maps the disk layout to the S3
  keys, skips what the bucket holds, and has `--dry-run`. It refuses beside a running chain, and
  past half the bucket cap without `--allow-large`.
- `test-seed-sccache-s3.sh` covers the key map, the excludes, the skip, dry run, the refusal and
  the size guard; six new mutants.

## 2026-12-15 — The rootless units start at boot, and the host check fails when they would not

- A WSL host's cross chain failed after a distro restart with `no buildkit host is available`: `buildkit.service` was installed but never enabled. `containerd-rootless-setuptool.sh` enables a unit only if it is still healthy 3 s after its first start, and nothing in the hub enabled it later.
- `install-nerdctl-full.sh` now runs `systemctl --user enable --now` on an installed unit that is not enabled (a dry run names it and the fix). `verify-host-config.sh` fails, without `--strict`, on an installed unit that is disabled or stopped, and on a rootless host without `iptables`, which `run-in-ci-image.sh` needs inside WSL. The standalone installer receipts in `binfmt-probe-receipts.json` gain the `is-enabled` probe and its dry-run warning.
- `test-host-buildkit-enable.sh` (stubbed `systemctl`, ten cases), eleven mutants (`host.buildkit-enable-*`, `host.verify-*`, `host.shadow-path-excludes`); the shadow-`PATH` builder moved into the harness as `t_shadow_path`; [`linux-host-setup.md` § B3c](docs/linux-host-setup.md#b3c-install-rootless-into-homelocal-no-sudo).
- Two entries in [`linux-cross-failures.md`](docs/linux-cross-failures.md): the unit that was never enabled, and a WSL chain stopped by `instanceIdleTimeout` (`[general] instanceIdleTimeout=-1` in `.wslconfig`). The Linux check does not read `.wslconfig`: finding the Windows profile from WSL needs interop, which a test cannot stub without a new knob. The entry for `Terminal freeze` now names `run-user-unit.sh`, not `setsid`.

## 2026-12-15 — The pre-commit hook lints a staged Dockerfile

- hadolint SC2283 in `windows/Dockerfile.toolchain-builder` reached `develop` (fixed in #796, which this change builds on): no hook tier ran `dockerfile-lint`, so only CI saw it.
- `lint-dockerfiles.sh --staged <list>` lints the staged Dockerfiles of its own set, or the whole set when a gate input (`.hadolint.yaml`, `tool-pins.env`, the lint scripts) is staged; nothing staged, nothing linted. The hook calls it with its staged list and stops the commit on a finding.
- Cost in the CI image: 0.7-1.2 s for a commit without a Dockerfile, 3.9-5.9 s for one Dockerfile, 33-36 s for a staged gate input. `test-lint-dockerfiles-staged.sh`, two `test-precommit-hook.sh` cases, 8 recipes; [`mutation-gate.md` § The pre-commit hook's cost budget](docs/mutation-gate.md#the-pre-commit-hooks-cost-budget).

## 2026-12-15 — Mutation shard 5 fits its budget again

- Shard 5 of run 49589293112 was canceled at its 30-minute timeout. The cost table was stale, and two suites had slowed: `test-python-deb-depends.sh` (1,297 s per round, 34 recipes) and `test-bump-coverage.sh` (705 s, up from 173 s).
- `bump_coverage.spec_extras` built one regex per key and spec, 678 keys deep, and thrashed `re`'s cache. One overlapping lookahead now finds every quoted literal: `classify()` takes 0.24 s, down from 3.28 s, with identical output. In the CI image the suite fell from 1,012 s to 389 s on the same loaded host. Mutant `lib.bump-coverage-quoted-literals-overlap`.
- `test-python-deb-depends.sh` has `-k elf|minimums|symbols` sections, and each of its 34 recipes names the cheapest section that bites it (16 symbols, 10 minimums, 8 elf). All 40 deb and bump recipes bite in the CI image; the deb command's round fell from 1,297 s to 763 s by the per-recipe costs measured there.
- `mutation-costs.json` was refreshed with `mutation_shards.py --from-log` from 45 job logs of five recent runs plus the CI-image proof of the new sections, and the tool now writes LF on Windows too. No timeout or entry changed; the plan estimates 5,155 s per shard. [`mutation-gate.md` § The shard plan](docs/mutation-gate.md#the-shard-plan).

## 2026-12-15 — A failed Arm NN build fails its RUN, and Arm NN configures under CMake 4.5

- The arm64 media armnn step ended `DONE` after a failed configure (chain at `5a479554e`). Its RUN chained the ACL, Arm NN and verify scripts with `&&` and ran the sccache drain after them. Bash ignores `set -e` for a non-final `&&` member, so the drain's 0 became the step's status. The scripts' EXIT traps were not involved.
- The armnn RUN and the LLVM RUN's `apt-get update && apt-get install` now use `;`. The new `run-and-lists` preflight gate fails any `set -e` RUN where a later command would hide a failed `&&` member. It found those two and nothing else in the Linux Dockerfiles.
- CMake 4.5 rejects Arm NN v26.12's unquoted, empty `source_group` name (`profiling/common/src`). `patches/armnn/001-quote-source-group-name.patch` quotes it; the real v26.12 source fails to configure under 4.5.1 without it and passes with it.
- `test-run-and-lists.sh` (35 assertions, the real armnn RUN with a failing stub build among them) and `test-armnn-source-group-patch.sh`; 11 mutants (`run-and-lists.*`, `lib.armnn-*`). [linux-cross-failures.md](docs/linux-cross-failures.md#a-run-logs-a-failure-ends-done-and-a-later-copy-reports-optarmnn-not-found).

## 2026-12-15 — The Slang drivers can decorate the SPIR-V Position output Invariant

- A C++ consumer's forward pass tests the depth its prepass wrote, with a second pipeline over the same vertex shader. lavapipe compiles each vertex stage with its fragment stage, so the two depths could differ by an ulp; `Invariant` on `Position` forbids that, and `slangc` cannot emit it (shader-slang/slang#14772).
- A manifest's `spirvInvariantPosition: true` makes `slang-compile.sh` and `WindowsSlang.Common` patch each SPIR-V module after `slangc`: every Output `BuiltIn Position` gains `Invariant`, then `spirv-val` checks the module. A rejected module fails the run and is deleted.
- Four `test-slang-compile.sh` cases, four Pester cases, two mutants (`lib.slang-invariant-*`); [`slang-shader-compilation.md` § Invariant Position](docs/slang-shader-compilation.md#invariant-position).

## 2026-12-15 — The rootless binfmt unit finds a `$HOME/.local` stack

- On a WSL host with nerdctl-full in `~/.local`, `rootless-binfmt.service` failed at every start with `containerd-rootless-setuptool.sh not found`: a user unit starts with systemd's PATH, which has no `~/.local/bin`.
- `setup-rootless-binfmt.sh --install-service` writes `Environment="PATH=…"` into the unit: the directories of the setup tool and nerdctl, then the system directories. It refuses to install when either tool is not on PATH.
- Tests in `test-binfmt-service-path.sh`; three mutants (`lib.binfmt-unit-path-*`).

## 2026-12-15 — An agent frees finished agent scratch on its own

- The owner wants periodic build output reclaimed without stepping in. Old clones, worktrees and build trees under `C:\GitHub\_agents` had grown to about 78 GB, and no rule covered them.
- `Clear-DiskSpace.ps1 -ScratchRoot DIR` (repeatable, `;`-joined) treats each child of DIR as agent scratch. A child goes once it is idle for `-ScratchOlderThanDays` (7), no running program starts from it, and every git tree in it is finished: no changes, no stash, no commit that no remote has, and no worktree outside it. A failing git call keeps it. The check runs again just before the delete. A scratch root that is a checkout or a protected root refuses the run.
- The delete loop now skips every entry the plan marked KEEP. Before, it relied on the link check alone.
- `reclaim-build-space.sh --windows-scratch-root=DIR` passes the root through from the WSL timer.
- `windows-disk-usage.md` § When the agent reclaims on its own names the two commands an agent runs without asking.
- Tests in `DiskCleanup.UserScope.Tests.ps1` and `test-reclaim-windows-space.sh`; seven mutants (`windows-lane.cleanup-scratch-*`, `windows-lane.cleanup-delete-honors-keep`).

## 2026-12-15 — The image pull outlasts an account rate limit

- Five attempts over four minutes were not enough: on the next Windows run, GHCR refused every attempt while several
  lanes pulled with the same account at once. `Invoke-ContainerImagePull` now defaults to 9 attempts with waits capped
  at 300 s, about 23 minutes in all, and adds up to a quarter of each wait at random, so lanes limited together do
  not retry in step.
- `ContainerImage.PullRetry.Tests.ps1` proves the jitter and the default budget; three new recipes.

## 2026-12-15 — The Windows prologue retries a rate-limited image pull

- Three Windows runs of the consumers died in `prepare-windows-container-host`'s pull on `toomanyrequests` from GHCR, 4 s into the layer downloads, before any build. The pull was logged in: the consumers pass `GHCR_PAT`, and the login step reported `Login Succeeded!`.
- The step now calls `Invoke-ContainerImagePull` (`WindowsContainerImage.Common`): up to 5 attempts, 15 s doubling to at most 120 s, a log line per attempt, and the last exit code passed on. Downloaded layers stay, so a retry resumes.
- `Test-TransientRegistryError` classifies the output's last 40 lines with the bash classifier's pattern (`cross-stage-build.sh`), plus Windows' `forcibly closed` and `no such host`. `manifest unknown`, `unauthorized` and `denied` fail at once.
- New Pester suite `ContainerImage.PullRetry.Tests.ps1`, nine mutants (`lib.image-pull-*`).

## 2026-12-15 — The VC++ runtime closure ships the OpenMP runtime oneDNN imports

- The images from PR #745 build the amd64 chain ORT with the DNNL execution provider, and its `dnnl.dll` and `onnxruntime_providers_dnnl.dll` import `VCOMP140.DLL`, the MSVC OpenMP runtime. OrchestrANT's x64 and rocm bundles (jobs 152070316994 and 152188597785) failed `New-PythonAppBundle`'s import walk with 2 unresolved imports: the runtime closure searched only the redist's `Microsoft.VC*.CRT` folder, and `vcomp140.dll` lives in `Microsoft.VC*.OpenMP` beside it.
- `Get-MsvcRedistRuntimeDirectory` (`WindowsCrossBundle.Common`) lists a redist arch folder's CRT and OpenMP folders. `Get-ProductDllSearchPath` uses it, so every consumer closure finds `vcomp140.dll`. `Get-MsvcRedistSearchPath` does the same without a VS developer shell: the CRT folder it finds in the VS install or is given, plus the OpenMP folder beside it. `New-PythonAppBundle.ps1` takes its search path from it.
- `vcomp140.dll` ships under the MSVC runtime notice: it is Distributable Code in the same redist tree. The notice pattern (`WindowsMsvcRuntimeNotice.Common`), the CPack filter (`kataglyphis_install_msvc_runtime_notice`) and the notice text name it; `vcomp140d.dll` stays out.
- Tests in `PythonApp.BundleStaging.Tests.ps1`, `Msvc.RuntimeNotice.Tests.ps1`, `CrossBundle.Common.Tests.ps1` and `test-cmake-windows-arch.sh`; nine mutants, all caught.

## 2026-12-15 — `run-in-ci-image.sh` in WSL prefers the distro's own engine

- PR #745 made the runner default to `wslc.exe` whenever the host was not plain Linux and wslc answered. In a WSL distro with wslc installed, every run from a checkout on the ext4 disk then stopped with `is not on a Windows drive, so wslc cannot mount it`, and the S3 level was off under wslc.
- Without `--engine`, a WSL distro now takes `nerdctl`, then `docker`, whichever answers `info`, and falls back to `wslc.exe` only when neither does. Git Bash keeps wslc; an explicit `--engine` always wins.
- WSL is detected from `uname -r` instead of `/proc/version`, so the suite fakes a WSL distro on any Linux runner; its two cases that skipped off WSL run everywhere now.
- Tests in `test-run-in-ci-image-wsl.sh`, five mutants (`host.run-image-wsl-*`, `host.run-image-engine-must-answer`), all caught.

## 2026-12-15 — The daily reclaim removes finished work clones and watches the Windows drive from WSL

- `reclaim-build-space.sh --work-clones` (new `linux/host-config/reclaim-work-clones.sh`) removes a clone in `~/.cache/*/` (or `--clone-root`) only when it is merged into origin's default branch or deleted on origin, clean, pushed, unwritten for 3 days, used by no process and mounted by no running container. Its own `<name>-sccache` and `<name>-build` volumes go with it. Origin is read with `ls-remote` and a quarantined fetch under a timeout; a failure keeps the clone. `~/GitHub` is never touched.
- `--windows` (new `linux/host-config/reclaim-windows-space.sh`) acts below 100 GB free on `/mnt/c`: `Clear-DiskSpace.ps1 -UserScopeOnly`, then unused Windows container cache and images through `docker.exe` when its engine runs Windows containers. A Windows build or a running Windows container skips it; it never compacts the WSL disk or stops WSL. It logs to the journal and to `claude-logs`.
- `Clear-DiskSpace.ps1` gains `-UserScopeOnly`, `-BuildTreeRoot`, `-BuildTreeLeaf` and `-BuildTreeOlderThanDays`; a build tree is aged by its newest file.
- The timer runs both steps (`--min-free-gb=300 --work-clones --windows`). New suites `test-reclaim-work-clones.sh`, `test-reclaim-windows-space.sh` and `DiskCleanup.UserScope.Tests.ps1`; new mutants. Docs: the new [`automatic-reclaim.md`](docs/automatic-reclaim.md), linked from [`linux-host-setup.md` § B7a](docs/linux-host-setup.md#b7a-automatic-reclaim).

## 2026-12-15 — A Rust staticlib on Windows links `synchronization`, and Corrosion sees rustc's native libs again

- Rust 1.100's std calls `WaitOnAddress` and `WakeByAddressSingle`, which live in `synchronization.lib`. The C++ consumers' clang-cl debug link failed on the new Windows image with `undefined symbol: __declspec(dllimport) WakeByAddressSingle`.
- `kataglyphis_configure_corrosion_target` (`cmake/CorrosionToolchain.cmake`) adds `synchronization` to the Windows link set. Test in `test-corrosion-toolchain.py`, mutant `cmake-corrosion.windows-links-synchronization`.
- The fixed list was all the link ever got. `windows/scripts/cargo-retry.cmd` merged cargo's stderr into stdout, so Corrosion never read rustc's `native-static-libs` note. Its stderr now stays stderr; new Pester suite `Build.CargoRetry.Tests.ps1`.

## 2026-12-15 — `windows-failures.md` splits into eight topic pages

- `docs/windows-failures.md` (20,087 words) splits by topic into itself and seven `windows-*-failures.md` pages, each under the 3000-word page cap. Entries move verbatim, except that some dashes and semicolons in the `DONE 2841.2s` and AArch64 entries become full stops, so those two pages meet the new-page prose limits. Every link to a moved anchor names its new page. `failure-modes.md` lists the pages.

## 2026-12-15 — The arm64 final stage trims Flet with the host CPython; PR #745's gates

- Arm64 run `20261215-003516` failed in `final`: `Invoke-FletTrim` could not find `C:\opt\OrchestrANT\.venv\Scripts\python.exe`. The cross lane drops the torch stage that makes that venv. The trim now runs with `$env:PYTHON_BUILD_BIN\python.exe`; test in `FletClient.Install.Tests.ps1`, mutant `flet-build.dockerfile-trim-python-venv-back`.
- `Test-PyavClangToolchain.ps1` is split into functions; its script body was at cyclomatic 19, over the limit of 15.
- 45 mutation ids move into declared families (`gst`, `variant-chain`, `rocm-stack`, `host`, `flet-build`), so the gate-registry check passes without new declarations.
- `OrtWebGpu.ps1` builds the ORT path with a backslash instead of `Join-Path`, which fails on Linux for a `C:` path.
- The mutation gate gets a Windows lane. PR #745's first mutation run failed 50 entries in one shard: 91 new recipes named suites that fail on Linux before any mutation (Pester absent, Win32 behaviour, `C:` paths). A suite marked `# mutation-gate: runs on the Windows lane` now goes from the Linux shards to the new `mutations-windows` job in `windows-x64.yml`, which runs `verify_mutations.py --windows-lane` with Pester 6.2. 18 suites carry the marker; GstreamerWebRtc and Stevedore.Delegation.Inventory were ported instead. Tests in `test-mutation-lane.sh`, six mutants, all caught. Six recipes ran a bash suite with `sh`; they use `bash` now.

## 2026-12-14 — Windows re-uploads failed S3 writes

- Arm64 run `20261214-220443` failed in `media-merge` (GStreamer): `sccache-s3-check| FAIL: 37 write(s) to the S3 level failed, and this lane re-uploads none`. The server log shows `write close failed Unexpected (temporary)` and os error 10054 from Garage, all between 22:25:38 and 22:26:23 UTC, while the rocm image upload ran. It is the second such stop after CPU run `20261211-120539`.
- The drain now does what the Linux lane has done since 2026-10-29: it reads the failed paths from the server log, fetches each object from the webdav level and PUTs it to S3 with a SigV4 request. The signer matches the Linux one on fixed inputs. The check passes only when every named object is back.
- Tests in `SourceBuild.SccacheS3Check.Tests.ps1` and seven mutants, all caught.

## 2026-12-14 — PyAV builds with clang-cl

- PyAV and its free-threaded twin were the one documented hole in the clang-cl rule: setuptools compiled them with MSVC's `cl.exe` and linked them with the first `link.exe` on `PATH`. They now get `cl`, `link` and `lib` shims for clang-cl, lld-link and llvm-lib, through sccache when a remote backend exists. On arm64 the target is a clang-cl argument, because sccache keys on the compiler's bytes and its arguments, and a target in the file name or in `CL` would let an arm64 compile hit an amd64 entry.
- `New-ForwardShim` is the shim module's general forwarder; `New-SccacheCompilerShim` is built on it, so the GStreamer RUN rebuilds once.
- `Assert-PyavClangLinked` fails the build when a PyAV module carries MSVC's Rich header, after the GIL wheel and after the twin. On the host it said no for an lld-linked module and yes for Python's own `_socket.pyd`.
- `Test-PyavClangToolchain.ps1` runs the same functions on the host: amd64 builds, imports and passes the gate; arm64 compiles to `0xAA64`. The arm64 link is proven only by the next chain, since the host has no ARM64 MSVC libraries. Tests and ten mutants, all caught.

## 2026-12-14 — The arm64 PyAV wheel links with MSVC

- Arm64 run `20261214-212137` failed in the FFmpeg branch at `6. pc gate + PyAV wheel`. setuptools ran `"C:\Program Files\Git\usr\bin\link.exe" /nologo ...`, and it answered `/usr/bin/link: extra operand '/LTCG'`. Under `DISTUTILS_USE_SDK` setuptools takes `link.exe` from the first PATH hit, and the FFmpeg script puts Git's `usr\bin` ahead of MSVC. Every amd64 PyAV link in the earlier chains took MSVC's `link.exe`; the arm64 lane is the first to meet Git's.
- The PyAV environment now puts the real `cl.exe`'s directory, which holds MSVC's `link.exe`, right after the shim. A test and a mutant, caught.

## 2026-12-14 — The rocm torch twin passes its import gate

- Rocm run `20261214-192100` fit the twin in its scratch (3.5 GB free at the start, 0.4 GB after the install), built it, and imported it with the GIL off. Then the gate failed: `no module of torch-2.15.0+rocm10.2.0-cp315-cp315t-win_amd64.whl imports python315t.dll`. The gate read only `.pyd` members, and torch's `_C.pyd` is a stub with no Python import. `torch_python.dll` carries it.
- For the torch twin, `torch/lib/torch_python.dll` importing `python3XYt.dll` now clears that finding, and no other. The rule lives in the torch script: the shared gate is mounted into toolchain and media, so changing it would rebuild both. The twin wheel moves to its store instead of being copied, since 0.4 GB would not hold a second copy. Tests and three mutants, all caught.

## 2026-12-14 — A chain run without -Stages finds its default stages

- `Invoke-BkVariantChain.ps1 -Variant rocm` stopped at once: `Get-BkDriverDefaultStage` is not recognized. The chain module never exported it, so every run without `-Stages` failed before a build. It is exported now. A test asserts that every chain-module function the entry script calls is exported. Mutant caught.
- The next start stopped at `-BuildArg '' is not in KEY=VALUE form`: an unbound `-BuildArg` reached the plan as `@($null)`. The plan drops empty entries now. Test and mutant, caught.
- `-Variant default -TargetArch arm64` stopped at `-Stages migraphx,llama needs -Variant rocm`: the chain named the driver's rocm-only stages on every variant. Each non-rocm variant now gets the list without them. Test and mutant, caught.
- The relaunch stopped at `-Stages torch is not available for -TargetArch arm64`: the same flaw, one stage further. The chain no longer fills in the driver's stage list. With no `-Stages`, the driver's own `-Stages` stays unbound, and it drops what a variant or arch cannot build. `Get-BkDriverDefaultStage` is gone. Tests and two mutants, caught.
- The rocm `rocm-1` stage hit `ActivateLayer 0x20` on the `torch-rocm-wheels` layer seconds after its commit; the driver's retry built it. Recorded as open on the rocm lane in `windows-failures.md`. The strict verdict re-graded rocm with `-NoCacheStage smoke-gate`: exit 0, no failure line, 296 passed, 2 skipped.

## 2026-12-14 — The rocm torch twin fits its scratch

- Rocm run `20261214-173456` built the GIL torch wheel with the cmake pin, then failed in `5. free-threaded twin` after 18 s: `failed to copy file ... MIOpen.dll to \\?\C:\b\venv-ft\...: There is not enough space on the disk. (os error 112)`. The host had about 225 GB free; the RUN's 20 GB scratch did not. uv had unpacked a second rocm trio and was copying it into the twin venv.
- Before the twin, the GIL wheel's build copy goes once the staged copy matches. The twin's uv hardlinks instead of copying, and only inside the twin. The trio downloads go once the twin venv has them. Each step logs `scratch free`. Tests and three mutants, all caught.

## 2026-12-14 — A graded variant uploads while the next one builds

- Owner standard: `Invoke-BkVariantChain.ps1` now pushes each graded variant through a `-PushOnly` child beside the next build by default; `-SerialPush` restores the in-build push. `-Repository` defaults to `IMAGE_REGISTRY_PREFIX`. A source test pins both, and two mutants are caught.

## 2026-12-14 — A graded build's stamp can be read back

- A `-PushOnly` child must repeat the graded run's `BUILD_DATE`, which no log records. `windows/scripts/host/Get-BkImageLabel.ps1` reads the `created` label of local `bk-*` images without admin, from the delegated inspect task's raw `image inspect` logs, and writes it to `logs/bk-image-labels.txt`. One test on a fixture case, and a mutant that hides a missing tag is caught.

## 2026-12-14 — The rocm torch build venv holds cmake below 4.5

- The rocm rerun passed `2. build venv`, then failed in `3. torch (HIPIFY + wheel)`: `CMake Error at .../cmake-4.5/Modules/Platform/Windows-Clang.cmake:194 ... mixed frontend variants`. The venv had taken cmake 4.5.1 unpinned. CMake 4.5 checks the frontend again on each `enable_language()`, and torch 2.15 deliberately puts GNU-frontend HIP beside clang-cl.
- New pin `TORCH_ROCM_CMAKE_VERSION=4.4.5` in `tool-pins.env`, installed with torch's build requirements. The driver sends it to the rocm torch stage alone; in `versions.env` it re-keyed the whole Windows chain from base up. A Renovate rule caps it below 4.5, and `bump_versions.py` skips it. Tests: the install line carries the pin, `tool-pins.env` holds it below 4.5, and only the rocm torch stage gets it. Mutants for each, all caught.

## 2026-12-14 — The rocm torch build venv keeps one path

- The rocm chain failed in `Dockerfile.torch`, phase `2. build venv`: `Cannot process argument transformation on parameter 'Python'`. `Invoke-TorchRocmLogged` tee'd the build stream into the pipeline, so `New-TorchRocmBuildVenv` returned uv's output lines along with the venv path.
- The logger now sends the stream to the console with `Out-Host`, so no caller's return value can carry it; `Install-TorchRocmBuiltWheel` drops its `Out-Null` workaround. A new test asserts the call returns nothing, and one mutant restores the leak and is caught.

## 2026-12-14 — wslc storage frees itself

- Owner request: wslc storage must shrink over time without the owner, like the Stevedore tasks. A wslc session disk is a dynamic VHDX that only grows. On this host, marking it sparse and running `fstrim` in the session gave freed blocks back to C:; without the flag nothing came back.
- New `Install-WslcMaintenance.ps1` (non-admin, idempotent, `-ReportOnly`, `-Unregister`) copies the payload under the user's local app data, marks the session disk sparse while no container runs, and registers `ANTfrastructure-WslcMaintenance` daily at 04:30 and 30 minutes after logon. `Install-Wslc.ps1` calls it, and `Test-HostSetup.ps1` warns when the task is missing.
- New `Invoke-WslcMaintenance.ps1` previews by default; `-Apply` plans from one snapshot and removes old stopped containers, dangling images, unmounted anonymous volumes, and unused images below 150 GiB (other registries) or 60 GiB (family images) free, then trims. Named volumes always stay. wslc's exit code decides failure; its stderr goes into the report. `WindowsContainerBuild.Reuse.psm1` now exports `Invoke-ContainerClientCommand`, which the module reuses.
- The Rancher Desktop uninstaller kept both WSL distros and the 392 GB data disk; the docs and both scripts now say so. The elevated session `wslc-cli-admin-<user>` (38 GB here) is out of a user task's reach, and each pass names it.

## 2026-12-14 — Linux containers on Windows run in wslc, not Rancher Desktop

- Owner decision: a Windows host runs Linux images with WSL containers (`wslc.exe`); a Linux host keeps rootless nerdctl from the nerdctl-full bundle. Rancher Desktop's 392 GB disk was the largest item in the disk report.
- `run-in-ci-image.sh` picks `wslc.exe` from Git Bash or a WSL distro, binds the checkout by its `C:/` path, reads the image's user and age from wslc's JSON, and sets no `--memory-swap`. It refuses `--platform`, `--privileged` and `--secret-file` by name, since wslc cannot pass them. The Rancher distro probe and `RUN_IN_CI_IMAGE_WSL_DISTRO` are gone, and so is the `WSL_DISTRO_NAME` env-knob allowlist entry.
- `Invoke-InLinuxContainerBuild -Engine wslc` runs without `--platform` on the host's arch and refuses `-Privileged`, `-Device` and a foreign platform before any engine call. `Resolve-NerdctlExe` no longer falls back to Rancher Desktop's copy.
- `docs/rancher-desktop-linux-containers.md` is now `docs/linux-containers-on-windows.md`. OxidANT, OrchestrANT, WebDavClient and OmniAccelerANT still link the old name.
- New hosts: `windows/scripts/host/Install-Wslc.ps1` (non-admin, `-ReportOnly`, `-PullImage`) updates WSL to `WSLC_MIN_VERSION` in `tool-pins.env`, proves a Linux container runs and names what Rancher Desktop left behind. `Test-HostSetup.ps1` reports the same as warnings, `Install-NewHost.ps1` points at it, and `docs/windows-host-setup.md` § B8 is its prose. The helpers live in the new `WindowsWslc.Common.psm1`, with 13 tests and 11 mutants, all caught. Linux hosts keep `linux/host-config/install-nerdctl-full.sh`, whose pin (2.4.3) is the newest release.
- Tests: the wsl suite is rewritten for wslc (29 cases from Git Bash, 28 in WSL), three new cases in `WindowsBuildSweep.Common.Tests.ps1`, and the Reuse suite asserts no Rancher fallback. Thirteen new mutants, all caught.

## 2026-12-14 — IREE builds in its own RUN, out of TVM's scratch

- The third rocm run failed in `media-tvm-built` after all 9,360 IREE steps: its install hit `No space left on device` while the host had 80 GB free. CPython, TVM and IREE shared one 20 GB RUN scratch, and on rocm IREE also builds the HIP driver and the rocm backend.
- The stage now has two RUNs. The first runs `Build-MediaTvmAll.ps1 -Until 'TVM'`, the second `-ResumeFrom 'IREE'` with a fresh scratch. Each mounts only what its scripts load: the IREE RUN has no CPython or TVM script and no `WindowsTvm.Common.psm1`, the TVM RUN no IREE script or patches. Target CPython installs under `C:\runtime\python`, so the IREE RUN still finds it.
- Tests: a split case in `SourceBuild.IreeScratch.Tests.ps1`, a per-RUN module set in `BuildKit.MountStub.Tests.ps1`, and the RUN counts in the free-threaded and sccache suites. Three new mutants; the IREE cache-mount mutant now targets the IREE RUN; the ten `lib.media-direct-tvm-*` mutants follow the TVM RUN, and nine `lib.media-direct-iree-*` cover the IREE RUN. All 23 are caught.
- Not proven: the split on a real chain. The rocm chain restarts with it.

## 2026-12-14 — The WebGPU gates prove the static plugin's registration, not a provider list

**Symptom.** The rocm chain `20261214-063653` passed the ROCm layer, then stopped in `media-core-built-onnx`, phase 6: `WebGPU EP: the wheel lists [DnnlExecutionProvider, DmlExecutionProvider, XnnpackExecutionProvider, CPUExecutionProvider], no WebGpuExecutionProvider`. `onnxruntime_providers_webgpu.lib` had compiled and linked.

**Cause.** The rocm lane builds the WebGPU EP as ORT's static plugin. ORT v1.31.1's `get_execution_providers.cc` reports `kWebGpuExecutionProvider` as available only under `USE_WEBGPU && !ORT_USE_EP_API_ADAPTERS`, and its `provider_registration.cc` refuses the legacy `WebGPU` append the same way. Both gates and `docs/windows-rocm.md` assumed the list shows a plugin. The rocm-check's `InferenceSession(providers=[...])` would also have fallen back to CPU. No Windows rocm run had reached this gate since the plugin switch.

**Fix.** `Get-OrtPluginRegistrationPython` (`WindowsNative.Common`) proves registration as the Linux lane does: one unregister succeeds, a second fails with ORT's exact text. The wheel gate and the rocm-check require it. The rocm-check binds its session through `get_ep_devices()` and `add_provider_for_devices()`. It accepts "no WebGPU device" and GenAI 0.19's legacy-append refusal only beside the proof and with zero WebGPU devices. Six `rocm-stack.windows-ort-*` mutations bite. Still open: `Rocm.OrtWebGpu.Tests.ps1` fails four Dawn-fetch tests under `Invoke-HarnessSuite.ps1` (`Reset-SourceBuildDirectory` not found), already at `17c90362d`. Its mutations run through `Invoke-Tests.ps1 -ResultFile`.

## 2026-12-14 — The ROCm tarball downloads onto a cache mount, out of the RUN scratch

**Symptom.** The rocm chain `20261214-054840` stopped in `Dockerfile.rocm`: `tar exited 1 extracting C:\temp\therock-dist-windows-multiarch-10.2.0.tar.gz`, after `Write failed: No space left on device` (`bk-20261214-054840-Dockerfile.rocm.log`). The host had 128 GB free. The nvidia chain `20261214-035610` before it passed: exit 0, clean stage logs, smoke 328 passed and 2 skipped.

**Cause.** The multiarch tarball that `531402cac` pinned is 5.2 GB, and its tree is 15.2 GB (measured from the pinned file). Together they overflow the 20 GB RUN scratch.

**Fix.** `Dockerfile.rocm` mounts a cache at `C:\rocm-tarball-cache`, and `Install-Rocm.ps1 -TarballCacheDir` downloads there and reuses a copy that matches the pin. `Rocm.TarballCache.Tests.ps1` and three `rocm-stack.windows-tarball-*` mutations hold it. The `Install-Rocm`/`Install-VulkanLoader` dupes budget fell from 22 to 12. `Rocm.GfxCoverage.Tests.ps1` lost a vacuous order check: it looked for an extraction line the script no longer had. Still open: `Rocm.Install.Tests.ps1` fails its six Vulkan-loader tests under `Invoke-HarnessSuite.ps1` (`Resolve-BuildValue` is not found), already at `17c90362d`, so the mutations that run that suite cannot bite.

## 2026-12-14 — OpenCV's clang warning flags no longer reach nvcc

**Symptom.** The nvidia chain `20261214-012412` stopped in `media-core-built-opencv`: `cl : Befehlszeile error D8021 : Ungültiges numerisches Argument /Wcast-function-type-strict` on `gpu_mat.cu` (`bk-20261214-012412-Dockerfile.media-builder-media-core-built-opencv.log` line 11470). The same run's onnx stage passed only on its retry after `ActivateLayer` `0x20` on snapshot 14254, the top layer of `bk-windows-tensorrt-sdk-nvidia`.

**Cause.** OpenCV 5.1 adds both warning flags for every language once the compiler is clang; nvcc forwards them to `cl.exe`. The `0x20` hit an image unpacked 11 minutes earlier, so the fresh-commit cause covers only part of it; still open.

**Fix.** The OpenCV patch keeps both flags off CUDA sources. `SourceBuild.OpencvCudaFlags.Tests.ps1` and the mutation `lib.opencv-warning-flags-not-cuda` hold it; `Test-PatchesApplyClean.ps1` passes, and the patch applies to the 5.1.0 sources.

## 2026-12-14 — CUDA 13.5's network installer takes `cccl`, not `thrust` or `occupancy_calculator`

**Symptom.** The nvidia chain `20261214-011932` stopped in `Dockerfile.nvidia`: `CUDA installation failed with exit code: -522190823` (`0xE0E00019`), 1.4 s after start (`bk-20261214-011932-Dockerfile.nvidia.log`).

**Cause.** The `176dd5c20` bump to 13.5 kept the 13.4 subpackage list. The unpacked 13.5 installer (`a03530c4…`, the pinned hash) has no `occupancy_calculator`, and its `thrust` copies no file; CCCL moved to `cccl`.

**Fix.** `Install-Cuda.ps1` asks for `cccl` and drops the other two. A test in `Host.CudnnInstallation.Tests.ps1` holds the list; the mutations `lib.cuda-network-pkgs-no-occupancy` and `lib.cuda-network-pkgs-cccl` bite. The CPU chain `20261213-233027` passed before it: smoke 298 passed, 2 skipped.

## 2026-12-13 — IREE clones its top-level submodules only, to fit the RUN scratch

**Symptom.** Run `20261213-220353` got past the `arch\` objects, then IREE's main build hit `No space left on device` at step 8968 of 9000 (`bk-20261213-220353-Dockerfile.media-builder-media-tvm-built.log` line 31409).

**Cause.** The clone pulled every nested submodule. `Measure-IreeCloneSize.ps1`, run through `Dockerfile.probe`, measured 5.89 GB recursive against 3.01 GB top level; torch-mlir's `externals/llvm-project` alone is 2.3 GB, and IREE never builds it.

**Fix.** `Invoke-GitClone` gains `-TopLevelSubmodules`: a shallow `submodule update --init --depth 1`, retried with the clone. IREE uses it in place of its own two `git` calls, which also clears the `Build-IreeFromSource.ps1` ↔ `Export-LitertLmBridge.ps1` pair from `code-dupes.allow`. Tests in `SourceBuild.IreeScratch` and `SourceBuild.GitCloneRetry`; mutations `lib.iree-clone-recursive` and `lib.iree-submodules-recursive` bite.

## 2026-12-13 — IREE builds in the RUN scratch again; sccache's renames fail on its cache mount

**Symptom.** Run `20261213-202641` stopped in `media-tvm-built`. sccache reported `failed to persist temporary file: The system cannot find the path specified. (os error 3)` for the 5 objects in `…iree_hal_local_elf_arch.objects.dir\arch\`, also on the `-j1` retry (`bk-20261213-202641-Dockerfile.media-builder-media-tvm-built.log` lines 23268–23306). The per-run `r<8 hex>` directory from 2026-12-11 did not stop it.

**Cause, in part.** `Test-SccacheMountPersist.ps1` replays sccache's write: a temp file, then `MoveFileEx` over the object. On the `iree-build` mount, every directory the failed RUN left behind refused the rename with error 3, the `arch` directory and all 34 sampled directories that had built objects (`sccache-mount-persist-probe2.log`). Fresh directories in the probe's own RUN accepted it, direct, through a junction, and after another process wrote into them. Not established: why one directory broke inside the RUN that made it. The Defender exclusions were complete.

**Fix.** Owner decision: the media-tvm RUN mounts no IREE cache, so `Build-IreeFromSource.ps1` builds under the source checkout in the RUN scratch. The mount code stays dormant until a chain proves the scratch fits; if it does not, IREE splits into separate RUNs. `Dockerfile.implib-probe` takes a `PROBE_SCRIPT` argument for the new probe.

**Tests.** `SourceBuild.IreeScratch` refuses an IREE cache mount on the media-tvm RUN. Its mutation entry now adds the mount back and bites. Ten media-tvm mutation entries lost the mount line from their find text and still bite. `lib.iree-scratch-mount-path` is gone: with no mount, its path no longer matters.

## 2026-12-13 — The onnx solve binds an exported TensorRT layer, never a fresh `trt-sdk` RUN

**Symptom.** In three CPU chains in a row (`cpu-chain-console-20261213-182346.txt`, `-202641.txt`, `-220353.txt`), the first onnx attempt failed while computing its cache key: `failed to activate layer …\snapshots\<n>: hcsshim::ActivateLayer failed in Win32: … being used by another process. (0x20)` (`bk-20261213-202641-Dockerfile.media-builder-media-core-built-onnx.log` line 26). The retry passed, but the `ERROR:` line stays in the stage log, so no run could pass acceptance.

**Cause.** The snapshot is the layer `trt-sdk`'s `RUN` committed seconds earlier (line 22, 3.6 s). Step `#7` binds it through `--mount=type=bind,from=trt-sdk` while it is still locked. The first fix, a separate warm solve, did not help: in `-220353` the layer was cached and still locked 4 s later. The Defender exclusions were complete (`logs/defender-exclusions-20261213.txt`).

**Fix.** Owner decision: `trt-sdk` has no `RUN`. The toolchain's last stage creates the empty `C:\tensorrt` and `C:\tensorrt-bundle`, which the nvidia SDK image already has. The warm solve is gone again. [windows-failures.md](docs/windows-layer-failures.md#a-freshly-committed-layer-cannot-be-bound-for-seconds) has the entry.

**Tests.** `BuildKit.SolveOrderParity` refuses a layer in `trt-sdk` and checks both directories in the toolchain. 2 mutation entries bite; the 2 warm-solve entries are gone.

## 2026-12-13 — Delegated reclaim: all idle cache goes, and a leaked BuildKit hold no longer blocks it

**Symptom.** Reclaim `apply5` pruned 79 GB of cache with `--free-storage` and left 445 GB of unused private cache. After the CPU chain `cpu-chain-console-20261213-182346.txt`, `Invoke-StevedoreMaintenance.ps1 -Apply` failed with `BuildKit is active or unknown.` (`stevedore-maintenance-apply6-20261213.txt`). No build was running; `buildctl debug histories` listed only `COMPLETE`.

**Cause.** Two causes. A `--free-storage` prune stops as soon as BuildKit's own accounting meets the limit. The second came from the onnx stage: its first attempt failed with `hcsshim::ActivateLayer failed … being used by another process. (0x20)` on snapshot 13960 (`bk-20261213-182346-driver.log`, 18:36:33). That left 23 records `inUse`, the failed ref and its 22 parent layers, about 100 GB. Only a buildkitd restart releases them.

**Fix.** Owner decision: the cache step prunes every unused private regular record (`Clear-DiskSpace.ps1 -AllUnusedCache`, no `--free-storage`). Only media branches wait for the 150 GB target. Before its snapshot, a reclaim run restarts buildkitd once when records are held, every history has finished and no client runs. `result.json` records `buildkit_restarted`. Owner decision: a stage below its disk floor now runs the delegated reclaim itself, reads the disk again and refuses only if it is still short. The installer manifest's `keep_gib` follows the 150 GB target. The new prune path exposed a bug: an empty `if` result splatted one empty argument into `buildctl`. Fixed. The chain itself stopped before `media-core-built-hailo` at 42.2 GB free, below the 55 GB floor; the onnx stage log carries `#7 ERROR:` from the retried attempt, so the run does not count for acceptance.

The first live run (`stevedore-maintenance-apply7-20261213.txt`) restarted buildkitd, pruned the cache and raised C: from 41.9 to 408 GB free. It then failed in the after-snapshot with `Die Eigenschaft „Sum“ kann in diesem Objekt nicht gefunden werden`: the prune left no unused record, and `Measure-Object -Sum` gives no `Sum` for an empty input under StrictMode. `Measure-HostSum` in `WindowsHostMaintenance.Common` now does every such sum. The installed tasks need a reinstall to carry it.

**Tests.** `HostMaintenance.Common` sums an empty input to 0. `Stevedore.Delegation.Inventory` summarises a store whose only record is held. `Stevedore.Reclaim` checks that the all-unused prune carries no limit and reaches the prune. `Stevedore.Delegation.Inventory` drives the release through four cases: held, idle, unfinished and malformed. `Stevedore.Delegation.Task` checks that an apply releases before its snapshot and a preview never does. `Stevedore.Delegation.Flow` and `Policy` hold the new ladder. `Shared.DriveSpace` checks the driver reclaim: entry after a reclaim that made room, a refusal after one that did not, none under `-SkipHostChecks`. 11 new mutation entries bite; 2 stale ones were retargeted and bite.

## 2026-12-13 — A cold `Dockerfile.base` needs 150 GB reclaimed, not 100

**Symptom.** The CPU chain `cpu-chain-console-20261213-165035.txt` stopped in `Dockerfile.base`. `bk-20261213-165036-Dockerfile.base.log` line 1458: `failed to write compressed diff: GetFileAttributesEx ...\llvm-symbolizer.exe: The system cannot find the file specified`. The driver's retry then hit `ref ... locked` (line 1542).

**Cause.** The disk ran out. The delegated reclaim had left 101.4 GB free and pruned the base cache, so base solved cold. Free space fell to 7.6 GB during the export (`resources-20261213-165036.csv`, 17:16:10). The driver demanded only its 40 GB default for base, and the reclaim stopped at 100 GB.

**Fix.** Owner decision: `Get-DelegatedFreeTargetGB` holds one target of 150 GB. The cache prune, the skip rule and `target_met` all read it. `Get-StageDiskFloorGb` gives `Dockerfile.base` 130 GB: the rerun `cpu-chain-console-20261213-173416.txt` built base cold again and fell from 123 to 9.5 GB free, about 115 GB. The installed tasks need a reinstall to carry the new target.

**Tests.** `Stevedore.Delegation.Policy` pins the target and the skip at 149 and 150 GB. `Stevedore.Delegation.Flow` checks that the cache prune gets `KeepGB` 150 and that a preview at 120 GB is not met. `BuildDriver.HostGates` pins the base floor. 4 mutation entries bite.

## 2026-12-13 — Delegated reclaim: a BuildKit step container has no `Labels` member

**Symptom.** The first delegated reclaim failed closed and removed nothing. `stevedore-maintenance-apply-20261213.txt` line 17: `"error": "Die Eigenschaft „Labels“ kann in diesem Objekt nicht gefunden werden."`.

**Cause.** `Get-HostContainerKind` and `ConvertTo-HostContainerRecord` read `$Container.Config.Labels` under StrictMode. The live store gives a BuildKit step container a `Config` with only `Hostname`, `AttachStdin` and `Env`, so the read threw. The fixtures only had `Labels = $null`, a present member.

**Fix.** `Get-HostOptionalValue` reads an optional member and keeps an array value whole. The inventory's tolerant container record reads its status the same way. `Stevedore.Delegation.Fixture.psm1` builds the live shape, and it is now the default step container. The installed tasks need a reinstall to carry the fix.

**Tests.** `Stevedore.Containers` classifies the live step container as `buildkit-step|created`. `HostMaintenance.Common` covers the absent, null and array cases. 3 mutation entries bite.

## 2026-12-13 — Windows code duplication: shared owners instead of copies

The duplication gate passes on the Windows tree with no new allowlist entry. Two budgets fell (GenaiOrt and PkgConfig 18 to 15, GstreamerWebRtc 18 to 14), and two entries are gone (TorchRocm and Copy-Arm64TorchWheels, Test-Arm64Bundle and Shared).

- New owners: `WindowsFolderList.Common` (patch and check folders), `WindowsRocmMarker.Common` (`ROCM-FEATURES.txt`), `Assert-HostDistinct`, `Test-ReclaimTargetRefused`, `Write-RadeonDeviceList`, `Get-IreePythonCmakeArgs`, and four test fixtures ([windows-script-reference.md](docs/windows-script-reference.md)).
- `Get-DelegatedRetirementPlan` takes `-Step` and narrows the plan itself.
- `ConvertFrom-NerdctlImageLine` checks the whole line with one anchored pattern. Its test now refuses an extra field in each position, a short or upper-case ID and a missing time, with 6 mutation entries.
- `Read-RocmFeatureMarker` trims inside its pattern.
- The two leaf-module suites run from one table in `Common.LeafModules.Tests.ps1`.
- 62 mutation entries lose their `mkdir -p logs/code-quality &&` prefix. On Windows the verifier runs tests through `cmd`, which answered `Syntaxfehler`, so 12 entries never ran here. `Write-TestResult` already creates the folder. All 183 entries whose target this work touched now bite on this host.

## 2026-12-13 — WebRTC loopback: the signaller lost its end-session message to `stop()` (CON68)

**Symptom.** The chain `cpu-chain-console-20261213-122223.txt` passed its smoke gate, but `bk-20261213-122231-smoke-gate.log` line 196 carried `[WARN] ... ERROR: from element /GstPipeline:pipeline0/GstWebRTCSrc:webrtcsrc0: GStreamer encountered a general stream error. | Signalling error: Error: send failed because receiver is gone`. Since CON68 the gate had excused that teardown error as an upstream race and printed it as a warning.

**Cause.** gst-plugins-rs' signaller sends every message from a spawned task. webrtcsrc's `unprepare()` calls `end_session()` and then `stop()`, which closes the message channel. When the runtime's one worker had not run the end-session task yet, the send found the channel closed. The signaller emitted `error`, webrtcsrc posted it as an element error, and the message was lost. Upstream `main` has the same code.

**Fix.** `003-signaller-queue-before-stop.patch` queues every message with `try_send` before the call returns, and `stop()` drains the queue. `end_session` and `end_session_with_error` now go through the same `send()`. The tolerance is gone: `Get-GstLoopbackTeardownError` and `Set-GstLoopbackTeardownResult` are removed, and `Assert-GstWebRtcLoopback` passes only a consumer that exits 0, on the smoke gate and the arm64 bundle gate alike. Details: [windows-failures.md](docs/windows-media-failures.md#signalling-error-error-send-failed-because-receiver-is-gone-after-the-loopbacks-eos).

**Tests.** `test_end_session_right_before_stop` holds the runtime's one worker, so the race happens on every run. `Test-GstRsPatchUnit.ps1` now tests each fix's own crate and keeps an inline test module in the reverted file (`gst-rs-patch-unit.run.txt`). The reverted signaller fails exactly the new test, on `left: ["Error: send failed because receiver is gone"]`. With every fix, `gst-plugin-webrtc` passes 4 lib tests and `gst-plugin-rtp` 193, with no warnings in the changed files. `SourceBuild.GstreamerWebRtc` checks the patch text, that the gate fails an exit 1, and that nothing rewrites the consumer's exit code. Its five tolerance tests are gone. 4 mutation entries bite.

**Proof.** Pending: the chain `cpu-chain-console-20261213-132859.txt`, resumed at media-merge, with no `ERROR:` in its smoke-gate log.

## 2026-12-13 — VP8 loopback: the Rust depayloader base swallowed the downstream EOS

**Symptom.** The smoke test `WebRTC loopback: webrtcsink -> webrtcsrc decodes 60 VP8 frames` kept timing out, with patch 001 too. From frame 60 on, `multiqueue0:queue_0` dropped every frame as an EOS buffer until the timeout, and no pad saw an EOS event.

**Cause.** `RtpBaseDepay2::finish_pending_buffers` in gst-plugins-rs logs a failed downstream push and returns `Ok`. The consumer ends on `identity eos-after=60`, a flow return. decodebin3's multiqueue returns that EOS upstream and waits for an EOS event. Only `rtpjitterbuffer` sends one, and only when its own push returns EOS. The C `rtpvp8depay` returns the push result, which is why it passes. Upstream `main` has the same code.

**Fix.** `002-basedepay-return-push-error.patch` returns the push error. It applies alone and after 001. Details: [windows-failures.md](docs/windows-media-failures.md#the-vp8-smoke-consumer-never-ends-rtpbasedepay2-swallows-the-downstream-eos).

**Tests.** The unit test `test_vp8_depay_returns_downstream_eos`. `Test-Vp8DepayKeyframeUnit.ps1` became `Test-GstRsPatchUnit.ps1`, which reverts each fix in turn (`gst-rs-patch-unit.run.txt`). The reverted base class fails exactly the new test (`left: Ok(Ok)`, `right: Err(Eos)`), and the reverted VP8 depayloader exactly its 2 tests. With every fix, 193 lib tests pass, 6 of them vp8, with no warnings in the changed files. The wiring It now checks every patch in the folder. Mutations `gstreamer-webrtc.basedepay-patch-wired` and `gst.webrtc-basedepay-returns-push-error` bite.

**Proof.** The chain `cpu-chain-console-20261213-122223.txt`, resumed at media-merge, exited 0 in 43:02. Its smoke gate passed 298 assertions with 2 skipped, including `[PASS] WebRTC loopback: webrtcsink -> webrtcsrc decodes 60 VP8 frames`, and the build log shows `Applying patch: gst-plugins-rs: basedepay returns the push error`. The one acceptance miss was a teardown `ERROR:` inside a `[WARN]`, fixed in the entry above.

## 2026-12-13 — Build storage: an agent reads and reclaims it without UAC

**Symptom.** Every reclaim on the Windows build host needed the owner in an elevated shell. The delegated inspect task failed with `Container identity is unknown.` on three stopped BuildKit step containers. `Clear-DiskSpace.ps1` skipped the 113 GB `Docker.bak-20260821-171434` husk as unsafe, because it holds junctions.

**Cause.** The delegated policy knew only containers labelled disposable, and BuildKit's containerd executor creates its step containers with an OCI spec only: no image, no labels. The reclaim script refused any tree with a reparse point instead of deleting it without following links. `Get-StevedoreInventory.ps1` and the reclaim script wrote their commands through `Out-Host`, which a `*>&1` capture drops.

**Fix.** Delegated maintenance moves to manifest schema 2 with a reclaim ladder: leftovers whenever present, then the regular cache and the media branches only below 100 GiB free. Each step previews, rechecks a fresh snapshot, applies, and then verifies preservation and the husk outcome. A store husk goes only after its 7-day recovery week, with a SYSTEM or Administrators owner, readable contents and no named volumes. Its verdict is retaken before the delete, and `WindowsHostMaintenance.TreeDelete.psm1` unlinks each junction and never enters one. The inspect receipt adds BuildKit usage per record type, the husks, the ladder preview and what it could not classify. `Install-StevedoreMaintenance.ps1 -Replace` installs or upgrades in one elevated step, and `Install-NewHost.ps1` runs it on a new host. `windows-disk-usage.md` no longer calls the 873 GB snapshotter tree orphaned: it is BuildKit's cache in the `buildkit` namespace.

**Review fixes.** The husk walk opens only its root by path. Every child is opened relative to its held parent, so a mount point set on a directory after it was listed fails the open instead of leading out of the tree. `-Replace` carries the installed `-ReaderSid` and `-StoreRoot` over unless given, and the runtime files are checked before the old installation is revoked. The preview shows the store root and what it carried over. A step's receipt is written as `started` before it runs, so a step that throws leaves the receipts before it. A preview reports `target_met`. An nvidia or rocm arm64 media branch matches its own merged image. A plan with eligible husks and no containers still runs the leftovers step. An unreadable husk is never eligible.

**Tests.** `Host.StoreHusks`, `HostMaintenance.TreeDelete`, `Guard.DestructiveDeletes`, the `Stevedore.Delegation.*` suites (new: `Install`) and `NewHost.Maintenance`. 47 new mutation entries, all caught.

**Proof.** Pending: the owner's elevated `Install-StevedoreMaintenance.ps1 -Apply -Replace`, then a non-elevated preview and Apply on this host.

## 2026-12-13 — VP8 loopback: the Rust depayloader decides the smoke failure

**Symptom.** The chain `cpu-chain-console-20261212-193700.txt`, built with patch 001 and its incomplete-frame drop, fails the same smoke test: Passed 297, Failed 1, Skipped 2.

**Cause.** Narrowed, not yet proven in code. With the C `rtpvp8depay` the smoke shape passes; with the Rust `rtpvp8depay2` it times out (`Test-EosSigintConsumer.ps1`, one run). H.264 passes. On VP8 the 60-frame EOS from `identity` stops in decodebin3: `multiqueue0:queue_0` drops each arriving buffer as an EOS buffer for the rest of the run (`Test-EosWebRtcPath.ps1`). Without WebRTC, `identity eos-after` posts EOS (`Test-EosIdentityBus.ps1`).

**Ruled out.** No consumer end posts EOS on VP8 (`Test-EosConsumerShapes.ps1`). A producer that ends after 60 frames tears the session down instead of sending EOS (`Test-EosProducerEnds.ps1`). A console Ctrl+C ends no `webrtcsrc` consumer, H.264 included, so it does not separate the codecs.

**Changes.** New probes under `windows/scripts/diagnostics/`. `Invoke-GstWebRtcLoopback` takes `-ConsumerTail` and `-ProducerSource`; their defaults keep the smoke gate's pipeline.

**Next.** A gst-plugins-rs patch with a unit test, then the chain from media-merge. CON241 stays open.

## 2026-12-12 — VP8 loopback: stream-start keyframe wait added; the smoke failure is still open

**Symptom.** The smoke gate's `WebRTC loopback: webrtcsink -> webrtcsrc decodes 60 VP8 frames` fails in two `:winamd64` runs in a row: `cpu-chain-console-20261211-212541.txt` and `cpu-chain-console-20261211-233041.txt` (smoke Passed 297, Failed 1, Skipped 2 in the second).

**Cause.** Not yet proven. A default of `request-keyframe=true` was tried and the chain `cpu-chain-console-20261212-011721.txt` still failed the same test, so that default is not the cause. Open suspects: the sender (`webrtcsink` with `keyframe-mode=disabled`) and the DISCONT flag after each reset. The sender suspect is weakened: the experiment `Test-Vp8SenderKeyframe.ps1` (encoder keyframes every 60 frames) still timed out in both loopback variants. The DISCONT suspect is refuted by `Test-Vp8DiscontExperiment.ps1` (the same stall signature without the flag). Turning the sender's retransmission off (`Test-Vp8NoRetransmit.ps1`) does not end the stall either. The timeline `Test-Vp8LossTimeline.ps1` shows decoding stops at 3 s while about 45 packets a second stay missing; the receive-queue overruns start only at 55 s, so they follow the stall and do not cause it.

**Fix.** `001-vp8depay-keyframe-first.patch` waits for and requests the first keyframe at stream start, and keeps `request-keyframe` at its upstream default (false). Details: [windows-failures.md](docs/windows-media-failures.md#vp8-loopback-decodes-nothing-rtpvp8depay2-starts-without-a-keyframe).

**Tests.** The unit test `test_vp8_waits_for_keyframe`; the WebRTC wiring It in `SourceBuild.GstreamerWebRtc.Tests.ps1`; mutation `gst.webrtc-vp8-stream-start-wait`. `Test-Vp8DepayKeyframeUnit.ps1` is red on the reverted depayloader and green with the patch (191 lib tests ok, 4 of them vp8, no warnings in the changed files).

**Proof.** Pending: a probe that isolates the cause, then a `:winamd64` chain with smoke green. CON241 stays open until then. IPv4-only probe (`Test-Vp8IcePairV4Only.ps1`, IPv6 candidates dropped on both sides): the stall stays, so the IPv6 link-local pair is not the cause. Packet count probe (`Test-Vp8PacketCount.ps1`): the sender's sent count and the consumer's received count match at every second, and the consumer reports zero packets lost, so the transport delivers; the stall sits after webrtcbin. Jitter-buffer probe (`Test-Vp8JitterBuffer.ps1`): output flows for the whole run with no sequence break, so the stall is downstream of the jitter buffer. Fix: the depayloader's upstream `assert!(state.pending_frame.is_empty())` panicked when a frame start came before the previous frame's end (a lost marker); the patch now drops the incomplete frame. Regression test `test_vp8_new_frame_start_drops_incomplete_frame` (red without the fix, green with it: 192 lib tests ok, 5 vp8). Mutation `gst.webrtc-vp8-incomplete-frame-drop` bites. Depayloader probe (`Test-Vp8DepayProbe.ps1`, shipped patch): 30 frames a second out for the whole run, no drops. Decoder log: a reconfigure at 0.49 s, then `flow error eos` at 2.15 s and multiqueue drops every buffer after it. EOS trace: the 60-frame EOS (`identity eos-after=60`) is by design; the consumer still does not finish. One run exited 1: `assert!(state.pending_frame.is_empty())` in rtpvp8depay2 (upstream, HEAD line 324) panicked at 21.5 s, before an ICE transport error.

## 2026-12-12 — Windows meson setup: cairo and devtools arguments were invalid

**Symptom.** Every `:winamd64` setup logs `cairo| Exception: Unknown option: "cairo:win32".` and `gst-devtools| Exception: Unknown option: "gst-devtools:dots-viewer".`, and the feature summary shows `cairo : NO`.

**Cause.** cairo 1.18.4 has no `win32` option, and its win32 backend is built on Windows anyway. gst-devtools names its option `dots_viewer`.

**Fix.** Both invalid arguments are removed. Every cairo requester is turned off: `gst-plugins-good:cairo`, `gst-plugins-base:pango`, `gst-plugins-bad:analyticsoverlay`, `gst-plugins-bad:rsvg`, `gst-plugins-bad:ttml`, plus `python` and `devtools`.

**Proof.** Gates: `SourceBuild.GstreamerCairoOff.Tests.ps1` passes 9 of 9, and each of the nine `gstreamer-cairo.*` mutation entries goes red. Pending: the next `:winamd64` setup log has no `Unknown option` line, and its install list matches the previous run's.

## 2026-12-11 — Windows meson setup: the Vulkan block looked up wayland-protocols

**Symptom.** Every `:winamd64` setup logs `wayland-protocols| ERROR: Subproject wayland is buildable: NO`, which the acceptance check counts.

**Cause.** `vulkan-windowing` defaults to `auto`, and its block looks up `wayland-protocols` even with the `wayland` feature disabled. The fallback then fails on a missing `wayland` subproject.

**Fix.** `-Dgst-plugins-bad:vulkan-windowing=x11` and `-Dgst-plugins-bad:va=disabled` join `wayland=disabled` in `Get-GstMesonSetupArgs`. The `va` plugin was already not built on Windows.

**Proof.** The `:winamd64` setup log of run `cpu-chain-console-20261211-233041.txt` has no `wayland-protocols|` line and shows `gst-plugins-bad:vulkan-windowing: x11`.

## 2026-12-11 — VP8 loopback: the depayloader waits for a keyframe

**Symptom.** VP8 through `webrtcsink` → `webrtcsrc` decodes no frames in `:winamd64` (CON241). The smoke gate's loopback fails its 60-frame count.

**Cause.** `rtpvp8depay2` passed inter frames on before any keyframe. A consumer that joins mid-GOP never gets one, because `webrtcsink` with `keyframe-mode=disabled` sends keyframes only on request.

**Fix.** The gst-plugins-rs patch `001-vp8depay-keyframe-first.patch`, applied in the Phase 8b build before cargo. The depayloader drops inter frames until the first keyframe and requests one upstream. Proof: `Test-Vp8DepayKeyframeUnit.ps1` (red without the patch, green with it), the wiring test, and mutation `gstreamer-webrtc.vp8-patch-wired`. Details: [windows-failures.md](docs/windows-media-failures.md#vp8-loopback-decodes-nothing-rtpvp8depay2-starts-without-a-keyframe). The chain and the lab are still open; see BACKLOG CON241.

## 2026-12-11 — The flet client's tools keep their output out of its return value

**Symptom.** Run `20261211-211240`, resumed in the `final` stage. Both flutter builds finished (MSB8029 warnings), then `Install-FletClient.ps1: Cannot process argument transformation on parameter 'ReleaseDir'` at 180.6 s, `[bk:final] buildctl failed (exit 1)` and `driver exit=1`. The stage log is `bk-20261211-211240-final.log`, RUN #10. The pub failure of run `20261211-202640` had stopped the RUN before this point.

**Cause.** `Invoke-FletFlutter` and `Invoke-FletTrim` wrote the tools' stdout to the success stream. `Build-FletClient` returned those lines with the Release path, and the `[string]` parameter refused the array. A standalone repro confirmed both halves.

**Fix.** Both helpers end in `| Out-Host`, as [the native-output invariant](docs/windows-build-invariants.md#a-functions-native-output-becomes-part-of-its-return-value) requires. Details: [windows-failures.md](docs/windows-failures.md).

**Tests.** `FletClient.Install.Tests.ps1`: the new Describe `Build-FletClient with tools that print` runs the real helpers against stand-ins that print. Mutation entries `flet-build.client-flutter-stdout-leaks-back` and `flet-build.client-trim-stdout-leaks-back` both bite.

**Not covered.** The outcome of the chain after this fix: the restart is the proof. Value-returning helpers in other `windows/scripts/` files that run native tools without a sink; this change does not audit them.

## 2026-12-11 — The flet pub cache leaves the cache mount

**Symptom.** Run `20261211-202640`, resumed from `media-merge`, stopped in the `final` stage. Pub failed to rename in `C:\flet-client-pub\_temp` (`os error 3`), then `flutter pub get --enforce-lockfile failed (exit 66)` and `[bk:final] buildctl failed (exit 1)`. The driver exited 1. The stage log is `bk-20261211-202710-final.log`.

**Cause.** The final RUN mounted `C:\flet-client-pub` as a cache mount and pointed `PUB_CACHE` at it. pub's create-then-rename fails on the mount, the class in [the run-side WCIFS symptoms](docs/windows-build-lanes.md#run-side-wcifs-symptoms-process-isolation). Inferred from the log: the earlier RUN that left the `_temp` state was not identified.

**Fix.** The mount is removed. `PUB_CACHE` is `C:\temp\flet-pub`, the RUN's own scratch. Details: [windows-failures.md](docs/windows-failures.md).

**Tests.** `FletClient.Install.Tests.ps1`: 15/15 pass. The test now asserts the mount is absent. Mutation entries `flet-build.dockerfile-flet-pub-cache-mount-back` and `flet-build.dockerfile-flet-pub-cache-dir-back` both bite.

**Not covered.** Whether the final stage passes end to end; the restart is the proof. The download time for pub packages on every build.

## 2026-12-11 — The IREE bulk goes to a fresh directory per RUN

- **Symptom.** Run `20261211-155717` ended at `media-tvm-built` with `buildctl failed (exit 1)`. The ninja log renames no longer failed, so the Log-Split held. Instead, every `build_tools` (flatcc) object failed with `sccache: error: failed to persist temporary file … (os error 3)`, and so did one MLIR object, `PDL/PDLPatternMatch.cpp.obj`. The first flatcc failure is at stage-log line 15839.
- **Cause (inferred).** The bulk junctions pointed at fixed names on the cache mount, and an earlier RUN had populated those names. The failing objects sit in nested directories that ninja creates during the build. Objects directly in directories that configure made compiled fine. [The failure entry](docs/windows-compile-failures.md#sccache-fails-os-error-3-writing-irees-objects) has the detail.
- **Fix.** `$script:IreeBulkRun` gives each RUN a fresh `r<8 hex>` directory on the mount, and the junctions point into it. The mount is still emptied at the start and cleared after the wheels.
- **Tests.** `SourceBuild.IreeScratch.Tests.ps1` passes 14 of 14. Mutations `lib.iree-bulk-run-dir-dropped` and `lib.iree-bulk-run-not-fresh` are caught. The eleven older IREE entries are re-checked one at a time with `verify_mutations.py --only`: 13 of 13 bite.
- **Not covered.** Whether the loss stops is not yet proven. The next chain run past the IREE main build is the proof.

## 2026-12-11 — The googletest fixture calls the Windows tar

- **Symptom.** The full Windows Pester run ended with exit code 1: 3496 of 3500 tests passed. All four failures were in `WindowsGoogletest.Common.Tests.ps1`. The fixture's `tar` printed `tar (child): Cannot connect to C: resolve failed` and wrote no archive.
- **Cause.** The run had Git for Windows' `usr\bin` ahead of System32 on PATH. Its GNU `tar` reads `C:` as a host name, and the fixture called bare `tar`. The rule is in [windows-build-lanes.md](docs/windows-build-lanes.md): call System32's tar by its full path.
- **Fix.** On Windows the fixture calls `System32\tar.exe`; elsewhere it keeps `tar`. A failing fixture `tar` throws at once, with its exit code.
- **Tests.** A new test puts a GNU `tar` that fails first on PATH and expects the fixture archive. Under Git's PATH the file went from 2 of 7 to 7 of 7 passing, with the fix, and under the normal PATH it is 7 of 7 too.
- **Not covered.** The new test is skipped under Linux pwsh, so the `tar` branch there runs without it.

## 2026-12-11 — The IREE build root keeps the ninja logs off the cache mount

- **Symptom.** The CPU chain stopped twice in `media-tvm-built` with `ninja: error: failed recompaction: No such file or directory`, then `CMake Generate step failed`. Run `20261211-130736` failed at the free-threaded twin's configure into the populated cache-mount tree (stage log line 31948). Run `20261211-151008` failed earlier, in the GIL pass's own build: `[1/N] Re-running CMake` cycles began at 635 s (stage log line 15856), and the twin was never reached. The first fix, emptying the tree before the twin's configure, was therefore not the whole cause.
- **Cause (inferred).** Ninja renames its log over itself, and the rename fails on the cache mount ([the failure entry](docs/windows-gpu-ml-failures.md#irees-regenerate-fails-with-failed-recompaction-on-the-cache-mount)). Both failing calls are restats on the mount's log. Not established: what starts the GIL pass's regeneration cycles; the run `130736` had none.
- **Not an option.** Moving the whole tree into the RUN's scratch: the scratch is about 20 GB, and the tree outgrows it ([the 20 GB RUN scratch](docs/windows-build-resources.md#the-20-gb-run-scratch)).
- **Fix.** The build root `C:\temp\iree-build` is scratch and holds the ninja logs. Its top-level build dirs (`$script:IreeBulkDirs`) are junctions into the cache mount, so the objects stay on the mount. The twin reconfigures the same root and reuses the GIL pass's objects; its emptying and relinking are gone. `Assert-IreeBulkOnMount` runs after the build and names a bulk dir that is not on the mount. Invariant: [the IREE build root keeps the ninja logs off the cache mount](docs/windows-build-invariants.md#the-iree-build-root-keeps-the-ninja-logs-off-the-cache-mount).
- **Tests.** `SourceBuild.IreeScratch.Tests.ps1` passes on the Windows host. Eleven IREE scratch and bulk mutations in `docs/scripts/mutations.json` each fail their test: `verify_mutations.py --only` on those ids caught 11 of 11.
- **Not covered.** A bulk dir missing from the list fails after the build, with its name, not at once. The next CPU chain run through the wheels is the proof; its result is the next entry.

## 2026-12-11 — The first CPU chain's S3 failure, and three repo defects found while reading it

- **Symptom.** The CPU chain run `20261211-120539` stopped in `media-merge` (GStreamer) at the S3 check. One 21.7 MB write to the S3 level was reset by its endpoint mid-upload (`opendal` ERROR at 11:44:01 UTC). The gate failed the RUN as designed. An anonymous probe of the endpoint answered afterwards with HTTP 403.
- **Cause.** The reset is external and transient, and no repo defect sits behind it. Reading the failure exposed three defects, each fixed and tested: a failing phase completed its sccache session twice, and the second pass restarted the stopped server; structured-log stamps carried local time under a `Z`; meson's wayland fallback logged `ERROR:` on every GStreamer build.
- **Fix.** The session completes once (`WindowsSourceBuild.Common.psm1`). The stamp is UTC (`WindowsInstaller.Common.psm1`). `-Dgst-plugins-bad:wayland=disabled` in `Get-GstMesonSetupArgs` (`Build-GstreamerFromSource.ps1`). Entries: [failures](docs/windows-compile-failures.md#the-s3-check-fails-on-a-write-that-the-endpoint-reset-mid-upload), [invariants](docs/windows-build-invariants.md#logs).
- **Tests.** `SourceBuild.SccacheSession.Tests.ps1` (one It added), `Installer.StructuredLog.Tests.ps1` and `SourceBuild.GstreamerWayland.Tests.ps1` (new). Each mutation turned its test red: the guard removed (`expected [1] but got [2]`), the old stamp (`3600 s off the UTC clock`), the wayland argument removed.
- **Not covered.** The restart's logs for the S3 write and the meson line are not yet seen. The restart rebuilds from `Dockerfile.base` on, because the installer module is a `COPY` there, so the toolchain's LLVM build runs again.

## 2026-12-11 — IREE's binding import libraries leave the cache mount

- **Symptom.** The CPU chain run `20261211-093559` stopped in `media-tvm-built` at IREE's link of `compiler/bindings/python/iree/compiler/_mlir_libs/nanobind-abi3-mlir.dll` (log line 29861). The log then has `lld-link: error: no such file or directory` with no path (line 29864). The retry in the same RUN failed at the same link (lines 29914 and 29966). Before the failure, static archives linked on the mount: `llvm-project\lib\MLIRTableGen.lib` (line 15547) and `lib\iree_compiler_Dialect_Util_IR_IR.lib` (line 19522). nanobind was the first shared library of the IREE build (`[8558/9000]`), so no other DLL import library had been written there yet.
- **Cause (not established).** LLD writes an import library through a temporary file and a rename in the same directory. The rename on the mount is the likely failure. The static archives use the same writer on the same mount and do not fail. The failing call was not observed. The failure is intermittent: replays on the real `_mlir_libs` failed in some attempts and passed in others (the clean A/B run passed both arms), and fresh directories passed every time. Nothing shows that `NotContentIndexed` is the cause; replays with it set both passed and failed.
- **Fix.** `Set-IreeMlirLibsLocal` (`windows/scripts/build/Build-IreeFromSource.ps1`) makes both `_mlir_libs` dirs junctions to `C:\temp\iree-mlir-libs\…`, before the configure when Python bindings are on. It stops on a dir that already holds files. `Remove-SourceBuildTree` removes the local target with the source tree. Scope: `_mlir_libs` only. The static archives and the executables stay on the mount: they wrote fine in the failing run.
- **Probe.** `windows/scripts/diagnostics/Test-ImplibMountWrite.ps1`, run through `windows/Dockerfile.implib-probe` (the RUN's cache id): the junction variant with the real objects gave `[ OK ]`, with the lib in the local target (runs `b0yp1ho1m`, `bgczzlda8`). The probe replays the link in a container; the chain run is the proof.
- **Tests.** `SourceBuild.IreeScratch.Tests.ps1` 7/7 (three new Its). Mutations: the call dropped turned the order It red (6 of 7 green). A plain directory instead of the junction turned the junction It red; applied together with the first, 5 of 7 green. Each mutation was reverted, and the file was 7 of 7 green again.
- **Not covered.** The container configure, link, install and wheel stage through the junctions, and the twin's reconfigure. Whether a later `_mlir_libs` write fails (the MLIR python CAPI DLL has not been reached). The mechanism inside the mount. The next CPU chain run answers these.

## 2026-12-11 — apache-tvm's deps install first, sccache's expected refusal stays quiet, and the probe marker starts its own line

- **Symptom.** The CPU chain run `20261211-090909` printed two lines that break the no-`ERROR:` rule, so it was stopped during IREE's source clone. `media-tvm-built` logged `ERROR: pip's dependency resolver` for apache-tvm 0.27.0, with numpy and ml_dtypes missing (lines 14629–14631). The sccache prologue logged `sccache: error: couldn't connect to server` (line 25). The suite's `CrashDump.Native.Tests.ps1` also failed: its log had `@@dumps-after-plain=1probe complete`, the marker glued onto the last value line.
- **Cause.** `Install-TvmNativePythonWheel` installs the apache-tvm wheel with `--no-deps` before numpy and ml_dtypes exist. ml_dtypes came after it, best-effort. `Start-SccacheServerSession` stops a server before it starts one. A fresh container has none, so the refusal was printed as an error. The probe's last value line reached the log without its line break. Why the break was lost is not established.
- **Fix.** `Build-TvmFromSource.ps1` installs numpy and ml_dtypes first, as required pins, so a missing one now fails the stage. cloudpickle and psutil stay best-effort. In `WindowsSourceBuild.Common.psm1` the sccache stop runs quiet: a refusal prints one line, `no server was running to stop`, and any other stop output prints as before. `windows/Dockerfile.probe` starts the marker with a line break, as the other probes do. The shared module changed, so the stages that mount it rebuild: the toolchain from its CPython step, the media-core stages and LiteRT.
- **Tests.** `SourceBuild.TvmRuntimeDeps.Tests.ps1` (new, 1/1). `SourceBuild.SccacheSession.Tests.ps1` gains two Its (10/10). `CrashDump.Native.Tests.ps1` is 1/1 after the fix and red before it. Mutations: swapped order, `-Optional` restored, refusal printed again, all stop output swallowed. Each turned its test red, and each file was restored byte-identical. Full Windows suite: 3488/3488, exit 0.
- **Not covered.** The chain run itself: the next run's stage logs are the proof. A sccache server that runs but does not answer prints the same refusal and would be reported as "no server was running". The pip test checks the call order, not what pip prints.

## 2026-12-11 — IREE's FetchContent base dir leaves the cache mount

- **Symptom.** The CPU chain run `20261211-081005` stopped in `media-tvm-built` at IREE's configure. After `[1/2] Re-running CMake`, `ninja: error: failed recompaction: No such file or directory` came from `_deps/nanobind-subbuild` (stage log lines 15323–15327), then `CMake step for nanobind failed: 1`. Three attempts failed the same way. The stages before it, and LiteRT, were green.
- **Cause (inferred).** CMake 4.5 runs `ninja -t recompact` in each FetchContent subbuild. Ninja renames `.ninja_log.recompact` over `.ninja_log`. The IREE tree has been on the `iree-build-winamd64` cache mount since 2026-11-06, and a rename there fails with `ERROR_PATH_NOT_FOUND`. The failing call was not observed. A minimal FetchContent project on the host (CMake 3.29, Ninja 1.12) does not fail.
- **Fix.** `Build-IreeFromSource.ps1` passes `-DFETCHCONTENT_BASE_DIR=C:/temp/iree-deps` to each IREE configure with Python bindings (the twin's included), and removes that directory with the source tree. Invariant and history: [windows-build-invariants.md](docs/windows-build-invariants.md#fetchcontents-base-dir-stays-off-the-iree-cache-mount), [windows-failures.md](docs/windows-gpu-ml-failures.md#irees-regenerate-fails-with-failed-recompaction-on-the-cache-mount).
- **Tests.** `SourceBuild.IreeScratch.Tests.ps1` gains one It (4/4 pass). Mutated three ways (flag dropped, base under the mount, cleanup without the base): each red, file restored byte-identical. Also green: `SourceBuild.IreeTwin.Tests.ps1` 5/5, `SourceBuild.IreeTvmRocm.Tests.ps1` 44/44, `SourceBuild.FreeThreadedTwin.Tests.ps1` 27/27, `SourceBuild.Cleanup.Tests.ps1` 3/3.
- **Not covered.** A container configure and build, and whether CMake still regenerates at build time. The next chain run answers both.

## 2026-12-11 — LiteRT's Highway build turns the AVX-512 targets off, by owner decision

Highway 1.4.0 still fails in `media-litert-built` under clang 23.1.7: 16 `avx512f` errors, the same class as the 1.3.0 failure that the 2026-12-10 pin move was meant to end. The 1.4.0 claim in that entry was wrong for the container build. `Get-LitertLmBazelArg` now passes `--copt=-DHWY_DISABLED_TARGETS=(...)` for the five 512-bit Highway targets on every lane. The owner chose this over a local Highway patch, LLVM 22.x and waiting. The build invariants get their one exception; the pins and the x86-64-v3 floor are unchanged. Tests: `Rocm.LitertLm.Tests.ps1` (new assertion; mutation-checked: 3 red without the copt). Not covered: the container compile and link, which the next CPU run tests, and the speed of the AVX2 path.

## 2026-12-10 — A read-only inventory lists the Stevedore tags before anything is removed

`Get-StevedoreImageInventory.ps1` lists the `buildkit` namespace images with their full IDs, sizes and creation times, newest first. It deletes nothing and needs an elevated shell, because the containerd pipe is closed to non-admins. Its log and `.done` marker go to `logs\windows-host`; removal stays with `Clear-DiskSpace.ps1`. Tests: `Host.StevedoreImageInventory.Tests.ps1` (5 passed; mutation-checked on the sort order). Not covered: the elevated run and the nerdctl call. The listed sizes are per image and overlap, so their sum is not the space a removal frees.

## 2026-12-10 — The regular-cache prune is a reusable script that estimates first

`Invoke-BuildCachePrune.ps1 -TargetGiB <n>` replaces an inline cache prune. It prints the estimate first: the unused, non-shared regular BuildKit records, least recently used first, that close the gap to the free-space target. Then it runs `Clear-DiskSpace.ps1 -StevedoreOnly -RegularCache -KeepGB <n>`, and only `-Apply` deletes. The canonical preview printed `REPORT ONLY` for the cache and no plan. The target is required: the 100 GiB default must not be taken by accident. The log goes to `logs\windows-host`, and a `.done` marker is written last. AGENTS.md now makes every host operation a Git-tracked script. Tests: `Host.BuildCachePrune.Tests.ps1` (6 passed; mutation-checked on `KeepGB` and the in-use filter). Not covered: an apply on this host; the estimate is not compared with what buildctl removes.

## 2026-12-10 — The CrashDump test builds its fixture in the toolchain image

CMake on the host finds no Visual Studio instance, so the MSVC fixture cannot build there. `CrashDump.Native.Tests.ps1` now runs `Invoke-CrashDumpFixture.ps1` through `Invoke-DiagnosticProbe.ps1` and `Dockerfile.probe`, in the toolchain image: clang-cl builds the fixture, and the fixture takes an access violation on a worker thread. `Dockerfile.probe` gains a `cmake/` mount for that. The probe prints its results on `@@` lines, because the crash's stderr ends without a newline and glued `crash-exit=` onto the last line. Tests: `CrashDump.Native.Tests.ps1` (1 passed); the full suite is 3472 passed, 0 failed. Not covered: a build with `cl.exe`; clang-cl is the compiler here.

## 2026-12-10 — LiteRT-LM's Highway pin moves to 1.4.0 (clang 22+ cannot compile 1.3.0)

LiteRT-LM v0.20.1 pins Highway 1.3.0, whose AVX-512 headers fail under clang-cl 22+ (`requires target feature 'avx512f'`), and the CPU run stopped in `media-litert-built` on it. `Set-LitertLmHighwayPin` swaps that WORKSPACE pin for Highway 1.4.0. The version and digest come from `versions.env` (`LITERT_LM_HIGHWAY_*`), through `Dockerfile.media-builder` and the media-litert mapping; `docs/deps/deps.json` and the generated license files follow. Tests: `Build.LitertLmWorkspace.Tests.ps1` (mutation-checked), `BuildDriver.MediaLane.Tests.ps1`. On the host, clang-cl 22.1.3 rejects a one-file probe on 1.3.0 and compiles it on 1.4.0. Not covered: the container compile under clang 23.1.7, and the link; the next CPU run tests both.

## 2026-12-10 — LiteRT-LM's bazel genrules get a `python3` shim

LiteRT's BUILD runs a bare `python3`, and the stage's CPython was only reachable as `python.exe`, so `media-litert-built` failed with exit 127 in `generate_build_identifier`. `Write-BazelPython3Shim` writes `C:\bzl-tools\python3`, which `exec`s the stage's CPython. Tests: `Build.LitertLmBazel.Tests.ps1` (three new cases, mutation-checked). On the host, a shim exec'ing a Windows exe through Git Bash passed its arguments and exit code. Not covered: the genrule under bazel; the next CPU run's LiteRT-LM stage tests that.

## 2026-12-10 — ONNX GenAI: zero-argument `optional<SnapshotCache>::emplace()` becomes an assignment (clang-cl)

The CPU lane's GenAI object `config.cpp` failed under clang-cl (`no matching member function for call to 'emplace'`, line 3236). Reproduced with clang-cl 22.1.3 on the host and with the image's 23.1.7. `Install-GenaiSnapshotCachePatch` rewrites that one statement to the assignment, which builds the same value, and throws when the statement is spelled differently. Tests: `SourceBuild.GenaiSnapshotCachePatch.Tests.ps1`. Not covered: the image compile, which the next CPU run tests.

## 2026-12-10 — FFmpeg: libvpl takes the static CRT, and `make install` fails loud

libvpl sets `CMP0091` before `project()`, so `USE_MSVC_STATIC_RUNTIME=ON` was ignored and its objects linked against the DLL CRT. `Build-FfmpegCodecs.ps1` now also passes `-DCMAKE_POLICY_DEFAULT_CMP0091=NEW`. The `make install` step lost its `-Optional`, which had hidden the failure as a warning, and runs as `make install V=1`: the quiet per-file `printf` recipe was longer than the shell accepted. Tests: `SourceBuild.FfmpegLibvpl.Tests.ps1`, `SourceBuild.FfmpegInstall.Tests.ps1`.

## 2026-12-10 — AGENTS.md: the QNN zip is fetched, not staged by hand

Windows and Linux arm64 both fetch the public Community zip at `QNN_SDK_VERSION`, verified against `QNN_SDK_ZIP_SHA256` (`Resolve-QnnSdk`). The rule said Windows needed a login-gated zip staged by hand; that text is corrected. `QNN_SDK_SOURCE=drop` keeps the staged-only contract.

## 2026-12-10 — Scoop installer pin moves to `4d2e09dd…` (Windows base)

Upstream rotated `get.scoop.sh` again, and the base stage's gate rejected the new bytes on all four attempts. Verified before the bump: `get.scoop.sh` and the GitHub raw `install.ps1` hash identically to the new value. The pin in `versions.env` moved, and `Dockerfile.base` followed through `sync_versions.py`.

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
