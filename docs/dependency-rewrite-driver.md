<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Dependency rewrite driver

Part of [Dependency updates](dependency-updates.md): how the rewrite driver edits and audits a value, and when it refuses.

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

Moved out of `AGENTS.md` at the owner's decision, unedited except for this heading, the relative links and the corrections made after the move. The RULES stayed there; this is the reference behind them.

The two owner directives that govern this -- local CLI everywhere, and report
unless `--apply` was asked for in that turn -- are RULES and stayed in
`AGENTS.md` § Rules for every family repository. What follows is how the tool behaves.

```bash
linux/scripts/renovate-local.sh .              # what is behind, per this repo's config
linux/scripts/renovate-local.sh --apply --dry-run .   # the plan, every ecosystem
linux/scripts/renovate-local.sh --apply .      # gitlinks AND manifests AND locks
```

Consumers call their own thin `renovate-local.sh` wrapper (`scripts/linux/`, or
`scripts/` in a flat repo), same shape as `run-lint-gates.sh`. The SHA256-verified
Node runtime and the committed Renovate baseline are pinned in
`01-core/tool-pins.env`. Live scans check npm's latest Renovate release first and
bootstrap it into `~/.cache/kataglyphis` ([§ Pins](dependency-pins-and-lockfiles.md#pins-and-why-node-is-one-of-them)). The apply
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
  preset reads ([CMake dependencies](dependency-fleet-and-sources.md#cmake-dependencies)), then that ecosystem's
  own lock tool -- `versions.env` and CMake have none this script runs:
  `versions.env`'s coupled checksums stay approval-gated and move with
  `bump_versions.py`, by hand.
* **It DOES resolve `extends`** - measured on 44.71.0, against the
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

The Renovate GitHub App now runs on the family's repositories (owner decision) and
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
7. An edited manifest whose lock is stale is half a job — [lockfiles are part of the job](dependency-pins-and-lockfiles.md#lockfiles-are-part-of-the-job)
8. Submodule targets come from each remote's default branch — [how the submodule half follows default branches](dependency-pins-and-lockfiles.md#how-the-submodule-half-follows-default-branches)
9. The apply half needs the git that **wrote** the working tree — [which git runs the apply half](dependency-pins-and-lockfiles.md#which-git-runs-the-apply-half)
10. Nothing **else** in the repo may move while an ecosystem tool runs — [nothing else in the repo moved](dependency-fleet-and-sources.md#nothing-else-in-the-repo-moved)

## Why local, when a `renovate.json` already exists everywhere

Every repo here carries a `.github/renovate.json` that extends the shared preset
at this repository's [`default.json`](../default.json). That preset exists for one
line — enabling the `git-submodules` manager, which Renovate **disables by
default**, and which is why no gitlink in this family has ever been watched by
anything. Now it also carries the CMake managers
([CMake dependencies](dependency-fleet-and-sources.md#cmake-dependencies)). It also turns on
[lock file maintenance](dependency-pins-and-lockfiles.md#lock-file-maintenance), and it reads a pubspec's
`environment: flutter:` floor with npm versioning, which every Flutter consumer
needs.

The Renovate GitHub App now runs on these repositories (owner decision) and
opens its PRs whenever it runs, merging none of them. The earlier directive that kept it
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
| `custom.regex` / `regex` over `CMakeLists.txt` / `*.cmake` | a match of one of the shared preset's own CMake `matchStrings` whose `depName` is the dep ([CMake dependencies](dependency-fleet-and-sources.md#cmake-dependencies)) | the `currentValue` that match captured |

The Gradle wrapper reader refuses duplicate or malformed properties and a
`distributionSha256Sum`: a new archive invalidates that checksum. It edits only
`gradle-wrapper.properties`. The three wrapper files currently tracked by the
consumer family have no wrapper JAR or `gradlew` script to synchronize. Adding either companion requires extending this update path and its tests first.

The `gradle` reader refuses a version held in a variable or a `$` template (the site has no
value), and any other file the gradle manager reports, such as a version catalog, by name
(`gradle:not-a-build-script`). Its audit tokenizes the script
([`renovate_gradle.py`](../linux/scripts/renovate_gradle.py)) instead of reusing the
locator's line patterns.

The three "what counts" columns that read oddly are the ones that were wrong.
A `uses:` is not a step's just because the line spells `uses:`. A `with:` input
named `uses`, and a `uses:` printed inside a `run: |` block, were both being
rewritten. A cargo table is not a dependency table just because its last
segment is `dependencies` — `[package.metadata.dependencies]` was read as one.
And an npm key is not a dependency because the object above it is called
`dependencies`. The finder popped its object stack on every `]` without ever
pushing on `[`, so it could not say which object a key was in at all. All three
now parse the document rather than the line.

Five properties follow, and
[`linux/scripts/tests/test-renovate-local.sh`](../linux/scripts/tests/test-renovate-local.sh)
holds a fixture for each:

1. **The located line names the dep in that manager's syntax.** A comment
   declares nothing. `http` is not `http_parser`, `torch` is not `torchvision`,
   `actions/checkout` is not `actions/checkout-extra`, and a `"onnxruntime"`
   sitting in `[project] keywords` is not a pin. That last one was a real false
   positive, found by running the locator over OrchestrANT's own
   `pyproject.toml`, and it is why `pep621` reads the TOML table first.
2. **Exactly one line, or a refusal.** Zero matches is a refusal too, never a
   fallback to searching. So is a declaration written in a form the locator
   cannot read. A pubspec spelling `http` as a `hosted:` map with the version
   nested under it used to have its `dependency_overrides` entry rewritten
   instead. It was the report's dependency and the wrong declaration of it. A line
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
  into `linux-x64.yml` and `linux-arm64.yml`).
* **counts disagree** — one reported update, two pins in the file. Which line
  the row means is not knowable, so **nothing is written** and both line numbers
  are printed.

## The edit is audited by a real parser

Everything above is about finding the right line. This section is about not
having to be right.

Five waves of adversarial fixtures were run against
[`renovate_locator.py`](../linux/scripts/renovate_locator.py). Each closed the
cases it found; each was followed by a wave that found new ones. The last three,
all measured, all legal syntax, all writing the **wrong**
declaration at rc 0:

* a YAML **anchor** on the dependencies key. `dependencies: &deps` puts a value
  after the colon, so a line-level reader never opens the mapping under it. The whole section disappears from its view, `dependency_overrides` becomes the
  only `pub` section it can see, and that entry is what `--apply` rewrote.
* a UTF-8 **BOM** before the first TOML table header. The BOM defeats the
  `[project]` match, so the table the reader thinks it is in is the one *before*
  it, and the `[dependency-groups]` entry is what got written.
* the block scalar header spelled **`|2-`**. YAML 1.2 permits the indentation
  indicator on either side of the chomping indicator, `|-2` was recognised and
  `|2-` was not. So the body of a `run:` block was read as document structure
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
and is caught for that alone. Whatever the reason it went wrong, including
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
YAML node reachable at several paths. A text edit cannot change it at one of
them without changing it at all of them. So an aliased declaration reads as more
than one changed leaf and the run refuses, rather than reporting a blast radius
of one line when the real one is two. That is the conservative reading and it is
the true one.

**`requirements.txt` gets a parser of its own**, because there is no standard
one and a line-level check for this format alone would be the exception that
eats the rule. It is small and deliberately not line-shaped: comments and blanks
are dropped, pip's backslash continuations are joined, and each requirement is
split into name, extras, specifier, options and marker. Splitting is what makes
the diff mean something. Rewriting the version moves the `spec` field and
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
job](dependency-pins-and-lockfiles.md#lockfiles-are-part-of-the-job) reaches about an edited manifest beside a
stale lock.

Previously that decision was argued here and **reachable by nothing.** The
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
python"). The run still applies its other files and exits 2 (a `pnpm-lock.yaml`
refresh is refused in the pre-flight, rc 1). There is no fallback,
because the only available fallback is the line-level reading this section
exists to stop resting on. TOML and JSON need nothing that is not in the
standard library.

### The proof

[`test-renovate-audit.sh`](../linux/scripts/tests/test-renovate-audit.sh)
carries the three cases above and, for each, asserts **two** things: that the
run refused, and that the locator *alone* still picks the wrong line. A fixture
that went green because the locator quietly started getting it right would prove
nothing about this guarantee. So `_locator_says` runs the locator by itself and
the expected wrong answer is written down.

The post-write half is proved where it can only be proved — by being wrong on
purpose. A plan file naming the wrong line is handed straight to the apply half. Every pre-flight passes (the file declares the dependency exactly once), the
edit *is* written, and the audit catches where it landed and puts the file back.
The same plan aimed at the right line still applies, so the check is not merely
refusing everything.

One case is not a fixture at all but a defect this found. `newValue` arrives
from the report, which is JSON another program wrote, and it goes into the file
as text. A value carrying a `"` closes the JSON string it lands in and opens a
second key. Nothing that reads the file *as it stands* can see that. The audit
reads the file as it *ends*, sees a path that was not there before
(`dependencies.evil`), and undoes the run.

## The mechanics of a refusal

Everything above is about *deciding* to refuse. This section is about what a
refusal then costs, and every item in it is a defect measured **earlier** against a tool whose decisions were already right. They share a shape: the run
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
repeated key is refused, in every format that lets one be written. PyYAML is driven through a loader that raises on one, `json` through an object hook that
does the same, and `tomllib` already refuses. A manifest that says two things
about one dependency is not one this tool edits.

### An audit that raises defeats the rollback

The audit is what *triggers* the rollback, so an audit that dies takes the
rollback with it. Measured: a `newValue` nesting 1200 arrays — which `json`
parses without complaint — made the recursive walk that compares the two
documents hit python's recursion limit. The `RecursionError` travelled out of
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
gate](mutation-gate.md#the-mutation-gate-mutations) that neuters it — the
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
Measured: a report whose `packageFile` was **absolute** made `--apply`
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
and there were five ways to get one. All five were measured, and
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
whole tree where it started. It did not, and the reason is one line. `apply_files`
ended by *settling* — declaring the tree the good copy and releasing the copies
beside it — and settling happened one line before `apply_submodules` began.

So the two halves were ordered such that the first threw away its safety net
before the second ran. Measured on a superproject with a manifest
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
  which holds manifests and lockfiles only. So a signal during the submodule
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

That is the property a reviewer actually needs, and it is what makes the differing code safe. Rc 1 there means the run met a failure and put everything
back, which is what rc 1 means everywhere else. `(X15)` in
[`test-renovate-exit.sh`](../linux/scripts/tests/test-renovate-exit.sh) runs both
over identical fixtures and asserts that each leaves its manifest and its gitlink
(commit and ref) exactly where it started, so the class cannot quietly grow to
include one where they do not.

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
- The default Renovate run covers every direct `.gitmodules` submodule (owner directive).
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
