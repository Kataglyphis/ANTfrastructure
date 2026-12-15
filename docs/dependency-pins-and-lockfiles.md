<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Dependency pins and lockfiles

Part of [Dependency updates](dependency-updates.md): the pins, the lockfiles and the version bumps.

## Lockfiles are part of the job

A manifest edited without its lockfile refreshed is half a job, and the half
that lands in a commit is the wrong one. So the lock tool is part of the
**pre-flight**: the run works out which lockfiles its edits would invalidate,
and refuses before writing a single byte if the tool that owns one is missing.

Which lock a manifest has is a question for the **tree**, never for a table.
`pep621 -> uv.lock` was hardcoded here, so a `pyproject.toml` sitting beside a
`poetry.lock` produced no lock job at all: the manifest was rewritten, the lock
left stale, and the run printed `none of the edited manifests has a lockfile` at
rc 0. So each manager below lists the locks it *can* own, and the one that
exists beside the manifest is the one that does.

| Manager | Lockfile, whichever is there | Refreshed with |
|---|---|---|
| `pep621` | `uv.lock` / `poetry.lock` / `pdm.lock` | `uv lock` / `poetry lock` / `pdm lock` |
| `cargo` | `Cargo.lock` | `cargo update -p <dep>@<declared range>` |
| `pub` | `pubspec.lock` | `dart pub get`, or `flutter pub get` when the pubspec declares `flutter` |
| `npm` | `package-lock.json` / `yarn.lock` / `pnpm-lock.yaml` | `npm install --package-lock-only --ignore-scripts` / `yarn install --mode update-lockfile` / `pnpm install --lockfile-only` |

`pip_requirements`, `pre-commit` and `github-actions` have no lockfile, and are
applied with no tool on `PATH` at all.

These commands refresh a lock for the edit that made it stale and move nothing
else. Moving every other entry to its newest in-range release is a separate job,
[lock file maintenance](#lock-file-maintenance), with its own commands.

### A workspace member's lock is at the root

The same bug class, on the other axis: there the *name* was resolved from a
table, here the *directory* was. `lock_target` looked only in
`dirname(<manifest>)`, and a workspace **member** has no lockfile of its own —
cargo, npm, pub and uv all keep one at the workspace root. Measured on a cargo workspace: `crates/foo/Cargo.toml` rewritten `=1.0.100 -> =1.0.200`, the
root `Cargo.lock` byte-identical, rc **0** — and with no `cargo` on `PATH` at
all, which is the worse half. A manifest with no lock job is a manifest with no
tool to be *missing*, so the pre-flight's "a missing tool is a refusal" never
ran.

So the search goes **up** — but only to an ancestor that *declares* a workspace
of this manager's kind (`[workspace]`, `"workspaces":`, a top-level `workspace:`,
`[tool.uv.workspace]`), and to nothing else. "Walk up until some ancestor has a
lockfile" is the bug in the other direction: `app/pubspec.yaml` beside an
unrelated root `pubspec.lock` would get a lock job pointed at a file it has
nothing to do with, and `dart pub get` run in `app/` would create
`app/pubspec.lock` — collateral, from the guard next door. The declaration is
what makes an ancestor's lock this manifest's lock. Beside the manifest is still
searched **first**, so a member carrying its own lock owns it.

The tool then runs in the directory that owns the **lockfile**, not the
manifest's: `npm install --package-lock-only` in a member directory writes a
member-level lock instead of refreshing the root one, which is a second stale
lock rather than none. (K21), (K22) and (K23) hold the three directions.

**Several** lockfiles beside one manifest is a refusal, not a precedence rule —
which tool owns the project is not knowable from the tree, and picking one is
how a lock goes stale behind a green run:

```
REFUSING to apply: a manifest this run would edit sits beside SEVERAL
lockfiles, and which tool owns it is not knowable from the tree. Picking
one is how a lock goes stale behind a green run, so nothing is written:
  pyproject.toml sits beside uv.lock, poetry.lock
```

There is deliberately **no switch to tolerate a stale lock**. A missing tool is
a hard refusal with nothing written:

```
REFUSING to apply: a manifest this run would edit has a lockfile, and the
tool that owns it is missing. An edited manifest beside a stale lock is
worse than an unedited one, so nothing is written:
  Cargo.lock needs 'cargo', which is not on this PATH
```

### When the manifest already carries the new value

A report whose `currentValue` and `newValue` are the **same string** is a
**lockfile-only** update: the declared range already covers the release Renovate
found, and the lockfile is the thing that is behind. The plan writes the line to
itself, byte for byte, for one reason — an edit is what registers the lockfile
job, and the lock tool is the actual update.

The read-back audit therefore sanctions a declaration that was never expected to
move. Previously it counted the no-op as "the declaration the report named
was left alone" and failed the whole run, which made `--apply` unusable in any
cargo manifest with an in-range release available — measured on OxidANT, 20 of
its 21 cargo rows were exactly this shape. `(G2)` in
[`test-renovate-local.sh`](../linux/scripts/tests/test-renovate-local.sh) pins
both halves: the manifest line stays byte-identical, and `cargo update -p <dep>`
still runs.

The lock command carries the declared range as a package-id spec —
`cargo update -p wgpu@30` — because a bare name is ambiguous the moment the
lockfile holds two versions of the crate: `cargo update -p wgpu` stops with
`specification 'wgpu' is ambiguous` once wgpu 29 and wgpu 30 are both in the
lock (measured on OxidANT). `cargo_spec` strips the requirement operators,
because a package-id spec takes a partial version and rejects `=2.12.0` with
"unexpected version requirement", and falls back to the bare name for a value
that is not a dotted number.

The versioned spec can also go **stale inside one run**, because each job
re-resolves the whole workspace: an earlier job carried
`flutter_rust_bridge =2.12.0 -> =2.13.0` before that crate's own job ran, whose
`@2.12.0` then matched nothing. So a failed versioned spec is retried as the
bare name, which is unambiguous by then — the retry exists for that measured
case, not as a general fallback.

## Lock file maintenance

**Owner rule ("bleeding edge"): every lockfile moves to the newest
release its manifest allows**, not only the entries an edit touches. The shared
preset ([`default.json`](../default.json)) turns Renovate's
`lockFileMaintenance` on. Before that, this drift showed up in no report. WebDavClient's `uv.lock` had been 41 packages behind, DocumANTation's 19
and OmniAccelerANT's `pubspec.lock` 17, while every manager called those repos up
to date. Each of those releases fell inside the manifest's range, so no manifest
line was behind.

A lock that takes a package by path from a submodule needs that submodule in Renovate's clone. The hub's `docs/uv.lock` reads the Sphinx theme from `third_party/DocumANTation`, so `.github/renovate.json` sets `cloneSubmodules`; without it the lock maintenance PR fails its artifact update. `test-renovate-submodule-locks.sh` holds the pair together.

### Generated uv compatibility exports

Some consumers still read a requirements-format file by path. The authoritative
dependencies and hashes live in a uv project and `uv.lock`; the old file is an
export, not an independently maintained pin. A repository can declare pairs in
`.github/renovate-uv-exports.json`:

```json
{"exports":[{"project":"quality/cmake-format","output":"linux/scripts/cmake-format.requirements.txt"}]}
```

When a selected uv lock is refreshed, `renovate-local.sh --apply` includes each
matching export in the same transaction. It refuses a dirty or untracked output,
a changed configuration, an independent planned edit of the export, invalid paths,
symlinks and outputs that overlap any configured project input. It snapshots the
output before writing, then exports the refreshed lock with hashes. The export
contains project dependencies without development or other default groups;
group-selection and working-directory environment overrides are cleared. An export
failure restores every touched manifest, lock, output and gitlink. `--dry-run`
lists the output without invoking uv or writing it. The configuration and outputs
must already be tracked, and the corresponding `pyproject.toml` and `uv.lock` must
exist inside the checkout. A project's lock must be beside its manifest.
The uv lock update and its report-only dry run also clear `UV_WORKING_DIR`, so an
inherited override cannot redirect them to another project.

Do not update a generated file through a second Renovate manager: exclude that
specific output from `pip_requirements` while keeping its uv project enabled.
CI must compare each committed export with a fresh locked export, including after
an upstream bot's changes, since this local transaction does not run on that bot.
The fixture `linux/scripts/tests/test-renovate-uv-exports.sh` proves dirty refusal,
lock maintenance, multiple projects and rollback; it stubs uv and does not prove
network resolution or a hosted Renovate bot's behavior.

### A consumer's uv lock in the image

A consumer whose lock holds a git source that builds against PyTorch (OrchestrANT's riscv64
torchvision) cannot re-lock in an isolated build environment: that one wants `torch` from PyPI,
which has no wheel for the pinned Python. Any new dependency makes `uv lock` resolve again and hits
it, although the committed lock passes `uv lock --check`. Run the lock in the family Linux image,
from the consumer's root:

```bash
bash third_party/ANTfrastructure/linux/scripts/02-toolchain/python/uv-lock-in-image.sh \
  --no-build-isolation-package torchvision
```

It runs `uv lock` with the image's `/opt/venv` as the project environment, so the named packages
build against the image's own torch. That venv already holds the two build tools they import.
setuptools comes with torch. `wheel` is the copy setuptools vendors, so `import setuptools, wheel`
succeeds, and the script runs as any user. A venv without them gets `setuptools<82` and `wheel`
first, which needs write access, such as a throwaway container's root. The runtime-image smoke fails
an image that loses either (`assert_build_backends` in `smoke-torch-venv.sh`). Arguments after `--`
reach `uv lock`.
Proven on a Pi 5: OrchestrANT with `tomli-w` added locked in 849 s, and the lock moved by
that package alone. Keep a volume as `UV_CACHE_DIR`: the PyTorch checkout fills about 11 GB.
`test-uv-lock-in-image.sh` covers the refusals and the order.

### Renovate builds it locally, and never says so

Measured on 44.140.0 against DocumANTation before its lock maintenance, with
`lockFileMaintenance` enabled:

- **Renovate does create the update.** The lookup phase's `flattenUpdates` adds
  one lockFileMaintenance update per package file whose manager supports it,
  whatever the schedule. The debug log said `2 flattened updates found`, one per
  `pyproject.toml`.
- **It never reaches the report.** `--platform=local` forces `dryRun=lookup`,
  which skips the branch phase, where the lock tool would run and the schedule
  would be read. It also skips the finalize step that fills the report's
  `branches`. The report carries `packageFiles[].deps[].updates` and nothing
  else: `branches` was empty, there were no dependency updates, and
  `lockFileMaintenance` appeared nowhere in it.

So the preset alone changes nothing a local run shows. `renovate-local.sh`
carries the rest itself.

### What `renovate-local.sh` does with it

- **It reads the setting from the resolved config**, the same `--print-config`
  record the planner reads, layered as Renovate layers it. The top-level
  `lockFileMaintenance.enabled` comes first, then the manager's own block, then
  the last matching `packageRules` entry that sets `enabled`
  (`renovate_planner.py lockmaint`). A repo opts out with
  `"lockFileMaintenance": {"enabled": false}`.
- **It finds each lock the way an edit's lock job does.** For every cargo, npm,
  pep621 or pub package file, `lock_target` looks beside the manifest, then at a
  declared workspace root. Each lock is listed once, because workspace members
  share one root lock.
- **The report** gets a `LOCK FILE MAINTENANCE` section that names each lock,
  the command `--apply` will run, and how far behind the lock is, counted by the
  tool's own dry run ([below](#how-far-behind-a-maintained-lock-is)).
- **`--apply --dry-run`** lists `<lock> via <command> (lock file maintenance)`
  with the other locks it would refresh.
- **`--apply`** adds one maintenance job per lock after the edits' lock jobs. A
  lock that an edit also touches is refreshed for the edit first and upgraded
  last. The jobs go through the same steps as any lock job:
  - a missing tool refuses before anything is written;
  - the lock is copied aside first, and a failing tool puts everything back;
  - the lock must still parse when read back;
  - the collateral guard watches the rest of the tree.

The commands are Renovate's own lockFileMaintenance commands, taken from its
manager artifacts:

| Tool | Command |
|---|---|
| uv | `uv lock --upgrade` |
| poetry | `poetry update --lock` |
| pdm | `pdm update --no-sync --update-eager` |
| cargo | `cargo update`, the whole workspace (an edit runs `-p <dep>`) |
| dart / flutter | `dart pub upgrade` / `flutter pub upgrade` |
| npm | `npm update --package-lock-only --ignore-scripts` |
| pnpm | `pnpm update --lockfile-only` |
| yarn | none here: listed as `NOT CARRIED`, and the run exits 2 |

Three limits:

- **npm differs from Renovate.** Renovate deletes `package-lock.json` and
  regenerates it. `npm update --package-lock-only` moves every entry within its
  range and deletes nothing.
- **A maintained lock never crosses a manifest constraint.** `pub upgrade`
  without `--major-versions`, and `uv lock --upgrade`, stay inside the declared
  ranges. A new major still comes from a manifest edit that Renovate reports.
- **The schedule does nothing locally.** Nothing reads it under `dryRun=lookup`.
  The preset sets `every 3 days`, so the App opens its PRs on those days. To go back to any
  time, remove the `schedule` line from `default.json`.

### How far behind a maintained lock is

Only the lock tool knows, so the report asks it. In report mode, and only there,
each row ends with the count from the tool's own dry run, run in the lock's
directory:

```text
  uv.lock                            uv lock --upgrade  (41 entries would move)
  Cargo.lock                         cargo update  (8 entries would move)
  web/package-lock.json              npm update --package-lock-only --ignore-scripts  (behind: unknown -- npm has no dry run that diffs the lock)
```

Each command and its output were measured against a lock held back on purpose:

| Tool | Dry run | What is counted |
|---|---|---|
| cargo 1.96.0 | `cargo update --dry-run` | `Updating`/`Adding`/`Removing`/`Downgrading <crate> v…` lines, only after `not updating lockfile due to dry run` |
| uv 0.9.18 | `uv lock --upgrade --dry-run` | `Update`/`Add`/`Remove <pkg> v…` lines, only after `Resolved N packages` |
| dart / flutter (Dart 3.13.3) | `dart pub upgrade --dry-run` / `flutter pub upgrade --dry-run` | its own `Would change N dependencies.`; `No dependencies would change.` is 0 |
| npm 9.2.0 | none | `npm update --package-lock-only --dry-run` said `up to date` while the real run moved `debug` 4.1.0 to 4.4.3; `npm outdated` reads `node_modules`, not the lock |
| poetry 2.5.1 | none | `poetry update --lock --dry-run` prints no changes; without `--lock` it diffs the virtualenv |
| pdm 2.29.2 | none | `pdm update --dry-run` lists what it would install into the environment, not the lock change |
| pnpm | none | not measured: no dry run is known for `pnpm update` |

GitHub code search found no tracked `yarn.lock`, `pnpm-lock.yaml`,
`poetry.lock` or `pdm.lock` in the family, and one `package-lock.json`: the hub's
`linux/scripts/renovate-npm/`, whose baseline moves with `tool-pins.env`.

**A count the report cannot stand behind is `unknown`, never 0.** That covers a tool
with no lock dry run (the last four rows), a tool missing from `PATH`, a dry run
that exits non-zero, and output without the tool's summary line. None of them fails
the report.

**No lock is written.** Each dry run leaves the lock alone, measured byte for byte
above. The report checks anyway: it hashes the lock before and after, and a lock that
changed is put back and its row says `unknown`. cargo and pub still fetch their
registry indexes, as the report's Renovate lookup does. `--apply`, and
`--apply --dry-run`, run no count: the upgrade itself moves the lock.

The proof is [`test-renovate-lockmaint.sh`](../linux/scripts/tests/test-renovate-lockmaint.sh)
(M1 to M16, the dry-run outputs replayed verbatim by stubs) and an end-to-end run. `renovate-local.sh` ran with real
Renovate 44.140.0 over DocumANTation at 4dfdd3e, with maintenance on. The report and
`--dry-run` listed `uv.lock  uv lock --upgrade`, and `--apply` ran it and moved 19
packages. The result was the same 45-package lock that `uv lock --upgrade` run by
hand produced.

## How the submodule half follows default branches

To plan only specific direct gitlinks, pass `--submodule-path` once per exact
`.gitmodules` path. The scan still validates and queries every direct submodule;
excluded paths are marked in the report and are not applied. Unknown, empty or
repeated paths fail. This option filters only gitlinks, so select the
`git-submodules` manager alone to avoid planning other dependency updates:

```bash
linux/scripts/renovate-local.sh --apply --dry-run --managers git-submodules \
  --submodule-path third_party/ANTfrastructure /path/to/consumer
```

This command invokes the driver from the current hub checkout directly. A
consumer wrapper uses its pinned hub; it cannot recognize this option until its
pin includes the selector. `--submodule-path` is a local-driver option, not a
fleet-wide repository filter. A real apply still requires the owner's explicit
request in that turn, and applies the freshly queried remote default tip.

The owner directive makes each direct `.gitmodules` entry part of
the default Renovate command's submodule scan, including a checkout that has not
been initialized. The scan does not depend on a Renovate report row, a
`branch =` setting, or dashboard approval. An explicit `--managers` list still
scopes the run: it includes this half when `git-submodules` is selected.

Before looking up a remote, the scanner checks that each `.gitmodules` path is
one tracked gitlink at its literal checkout location. An initialized checkout
must resolve to exactly that path. A symlink at the leaf or in a parent directory,
including a dangling symlink, fails the scan for an uninitialized checkout too.
This prevents a declared path from redirecting reads or writes elsewhere.

For an initialized path, the driver asks `origin` for its live default branch
and commit with `git ls-remote --symref origin HEAD`. For a missing checkout, it
uses the declared submodule URL to find the same remote tip without cloning.
The report and `--apply --dry-run` name the exact target and leave missing
checkouts uninitialized. `--apply` initializes any missing direct checkout,
fetches and checks out the target commit, then verifies the resulting `HEAD`.
There is no one-commit-at-a-time step: a pin ten or a hundred commits behind
moves straight to the latest reachable default-branch commit. A missing default
branch or failed lookup is an error, not an empty update. See the
[Git `ls-remote` manual](https://git-scm.com/docs/git-ls-remote) for the `--symref`
output and the [submodule manual](https://git-scm.com/docs/git-submodule) for the
behavior of `update --remote`.

The earlier policy admitted only entries with a declared branch. It protected
BeschleunigerBallett's `third_party/FUZZTEST`, whose `release_<date>` line was
treated as frozen; an earlier experiment showed that moving its pin to the
upstream default branch could cross 82 commits. The new owner direction
**intentionally supersedes that exception**. `FUZZTEST` and other direct modules
now follow their remote default branches even when `.gitmodules` names a release
branch. Any release-line requirement must be handled as a separate reviewed
decision, not by silently skipping the module in this command.

The driver does not use a bare `git submodule update --remote`: Git can use a
configured submodule branch instead of the remote default, and one failed path
can leave earlier paths moved. The script checks explicit paths and rolls back
the complete apply unit if any initialization, fetch, checkout or verification
fails, including a checkout it initialized during the run. It does not recurse
into nested external submodules. It **stages and commits nothing**; review the
resulting gitlinks and commit them after the run.

The exact-commit checkout uses `--no-overwrite-ignore`. A local ignored file
whose name arrives in the new commit makes the checkout fail instead of losing
the local bytes; the transaction then restores earlier gitlinks and manifest
edits. The [Git checkout manual](https://git-scm.com/docs/git-checkout) describes
this option.

## Which git runs the apply half

The two halves can need **different gits**, and on this Windows host they do. The
report half needs node, which lives in WSL. The apply half needs the git that wrote
the working tree: a Windows checkout (`core.autocrlf=true`) read by Linux git shows
every text file as modified.

That is not cosmetic. The former `git submodule update --remote` call over several
paths was **not atomic**: one checkout could fail while earlier ones stayed moved.
Observed:
a run from WSL moved `third_party/IMGUI`, then failed on `third_party/NLOHMANN_JSON`,
leaving BeschleunigerBallett half updated with a non-zero exit.

So the script:

* tells a genuinely dirty tree from the wrong git with `--ignore-cr-at-eol` — if
  every difference is a CR, it is the git that is wrong, not the tree;
* switches to `git.exe` (via `wslpath -w`) when it is reachable, and says so;
* also checks a Windows-drive tree's `core.autocrlf` after the last missing
  direct submodule initializes, even when selected files show no CRLF drift;
* **refuses up front** on detected CRLF drift when Windows Git cannot be used,
  rather than applying part of the change.

The report half is safe from anywhere; it only reads.

### The nested submodule that no end-of-line option can reach

`--ignore-cr-at-eol` is only half of that separation, and previously the missing half made `--apply` refuse in **five of seven** family repos over a
difference of zero bytes.

`third_party/DocumANTation` sits two levels down inside every ANTfrastructure
checkout. On a Windows checkout read by Linux git every text file in it differs
by a CR, so it is always dirty — and a dirty submodule makes its parent's gitlink
read as:

```
-Subproject commit ff44db93c42300d42aa52132e41f14d4223b2701
+Subproject commit ff44db93c42300d42aa52132e41f14d4223b2701-dirty
```

The two shas are **equal**. The whole difference is the `-dirty` suffix git
appends after running its own status *inside* the submodule — a status that does
not inherit `--ignore-cr-at-eol`, which is why no end-of-line option can reach
it. Measured on all four consumer ANTfrastructure checkouts from WSL that day
(Linux git 2.53.0 over `/mnt/d`): identical shas every time.

`--ignore-submodules=dirty` fixes it, and it is not an ignore of anything a run
writes. Measured against a fixture (git 2.55.0) in all five directions:

| the tree | plain | with the option |
|---|---|---|
| nested submodule's worktree dirty | rc 1 | **rc 0** — the bug |
| nested gitlink at another **commit** | rc 1 | rc 1 — still seen |
| a superproject file edited | rc 1 | rc 1 — still seen |
| both at once | rc 1 | rc 1 — still seen |
| everything clean | rc 0 | rc 0 |

`dirty`, never `all`: `all` also hides a gitlink that genuinely **moved**, which
is the one thing `--apply` exists to write. Cases (H1)–(H3) in
[`test-renovate-local.sh`](../linux/scripts/tests/test-renovate-local.sh) pin
the first three rows, and (H3) is red against `all`.

**Both** questions in `classify_one` take the option. Given it to the first only,
the false refusal merely changes its name: the tree comes back clean, falls
through to the `elif`, and the second diff — which carries no end-of-line option
either — reads the same `-dirty` suffix as a line-ending disagreement and refuses
with "wrong git for this working tree" instead. (H1) asserts the absence of
**both** messages for that reason.

Ignoring nested dirt for the *decision* must not destroy it: (H4) runs the real
apply over a dirty nested submodule and reads the uncommitted bytes back
afterwards.

## Version bumping, as AGENTS.md carried it

Moved out of `AGENTS.md` at the owner's decision, unedited except for this heading, the relative links, the ONNX Runtime and Vulkan/llama.cpp notes added after the move, and later corrections. The RULES stayed there; this is the reference behind them.

**Single source of truth: `linux/scripts/01-core/versions.env`.** Update it first.

A host-tool pin that no stage from base through android reads goes in `01-core/tool-pins.env` instead:
shellcheck, gitleaks, hadolint, actionlint, mold, binaryen, ruff, syft, Renovate and dartdoc.
`Dockerfile.base` bind-mounts `versions.env`, so any edit to it rebuilds the compiler image, even for a
lint tool. The torch stage reads shellcheck's and hadolint's pins from `tool-pins.env`. Renovate,
`bump_versions.py` and `sync_versions.py` read both files.

**Renovate detects, this script finishes.** Every `# renovate:`-annotated key in `versions.env` and `tool-pins.env` is reported by Renovate's customManager (locally `renovate-local.sh --managers custom.regex`), and that same CLI's `--apply` writes the self-contained keys its file-scoped allowlist clears. `bump_versions.py` shrinks to the part no datasource can do: the paired `*_SHA256`/`*_COMMIT` refresh, the keys with no feed, the two registry digests, and the SLAVED PROTOC derivation. What is annotated and what is not (with reasons): [`docs/dependency-updates.md`](dependency-fleet-and-sources.md#what-is-still-not-annotated-and-why).

**Automated sweep: `python3 docs/scripts/bump_versions.py`** (report), `--write` (safe tier), `--write-all` (report tier + paired checksum extras — extras MUST be applied together with the version, see the CUDA-hash incident note in the script). `--only KEY[,KEY]` limits `--write` to those safe keys, for a bump of one tool. With `--write-all` it may also name report keys, so one report key moves without the tier's other lookups. Three tiers: SAFE / REPORT / MANUAL, plus a self-audit for unclassified keys — a key counts as classified when it is in a tier, carries a `# renovate:` annotation, or matches the non-version filter.

`bump_fetch.py` keeps checksum fallbacks limited to expected failures: an unavailable sums file advances to the next candidate, and an unavailable or invalid-JSON release digest response falls back to hashing the asset. Unexpected Python errors propagate; they must not look like missing metadata or start a large fallback download.

**`--audit-unclassified`** is that self-audit as an offline gate. Every key in either pin file must be one of these, or the audit fails and names it:
- **Tiered**: a SAFE or REPORT spec, or a MANUAL row (one comment line of reason per group).
- **Derived**: a version a spec writes as an extra of its owner key, read from the table that spec walks (`derived_keys()`): the ten `CUDA_WINDOWS_ARM64_*_VERSION` from `CUDA_VERSION`'s redist manifest, and the three DeepStream open-source deps from `DEEPSTREAM_VERSION`'s `install_opensource_deps.sh`.
- **A wheel-store URL**: a `*_URL` under a `WHEEL_URL_GROUPS` prefix with its `*_SHA256` beside it. Each group states why it is hand-moved.
- **Renovate-annotated**, or **non-version** (the filter: SHAs, commits, switches, target sets, the tracked `APP_REF` branch).

`test-bump-versions.sh` runs it against the real pin files, so preflight's `script-tests` fails on a new key nobody classified.

**`--audit-sha-pairs`** guards the pairs themselves, offline. Every `*_SHA256`/`*_SHA512` key in either pin file must be one of four things, or the audit fails and names it:
- **Specced**: quoted in the script, as a spec's extra or a MANUAL row. A comment naming the key does not count.
- **Held**: under `bump:hold`.
- **Exempt**: listed in `SHA_PAIR_EXEMPT` with a reason, for a login-gated or EULA-gated zip, an always-latest installer, or a SHA slaved to a MANUAL pin.
- **URL-paired**: beside a `<name>_URL` key that is its version, as the wheel pins are. Nothing automated moves that URL, so the hand edit moves both. A Renovate-annotated URL does not qualify.

`test-bump-versions.sh` runs the audit against the real pin files, so preflight's `script-tests` catches a new SHA pin that has none of the four.

The Linux source backend's `MIGRAPHX_ROCM_CMAKE_VERSION`,
`MIGRAPHX_CK_HOST_VERSION`, `MIGRAPHX_ROCMLIR_VERSION` and
`MIGRAPHX_ROCMLIR_DIALECT_API_VERSION` are MANUAL because their package/API values
come from the selected MIGraphX requirements and source headers. Their three
source checksums carry explicit `bump:hold` ownership beside each pin; re-derive
each complete version/commit/hash tuple when the owning requirements move.
They add no checksum exemption and do not establish a successful library build.

**`bump:hold` marker:** a comment line containing `bump:hold <reason>` directly above a `KEY=` in versions.env blocks every `bump_versions.py` write for that key (reported as `HELD`); Renovate's `--apply` does not read the marker and is kept off a held key only by `.github/renovate.json`'s approval rule. Use it for pins that are **slaved to another project's internals**, not independent software — e.g. `PROTOC_VERSION`/`PROTOBUF_VERSION` must match LiteRT-LM's internal `protobuf.cmake` pin (auto-bumping protoc to latest shipped gencode its runtime `#error`s on). Re-derive held keys manually when their master pin moves.

`common.sh` loads `versions.env` at load time through `load_versions_env` (`01-core/load-versions-env.sh`: parsed line by line and exported, never `source`d; a value already set in the environment wins), and `artifact-common.sh` gets it by sourcing `common.sh`. Per-Dockerfile ARG defaults are safety nets and should match.

After changing versions:
1. `python3 docs/scripts/sync_versions.py --write` (one pass now syncs Dockerfile
   ARGs BEFORE regenerating the snapshot — no second pass needed; `--check` to verify)
2. (step 1 already runs `docs/scripts/generate-website-licenses.py --write`, the
   website /openSourceLicenses page; run it alone only when nothing else changed)
3. **Refresh the matching `*_SHA256` pins** in `versions.env` (pwsh zip / git installer /
   nuget / CUDA / cuDNN / ollama) or in `tool-pins.env` for host tools (binaryen / hadolint /
   actionlint). Each key's comment documents its fetch command; GitHub releases expose
   per-asset digests on `https://api.github.com/repos/<owner>/<repo>/releases/tags/<tag>`.
   Then re-run step 1: several of these pins are also Dockerfile ARG defaults
   (`PWSH_ZIP_SHA256`, `GIT_WINDOWS_INSTALLER_SHA256` in `windows/Dockerfile.base`),
   and `--check` fails until they match.
4. Leave marked version numbers in the docs alone: step 1 rewrites every inline version marker
   under `docs/`, in `README.md` and in `AGENTS.md`. Its `--check` names a stale gcc or clang
   literal in `linux-cross-builds.md`, `linux-build-basics.md` or `AGENTS.md`; fix that line by
   hand, or name the key instead of the number.
5. Verify ARG consistency: `bash linux/scripts/01-core/verify-arg-consistency.sh`
   (also enforces that every versions.env-named ARG has a safety-net default in its file).
   A script never carries a version of its own. It reads the pin as `${KEY:?…}`.
   The gate fails a literal fallback on a pin. It fails a RUN the pin does not reach.
   See [the script pin checks](gate-history.md#version-arg-consistency-arg-consistency).
6. Rebuild affected stages (base→tooling, compiler→sdk, media→libs, android→SDK/NDK)

Windows LLVM bump note: bumping `LLVM_WINDOWS_VERSION` needs the new version's
llvm-project source-tarball SHA256 — in `LLVM_WINDOWS_SRC_SHA256` (versions.env,
which overrides the entry for the version being built) and, as the record, in the
ONE pin table in `Get-LlvmSourceSha256`
(`windows/scripts/modules/WindowsSourceBuild.Common.psm1`), which both
`Build-LlvmFromSource.ps1` (the #135 patched toolchain) and
`Build-TvmFromSource.ps1` (the #47 mini-LLVM heal) read. It THROWS on a version
with no pin — deliberately, unpinned downloads are forbidden. A bump can also
invalidate `windows/scripts/patches/llvm/*.patch`, which are written against
23.1.0's `AArch64InstrInfo.cpp` (they still apply to 23.1.5);
`Invoke-SourcePatch` stops loudly on one that no longer applies.

ONNX Runtime bump note: five things follow `ONNXRUNTIME_VERSION`.
- `ORT_WEBGPU_WINDOWS_DAWN_VERSION` and its SHA256 (`bump:hold`) are the Dawn tag
  ORT's own `cmake/deps.txt` names. Re-derive both from that `dawn` row; the rocm
  onnx stage refuses a deps.txt that names another tag, so a forgotten pair fails
  loudly, never silently.
- `ORT_DNNL_WINDOWS_VERSION` and `ORT_DNNL_WINDOWS_COMMIT` (`bump:hold`) are the oneDNN
  tag ORT's `cmake/external/dnnl.cmake` clones (`DNNL_TAG`) and that tag's commit
  (`git ls-remote https://github.com/uxlfoundation/oneDNN refs/tags/<tag>`). The amd64
  onnx stage refuses a `DNNL_TAG` other than the pin before it builds, and a built
  checkout at another commit before it stages `dnnl.dll`.
- `Build-OpencvFromSource.ps1` and `Build-GstreamerFromSource.ps1` carry ORT
  defaults next to `Build-OnnxFromSource.ps1`'s. `sync_versions.py --write` moves
  all three, and `SourceBuild.PinParity` flags one left behind.
- Consumers built against the chain now need an ORT at least as new as the one
  they compiled against: GenAI's Windows DLL refuses an older `onnxruntime.dll`.
- GenAI compiles against ORT's experimental header, which promises nothing. v1.31.0 moved
  the model-package entries into the stable `OrtModelPackageApi` table; GenAI v0.17.0 needed a
  patch for it, v0.19.0 reads the table itself ([`upstreamable-patches.md`](upstreamable-patches.md)
  entry 23). Before a chain, syntax-check GenAI's `src/models/onnxruntime_api.h` against the new
  ORT's `include/onnxruntime/core/session` with GCC and clang, as an earlier change did.

Vulkan and llama.cpp coupled pins: `bump_versions.py` `spec_vulkan`
moves `VULKAN_SDK_SHA256` with `VULKAN_VERSION`, and a `VULKAN_VERSION` bump also
recompiles the rocm lane's FFmpeg against the new headers. The Windows loader layers
download LunarG's Runtime Components zips. Not every SDK point release ships them
(1.4.363.1 has none). So they follow their own pin, `VULKAN_RT_WINDOWS_VERSION`. It is
the newest release in LunarG's `windows.json`, at or below `VULKAN_VERSION`, whose x64
and ARM64 zips both exist. Both zip digests move with it. LunarG's published digest
comes first; the hash of the downloaded zip is the fallback.
`spec_llama_cpp_hip` picks the newest build that publishes both a win-cpu and a
win-vulkan zip (ggml-hip now builds from that tag's source) and refreshes
the tag's commit, the source archive's SHA256, both zips' digests and the LICENSE with it.
`ORT_WEBGPU_WINDOWS_DXC_*` is a report row (`spec_ort_webgpu_dxc`).

Windows layer-cost note: `windows/Dockerfile.base` declares `VULKAN_VERSION`/
`CMAKE_VERSION` just above the scoop step (NOT at the top) so bumping them
re-runs scoop, never the hours-long VS Build Tools layer. Keep new version ARGs
below the VS layer unless they are consumed above it. Same trap for modules:
`WindowsScripts.Shared.psm1` (plus `WindowsContainerImage.Common.psm1` and
`WindowsInstaller.Common.psm1`) sit in `Dockerfile.base`'s PRE-VS module COPY —
editing any of them re-pays the VS Build Tools layer, so batch such edits
deliberately.

GPU constraints: when bumping CUDA/ROCm/MIGraphX, verify driver requirements and that `UBUNTU_CODENAME` in `linux/scripts/01-core/versions.env` matches a supported Ubuntu codename (the ARG is declared in `Dockerfile.nvidia` and `Dockerfile.media`; `Dockerfile.amd` hardcodes its ROCm repo paths) (default `resolute`/26.04). ROCm 10.x (now including 10.1) uses AMD's TheRock distribution (`stable.repo.amd.com`) with deb822 `.sources` format; MIGraphX is in a separate repo path under `/rocm/migraphx/packages/ubuntu2604/`. Package names are `amdrocm-*` prefixed and carry the release (`amdrocm-core-dev10.1`; MIGraphX is `amdrocm10-migraphx` since 10.1), so a ROCm bump moves `ROCM_VERSION` and `MIGRAPHX_VERSION` together, and a release `rocm_packages` in `setup-rocm-repo.sh` does not know needs its MIGraphX name added there first ([`linux-accelerator-images.md`](linux-accelerator-images.md#the-rocm-release-is-in-every-package-name)).

## The sweep rides the Renovate call

A hub run of `renovate-local.sh` now ends in `bump_versions.py`: the report runs
`--check` and fails when a lookup fails (a key it could not check is never "up to date"); `--apply`
runs `--write` after Renovate's own apply, then `sync_versions.py --write`, and a sweep that does
not complete exits 2 and leaves Renovate's writes in place (they are consistent on their own).
`--no-bump` skips both; a dry run names what would follow; a consumer tree has no
`docs/scripts/bump_versions.py` and gets no sweep. Three vendor feeds joined the safe tier with it,
each with its oracle, since neither vendor lists versions. Two more joined later:

| key | oracle | paired |
|---|---|---|
| `ANDROID_NDK_VERSION` | Google's `repository2-3.xml`, newest `ndk;*` on `channel-0` (stable) | none: sdkmanager checks the archive |
| `ANDROID_SDK_VERSION` | the same XML, the build number of the newest stable `cmdline-tools;X.Y` (no alpha, no `latest` alias) | `ANDROID_CMDLINE_TOOLS_SHA256`, hashed from a download that must match Google's sha1 |
| `TEMURIN_JDK_WINDOWS_VERSION` | Adoptium's `assets/latest/<major>/hotspot` API, same major only | `TEMURIN_JDK_WINDOWS_X64_SHA256`; the release's `.sha256.txt` must equal the API's checksum |
| `LITECORE_VERSION` | the archive LiteRT main's Samsung SDK fetches (`ci/tools/python/vendor_sdk/samsung/setup.py`), now [off](qnn-linux.md#the-samsung-exynos-dispatch-is-off) | `LITECORE_SHA256` |
| `QNN_SDK_VERSION` | the Community zip LiteRT main's `third_party/qairt/workspace.bzl` fetches, refused unless the software center serves it | `QNN_SDK_ZIP_SHA256` |

Following LiteRT main means "the newest the consumer that uses it has validated", not the newest
Samsung or Qualcomm have uploaded (Samsung once served v1.2.1 while LiteRT pinned v1.2.0); a hand pin ahead of the oracle reads as behind until the oracle catches up.

### What one call does not move

Both modes end with `bump_versions.py --audit-coverage --coverage-brief`. It places every pin-file
key in one class:

| class | who moves it |
|---|---|
| `renovate`, `bump`, `bump extra` | one call |
| `report`, `report extra` | `--write-all`, or one call with `--approve KEY` |
| `hand` | a person: MANUAL, a wheel group, a `FOLLOWS` or a `STANDALONE` row |
| `checksum`, `not a version` | graded by other audits |

A `bump extra` is a key quoted in its owner's spec. It counts only as far as that spec writes it.

The brief report names two risks. **Drift** is a set `FOLLOWS` pin whose owner one call moves.
Renovate bumps `ONNXRUNTIME_VERSION`, and ORT's Dawn tag stays. A held drift pin says so.
A commit its owner fixes becomes a safe-tier spec. The sweep runs after Renovate in the same
call. So `spec_llvm_commit` and `spec_tvm_commit` read the tag Renovate just wrote, and
`LLVM_COMMIT` and `TVM_COMMIT` move with it. `spec_libvpx_meson_commit` takes the head of
the branch the new GStreamer's `vpx.wrap` names, and hashes its archive. It runs once per
GStreamer version: `LIBVPX_MESON_GSTREAMER_VERSION` records the last one, so a moving branch
alone never re-keys the Windows media build. `spec_ffmpeg_tag_commit` reads the FFmpeg tag
and moves `FFMPEG_TAG_COMMIT` with its archive's stream hash, `FFMPEG_SHA256`. The ORT and
GenAI rows of `source-pins.txt` take their tag and commit from `versions.env` through
`sync_versions.py`, which the same call runs. The full report also lists every version one call does not move.

A key in no class fails the audit, and so does a stale `FOLLOWS` or `STANDALONE` row. The
Renovate run then exits 2. `--audit-unclassified` uses the same classes, so a new `_COMMIT`,
`_ASSET` or `ORT_*` pin no longer passes as a non-version.

### Owner-decided pins

Some moves are the owner's to make: a Node major, a CPython minor, a JDK major, a WiX major (a new licence) and
each report-tier key. Their specs stay inside the lock, and the report lists every lock with the key that lifts
it. The owner approves a move inside the same call instead of editing the pin by hand:

```bash
bash linux/scripts/renovate-local.sh --apply --approve WIX_VERSION,CUDA_VERSION .
python3 docs/scripts/bump_versions.py --write --approve NODE_VERSION
```

`--approve` takes keys of `OWNER_DECIDED` in `bump_approve.py` and report-tier keys; any other key is exit 2.
An approved lock is lifted for that key only, so `WIX_VERSION` moves to a new major and `WIX_UI_EXT_VERSION`
stays. An approved report key is written by `--write` with its checksums, as `--write-all` would, and no other
report key is. A `bump:hold` still wins. `renovate-local.sh` passes the list to both halves of the sweep and
refuses it under `--no-bump` or in a tree without the sweep, before Renovate starts. Suites
`test-bump-versions.sh`, `test-bump-approve.sh` and `test-renovate-pin-sweep.sh` cover it.

`WINDOWS_LTSC` is a report key behind a lock (an owner decision). `spec_windows_ltsc` reports the
newest `ltsc<year>` tag of `windows/servercore` on MCR. Only `--approve WINDOWS_LTSC` writes it, with the new
tag's `WINDOWS_BASE_DIGEST`. `--write-all` never does: every Windows build host must run that release first.
`CUDA_ARCHITECTURES` is a policy list, not a version, so no spec writes it. The report lists it as a lock: the
owner kept it at `75;86;87;89;120` (see the backlog), and only an owner edit of `versions.env` changes it.

## Pins, and why Node is one of them

`RENOVATE_NODE_VERSION` and `RENOVATE_VERSION` live in
[`linux/scripts/01-core/tool-pins.env`](../linux/scripts/01-core/tool-pins.env),
like every other tool this repo bootstraps on demand (in `versions.env` until an earlier change moved the host-tool pins out of the image build's inputs). Both are marked
`# noforward` — no image installs them. `RENOVATE_VERSION` defines the committed,
reproducible baseline; the version used by a live scan can be newer.

The Node pin originated when Renovate 44 declared `"node": "^24.11.0"` and died on
Node 22 with `TypeError: RegExp.escape is not a function`, an error that named
nothing relevant. It is deliberately **not** the canonical `NODE_VERSION`, which is
26.11.0 for the images: the committed Renovate 44.157.0 baseline declares
`engines.node "^24.11.0"`, major 24 only, so one name cannot serve both.
A Node already on `PATH` is used only when its major matches and its full version is
at least the pinned `RENOVATE_NODE_VERSION`; its adjacent npm must run too. The cache
is reused only when Node is exactly the pin and npm runs. Otherwise the pinned tarball
is downloaded, **SHA256-verified**, extracted into a locked staging directory and
checked before replacing an incomplete cache under
`${XDG_CACHE_HOME:-~/.cache}/kataglyphis` (override with `RENOVATE_LOCAL_CACHE`).

Before every live report, dry-run, apply or `--print-bin`, the bootstrap asks npm
for the `renovate` package's [`latest` dist-tag](https://docs.npmjs.com/cli/v11/commands/npm-view/).
When that release equals `RENOVATE_VERSION`, it installs or reuses **`npm ci` from the
committed `linux/scripts/renovate-npm/package-lock.json`**, which fixes every
transitive version and its integrity hash. When npm reports a different latest
release, the bootstrap copies the committed package manifest into a separate
user-owned cache, keeps its security overrides, sets Renovate to that exact
release, resolves a cache-local lock, and installs it with `npm ci` there. No sudo,
global npm install or tracked-file rewrite is involved. The install is reused on
later runs of the same release; its cache key includes the selected version and
the committed manifest hash, so a security-override edit creates a new install.
A failed registry query, lock resolution, `npm ci --engine-strict` installation or
CLI version smoke fails before the repository scan; a cached older release
cannot turn that failure into a green report.
`--print-bin` runs the same check and prints only the selected `renovate.js` path
on stdout. Injected `RENOVATE_LOCAL_REPORT` fixtures bypass this network
bootstrap so the test suites remain offline.

The committed lock still has its own invariant: `renovate-local.sh` refuses a
lock that installs another Renovate than `RENOVATE_VERSION`. Its cache prefix is
`renovate-<version>-<lock hash>`, so a regenerated committed lock reinstalls.
The [Renovate CLI is published through npm](https://docs.renovatebot.com/getting-started/running/),
and [`npm ci` refuses a manifest/lock mismatch](https://docs.npmjs.com/cli/v11/commands/npm-ci/).

**Why a lock (historical incident).** `npm install -g renovate@44.157.0` failed with `npm ETARGET
@aws-sdk/credential-provider-http@^3.972.77`. Renovate pins its direct dependencies
exactly and nothing below them, so each install resolved the registry of that minute:
`@aws-sdk/credential-provider-node` 3.972.87, published 18:47:51Z, requires
`^3.972.77`, which AWS published at 18:53:07Z; the install at 18:48:11Z fell in between.
Nothing was yanked and no lock was stale; there was none. Suite:
`tests/test-renovate-bootstrap.sh`.

The automatic CLI refresh does not move the **tracked baseline**. Both baseline
keys are annotated (`datasource=npm depName=renovate`, `datasource=node-version
depName=node`), so a report still names a newer pin. Changing those tracked pins
remains a coordinated edit: the Node tarball's SHA256 moves with a Node bump, and
a Renovate bump also changes `renovate` in `linux/scripts/renovate-npm/package.json`
and regenerates its committed lock with `npm install --package-lock-only
--ignore-scripts` under the pinned Node. `.github/renovate.json` gates that
`package.json` the same way; lock maintenance (`--apply`) still moves the lock's
transitive entries. A current CLI can therefore scan and update other repository
dependencies without making report or dry-run modes mutate this baseline.

`overrides` in that `package.json`, when present, holds security pins only: a dependency Renovate pins exactly
at a vulnerable version (markdown-it 15.0.2 → 15.0.3, GHSA-gfr2-rv44-r23c and GHSA-vfgh-jcmw-g37q). Drop an entry once a Renovate bump depends on the fixed version itself.
The current tracked Renovate release pins fixed markdown-it directly, so its former override is gone.
Renovate 45.25.3 pins glob 14.0.7 and minimatch 11.0.10 itself, the fixed version, so the minimatch override now only
lifts `mv`'s `2 || 3` copy under Renovate's subtree (GHSA-3924-r96c-gp9w). `cacache` takes glob 14.0.7 and `gaxios` rimraf 6.1.4, which lift their glob and minimatch
past GHSA-3g3m-2fjr-6pw4, GHSA-c6wh-w8c3-cv3g and GHSA-g3hv-75wg-m249; `cross-spawn` 7.1.1 (GHSA-w3gc-668g-rf8f) and
`tar` 8.1.0 is global, the release Renovate 45.25.3 declares itself. Packages that ask for tar 7 (`^7.5.3`, `^7.5.7`) get it too, as they did at 8.0.3. Two stay: deepmerge 4.3.1 has no patched release (GHSA-gcqx-w48m-w2h4), and bunyan's optional
`mv → rimraf 2 → glob 6` serves only its rotating-file stream, which Renovate's logger refuses, and rimraf 6 would
silently drop mv's callback.

Dependabot grades the committed npm lock, not the live CLI cache. A newer CLI may resolve a
patched transitive package while `renovate-npm/package-lock.json` still raises an alert; move
`RENOVATE_VERSION` in `tool-pins.env`, `renovate-npm/package.json` and its lock together after
checking npm's latest tag and the resolved package versions. `npm ci` then proves the lock.

For setuptools, the shared `PY_SETUPTOOLS_VERSION` pin, the Windows arm64 wheel URL and SHA256,
and LiteRT's `requirements_lock_3_15.txt` must name the same verified release. Get the wheel
digest from [PyPI's JSON API](https://docs.pypi.org/api/json/) and hash the downloaded wheel;
update the fallback defaults in `assemble-torch-app.sh`, `tvm-python.sh` and
`setup-package-image.sh` too. The separate `PY_SETUPTOOLS_LT82_VERSION` remains below 82 for
the Torch wheelhouse's compatibility requirement.

## A skipped pin is not up to date

Renovate looks up a dependency only when its current value parses under the
versioning it is read with. A value that does not parse is **skipped**
(`skipReason: invalid-value`), and a skipped dependency is never behind, so it
used to drop out of the report without a word. The custom manager reads
`versions.env` with `semver` unless the annotation names a `versioning=`, and
semver needs three numbers. Previously that hid eight pins, measured with
the list below over the tree as it was then: `ROCM_VERSION=10.0` (so TheRock 10.1 went
unreported), `VULKAN_VERSION=1.4.357.0`, `ABSEIL_VERSION=20260817.0`,
`NASM_WINDOWS_VERSION=3.02`, `PANDOC_VERSION=3.11`, `PY_PATCHELF_VERSION=0.19.1.0`,
`PY_PACKAGING_VERSION=26.3` and `BINARYEN_VERSION=version_132`. Each annotation now
names its scheme (`loose`, `pep440` or a `regex:`). `UBUNTU_VERSION` was read, but
now names `ubuntu`, so only an LTS release counts as stable.

Two guards keep it that way:

- The report ends with a **NOT CHECKED** list: every dependency Renovate skipped,
  or whose lookup failed, with the reason and the file. Skips that mean "nothing
  to look up" (`path-dependency`, `disabled`, `unspecified-version`, …) are only
  counted, on one `skipped by design` line.
  Any NOT CHECKED row exits 1, including report mode, and `--apply` stops before
  changing a file.
- `lockfile-only` is one of those by-design skips. Renovate's uv processor adds
  every package that only `uv.lock` names, as `depType: uv.lock` with that reason;
  nothing in a manifest pins it, Renovate looks one up only for a vulnerability
  alert, and lock maintenance is what moves it. Measured with Renovate
  44.239.1 on BeschleunigerBallett: 41 such rows made the report exit 1 and
  `--apply` refuse all 13 of its real updates, until this skip was counted.
- `test-renovate-annotations.sh` parses every annotated value with the scheme its
  annotation names and fails on one that does not parse, before any run.

The report's `skipped by design` count has semantic checks for values that are
not versions: floating Compose aliases such as `latest` or `ubuntu-latest-full`,
local Docker build handoffs, a `COPY --from` named context with an adjacent
`# hadolint ignore=DL3022` proof, a `FROM <context> AS <stage>` with an adjacent
`# hadolint ignore=DL3006` proof, a GitHub Actions step output, espup's named
`esp` Rust toolchain, and an unversioned `@ git+https://...git` Python source.
The last one still needs the lock maintenance step to move its resolved commit.
A tagged Git URL remains a version pin and stays NOT CHECKED unless a custom
manager looks up every tag and the planner proves that each lookup matches the
source declaration. OrchestrANT's Torch/vision pair uses this path for its seven
riscv64 Git URLs: the native PEP 621 manager's six `invalid-value` rows count as
checked only when all seven regex rows have successful, matching GitHub tag
lookups. A failed or partial lookup stays fatal. Windows Server Core `ltsc2025`
uses a release-year versioning rule instead of being classified away. The `dartdoc`
annotation uses Renovate's
[`dart` datasource](https://docs.renovatebot.com/modules/datasource/dart/),
which turns its former invalid config into a real release lookup.

### Tagged Torch/vision Git sources in OrchestrANT

TorchVision stays in the published image because `linux/jetson-webcam/app.py` loads its
SSDLite model and calls `batched_nms`. The image smoke and OrchestrANT smoke also call its
compiled NMS operation to catch a Torch/vision ABI mismatch. The current pair is Torch
2.15.0 with TorchVision 0.29.2, as named by the
[TorchVision 0.29.2 release](https://github.com/pytorch/vision/releases/tag/v0.29.2).
The Windows arm64 bundle stays on Torch 2.14.1 with upstream's `0.29.1a0+cpu` cp313 wheel. That
is the newest [published arm64 wheel](https://download.pytorch.org/whl/cpu/torchvision/). Its
`WHEEL_URL_GROUPS` pins are held apart from `PYTORCH_VERSION`.
`PYTORCH_CUDA_INDEX` names the CUDA line the nvidia images install. `bump_versions.py` reports
the newest line that serves the torch pin on all three platforms. `consumer_pins.py` fails a
consumer whose CUDA extra or uv.lock torch rows differ.

OrchestrANT's `.github/renovate.json` extracts each `pytorch/pytorch` and
`pytorch/vision` tag with `github-tags`. The shared
`renovate_pep_git.py` reconciles the seven lookups with every PEP 508 Git URL
and every plain wheel pin in `pyproject.toml`. The accepted target pair comes
from the consumer's pinned `third_party/ANTfrastructure/linux/scripts/01-core/versions.env`:
`PYTORCH_VERSION` and `TORCHVISION_VERSION`. A candidate that differs from that
pair is refused, even when GitHub offers a newer release. The hub pair must be
published, and the consumer's new hub gitlink must be **committed** first. If a
default `--apply` run moves that gitlink, commit it and rerun the local driver
to project the pair. The planner reads `versions.env` from the parent-pinned
gitlink commit and rejects a staged gitlink, moved submodule HEAD or dirty
version file. The hub's build and consumer tests are the compatibility
decision. No version arithmetic substitutes for that decision.

Once the pair is accepted, the ordinary `--apply --dry-run` plan shows the four
Torch Git URLs, three vision Git URLs and all wheel pins together. `--apply`
uses the existing PEP 621 TOML parser and refreshes `uv.lock` inside the same
rollback unit. A missing URL, malformed tag, inconsistent copy, unapproved
candidate or failed `uv lock` cannot produce a successful update. The lock is
parsed before and after the write: its Git source refs and registry wheel
versions must match both packages' manifest pins, so a successful no-op `uv lock`
also rolls back. The mutation proof is
`linux/scripts/tests/test-renovate-pep-git-projection.sh`; the parser
proof is `test-renovate-pep621-git.sh`. Neither test contacts GitHub or installs
wheels, so wheel availability on each PyTorch index remains a separate build
check.

Selecting `--managers pep621` for a manifest with these tagged Torch/vision Git sources
also selects `custom.regex`: the Python manager reports the six Git requirements as
`invalid-value`, and only the seven custom GitHub-tag lookups can verify them. The driver
prints the added manager before scanning. Other explicit manager lists retain their exact
scope. To spell out the same selection, use `--managers pep621,custom.regex`.

A pin with no annotation at all is a different gap: Renovate never sees it. Most
of those are slaved to an annotated key (a SHA256, a commit, a URL, MIGraphX to
ROCm), and their bump rides on that key's. Five were not, and were annotated, each hiding a release at the time: `X265_VERSION` (bitbucket-tags, 4.2),
`FLATPAK_RUNTIME_VERSION` (gitlab-tags on freedesktop-sdk, 25.08 and 26.08),
`CHROME_FOR_TESTING_VERSION` (the `custom.chrome-for-testing` datasource, Stable
only), `HAILORT_VERSION` and `TAPPAS_VERSION`. Still deliberately unannotated:
`DAV1D_VERSION` and the x264 pins (they follow GStreamer's wraps),
`SQLITE3_WASM_VERSION` (it follows the consumers' `sqlite3` Dart package),
`TENSORFLOW_C_VERSION` (2.18.1 is the last C tarball), and the Android SDK pins,
for which no datasource reads Google's repository XML.

## Scoping, and a trap worth knowing

The script now **detects** its managers: every manager whose own
`managerFilePatterns` match a file this tree tracks, printed with the file that
selected it. The patterns come from Renovate itself (probed once per Renovate
version and cached), so this is detection rather than a per-repo table, and a
manager Renovate ships **disabled** — `pre-commit`, `git-submodules` — is
enabled for the run from the global config layer, which is why every
`.pre-commit-config.yaml` in this family was invisible before.

Narrow it deliberately when you only care about one ecosystem:

```bash
scripts/linux/renovate-local.sh --managers git-submodules,github-actions
```

Scope it because an **unscoped run is slow**. Scoped to `git-submodules` a repo
reports in about four seconds; unscoped, on OmniAccelerANT, it was still going
after fifteen minutes, because it walks every manager it can detect. Custom
managers (`custom.regex`) are not in Renovate's built-in pattern table, so the
default run adds `custom.regex` alongside every detected manager. Name
`--managers` explicitly to narrow that set.

(An earlier version of this page said an unscoped run throws `spawn flutter ENOENT`
/ `spawn dart ENOENT` on the Flutter repos. That was never measured and is **false**:
two runs on OmniAccelerANT, at `LOG_LEVEL=warn` and `=debug`, produced zero.)

The submodule Git lookup itself uses `origin` and does not require a GitHub API
token for a public remote. A live local Renovate run still requires a token so
other managers cannot silently leave dependencies NOT CHECKED. Supply
`GITHUB_COM_TOKEN=$(gh auth token)` or use the shared driver's token resolution.
`--platform=local` reads `GITHUB_COM_TOKEN` for GitHub-hosted dependencies;
`RENOVATE_TOKEN` applies to `--platform=github` (measured on ANThology:
1 row with neither, 1 row with `RENOVATE_TOKEN`, 5 rows with `GITHUB_COM_TOKEN`).

## Full fidelity, when the report is not enough

`--platform=local` does resolve `extends` (measured on 44.71.0; see
[The six things AGENTS.md warned about](dependency-rewrite-driver.md#the-six-things-agentsmd-warned-about)),
but it only reports what is behind: it cannot show the branches the GitHub
platform would open. That needs the GitHub platform in dry-run — which still
writes nothing:

```bash
GITHUB_COM_TOKEN=$(gh auth token) \
  node "$(scripts/linux/renovate-local.sh --print-bin)" \
       --platform=github --dry-run=full \
       --enabled-managers=git-submodules Kataglyphis/BeschleunigerBallett
```

That prints the branches it would open, e.g.
`renovate/third_party-imgui-digest`.
