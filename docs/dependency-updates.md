<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Dependency updates — Renovate, run locally

**The rule, owner directive 2026-12-02:** dependency upgrades across every repo in the family
come from two places. **The Renovate GitHub App** opens pull requests whenever it runs, and merges
none of them. The preset sets `every 3 days`, so the App opens its PRs on those days. **Renovate run as a local CLI**, through `linux/scripts/renovate-local.sh`, reports
as a read-only run and applies by hand only what the owner chooses. It runs every 3 days on the Snapdragon; see
[renovate-scheduled-report.md](renovate-scheduled-report.md). A pin the App has already proposed is merged through its PR, never re-applied locally, or the
two collide. Dependabot stays off.

**The one exception, a red security advisory** (owner, 2026-10-20): when `cargo audit`, `cargo deny` or
another advisory gate fails on a published advisory (RUSTSEC-…), fix it at once with the narrowest
lockfile update (`cargo update -p <crate> --precise <fixed>`), naming the advisory and the moved versions
in the commit and CHANGELOG. An advisory with no fixed release goes into the ignore file with its reason
and a backlog row. First case: OxidANT 1ffbbcd, RUSTSEC-2026-0381/0382.

**Dependabot is off family-wide** (owner, 2026-10-20): no repository carries
`.github/dependabot.yml`, and its security-update PRs are disabled
(`gh api -X DELETE repos/Kataglyphis/<repo>/automated-security-fixes`). Dependabot alerts stay
where they are on: they open no branches.

```bash
# what is behind, in this repo, according to THIS repo's renovate.json
third_party/ANTfrastructure/linux/scripts/renovate-local.sh .

# show every write it would make, including initialization, without cloning
third_party/ANTfrastructure/linux/scripts/renovate-local.sh --apply --dry-run .

# ...and make them: missing direct submodules are initialized and their
# gitlinks move to their remote default branch tip;
# every other ecosystem rewrites a manifest value and refreshes its lock
third_party/ANTfrastructure/linux/scripts/renovate-local.sh --apply .
```

Each live invocation first asks npm for the `renovate` package's `latest` tag,
checks the local Renovate CLI, and installs that exact release into an isolated
user cache when needed. The repository dependency scan starts only after this
check succeeds. An unavailable registry or failed installation stops the command
instead of silently using an older CLI. Report and dry-run calls keep the tracked
Renovate pin and lock unchanged; see [the bootstrap details](#pins-and-why-node-is-one-of-them).

Consumers reach it through their own thin wrapper, named `renovate-local.sh` and
placed wherever that repo already keeps its ANTfrastructure wrappers -
`scripts/linux/` in BeschleunigerBallett, OmniAccelerANT, OrchestrANT, OxidANT,
AccelerANTgine and ANThology, but the flat `scripts/` in jotrockenmitlocken.
Same shape as `run-lint-gates.sh` there.

A copied wrapper needs the hub driver before the driver can inspect submodules. If its direct
`third_party/ANTfrastructure` checkout is absent, a real `--apply` first initializes that one
recorded gitlink, without recursing into the hub's own submodules. The driver then updates all
selected direct submodules to their remote default tips. The wrapper checks the tracked gitlink,
unchanged `.gitmodules` mapping and empty, unredirected path before cloning. It saves the parent's
entire local Git config before initialization. Fatal setup or driver failures deinitialize the hub,
restore the config bytes, and remove only directories that were absent before the call; a failed
rollback leaves the backup path in the error. Driver exit 2 means applied updates with refusals,
so the initialized hub remains for review. A report or `--apply --dry-run` never bootstraps the
missing hub: initialize it explicitly or point `ANTFRASTRUCTURE_DIR` at an existing checkout to
load the driver for a read-only run. In WSL, a Windows Git checkout with `core.autocrlf=true`
uses `git.exe` for the wrapper's `.gitmodules` index check, hub initialization and rollback;
the shell still uses the Linux path to back up the parent Git config.

The hub driver resolves `GITHUB_COM_TOKEN` from the environment, `GH_TOKEN`, `gh`
or WSL's `gh.exe` before a live run. A missing token or a NOT CHECKED lookup makes
the command fail before any `--apply` write. Injected fixture reports and
`--print-bin` do not need a token. The default manager set includes
`custom.regex`, so annotated `versions.env` and CMake pins from the resolved
preset are included alongside the built-in managers. An explicit `--managers`
still means exactly the requested set.

## Shared driver helpers

Both drivers require `renovate-cli.sh`, `renovate-git.sh` and `renovate-say.sh`
beside them. The CLI helper owns argument movement, value validation and common
options. Local `--dry-run` preserves the selected mode; fleet `--dry-run` selects
apply mode, so it prints the complete plan. A later `--report` still wins.
The local driver also requires `renovate-node.sh` for its checked Node bootstrap.
It requires `renovate-submodules.sh` for live default-branch resolution and exact
gitlink updates.

Renovate reports share list rendering in `renovate-say.sh`. The caller selects
indentation; unreadable lock reports keep their unindented lines. Advice appears
only after a nonempty listing. Refusal and rollback decisions remain in callers,
including their original messages, status and cleanup policy.

The Git helper validates the root and enumerates declared submodule names and
nonempty paths from one NUL-delimited Git query. Duplicate declarations retain
Git's last-value path semantics. Local updates inspect every direct path,
including one with no checkout, independent of its `branch =` setting; fleet
resolves identities and recurses within its depth bound. Enumeration makes no
network requests or gitlink changes. The local driver separately resolves each
remote default branch and its tip without cloning for report or dry-run. Root
validation preserves a supplied subdirectory; fleet separately
resolves its repository top level.

The fleet invokes that same driver for each owned checkout, so its direct gitlinks move to
remote default tips and missing direct checkouts initialize during apply. Its separate graph
warning can still name an uninitialized nested checkout: recursive initialization is a manual
way to make that ordering graph complete, outside the direct-submodule update scope.

Pin a verified hub SHA in one consumer with the shared helper. Run
`python3 linux/scripts/pin-antfrastructure-submodule.py --repo <consumer> --branch <branch> --sha <full-sha>`
from this checkout; it stages only the initialized hub gitlink after checking both remotes. Commit
and push the consumer separately, after the hub commit is published and green.

For an ordered rollout of one already published direct gitlink, use
`pin-antfrastructure-submodule.py --repo <consumer> --branch <consumer-branch> --path <direct-path> --sha <remote-default-tip>`.
The path must appear in tracked `.gitmodules` and the index as a gitlink; the child must already
be initialized and clean. The helper checks the consumer against its live `origin` branch and
fetches the child's live remote default branch, ignoring `.gitmodules branch`. It stages only
the selected gitlink, leaving other dependencies for the regular Renovate run.

`test-renovate-cli.sh` checks option order, diagnostics and driver boundaries;
`test-renovate-git.sh` checks local discovery, spaces and callback context. The
existing fixture suites cover planning, fleet recursion and transactional writes.

## The six things AGENTS.md warned about

Moved out of `AGENTS.md` on 2026-09-15 (owner decision D10), unedited except for this heading, the relative links and the 2026-09-25 corrections. The RULES stayed there; this is the reference behind them.

The two owner directives that govern this -- local CLI everywhere, and report
unless `--apply` was asked for in that turn -- are RULES and stayed in
`AGENTS.md` § Dependency Updates. What follows is how the tool behaves.

```bash
linux/scripts/renovate-local.sh .              # what is behind, per this repo's config
linux/scripts/renovate-local.sh --apply --dry-run .   # the plan, every ecosystem
linux/scripts/renovate-local.sh --apply .      # gitlinks AND manifests AND locks
```

Consumers call their own thin `renovate-local.sh` wrapper (`scripts/linux/`, or
`scripts/` in a flat repo), same shape as `run-lint-gates.sh`. The SHA256-verified
Node runtime and the committed Renovate baseline are pinned in
`01-core/tool-pins.env`. Live scans check npm's latest Renovate release first and
bootstrap it into `~/.cache/kataglyphis` ([§ Pins](#pins-and-why-node-is-one-of-them)). The apply
half's JSON reading and file editing live beside it in `renovate_planner.py`, and
`tests/test-renovate-local.sh` drives the real script over fixtures through
`RENOVATE_LOCAL_REPORT` / `RENOVATE_LOCAL_CONFIG` - no network, no node.

`--apply` covers every ecosystem the repo HAS, not just gitlinks (owner decision:
"cargo,pub,etc sollen alle auch wenn vorhanden geupdated werden"). Six things an
agent must not rediscover the hard way:

* **`--platform=local` cannot write.** Renovate forces dryRun there; it is a
  detector. The apply half is this repo's own code: git for gitlinks, a located
  single-line rewrite for cargo/pub/npm/pep621/pip_requirements/pre-commit/
  github-actions (a manager with no locator, `dockerfile` among them, is refused
  by name), `custom.regex` over `versions.env` for the
  self-contained keys its file-scoped packageRule clears (the rest stay
  approval-gated), and `custom.regex` over CMake files for the forms the shared
  preset reads ([CMake dependencies](#cmake-dependencies)), then that ecosystem's
  own lock tool -- `versions.env` and CMake have none this script runs:
  `versions.env`'s coupled checksums stay approval-gated and move with
  `bump_versions.py`, by hand.
* **It DOES resolve `extends`** - measured 2026-09-09 on 44.71.0, against the
  older claim in this repo's own docs. The shared preset and every
  `dependencyDashboardApproval` rule reachable through it are in force locally,
  and `--print-config` is how the script reads that resolved config back.
* **`--enabled-managers` does not override a manager's own `enabled: false`.**
  `git-submodules` and `pre-commit` both ship disabled, so naming them is not
  enough. Detected ones are enabled from the global config layer, where the
  repo's own config still outranks the script.
* **The submodule half follows each remote's default branch.** It inspects every
  direct `.gitmodules` path, independent of Renovate rows and `branch =` overrides.
  Report and dry-run show the exact target without cloning; apply initializes a
  missing checkout, fetches and checks out that commit. It does not recurse into
  nested external modules.
* **The apply half needs the git that WROTE the working tree.** A Windows checkout
  read by Linux git shows every text file as modified and the checkout aborts half
  way, leaving the superproject partially updated. The script detects this and
  switches to `git.exe`; it also refuses up front rather than applying partially.
* **A stale lockfile is refused, never written.** When the tool that owns a lock
  is not on PATH the pre-flight names the lockfile and the tool, and the run
  exits 1 with nothing written; a lock tool that fails at run time puts every
  file it wrote back and exits non-zero. There is no switch to tolerate a stale
  lock.

The Renovate GitHub App runs on the family's repositories since 2026-12-02 (owner decision) and
opens its PRs whenever it runs. This CLI reports and is the only way to apply locally, and
it is the reader of every `renovate.json` here alongside the App. Full rationale:
[docs/dependency-updates.md](dependency-updates.md).

## Before you change the script

Ten non-obvious rules shape
[`linux/scripts/renovate-local.sh`](../linux/scripts/renovate-local.sh) and the
modules beside it, and each one cost a measurement to find. Each
has its own section below:

1. It **detects**, it cannot write — [it detects, it does not write](#the-one-thing-to-understand-it-detects-it-does-not-write)
2. A line is found by the manager's **own syntax**, never by searching for the old value — [how one value gets rewritten](#how-one-value-gets-rewritten)
3. The edit is **audited by a real parser**, before and after — [the edit is audited by a real parser](#the-edit-is-audited-by-a-real-parser)
4. A refusal is a **result**, and carries its own exit code — [the mechanics of a refusal](#the-mechanics-of-a-refusal)
5. Every path it writes to is **inside the checkout** — [nothing outside the checkout](#nothing-outside-the-checkout)
6. A run writes **all** of its files or **none** of them — [all of it, or none of it](#all-of-it-or-none-of-it)
7. An edited manifest whose lock is stale is half a job — [lockfiles are part of the job](#lockfiles-are-part-of-the-job)
8. Submodule targets come from each remote's default branch — [how the submodule half follows default branches](#how-the-submodule-half-follows-default-branches)
9. The apply half needs the git that **wrote** the working tree — [which git runs the apply half](#which-git-runs-the-apply-half)
10. Nothing **else** in the repo may move while an ecosystem tool runs — [nothing else in the repo moved](#nothing-else-in-the-repo-moved)

## Why local, when a `renovate.json` already exists everywhere

Every repo here carries a `.github/renovate.json` that extends the shared preset
at this repository's [`default.json`](../default.json). That preset exists for one
line — enabling the `git-submodules` manager, which Renovate **disables by
default**, and which is why no gitlink in this family has ever been watched by
anything. Since 2026-10-01 it also carries the CMake managers
([CMake dependencies](#cmake-dependencies)). Since 2026-10-07 it also turns on
[lock file maintenance](#lock-file-maintenance), and it reads a pubspec's
`environment: flutter:` floor with npm versioning, which every Flutter consumer
needs.

The Renovate GitHub App runs on these repositories since 2026-12-02 (owner decision) and
opens its PRs whenever it runs, merging none of them. The directive of 2026-09-09 that kept it
out was "die renovate github app wird nicht installiert. benutze immer renovate cli"; that
decision is superseded.

The configs are not wrong, and they are not idle either: all eight validate, plain and under
`--strict`, and the local CLI reads exactly these files. The preset, the git-submodules manager
and the grouping rules take effect through both tools. A pin the App has already proposed is
merged through its PR, never applied again by hand.

There is also nothing else watching. **No gate in this repository checks gitlink
freshness** — no `verify_*.py` looks at it. That is how two nested ANTfrastructure
pins (in AccelerANTgine and OxidANT) drifted 54 commits without a single red
build.

## The one thing to understand: it detects, it does not write

`--platform=local` **cannot write.** Renovate's own `platform/local/index.js`
hard-forces `dryRun`, and a non-dry run leaves the working tree byte-identical —
measured on 44.71.0, not inferred from the docs. Anyone expecting "Renovate
updates the files" will conclude the script is broken.

So the loop has two halves, and the script owns both:

| Half | Who does it | What it is |
|---|---|---|
| Decide | Renovate CLI | reads the repo's own config, reports what is behind |
| Apply, gitlinks | Git initializes missing direct checkouts, fetches each remote default branch, then checks out its exact tip | moves the gitlinks |
| Apply, manifests | `renovate_locator.py` + `renovate_planner.py` | rewrites one value on one line, then refreshes the lock |

A manager with no locator of its own is **refused by name**, not guessed at:

```
NOT APPLIED - the report named these, but placing the value would have
been a guess: either the locator would not read the line, or a real
parser will not sanction the edit. The reason is exact; by hand, then:
  dockerfile  Dockerfile  ubuntu  22.04 -> 26.04  -- no exact locator for
  manager 'dockerfile'; this tool refuses to edit a syntax it cannot parse
```

## How one value gets rewritten

This is the section to read before touching
[`linux/scripts/renovate_locator.py`](../linux/scripts/renovate_locator.py).

An earlier version of the apply half located the line to edit by **searching for
the old value** and then narrowing to a candidate near a line that mentioned the
dependency. It was withdrawn, because a text search is a heuristic wearing a
match's clothes. Measured, with rc 0 in every case:

* a `requirements.txt` whose first line is `# ruff is managed by renovate` and
  whose second is `black==0.9.0`, against a report naming **ruff**, wrote
  `black==0.16.6`;
* a `pubspec.yaml` declaring only `http_parser: 1.1.0`, against a report naming
  **http**, wrote `http_parser: 1.6.0`;
* a workflow using only `actions/checkout-extra@v4`, against a report naming
  **actions/checkout**, wrote `actions/checkout-extra@v5`.

`--dry-run` did not reveal any of it: it printed the right dependency name
against the wrong line.

So the rule is now the opposite one. **The line is found by the manager's own
syntax, anchored on the dependency NAME. The old value is never searched for —
it is only ever confirmed on a line that was already located.**

| Manager | What counts as a declaration | Where the value is |
|---|---|---|
| `github-actions` | a `uses:` key of a **step** (a sequence item) or of a **job** (`jobs.<id>.uses`), whose value splits at the **last** `@` into `<dep>` or `<dep>/<path>`; for `dotnet-sdk`, the `dotnet-version` input of an `actions/setup-dotnet` step | the ref after that `@`; the input's scalar, quoted or not |
| `gradle` | in a `*.gradle` / `*.gradle.kts` script, Groovy or Kotlin DSL: a plugin `id("<dep>") version "v"` (or `id '<dep>' version 'v'`), or a quoted `"group:name:v"` call argument whose `group:name` is the dep | the literal version; comments and triple-quoted text declare nothing |
| `gradle-wrapper` | one `distributionUrl=` property naming a versioned Gradle `all` or `bin` zip over HTTPS | only the version between `gradle-` and `-all.zip` / `-bin.zip`; mirror URL and query stay intact |
| `pub` | a key whose whole key **is** the dep, in a top-level `dependencies` / `dev_dependencies` / `dependency_overrides` mapping | the scalar after the colon |
| `pip_requirements` / `pip-compile` | a PEP 508 line whose name **normalises** to the dep (PEP 503: `-`, `_`, `.` and case all fold) | the specifier, up to any `;` marker |
| `pep621` | a quoted PEP 508 string inside a dependency **array** — `[project] dependencies`, an `optional-dependencies` group, `build-system.requires`, `dependency-groups`, uv's and pdm's dev-dependency arrays, or uv's extra-build-dependencies | the specifier inside that string |
| `pre-commit` | the `rev:` of the sequence item whose **own** `repo:` resolves to `<owner>/<repo>` | the `rev:` scalar |
| `cargo` | a key in `[dependencies]` / `[dev-dependencies]` / `[build-dependencies]` — optionally under `[workspace.…]` or `[target.<cfg>.…]`, optionally one segment deeper for one crate (`[dependencies.serde]`) | the bare string, or the inline table's `version` |
| `npm` | the dep's key inside a **top-level** dependencies object of `package.json` | the version string |
| `custom.regex` / `regex` | the `KEY=` line under a `# renovate: … depName=<dep>` hint (blank lines and one `# noforward` may sit between) | the value after `=` |
| `custom.regex` / `regex` over `CMakeLists.txt` / `*.cmake` | a match of one of the shared preset's own CMake `matchStrings` whose `depName` is the dep ([CMake dependencies](#cmake-dependencies)) | the `currentValue` that match captured |

The Gradle wrapper reader refuses duplicate or malformed properties and a
`distributionSha256Sum`: a new archive invalidates that checksum. It edits only
`gradle-wrapper.properties`. The three wrapper files currently tracked by the
consumer family have no wrapper JAR or `gradlew` script to synchronize; adding
either companion requires extending this update path and its tests first.

The `gradle` reader refuses a version held in a variable or a `$` template (the site has no
value), and any other file the gradle manager reports, such as a version catalog, by name
(`gradle:not-a-build-script`). Its audit tokenizes the script
([`renovate_gradle.py`](../linux/scripts/renovate_gradle.py)) instead of reusing the
locator's line patterns.

The three "what counts" columns that read oddly are the ones that were wrong.
A `uses:` is not a step's just because the line spells `uses:` — a `with:` input
named `uses`, and a `uses:` printed inside a `run: |` block, were both being
rewritten. A cargo table is not a dependency table just because its last
segment is `dependencies` — `[package.metadata.dependencies]` was read as one.
And an npm key is not a dependency because the object above it is called
`dependencies` — the finder popped its object stack on every `]` without ever
pushing on `[`, so it could not say which object a key was in at all. All three
now parse the document rather than the line.

Five properties follow, and
[`linux/scripts/tests/test-renovate-local.sh`](../linux/scripts/tests/test-renovate-local.sh)
holds a fixture for each:

1. **The located line names the dep in that manager's syntax.** A comment
   declares nothing. `http` is not `http_parser`, `torch` is not `torchvision`,
   `actions/checkout` is not `actions/checkout-extra`, and a `"onnxruntime"`
   sitting in `[project] keywords` is not a pin — that last one was a real false
   positive, found by running the locator over OrchestrANT's own
   `pyproject.toml`, and it is why `pep621` reads the TOML table first.
2. **Exactly one line, or a refusal.** Zero matches is a refusal too, never a
   fallback to searching. So is a declaration written in a form the locator
   cannot read: a pubspec spelling `http` as a `hosted:` map with the version
   nested under it used to have its `dependency_overrides` entry rewritten
   instead — the report's dependency, the wrong declaration of it. A line
   carrying no value now refuses the whole group and prints `(no value)` beside
   its line number.
3. **The value is confirmed on that line before anything is written.** A
   declaration carrying something the report did not predict means something
   moved, and the run says so instead of guessing:
   `'http' is declared at line(s) 3:2.0.0, and none of them carries the reported
   current value 1.1.0 -- something moved, so nothing is written`.
4. **Idempotence is structural.** Re-applying the same report re-reads the file,
   finds the dep's own line already at the new value, and prints `already
   applied`. There is no "did we do this already" memory to get out of step.
   For that to hold, a line that states no version **here** must not count as a
   declaration: `clap = { workspace = true }` in a member's `[dependencies]`
   delegates to `[workspace.dependencies]`, and counting it made the second
   `--apply` over OmniAccelerANT's own `Cargo.toml` refuse — the workspace table
   was at the new value, the inheriting line carried nothing, and the two
   disagreed forever. A path or git dependency is skipped for the same reason.
5. **`--dry-run` prints the file, the line NUMBER and both texts**, so the plan
   is reviewable without opening the file:

   ```
   file edit(s) -- <file>:<line>, then that line before and after:
     pubspec.yaml:3  http  1.1.0 -> 1.6.0
       -   http: 1.1.0
       +   http: 1.6.0
   ```

### When several lines declare the same dependency

A report row describes **one** pin. Renovate emits one row per occurrence, so
the planner groups rows by *(file, dep, old, new)* and hands the locator the
count. Then:

* **counts agree** — every located line carries the same old value and receives
  the same new one, so the rewrite is identical under any assignment of rows to
  lines. There is nothing left to guess, and all of them are written. This is
  the ordinary case for a workflow that uses `actions/upload-artifact@v7.0.1` in
  two steps, which
  `.github/workflows/dart_on_native_linux.yml` in OmniAccelerANT did (split
  into `linux-x64.yml` and `linux-arm64.yml` on 2026-09-24).
* **counts disagree** — one reported update, two pins in the file. Which line
  the row means is not knowable, so **nothing is written** and both line numbers
  are printed.

## The edit is audited by a real parser

Everything above is about finding the right line. This section is about not
having to be right.

Five waves of adversarial fixtures were run against
[`renovate_locator.py`](../linux/scripts/renovate_locator.py). Each closed the
cases it found; each was followed by a wave that found new ones. The last three,
all measured on 2026-09-10, all legal syntax, all writing the **wrong**
declaration at rc 0:

* a YAML **anchor** on the dependencies key. `dependencies: &deps` puts a value
  after the colon, so a line-level reader never opens the mapping under it —
  the whole section disappears from its view, `dependency_overrides` becomes the
  only `pub` section it can see, and that entry is what `--apply` rewrote.
* a UTF-8 **BOM** before the first TOML table header. The BOM defeats the
  `[project]` match, so the table the reader thinks it is in is the one *before*
  it, and the `[dependency-groups]` entry is what got written.
* the block scalar header spelled **`|2-`**. YAML 1.2 permits the indentation
  indicator on either side of the chomping indicator, `|-2` was recognised and
  `|2-` was not, so the body of a `run:` block was read as document structure
  and a workflow that was merely being *printed* had its `uses:` rewritten.

The pattern is the point. A hand-rolled parser for YAML, TOML and JSON cannot be
emptied of edge cases by iteration, and a sixth wave would have found a seventh.
So the guarantee changed **kind** rather than getting another patch.

### The invariant

[`renovate_audit.py`](../linux/scripts/renovate_audit.py) reads what the file
**means**, with the parser the ecosystem itself uses — PyYAML for YAML, the
standard library's `tomllib` for TOML, `json` for JSON — and it does this twice:

1. **before** the edit, to work out which *paths* in the parsed document declare
   the reported dependency at the reported old value, and what each of them must
   read afterwards;
2. **after** the edit, over the bytes read back **off disk**;

and then it diffs the two structures. What is allowed is exactly this:

> One leaf per reported update differs. Each is at a path that declares the
> reported dependency. Each goes from the reported old value to the reported new
> one. Nothing else in the document differs — no key added, none removed, no
> second value moved, and the file still parses.

Anything else is a refusal. After a write, a refusal puts **every** file of the
run back to the bytes it had and exits non-zero.

The paths come from the parse and **never** from the locator. That is the whole
point: the check does not verify that the locator was consistent with itself, it
audits the result against an independent reading of the same file. A locator
that picks the wrong line writes a change at a path the audit did not sanction,
and is caught for that alone — whatever the reason it went wrong, including
reasons nobody has thought of yet.

The comparison is of the **parsed structure**, not of text. PyYAML discards
comments and formatting, so a textual comparison is not available — and is not
wanted. "The meaning changed in exactly one place" is the invariant that
matters, and it is the one being checked.

### Where it fires, and what each refusal costs

| When | What it sees | What it does |
|---|---|---|
| planning a group | the file as it stands | `SKIP` with the reason; the run's other files still apply, `--dry-run` prints it, rc **2** |
| the pre-flight | every group of one file together, **and** the text the write would produce | rc **1**, nothing written in any file |
| after the write | the file read back off disk | every file of the run put back, rc **1** |

The first row is why one awkward manifest does not block a whole update run — and
why it is rc 2 rather than 0; see [the mechanics of a
refusal](#the-mechanics-of-a-refusal). The third is the one the safety rests on:
a file *is* briefly written before it is audited, and the window is closed by
`os.replace` (so the file is always the old bytes or the new ones, never a
prefix) plus the copy `renovate-local.sh` already takes beside every target
before the first write.

The second row now runs the third row's check too, over the text the write
*would* produce. `verify` predicts, `edit` proves — deliberately two readings
rather than one, because a simulation proves a string and only reading the file
back proves the **file**. In normal operation the prediction means a bad edit is
refused before a byte moves; the read-back stays as the check that does not
trust the write.

### Four decisions, argued

**A manifest that does not parse before the edit is not touched.** It cannot be
audited, and writing a value into a file whose meaning cannot be read is
precisely what the five waves kept doing. The refusal names the parser and what
it objected to.

**A leading BOM is stripped, on both sides.** `tomllib` and `json` reject one
outright, so keeping it would refuse every manifest a Windows editor has saved.
It is an artefact of the byte stream rather than a member of any of these
grammars, and no construct can span it, so removing it cannot move a value —
and removing it identically before and after keeps the diff honest.

**Anchors and aliases are counted by path, not by node.** An alias makes one
YAML node reachable at several paths, and a text edit cannot change it at one of
them without changing it at all of them. So an aliased declaration reads as more
than one changed leaf and the run refuses, rather than reporting a blast radius
of one line when the real one is two. That is the conservative reading and it is
the true one.

**`requirements.txt` gets a parser of its own**, because there is no standard
one and a line-level check for this format alone would be the exception that
eats the rule. It is small and deliberately not line-shaped: comments and blanks
are dropped, pip's backslash continuations are joined, and each requirement is
split into name, extras, specifier, options and marker. Splitting is what makes
the diff mean something — rewriting the version moves the `spec` field and
nothing else, so a write that also disturbed a marker or a `--hash` shows up as
a second changed leaf.

**A pin carrying `--hash` digests is refused by name.** `pip-compile
--generate-hashes` writes `ruff==0.9.0 \` and a `--hash=sha256:…` continuation
that pip joins straight back on. Splitting those digests out of the specifier is
what lets this tool *see* them, and what it does when it sees them is **refuse**:
the digests describe the artefacts of the release being replaced, nothing here
recomputes them — that is `pip-compile`'s job, and this tool knows no lock
command for a requirements file — and pip does not fall back to an unverified
download, so a version moved on its own leaves a file nobody can install from.
That is the same verdict [lockfiles are part of the
job](#lockfiles-are-part-of-the-job) reaches about an edited manifest beside a
stale lock.

Until 2026-09-10 that decision was argued here and **reachable by nothing.** The
locator read `ruff==0.9.0 \` as the value `==0.9.0 \`, which matched no reported
current value, so such a file was refused one step earlier and with the wrong
reason — *"something moved, so nothing is written"*, about a pin that had not
moved. The locator now drops pip's trailing continuation `\` before reading the
specifier (the continuation carries only options; the audit's parser joins it
back the way pip does), the pin is located, and the refusal is the true one:

```
pip_requirements  requirements.txt  ruff  ==0.9.0 -> ==0.16.6  -- [0].spec
declares 'ruff', and this requirement is pinned by digest
(--hash=sha256:abc), and those digests describe the release being replaced.
Nothing here recomputes them -- re-run pip-compile -- and pip rejects a
requirements file whose hashes do not match, so the version is not moved on
its own
```

**Owner exception (recorded in CHANGELOG.md).** `linux/scripts/06-packaging/flet-build.requirements.txt` is the one requirements lock the sweep re-locks. `docs/scripts/flet_lock.py` runs `uv pip compile --generate-hashes --universal --python-version 3.14 --no-header --no-annotate` on `flet-cli==FLET_BUILD_VERSION`. It uses only the uv that `FLET_LOCK_UV_VERSION` pins (0.13.7), and it writes the lock only when the result verifies. Every other requirements file keeps the rule.

### What this costs

**PyYAML is now required** to write a YAML manifest — a workflow, a pubspec, a
pre-commit config — and to read back a YAML lockfile (`pnpm-lock.yaml`). Without
it each such update is refused by name ("PyYAML is not installed for this
python"): the run still applies its other files and exits 2 (a `pnpm-lock.yaml`
refresh is refused in the pre-flight, rc 1). There is no fallback,
because the only available fallback is the line-level reading this section
exists to stop resting on. TOML and JSON need nothing that is not in the
standard library.

### The proof

[`test-renovate-audit.sh`](../linux/scripts/tests/test-renovate-audit.sh)
carries the three cases above and, for each, asserts **two** things: that the
run refused, and that the locator *alone* still picks the wrong line. A fixture
that went green because the locator quietly started getting it right would prove
nothing about this guarantee, so `_locator_says` runs the locator by itself and
the expected wrong answer is written down.

The post-write half is proved where it can only be proved — by being wrong on
purpose. A plan file naming the wrong line is handed straight to the apply half:
every pre-flight passes (the file declares the dependency exactly once), the
edit *is* written, and the audit catches where it landed and puts the file back.
The same plan aimed at the right line still applies, so the check is not merely
refusing everything.

One case is not a fixture at all but a defect this found. `newValue` arrives
from the report, which is JSON another program wrote, and it goes into the file
as text: a value carrying a `"` closes the JSON string it lands in and opens a
second key. Nothing that reads the file *as it stands* can see that. The audit
reads the file as it *ends*, sees a path that was not there before
(`dependencies.evil`), and undoes the run.

## The mechanics of a refusal

Everything above is about *deciding* to refuse. This section is about what a
refusal then costs, and every item in it is a defect measured on **2026-09-10**
against a tool whose decisions were already right. They share a shape: the run
printed the correct thing and then behaved as though it had not.

### What a caller branches on

**A refusal used to exit 0.** A `pubspec.yaml` whose `dependencies:` key carries
a YAML anchor, as the only update in the report, printed the refusal in full and
exited **0** — byte-identical, to anything reading `$?`, to a repository with
nothing behind. Every plan-time refusal landed in that class: the locator would
not place the value, the parser would not sanction the edit, the repo's own
config sent the update to a human. Those are
all the same fact — *the report named an update and this run did not write it* —
and it is not the same fact as *there was nothing to write*.

So `renovate-local.sh` has three codes for a run that finished, and 128+n for one
that was stopped. They answer different questions:

| rc | What it means | The tree | What to do |
|---|---|---|---|
| **0** | every reported update is now at its new value, or already was | consistent, and up to date | review and stage |
| **2** | the run completed, but at least one reported update was **not** applied | consistent — everything else applied | a human applies the rest; the list is in the output |
| **1** | the run could not complete | where it started: nothing written, or everything written — manifests, lockfiles **and gitlinks** — was put back | fix the cause and re-run |
| **130 / 143 / 129 / 141** | SIGINT / SIGTERM / SIGHUP / SIGPIPE | put back first — see below | re-run when ready |

Two is the family's "the tool could not do its job" (`docs/code-quality-tooling.md`,
*"Exit 2 is never a pass"*). One stays what it was, because *the run aborted* and
*the run refused one update of five* are different facts with different
consequences — and a caller that treats them alike will retry the wrong one.

rc **1** also covers one case that is not the current run's fault: an *earlier*
`--apply` over the same checkout was killed before it could finish or undo
itself, so this run refuses to read a tree that may be half-applied. See [a kill
cannot be trapped, so it is declared
instead](#a-kill-cannot-be-trapped-so-it-is-declared-instead).

Three consequences worth stating plainly:

* **Partial success is not success.** A run that applies nine of ten exits 2. rc
  0 from `--apply` is a promise about *every* update the report named.
* **`--dry-run` exits what `--apply` will exit** for every verdict a *plan* can
  reach. There is exactly one class where the two differ, it is the class no
  plan can predict, and it is [pinned by a case rather than
  claimed](#what-a-dry-run-cannot-promise).
* **"already applied" is not a refusal.** A second `--apply` over the same
  report reports `DONE` and exits 0. Nothing was behind.

### The dry run predicts the write

`print_dry_run` claimed to show *"the exact writes this would make, and nothing
else"*, and did not run the post-write audit. Measured: a report whose `newValue`
carried a `"` printed a clean plan at rc 0 under `--dry-run`, and `--apply` then
refused it after the write. The plan a reviewer approved was not the plan.

The pre-flight now runs that audit too, over the text the write *would* produce,
without writing it. Both invocations give the same exit code and the same
sentence. `verify` predicts; `edit` still proves — see the table under [where it
fires](#where-it-fires-and-what-each-refusal-costs) for why both are kept.

### A key written twice

`http: 1.1.0` twice in one `dependencies:` mapping is legal YAML and resolves
last-wins. A line reader resolves it last-wins too — so the locator and PyYAML
**agreed**, the edit landed on the winner, the audit sanctioned it, and the file
was left declaring one dependency at two different values at rc 0.

The asymmetry is what proved it an oversight rather than a policy: a plan aimed
at the *shadowed* copy was already caught, because the winner never moves. So a
repeated key is refused, in every format that lets one be written: PyYAML is
driven through a loader that raises on one, `json` through an object hook that
does the same, and `tomllib` already refuses. A manifest that says two things
about one dependency is not one this tool edits.

### An audit that raises defeats the rollback

The audit is what *triggers* the rollback, so an audit that dies takes the
rollback with it. Measured: a `newValue` nesting 1200 arrays — which `json`
parses without complaint — made the recursive walk that compares the two
documents hit python's recursion limit, and the `RecursionError` travelled out of
the audit, past `_put_back()`, and left the hostile write on disk at rc 1.

Two fixes, because either alone would leave the hole:

* the walk is **iterative** and bounded by a declared depth as well as a declared
  path count, so a deep document is a *refusal* with a reason rather than an
  exception;
* **any** exception from the audit now takes the same road an audit *failure*
  does — every file back, and a message naming what raised. The rollback does not
  rest on the auditor being correct, because resting on that is the thing the
  auditor was written to replace.

### A signal is not a clean exit

`refresh_locks` is where a real `cargo update` or `npm install` spends minutes,
and it is the worst possible moment to stop: the manifests are written and a
lockfile is half-written. Measured, at exactly that point:

| Signal | rc | What was left |
|---|---|---|
| SIGINT (Ctrl-C) | **0**, printing *"Nothing is staged or committed"* | manifest written, lock half-written, copies deleted |
| SIGTERM (a CI cancel) | 143 | the same |
| SIGHUP | 129 | the same |
| SIGPIPE (`\| head`, `\| less` then q) | **not trapped at all** | fatal by default: the run died at whatever byte it had reached |

All four are now trapped, run the same undo a failed lock tool gets, and exit
the conventional 128+n. And the copies beside the run are deleted only when the
run **settled** — every file written and its locks refreshed, or every file
proven put back one by one. `RESTORE_FAILED is empty` was not that test: it is
also empty when no restore was ever attempted, which is precisely the state a
signal left behind while `cleanup()` deleted the only copies there were.

**SIGPIPE is the one a human actually sends,** and it was the one left out.
`renovate-local.sh --apply … | head -n 9` closes the pipe as soon as head has
its nine lines; the next `printf` then kills the run outright. Measured at three
cut points on the same fixture — at 3 and 6 lines nothing had been written yet
but a directory of copies was stranded in `TMPDIR`; at 9 the manifest was at its
new value with the lockfile never refreshed. Exactly the half-applied tree the
rest of this section exists to prevent, reached by typing `| head`.

Worse, the *caller* could not see it. In a pipeline `$?` is head's status, which
is 0 — so a killed run reads as a passing one unless `set -o pipefail` is on.
(This cost the owner two repositories out of a scan in one day.) Trapping the
signal is what makes the rc reachable at all: with the trap, the run undoes its
writes and exits non-zero — **141**, or **1** when bash's own write fails on the
dead pipe before the trap runs (a race; `(X13)` accepts either and pins the
tree) — and `pipefail` surfaces it.

One detail the trap has to get right: after SIGPIPE, stdout is a pipe nobody is
reading, so every line of the undo report would go nowhere. `on_signal` moves to
**stderr** for that signal alone — which `| head` leaves open — so the person who
typed the pipe still learns what was put back.

One limit, found while writing the fixture and worth knowing rather than
papering over: **a run started in the background with `&` cannot trap SIGINT at
all.** POSIX requires an asynchronous command to be given `SIGINT` and `SIGQUIT`
ignored, and a shell cannot trap a signal that was ignored on entry — so a
backgrounded `--apply` simply keeps going, which is what "ignored" means. SIGTERM
and SIGHUP are unaffected, and a CI cancel sends SIGTERM. The suite restores the
two dispositions before launching, so what it measures is the Ctrl-C a person
actually types rather than its own launcher.

### Putting back means the times too

`renovate_planner.py edit` restored the bytes and the mode of a rolled-back file
and stamped it with *now*. The preservation anyone saw through
`renovate-local.sh` came from that script's own `cp -p` copies, one layer up — so
the guarantee was not where the contract is written. A manifest carrying a fresh
mtime is a change to every timestamp-driven tool downstream (make, ninja, cargo,
a watcher) over an edit that was undone. The planner now restores the times as
well, and a case drives the planner *alone* to pin it there.

### The proof, and that it can fail

Two suites carry these:
[`test-renovate-exit.sh`](../linux/scripts/tests/test-renovate-exit.sh) for the
exit codes, the signals, the rollback across both halves and the marker a kill
leaves behind,
[`test-renovate-audit.sh`](../linux/scripts/tests/test-renovate-audit.sh) for the
duplicate key, the raising audit, the dry-run prediction and the mtime.

Each guarantee also has an entry in the [mutation
gate](code-quality-tooling.md#the-mutation-gate-mutations) that neuters it — the
exit code set back to 0, the traps removed (SIGPIPE among them), the gitlink
snapshot skipped, the settle moved back between the two halves, the marker never
written, the refusal that reads it deleted, the duplicate-key raise removed, the
`os.utime` dropped — and the manifest records that its suite then goes red. All
fifteen were re-run after this wave and every one bites. A test that passes with
its fix removed is the failure this repository keeps finding, and none of these
is one.

## Nothing outside the checkout

The report is JSON that another program wrote, and its `packageFile` is a path.
Nothing used to check that the path stayed in the repository being applied to.
Measured 2026-09-10: a report whose `packageFile` was **absolute** made `--apply`
rewrite a file outside the checkout and exit **0**; a `../` path did the same.

So every path is resolved against the target root, and one that does not land
inside it ends the run:

```
the report names '/tmp/elsewhere/pubspec.yaml', which is not a file inside
/home/me/repo; nothing written
```

Both sides are resolved with `realpath`, which makes `..`, an absolute path and
a symlink pointing out of the tree one question with one answer — and makes a
symlinked manifest inside the tree resolve to the real file, so the link is not
replaced by a copy. The check sits where a path **enters** the module — once
over the report, once over the plan file — rather than at each use, because a
check at each use is a check somebody eventually forgets.

## All of it, or none of it

A run that writes half of what it planned is worse than one that writes nothing,
and there were five ways to get one. All five were measured on 2026-09-10, and
all five are closed — the first three below, then [the gitlink
half](#the-gitlink-half-is-part-of-the-unit) and [SIGPIPE](#a-signal-is-not-a-clean-exit):

* **A truncating write.** `open(path, "w")` truncates before it writes, so an
  error in between leaves *no* manifest. Each file is now written to a temp file
  in its own directory and `os.replace`d onto the target: the file is the old
  bytes or the new ones, never a prefix of either. The mode is carried over
  (`mkstemp` creates `0600`). This is also why a manifest whose **directory**
  cannot be written is refused rather than written in place.
* **A plan that walks its files.** Two files in one plan, the second read-only:
  the first was rewritten and the user got a `PermissionError` traceback. Every
  target of the plan is now re-read, contained and proven writable — the file
  opened for update, the directory given a temp file — before the first byte
  goes anywhere. `--dry-run` runs that same pre-flight, so it *predicts* the
  refusal instead of printing a clean plan for a run that would half-apply.
* **A lock tool that fails.** The pre-flight proves the tool **exists**; it
  cannot prove the tool will succeed. A `cargo` that exited 1 left two manifests
  rewritten and one lockfile half-refreshed. The manifest half is now one unit:
  every file it is about to write is copied aside first, and a lock tool that
  fails puts **all** of them back — manifests and lockfiles — and exits
  non-zero. There is no switch to keep the edits, for the same reason there is
  no switch to tolerate a stale lock.

### The gitlink half is part of the unit

Running the manifest half **first** was supposed to make an undone run leave the
whole tree where it started. It did not, and the reason is one line: `apply_files`
ended by *settling* — declaring the tree the good copy and releasing the copies
beside it — and settling happened one line before `apply_submodules` began.

So the two halves were ordered such that the first threw away its safety net
before the second ran. Measured on 2026-09-10, on a superproject with a manifest
and a branch-tracking submodule whose remote was unreachable:

```
rc 1
pubspec.yaml   http: 1.6.0     <- written
git status     M pubspec.yaml
backup copies  gone
```

rc 1 is documented as *the tree is where it started*. It was not.

Two things were missing, and both are now there:

* **A gitlink was never snapshotted.** The undo walks the list of copied files,
  which holds manifests and lockfiles only — so a signal during the submodule
  half undid *nothing at all*, while the header, the docs and the report all
  promised otherwise. Each submodule the run would move now has its position
  recorded before anything is written: the commit **and** the ref it is attached
  to. Both matter, because checking out the exact target commit leaves a submodule
  **detached** at the new tip, so restoring the sha alone hands a branch checkout
  back as a detached one. Putting it back is `git -C <path> checkout <ref-or-sha>`,
  and the result is read back and compared — a checkout that reports success and
  leaves `HEAD` elsewhere is exactly what this half exists to catch.
* **One snapshot, one settle, across both halves.** `run_apply` takes the
  snapshot before either half writes and settles only after both have finished.
  A failure or a signal anywhere between them puts back everything: manifests,
  lockfiles, gitlinks.

Moving several submodules is itself **not atomic** — one failed initialization,
fetch or checkout can leave earlier ones moved. That is why the failure takes the
same undo path as every other write. A newly initialized checkout goes back to
its prior uninitialized state on failure. Before applying, the driver also saves
the parent repository's complete local Git config as `PARENT_CONFIG` in the
rollback backup. Git initialization can rewrite this file before creating the
child's `.git`. Rollback copies the original config back and compares the bytes,
preserving comments, layout and pre-existing settings even when initialization
fails at that point. The old bare `--remote` command printed
`not initialized` and exited 0 without touching it (measured); the current
`--apply` initializes it instead.

### A copy nobody can place is not a backup

The copies beside a run are named `0`, `1`, `2` — `restore_targets` indexes them
by position. That is fine while the process is alive and holds the list. It is
useless once it is not: after a kill, the directory held files literally called
`0` and `1`, and the only record of where either belonged had died with the
process.

So the mapping is written to disk as each copy is taken, in a `MANIFEST` beside
them, and it is written for a human rather than for the script:

```
renovate-local.sh kept these copies of the ORIGINAL bytes.
checkout: /home/me/repo
put one back by hand with: cp -p /tmp/tmp.XXXX/<n> /home/me/repo/<path>

<n>	<path>
0	Cargo.toml
1	Cargo.lock
```

### A kill cannot be trapped, so it is declared instead

SIGINT, SIGTERM, SIGHUP and SIGPIPE can all be trapped, and are. **SIGKILL
cannot be** — nor can an OOM kill, nor a power cut. For those, "fully applied or
exactly as it started" is not a promise anything can keep.

What *was* wrong is what happened next. Measured: a run killed mid-refresh left
`Cargo.toml` at its new value beside a `Cargo.lock` that was never refreshed —
and the **next** run over the same report exited **0**, reporting `already
applied — the dependency's own line is at the new value`. The wreckage rendered
as good news, which is the one outcome worse than the wreckage.

So before the first byte is written, the run drops a marker in the checkout's own
git directory (`.git/renovate-local-inflight`) naming everything it is about to
touch, and deletes it when the run settles or is proven put back. It lives in
`.git` deliberately: per-checkout, surviving the process, impossible to commit by
accident, and found by the next run whatever `TMPDIR` that run was given.

Every subsequent run — `--report` included, because a report over a half-applied
tree is exactly the misleading answer above — reads that marker first and
**refuses**, at rc 1, printing what the dead run was doing and the way out:

```
REFUSING to run: an earlier --apply over this checkout was KILLED before
it could either finish or undo itself, so this tree may be HALF-APPLIED
...
Put the tree right, THEN delete the marker:
  git -C /home/me/repo status                          # see what moved
  git -C /home/me/repo checkout -- <path>...           # a tracked file back
  git -C /home/me/repo submodule update -- <path>...   # a gitlink back
  rm /home/me/repo/.git/renovate-local-inflight
```

The advice is deliberately **git-based** rather than pointing only at the copies:
`git checkout --` works from the repository itself, so it still works if the
copies in `TMPDIR` have since been cleaned away.

There is deliberately **no flag that clears the marker**. A switch to carry on
over a known half-applied tree is the tolerated failure this whole section exists
to refuse; deleting one named file is a decision a human makes, and it is theirs
either way — put the tree back first, or keep what is there having reviewed it.

One marker survives on purpose: a rollback that got **stuck**, where a file
genuinely would not go back. That tree really is not where it started, so the
next run really should refuse.

### What a dry run cannot promise

`--dry-run` exits what `--apply` will exit for every verdict a *plan* can reach —
the locator would not place a value, the parser will not sanction the edit, a
path is unwritable, a lockfile is ambiguous, a lock tool is missing, the repo's
own config sends an update to a human, or a submodule has no readable remote
default branch. A `branch =` override cannot exclude a direct submodule, and a
missing checkout is planned without cloning it.

They differ on exactly one class, and it is worth naming rather than hiding:
**a tool the pre-flight proved present, which then fails when it runs.** A
`cargo` that exits 1, or a submodule initialization, fetch or checkout that
fails after its remote target was resolved. In that case, `--dry-run` can exit 0
and `--apply` exits 1.

No plan can predict those without *running* the tool, and running it is the write
`--dry-run` exists not to do. So the promise `--dry-run` makes is not "the same
number"; it is **the same tree**:

> whichever of the two you ran, the checkout is untouched.

That is the property a reviewer actually needs, and it is what makes the
differing code safe — rc 1 there means the run met a failure and put everything
back, which is what rc 1 means everywhere else. `(X15)` in
[`test-renovate-exit.sh`](../linux/scripts/tests/test-renovate-exit.sh) runs both
over identical fixtures and asserts that each leaves its manifest and its gitlink
(commit and ref) exactly where it started, so the class cannot quietly grow to
include one where they do not.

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
cargo, npm, pub and uv all keep one at the workspace root. Measured 2026-09-11 on
a cargo workspace: `crates/foo/Cargo.toml` rewritten `=1.0.100 -> =1.0.200`, the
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
move. Until 2026-09-11 it counted the no-op as "the declaration the report named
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

**Owner rule 2026-10-07 ("bleeding edge"): every lockfile moves to the newest
release its manifest allows**, not only the entries an edit touches. The shared
preset ([`default.json`](../default.json)) turns Renovate's
`lockFileMaintenance` on. Before that, this drift showed up in no report. On
2026-10-07 WebDavClient's `uv.lock` was 41 packages behind, DocumANTation's 19
and OmniAccelerANT's `pubspec.lock` 17, while every manager called those repos up
to date. Each of those releases fell inside the manifest's range, so no manifest
line was behind.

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
Proven 2026-11-15 on a Pi 5: OrchestrANT with `tomli-w` added locked in 849 s, and the lock moved by
that package alone. Keep a volume as `UV_CACHE_DIR`: the PyTorch checkout fills about 11 GB.
`test-uv-lock-in-image.sh` covers the refusals and the order. CON272.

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

Each command and its output were measured on 2026-10-08 against a lock held back on
purpose:

| Tool | Dry run | What is counted |
|---|---|---|
| cargo 1.96.0 | `cargo update --dry-run` | `Updating`/`Adding`/`Removing`/`Downgrading <crate> v…` lines, only after `not updating lockfile due to dry run` |
| uv 0.9.18 | `uv lock --upgrade --dry-run` | `Update`/`Add`/`Remove <pkg> v…` lines, only after `Resolved N packages` |
| dart / flutter (Dart 3.13.3) | `dart pub upgrade --dry-run` / `flutter pub upgrade --dry-run` | its own `Would change N dependencies.`; `No dependencies would change.` is 0 |
| npm 9.2.0 | none | `npm update --package-lock-only --dry-run` said `up to date` while the real run moved `debug` 4.1.0 to 4.4.3; `npm outdated` reads `node_modules`, not the lock |
| poetry 2.5.1 | none | `poetry update --lock --dry-run` prints no changes; without `--lock` it diffs the virtualenv |
| pdm 2.29.2 | none | `pdm update --dry-run` lists what it would install into the environment, not the lock change |
| pnpm | none | not measured: no dry run is known for `pnpm update` |

On 2026-11-03 GitHub code search found no tracked `yarn.lock`, `pnpm-lock.yaml`,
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
(M1 to M16, the dry-run outputs replayed verbatim by stubs) and an end-to-end run on 2026-10-07. `renovate-local.sh` ran with real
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

The owner directive of 2026-10-26 makes each direct `.gitmodules` entry part of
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
Observed on 2026-09-09:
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

`--ignore-cr-at-eol` is only half of that separation, and until 2026-09-10 the
missing half made `--apply` refuse in **five of seven** family repos over a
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

Moved out of `AGENTS.md` on 2026-09-15 (owner decision D10), unedited except for this heading, the relative links, the ONNX Runtime and Vulkan/llama.cpp notes added on 2026-09-23 and later corrections. The RULES stayed there; this is the reference behind them.

**Single source of truth: `linux/scripts/01-core/versions.env`.** Update it first.

**Renovate detects, this script finishes.** Every `# renovate:`-annotated key in `versions.env` and `tool-pins.env` is reported by Renovate's customManager (locally `renovate-local.sh --managers custom.regex`), and that same CLI's `--apply` writes the self-contained keys its file-scoped allowlist clears. `bump_versions.py` shrinks to the part no datasource can do: the paired `*_SHA256`/`*_COMMIT` refresh, the keys with no feed, the two registry digests, and the SLAVED PROTOC derivation. What is annotated and what is not (with reasons): [`docs/dependency-updates.md`](dependency-updates.md#what-is-still-not-annotated-and-why).

**Automated sweep: `python3 docs/scripts/bump_versions.py`** (report), `--write` (safe tier), `--write-all` (report tier + paired checksum extras — extras MUST be applied together with the version, see the CUDA-hash incident note in the script). `--only KEY[,KEY]` limits `--write` to those safe keys, for a bump of one tool. With `--write-all` it may also name report keys, so one report key moves without the tier's other lookups. Three tiers: SAFE / REPORT / MANUAL, plus a self-audit for unclassified keys — a key counts as classified when it is in a tier, carries a `# renovate:` annotation, or matches the non-version filter.

`bump_fetch.py` keeps checksum fallbacks limited to expected failures: an unavailable sums file advances to the next candidate, and an unavailable or invalid-JSON release digest response falls back to hashing the asset. Unexpected Python errors propagate; they must not look like missing metadata or start a large fallback download.

**`--audit-unclassified`** is that self-audit as a gate, offline (since 2026-10-09). Every key in either pin file must be one of these, or the audit fails and names it:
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

**`bump:hold` marker:** a comment line containing `bump:hold <reason>` directly above a `KEY=` in versions.env blocks every `bump_versions.py` write for that key (reported as `HELD`); Renovate's `--apply` does not read the marker and is kept off a held key only by `.github/renovate.json`'s approval rule. Use it for pins that are **slaved to another project's internals**, not independent software — e.g. `PROTOC_VERSION`/`PROTOBUF_VERSION` must match LiteRT-LM's internal `protobuf.cmake` pin (auto-bumping protoc to latest shipped gencode its runtime `#error`s on, 2026-08-03). Re-derive held keys manually when their master pin moves.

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
   See [the script pin checks](code-quality-tooling.md#version-arg-consistency-arg-consistency).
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

ONNX Runtime bump note (2026-09-23, 2026-10-13): five things follow `ONNXRUNTIME_VERSION`.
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
  ORT's `include/onnxruntime/core/session` with GCC and clang, as CON95 did.

Vulkan and llama.cpp coupled pins (2026-09-23): `bump_versions.py` `spec_vulkan`
moves `VULKAN_SDK_SHA256` with `VULKAN_VERSION`, and a `VULKAN_VERSION` bump also
recompiles the rocm lane's FFmpeg against the new headers. The Windows loader layers
download LunarG's Runtime Components zips. Not every SDK point release ships them
(1.4.363.1 has none). So they follow their own pin, `VULKAN_RT_WINDOWS_VERSION`. It is
the newest release in LunarG's `windows.json`, at or below `VULKAN_VERSION`, whose x64
and ARM64 zips both exist. Both zip digests move with it. LunarG's published digest
comes first; the hash of the downloaded zip is the fallback.
`spec_llama_cpp_hip` picks the newest build that publishes both a win-cpu and a
win-vulkan zip (ggml-hip builds from that tag's source since 2026-10-07) and refreshes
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

GPU constraints: when bumping CUDA/ROCm/MIGraphX, verify driver requirements and that `UBUNTU_CODENAME` in `linux/scripts/01-core/versions.env` matches a supported Ubuntu codename (the ARG is declared in `Dockerfile.nvidia` and `Dockerfile.media`; `Dockerfile.amd` hardcodes its ROCm repo paths) (default `resolute`/26.04). ROCm 10.x (10.1 since 2026-10-07) uses AMD's TheRock distribution (`stable.repo.amd.com`) with deb822 `.sources` format; MIGraphX is in a separate repo path under `/rocm/migraphx/packages/ubuntu2604/`. Package names are `amdrocm-*` prefixed and carry the release (`amdrocm-core-dev10.1`; MIGraphX is `amdrocm10-migraphx` since 10.1), so a ROCm bump moves `ROCM_VERSION` and `MIGRAPHX_VERSION` together, and a release `rocm_packages` in `setup-rocm-repo.sh` does not know needs its MIGraphX name added there first ([`linux-accelerator-images.md`](linux-accelerator-images.md#the-rocm-release-is-in-every-package-name)).

## The sweep rides the Renovate call

Since 2026-11-05 a hub run of `renovate-local.sh` ends in `bump_versions.py`: the report runs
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
| `LITECORE_VERSION` | the archive LiteRT main's Samsung vendor SDK fetches (`ci/tools/python/vendor_sdk/samsung/setup.py`) | `LITECORE_SHA256` |
| `QNN_SDK_VERSION` | the Community zip LiteRT main's `third_party/qairt/workspace.bzl` fetches, refused unless the software center serves it | `QNN_SDK_ZIP_SHA256` |

Following LiteRT main means "the newest the consumer that uses it has validated", not the newest
Samsung or Qualcomm have uploaded (Samsung served v1.2.1 while LiteRT pinned v1.2.0 on
2026-11-05); a hand pin ahead of the oracle is reported as behind until the oracle catches up.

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

`WINDOWS_LTSC` is a report key behind a lock (owner decision 2026-12-07). `spec_windows_ltsc` reports the
newest `ltsc<year>` tag of `windows/servercore` on MCR. Only `--approve WINDOWS_LTSC` writes it, with the new
tag's `WINDOWS_BASE_DIGEST`. `--write-all` never does: every Windows build host must run that release first.
`CUDA_ARCHITECTURES` is a policy list, not a version, so no spec writes it. The report lists it as a lock: the
owner kept it at `75;86;87;89;120` (see the backlog), and only an owner edit of `versions.env` changes it.

## Pins, and why Node is one of them

`RENOVATE_NODE_VERSION` and `RENOVATE_VERSION` live in
[`linux/scripts/01-core/tool-pins.env`](../linux/scripts/01-core/tool-pins.env),
like every other tool this repo bootstraps on demand (in `versions.env` until CON59
moved the host-tool pins out of the image build's inputs, 2026-10-05). Both are marked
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

**Why a lock (historical incident, 2026-10-19).** `npm install -g renovate@44.157.0` failed with `npm ETARGET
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
at a vulnerable version (markdown-it 15.0.2 → 15.0.3, GHSA-gfr2-rv44-r23c and GHSA-vfgh-jcmw-g37q,
2026-10-21). Drop an entry once a Renovate bump depends on the fixed version itself.
The current tracked Renovate release pins fixed markdown-it directly, so its former override is gone.
Renovate 45.19.0 pins glob 14.0.7 itself but minimatch 11.0.9, so minimatch is overridden for its own dependency only
(GHSA-3924-r96c-gp9w). `cacache` takes glob 14.0.7 and `gaxios` rimraf 6.1.4, which lift their glob and minimatch
past GHSA-3g3m-2fjr-6pw4, GHSA-c6wh-w8c3-cv3g and GHSA-g3hv-75wg-m249; `cross-spawn` 7.1.1 (GHSA-w3gc-668g-rf8f) and
`tar` 8.0.3 are global. Two stay: deepmerge 4.3.1 has no patched release (GHSA-gcqx-w48m-w2h4), and bunyan's optional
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
semver needs three numbers. Until 2026-10-07 that hid eight pins, measured with
the list below over that day's tree: `ROCM_VERSION=10.0` (so TheRock 10.1 went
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
  alert, and lock maintenance is what moves it. Measured 2026-11-14 with Renovate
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
ROCm), and their bump rides on that key's. Five were not, and were annotated on
2026-10-07, each hiding a release that day: `X265_VERSION` (bitbucket-tags, 4.2),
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
`RENOVATE_TOKEN` applies to `--platform=github` (measured 2026-09-09 on ANThology:
1 row with neither, 1 row with `RENOVATE_TOKEN`, 5 rows with `GITHUB_COM_TOKEN`).

## Full fidelity, when the report is not enough

`--platform=local` does resolve `extends` (measured 2026-09-09 on 44.71.0; see
[The six things AGENTS.md warned about](#the-six-things-agentsmd-warned-about)),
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

## Nothing else in the repo moved

[`renovate_audit.py`](../linux/scripts/renovate_audit.py) proves **exactly one
value changed in this file**. Until 2026-09-10 nothing proved **and nothing else
in the repo changed** — and an ecosystem updater touches more than the manifest
and its lockfile.

On OmniAccelerANT that day, `dart pub upgrade --major-versions` moved ONE
constraint (`permission_handler ^12.0.1 -> ^13.0.2`), 204 lines of
`pubspec.lock` with it, and **deleted three tracked files** —
`lib/l10n/app_localizations*.dart`, generated outputs whose `.arb` sources had
not changed. Committing that would have removed three translation files under a
message about `permission_handler`.

Provenance, because a number nobody re-measured is how a page goes wrong: the
constraint and the 204 lines are read off `599507a`, the commit that landed the
bump. The three deletions are the **owner's report**, and the commit is
consistent with it — `599507a` touches `pubspec.yaml` and `pubspec.lock` and
nothing else, so the deletion happened in the working tree and was caught before
it was staged. Catching it is what this guard makes automatic.

### What counts as collateral

Not a list of suspect directories. The boundary is **the rollback's own reach**:

* **EXPECTED** — everything the run took a copy of (`BACKUP_PATHS`: every
  manifest it edited and every lockfile a lock job named) plus every gitlink it
  snapshotted (`APPLY_PATHS`).
* **COLLATERAL** — every other path git reports as moved.

Tying the guard to the undo means the two cannot drift apart: a path the tool can
put back is a path it is allowed to have moved, and there is no third category to
keep in step by hand.

**Not collateral: anything `.gitignore` covers.** Those paths cannot reach a
commit — `git add -A` does not stage them — so they cannot be the accident this
guard prevents. `.dart_tool/`, `build/`, `node_modules/` and `target/` are
therefore silent, by the repo's own declaration rather than by a table in the
script. A file that is both ignored and **tracked** is still caught: git reports
a tracked path under its real status whatever `.gitignore` says.

**Silent is not the same as unmentioned.** That argument is about
*committability*, and it says nothing about the human's loss. Measured
2026-09-11: a lock tool deleted an ignored, untracked `secrets.env` with real
content in it, and the run printed that everything had been put back without
ever naming the file. So the ignored paths are listed before the run and again
after it, and any that **vanished** are named — together with the fact that
nothing here can put them back, because no copy of an ignored path is taken. It
is still not a refusal; (K18) pins that it is not silent either.

That listing is `--ignored=traditional -unormal`, which collapses an ignored
*directory* to one entry while still naming an ignored *file* individually. That
is what keeps the second walk affordable, and it is exactly the resolution the
report can honestly claim: a file deleted from **inside** an ignored directory is
not visible to it, and the run says so where it prints the list.

**Ownership is an exact match, not a substring.** `tree_owned` tested
`case " ${BACKUP_PATHS[*]} " in *" $1 "*`, a substring test over a space-joined
list, and git C-quotes a path that needs it — a plain space is enough
(` M "app one/pubspec.yaml"`). Measured 2026-09-11, both directions were wrong at
once on one fixture: the run **refused over its own manifest**, because
`"app one/pubspec.yaml"` never equals the plain path it copied aside, while the
two tracked files the tool really deleted — `app` and `one/pubspec.lock`, each a
substring of an owned path — were neither named nor put back. The comparison is
now element by element over the arrays, and git's quoting is undone before
anything is compared. (K15) and (K16) hold the two directions apart.

### The contract

Collateral is **neither silently kept nor silently reverted**:

1. Every collateral path is **named**, with what happened to it.
2. The whole run is **undone** — manifests, lockfiles and gitlinks — which is the
   rc 1 contract that already existed.
3. The run **fails**.

There is deliberately no flag to accept it. "Apply the update anyway and let the
human notice the three deleted translation files" is exactly the tolerated
failure this tree refuses.

The counter-argument, stated because it is real: a repo whose *tracked* generated
files are rewritten by its own package manager will now refuse **every** run.
That is the correct outcome where the *content* moved, and the fix is in that
repo — gitignore the generated outputs, or make them stable — not a switch here.
A tool that exposes the problem is doing its job; a tool that carries a flag past
it is not. The one case where the content did **not** move is separated below,
and separated by measurement rather than by assertion.

### A rewrite that is only line endings

OmniAccelerANT declares `flutter: generate: true` and an `l10n.yaml` with
`arb-dir: lib/l10n`, and `lib/l10n/app_localizations{,_de,_en}.dart` are
**tracked**. The `pub` lock command for a Flutter pubspec is `flutter pub get`,
which regenerates exactly those three.

Measured 2026-09-11 with the real toolchain
(`ghcr.io/kataglyphis/kataglyphis_beschleuniger:winamd64`) over a copy of the
repo, per file:

| | `app_localizations*.dart` | `pubspec.lock` (owned by the run) |
|---|---|---|
| `git status --porcelain` | ` M` | ` M` |
| `git diff --quiet HEAD` | 1 | 1 |
| `git diff --quiet --ignore-cr-at-eol HEAD` | **0** | 1 |
| identical once CR is removed | yes | no |

`flutter pub get` writes LF; the checkout holds CRLF. The bytes moved and the
**content** did not, and `--ignore-cr-at-eol` separates that from a real rewrite
cleanly — it says 0 for the three generated files and 1 for the lockfile the run
legitimately changed, in the same reading.

Treated as ordinary collateral, that would refuse **every** `pub` update on this
repo forever over a difference that is not one — and a guard that cries wolf on
every run is a guard somebody switches off. So such a path is:

1. **named**, under its own heading, with what happened to it;
2. **put back** from `HEAD`, so the working tree keeps the bytes it had and the
   next `git add -A` has nothing to sweep up;
3. **proven** back, exactly as any other collateral is — and if it will not go
   back the run refuses after all.

Naming it and putting it back is what makes not refusing honest; without either,
this would be a tolerated failure wearing a measurement as a costume. It is the
same reading of the same flag the pre-flight already makes about the same
question (`classify_one`, and *The nested submodule that no end-of-line option
can reach*). (K19) holds the line-ending case; (K20) holds the case where the
content moved **as well**, which still refuses.

### Putting it back, and the one case where this tool must not

A collateral path that was **clean before the run** is put back with git, because
git holds the bytes and no copy was taken: a tracked path is checked out, a file
the tool created is removed, and the result is **proven** by re-reading the same
comparison.

**From `HEAD`, never from the index.** It was `git checkout -- <path>`, which
restores from the **index**, so any tool that stages what it did defeated the
undo completely. Both shapes measured 2026-09-11:

| what the tool did | `git checkout -- <path>` | left behind |
|---|---|---|
| staged a **deletion** | exits 1, `pathspec … did not match` | file **gone**, `D  lib/gen.dart` |
| staged a **modification** | a **no-op** | the **tool's** bytes, `M  lib/gen.dart` |

and in both the run then printed that the path had been put back. `git checkout
HEAD -- <path>` rewrites the index as well as the working tree, so it unstages in
the same move (measured: status clean afterwards). A file the tool *created* and
staged is removed from the index too, or it reads `AD` — which is not "as it
started" by any reading. (K12) and (K13).

**And the proof was dead code.** `restore_collateral` re-reads the tree
afterwards and calls a path that still moved *stuck*, which is what keeps the
copies beside the run and the in-flight marker in place. Under this file's
`set -uo pipefail` that check could never fire: the set difference it ran ends
with `grep -Fxv -f`, which exits **1 when it selects no lines** — that is, when
no porcelain line *disappeared*, which is the normal case and always the case
over a tree that was clean before the run. The 1 propagated out of the pipeline,
the condition was false for every path, `TREE_STUCK` stayed empty, and the run
reported a full undo, cleared the wreckage marker and deleted the only copies of
the bytes. Deterministic, 10 runs out of 10.

The fix is that "no lines selected" is **data**, so the function that produces
the answer says so with an explicit `return 0` — not a `|| true` sprinkled at
each call site, which would have hidden a genuine `grep` failure along with it.
The one failure those greps can really have, an input they cannot read, is ruled
out first in the main shell, where a refusal is still possible: inside a pipeline
or a process substitution an `err` would end only the subshell and hand the
caller a truncated answer to read as a whole one. (K11).

A path that was **already dirty** is not touched at all. The human's own
uncommitted work is in it, this run never owned it, and `git checkout` over it
would destroy the very thing the pre-flight refuses to write over. That case is
reported under its own heading and the run still fails. It is the one state in
which "exactly as it started" is not available, and the tool says so rather than
implying otherwise.

### How a change is seen

`git status --porcelain=v1 -uall`, before and after, with the differing lines
compared in **both directions** — an untracked file a tool deletes *leaves* the
listing rather than joining it.

That is not sufficient on its own, and (K3) in
[`test-renovate-collateral.sh`](../linux/scripts/tests/test-renovate-collateral.sh)
is the case that proved it: a path that was ` M` before and is ` M` after
produces the **same porcelain line** whatever the tool did to its bytes. So the
paths that were already listed are additionally **hashed** (`git hash-object
--no-filters`) before and after. The cost of that is the size of the human's work
in progress, not of the repo.

### The same flag, two questions

**No `--ignore-submodules` in that snapshot**, and that is the opposite of what
the pre-flight does. One flag, two callers, two different
questions, and the tension is worth stating rather than resolving by copy:

| | asks | reading | needs `--ignore-submodules=dirty` |
|---|---|---|---|
| `classify_one` (pre-flight) | is the **human's** tree clean enough to write into? | absolute | **yes** — a dirty *nested* submodule makes its parent's gitlink read `<sha>-dirty` against the same sha, for a reason that is none of this run's business |
| `tree_status` (the guard) | what did the ecosystem **tool** touch? | differential | **no** — the same snapshot is taken before and after, so a nested submodule that read `-dirty` before still reads it after and cancels |

The flag had been copied from the first into the second, where it means "do not
look inside submodules". Measured 2026-09-11: a lock tool deleted a **tracked**
file and created an untracked one inside a submodule, and the whole run exited
**0** having reported nothing. Not hypothetical for this family — OmniAccelerANT's
pubspec declares `anthology: path: third_party/ANThology`, that path **is** a
submodule, and a superproject's `.gitignore` does not apply inside one.

What the guard can then do about it is limited, and it says so: a gitlink reads
` M` for anything at all inside it, and no checkout of that path reaches what
moved. So it is named as a submodule, the run is undone and **refused**, and the
path is reported under *could NOT be put back* with the copies kept — rather than
undone silently or, as before, not seen. (K14).

### What the guard does not watch

The scope was never stated, and a passing run closed with `Nothing is staged or
committed. Stage the paths you reviewed.` — which a human reading it just after
an undo message will over-read. Measured 2026-09-11: a lock tool deleted a file
in a **sibling** directory, created another there, and wrote into the home
directory, and the run said not one word about any of it.

Watching outside the checkout is not the ask; every ecosystem tool writes to
`~/.pub-cache`, `~/.cargo/registry` and `~/.npm` as a matter of course, and a
guard that refused over those would be useless. **Saying so** is the ask, so
every `--apply` that gets as far as running an ecosystem tool now prints what it
watched and what it did not, on the refusing path and the passing one alike.
(K17).

### The manifest, across the lock tools

The audit proves one value moved the moment the edit lands. The lock tools run
**after** that, in the manifest's own directory, and several of them rewrite the
manifest they are handed — `flutter pub get` normalises a pubspec, `npm install`
reorders `package.json`. Any such rewrite is covered by nothing.

So the manifest's bytes are hashed between the proof and the tools, and compared
once the tools are done. A tool that rewrote an audited manifest **undoes the
run** and says which guarantee it voided.

### What can be said about a lockfile

A lockfile is legitimately rewritten **wholesale** — one constraint bump moved 204
lines of OmniAccelerANT's `pubspec.lock`, 46 resolved versions across 48 packages
(read off `599507a`, the commit that landed it) — so there is no "exactly
one leaf changed" to assert, and pretending otherwise would be the more dishonest
of the two options. The claim is narrower, and it is printed rather than implied:

| | |
|---|---|
| **REFUSED** | the file is gone, or empty, or no longer parses by the real parser for its format (`tomllib` for `Cargo.lock` / `uv.lock` / `poetry.lock` / `pdm.lock`, `json` for `package-lock.json`, PyYAML for `pubspec.lock` / `pnpm-lock.yaml`) |
| **REPORTED**, never a refusal | whether the dependency this run moved is **named** in it. A missing name is usually wrong and occasionally right — an optional or platform-gated dependency need not resolve on this host — so it goes to a human instead of becoming a verdict this tool cannot justify |
| **NOT CHECKED**, and said so | that the lock **resolves** the new constraint, or is internally consistent. Only the ecosystem's own tool can say that, it already ran, and its exit code is the answer — a non-zero one has undone the run by the time this is reached |
| **NOT CHECKED**, format | `yarn.lock` v1 is a bespoke format with no stdlib parser. "There and not empty" is the whole claim, and the run prints exactly that |

That reading is taken **twice**, and the two mean different things. Before the
first byte an unreadable lockfile is the **tree's** problem and the run refuses
without writing; afterwards the same reading is the **tool's** problem and the run
is undone. Without the pre-flight the second could not tell them apart and would
have blamed this run for a file that was already broken.

## The fleet

One entry point over every repo the family has, from the top or from any one of
them: [`renovate-fleet.sh`](../linux/scripts/renovate-fleet.sh).

```bash
linux/scripts/renovate-fleet.sh                     # report every repo
linux/scripts/renovate-fleet.sh --apply --dry-run   # the whole plan, no writes
linux/scripts/renovate-fleet.sh --apply
linux/scripts/renovate-fleet.sh --only ANTfrastructure,OrchestrANT
linux/scripts/renovate-fleet.sh --here              # this repo only, no fleet
linux/scripts/renovate-fleet.sh --timeout 120       # a tighter per-repo budget
linux/scripts/renovate-fleet.sh --github-owned       # every active, nonfork owned repo
linux/scripts/renovate-fleet.sh --github-owned --apply  # apply in each eligible checkout
linux/scripts/renovate-fleet.sh --github-owned --checkout-dir logs/consumer-rollout  # direct clones elsewhere
```

**Run it from WSL, not from Git Bash.** `renovate-local.sh` needs a python that
runs, and on this machine both `python3` and `python` on the Git Bash `PATH` are
the Microsoft Store app-execution-alias stub: measured 2026-09-11, `python3 -c
pass` exits **49** and prints *"Python wurde nicht gefunden"*, and so does
`python`. Its probe therefore fails and no fleet run is possible from Windows
unless `PREFLIGHT_PYTHON` names a real interpreter. Every fleet measurement below
was taken through `MSYS_NO_PATHCONV=1 wsl -d Ubuntu-26.04 -- bash …` unless it
names another host.

`--github-owned` queries the authenticated user's paginated GitHub inventory
through `gh` or WSL's `gh.exe`. It selects active repositories that are not forks,
checks the login against the root origin, and requires one own checkout of every
eligible repository before any apply starts. A restricted token can see fewer
private repositories; use an account credential with access to all owned repos.
The API and pagination contract is documented by [GitHub's repository API](https://docs.github.com/en/rest/repos/repos#list-repositories-for-the-authenticated-user)
and [GitHub CLI](https://cli.github.com/manual/gh_api). Missing checkouts, configs,
wrappers or CI callers fail before any write. `--here`, `--vendored`, `--only` and
`--skip` cannot narrow this mode.

By default, own checkouts are siblings of the top checkout. `--checkout-dir DIR`
instead scans only direct children of `DIR` and includes the root checkout even
when it sits elsewhere. This lets a prepared workspace under ignored `logs/`
hold consumer clones. The older fleet mode remains offline and still includes
same-owner forks and archives found among its siblings.

Every consumer tracks `.github/renovate.json`, a thin wrapper at
`scripts/linux/renovate-local.sh` or `scripts/renovate-local.sh`, and a caller of
the shared read-only `renovate-entrypoint.yml` workflow. The hub's
`verify_renovate_entrypoint.py <repo-root>` checks those tracked files and invokes
the wrapper's `--help` with a hub checkout to prove delegation. Syntax and
static delegation errors refuse the wrapper before that invocation: a wrapper
which drops arguments could otherwise turn `--help` into a real dependency
lookup. Valid wrappers still require the help probe. This ordering check does
not sandbox arbitrary wrapper code or prove live datasource access. The
regression fixture records execution with a local marker; it never bootstraps
Renovate merely to test missing forwarding. CI runs the same gate on push and
pull request; it never applies dependency updates.

### The fleet is found, not written down

The root is climbed to the outermost superproject, so running this from inside
`third_party/OxidANT` means the same thing as running it from the top. The
members are the directories **beside** that superproject, one level deep, that
are git checkouts whose remote has **the same owner as the root's** — read from
the root's own `origin`, never from a name list here.

One level deep, and not a recursive sweep. Measured 2026-09-11: eight checkouts
under `D:\GitHub` carry the ANTfrastructure identity and **none** of them is under
`_ratchet/` or `_hubgate_logs/` — but those two directories do hold **six**
throwaway checkouts (`_ratchet/scratch/gitlab/{fresh,fresh2,super,work}`,
`_ratchet/scratch/tw/BB`, `_hubgate_logs/head1`), and a recursive sweep is what
would reach them. A fleet that writes into a scratch clone is the accident this
whole file is shaped around, so the depth bound is the guard. (An earlier
version of this paragraph said "eight ANTfrastructure checkouts, two of them
scratch". Re-measured: eight carry the identity, none is scratch, and the eight
are the own checkout plus seven vendored — which is what the section below
already said.)

That rule is deliberately wider than "the projects you were thinking of". On
this machine it also finds `Kataglyphis` and `llvm-project`. `llvm-project` is
the owner's own **fork** (`github.com/Kataglyphis/llvm-project`), so it really is
a member by the rule above and hiding it would be a name list by another name;
it is also 180,573 tracked files, which is why the per-repo budget below exists.
The plan prints every member before anything runs, and `--skip llvm-project` (or
`--only`) narrows it. A default that quietly dropped repos would be the same
silence this whole page is about — which is also why the run now names what it
could **not** place.

Three headings say what was found and not run, so "not touched" is a statement
rather than a silence:

* **a sibling with no `origin`.** Identity here *is* `remote.origin.url`, so a
  checkout without one has no owner to compare and cannot be placed. It used to
  be dropped by a bare `|| continue` and appeared in no plan, no summary and no
  heading at all. Measured 2026-09-11 on this machine, that silently skipped a
  real directory: `_flutter-probe`, a checkout with no remotes at all. Now it is
  named, with the remotes it *does* have, and `git -C <dir> remote add origin
  <url>` is the way to bring one in. A repo whose only remote is called
  `upstream` is the same case and reads the same way.
* **a sibling belonging to somebody else**, named and not run.
* **an uninitialised submodule** — see *Order* below.

Measured over the real family, 2026-09-11 (report mode, injected report, no
network, 16s): seven members, ordered ANTfrastructure → Kataglyphis → llvm-project
→ BeschleunigerBallett → OmniAccelerANT → OrchestrANT → jotrockenmitlocken, with
seven vendored ANTfrastructure copies named and not touched, six repos of the
owner's named as having no own checkout, twenty further vendored checkouts
counted as somebody else's, and one unplaceable sibling named.

### Order

ANTfrastructure is pinned by everyone; a consumer bumped before the hub lands points
at a commit that does not exist yet. So a repo runs **after** every fleet repo it
vendors.

The rank is the number of distinct fleet identities the repo vendors,
transitively, and sorting on it **is** a valid topological order for one reason:
if A vendors B then A's dependency set contains B's *and* B itself, so
`|deps(A)| > |deps(B)|`, always. No topological sort, and the number it sorts on
is a fact a reader can check by eye.

**That proof assumes the walk can SEE deps(B), and an uninitialised submodule
means it cannot.** Measured 2026-09-11 against the first version: `acon` vendors
`zdep`, `zdep` vendors `hub`, and `acon`'s copy of `zdep` has `hub`
de-initialised — everything beneath the missing checkout was invisible, both
ranks came out 1, and `acon` was ordered **before** the repo it vendors. A fresh
clone that has not run `git submodule update --init --recursive` is exactly that
state, and nothing said a word about it. Two things changed:

* the walk no longer skips an uninitialised submodule. `.gitmodules` still
  carries its url, so the dependency **edge** is kept even though the subtree
  under it is not readable, and every such hole is **named** in the plan with the
  repo that declares it and the command that fills it;
* the dependency sets are closed transitively over the fleet itself. When the
  invisible submodule is a repo the fleet already has its own checkout of, its
  dependencies have already been read *there*, so unioning them in recovers the
  rank exactly. In the fixture above the order comes out hub → zdep → acon.

What is left genuinely unknowable is an uninitialised copy of a repo that has
**no** own checkout: nothing on the machine can say what it vendors. That is why
the heading says the rank is a floor rather than a fact, instead of the plan
quietly being wrong.

Equal ranks are **normal**, not a cycle — four consumers of one hub all rank 1
and have no ordering constraint between them. A real cycle is A vendoring B while
B vendors A, and that is checked for directly over the sets the walk produced
(before the closure above, which would make a three-repo cycle look like a
mutual pair it is not) and **reported**, because with a cycle there is no correct
order.

**The honest limit, which no ordering can fix:** this tool commits nothing and
pushes nothing. Inside one fleet run a consumer cannot see a hub change that has
not been pushed — the gitlink half moves to the default-branch tip on the
**remote**. The order is therefore the order to **land** the results in, and the
run prints it as exactly that.

### The same repo, checked out several times

Measured on this machine by remote identity, re-measured 2026-09-11:
ANTfrastructure has **eight** checkouts — its own, plus seven vendored inside the
family (one each in BeschleunigerBallett, OrchestrANT and jotrockenmitlocken;
three under OmniAccelerANT, via its own `third_party`, via OxidANT and via
AccelerANTgine; one under BeschleunigerBallett's OxidANT). DocumANTation also has
eight, OxidANT two, ANThology two. (The brief for this work said six; eight is
what the tree says.) A fleet that ran `--apply` in each would leave several
divergent working trees of **one** repository and hand a human the job of
deciding which to commit. That is how work got lost twice in one day.

So: **a repo is updated where it lives as a repository, and the pointers to it
are moved where it is vendored.** Those are two different jobs and both already
exist — the second is the gitlink half of the vendoring repo's own run. A
vendored checkout is therefore never a fleet member, and it is **named**, with
the repo that owns the pointer to it.

**"Named" is not "never written", and the heading used to claim it was.** No
Renovate manifest update is *applied* inside a vendored copy. Moving its pointer
still fetches and checks out a new commit **inside that working tree**. The
former `git submodule update --remote` path demonstrated this on 2026-09-11: the
vendored hub went `31a4445 → 256c4c6` and a new tracked file appeared in it.
The current path takes the exact `origin` default-branch tip and retains the
same visible worktree change.

#### Two OWN checkouts of one repository

A second clone beside the first, a `git worktree`, a `ANTfrastructure-2` kept for a
bisect: all three carry the same `origin`, so all three used to be **members**,
and `--apply` wrote the same update into every one of them. Measured 2026-09-11
on a fixture: `hub` and `hub2` with one identity both appeared in the run order,
both had `pubspec.yaml` rewritten, both rows said rc 0, and `hub2` was named
nowhere — not even under the heading above, which is about *vendored* copies.
That is precisely the accident the design exists to prevent.

The fleet cannot know which of the two a human pushes from, and guessing is how
work gets lost. So it **refuses**, by name, before anything is written, and the
human answers with `--only` or `--skip <directory name>`. The check runs over the
*selected* set, so `--skip hub2` really does settle it and the run goes ahead.

A repo of the owner's with **no own checkout** — DocumANTation, awesome-beamer,
smile, OxidANT, ANThology and AccelerANTgine, **six** of them on this machine
(an earlier draft said four; six is what the tool prints and what a re-run on
2026-09-11 measured) — gets its own heading: the fleet moves the pointers to it
and does not update it, and says to clone it beside the others to bring it in.
Somebody else's upstreams (glm, imgui, fuzztest, …) are pointer targets and
nothing else, so they are counted rather than listed: twenty of them, measured
2026-09-11 over 56 vendored rows in all, 36 of which are the owner's.

#### `--vendored`: the two cases where writing in place is right

The default above is the answer to the accident, and it stays the default. But
two situations are not that accident, and until 2026-09-15 a consumer had
written its own submodule walker to deal with them — a second tool making the
same decisions, with none of the refusals.

1. **A repo of the owner's with no own checkout at all.** Its vendored copy is
   not a *second* working tree; it is the only one there is. Refusing to update
   it is not protecting anything, and the alternative the tool suggested —
   clone it beside the others — is a change to the machine, not to the run.
2. **A container that mounts a single superproject.** Fleet discovery looks
   *beside* the top for the owner's other repos, and inside such a container
   there is nothing beside it. Every dependency the run can reach is vendored,
   so the default order is empty and the run is vacuous.

`renovate-fleet.sh --vendored` (or `--in-place`) appends exactly those
checkouts, and nothing else:

* it appends them **after** the duplicate refusal has run, so two working trees
  a human pushes from are still refused, by name, before anything is written;
* it takes only identities the tool already classified as having **no own
  checkout**, so a second copy of a repo the fleet updates in its own tree is
  never a member;
* it takes the **first** copy of each such identity — a second copy of the same
  identity is the duplicate question again, and a run is not the place to
  choose between two of them;
* and they go **last**, because a vendored copy is downstream of everything
  that declares it.

It is opt-in and must stay opt-in: the default answer to "this repo is checked
out eight times" is to write in exactly one of them.

### Stopping it

**Ctrl-C stops the fleet.** That is a fix, not a description: until 2026-09-11
`renovate-fleet.sh` had no `INT`/`TERM`/`HUP`/`PIPE` trap at all, and the one
trap it did have was `EXIT`. Measured on a six-repo fixture, SIGINT sent to the
process **group** while repo 1 was mid-apply: the repo did the right thing, but
the fleet then **applied the five remaining repositories** and exited on their
composed rc. Nothing anywhere said "you interrupted this and I carried on".
Writing to somebody's repositories after they have said stop is the worst thing
this tool can do.

What happens now:

* the signal reaches the whole group, which is what a terminal's Ctrl-C sends —
  so `renovate-local.sh` gets it too and rolls its own tree back;
* bash defers the fleet's handler until the child it is waiting on returns, so
  the rollback finishes *first* and is never cut in half by the fleet exiting;
* **no repo after that one is started.** The summary lists what was already
  written, then names every repo that was **not run**;
* the exit code is the signal's: **130** for SIGINT, 129 SIGHUP, 141 SIGPIPE,
  143 SIGTERM. It is not folded into the 0/1/2 contract, because "you stopped
  this" is a different answer from "a repo was broken";
* a repo that exits 129/130/143 on its own stops the fleet too, even when this
  shell was not signalled — somebody killing the child is still a stop request.

One trap for the suite that tests this, worth knowing anywhere else: a
background command in a **non-interactive** shell has SIGINT set to `SIG_IGN`,
an ignored disposition survives `exec`, and a shell cannot trap a signal that was
ignored on entry. A test that launches the fleet with `cmd &` and no `set -m`
therefore proves nothing — it passes against a fixed tool and a broken one alike
(measured: `setsid` → rc 0 and "FINISHED WITHOUT INTERRUPT"; `set -m` → rc 130
and the trap firing).

### One repo failing does not stop the others

Each repo runs in its own invocation and its rc is recorded. The summary is one
row per repo — **which repo, which phase, what exit code, and what that code
means for that phase** — because a report writes nothing and "every reported
update is at its new value" would be a claim about an apply that never happened.

Two phases have their own rcs: `preflight`, which the fleet itself runs, and then
`report` / `plan` / `apply`, which is `renovate-local.sh`'s own contract.
Preflight refuses a repo when:

* git will not name a git dir there;
* an earlier `--apply` left its in-flight wreckage marker;
* **a merge, cherry-pick, revert, rebase or bisect is still in progress.** HEAD
  is on a branch and the git dir is nameable, so nothing else catches it — and
  measured 2026-09-11 the fleet applied straight into a conflicted merge
  (`MERGE_HEAD` present, `UU README.md`, HEAD on `main`), rc 0, merge still in
  progress afterwards. The next `git commit -a` finishes *that* merge and carries
  the renovate edit into it, under the merge's own message, where nobody will
  look for it. Each state is named with the command that ends it;
* **HEAD is detached** — this tool leaves you to commit, and a commit made on a
  detached HEAD is the work that gets lost. This is checked **last**, on purpose:
  a rebase also detaches HEAD, and `git switch <branch>` in the middle of a
  rebase is actively wrong advice.

### A repo cannot hold the fleet: `--timeout`

Every repo runs under a wall clock, **600s by default**, and `--timeout <s>`
changes it. A repo that runs out of time is TERMed (with 30s to put its tree back
before the KILL), its row says it ran past the budget, and **the fleet goes on to
the next one**.

Why it exists: measured 2026-09-11, one
`git status --porcelain --ignore-submodules=dirty` over `llvm-project` did not
finish in **300s** from WSL across the `/mnt/d` mount — the same command takes
**1s** natively in Git Bash on `D:`. So the cost is the mount, not the repo, and
that is exactly the point: a fleet cannot know in advance which repo on which
path will be slow, and before this a run that reached one could not be stopped
from the keyboard either.

`timeout --foreground` is load-bearing rather than decoration: without it,
`timeout` puts the child in a **new process group**, and the Ctrl-C that signals
*this* group would never reach `renovate-local.sh` — the repo would keep writing
while the fleet was trying to stop. And a budget nothing can enforce is not a
budget, so a run with `--timeout` above zero and no `timeout` on `PATH` is
**refused**, naming `--timeout 0` as the thing a human can type to accept that
one repo may hold the run for ever.

The fleet's own exit code composes the per-repo ones: **1 beats 2 beats 0**.
"Something is broken" is a different answer from "something needs a human", and
any rc outside the contract at all — a crash, a budget kill — is the first, never
the second. An interrupt overrides all of them with 128 + the signal.

`--dry-run` prints the whole plan, passes `--dry-run` down to every repo, and
writes nothing anywhere.

## The source of truth has to be visible too

`RUFF_VERSION` in
[`tool-pins.env`](../linux/scripts/01-core/tool-pins.env) (`versions.env` until
2026-10-05) is the family's one pin
for ruff. It carried **no `# renovate:` annotation**, so Renovate could not see
it — while the consumer copies that are *required to match it* were perfectly
visible. Renovate reported `ruff ==0.16.4 -> ==0.16.6` against OrchestrANT's
`pyproject.toml` and said nothing at all about the key that pin has to equal.

Four more keys had the same shape, found by asking which values are declared both
here and in a file one of Renovate's own managers already reads:

| key | the consumer copy Renovate already saw |
|---|---|
| `RUFF_VERSION` | OrchestrANT `pyproject.toml` `"ruff==0.16.4"`, and its `.pre-commit-config.yaml` `rev:` |
| `ONNXRUNTIME_GENAI_VERSION` | OrchestrANT `"onnxruntime-genai==0.15.2"` — whose own comment says "keep in sync with ANTfrastructure ONNXRUNTIME_GENAI_VERSION" |
| `ONNXRUNTIME_VERSION` | the version that pin resolves, named in the same file |
| `PYTORCH_VERSION` | OrchestrANT `"torch==2.13.0"` and `torch @ git+…@v2.13.0` |
| `TORCHVISION_VERSION` | OrchestrANT `"torchvision==0.28.0"` |

Every datasource was checked against the upstream's real tag shape
(`git ls-remote`, 2026-09-10) before it was written: `pypi` for `RUFF_VERSION`,
whose value is the bare `0.16.4` that PyPI and the consumer's `ruff==` pin both
use, and `github-tags` for the four whose value is a `v`-prefixed tag carried
verbatim. A datasource returning a differently *shaped* string is worse than no
annotation: it reports an "update" that is not the same kind of value.

[`test-renovate-annotations.sh`](../linux/scripts/tests/test-renovate-annotations.sh)
holds the shipped files to it: every `# renovate:` line in `versions.env` must be
**matched** by the customManager regex in `.github/renovate.json`. An annotation
the regex does not match — a stray blank line, a second comment between it and
its key, a datasource carrying a character outside its class — is the same
silence, and nothing checked for it before.

### 2026-09-11: the annotation pass, 18 -> 68

`bump_versions.py` tracks **99 keys**; **68 now carry an annotation** (up from
18) and a live local run proves the whole set resolves: `renovate-local.sh
--managers custom.regex .` (with `GITHUB_COM_TOKEN`) printed 20 pending updates
across the datasource families -- `uv 0.12.13`, LLVM `23.1.1`, LiteRT-LM
`0.17.0`, ComputeLibrary `v53.3.0`, openh264 `2.6.0`, flutter `3.47.3`, syft
`v1.51.1` -- with **zero lookup warnings**. The datasources in use are
`github-tags`/`github-releases` (most), `pypi` (the Python build executors),
`npm` (the vendored web runtimes), `node-version`, `python-version`,
`flutter-version`, and `crate`.

Two details the pass needed:

* **A `v`-prefixed tag carried verbatim uses no `extractVersion`; a bare value
  derived from a prefixed tag uses one.** Every tag shape was checked against
  `git ls-remote` first, per the paragraph above -- a datasource returning a
  differently-*shaped* string reports an update that is not the same kind of
  value.
* **`versioning=` is a new capture** in the customManager, with the standard
  `versioningTemplate`. It exists for the two tags whose numeric parts carry
  leading zeros (`ARM-software/armnn` `v26.07`, `microsoft/vcpkg`
  `2026.07.29`), which strict semver rejects; the regex can capture the group
  and still ignore it without the template. `test-renovate-annotations.sh`
  now asserts the two cannot drift apart.

Two bumps Renovate would otherwise propose are guarded by `packageRules`, to
match the writer's own tiers: `NODE_VERSION` within its major and
`PYTHON_VERSION` within its minor.

### 2026-09-11 (later): 68 -> 89, and the vendor feeds

The first pass stopped where a standard datasource stopped. The later ones
closed most of that gap with `customDatasources`, `versioning=regex` and the
regex manager's `currentDigest` capture:

* **Three custom datasources** -- `custom.cuda` (the redist index is HTML: the
  `html` fetcher turns every href into a candidate, and a JSONata transform
  strips `redistrib_*.json` down to the version the key carries),
  `custom.vulkan` (LunarG's `latest.json`, its WINDOWS value, because the
  shared key must exist on the lagging lane) and `custom.nuget`
  (`dist.nuget.org/tools.json`, `ReleasedAndBlessed` only -- the same filter
  `bump_versions.py` applies).
* **`custom.nsis`** reads nsis-dev/nsis's GitHub tags, keeps only the
  `v<major><two-digit minor>` shape (`v313`) and writes it as `NSIS_VERSION`'s
  `3.13`. `bump_versions.py spec_nsis` reads the same tags, and before it pins
  `NSIS_WINDOWS_ZIP_SHA256` it checks the SourceForge zip against the SHA1
  SourceForge publishes, the only digest upstream gives.
* **`custom.scoop`** reads a scoop bucket manifest (`depName=Main/7zip`) and
  reports its version, the string the Windows base installs as `<app>@<version>`.
  `bump_versions.py spec_scoop` downloads each file that manifest names, checks it
  against the manifest's sha256 or sha1, and writes the SHA256 keys
  `scoop-pins.json` lists for it, in url order.
* **`versioning=regex:...` now covers every tag shape `extractVersion` cannot
  transform** -- FFmpeg's `n9.0`, Freetype's `VER-2-14-3`,
  gobject-introspection's `GOBJECT_INTROSPECTION_1_86_0`,
  nv-codec-headers' `n13.1.15.0`, and the PyPI twins whose versions are
  4-part (`nvidia-cudnn-cu13`, `tensorrt`). PROTOC's `31.1` needed a
  major.minor-only scheme, because strict semver wants three parts.
* **`currentDigest` for the two registry digests** -- a second customManager
  whose hint carries the tag and whose KEY= line carries the sha256
  (`UBUNTU_DIGEST`, `WINDOWS_BASE_DIGEST`), so the docker datasource reports
  when a tag's digest moves.
* **Two more same-major/range guards** -- the WiX pair behind
  `allowedVersions <8` (it was `<5` until the owner accepted the wix7 OSMF EULA on
  2026-10-01; a new major is a new licence decision, and `Install-ScoopTools.ps1`
  refuses one), and `PY_SETUPTOOLS_LT82_VERSION` behind
  `allowedVersions <82` scoped with a slashed `matchCurrentValue` regex (both
  keys are `depName=setuptools`, which is why the scope needs one).
* **Proven on the live report**: 29 pending updates with zero lookup
  warnings. Two iterations were measured, not guessed: `custom.cuda`, where
  `format: plain` maps each LINE to a version, and a `skipReason:
  invalid-value` that named strict semver as the reason for the 4-part and
  major.minor-only pins.

### What is still NOT annotated, and why

**106 of the 145 keys in `bump_versions.py`'s three tiers carry no `# renovate:` annotation**,
in classes that are a reason rather than an omission:

* **Slaved** -- `LITERT_TFLITE_PROTOC_VERSION` follows LiteRT's vendored
  protobuf commit, which has no feed of its own, and the five
  `MIGRAPHX_WINDOWS_*_VERSION`/`_SQLITE_YEAR` pins are re-derived from
  `MIGRAPHX_WINDOWS_COMMIT`.
* **Feeds no datasource can serve** -- `MIGRAPHX_VERSION` (its GitHub tags are
  test artifacts and PyPI has no package), `FLATPAK_RUNTIME_VERSION` (a
  freedesktop branch, not a release), `JRE_VERSION` (a major-only selector;
  every feed returns full versions), `LIBFFI_MESON_VERSION` (a GStreamer wrap
  port), and the 28 `TORCH_ROCM_WINDOWS_*_URL`/`_SHA256` wheel pins (no feed,
  no published hashes).
* **Base platform matrices with no version feed** -- the `ANDROID_*` keys
  other than `ANDROID_NDK_VERSION` and `ANDROID_SDK_VERSION`, which follow Google's
  repository XML in `bump_versions.py`, `WINDOWS_SDK_BUILD`, `VISUAL_STUDIO_VERSION`,
  `UBUNTU_CODENAME`.
* **Per-arch archive values and a policy floor** -- `CMAKE_VERSION_RISCV64` and
  `NODE_VERSION_RISCV64` advertise what Ubuntu's riscv64 archive ships;
  `CMAKE_POLICY_VERSION_MINIMUM` is a floor, not a release.
* **Checksums and raw SHAs** -- `SCCACHE_LINUX_X86_64_SHA256` /
  `..._AARCH64_SHA256`, and `SCCACHE_WINDOWS_ZIP_SHA256`.
* **Artifact-gated** -- `TENSORFLOW_C_VERSION`: the git tag is not the
  tarball; and `ORT_WEBGPU_WINDOWS_DXC_VERSION`, whose dated asset name and SHA
  move with the tag.
* **Dated** -- `RUST_NIGHTLY_TOOLCHAIN` is a deliberate date.

`SQLITE3_WASM_VERSION` also remains unannotated:
`simolus3/sqlite3.dart` tags releases as `sqlite3_web_js-0.2.5`, so neither
`github-tags` nor a guessed prefix is right.

## The annotated env manifest

Renovate DETECTS every annotated `versions.env` key; since 2026-09-11 the local
`--apply` half can also WRITE the self-contained ones. This is the arm that
retires the manual `bump_versions.py --check`/`--write` ritual where it was
never needed -- and leaves the script exactly where it was needed.

* **`regex` is a manager the locator knows.** The `customManager` reports rows
  under manager `regex`; `renovate_locator.find_annotated_env` anchors on the
  hint's `depName` and returns the KEY= line under it (through the blank lines
  and the optional `# noforward` the regex allows), and
  `renovate_audit._parse_env` reads the file back independently. A KEY, not a
  dep name, identifies a leaf: `NODE_VERSION` and `RENOVATE_NODE_VERSION` share
  `depName=node`, and the count rule decides which line a report row means. A
  hint with no readable KEY= line is a refusal, never a fallback.
* **Which keys are writable is POLICY, not inference** -- the file-scoped
  `packageRules` in `.github/renovate.json`. The first sends every
  `versions.env` key to a human (`dependencyDashboardApproval: true`); the
  second clears it for the self-contained set: the Rust security-tool and
  Python build-executor installs, the npm web runtimes, `rust-lang/rust`,
  `lu-zero/cargo-c`, `Kataglyphis/OrchestrANT` and `anchore/syft` -- versions
  that move ALONE, because no paired `*_SHA256`/`*_COMMIT` goes stale and the
  build consumes them at download/install time.
* **Everything else still goes through `bump_versions.py`** -- coupled
  checksum/commit pins, source-patched libraries and the keys with no annotation
  (106 in its tiers) --
  so the script is now the LOCK TOOL and the detector-of-last-resort, not the
  only way to move a pin.

[`test-renovate-env.sh`](../linux/scripts/tests/test-renovate-env.sh) holds the
write, the file-scoped refusal and the unreadable-hint refusal; it deliberately
does NOT cover which keys belong in the allowlist (that is the policy above)
nor any `*_SHA256` refresh.

## CMake dependencies

Renovate has no CMake manager, and until 2026-10-01 the shared preset had no
`customManagers` at all. So no `FetchContent_Declare` in the family was seen by
anything, except where a consumer wrote its own regex manager (AccelerANTgine and
BeschleunigerBallett did, for their `third_party/CMakeLists.txt`). Since CON46 the
preset in [`default.json`](../default.json) carries two regex managers over every
`CMakeLists.txt` and `*.cmake`, and every consumer inherits them through its
`extends` line.

### The forms the preset reads

| Form | Example | Reported as |
|---|---|---|
| GitHub URL, then the tag | `GIT_REPOSITORY https://github.com/microsoft/GSL` then `GIT_TAG "v4.2.1"` | `github-tags`, `microsoft/GSL`, `v4.2.1` |
| Tag archive | `URL https://github.com/google/googletest/archive/refs/tags/v1.17.0.zip` (or `.tar.gz`) | `github-tags`, `google/googletest`, `v1.17.0` |
| Annotation, then `GIT_TAG` | `# renovate: datasource=github-tags depName=abseil/abseil-cpp versioning=loose` then `GIT_TAG 20260526.0` | what the annotation names |
| Annotation, then `set()` | the same hint, then `set(ABSL_TAG 20260526.0)` | what the annotation names |
| Annotation, then a quoted value | `# renovate: datasource=crate depName=cxxbridge-cmd versioning=semver` then `"1.0.191"` | what the annotation names |

The URL forms take `depName` from the URL (`.git` dropped; `git@github.com:` works
too).

**Only a dotted value is a version in the URL forms.** `GIT_TAG master`,
`GIT_TAG main`, a commit SHA and `${VAR}` are skipped. A branch is not
reproducible and a SHA has no order to follow, so reporting either would propose
a bogus update. A commit archive (`archive/<sha>.zip`) is skipped for the same
reason. Pin such a dependency to a tag first.

### The annotation convention

One line, exactly this shape, directly above the line that carries the value:

```cmake
# renovate: datasource=<ds> depName=<dep> [extractVersion=<re>] [versioning=<v>]
```

- The keys are single-space separated and in this order, as in `versions.env`.
- The value line comes **next**. A blank line or another comment in between
  breaks the match, and the pin is silent again.
- The value line is `GIT_TAG <v>`, `set(<NAME> <v>` or a quoted `"<v>"` alone on
  its line (the multi-line `set()` case). `<v>` may be quoted in the first two.
- Use it when a URL form cannot read the pin: an indirection through `set()`, a
  non-GitHub host, a crate, or a comment block between `GIT_REPOSITORY` and
  `GIT_TAG`.

### One row per pin

Renovate's regex manager does **not** de-duplicate. Every `matchString` match is a
row (`handleAny` in Renovate 44.82.0), and two custom managers over the same file
both report it. Two rows for one pin make `--apply` refuse the pin as ambiguous.

So the forms are built to exclude each other. The URL form allows only whitespace
between the URL and `GIT_TAG`. A comment there, which an annotation is, hands the
pin to the annotated form. For the same reason a consumer must **drop its own
CMake regex manager** once the preset reads that file. Otherwise every pin it
covers is reported twice.

### Not covered

- `GIT_TAG` that does not directly follow `GIT_REPOSITORY` (another argument
  between).
- `CPMAddPackage`, and any host other than GitHub, unless annotated.
- `archive/<tag>.zip` without `refs/tags/`. Use the `refs/tags/` URL, which names
  a tag without ambiguity.

### Naming the manager

Custom managers are never auto-detected. Name them:

```bash
third_party/ANTfrastructure/linux/scripts/renovate-local.sh --managers custom.regex .
```

Add `custom.regex` to an explicit `--managers` list the same way.

### What `--apply` writes, and what it refuses

- **Where.** The locator runs the preset's own `matchStrings`
  (`renovate_locator.find_cmake`). It places exactly the value Renovate read, and
  never a second copy of the regexes that could drift. It reads `default.json`
  from the hub checkout it runs from, while Renovate resolves the preset from the
  hub's default branch. If the two differ, a row the locator cannot place is
  refused, not guessed.
- **What it checks.** The audit does not trust those regexes. It reads the file
  with a CMake tokenizer of its own
  ([`renovate_cmake.py`](../linux/scripts/renovate_cmake.py)): commands,
  arguments, quoted and bracket arguments, comments, and the line each starts on.
  It finds the declarations from that token stream and requires the edit to move
  exactly the reported one. A match inside a comment is no declaration, so it is
  refused.
- **The syntax follows the file.** The report names the manager `regex` for both
  `versions.env` and CMake. `renovate_locator.syntax()` picks the reader by file
  name, so one report can carry both.
- **A tag archive behind `URL_HASH` or `URL_MD5` is refused**, rc 2, nothing
  written. The hash describes the old archive, and nothing here downloads the new
  one to recompute it. Move the URL and its hash together, by hand.
- **No lockfile.** CMake has none, so nothing runs after the rewrite.

Measured on 2026-10-01 with Renovate 44.82.0's own regex manager and its RE2
engine: the real AccelerANTgine file reports abseil, GSL and cxxbridge-cmd once
each, BeschleunigerBallett's reports abseil and GSL, and the googletest commit
archive, both `GIT_TAG master` and the vendored KTX `GIT_TAG main` report
nothing. `renovate-config-validator --strict` accepts the preset. The CMake reader
read all 671 tracked CMake files of the fleet's checkouts without a refusal.

[`test-renovate-cmake.sh`](../linux/scripts/tests/test-renovate-cmake.sh) holds
the detection of every form and every skip, the RE2 restriction (no lookaround,
no backreference), each `--apply` form, the `URL_HASH` refusal, the commented
match, a mixed `versions.env` + CMake report, and a wrong-line plan put back.

## Where the moving parts live

| Thing | Path |
|---|---|
| The script | [`linux/scripts/renovate-local.sh`](../linux/scripts/renovate-local.sh) |
| Checked Node toolchain selection and staged cache repair | [`linux/scripts/renovate-node.sh`](../linux/scripts/renovate-node.sh) |
| Direct submodule default-branch lookup, initialization and checkout | [`linux/scripts/renovate-submodules.sh`](../linux/scripts/renovate-submodules.sh) |
| Renovate CLI version lookup and cache verification | [`linux/scripts/renovate_bootstrap.py`](../linux/scripts/renovate_bootstrap.py) |
| The fleet: every repo the family has, in an order it can be landed in | [`linux/scripts/renovate-fleet.sh`](../linux/scripts/renovate-fleet.sh) |
| Which git owns the tree, whether it is clean, and what ELSE moved | [`linux/scripts/renovate-tree.sh`](../linux/scripts/renovate-tree.sh) |
| The lockfile half: which lock, whose tool, the copies and the undo | [`linux/scripts/renovate-locks.sh`](../linux/scripts/renovate-locks.sh) |
| Report parsing, packageRules, the plan and the write | [`linux/scripts/renovate_planner.py`](../linux/scripts/renovate_planner.py) |
| Tagged PEP Git URL lookup reconciliation and hub-approved pair projection | [`linux/scripts/renovate_pep_git.py`](../linux/scripts/renovate_pep_git.py) |
| Which line declares a dependency | [`linux/scripts/renovate_locator.py`](../linux/scripts/renovate_locator.py) |
| What the file MEANS, before and after the edit | [`linux/scripts/renovate_audit.py`](../linux/scripts/renovate_audit.py) |
| CMake read by its own grammar, for that audit | [`linux/scripts/renovate_cmake.py`](../linux/scripts/renovate_cmake.py) |
| Gradle build scripts read as tokens, for that audit | [`linux/scripts/renovate_gradle.py`](../linux/scripts/renovate_gradle.py) |
| How every renovate script says things: a fatal, a line, a refusal listing | [`linux/scripts/renovate-say.sh`](../linux/scripts/renovate-say.sh) |
| The consumer wrapper, copied and edited | [`shared/linux/templates/renovate-local.sh`](../shared/linux/templates/renovate-local.sh) |
| The world the suites run in | [`linux/scripts/tests/renovate-fixtures.sh`](../linux/scripts/tests/renovate-fixtures.sh) |
| Shared offline Git bootstrap fixture for the template and consumer wrapper tests | [`linux/scripts/tests/renovate-bootstrap-fixture.sh`](../linux/scripts/tests/renovate-bootstrap-fixture.sh) |
| The suite that holds every refusal to its word | [`linux/scripts/tests/test-renovate-local.sh`](../linux/scripts/tests/test-renovate-local.sh) |
| What an ecosystem tool did BESIDE the manifest | [`linux/scripts/tests/test-renovate-collateral.sh`](../linux/scripts/tests/test-renovate-collateral.sh) |
| Lock file maintenance: the report section, the dry-run counts, the upgrade commands, the opt-out | [`linux/scripts/tests/test-renovate-lockmaint.sh`](../linux/scripts/tests/test-renovate-lockmaint.sh) |
| The fleet: order, duplicates, and one repo failing | [`linux/scripts/tests/test-renovate-fleet.sh`](../linux/scripts/tests/test-renovate-fleet.sh) |
| Every `# renovate:` line is matched by the regex that reads it | [`linux/scripts/tests/test-renovate-annotations.sh`](../linux/scripts/tests/test-renovate-annotations.sh) |
| The annotated-env write and its refusals | [`linux/scripts/tests/test-renovate-env.sh`](../linux/scripts/tests/test-renovate-env.sh) |
| The preset's CMake forms: detection, the skips, the write and its refusals | [`linux/scripts/tests/test-renovate-cmake.sh`](../linux/scripts/tests/test-renovate-cmake.sh) |
| The suite that lets the locator be wrong and checks the result | [`linux/scripts/tests/test-renovate-audit.sh`](../linux/scripts/tests/test-renovate-audit.sh) |
| The suite for how a run ENDS: exit codes and signals | [`linux/scripts/tests/test-renovate-exit.sh`](../linux/scripts/tests/test-renovate-exit.sh) |
| Version pins | [`linux/scripts/01-core/versions.env`](../linux/scripts/01-core/versions.env) |
| Shared Renovate preset | [`default.json`](../default.json) |
| This repo's own config | [`.github/renovate.json`](../.github/renovate.json) |

The suite runs Renovate not at all: it injects a measured report through
`RENOVATE_LOCAL_REPORT` and a resolved config through `RENOVATE_LOCAL_CONFIG`,
which is also how a human re-runs `--apply` over a report they already have.
Lock tools are proved by stub binaries that record the argv they were handed —
all nine, `uv` included (`renovate-fixtures.sh`). `uv lock` was also run once for
real against a copy of OrchestrANT's own `pyproject.toml` and `uv.lock` (278
packages resolved, `ruff v0.16.4 -> v0.16.5`, 42 lines of `uv.lock` rewritten);
no suite repeats that run.

## Renovate driver invariants

Rules for the Renovate drivers and the update writers. Each item is one rule.

- Renovate drivers require `renovate-cli.sh` and `renovate-git.sh` beside `renovate-say.sh`. The local driver also requires `renovate-node.sh`, `renovate-submodules.sh` and `renovate-uv-exports.sh`. `renovate_planner.py` carries `renovate_uv_exports.py`. Preserve dry-run, rollback and nonempty-list policies.
- Reject invalid Renovate entrypoints before executing their help probe. Valid wrappers still require the live delegation check.
- Exact `--submodule-path` selections filter writes only. Retain the complete direct-gitlink scan and reject unknown or repeated paths.
- Gradle wrapper updates change only the version in one distribution URL. Duplicate properties and checksum-pinned archives refuse before writing.
- A targeted family gitlink pin uses the shared helper. Pass `--path` for a direct `.gitmodules` entry other than `third_party/ANTfrastructure`.
- Require the consumer's live remote branch, a clean initialized child and its remote default-branch tip. Stage only that gitlink.
- Do not use `.gitmodules branch` as the target or copy the pin logic into consumers.
- A live Renovate scan checks its own CLI first. Resolve npm's `renovate@latest` tag and install that exact release into the isolated user cache before scanning dependencies.
- A failed lookup or install fails the run. Never report repository dependencies with an unchecked stale CLI.
- Use a PATH Node only when its full version reaches the pinned minimum in the same major. Reuse cached Node only at the exact pin with working npm.
- Report and dry-run modes do not rewrite the tracked Renovate pin or lock.
- An owner-wide run uses GitHub's active, nonfork inventory. `linux/scripts/renovate-fleet.sh --github-owned` reports. Add `--apply` only under the rule above.
- Require every eligible repo's own checkout and tracked Renovate config, wrapper and CI caller before any apply.
- Forks and archives are outside this mode. The older sibling-only fleet remains available for offline work.
- A complete Renovate result includes custom regex managers and successful lookups. The default manager set includes `custom.regex`. An explicit `--managers` remains exact except that `pep621` adds `custom.regex` when the Python manifest has tagged Torch/vision Git sources.
- Live runs require a GitHub token, resolved by the shared driver, and any NOT CHECKED dependency makes the report or apply fail before writing.
- Only source-proved non-version inputs are DESIGN. Failed lookups, invalid config and unreconciled tagged direct Git pins remain fatal.
- OrchestrANT's Torch/vision Git URLs count as checked only when all seven custom regex lookups match the declarations. Apply projects only the pair accepted in the parent-committed hub gitlink, with wheel pins and a parsed, matching `uv.lock` in the same rollback unit.
- Commit a moved hub gitlink before rerunning the pair update.
- The riscv64 Torch wheelhouse uses the pinned source pair. Read Torch and TorchVision from `versions.env` or explicit build inputs.
- Missing pins or a source-tag/version disagreement fail. A commit ref requires an explicit Torch package version.
- The host `uv pip install` receives the package version without the source tag's `v`.
- The default Renovate run covers every direct `.gitmodules` submodule (owner directive 2026-10-26).
- Resolve each remote's current default branch, regardless of a local `branch =` override or a Renovate report row.
- Report its exact tip. `--apply` initializes a missing checkout and checks out that commit even when it is many commits ahead.
- Report and dry-run must not clone or alter a missing checkout.
- A missing default branch or failed fetch must fail visibly, never look current.
- Reject a symlink anywhere in a tracked submodule path before remote lookup, including a dangling link.
- Never overwrite an ignored local file during checkout.
- Before auto-initialization, snapshot the parent's complete local Git config. Rollback must restore it byte-for-byte, even when initialization fails before creating `.git`.
- Restore gitlinks, checkouts and other writes too.
- Under WSL, select Windows Git for a Windows CRLF checkout even after the last missing submodule initializes or selected files show no CRLF drift.
- Do not recurse into nested external submodules, stage or commit gitlinks.
- An explicit `--managers` selection still controls whether the `git-submodules` manager runs.
- See [the submodule mechanism](dependency-updates.md#how-the-submodule-half-follows-default-branches).
- A consumer wrapper can start from an uninitialized hub. Its copied bootstrap initializes only the tracked direct `third_party/ANTfrastructure` gitlink for a real `--apply`, before the hub driver exists to handle the rest.
- Report and dry-run must not clone.
- On fatal driver or initialization failure, deinitialize that bootstrap checkout, restore the parent's Git config byte-for-byte and remove only paths absent before the call.
- Exit 2 retains the checkout for review. An incomplete rollback retains the config backup and fails visibly.
- In WSL, use Windows Git for the index checks, initialization and deinitialization of a Windows CRLF checkout. Keep the Linux path for shell file backups.
- Security refreshes update tracked locks as well as live tools. A Renovate baseline bump moves `tool-pins.env`, its npm manifest and lock together.
- A setuptools bump moves the shared pin, verified arm64 wheel URL and SHA256, LiteRT hash lock and fallback defaults together. The torch `<82` compatibility pin remains separate until its build supports a newer release.
- `bump_fetch.py` falls back only for expected network or invalid-JSON failures. Unexpected Python exceptions must propagate instead of becoming missing metadata or an unnecessary asset download.
