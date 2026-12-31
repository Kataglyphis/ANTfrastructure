# CI Build Triggers: which lanes run when

**The rule is [`branch-and-release-strategy.md`](branch-and-release-strategy.md#the-rule)**:
three tiers. Tier 1, a pull request or a push to `develop` or `main`, runs the cheap gates
and one fast build-and-test configuration. Tier 2, the nightly run, runs every heavy lane
when `develop` moved. Tier 3, a push to `main`, runs every lane and releases only when all
are green. CodeQL runs weekly and on a push to `main`. Other lanes run when a commit
message asks with `[ci <lane>]` or when started by hand. This page says what each
repository does today.
The file names are one per platform and arch
([`adopting-in-a-new-project.md` § Workflow file names and display names](adopting-in-a-new-project.md#workflow-file-names-and-display-names)).

## The tiers

- Tier-1 triggers: `pull_request` and `push`, both with `branches: [main, develop]`. An
  unfiltered `push:` runs a feature branch's commit twice.
- Each workflow with a push or pull request trigger has one concurrency group. It never
  cancels a `develop` run:

  ```yaml
  concurrency:
    group: <file-stem>-${{ github.ref }}-${{ github.workflow }}
    cancel-in-progress: ${{ github.ref != format('refs/heads/{0}', github.event.repository.default_branch) }}
  ```

  A `workflow_call`-only workflow has none. It would deadlock with its caller. A called
  workflow sees its caller's `github.workflow`. Every consumer's caller has the hub file's
  name, so the hub's reusable workflows prefix their group with `hub-`. A publish that must
  not stop half-way keeps its group that never cancels.
- A heavy job in a tier-1 file skips a pull request and a push to `develop`:

  ```yaml
  if: github.event_name != 'pull_request' && (github.event_name != 'push' || github.ref == 'refs/heads/main')
  ```

  A called workflow sees its caller's event. In `release.yml` that event is `push`.
- A weekly job in a lane that `nightly.yml` calls tests `github.event.schedule`. Its
  `github.event_name` is `schedule` every night.
- The hub's reusable [`codeql.yml`](../.github/workflows/codeql.yml) runs one
  `build-mode: none` job per id in its `languages` input. Each repository's own `codeql.yml`
  calls it weekly and on a push to `main` ([the caller](adopting-in-a-new-project.md#the-codeql-caller)).
  GitHub refuses that upload while the default setup is on.
- A consumer may pin a hub commit once tier 1 is green on that commit. It waits for no nightly or
  release run. The shared `default.json` opens the ANTfrastructure gitlink pull request daily
  before 5am UTC. It merges itself once the consumer's tier 1 is green. To pin one commit by hand, use
  [`pin-antfrastructure-submodule.py`](adopting-in-a-new-project.md#bumping-the-pin).
- `lint-workflows.sh` fails an unfiltered push (`push-scope`). It also fails a push or pull
  request workflow without a group (`concurrency`). The same check fails a caller of
  `submodule-pins.yml` that sets `cancel-in-progress: true`.

## The consumer lanes

Every consumer moves to the three tiers in one round. Its `nightly.yml` calls the heavy
lanes. Its `codeql.yml` calls the hub's on its own weekly minute. The table shows the lanes
before that round. A repository's own CI page names its tier-1 build.

| Repository | On every push to `develop` | On request, and on `main` |
|---|---|---|
| OmniAccelerANT (since 2026-10-15) | `linux-x64.yml`; `submodule-pins.yml` when a pin moves | `linux-arm64`, `windows-x64`, `windows-arm64`, `android`, `web` through `on-request.yml`; all of them through `release.yml` on `main` |
| OxidANT (since 2026-10-15) | `linux-x64.yml` and `lint-gates.yml`; `submodule-pins.yml` when a pin moves | `linux-arm64`, `linux-riscv64` (also weekly), `windows-x64`, `windows-arm64-cross` through `on-request.yml`; all five through `release.yml` on `main` (since 2026-10-16; the version is `Cargo.toml`'s; first: v2.3.4, 2026-10-16) |
| AccelerANTgine (since 2026-10-16) | `linux-x64.yml` and `lint-gates.yml`; `submodule-pins.yml` when a pin moves | `linux-arm64`, `linux-riscv64`, `windows-x64`, `windows-arm64-cross` through `on-request.yml`; all five through `release.yml` on `main` (since 2026-10-16; the version is `CMakeLists.txt`'s `project()`; first: v0.0.1, 2026-10-16) |
| BeschleunigerBallett (since 2026-10-16) | `linux-x64.yml` and `lint-gates.yml`; `submodule-pins.yml` | `linux-arm64`, `linux-riscv64` (its GPU shards also weekly), `windows-x64`, `windows-arm64-cross` through `on-request.yml`; all five through `release.yml` on `main` (since 2026-10-16; the version is `VERSION.txt`'s, the notes come from the `CHANGELOG.md` it gained that day; first through it: v1.5.0, 2026-10-17) |
| OrchestrANT (since 2026-10-16) | `linux-x64.yml` and `lint-gates.yml`; `submodule-pins.yml` when a pin moves | `linux-arm64`, `linux-riscv64`, `windows-x64`, `windows-arm64-cross` through `on-request.yml`; all five through `release.yml` on `main` (since 2026-10-16; the version is `VERSION.txt`'s). It replaced the pushed `v*` tags, whose four lanes each attached their own packages. Its dry run for 0.0.31 passed all 13 jobs on 2026-10-17 (38955101443), Windows arm64's pyyaml on CPython 3.15 included |
| WebDavClient (since 2026-10-16) | `linux-x64.yml` and `lint-gates.yml` | `linux-arm64`, `windows-x64`, `windows-arm64` through `on-request.yml`; all four through `release.yml` on `main` (since 2026-10-16; the version is `VERSION.txt`'s; first through it: v0.10.0, 2026-10-16) |

jotrockenmitlocken builds and deploys its site on every push (`web.yml`), and ANThology
and DocumANTation run only their docs; none of the three has a platform lane to request.

A repository on the [nightly model](branch-and-release-strategy.md#nightly) runs tier 1 on a
pull request and a push to `develop`. Its heavy lanes then run in the nightly run, which
skips them when `develop` did not move.

What else decides whether a lane runs:

- **Path filters.** BeschleunigerBallett's Linux x64 lane ignores a push that
  touches only `**.md` or `docs/**`. Most `submodule-pins.yml` callers run only
  when `.gitmodules` or `third_party/**` changes. A workflow that a path filter
  leaves out does not start at all; it does not report `skipped`.
- **Push only.** jotrockenmitlocken's `web.yml` builds and deploys on a push, not
  on a PR.

## This repository's lanes

**None of them builds a container image.** The image chains run on the build hosts
(`windows/Build-Buildkit.ps1`, `linux/scripts/build-cross-chain.sh`), and no workflow here
reacts to a commit-message token. Both name columns follow the family's naming convention
(2026-09-24); the purposes were the README's CI table until 2026-10-19.

| Workflow | Shown as | Trigger | What it runs |
|---|---|---|---|
| `nightly.yml` | Nightly · develop when it moved | 01:07 UTC daily, and dispatch (input `force`) | `nightly-gate.yml`, then `linux-x64.yml`, `docs.yml` and `windows-x64.yml` when `develop` moved, then the `Nightly verdict` job ([Nightly](branch-and-release-strategy.md#nightly)) |
| `linux-x64.yml` | Linux x64 · preflight + mutation gate | `nightly.yml`, a PR to `main`/`develop`, and dispatch | the shell preflight gate suite, the `integration` suites, and the mutation gate as sharded jobs; a recursive checkout in which `verify_submodule_cycles.py` fails any submodule, at any depth, that vendors this hub again. A PR runs preflight, `submodule-cycles` and `pr-mutations` (the mutation gate over its changed files) instead of the shards, and the `PR verdict` job over all three. A safe PR's preflight runs only the suites it can break ([tiers](test-tiers.md#where-each-tier-runs)) |
| `docs.yml` | Docs · build + publish | `nightly.yml`, `release.yml`, a PR to `main`/`develop`, and dispatch | the Sphinx configuration type check, then the hub's site through `build-docs.yml`: `build-docs.sh`, the link gate, and on a push to `main` or a nightly run the upload. A PR runs only the type check |
| `release.yml` | Release · docs, then v<version> | a push to `main`, and dispatch (a dry run elsewhere) | the version check, the site, then the tag and its notes ([the hub's own release](branch-and-release-strategy.md#the-hubs-own-release)) |
| `windows-x64.yml` | Windows x64 · script tests | `nightly.yml` and dispatch | PowerShell lint, strict complexity with an uploaded JSON report, `windows/scripts/tests`, targeted Pester coverage reports, and the `msi-frame` job, which installs, upgrades and removes an MSI of each kind ([`msi-packages.md`](msi-packages.md#what-the-lane-proves)) |
| `python-refactor.yml` | Python refactor · patch preview | dispatch or `workflow_call`, with one tracked Python file path | pinned safe Ruff fixes and formatting, quality checks, then an uploaded patch and logs; read-only repository token |
| `python-static.yml` | Python static analysis (reusable) | dispatch or `workflow_call` | uv-locked Ruff and ty over tracked Python; reports findings by default and gates them with `strict: true` |
| `code-quality-report.yml` | Code quality measurements (reusable) | dispatch or `workflow_call` | rooted size, complexity, duplication and consumer-to-hub Bash/PowerShell reuse reports under ignored `logs/`; owned nonfork callers fail if their pinned Hub lacks the reuse scanner |
| `windows-arm64.yml` | Windows arm64 · bundle device gate | daily, dispatch, and a push that touches the gate's files | a `windows-2025` job packs the published `:winarm64` runtime bundle, a `windows-11-arm` job runs `Test-Arm64Bundle.ps1` over it |
| `windows-nsis-probe.yml` | Windows x64 · NSIS setup probe | dispatch | `Measure-NsisSetup.ps1` in the published `:winamd64` image over a release's x64 bundle ZIP: makensis version, zlib and solid-LZMA time, peak RAM and size, the 7-Zip listing, a PNG `.ico` and a silent Start-menu shortcut install; uploads `nsis-probe.json` and proves no shipped installer |
| `llm-stack-serving.yml` | LLM stack · serving | a push to `main`/`develop` or any PR that touches `linux/llm-stack/**` | the compose shape and the backend registry. The NAS census test left with the census tool for OrchestrANT on 2026-09-15 |
| `submodule-pins.yml` | Submodule pins (reusable) | push/PR that touches `.gitmodules`, `third_party/**`, the pin suite, the Pester action or its shared module installer; also `workflow_call` | the submodule-pin invariant suite, including consumers that use a separate hub checkout |
| `actions-selftest.yml` | Composite actions · self-test | push/PR that touches `.github/actions/**`, Mondays, and dispatch | the composite actions under `.github/actions/` exercised against themselves; dispatch adds the deep Windows lane |
| `consumer-inventory.yml` | Consumers · inventory | Mondays, dispatch, and push/PR that touches its own inputs | clones every repo in `.github/consumers.json` and grades who still calls each hub entry point; files an issue when a reference dangles |
| `ghcr-cleanup.yml` | GHCR · cleanup | every third day, dispatch | `ghcr-prune-candidates.sh` deletes candidate-only versions older than 30 days that no live file names; `ghcr-prune-package.sh` then deletes untagged versions no kept tag references, in the public and the private `-stages` package, 14-day age guard |
| `security-audit.yml` | Security audit | every push and PR to `main`/`develop`, Mondays, dispatch; also `workflow_call` | `security-audit.sh` over every tracked lockfile: push and PR fail on a new HIGH or CRITICAL finding, the rest report; uploads `security-audit.json` ([`vulnerability-scanning.md`](vulnerability-scanning.md#lockfile-audit-security-auditsh)) |
| `codeql.yml` | CodeQL (reusable) | Sundays 03:07 UTC, a push to `main`, dispatch (input `languages`); also `workflow_call` | CodeQL with `build-mode: none`, one matrix job per language ([the tiers](#the-tiers)) |
| `sbom.yml` | SBOM | Mondays, dispatch | SBOM generation |
| `stale-docs-check.yml` | Docs · stale check | Mondays, dispatch | stale doc references and broken script paths |
| `ort-web-parity.yml` | Docs · ORT Web detector parity | push to `develop` that touches its files, Mondays, dispatch | DEIM on the two-cats photo in each ORT Web build of the amd64 image in headless Chrome, against the native CPU run; uploads `ort-web-parity` ([`docs-sites.md`](docs-sites.md#detector-parity-of-the-ort-web-builds)) |
| `develop-red.yml` | Develop red · watch | hourly, dispatch | one `develop-red` issue per family workflow whose `develop` run is red, closed once it is green ([`github-cli-pipeline-monitoring.md`](github-cli-pipeline-monitoring.md#a-red-develop-opens-an-issue)) |
| `develop-red-selftest.yml` | Develop red · self-test | dispatch | fails or passes as its `outcome` input says, to prove the watch |
| `fleet-health.yml` | Fleet health · weekly | Mondays 09:00 UTC, dispatch | `fleet-health.py --clone --compare previous-run` over the four AI repos; uploads `fleet-health-json`, fails only on exit 2 and keeps one `fleet-health` issue while a code metric regresses ([`fleet-health.md`](fleet-health.md#the-workflow)) |

### Quality-report capability mode

`code-quality-report.yml` defaults to `quality-report: false` and `quality-report-mode: legacy`. `on`/`off` override the boolean. `auto` ORs it with `--print-capability ci-artifacts`. Call and dispatch share defaults. Empty dispatch values retain measurement-only runs. Only remote-backed `[[artifact]]` rows count. `[[output]]`, `[perf]`, `[[metric]]` and local rows do not. Malformed TOML, schema or rows, including wrong types and kinds, exit 2. True/false exit 0/1. It writes and fetches nothing. Install, grading and 90-day upload share it. The 30-day upload stays `always()`. Private reads may need `actions: read`.

The hub runs the [nightly model](branch-and-release-strategy.md#nightly). A pull request
into `develop` runs:

- `submodule-cycles` and `Type-check Sphinx configuration`
- `verify` (`renovate-entrypoint.yml`) and `audit` (`security-audit.yml`)
- the path-filtered `actions-selftest.yml`
- preflight, `script-tests`, `pr-mutations`, `PR verdict`
  ([the pull request check](mutation-gate.md#the-pull-request-check))

A [proof receipt](proof-receipts.md#what-ci-accepts) can stand in for the first three.
Only the owner's pull request reads one.
The mutation shards and the site build skip there by a job-level `if:`.
They run in `nightly.yml` with the Windows script tests. Its `Nightly verdict` grades the `develop` head.

### Risky pull requests

A pull request that changes a Dockerfile, a git hook, a workflow, a gate or the test
harness is risky. The gates are the top-level `linux/scripts/verify*` and `lint-*.sh`
scripts, `docs/scripts/verify_*.py` and `mutation_*.py`, `preflight.sh` and the
verdict scripts. The harness is `run-tests.sh` and `test-harness.sh`. So is
[`test_impact.py`](test-tiers.md). A suite, a
fixture, a mutation recipe, a census or an `.allow` list is not risky. That is the
owner's choice: the nightly full run catches a broken one.
[`pr_risk.py`](../linux/scripts/pr_risk.py) holds the one path list, and both the `PR verdict` job and a local merge script read it. The verdict
diffs `origin/<base>...HEAD`. On a risky pull request it is red unless `preflight`, `script-tests` and
`pr-mutations` ran and succeeded, even if a job was dropped from its `needs`. A diff it
cannot take counts as risky. Before merging, `pr_risk.py checks` reads `gh pr checks`:
a risky pull request needs `preflight`, `pr-mutations` and `PR verdict` to pass. A
skipped check is not a pass. The test is `test-pr-risk.sh`. Neither check stops a merge
unless branch protection requires `PR verdict`.

The Hub's `linux-x64.yml` uses one concurrency group per ref. On `develop`, a newer
nightly or dispatched run leaves the running preflight and mutation shards alive. GitHub
keeps the latest pending run and starts it after the active run ends. Pull requests and
`main` still cancel an older active run in their own group. This policy keeps a verdict
whole; it does not change the jobs, shards or timeouts.

The `workflow_call` ones run when a caller runs:

| Workflow | Shown as | What it runs |
|---|---|---|
| `build-docs.yml` | Docs · build + publish (reusable) | builds a docs site in the image, adds the hub's `.htaccess`, checks its links, and publishes it on a push to `develop` or `main`, and on a dispatch or a scheduled run when asked ([`docs-sites.md`](docs-sites.md#the-reusable-workflow)) |
| `nightly-gate.yml` | Nightly · gate (reusable) | whether a nightly run of `develop` has work: `nightly-changed.sh` compares the head with the caller's earlier completed runs ([Nightly](branch-and-release-strategy.md#nightly)) |
| `green-tree-gate.yml` | Green tree · gate (reusable) | whether a lane has to run, or [its pull request](save-runner-time.md#skip-a-build-that-the-pull-request-proved) or [a local run](lane-receipts.md) was green on the same files |
| `python-ci-linux.yml` | Python CI · Linux (reusable) | Python lint and tests on Linux, for consumer repos; never triggers here. `arches` picks the rows (default `x64 arm64`) |
| `python-ci-windows.yml` | Python CI · Windows (reusable) | the same for Windows |
| `lint-gates.yml` | Lint gates (reusable) | `run-lint-gates.sh` over a consumer tree, with duplication reporting; its inputs add [the small checks](one-lint-job.md) |
| `powershell-quality.yml` | PowerShell quality (reusable) | PSScriptAnalyzer and rooted complexity JSON for a consumer's selected PowerShell tree |
| `mutation-gates.yml` | Mutation gates (reusable) | consumer-owned tracked recipes and nonempty shard proof |
| `clean-host.yml` | Clean host · Linux packages (reusable) | installs and starts a run's Linux packages on a bare runner; writes a receipt for a GPU candidate ([`gpu-hand-receipts.md`](gpu-hand-receipts.md#check-a-candidate-on-a-clean-host)) |
| `windows-clean-host.yml` | Clean host · Windows GPU packages (reusable) | the same for Windows GPU packages, with the caller's check script |
| `gpu-receipt.yml` | GPU receipt · file a hand run (reusable) | checks and keeps the receipt of a run on the owner's machine ([`gpu-hand-receipts.md`](gpu-hand-receipts.md#file-the-receipt)) |
| `gpu-promote.yml` | GPU packages · promote (reusable) | gives a release the GPU packages that have all three receipts ([`gpu-hand-receipts.md`](gpu-hand-receipts.md#promote-the-packages)) |
| `container-ci-windows.yml` | Container CI · Windows (reusable) | the family's Windows container lane: x64, and the arm64 cross lane with its arch gate and a run on `windows-11-arm` ([`windows-cross-builds.md`](windows-cross-builds.md#consumer-cross-lanes-container-ci-windowsyml)) |

`container-ci-riscv64.yml` and `release-packages.yml` are `workflow_call` too, and
`ci-host-speed-probe.yml`, `riscv64-sysroot-probe.yml`, `sccache-release.yml`,
`windows-image-census-probe.yml`, `windows-arm-debugger-probe.yml` and `zstd-pull-probe.yml` (CON99) run only by
hand (`workflow_dispatch`).

## A `skipped` job is still not a pass

A job with an `if:` reports `skipped` when the condition is false, and a badge or
`gh run view` shows that like a success. Such jobs remain: the feature check above,
`python-ci-windows.yml`'s build and lint jobs (each gated by an input), and
`container-ci-windows.yml`'s `windows-11-arm` run job (only with `target-arch:
arm64` and a `run-command`). Read the conclusion per job:
[`github-cli-pipeline-monitoring.md`](github-cli-pipeline-monitoring.md).

## The workflow file renames

The fleet's rename to [one file per platform and arch](adopting-in-a-new-project.md#workflow-file-names-and-display-names), old name to new:

| Repository | Before | After |
|---|---|---|
| ANTfrastructure | `ubuntu26.04.yml` | `linux-x64.yml` |
| ANTfrastructure | `windows-scripts.yml` | `windows-x64.yml` |
| OxidANT | `rust_ubuntu26_04.yml` | `linux-x64.yml` + `linux-arm64.yml`, sharing `reusable-linux.yml` |
| OxidANT | `rust_windows2025.yml` | `windows-x64.yml` |
| AccelerANTgine | `linux_run.yml` | `reusable-linux.yml` |
| AccelerANTgine | `linux_run_x86.yml` | `linux-x64.yml` |
| AccelerANTgine | `linux_run_arm.yml` | `linux-arm64.yml` |
| AccelerANTgine | `windows_run.yml` | `windows-x64.yml` |
| OmniAccelerANT | `dart_on_native_linux.yml` | `linux-x64.yml` + `linux-arm64.yml`, sharing `reusable-linux.yml` |
| OmniAccelerANT | `dart_on_native_windows.yml` | `windows-x64.yml` |
| OmniAccelerANT | `dart_build_android_app.yml` | `android.yml` |
| OmniAccelerANT | `dart_on_web_linux.yml` | `web.yml` |
| BeschleunigerBallett | `Linux.yml` | `reusable-linux.yml` |
| BeschleunigerBallett | `Linux_x86.yml` | `linux-x64.yml` |
| BeschleunigerBallett | `Linux_arm.yml` | `linux-arm64.yml` |
| BeschleunigerBallett | `Windows.yml` | `windows-x64.yml` |
| OrchestrANT, WebDavClient | `windows-2025.yml` | `windows-x64.yml` |
| WebDavClient | `ubuntu-26.04-amd64-arm64.yml` | `linux-x64.yml` + `linux-arm64.yml` (2026-09-25, through `arches`) |
| OrchestrANT | `ubuntu-26.04-amd64-arm64.yml` | kept for now; the same split is open to it (`arches`) |
| jotrockenmitlocken | `dart.yml` | `web.yml` |
| ANThology | `dart.yml` | `docs.yml` |
| DocumANTation | `docs-pages.yml` | `docs.yml` |

Some hub pages cite a consumer workflow by a LINE number from before the rename, such as the
table in [`ftp-deploys.md`](ftp-deploys.md). They are dated records and keep the old name.

## 2026-09-24 to 2026-10-15

Every platform lane ran on every push and PR, with no commit-message opt-in and no
`if:` on any platform job. The repositories that have not moved still work this way.

## Before 2026-09-24

The Windows lane and the Linux arm64 lane were opt-in per commit: `[build-win]` or
`[build-arm]` had to be in the pushed HEAD commit's message
(`github.event.head_commit.message`), or the workflow reported `skipped`. A
consumer note, a run log or a commit message from before that date may still
name those two tokens; nothing acts on them any more. Today's tokens have a
different form, `[ci <lane>]`, and are read by `on-request.yml`.
