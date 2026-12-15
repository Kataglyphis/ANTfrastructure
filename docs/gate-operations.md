<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Gate operations

Part of [Code quality tooling](code-quality-tooling.md). The sections below moved here from that page unchanged; its headings stay behind as pointers, so existing links keep working.

## Installer import fixture scope

Copied installer import tests set their own native build mode before sourcing the
Rust preamble. An inherited cross-image mode with no target list cannot replace
the expected missing/empty/partial/parse diagnostics with an earlier nounset error.
The regression repeats valid cold imports under that ambient cross state; it
does not install Rust, fetch archives or qualify any target compiler.

## Git Bash symlink prerequisites

Start Git and Bash with `MSYS=winsymlinks:nativestrict` when running the Hub's
Linux fixtures on Windows. The default copy behavior does not satisfy tests
that inspect `readlink`, including the QNN ORT-home shim. Native symlink creation
must actually succeed; a missing privilege is a prerequisite failure, not a
skipped assertion. This does not make Windows a substitute for Linux-only gates.
See [MSYS2's symlink modes](https://www.msys2.org/docs/symlinks/).

Consumer-hook fixtures compare Git's canonical repository root in hook output.
Native Git may report `C:/...` for a fixture Bash created under `/tmp/...`.

## Preserved local proof workflows

On Windows Git Bash, compiler-less CMake fixtures still need an installed
generator. If the default NMake generator fails at `nmake -?` before the cases,
select an existing Ninja with `CMAKE_GENERATOR=Ninja` for that check or commit
only. Preserve every target/compiler identity, assertion and mutation control;
this environment prerequisite proves neither compilation nor image acceptance.

Python module suites share `linux/scripts/tests/python-proof-fixture.sh` for module
loading and unittest execution. The wrapper requires raw success, a positive executed
test count and an exact successful summary; a zero-exit empty or failed suite is red.
Fixture-path environment state survives both passing and failing callbacks unchanged.
The WASM pass/cache entry points share allocation and companion staging; cache-specific
cases live in `onnx_web_cache_cases.sh`, and their expected flags come from the independent
`wasm_proof_fixture.py`. Copies of those suites must carry their shared companions.
These controls validate test transport, not the production gate's own assertions.

The WebGPU runtime transport fixture supplies and asserts the FT dependency NumPy version
and target architecture before checking every ORT interpreter branch. Both successful and
failed factory callbacks must leave a completed transport; argument mutations prove these
fixture assertions fail. Stub interpreters do not establish real dependency installation,
factory registration or final image acceptance.
The SDK dispatch fixture quotes its log redirection and checks complete child argv;
space-containing temporary paths must leave no sibling file in the suite TMPDIR.
The cache-launcher fixture redirects the shared helper's actual image fallback,
so a real image launcher cannot replace its expected bare fallback. Standalone
library checks require a source command; a ShellCheck annotation alone is refused.
These source checks do not establish unconditional execution inside a branch.
GPU graph fixtures clear inherited accelerator/package defaults before their explicit
CPU and conflict cases; a poisoned-image environment replay guards that isolation.

`probe-rust-child-under-dart.sh NEW_OUTPUT` compiles a Rust FFI fixture with the canonical
native supervisor and runs it in a real Dart VM with an active child. Default mode requires
all64 worker statuses, observed external supervisor reaping and correct raw failure, signal,
timeout and exec-error controls. It retains compiler/VM versions, JSON results and C compiler
cache statistics through `lib/isolated-helper-compile.sh` and `capture-sccache-command.sh`.
The same builder compiles the canonical HIP executable and fake runtime with ASan; nine
native-worker checks require normal teardown, including exit86 and an exact17-byte LSan
negative control. These checks execute while the bounded Dart child is live. The wrapper also
requires the real report: `--teardown-negative-control` uses a compiled early-exit86 fixture
which passes raw status checks but fails without sanitizer teardown. Its report-gate mutation
is caught against a green baseline. The local engine default seccomp profile passes this
actual probe; generic isolated-preflight security settings stay unchanged. Earlier opted-out
container proofs retain their own scope. The C supervisor is not sanitizer-instrumented.
The measured cache covers local C/C++ objects, not Rust or S3.

Both Linux source-CI jobs use `.github/actions/native-worker-test-tools`, which caches the
SDK by the existing Flutter archive checksum and calls `ensure-native-worker-test-tools.sh`.
The isolated bootstrap calls the same script. It requires working C/C++, Rust and sccache,
then reuses `setup-flutter.sh --keep-cache` to retain and execute the pinned bundled Dart.
The existing PE-tool step already supplies Rust/Cargo; test setup adds the cache package.
Fresh ordinary image installs still strip the archive cache. Fixture/archive and YAML wiring
checks do not prove a hosted CI run or the entire fresh isolated bootstrap.
The host parity verifier uses the same `parse_cli_value_options` owner for its value flags;
its bound `+CALLBACK` retains help alias binding, complete remaining argv, active errexit and
unknown-option exit. Legacy status-count callbacks retain their existing contract.
The frozen help-receipt matrix and explicit empty/spaced-value controls cover that reuse.
`--expect-status-loss` selects the original failing runner; `--idle-reaper` omits the Dart
child. The shared Rust suite also runs this real VM path and retains failures before fixture
cleanup. Use a bounded owned-container unit with the cleanup hook below. These source tests
prove no installed bridge or GPU inference; see the
[external-reaper failure](failure-modes.md#a-native-child-returns-echild-while-running-under-dart).

Compiler-tool fixtures normalize generated source/output basenames, independently of the temporary root.
`test-compiler-tool-toggles.sh` keeps a synthetic path-with-spaces control outside `/tmp`; its mutation
restores the old hard-coded prefix and must fail. This tests the argument recorder, not real cache hits.

Regular operational drivers live under `linux/scripts/` and are versioned with their tests. The [operational toolkit](local-proof-workflows.md) also preserves full-preflight sealing, compiler/SDK qualification, cache diagnostics, checkpoints and authorized host cleanup; its inventory maps former session helpers to their canonical owners.
The [operational memory appender](local-proof-workflows.md#operational-memory-appends) shares host transport and evidence utilities, checks controller absence and preserves exact prefix/append snapshots. Its entry, two companions and independent fixture belong to strict type and parameter/return scopes; the synthetic type fixture checks every added path. File locks and name observations do not exclude uncooperative writers or make file/proof updates crash-atomic.
Shared Python test siblings also remain in the type checker's search roots. The independent synthetic import chain reaches that directory; removing the root must fail without suppressing unresolved fixture imports or reducing file coverage.
Reuse these tools instead of reconstructing a scratch script on each session. Keep each run's
inputs and evidence under ignored `logs/`; choose a new directory for a new attempt.

```bash
python3 linux/scripts/run-isolated-preflight.py --revision HEAD \
  --output logs/test-results/preflight-001 --name ant-preflight-001 --engine nerdctl --jobs 4 --memory 12g
```

The runner preserves a complete Git clone at the selected commit in `source/`, even when the
working tree has later edits. It uses that commit's pinned Ubuntu base and versioned
`isolated-preflight/bootstrap.sh` and `worker.sh`, then runs every `make preflight` slug as a
nonroot user. The engine init reaps orphaned descendants so strict process-group cleanup can
observe disappearance; nerdctl requires `tini` on the host PATH. A timeout wrapper alone does not
reap adopted children. This keeps the default seccomp profile and capabilities unchanged.
Setup reuses the canonical uv, PowerShell, PE-tool and locked quality-tool installers;
`en_US.UTF-8`, Python headers, pip and Chromium are checked prerequisites. Setup also installs
free-threaded CPython from the same `PYTHON_VERSION` pin and passes its managed path through
the clean worker environment. Version drift, a GIL-enabled interpreter or missing FT headers
fails before the gates; the real extension/GIL case must run rather than print its optional skip.
No selection or shard
knob is inherited. `preflight.log` preserves raw output; `run.json`, `container.cid` and `reports/`
retain source, base digest, bootstrap hash, tool versions and results. This is a local gate proof,
not image acceptance or a hardware test. An apt repository or tool download must remain available.

For a cached family image, pass `--image IMAGE` and optionally `--native-tools-cache PREFIX`.
The latter mounts the retained SDK prefix read-only at `/opt/preflight-native-tools`; the same
pinned installer validates reuse. This avoids reconstructing the runner and its report permissions.
The receipt records the explicit image selection and cache path; such a replay does not establish
fresh Ubuntu provisioning or a newly downloaded SDK. nerdctl still requires host `tini` on PATH.
For a long unit, generate a fresh UUID hex token before launch and pass `--run-id TOKEN` so its
independent `ExecStopPost` cleanup uses the same owner label, token and CID from the start.
Malformed tokens refuse before allocating a run; do not reuse a prior invocation's token.

The source bind is read-only and separate from writable reports. Rootless uid mapping requires a
temporarily writable report directory; cleanup restores mode 0755 and never changes bind ownership.
Only containers bearing this invocation's random ownership label can be removed. Worker failures
keep their raw status; an interruption leaves an unobserved command status null and records its
signal exit separately. Missing container evidence or failed cleanup cannot pass. For a user unit,
wrap the same command with `bash linux/scripts/run-user-unit.sh --unit ant-preflight-001 --max 4h --`.
It keeps your PATH, so uv stays found. It sets a bounded stop timeout for cleanup. It also stops
systemd from expanding a Bash expression in argv; see [the observed failure](failure-modes.md#systemd-expands-a-bash-array-before-starting-a-detector).
Container payloads may live outside the starter unit; verify their owned IDs are stopped or absent.
A native detector survived its starter timeout; preserve the failed evidence and use an owned-container
cleanup runner before another long probe ([recovery](failure-modes.md#a-timed-out-container-starter-leaves-the-detector-running)).

`cleanup-owned-containers.py` is the independent `ExecStopPost` hook for long container units.
Generate one fresh `uuid.uuid4().hex` token before starting, use it in a dedicated
`org.kataglyphis.*` ownership label on `nerdctl run`, and pass that same label, token and CID file:

```bash
python3 linux/scripts/cleanup-owned-containers.py --engine nerdctl \
  --owner-label org.kataglyphis.local-proof --run-id "$proof_run_id" \
  --cidfile "$proof_output/container.cid" --output "$proof_output/cleanup.json"
```

Put the absolute command in the unit's `ExecStopPost=` property, without a leading `-`, and use
`TimeoutStopSec=300`. Quote paths inside the property as systemd arguments, and retain
`--expand-environment=no`. The hook then runs even after a killed starter. A manual call after
handoff does not provide that guarantee. Keep the container foregrounded, without a restart policy;
bound the payload itself as well. The hook checks full IDs, live ownership labels and any recorded
CID before a destructive command, then verifies removal against the global container inventory.
`--retain` stops instead of removing and requires exited/created, Running=false and PID0, preserving
failed filesystems. Engine errors, false-success commands or late owned containers fail cleanup.
An existing output is refused before touching containers; choose a fresh receipt for each invocation.
Cleanup success proves stopped-or-absent only, never a successful workload. The shared owner module
also serves isolated preflight's finally cleanup; copy `owned_containers.py` and `host_commands.py`
beside either entry point. A final receipt and terminal unit state must both be checked.
The local lifecycle proof covers raw workload exits0/37 and SIGKILL starter timeouts with both
removal and stopped-container retention. It does not exercise a model, GPU or published image.

For rootless nerdctl, prepare a private client directory containing `config.json`
with `{"auths":{}}` and pass its path as `DOCKER_CONFIG` for the invocation. The
base is public and pinned; this avoids a Windows credential helper inherited from
the user's Docker configuration. Select the native Linux CLI and wait for the
existing rootless daemon to become ready. Preserve the user's authentication and
context files. A hanging preparatory pull is not a started preflight; retain its
failure before a fresh invocation ([observed failure](windows-failures.md#error-getting-credentials---err-exit-status-1)).

```bash
python3 linux/scripts/watch-build-units.py --unit rebuild-sequence-37.service \
  --chain-status chain-status-nvidia.json --log logs/build-logs/rebuild-sequence.log \
  --output logs/test-results/build-watch.jsonl --timeout 7200
```

The watcher only observes existing user units. `Result=success` on a running unit is not terminal.
Its own timeout leaves producers running. Optional `--preflight-container ant-preflight-001`
executes the versioned `preflight-status.py`; that probe locates mutation and script-test outputs by
content, so a changed job order does not silently select another gate. Observations do not create
acceptance receipts. Both Python host drivers require their sibling `host_commands.py`; the watcher
also needs `preflight-status.py`. Preserve these companions when copying a tool.

Use `linux/scripts/source-ci.py` for [source CI evidence](github-cli-pipeline-monitoring.md#preserved-source-ci-evidence)
and `linux/scripts/seal-mutation-unit.py --unit NAME.service --manifest MANIFEST --log LOG --output PROOF`
to seal a completed local mutation run before stopping its user unit. `--selected` requires the exact
selected manifest; the tool compares every executed ID, refuses duplicates, unloaded units and live
processes, and preserves terminal evidence even when stopping fails. Success after stopping is written
separately to `PROOF-stopped.json`; a terminal-only file is not a completed seal.

`capture-sccache-command.sh NEW_OUTPUT -- COMMAND [ARG...]` preserves text/JSON cache counters and both
statuses on every command exit. Text counters also go to stderr. A failed command retains its raw
status; failed stats turn an otherwise successful command red. Both shell entry points use `lib/cli-value-options.sh` and its logging companions for help/argument validation.
Run the cache wrapper inside the image containing sccache; it neither starts a unit nor selects a container. Do not reuse an evidence directory.

For the real tiny AMD ownership regression, run inside the selected image with GPU access:

```bash
bash linux/scripts/capture-sccache-command.sh /evidence/ownership-001 -- \
  bash linux/scripts/probe-migraphx-ownership.sh /evidence/ownership-001 \
    /work/migraphx-001 /work/migraphx-prefix-001 /models/relu.onnx
```

The model must have one float `x` input and `y` output, shape `[1]`, implementing Relu. Use absolute
paths and separate work/prefix/output paths for each attempt. The runner calls the production builder,
compiles `shared/native/tests/ort_plugin_runtime_probe.cpp` through the guarded cache launcher and
requires CPU plus two V2 GPU sessions with ASan/LSan enabled. The versioned runtime audit requires
three distinct profiles and delegates operator/per-run validation to `shared/python/verify_ort_profile.py`;
`--device migraphx-plugin` selects the plugin's `MIGraphX` profile name. This is a tiny session and
ownership proof, not full media acceptance, finished packages or detector parity. Old-image and
standalone-module evidence cannot certify a later image. Optional final CORE_DIRECTORY selects the
image's existing cache/Python companions; the default is `/opt/scripts/core`.

For a native ORT plugin load/export check, use [the permanent probe](linux-accelerator-images.md#repeat-a-native-plugin-probe).
For another consumer platform, preserve the full contract with [the plan command](image-acceptance.md#preserve-a-platform-specific-plan).
`test-proof-workflows.sh` uses an isolated Git fixture and a fake engine to prove source preservation,
raw statuses, container ownership, report permissions and native-probe cleanup; it does not build
images, load a real native module or run a GPU. The corresponding mutations must fail assertions.

Unix mutation commands each receive a fresh `XDG_CACHE_HOME`, retained until their children have
been reaped. Parallel PowerShell processes otherwise share a .NET startup profile; a corrupt profile
can fail an unmodified baseline with exit 134 and a truncated assembly identity. This matches
[PowerShell issue 26528](https://github.com/PowerShell/PowerShell/issues/26528) and
[.NET runtime issue 121977](https://github.com/dotnet/runtime/issues/121977). The observed local
profile was removed with its disposable container, so its bytes do not independently prove that
cause. The guard leaves `HOME`, explicit caches such as `UV_CACHE_DIR`, raw exit statuses and
Windows environment policy intact. It isolates separate commands on Unix; it does not serialize
PowerShell children inside one command or fix the .NET implementation. `test-mutation-cache.sh`
checks overlap, timeouts, output and cache lifetime; both cache mutations must bite. No automatic
retry turns a failed baseline green.

Shell fixtures pass environment assignments as individual quoted arguments. The QNN Community
fixture exercises plain and spaced PATH/cache/extract values with fake archive bytes. Its three
unquoting mutations must fail the planted spaced case even on a clean Linux PATH; these checks
do not prove a real SDK transfer or hardware inference. See [the failure](other-failures.md#qnn-community-test-fails-with-a-spaced-path).

## Where the gates run

Four places run the gates, deliberately not the same set.

| when | what runs | cost |
| --- | --- | --- |
| every `git commit` | `linux/host-config/git-hooks/pre-commit` — the 22 cheap whole-tree slugs, `shellcheck` + the warning ratchet on STAGED shell, the doc gates only when `docs/` is staged, the derived doc numbers when a page that quotes them is staged, and the mutation gate on at most `PRECOMMIT_MUTATION_CAP` (default 16) entries whose find sits on a changed staged line, newest first | 8.0 s one-file, 27.2 s for a 43-file commit (measured 2026-09-04) |
| every `git push` | `linux/host-config/git-hooks/pre-push` — refuses an unfetched remote tip, then doc numbers and comment size, `--stale-check` over the whole manifest, and the mutation gate over `--push-range`, with Chrome suites proved here and only WebGPU-adapter suites delegated to CI and counted. `--no-verify` only with a by-hand `--changed` proof named in the report ([§ The pre-push hook](mutation-gate.md#the-pre-push-hook)) | 16 to 339 s over four replayed commits with 10 to 481 entries (measured 2026-11-04) |
| before a rebuild, by hand | `make preflight` — all slugs | minutes (the secret scan alone is ~170 s) |
| nightly on a moved `develop` | `.github/workflows/linux-x64.yml`, called by `nightly.yml` — `preflight.sh` with `PREFLIGHT_SKIP=mutations`, a pinned WebDAV source type gate, plus the `mutations` slug as nine `PREFLIGHT_MUTATION_SHARD=K/9` jobs that together prove every entry, planned from `docs/scripts/mutation-costs.json` | CI |

Install the hooks once with `make hooks`: it sets `core.hooksPath` rather than copying into
`.git/hooks`, so both hooks are version-controlled and arrive with a clone. `git commit
--no-verify` bypasses the commit hook; then run `make preflight` before pushing.

The hook is a subset and its mutation step a sample on purpose: a pre-commit gate that takes
minutes teaches everyone to type `--no-verify`. A sample never reports as full coverage; it prints
how many of how many it ran ([§ The pre-commit hook's cost budget](mutation-gate.md#the-pre-commit-hooks-cost-budget)).

A recipe names the narrowest command that still bites (`-k <section>` through `t_sections`,
`Invoke-HarnessSuite.ps1 -Only <suite>`). The unfiltered suite keeps the same cases in preflight,
and a pick naming no section fails.

The hub's mutation jobs take shard K of a cost plan (`--shard-costs`) that keeps each test command
on one shard, so its baseline runs once per round. Refresh the table from a green run's cost lines
([the shard plan](mutation-gate.md#the-shard-plan)). When the gate gets slow, fix the suite that got slow; never
raise a timeout or sample in CI ([§ The mutation gate in CI, sharded](mutation-gate.md#the-mutation-gate-in-ci-sharded)).

`bash linux/scripts/preflight.sh` is the single source of the no-build gate list. The inventory is
its `KNOWN_SLUGS` array; do not enumerate it in a page. A new gate needs a `KNOWN_SLUGS` entry and a
`run_check` line, which `test-preflight-slugs.sh` enforces. Then regenerate the registry with
`python3 linux/scripts/verify_gate_registry.py --write`, and name its mutations `<slug>.<kebab>`.
The commit hook runs a subset through `PREFLIGHT_ONLY` / `PREFLIGHT_SKIP`; never copy the check
list into a new caller. Slugs, suites and shellcheck runs go side by side; `PREFLIGHT_JOBS=1`,
`RUN_TESTS_JOBS=1` and `LINT_SHELL_JOBS=1` run them in turn
([§ The gates run side by side](#the-gates-run-side-by-side)). On a Windows host, run
`MSYS=winsymlinks:nativestrict PREFLIGHT_PYTHON="uv run --no-project python" bash linux/scripts/preflight.sh`.

Manifest sizes, per-prefix mutation counts and the hook's own slug list are pinned by
`linux/scripts/tests/test-doc-numbers.sh`, which reads them out of `mutations.json` and the hook
and fails on drift ([§ Doc numbers are derived](code-quality-tooling.md#doc-numbers-are-derived)). Wall-clock figures
cannot be pinned: write them with the date they were measured, or leave the digit out.

The develop-red watch closes what can no longer pass, never by hand. Prove a change to it with
`develop-red-selftest.yml`
([A red develop opens an issue](github-cli-pipeline-monitoring.md#a-red-develop-opens-an-issue)).

`lint-shell.sh` without `--root` scans `linux/ansible/` as well as the build and host trees, and
`--list-files` owns the warning ratchet's scope. Keep new Ansible shell scripts in both scans. The
scope suite proves their selection.

## This repository's own gates

The sections below are the design notes per gate: why it exists (with the
numbers measured when it was added), what it checks, how to fix a finding, and
which suite and mutation guard it. Slugs in parentheses are the `preflight.sh`
names; `PREFLIGHT_ONLY=<slug> bash linux/scripts/preflight.sh` runs one gate alone.

Four slugs joined on 2026-09-03, in the order their sections appear below:
`gate-registry` (the meta-gate — is every other slug provable at all? — plus the
derived table), `code-complexity` (decision paths and nesting depth, beside
`code-size`), `dead-functions` (a shell function nothing anywhere names), and
`shellcheck-warnings` (a per-file, per-code ratchet over the advisory tier
`lint-shell.sh` prints but never gated). The same day `code-dupes` and
`env-knobs` gained the missing bookkeeping halves of their contracts — an
unrecorded shrink and a knob nobody reads any more now fail — and `mutations`
learned to refuse a bite recorded while that suite was already red. Before them
(2026-09-01), **`pkg-names`** resolves every package name the tree asks apt for
against the live Ubuntu indices, and **`advert-keys`** fails when a
version-shaped `ENV`/`ARG` is neither checked by the runtime smoke nor excused
with a reason. Before those (2026-08-31), **`code-dupes`** — token-normalised
duplication over shell, Dockerfiles and the Markdown outside `docs/`, so it
catches *renamed* clones the prose gate cannot see; deliberate twins are
budgeted in `docs/scripts/code-dupes.allow`. The checks
`preflight.sh` runs are its `KNOWN_SLUGS` array; which of them a suite or a
mutation actually proves is generated into `docs/code-quality-gates.md`, never
hand-maintained here.

### The gates run side by side

`preflight.sh` records the selected slugs and runs them `PREFLIGHT_JOBS` at a time (default: one
per CPU) through `linux/scripts/lib-ordered-jobs.sh`. Two run alone: `cmake-format` first, because
it builds `logs/tools/cmake-format-linux` in the tree the other gates walk, and `mutations` last, because it
copies the tree. Python writes no bytecode meanwhile. Each slug's output prints whole, in
registration order, so the log reads like a serial run, only sooner. One level down the same runner
drives `run-tests.sh` (`RUN_TESTS_JOBS`, suites in name order, same totals), and `lint-shell.sh`
runs one shellcheck per file `LINT_SHELL_JOBS` at a time and refuses a run that did not report on
every file. `wsl-quality.sh check --jobs N` passes the same limit to both nested runners. Each
knob set to `1` restores the serial path. The copied runner fixture clears the inherited
`RUN_TESTS_JOBS` before applying its case arguments. Its default case supplies serial and
invalid outer caps so either value leaking into the child fails the rendezvous assertions.

The runner's leftover check (`AGENTS.md`, no ghosts) cannot see a suite that writes `/tmp` by name
or clears `TMPDIR`. Hadolint and actionlint keep their caches in the run's outer `TMPDIR`.

Host-executed consumer probes use `/usr/bin:/bin` and explicit fixture-tool directories.
Their real probe program, fact output and verdict assertions remain in use. This keeps
free-threaded interpreter discovery from scanning unrelated Windows PATH directories
and prevents unrelated tools in the caller's PATH from affecting the fixture. A harmless host `cargo-audit` marker
proves isolation; a mutation introduces that one directory and must fail. The outer
runner retains its inherited PATH, including spaces for the QNN fixtures. These tests
do not establish live SDK, image or GPU execution, and the 300-second mutation budget
is unchanged.

`PREFLIGHT_ONLY=script-tests bash linux/scripts/preflight.sh` runs the Bash suites locally;
Linux x64 CI runs them on pushes and pull requests. Discovery fails when there are no suites,
and a host that permits skips must still run at least one suite successfully.

Wheelhouse failure receipts include GNU find's exact diagnostic quoting. Their child probes
use `C.UTF-8`, matching the recorded text, and run beneath both `C` and `C.UTF-8` parent
locales. This keeps `LC_ALL=C` runs deterministic while preserving the original stdout,
stderr and exit-status receipts. The fixture tests do not build wheels or images.

The scheduler tracks supervising workers before releasing their commands. Its
cancellation marker also covers launches in progress; cleanup joins only recorded
workers and stops their watchdogs and command groups. Nested runners receive a
chance to run their own exit cleanup before forced termination. A lost supervisor
or failed cleanup must reach the job report as an error. Caller-owned background
jobs and returning or ignored signal handlers retain their existing policies.
When a returning INT or QUIT interrupts the command wait, the supervisor waits
again even if the child has just exited, so the report records its actual status.
Supervisor and watchdog diagnostics append to the job log, so a lingering child
cannot retain the caller's stdout or stderr pipe after the job report finishes.
Commands append too, preserving diagnostics written before the command starts.
Cleanup from a signal or EXIT trap checks the process group until it disappears
without calling Bash `wait` again. A second `wait` can reenter the one that the
watchdog interrupted, leaving the supervisor and its command alive after the
timeout marker. `test-run-tests-reaping.sh` caps its own joins below the mutation
baseline timeout and names the case reached when a regression stalls.
An ignored INT is also retained by the supervisor, watchdog and scheduled command
when a signal reaches their process groups; otherwise an interrupted wait can report 130
despite its caller ignoring INT.
A stopped supervisor (Ctrl-Z, a job-control stop, or SIGSTOP) never writes its return code, and the wait loops would spin on it forever. Past `OJ_TIMEOUT` plus a 60 s grace with no command ending, the stall guard kills each unfinished job's supervisor and command group and reports it with rc 124 and `made no progress`. `test-ordered-jobs-stall.sh` stops one supervisor and asserts the run ends; without the guard it fails after 60 s.

The lifecycle fixtures use bounded local processes; deliberately detached sessions
and kernel signal-delivery failures are outside their coverage.


A background job ignores SIGINT, so the runner hands each command its SIGINT back:
`test-renovate-fleet.sh` tests its own Ctrl-C handling and failed only side by side until it did.

A suite proves that jobs ran at once by a rendezvous, never by comparing seconds: with
`meet_peers` (`linux/scripts/tests/meet.sh`) each job marks itself started and waits for its
peers, so a loaded host slows the run but cannot turn the verdict. Wall-time comparisons went red
in three of thirteen side-by-side runs.

| run, `:latest`, 32 cores, 2026-10-21 | in turn | side by side |
| --- | --- | --- |
| `run-tests.sh` (227 suites) | 754 s | ~106 s |
| `PREFLIGHT_SKIP=mutations preflight.sh` | 1125 s | 123 s |
| `lint-shell.sh` (547 files) | 77 s | 14 s |

Other agents' builds shared the host during both columns, so read them as ratios.

## Proving a gate can go red

Three slugs read "proven" in the registry while nothing could turn them red:
`python-lint`, `comment-size` and `masked-decls`. Each was proven only by a suite
that asserted the gate's *text* — that `lint-python.sh` mentions the extractor,
that `verify_comment_size.py` contains `.rstrip()` — so neutering the verdict
(`return rc` → `return 0`) survived the whole suite.

A real negative proof has four parts, and the fixture pattern the other suites
already use supplies all four:

1. **A throwaway tree.** All three gates derive their root from their own path
   (`lint-python.sh` `cd`s to it), so a copy under `<tmp>/linux/scripts` scans
   only what the case plants — never the repo.
2. **An offender the gate MUST reject**, asserted on the **exit code** as well as
   the message. Asserting only the message is how these tests went hollow.
3. **The clean counterpart it must accept** with rc 0, so the offending case is
   not passing for some unrelated reason.
4. **A `mutations.json` entry that neuters the verdict**, proven to make the
   suite fail.

`tests/test-prevention-gates.sh` does this for `comment-size` (a 2-line block
fails naming `file:line  2 lines`; one line passes; one case per language and per
data shape) and for `masked-decls`
(`local x="$(date)"` fails naming the variable; the declare-then-assign split
passes), plus the two-way allowlist contract for both — frozen at its own key the
offender passes, and that same row against the clean subject is STALE. The
subjects are built with `printf`, not written as literal lines: a real
`local x="$(cmd)"` in the suite would be a new offender for the gate it tests.

`tests/test-python-lint-gate.sh` covers the lint tiers. The shared **gate tier**
(`ruff check --select E9,F63,F7,F82,B012,B023`) rejects an undefined name, syntax
error, silenced exception or late-bound closure. The default hub preflight sweep also rejects
`F401`, `F841`, `RUF059`, `FURB167`, `ISC004`, `UP032` and `B009` in Python files and extracted shell heredocs;
the regex rule rejects abbreviated `re.M`, `re.S` and `re.I` flags after the 27
existing uses were spelled out. The string rule requires parentheses around the
eight intentional adjacent literals in collections. Thirty string `.format()` calls
were converted to f-strings before `UP032` became fatal. Three constant-name
`getattr` calls now use direct attributes, and `B009` rejects regressions; dynamic
attribute names are unaffected. Explicit
targets and named roots retain their advisory adoption tier. A fixture adds an F541 finding
outside the focused selectors and proves the default full ruleset fails. The unused-assignment
fixture asserts the focused hub unused-binding verdict, so the default sweep cannot hide a
missing F841 selector. Linux CI also
enforces EXE001, which requires a Python shebang file to have its executable bit set. The
fixture writes `RUFF_VERSION`
from `01-core/tool-pins.env` into its own `tool-pins.env`, so when no ruff is on
PATH it bootstraps the same pinned `uvx ruff@<pin>` the repo does (a ruff already
on PATH is preferred by the gate and the fixture alike).

The same suite pins the gate's **target set**, which the tier cases cannot see: a
tree carrying all three shapes at once — a plain `.py`, a `python3 - <<'PY'` block
opened on line 2 of `probe.sh`, and a `cat`ed `TPL_PY_*` family holding nginx
config — must go red for a gate-tier error in either of the first two and stay
green otherwise. The heredoc finding is asserted down to `linux/scripts/probe.sh:3:`
(opener line 2 plus body line 1), and the temp name `probe__2.py` must not
appear — which is how a ruff diagnostic against a temp file maps back to the
shell file and the line it came from. Switching the extraction off, narrowing the `find` that
feeds it, or dropping the parse check each turn one of those three assertions red;
before this, all three were silent — every suite stayed green while ~775 lines
left the gate. The suite builds its fixture openers as `printf` ARGUMENTS so it is
never itself an extraction target.
Windows Ruff paths and source-map keys normalize separators before the finding is
mapped back to its shell file and source line.
The relabeler forces UTF-8 for its own output: Windows Python can inherit cp1252 and fail while printing a non-ASCII source line, leaving the advisory report incomplete. The suite forces cp1252 and checks that a Unicode Ruff diagnostic survives.

Mutations: `comment-size.verdict-discarded`, `comment-size.limit-not-enforced`,
`comment-size.every-language-is-a-subject`, `comment-size.heredoc-is-data`,
`masked-decls.verdict-discarded`, `masked-decls.substitution-required`,
`python-lint.gate-tier-neutered`, `python-lint.tier-boundary`,
`python-lint.hub-unused-import-gate`, `python-lint.hub-unused-assignment-gate`,
`python-lint.hub-unused-unpacking-gate`, `python-lint.hub-regex-flag-gate`,
`python-lint.hub-string-concatenation-gate`,
`python-lint.hub-string-format-gate`,
`python-lint.embedded-extraction-off`, `python-lint.embedded-file-discovery`,
`python-lint.heredoc-python-decision` (which targets
`extract_embedded_python.py`, which `verify_gate_registry.py` counts among
`python-lint`'s own files because `own_files` includes the helpers a `.sh` gate
shells out to), and `python-lint.utf8-diagnostic-output` (which forces the
Windows source-map helper to print non-ASCII Ruff findings as UTF-8; its fixture
runs under cp1252).

## The allowlist contract

Quality fixes must reduce exceptions. Refactor the underlying code before changing an
allowlist. The function-size, complexity, comment-size and masked-declaration lists are empty;
keep them empty. Never rename variables, reformat a copy or add a suppression to evade a
duplication finding. Adding an entry, increasing a frozen budget, raising a threshold or narrowing
scan coverage requires explicit owner authorization. Existing rationales explain the
current debt; they do not authorize more. Remove an entry when its finding is fixed.
A duplication report may identify shared syntax rather than shared behavior; inspect
`--explain` before extracting a helper, and keep any remaining exception narrowly scoped.
Windows preparation shares cache, archive and dependency-walk mechanisms while
retaining caller verdicts. Environment scopes and child-only sanitizer overrides
have failure and mutation coverage. Fixture constructors own allocation cleanup;
mutation controls must pass before a deliberately broken implementation can count
as proof. Baseline budgets only decrease after an authoritative whole-tree scan. Windows
DLL graph, debugger transport, temporary environments and local git fixtures now
share their existing owners. Regression controls retain independent expected bytes,
arguments and failure verdicts; missing copied companions remain fatal.
The Windows agentic loop tests now share config defaults and real-child transport;
their measured self-pair budget fell from 39 to 20. The remaining overlay cases
exercise different configuration behavior.

The cleanup separates SBOM construction and comparison, Python extraction, package-index
fetching, dependency dispatch, option parsing and smoke probes from their drivers. Shared
owners now handle compiler lookup, cache addresses, FFmpeg feature tables and SDK dependency
queues. Interpreter priority, archive fallbacks, codec argument order, compiler swaps and NDK object checks
have regression coverage in `test-code-quality-refactors.sh`.

The comment-size, function-size, complexity and masked-declaration lists are empty. No function
exceeds the branch or nesting limit. File-size, ShellCheck and duplication lists still record
remaining debt; their files and the gates are the authority for current counts.

Runtime verdict aggregation is separate from row selection, version checks and tree failures.
Consumer symptoms live in a lookup library. The runtime test driver sources boot, consumer
and SDK cases in its original shell and order; all cases still run from the same suite.
Host storage admission and retention live in `01-core/chain-storage.sh`; the orchestrator
retains stage order and the between-stage call. Vulkan provisioning lives in a sibling
`vulkan-install.sh`, copied beside the driver in the SDK image. Their offline regression
suite covers admission ordering, archive layouts, verification failures and source wiring.

The duplication cleanup shares native Python probe transport and result checks while retaining
ONNX's required presence and GenAI's separate parity policy. TVM shares resolved CMake options
and SDK lookup order. ONNX Runtime shares dependency setup and GPU cache selection; package
and smoke builds share artifact-context resolution. Compiler signatures share one bounded scan,
and Python bundle/package drivers share a mode-aware argument parser. Host tools use one
unknown-option diagnostic. Their regression suites and mutations pin the distinct policies.

Distinct nameref names avoid ShellCheck confusing separate functions' local output arrays.
Literal associative-array keys are quoted, and indirect exports include both name and value.
These changes remove findings without adding suppressions or weakening scan coverage.
LiteRT wheel helpers live in a passive sibling library, and longer embedded Python checks
live in standalone probes. GStreamer flag and cargo suites preserve target metadata,
host/target compiler separation and conservative plugin exclusions. IREE's stage helpers
live beside the wheelhouse driver on the existing directory mount.
Existing build-image inputs still require a rebuild to validate shipped behavior.


Every gate that freezes a baseline uses one of two rules, both owned by
`linux/scripts/quality_allow.py` so a new gate cannot invent a third:

- **Counted metrics** (`key | count | reason`, e.g. `function-size.allow`) use
  the **four-way** rule: a new offender fails, growth past the frozen count
  fails, an *unrecorded shrink* fails (the improvement must land in the diff),
  and a stale freeze fails. The number therefore always equals reality.
- **Set metrics** (one tab-separated key per line, e.g. `comment-size.allow`)
  use the **two-way** rule: a key not frozen is NEW, a frozen key no longer
  found is STALE.

Keys are chosen to survive unrelated edits — file + name, or file + first
comment line — never a line number. A gate that copies these rules instead of
importing them is the duplication the `code-dupes` gate exists to refuse.

**One reader, keyed from the left.** `quality_allow.iter_rows(path, keys, fmt)`
parses every counted allow file and yields `(key, count, reason, line number)` per
row, in file order and repeats included; `load_rows` is its dict view and
`load_counts` that view minus the reasons. `keys` names how many columns precede
the count, so everything after it is the reason and a reason may hold `|` and `#`
— until 2026-09-04 the count was taken as the second field *from the right* and an
inline `#` was stripped before the split, so one `|` in a hand-written reason
raised `ValueError: invalid literal for int()` before any gate could report
anything, and a `#` silently truncated the reason. A row that fits neither shape
is `ERROR: <allow file>:<line>: expected '<fmt>'` and exit 2 — a verdict naming
the offending row, never a traceback.

**Every counted gate declares its arity (2026-09-05).** `code-complexity.allow`
passes `keys=3`, `function-size.allow` `keys=2`, `file-size.allow` `keys=1`,
`shellcheck-warnings.allow` and `code-dupes.allow` `keys=2`. `keys=None` survives
only as the reader's default and no gate uses it, which closes the last live hole
in this contract: with the count taken from the right, a reason of the shape
`… | 90 | …` does not raise, it silently keys the row on five columns and the
freeze then reads STALE. A named error was never the worst case; a wrong key was.

Declaring the arity also deleted `verify_code_complexity.check_rows`'s
`len(key) != 3` branch (a short row now fails in the reader, naming its line) and
the `code-complexity.allow-row-arity` mutation that pinned it, which had become
unkillable.

**`code-dupes` keys on an UNORDERED pair, and that is why the reader yields rows
rather than a table.** `a | b` and `b | a` are one entry, so
`verify_code_dupes.load_allow` folds the reader's two key columns into a
`frozenset` itself and keeps the line numbers to say `duplicate row for A <-> B
(first at line N)`. Two *identical* rows have to reach it as two, which a dict
view would already have folded — hence `iter_rows`. `verify_doc_dupes.load_allow`
reads through `iter_rows` the same way.

## The scan-root contract

The ratchet gates used to resolve their scan root from `__file__`. In a
consumer's `third_party/ANTfrastructure` checkout that is the HUB, so each gate
reported green over a tree nobody asked about while roughly 15,700 lines of
consumer shell went ungraded. `--root` fixes that;
[`linux/scripts/gate_scope.py`](../linux/scripts/gate_scope.py) is the one owner
of what a root means, after the first attempt left seven copies of it.

Four rules, each of which a copy got wrong somewhere:

1. **A `--root` must be a git checkout AND its toplevel.** `git rev-parse`
   succeeds in any subdirectory, so `--root <repo>/third_party` passed and graded
   a fragment with every relative path anchored one level down — which shifts
   every allowlist key without saying so. Refused now, naming the real toplevel.
   Invalid roots exit with status 2 and a named error before any gate work starts.
2. **An empty scan is a decision, never a default.** `refuse` where every repo
   must have such files, so an empty list means the scope construction broke;
   `allow` where a repo may legitimately have none. The caller says which.
3. **`git ls-files`, never a walk.** A submodule is a gitlink, so the scope cannot
   descend into another repo, and untracked build output stays out.
4. **A tracked path that is not on disk is reported, not skipped.** The old walk
   could only yield files that exist; the index can name files a sparse checkout
   never materialised, and `except OSError: continue` turned that into a quiet
   partial grading. A gate that reads only blobs has no such gap: `large-files`
   sizes and sniffs `git cat-file` output, so a file missing from disk is graded
   as the index holds it.

A gate's `--root` must default to `None`, never to its own `ROOT`. `resolve_root`
maps `None` to the gate's own tree without asking git, while a named root must
pass the toplevel check, so `default=ROOT` makes every bare run demand a git
checkout and fails in the git-less mirror `docs/scripts/verify_mutations.py` grades.

The freeze file follows the root. Keeping it beside the script would put every
repo's ratchet inside the hub, where no consumer sees it in its own diff.

**The three docs gates joined the contract on 2026-09-15.** `doc-links`,
`doc-dupes` and `code-dupes` resolved their root from `__file__` until then, so
they graded the hub and nothing else. Each now takes `--root`, keeps its
current behaviour exactly when the root *is* the hub — the curated page set,
the hub's own budgets, the `docs/index.rst` coverage requirement — and under any
other root `doc-links` and `doc-dupes` read their scope from
`gate_scope.tracked`, `code-dupes` still walks the root, and each reads its
budget from `<root>/<gate>.allow`. Two consequences worth stating: a consumer is **not**
required to keep a Sphinx index (that check is hub-only, because inventing the
obligation would fail every consumer on a question nobody asked), and
`doc-links` is the one of the three wired into the `--ratchets` step, because it
is the only one with no budget to seed.

### Shared lint release bootstrap

`01-core/lint-tool-release.sh` owns host asset selection, checksum refusal, versioned
cache paths and verified installation for ShellCheck, actionlint and hadolint.
The cache is `${XDG_CACHE_HOME:-~/.cache}/kataglyphis/lint-tools`, never TMPDIR, where a fetch would count as a
test suite's leftover (`<TOOL>_CACHE_DIR` overrides it).
ShellCheck accepts a PATH binary only at its pin. The other two keep their existing
PATH preference. Archive members and release tag prefixes remain tool-specific.
`test-lint-tool-release.sh` exercises the platform table, cache reuse, PATH policies,
missing checksum refusal and failed downloads with stubs. It does not download or
validate upstream artifacts. The workflow and lint-tool suites still exercise the
real entry scripts and image installation contract.

FFmpeg's compile and link probes share command setup and temporary-tree cleanup in
`ffmpeg-probe-framework.sh`. The compile probe still compiles to an object and
optionally captures a separate debug invocation; the link probe retains library
ordering and its lld switch. `test-ffmpeg-probes.sh` checks these contracts with a
stub compiler and tiny native C programs. The same assertions pass against the
previous implementation. This does not establish cross-toolchain or codec support.

Windows app and test executable resolution share `Resolve-BuildExecutable` in
`WindowsScripts.Shared`; their search orders and return-path forms stay distinct.
The fixture suite and its runtime boundary are described in
[Shared executable lookup](windows-script-reference.md#shared-executable-lookup).

Shell app, CMake and CTest value parsing shares a cursor loop in
`cli-value-options.sh`; [the library contract](shared-script-libraries.md#shared-cli-value-parsing)
keeps caller policies explicit. Windows image assembly and consumer sync share
ORT lock parsing in `WindowsUvLock.Common`. The pin-parity suite shares command
and default discovery while retaining its different rules for environment arrays
and direct environment literals. Compiler smoke execution shares setup and cleanup;
its [stubbed coverage](cross-build-verification.md) preserves compile/link boundaries.

Pin-parity scanners share known-site collection, unknown-site/stale-exception
checks and default comparison. Environment arrays and direct environment literals
retain separate discovery rules. Single-leading-`v` removal and `TrimStart('v')`
remain distinct. Five focused validation cases supplement the thirteen repository
checks; manual mutations suppress unknown/stale checks and remove case sensitivity,
and each must fail. These tests validate static pin analysis, not a Windows build.

ELF stripping has one [shared leaf](shared-script-libraries.md#elf-stripping-in-media-and-toolchain-builds)
for media, minimal toolchain setup and GCC. Selection policies remain at their callers.

Windows source patchers share file reads and write/no-change verdicts. Their
[file-content assertion](windows-sources-and-smoke.md#source-patch-policy) checks the written
source; OpenCV's ARM postconditions retain separate predicates and diagnostics.
Source-patch fixtures pass before and after extraction. Mutations disabling writes,
required-file checks, remaining-pattern checks and content-verdict rejection must
fail; these fixtures do not prove an OpenCV build or upstream patch applicability.

`Get-TestScriptAst` and `ConvertTo-TestScriptAst` in the PowerShell test harness
own file and snippet parsing with shared parse-error validation.
`ConvertTo-TestScriptParseResult` also returns the lexer tokens from that same
validated snippet parse for comment-aware structural scans. Missing files and parse
errors fail with caller labels; the harness never runs the source. Function
extraction, native-argument positive controls and source-verification fixtures use
these readers. Suites use `Get-TestAstAncestor` for nearest-first guard checks
instead of repeating parent walks. The AST fixture suite mutation-tests malformed-
input rejection and covers non-execution.

Renovate drivers share argument policies and Git discovery in
[`renovate-cli.sh` and `renovate-git.sh`](dependency-updates.md#shared-driver-helpers).
Their pair exemption is removed. GStreamer also drops its private cross-mode
fallback and requires the media bootstrap's validated guard. Regression fixtures
and targeted mutations cover dry-run policies, discovery and missing guards.

CMake and CTest share project Git/Vulkan initialization and Vulkan CLI help. Their
pair exemption is removed. See the [project environment contract](shared-script-libraries.md#shared-cmake-and-ctest-project-environment)
for hook precedence, optional Git configuration and fixture coverage.

Windows structural suites also share command queries and static parameter binding
in the [AST harness](windows-script-reference.md#structural-test-ast-helpers). Moving their
parsing to that harness rejects malformed source before declaration checks.
SIMD and MLAS facts now use the existing per-target record; global and dispatched
kernel settings remain distinct. Tests keep independent flag literals and verify
record isolation. No detector normalization or threshold changes accompany these
budget reductions.


Windows archive, ORT index, Flutter and sccache probe refactors retain caller
policies while sharing their repeated lifecycle. Python CI test drivers share
transport and fake-tool fixtures. Their [contracts and coverage limits](windows-sources-and-smoke.md#shared-windows-behavior)
separate stubbed regressions from image-build and runtime validation. Existing
exceptions shrink to the measured remainder; no threshold or scope changes apply.

The wider Windows sweep shares native probes, smoke operations, source-module
lookup, TVM packaging, bundle environment models, host maintenance, diagnostics
and consumer helpers. Scoped function fakes, call state, fixture trees and AST
ancestry also use the harness. Existing suites retain their independent inputs
and expected results. Cold nested imports check visibility, and deliberate faults
check failed exits, empty artifacts, cleanup, counters and guards. The
[Windows helper contract](windows-sources-and-smoke.md#shared-windows-behavior) lists companion
requirements and the limits of stubbed coverage. Resolved rows are removed and
remaining budgets follow measured reductions; no exceptions are added.

The next Windows pass shares Meson and ARM source plans, patch lifecycle, compiler
wrapper variables, packaging cleanup, host guards and diagnostic evidence. Test
fixtures share batch tools, child imports, literal checks and mutation lifetime.
Cold and warm visibility cases also check required companion failures. The
[shared behavior reference](windows-sources-and-smoke.md#shared-windows-behavior) records
caller differences and coverage limits; independent test expectations remain local.
ROCm suites also share source reading and script workspace lifetime. Build logging
and Rust packaging use the existing rooted-path resolver. Compiler identity
fixtures use a real batch command to pin first-line output, stderr, argv and status.

Windows acquisition, disk readings, artifact copy and test environment scopes
also share existing module companions. Source tree copies and patch sweeps retain
their caller filters and fatal verdicts. Download and location fixtures reuse the
harness while keeping independent expected values and fault controls; see the
[Windows behavior contract](windows-sources-and-smoke.md#shared-windows-behavior) for coverage
limits. Measured debt reductions never authorize a higher budget or narrower scan.

### Workflow fixture builders

The workflow-lint suite shares repository initialization, job headers and
matrix/include and upload/step YAML builders. The generated baseline bodies
retain their exact bytes, while malformed-flow and unsupported-shape cases
remain independent inputs. The suite still runs the pinned real actionlint
and keeps bootstrap refusal cases; these helpers do not replace the parser
or relax a workflow convention.

### Shared Windows lint diagnostics

`Invoke-Lint.ps1` reads `PSSCRIPTANALYZER_VERSION` from
`linux/scripts/01-core/versions.env` and imports that exact installed version.
Both Windows CI installers use the same pin. A missing, duplicate or invalid
pin, or an unavailable pinned module, is an infrastructure failure rather than
a clean lint result. The fixture supplies a newer installed version to catch a
regression to "use latest" behavior.

The Windows x64 lane, reusable PowerShell quality workflow and Pester-suite
action call `Install-PinnedPowerShellModule` from
`windows/scripts/modules/WindowsCi.ModuleBootstrap.psm1`. It first accepts an
already installed matching version, then makes at most five Gallery attempts
with terminating errors and bounded delays. It verifies the module again after
each apparent install; an exhausted lookup or missing matching version fails
the job. PSScriptAnalyzer and the consumer Pester suite require exact versions;
the hub's own test runner retains its Pester 6.2 minimum. The fixture replaces
the Gallery calls, so it proves retry and failure policy without network access.

The command-element rules share AST traversal and diagnostic rendering. Glued
PowerShell arguments retain the approved-verb filter; bareword native attributes
keep their independent policy. Switch-shadow checks retain lexical scope. Local
fixtures assert exact labels, positions, ordering and messages, and reject a
mutated visitor that drops rule invocation. These fixtures parse snippets rather
than executing them.

### Fixture search portability

`test-fixture-tool-portability.sh` runs the six affected fixture suites with a
restricted PATH that excludes ripgrep. Their complete assertion totals remain
mandatory. Searches use portable grep, and negative checks require its exact
no-match status rather than accepting every failure. Missing helper definitions,
missing commands and malformed search inputs must make the fixtures fail.


## Test harness and lint invariants

Rules for the test harnesses, the lint lanes and the mutation tooling. Each item is one rule.

- A declared shared shell mirror may count a real command from the validated image-consumer plan as a caller. Retain the executable call and the separate shared-config drift gate.
- The duplication scanner shares the code-size shell lexer so quoted braces and here-doc bodies do not merge function units.
- Mutation --root controls Git change/push selection as well as execution. An empty selection is no coverage receipt.
- Runner fixtures clear inherited RUN_TESTS_JOBS before applying explicit case values. Default scheduling controls must exercise the default.
- Regex cardinality assertions use the shared harness counter and retain caller-selected patterns and text.
- Wrap provisioning deletes the git wraps it extracts. A dependency reached only through a wrap's `[provide]` needs a pinned wrap-file, and its plugin belongs in the contract.
- Synthetic ELF and gst-inspect test fixtures share their writers. Retain caller-specific `DT_STRSZ`, symbol-table and `Name` options.
- Compiler argv fixtures normalize generated probe basenames under arbitrary temporary roots. Retain the independent path-with-spaces control.
- `ctest-run.sh --fail-on-skipped` fails on every matching JUnit skip but never on ctest's Disabled tests. A missing or stale report fails rather than passes.
- Its bootstrap helpers must fit the consumer's 15-path complexity limit. The copied-template fixture measures that limit and proves a complex mutant fails.
- The same fixture runs the consumer trailing-conditional gate and must reject a planted final test.
- Renovate planner companions belong in the strict ty and ANN001/ANN201 scopes. The isolated type fixture must detect their removal.
- Consumer-hook fixtures retain Git's canonical root spelling and a checked discovery ceiling above their empty-directory cases. Prove isolation with an owned parent repository.
- Shared Python runtime protocols mark unused positional-only arguments with an underscore. Copy the canonical module and retain strict consumer dead-code grading.
- Mutation namespace repairs preserve every target, edit and test and record a one-to-one ID map. Keep the registry's existing coverage.
- Use `docs/scripts/generate_require_mutations.py` for recurring require-removal recipe preparation. It does not replace canonical merge, parse checks or actual mutation runs.
- Use `docs/scripts/merge_mutation_recipes.py` to preview or merge recurring mutation recipe updates. Stale anchors and unintended replacements fail before writing. Keep serialized registries ASCII-safe and decoded values exact, including deliberately corrupt negative-test strings.
- Core disk probes share validation without merging zero-disabled and nonnegative-free-space policies.
- Invalid temporary-allocation fixtures share the harness emitter and retain failed, empty and missing-path outcomes.
- Test workers use the harness optional-function emitter. Keep required definitions mandatory.
- Stream receipt suites carry `stream-receipt-fixture.sh`. Keep their expected results independent of production code.
- Wheelhouse stderr fixtures pin child locale to C.UTF-8. Retain both parent-locale controls and original receipt bytes.
- Named mutation-check suites carry their case-executor companion. Failed controls and invalid recipes remain failed results.
- FT transport fixtures supply and assert both dependency pins before interpreting factory results. Keep raw probe status and each interpreter branch observable.
- Standalone native C++ probe libraries import their own logging bootstrap. FT dependency RUNs retain guarded cache setup, the narrow drain mount and a closing drain. SDK dispatch fixtures quote redirects and assert complete argv, including paths with spaces.
- Python CI driver tests use `t_python_ci_fixture` for isolated script trees and workspace detection. Keep tool stubs in each suite.
- Git fixtures share checked local repository setup. Native tool failures must fail the fixture without changing global identity. Renovate bootstrap tests use the shared Git fixture and supply only their driver and wrapper layout.
- Python CI suites carry their shared driver fixture. Preserve child status, call logs and parent environment isolation.
- Consumer inventory includes shared shell libraries and requirements. Ambiguous consumer basenames remain mentions, not proof of a hub call or absence.
- Cache-unavailability fixtures stub the selected tool probe without removing directories that contain shell utilities. Keep the grouped-tool regression and raw fallback verdict.
- The strict-type fixture carries every explicitly selected native helper and proves both incorrect returns and missing annotations. Production scope counts remain enforced.
- The hub's full Ruff scan, all-file annotations and compatible Linux/Windows type checks fail on findings. Keep the tracked-file coverage and pinned tools intact. Run dependency-specific checks in the workflow or build that provides their imports. See [Python type analysis](cpp-and-python-tooling.md#python-type-analysis) for the current scopes and test requirements. Ty checks inferred types but does not require annotations.
- `python-static.sh` adds the quality site-packages and the pinned docs theme to ty as extra search paths. Do not replace ty's own environment discovery with `--python`, which unresolves imports it found before.
- Dependency-specific checks run in their owning workflow or image build. The one docs library the static lane pins is Sphinx, so ty resolves a caller's `conf.py` ([static lane](cpp-and-python-tooling.md)). Keep checker tools out of shipped images. The version probe catches only expected import, metadata, lock-parse and OpenCV failures. Malformed present locks and unexpected runtime exceptions must fail.
- Ruff B012 and B023 are fatal for tracked Python and extracted shell heredocs. The default hub preflight sweep makes the full Ruff default ruleset fatal, including F401, F841, RUF059, FURB167, ISC004, UP032 and B009. Python shebangs require executable file modes, so keep Ruff EXE001 in that sweep. Targeted and named-root lint calls keep their consumer adoption tier advisory. Preserve the selector, full-sweep and extraction mutation proofs.
- Consumer Python lint maps tracked shell heredocs back to source lines across Windows path separators and forces UTF-8 when it prints remapped findings. Extraction failure is fatal, and a valid no-block scan is green.
- Stable Python CI test legs require fresh JUnit and measured, covered package lines. A configured coverage floor must reach every leg.
- Bash script discovery fails when no suite runs. The hub runner requires a pass per Pester file, and the shared Pester action requires one across its selected path. Preserve legitimate partial skips.
- Detected consumer lint calls keep ratchets enabled and failures fatal. The weekly inventory reports missing calls as advisory. Duplication reporting is available in every reusable lint run, while `--code-dupes` / `code-dupes: true` is a separate fatal gate for consumers that have removed the measured debt. Do not freeze that debt with new allowances. The report-only size, complexity and duplication lane writes ignored artifacts and keeps broken inputs fatal.
- A Linux job refused for disk re-runs through `retry-disk-refusal` only. It keys on the exact annotation and the one-job endpoint, so a genuine failure never re-runs.
- Consumer mutation jobs supply a tracked, nonempty recipe manifest. An empty shard or missing setup file cannot pass as proof. Python refactor previews target the caller root and upload a patch without publishing it.
- - Negative search assertions require the no-match status `1`. Missing-tool `127` and search-error `2` must fail the fixture.
- Host test jobs use an on-disk TMPDIR outside every Git checkout, so non-Git fixtures cannot inherit an ancestor repository index.
- Fixtures unrelated to ref resolution use a synthetic immutable app identity. Moving-ref resolution belongs to `test-app-ref.sh`, not a graph dry-run.
- Chain lifecycle fixtures disable inherited BuildKit and image-store pruning. Sentinel engines prove that isolation.
- Graph/runtime fixtures also use disposable context directories and immutable parent pins.
- Host-executed consumer-probe fixtures use native utility paths and explicit fixture tools. Keep the outer runner PATH intact.
- Opt-in fixed mutation workspace roots are fresh, absolute and outside the source tree. Use container-private paths. Keep exclusive allocation, per-worker isolation, identity-checked cleanup and fatal cleanup errors. Never reuse a writable host checkout as a mutation workspace.
- Runtime dry runs start no heartbeat. A live heartbeat kills its current timer child with SIGKILL and waits for it. TERM can be lost while the timer starts, and a separate PID assignment leaves a signal window that leaks output pipes.
- Shared Chrome cleanup is asynchronous: callers await child exit and profile cleanup. An immediate process-exit hook only kills. Cleanup failures remain fatal, and every browser finishes cleanup before one peer's failure is reported ([docs-sites.md](docs-sites.md#the-sidebar-toggle-check)). The launcher owns cleanup until it returns: endpoint/page discovery, WebSocket connection and initial DevTools failures must release the group, profile and hooks.
- Register ownership before suite work starts. Cancellation covers pending launches and joins owned supervisors and watchdogs. Supervisors and watchdogs write to job logs, never to a caller's captured pipe. Commands append so earlier diagnostics survive. Cleanup in a signal or EXIT trap checks group disappearance without reentering Bash's `wait`. A trapped wait can hang after a watchdog timeout. Supervisors retry an interrupted command wait before recording its status, including when the child has just exited.
- Rootless nerdctl QA for a pinned public base uses a per-run empty `DOCKER_CONFIG` and the native Linux CLI. Retain the user's authentication/context files and distinguish a failed preparatory pull from a started build ([failure](windows-failures.md#error-getting-credentials---err-exit-status-1)).
- Unix mutation test commands get private `XDG_CACHE_HOME` directories, removed only after child reaping. Preserve caller `HOME`, raw statuses and the Windows environment policy. Mutation test children get closed stdin so caller input cannot stall a proof.
- Git Bash fixtures need real symlinks. Denied creation remains a missing prerequisite.
