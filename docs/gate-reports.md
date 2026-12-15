<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Gate reports and the proof registry

Part of [Code quality tooling](code-quality-tooling.md). The sections below moved here from that page unchanged; its headings stay behind as pointers, so existing links keep working.

## Gate proof registry (`gate-registry`)

`linux/scripts/verify_gate_registry.py`, preflight slug `gate-registry`, allowlist
`linux/scripts/gate-proofs.allow`, generated page
[`code-quality-gates.md`](code-quality-gates.md). It is the meta-gate: every other
slug in `preflight.sh` must be provable, and the table that says so is derived,
never typed.

**Why it exists.** The failure this repo keeps finding is a check that looks green
while proving nothing — the same failure the `mutations` gate exists for, one level
up. A gate with no suite and no mutation is exactly that risk, and nothing used to
count them. This gate counts them, freezes today's unproven set, and refuses to let
it grow.

### What it derives

It parses `KNOWN_SLUGS` and every `run_check <slug> "<name>" <command>` line, and
for each slug emits: script, allow files, proving suites, proving mutations and
hook tier. `KNOWN_SLUGS` and the `run_check` set disagreeing is a hard error, not a
partial table; so is more than one surviving `run_check` line for one slug.

Resolving the **script**:

- the first token that ends in `.py`/`.sh` and is a repo file — a *file gate*;
- otherwise the last shell function the command names, resolved to its defining
  file — an *inline gate*. Several files may define that name, so the tie-break is
  `preflight.sh` first, then a file the `run_check` command itself names, and only
  then alphabetical. The function's line extent is kept, so the allow-file scan
  sees the function body and not the whole host file;
- the `if [ -f X ]; then run_check … else run_check … MISSING` pair collapses to
  the real arm.

### Proof rules

These are printed in the generated page's intro too, because a reader's first
question is always "why does *that* suite count?".

- **A suite proves a gate by mentioning its needle.** The needle is the script
  basename for a file gate and the **function name** for an inline gate. The match
  is a left-bounded word (`(?<![\w.-])needle\b`), not a substring: a suite naming
  `not-delta.sh` does not prove `delta.sh`.
- **Why a mention and not "the suite executes the script".** Suites here
  legitimately *copy* a gate into a throwaway tree and run it from there. An
  execution-based rule would report the best-tested gates as unproven. The
  price is stated openly: an incidental mention counts. The `mutations` gate is
  the backstop that turns a mention into evidence.
- **Why the function name for an inline gate.** An inline gate's script column
  is its host file, usually `preflight.sh`. Eleven other suites mention that
  file in passing, and four did when this rule was written. Keyed by the file,
  `crlf-guard` read "proven" while neutering its awk pattern survived all four.
  Keyed by `check_crlf_guard`, only `tests/test-crlf-guard.sh` counts.
- **A `mutations.json` entry is credited to the gate its id prefix names.** Ids
  are `<slug>.<kebab>`. The entry is credited only when its `target` is one of
  that gate's own files. Those are its script, a module that script `import`s,
  a helper a `.sh` gate runs as a separate program, or a subject it loads: a
  PowerShell module it passes to `Import-Module`, or a `.json` it reads by default
  (`${1:-path}`). A `.json` the gate only names is not its own. A call site also counts,
  meaning a file the gate does not own that names the gate's script, in an
  entry whose `test` runs one of the gate's own suites. The prefix is the claim
  and the target is the evidence. Both must agree, so no entry can prove two
  gates.
- **Why not "the suite that proves this gate runs it".** That was the first
  rule, and it was circular. "proves" is mention-based. Three suites mention
  `verify_code_size.py` only because they `cp` it into a fixture as a
  *dependency* of the gate they actually test. `code-size` therefore claimed 7
  mutations owned by `gate-registry`, `code-complexity` and `dead-functions`.
  Keying on the id ended it. `shellcheck`, `artifact-parity` and `stage-graph`
  lost the mutation half of their proof (all three keep a suite, none dropped
  to UNPROVEN).
- **The convention is enforced in both directions, over every entry.** The rule
  is about the ID, not about which files happen to be registered. A prefix that
  names a preflight slug is a claim of ownership. It fails unless the `target`
  is one of that slug's own files or a call site credited to it (the rule
  above). That holds over an ordinary build script just as much as over another
  gate's file. A prefix that names no slug fails when it pins a registered
  gate's file at all, because that entry belongs to the gate under the gate's
  name. Otherwise it must be a declared descriptive family. A typo'd or copied
  prefix would otherwise stop proving anything in silence, which is the exact
  failure this whole gate exists to catch. The message names the prefix, the
  target and who does own it. The escape is a freeze under the `mutation-id:`
  namespace in `gate-proofs.allow`, which ratchets down like the slug list.
- **Why not "every id must start with a slug".** Many entries pin ordinary
  build scripts no gate owns (`wheels.`, `qairt.`, `boot.`, `sccache.`, …).
  Forcing those under a slug would put false credit in a generated table. They
  keep descriptive prefixes, declared once as `mutation-family:` lines, so an
  invented or misspelled namespace still fails loudly, and a family nothing
  carries any more reads STALE.
- **The hook-tier column follows the hooks, not one string in them.** Every
  versioned hook under `linux/host-config/git-hooks/` counts, pre-push
  included, and the widest scope wins. `hook+CI` = the slug is listed in
  `_FAST_SLUGS`, so the whole gate runs on every commit. `hook (whole tree)+CI`
  = a hook names the gate at its top level and runs it unconditionally
  (`mutations`, via pre-push). `hook (scoped)+CI` = a later hook block hands
  the gate the staged file list (`shellcheck`, `shellcheck-warnings`).
  `hook (whole tree, when relevant)+CI` = a block runs the **whole-tree** gate
  but only fires when the commit touches its inputs (`doc-dupes`, behind
  `[ -n "${_staged_md}" ]`). `CI` = preflight and CI only. The two block tiers
  are not interchangeable to a reader. One says "only what you staged was
  checked", and the other says "everything was checked, this time". A block is
  scoped when its body expands the guard variable or passes `--changed`.
  Otherwise it is whole-tree. The needle is the same one the suite scan uses,
  so `not-delta.sh` in the hook does not promote `delta.sh`.
- `script-tests` and `mutations` are **by construction**: they *are* the proof
  machinery, so they can never read UNPROVEN.

### The allowlist

`gate-proofs.allow` is a **set metric** under the two-way rule (see
[The allowlist contract](gate-operations.md#the-allowlist-contract)). A slug
with no proof that is not frozen is NEW and fails. A frozen slug that has since
gained a proof is STALE, and its line must be deleted. The list only ratchets
down. The baseline held 15 of 33 slugs. The four gates added that same day all
shipped with a suite, so none of them is on the list. Lines prefixed
`mutation-id:` are the second namespace, counted and reported on their own
line: mutation ids that break the `<slug>.<kebab>` convention. The check found
two such ids: `shellcheck-warnings.pin-only-path-bin` and
`shellcheck-warnings.list-files-first`, both pinning `lint-shell.sh`, which
`shellcheck` owns. Both were renamed to `shellcheck.<kebab>` in
`mutations.json`, and their freezes were deleted in the same change. Renaming
without deleting reports STALE. Deleting without renaming reports the prefix
that cannot own it.

Lines prefixed `mutation-family:` are the third namespace and are NOT debt.
They declare descriptive prefixes for implementation files no gate owns. At the
time, 16 were declared, covering 43 ids. An undeclared prefix fails as NEW. A
family no id carries any more is STALE. If a family name is ever adopted as a
preflight slug, every id under it starts being judged by ownership, and the
declaration goes stale in the same run. The file therefore holds three counts
(frozen slugs, `mutation-id:` freezes and `mutation-family:` declarations),
which the gate prints live on every run.

The five ids frozen here were the shape the file-ownership model could not then
express. Four `mutations.*` ids pinned that gate's CALL SITES in `preflight.sh`
and the pre-commit hook. `python-lint.heredoc-python-decision` pinned
`extract_embedded_python.py`, the helper `lint-python.sh` shells out to. The
registry now credits both shapes (`calls_the_gate()`, `shelled_out()`), so all
five are credited and their freezes are gone. The last one left after that.
`shared-config.exact-mode-is-declared-in-the-manifest` pinned
`shared/config/shared-assets.manifest`, a data file no ownership edge reaches.
It is now `shared-assets.exact-mode-is-declared-in-the-manifest`, in the
declared `shared-assets` family, with the same edit and test. No `mutation-id:`
row is left.

The cheapest proof per slug, by shape — the recipes that emptied the list (every
slug below is proven now; see
[The two that stay frozen, with better reasons](gate-history.md#the-two-that-stay-frozen-with-better-reasons)):

- **Tree-consistency checkers** (`copy-coverage`, `critical-fixes`,
  `patch-integrity`, `arg-consistency`, `mirror-consistency`, `runtime-paths`,
  `android-parity`, `pkg-names`, `version-snapshot`). Each gets a fixture tree
  with one planted offender and one clean twin. The suite asserts the exit code
  *and* the message, because most vacuous tests assert only the message.
  `stdout-returns` left this list by being written that way. It is the worked
  example below.
- **Third-party linter wrappers** (`dockerfile-lint`, `workflow-lint`,
  `secret-scan`): the wrapper is what is untested, not the linter. Feed it a file
  the linter must reject and assert the wrapper propagates a non-zero exit.
- `doc-dupes`: mirror `tests/test-code-dupes.sh`.
- `sbom`: assert `--check` fails on a hand-edited SBOM, the way this gate asserts a
  hand-edited registry fails.

### `crlf-guard`, the worked example

`linux/scripts/verify-shell-eol.sh [<root>]` is called by preflight's
`check_crlf_guard` on the hub, and by `run-lint-gates.sh` on a consumer. It
asks `lint-shell.sh --list-files` which of the tracked files are shell scripts.
It reads `git ls-files --eol` over exactly those, and it fails naming every one
whose **working-tree** bytes carry CR. With `--staged`, which is the consumers'
commit hook, it reads the `i/` column of the staged scripts instead. Those are
the bytes the commit carries.

**Which column decides.** `git ls-files --eol` prints
`i/<eol> w/<eol> attr/<attr>`, which is the index shape and the working-tree
shape. Only `w/` counts here. Buildkit builds from the working directory
(`--local=context=.`), so a file that is `i/crlf` but `w/lf` ships LF bytes and
is not an offender. Flagging it would be a false positive on any tree
mid-`git add`. A file missing from the working tree prints an empty `w/`
column, and it is likewise not an offender.

**Which files are in scope.** The pathspec used to be `-- '*.sh'`. That cannot
see an extension-less script on a shell shebang, including
`linux/host-config/git-hooks/pre-commit`, the hook that runs this very gate.
The neighbouring `shellcheck` gate admits those files explicitly, so the repo
held two gates with two different answers to "what is a shell script". There is
now one owner: `lint-shell.sh --list-files`, the same scope the shellcheck
warning ratchet consumes. Feeding it `git ls-files -z` classified the whole
tracked tree in ~68 ms, which is inside the budget for a `_FAST_SLUGS` member.
A tracked file that is not a shell script (prose, a patch, a fixture) may carry
CR and is not an offender.

**Which shapes are offenders.** `w/crlf` is only emitted when *every* line ends
CRLF. The realistic accident, an editor or a merge that rewrote *some* lines,
is `w/mixed`. A bare CR with no LF after it makes git report `w/-text`. All
three put a `\r` into a line bash will execute, which is exactly the container
failure `$'\r': command not found`. `w/-text` is also git's shape for a
genuinely binary file, which a tracked `*.sh` never legitimately is, so it is
flagged too. `w/none` (no line endings at all) and `w/lf` are clean. The awk
therefore splits the eol prefix into fields and compares the second one. It
does not substring-match the whole prefix, because an `attr/` value sits in the
same tab-delimited field and must not be able to vote.

`tests/test-crlf-guard.sh` extracts the function with `t_fn_src` and runs it
inside throwaway git repos, one per shape. LF-only passes. Wholly-CRLF,
one-CRLF-line-among-LF (`w/mixed`) and a lone CR (`w/-text`) are each named
with their shape and return 1, while the LF sibling is not named. `w/mixed` is
still caught under a `.gitattributes` `*.sh text eol=lf` pin, because that
attribute normalises the *next* checkout, not the bytes on disk now.
CRLF-in-index-with-LF-on-disk and a deleted file both pass. An extension-less
`git-hooks/pre-commit` is caught, while an extension-less `NOTES` is not. A
directory that is not a repo, or a tree with no `lint-shell.sh` to answer the
scope question, returns 1 printing `__git-ls-files-FAILED__` instead of reading
as clean. The `.gitattributes` pins documentation, workflow YAML, docs-site
templates and GPU fixture sources to LF, because those tests compare full lines
under WSL.

That last guarantee holds **only under `pipefail`** — a failing stage fails the
pipeline only because `preflight.sh` sets `set -uo pipefail`. The suite used to
hard-code those options when it ran the extracted function, so deleting `pipefail`
from `preflight.sh` survived every suite in the tree. It now *derives* the options from
`preflight.sh`'s own `set -` line and asserts that line pins `pipefail`, which puts
the dependency where it lives; `crlf-guard.pipefail-pin` proves it.

Seven mutations pin it. Every suite that merely mentions `preflight.sh`
survived all of them. `crlf-guard.pattern-neutered` replaces the awk condition
with `never-matches`. `crlf-guard.mixed-blind` drops the `w/mixed` arm, which
was the original bug. `crlf-guard.lone-cr-blind` drops the `w/-text` arm.
`crlf-guard.index-column` reads `i/` instead of `w/`.
`crlf-guard.scope-sh-suffix-only` goes back to the `'*.sh'` pathspec.
`crlf-guard.scope-not-classified` takes every tracked path instead of asking
the owner. `crlf-guard.pipefail-pin` changes `set -uo pipefail` to `set -u`.

**A former limit, closed in the scope owner.** `lint-shell.sh` sniffs the
shebang with `head -n 1` and strips the CR before matching. So a *wholly* CRLF
extension-less script (`#!/usr/bin/env bash\r`) is in scope for this gate and
for `shellcheck` alike, and `shellcheck.crlf-shebang` pins it. The fix was one
edit in `lint-shell.sh`, that gate's scope owner, not a second classifier here.

#### Every shebang file is pinned LF

The bytes check above only fires on a clone that already has the CR, and a
Linux runner never does: git checks out LF there whatever the attributes say.
On a Windows clone with `core.autocrlf=true`, every file that has no `eol=lf`
or `-text` attribute is checked out CRLF. A `#!` file among them breaks when it
runs, in any interpreter. The extension-less python3 fixture
`tests/fixtures/webgpu-native/node` broke `test-onnx-wasm-passes.sh` and
`test-onnx-web-cache.sh` that way: `env: $'python3\r': No such file or
directory`. Both suites passed in CI and from a WSL clone, and failed in the
same CI image from the Windows clone.

So preflight runs the guard with `--shebang-attrs`. It reads the first line of
every tracked regular file and fails naming each `#!` file whose
`git check-attr text eol` resolves neither `eol: lf` nor `text: unset`. The fix
is a `text eol=lf` rule in `.gitattributes`. The check grades attributes, not
bytes, so it fails on the Linux runner too. `run-lint-gates.sh` passes no flag,
so a consumer's guard is unchanged. It costs about a quarter second on an ext4
clone.

`tests/test-crlf-guard.sh` clones a fixture with `core.autocrlf=true` and shows
the unpinned shebang gain a CR and the pinned one keep LF. It names an unpinned
file, a path with a space, and clears an `eol=lf` and a `-text` pin.
`crlf-guard.shebang-attr-blind` counts every file pinned.
`crlf-guard.shebang-attr-unset-only` drops the `-text` arm.
`crlf-guard.shebang-path-split` cuts the path one character short, which names `tool:`.
`crlf-guard.shebang-attrs-not-asked` drops the flag from preflight.

It does not see an untracked file, or a CR that a tool writes into a pinned
file. The bytes check catches the second one, for shell scripts only.

### Flags

| flag | use |
| --- | --- |
| *(none)* | check mode — fails on a stale page, a NEW unproven slug, or a STALE frozen line |
| `--write` | regenerate `docs/code-quality-gates.md` |

The page is data, not prose: regenerate it, never hand-edit it. It must be
regenerated whenever a slug, a suite name, a mutation entry or the hook's
`_FAST_SLUGS` changes.

### Known limits

- Mention-based proof is a heuristic. A suite that names a gate and asserts nothing
  about it still counts; only the `mutations` gate can tell the difference.
- Only slugs wired into `preflight.sh` are visible. A checker that exists but is
  not wired in is invisible to this registry.
- The hook-tier column sees `_FAST_SLUGS` and any hook — a guarded block or its
  top level, in any versioned hook — that *names* the gate.
  A hook that ran a gate without naming its script or its inline function — behind
  a variable, say — would still read CI-only.
- Scope is read from the block, not from the gate's own argument parser. A block
  that named the gate and then scoped it through some third spelling of "the
  staged files" would read whole-tree.

Pinned by `tests/test-gate-registry.sh` over a thirteen-slug fixture plus
`ordinary.sh`. That is a build script no `run_check` registers. The suite
covers one case per shape, and the shapes are these. A file gate can be proven
by a suite, by its own mutation, or by an inherited mutation credited by id
prefix. Other cases are the same import under another gate's prefix, an
unproven gate, and a `[ -f ]` fallback pair. An inline gate appears in
`preflight.sh`, in a sourced lib, or with a same-named stub in a lib nobody
sources. Others are a gate run whole-tree by a staged-docs block, a gate scoped
by `--changed` rather than the guard variable, a gate named at the top level of
a second hook (`pre-push`), and a by-construction gate. The suite also pins the
shelled-out-helper and call-site credit rules. It pins the `mutation-id:` and
`mutation-family:` ratchets in both directions, along with all three convention
breaches they catch. It also pins 32 in `tests/test-crlf-guard.sh`, and 28
entries (`gate-registry.*`).

## Python test report integrity

`linux/scripts/02-toolchain/python/verify-test-reports.py` is called after every
successful stable `ci_tests.sh` pytest leg. It requires a JUnit report with at least
one passing test and a Cobertura report with measured, covered package lines. The
driver removes prior XML for that leg before pytest, so stale output cannot certify
a new run. Pass `coverage-min` to `python-ci-linux.yml` to require a percentage; the
default `0` still rejects zero covered lines. The check accepts skipped tests when
another test passed. Experimental legs annotate failures. Run it separately with
`python3 linux/scripts/02-toolchain/python/verify-test-reports.py --junit
logs/test-results/report-3.15.xml --coverage logs/test-results/coverage-3.15.xml
--min-coverage 70`. The fixture suite checks missing, malformed, empty and low reports;
it cannot prove that test assertions cover important behavior.

## Generated quality reports

Build transcripts, resource measurements, test results and coverage reports live under the
Git-ignored `logs/` directory. Linux and Windows Python CI put their reports in
`logs/test-results/`; Linux stage logs use `logs/build-logs/`, and Windows BuildKit uses
`logs/windows-build-logs/`. The docs build copies selected reports into its generated site
assets for publication. The live `chain-status*.json` files remain at the repo root because
the chain reads them there. PowerShell complexity JSON belongs under ignored
`logs/code-quality/`.
The Windows test runner writes a JSON summary for each parent run to
`logs/windows-tests/summary-<timestamp>-<pid>.json`; child runs do not write durable copies.
An explicit child `-ResultFile` creates its parent and fails on a write error, so a
fresh mutation mirror can run the actual PowerShell baseline before testing a mutant.
Recipes invoke that runner directly: a Unix `mkdir -p ... &&` prefix fails under
Windows command parsing before any baseline assertion runs.

## Measurements as JSON

`verify_code_size.py`, `verify_code_complexity.py`, `verify_code_dupes.py` and
`verify_hub_reuse.py` accept `--json PATH`. Without it, their output and exit status are
unchanged. With it, they also write one record through `gate_scope.write_json`. A missing
parent directory is created. A write error exits 2.

| key | content |
| --- | --- |
| `schema_version` | `1`; a renamed or removed key raises it |
| `scanner` | `code-size`, `code-complexity`, `code-dupes` or `hub-reuse` |
| `root` | the absolute tree that was graded |
| `limits` | the thresholds the counts use |
| `totals` | counts for the whole scan |
| `files` | the same counts per repo-relative path |
| `report_only` | present only with `--extra-languages`, in the same shape |
| `items` | code-dupes and hub-reuse only: one `path`, `line`, `other`, `shingles` record per pair, most shingles first |

| scanner | `totals` | per file |
| --- | --- | --- |
| code-size | `files`, `functions`, `oversized_functions`, `oversized_files` | `functions`, `oversized_functions`, `lines`, `oversized_file` |
| code-complexity | `files`, `functions`, `over_limit`, `over_cc`, `over_nesting` | the same, without `files` |
| code-dupes | `files`, `units`, `pairs`, `findings`, `allowed`, `allow_rows`, `suppressed` | `units`, `pairs` |
| hub-reuse | `pairs`, `consumer_units`, `consumer_scripts`, `hub_scripts`, `synced`, `suppressed` | `units`, `pairs` per consumer script |

The counts are measurements, not verdicts: `oversized_*`, `over_*` and `pairs` ignore the
freeze files. They equal the `--report-only` lines, and `functions:`/`files:`/`cc:`/`nesting:`
in gate mode. A code-dupes file pair counts once for each of its two files, so per-file
`pairs` do not sum to the total. Complexity lists only files that hold a function.
`--explain` and `--baseline` refuse `--json`. `test-scanner-json.sh` checks each total
against the text verdict on a fixture tree.

### Extra-language readers (report-only)

`--extra-languages` adds units that never change the exit status:

- `verify_code_size.py` prints `REPORT-ONLY:` for each Rust (`.rs`), Dart (`.dart`) and C/C++
  (`.c .cc .cpp .h .hpp .ixx`) function over `FUNCTION_SIZE_LIMIT`, and a total line. A Dart
  `main()` in a `*_test.dart` file is a `test body` and counted apart (`oversized_test_bodies`): its
  length is the number of tests in it, not product code.
- `verify_code_dupes.py` indexes Python files apart from the gated kinds and prints file pairs
  over the threshold. Units are outermost functions, with decorators, and blank-line chunks.
  Comments are dropped and strings reduced before shingling. A shell or PowerShell count
  cannot move.

No complexity reader exists for these languages. Complexity stays Python and shell, with
PowerShell in `Invoke-CodeComplexity.ps1`.

`linux/scripts/lang_units.py` holds the readers. It is standard-library Python
and is imported only with the flag. It blanks comments and literals, with
newlines kept. That covers nested `/* */` in Rust and Dart, raw strings in Rust
(`r#"…"#`) and C++ (`R"d(…)d"`), Dart `${…}` interpolation, char literals, Rust
lifetimes and C++ digit separators. It then walks braces. A function body is
counted, not descended. A namespace, class, `impl` or `mod` body is descended.
A C++ member initialiser list is a single `:` after the parameter list. So a
`::` in a trailing return type and an access label's colon start none. Until
that was fixed, both did, and the reader swallowed the functions after them.
Blind spots:

- macros and preprocessor-split headers (`#if` around a signature);
- K&R C parameter lists;
- Dart `=>` bodies, which have no braces;
- C++ brace member initialisers other than `Foo() : a{1} {`;
- Python files the running interpreter cannot parse.

`test-lang-units.sh` pins hand-counted fixtures for each language.

**The one graded number.** The scanner's exit status never moves, but
`quality-report.sh --compare` grades `functions_over_80_lines_extra_languages`
(class `code`). A new oversized Rust, Dart or C/C++ function, with test bodies
left out, reads `regressed`. The Python duplicate units, file size and
complexity for these languages stay report-only.

## quality-report

`bash linux/scripts/quality-report.sh --root . [--compare FILE|previous-develop] [--offline]`
measures one checkout and writes three ignored files under `logs/code-quality/`:
`measurements.json`, `queue.md` and `summary.md`. A consumer runs it through its one-line
`scripts/linux/quality-report.sh`. It runs no tests and no builds: test, coverage and
mutation numbers come from files the lanes already wrote.

`measurements.json` holds `schema_version` (1), `repo`, `sha`, `hub_sha` and
`tools` (Python, git, Ruff, ty and pwsh versions). It also holds the `declared`
docs and outputs, and the `baseline` it compared with. For each metric it holds
a `value`, `unit`, `better` (`lower` or `higher`), `class` (`code` is graded,
`report` is not), `source` command and `status`. For a set, it also holds
sorted `members`.

**Tree metrics**, from the checkout wherever it runs:

| metric | source |
| --- | --- |
| `ruff_findings`, `ty_diagnostics` (`ty_unresolved_imports`, report) | `python-static.sh --report-only`, with ty given an empty `VIRTUAL_ENV` so host packages cannot resolve imports |
| `duplicated_blocks` (`python_duplicate_blocks`, report) | `verify_code_dupes.py --json`, `totals.pairs` |
| `hub_reuse_pairs` | `verify_hub_reuse.py --json` against the hub holding the script; not collected in the hub itself |
| `functions_over_80_lines` (`…_extra_languages`, graded, Dart test `main()` left out) | `verify_code_size.py --extra-languages --json` |
| `functions_over_complexity_15` | `verify_code_complexity.py --json`, `totals.over_cc` |
| `powershell_complexity_findings` | `Invoke-CodeComplexity.ps1 -JsonPath` over every tracked `.ps1`/`.psm1` |
| `allow_rows.<file>`, `allow_budget_total` | rows per tracked `*.allow`; budgets summed from `quality_allow.iter_rows` where every row has a count |
| `suppressions.<marker>` | one set per marker in `quality_report_text.MARKERS`, over tracked files outside prose, JSON and `third_party/`; string literals in Rust, Python, shell, Dart and C/C++ do not count, nor a Rust attribute (`rust_allow`, `rust_ignore`) in a comment |
| `agents_md_lines`, `readme_lines` (report) | line counts |
| `agents_drift_findings` | [`verify_agents_drift.py`](readme-and-docs-gates.md#agents-drift-agents-drift) `--root . --json PATH` (`totals.findings`); not collected until the pinned hub carries that script |

A set member is `path|marker|whitespace-normalised line|n`, where `n` counts earlier identical
lines in the file. A moved line keeps its key; a new member regresses even when the count holds.

**`quality-report.toml`** (tracked, optional in the hub) holds every repo specific:

- `[docs] build_list` and `source`: the docs build list file; a declared file that is missing
  makes the run incomplete.
- `[[output]]` rows (`kind` benchmark, golden or latency, `path`, optional `artifact`): recorded
  in `declared` for other readers.
- `[[artifact]]` rows: `name`, `kind`, `path` glob, optional `artifact` name
  glob and `workflow` file. The kinds are these. `junit` gives
  `tests_passed.<name>` and `tests_skipped.<name>`. `coverage` takes `format`
  `cobertura`, `lcov` or `json` (coverage.py, llvm-cov or gcovr summary), and
  gives `line_coverage.<name>` and `branch_coverage.<name>`. `mutation` gives
  `mutations_selected.<name>` and `mutations_caught.<name>` from
  `verify_mutations.py` report lines. `clang-tidy` gives `clang_tidy.<name>`, a
  `file|check` set. `count` gives `<name>`, lines matching `pattern`, located
  through `location`.
- `[perf]` and `[[perf.command]]`: the `--perf-host` latencies
  ([declaration](fleet-health.md#perf-host)).
- `[[metric]]` rows: `kind = "pattern"` (a regex over tracked files under `paths`, filtered by
  `include` and `exclude` globs, set-valued) or `kind = "ruff"` (the locked Ruff over `paths`
  with `config` overrides). A pattern row with `max` is also a gate:
  [pattern limits](shell-and-container-gates.md#pattern-limits-pattern-limits).

An artifact source is read from the checkout first. Otherwise, unless `--offline`, the GitHub CLI
downloads the newest matching artifact of a run at the same SHA. No file, no run or no login
gives `not-collected`, never 0 and never held. A download the artifact store refuses is tried
three times, 5 s apart (`quality_report_github.download`); one that still fails leaves the
verdict `incomplete`, as before. An API lookup is not tried again.

**Output and exit status.** Exactly one
`quality-report: verdict=<ok|regressed|incomplete> regressed=<n> improved=<n> metrics=<n>` line,
a `compare:` line, one `REGRESSED <metric> <before> -> <now>` line per regression and one
`not-collected: <metric> (<reason>)` line per metric without a value. Exit 0 is ok, 1 regressed
and 2 incomplete. Incomplete means a collector's tool is missing or failed, or a present input
(the toml, a compare file, a found artifact, a scanner record) is malformed. Only collected
`code` metrics that the baseline also collected are graded.

`--compare previous-develop` takes `measurements.json` from the newest unexpired
`code-quality-measurements` artifact of a successful develop run other than the current one.
Having none yet is not a problem; a failed GitHub lookup or download is.

`queue.md` lists, for every nonzero lower-is-better `code` metric, up to ten
`path:line` items, worst first. Those are ranked by the most shared shingles,
the longest or most complex function, the largest budget, or the file with the
most findings.

**CI.** `code-quality-report.yml` takes `quality-report: true` (default false). It installs
uv, runs the script with `--compare previous-develop`, appends `summary.md` to the step summary
and uploads `measurements.json` and `queue.md` as `code-quality-measurements` for 90 days. The
job fails on exit 2, or on exit 0 or 1 without the matching verdict line; a regression is
reported, not enforced. Lane artifacts of the same push are often still running, so their
metrics are commonly not collected there.

Blind spots: suppressions are literal marker text, so another spelling is not
counted. Other languages (PowerShell, YAML, TOML) are read with their strings.
`summary.md` is not graded. A metric absent from the baseline is not graded.
Nothing attributes a change to a commit. `--perf-host [--update-baseline]`
instead runs the repo's declared latencies in the CI image against a per-CPU
baseline: [`fleet-health.md` § perf-host](fleet-health.md#perf-host).
`test-quality-report.sh` covers a rise, a fall, a direction, a set swap, a
moved set member, a missing collector, an absent artifact, a malformed compare
file and the queue.

Benchmark-history fetch fixtures bind the private CLI resolver to their fake
and invoke that script explicitly through Bash. The Python subprocess boundary
rejects other commands, so Windows cannot silently select an installed `gh.exe`.
This replay checks pagination, retry and report behavior, not CLI authentication
or the live artifact service. Run the complete suite on Linux; Windows fetch
controls do not grade Criterion's host-dependent path rendering.
