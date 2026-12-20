<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# README and documentation gates

Part of [Code quality tooling](code-quality-tooling.md). The sections below moved here from that page unchanged; its headings stay behind as pointers, so existing links keep working.

## README length (`readme-length`)

The README rule holds a root README to 100 lines, badges included, 700 words and 160 characters a
line ([`repository-family.md` § The README rule](repository-family.md#the-readme-rule)).
`linux/scripts/verify_readme_length.py` checks all three and names the rule's page. A missing
`README.md` fails too.

Fix a finding by moving a procedure, table or piece of history to `docs/` and linking it:

- `lines`: over 100 lines fails at once. No census row can hold it.
- `grew`: move the new detail to the page that owns it.
- `fell`: lower the row in the same commit with
  `python3 linux/scripts/verify_readme_length.py --write`. It lowers rows and deletes a row that
  reached its limit. It never raises or adds a row.
- `over the … a README without a row may have`: shorten the README until it fits.

| metric | what it counts | limit |
| --- | --- | --- |
| `words` | tokens that hold a letter or a digit | 700 |
| `long-lines` | lines over 160 characters | 0 |
| `overflow` | the characters past 160, summed over those lines | 0 |

- Lines: newline characters, plus an unterminated last line, as an editor numbers them.
- Exempt lines: a line of badges, and a line that is one link (alone, in a list item, as an
  autolink, a bare URL or a link definition). They count neither words nor width.
- The badge block: the generated block from `<!-- readme-badges:start -->` to the next
  `<!-- readme-badges:end -->`, markers included, counts as one line and neither words nor width. A
  start marker without an end below it exempts nothing.
- The census: a README over a limit has a row for that figure, in the format of the `doc-prose`
  census. A row may only fall. A figure without a row meets its limit. A row at its limit, or a
  row of another page, fails until `--write` deletes it.

Where it runs:

- Here as a preflight slug in the commit hook's fast set, against
  `docs/scripts/readme-length.census`. The hub fails without its census.
- In every consumer through `run-lint-gates.sh`, so `lint-gates.yml` and the consumers' pre-push
  template run it. The line limit binds at once. Words and width only report until the consumer
  seeds `<root>/readme-length.census` with
  `python3 third_party/ANTfrastructure/linux/scripts/verify_readme_length.py --root . --seed`. A
  seed writes a row for each figure over its limit and refuses to overwrite a census.

The README's shape, graded in the same run against `docs/scripts/readme-structure.census` in the
hub, so a consumer needs no file to start:

| metric | what it counts | limit |
| --- | --- | --- |
| `highlights` | bullets under `## Highlights` | 6 |
| `paragraphs` | prose paragraphs before the first `##` section; HTML, badges and lines of links are none | 1 |
| `sections` | `##` sections other than Highlights, Quick start, Documentation and Contributing and contact | 0 |

- A row is `<repository> | <metric> | <value>`, the repository named by its `origin` remote. A figure
  may not grow past its row; a repository without one meets the limit.
- A fall passes in the consumer and prints a reminder: lower the row in a hub commit. The rows were
  seeded from each `develop` README on 2026-12-05.
- `--structure-census FILE` grades against another file, for the tests.

Not covered: any other README (`docs/`, `linux/llm-stack/`, a crate's), and the order of its
sections.

`tests/test-readme-length.sh` drives fixture repos and a fixture hub; `-k <section>` picks one
group. The `readme-length.*` mutations prove the three limits, the exempt lines, the ratchet in
both directions, `--write` and `--seed`, the missing file and census, and the `run-lint-gates.sh`
wiring.

## README badges (`readme-badges`)

The README rule puts the CI lanes' badges at the top of a root README
([`repository-family.md` § The README rule](repository-family.md#the-readme-rule)).
`linux/scripts/verify_readme_badges.py` holds the badges to the workflows, both ways:

- A file under `.github/workflows/` (`*.yml` or `*.yaml`) without a badge in `README.md` fails.
- A badge naming a workflow file that does not exist fails.

A badge is a link or image whose URL holds `actions/workflows/<file>/badge.svg`, GitHub's own, or
`img.shields.io/github/actions/workflow/status/<owner>/<repo>/<file>`, with or without a query.
The file name must end the path, so a badge of GitHub's dynamic workflows
(`github-code-scanning/codeql`, `dependency-graph/auto-submission`) names no file and is neither
required nor stale. A link to the workflow page alone is no badge.

Exempt:

- A workflow whose only trigger is `workflow_call`. It never runs on its own, so its badge would
  only say "no status". The gate reads the top-level `on:` as a mapping, a flow list or a scalar,
  with the stdlib YAML subset of `verify_workflow_conventions.py`. A workflow it cannot read needs
  its badge.
- A name in `<root>/readme-badges.allow`: one workflow file name a line, `#` starts a comment. The
  file is two-way. A row fails when its workflow has a badge now, when its file is gone, when
  `on: workflow_call` exempts it already, or when it repeats.

Where it runs: in every consumer through `run-lint-gates.sh`, beside README length. It is opt-in:
without `readme-badges.allow` it prints one line and passes, so no repository turns red before it
adds the file. An empty file turns it on with no exemption. The hub has no such file, so the gate
is off here and not a preflight slug.

Not covered: the badge's order, its label, its branch query, and whether the owner and repository
in the URL are this repository's, unless the README holds a generated block
([README badge table](#readme-badge-table-readme_badge_tablepy)).

`tests/test-readme-badges.sh` drives fixture repos; `-k <section>` picks one group. The
`lint-gates.readme-badges-*` mutations prove both directions, both URL forms, the dynamic-workflow
paths, the three `on:` forms, the opt-in, the four stale-row checks and the `run-lint-gates.sh`
wiring.

## README badge table (`readme_badge_table.py`)

`linux/scripts/readme_badge_table.py` writes a README's badge block. It is a centred table, one row per
group, and every family README carries one. The README length gate counts the block as one line:

```bash
python3 third_party/ANTfrastructure/linux/scripts/readme_badge_table.py --root . --write
```

- `--write` replaces the lines between `<!-- readme-badges:start -->` and `<!-- readme-badges:end -->`
  in `README.md`. Without both markers, in that order, it exits 2 and says where they go.
- `--check` exits 1 and prints the diff when the block differs from what `--write` writes.
- With neither, it prints the block.

The groups are Build, Release, Quality, Security, Tools and Community, in that order; an empty one has
no row. A workflow badge links the workflow page and shows shields.io's status with
`branch`, `label` and `style=flat-square`. `workflow_call`-only workflows and the rows of
`readme-badges.allow` get none.

The group: `RULES` in the script is one ordered table of patterns. The first match wins, tried on the
workflow's `name:` and then on its file name, and anything unmatched is Tools:

| Words | Group |
| --- | --- |
| on request, release: at the head of the name, anywhere in the file name | Release |
| security, audit, codeql, dependency, renovate | Security |
| lint, pins, code quality, mutation, static, format, powershell, quality | Quality |
| Linux x64, Linux arm64, Linux, Windows x64, Windows arm64, Windows, macOS, build, test, lane | Build |

A group lists its badges in the table's order, then by file name, so Linux x64 precedes Linux arm64.
A workflow whose group an override sets ranks by the first rule its label, then its name, matches,
of any group, so `Linux x64` moved into Build sorts with the Linux lanes. Matching none, it goes last.

The label is the name without a `· build + test` suffix (`Linux x64`). In Build a platform head is the
label (`Windows arm64 · test + wheels` is `Windows arm64`). Elsewhere, after a platform head it is the
rest (`Linux x64 · mutation gates` is `Mutation gates`), otherwise the head (`Release · every lane` is
`Release`). A workflow without a name takes its file name.

The branch is `--branch`, the override file's `branch`, `origin/HEAD`, then `develop`. A CI clone
has no `origin/HEAD`, so a repository whose default is not `develop` sets `branch` in the override
file. A workflow whose `push` names only `main`, and that has no pull-request trigger, reports `main`.
The repository is `--repo`, the override file's `repo`, the `origin` URL, then `GITHUB_REPOSITORY`.

The override file `.github/readme-badges.json` is optional:

```json
{
 "workflows": {"python-static.yml": {"label": "Python static", "group": "Quality", "branch": "main"}},
 "extra": [{"path": "github-code-scanning/codeql", "label": "CodeQL"}],
 "endpoints": [{"url": "https://raw.githubusercontent.com/o/r/gh-pages/badges/web.json", "label": "Web", "group": "Release", "link": "https://github.com/o/r/actions/workflows/on-request.yml"}],
 "community": false
}
```

An `endpoints` entry is a shields.io endpoint badge for a JSON file the repository publishes. Use it for
results that are not a workflow's, such as a lane that runs on request. The file has shields' schema:
`schemaVersion`, `label`, `message`, `color`. `url` must be `https://`. `label` is the alt text. `link`
defaults to the file. `group` and `branch` work as for `extra`.

`extra` badges GitHub's dynamic workflows, which have no file; they carry no `branch` unless one is
given. An override for a workflow without a badge, an unknown key, or the group Community exits 2.

The Community row is the family's: `shared/config/readme-community.json` holds the top-language
badge of `{owner}/{repo}` and the YouTube, X and PayPal links. `"community": false` drops it.

The `readme-badges` gate grades the block: when `readme-badges.allow` exists and the README holds the
start marker, a block that differs from `--check`'s, or that cannot be generated, fails.

`tests/test-readme-badge-table.sh` drives fixture repos; `-k <section>` picks one group. The
`lint-gates.readme-badges-table-*` mutations prove the grouping, the labels, the branch rules, the
overrides, the extras, the order, `--check`, the markers and the gate.

## AGENTS drift (`agents-drift`)

`linux/scripts/verify_agents_drift.py --root <consumer> [--json PATH]` fails when a consumer's
`AGENTS.md`, docs build list or `BACKLOG.md` no longer names what its tree holds. Exit 0 is clean,
1 has findings, 2 cannot grade (no `quality-report.toml`, a declared file missing, a malformed
manifest). `--json` writes `totals.findings`, `totals.checks` and the `items` rows
`quality-report.sh` reads as `agents_drift_findings`.

| check | fails on |
| --- | --- |
| `section5-workflow` | a tracked `.github/workflows/*.yml` that section 5 (Build, run, test), or its `[agents] workflows` page, does not name |
| `section5-script` | a `[project.scripts]` key, a Cargo `[[bin]]` or `src/main.rs` package, or an executable a CMake file both adds and installs, that section 5 or its page does not name |
| `section1-unit` | a top-level Python package, a Cargo crate, a Dart package at most two directories deep, or a first-level `Src/` or `src/` directory that section 1, or its `[agents] units` page, names by neither path nor name |
| `section1-link`, `section5-link` | a section whose list lives on an `[agents]` page but that has no Markdown link to that page |
| `headings` | the numbered headings of `shared/templates/AGENTS.md.template` missing or out of order |
| `duplicate-line` | a line over 40 characters repeated verbatim |
| `docs-page` | a `.md` or `.rst` page under `[docs] source`, outside `_`-prefixed directories, that `[docs] build_list` does not list by path or toctree entry |
| `backlog-lai` | an open `LAI-` ID of the pinned hub's [`language-ai.md`](language-ai.md) missing from `BACKLOG.md`, for the repo its letter maps to (A AccelerANTgine, O OxidANT, P OrchestrANT, F OmniAccelerANT, from the `origin` remote's name) |
| `parity-*` | a consumer's parity manifest or support matrix page that breaks [the parity rules](#parity-manifest-parity) |

- **Where it runs.** In the four AI consumers through `run-lint-gates.sh --agents-drift` and
  `lint-gates.yml`'s `agents-drift: true`, off for every other caller. Here as the preflight slug
  `agents-drift`, which only runs `duplicate-line` over the hub's `AGENTS.md`: the rulebook has no
  numbered sections.
- **Moving a list out of `AGENTS.md`.** A consumer may keep the unit list and the workflow and
  console-script list on a docs page instead of in sections 1 and 5:

  ```toml
  [agents]
  units = "docs/crates.md"
  workflows = "docs/ci.md"
  ```

  With a key set, the gate reads that page instead of the section, and the section must link the
  page with a Markdown link; a bare path is no link. An unknown key, or a page that is not there,
  stops the gate with exit 2. Without the table nothing changes, so a hub pin move breaks no
  consumer.
- **Not covered.** Prose accuracy: a stale sentence that still names the right file passes. A
  name counts wherever it stands in its section or page, and a CMake target built from a variable
  no literal `set()` or `project()` defines is not counted. The gate does not check that the
  linked page says what each workflow does.

Fix a finding by naming the thing where the check looks, or by deleting what no longer exists;
there is no allowlist. `tests/test-agents-drift.sh` takes group names so each `agents-drift.*`
recipe proves its check in under a second.

### Parity manifest (`parity`)

A consumer declares `[parity] manifest` and `matrix` in `quality-report.toml`. The manifest is one TOML file.
It has `[[target]]` rows (`id`, `name`, `accelerator`) and `[[feature]]` rows (`id`, `title`).
A `[cells.<target>]` table holds one cell per feature. A cell takes one of four forms:

- `{ test = ... }`: a tracked path, or `path::text` the file must contain; a string or a list.
- `{ test = ..., gap = ... }`: the test proves part, and the row closes the rest.
- `{ gap = ... }`: nothing proves it yet.
- `{ na = "why", approved = "<who> <YYYY-MM-DD>" }`.

A gap names an ID that `BACKLOG.md` keeps open, outside a ticked (`- [x]`) line. Deleting a done row
therefore fails every cell that still waits on it.

| check | fails on |
| --- | --- |
| `parity-schema` | `schema_version` not 1, a row without its fields, a duplicated ID, a cell table for an undeclared target or feature |
| `parity-cell` | a target without a cell for a feature, an empty or unknown-keyed cell, an n/a without a dated approval, an approval on anything but an n/a |
| `parity-test` | a test path that is not tracked, or a file without its `::text` |
| `parity-gap` | a gap ID the backlog does not keep open |
| `parity-matrix` | a page without the `<!-- parity-matrix:begin -->` ... `<!-- parity-matrix:end -->` block, or a block that is not the manifest's rendering; each contradicted cell is named |

`python3 linux/scripts/parity_manifest.py --root <consumer> --write` renders the block: features as rows, targets
with their accelerator as columns, `yes`/`part`/`no`/`n/a`, then the open cells with their rows and the n/a cells
with their approvals. Without `--write` it runs the same checks alone. `tests/test-agents-drift.sh parity` proves them.

## Consumer pages against the hub (`doc-dupes --against-hub`)

`docs/scripts/verify_doc_dupes.py --against-hub --root <consumer>` grades a consumer's tracked
pages against every tracked page of the hub the script ships in, records excluded, by the plain
mode's rule: a consumer paragraph and a hub paragraph sharing more than 12 eight-word shingles is a
copy, and a shingle held by more than five paragraphs is vocabulary. Only consumer ↔ hub pairs
count; pairs inside either tree are the plain mode's, which also pairs two paragraphs of one page
(a budget row names that page twice). In both modes a badge or image line is
markup, not prose, so the badge row every family README opens with matches nothing; so is
everything between the `readme-badges` markers, the table `readme_badge_table.py` writes.

- **Where it runs.** In every consumer, through `run-lint-gates.sh --ratchets`. Never in the hub,
  which is the reference: `--against-hub` without a consumer `--root` exits 2.
- **Off until seeded.** Without `<root>/doc-dupes-hub.allow` it says so, reads nothing and exits 0,
  so a hub git cannot list (the mutation mirror) never fails it; `--report` lists what it would
  find and still exits 0. An empty file turns it on. Rows are
  `consumer page | hub page | budget | reason`, in that order, budgeted at the measurement; a row
  whose overlap is gone fails.
- **Fixing a finding.** Replace the consumer's passage with a link to the hub page
  ([`INDEX.md`](INDEX.md) maps topic to page). Budget a pair only when the consumer must say it
  too, and say why.
- **Not covered.** A copy reworded below the threshold, code blocks and tables, and a hub
  passage restated in other words.

`tests/test-doc-dupes.sh` drives the mode against a fixture hub, and the aggregator's call; the
`doc-dupes.hub-*` mutations prove the off switch and its git-free short cut, the failure once seeded, the consumer-side budget,
the stale row, the cross-side rule, the refused hub root and the wiring, and
`doc-dupes.badges-are-not-prose` and `doc-dupes.badge-block-not-prose` the markup rule.

## Doc prose (`doc-prose`)

`linux/scripts/verify_doc_prose.py` holds the prose and the length of every tracked `.md` and
`.rst` page to its rows in a committed census. A value may only fall. The style and the budgets it
measures are in [`writing-docs.md`](writing-docs.md).

Fix a finding by its word:

- `grew`: rewrite the new text: shorter sentences, dates and ids to the records, no bold.
- `fell`: lower the row in the same commit with
  `python3 linux/scripts/verify_doc_prose.py --write`. It lowers rows and deletes the rows of pages
  that are gone. It never raises or adds a row.
- `over the … a page without census rows may have`: rewrite the page until it fits the limits.
- `over the 3000 a page without a words row may have`: split the page by topic or cut it.
- `its words row … is within the … limit`: a note; `--write` deletes the row.

| metric | per page |
| --- | --- |
| `avg-sentence` | words per sentence |
| `long-share` | percent of sentences over 30 words |
| `ids-per-k` | ISO dates, `D<n>` and `CON<n>` ids per 1000 words |
| `bold-per-k` | bold spans per 1000 words |
| `words` | every word of the file, as `wc -w` counts them, code and tables included |

- What counts as prose: paragraphs and list items. A sentence never runs across two of them, so
  a list item without a full stop is its own sentence, and a fragment under three words is none.
  Code fences, inline code, tables, headings, HTML comments, link targets and generated blocks are
  skipped. In reST, so are directives other than admonitions, literal blocks and simple tables.
- Short pages: a page with under 100 words of prose is not graded. A page under 1000 words
  counts as 1000 for the two rates per 1000 words.
- Not graded: `CHANGELOG*`, `BACKLOG*` and the other backlogs, archives, `decisions.md`, licence
  texts, `third_party/`, vendored and upstream trees, and a page whose first five lines say it is
  generated.
- A new page: without census rows, a page must stay within 22 words per sentence, 15 % of
  sentences over 30 words and 2 dates or ids per 1000 words. Bold has no fixed limit. A row for a new
  page is an exception, and only the owner grants one.
- The `AGENTS.md` budget: the hub's target is 3000 words, a consumer's 1500, and every run prints
  the distance. A file over its target has a words row that may only fall; without a row, the target
  is the limit.
- The page ceiling: every other graded page holds at most 3000 words. A page over it has a words
  row that may only fall, and `--write` deletes the row once the page fits. The census row
  `* | words | 3000` turns the ceiling on; no census may set it higher.
- A consumer census older than the ceiling has no `*` row, so its long pages only print a note.
  One command records them and turns the ceiling on, changing no row:
  `python3 third_party/ANTfrastructure/linux/scripts/verify_doc_prose.py --root . --seed-words`.
  The hub holds the ceiling with or without the row.

Where it runs:

- Here as the preflight slug `doc-prose`, in the commit hook's fast set, against
  `docs/scripts/doc-prose/`, one file per page (`docs/x.md` has `docs__x.md.census`, the `*`
  row `_all-pages.census`). The hub fails without it. Only one page's edits share a file.
- In every consumer through `run-lint-gates.sh`. It only reports until the consumer seeds
  `<root>/doc-prose.census` with
  `python3 third_party/ANTfrastructure/linux/scripts/verify_doc_prose.py --root . --seed`, which
  writes the `*` row and refuses to overwrite an existing census.
- `--report` lists each page's figures, longest sentences first.

Not covered: whether a sentence is true or clear, run ids and hashes, prose inside a table, and
Markdown's indented code blocks, which count as prose. The word count does not tell prose from code,
so a long code block counts against the ceiling; a page under 100 words of prose is not counted.

`tests/test-doc-prose.sh` drives fixture repos and a fixture hub; `-k <section>` picks one group.
The `doc-prose.*` mutations prove the splitter, the skipped parts, the exemptions, the ratchet in
both directions, `--write`, `--seed` and `--seed-words`, the limits at their edges, the word targets,
the page ceiling and its `*` row, and the `run-lint-gates.sh` wiring.

## Code-to-docs pointers (`doc-links`)

The comment rule above produces one artefact per shortened comment: a
`docs/<page>.md#<anchor>` pointer in code. Nothing renders them, so nothing else
notices when a page or heading moves.

`docs/scripts/verify_doc_links.py` therefore scans code as well as docs (one
owner for every kind of cross-reference): `linux/`, `docs/scripts/`, `.github/`
and the `Makefile`, all suffixes except `.md`/`.patch`/`.diff`. A pointer's page
must exist and its `#anchor` must be a heading slug or an `<a id="…">` in that
page. Anchors are matched **exactly** — code pointers are written by hand to a
known slug, so the prose-abbreviation tolerance of the `§` check does not apply.

When a heading is long or likely to be reworded, give it a stable id
(`<a id="qairt_headers_dir"></a>` above the heading) and point code at that
instead of the slug. `windows/` is not scanned: it is its own lane.

Fixtures for both failure directions live in
`linux/scripts/tests/test-doc-links.sh`; mutation `doc-links.code-pointers`
proves the scan is still running.

### Every page the site renders

It reads `docs/`, `README.md`, `AGENTS.md`, `CHANGELOG.md` and `BACKLOG.md`: the site's pages,
whose dead anchors the site build refuses. **Not covered:** a heading MyST slugs unlike GitHub.
Recipe `doc-links.backlog-is-a-site-page`.

### A section number with prose after it

The `§` check reads what follows the sign as a heading name, up to 70 characters or the
next `. , ; ) | " [ ]`. A sentence that goes on after a section number was therefore one
long name that no heading has, and the gate failed it with `(no such heading)`:

```text
`AGENTS.md` § 5 re-records the golden from five or more runs.
```

Such a reference passes when the page it names has a numbered heading with that number
(`## 5. Build, run, test`), the rule a bare `(§ 1a)` already follows on its own page. A
number no section carries still fails, and so does a renamed heading cited by name.

**Not covered.** Behind a number that still exists the words are not compared: a
reference to section 5 by its old title passes after that section was renamed. A number
that names a list item or an unnumbered heading still fails; write the heading's name.

Fixtures in `test-doc-links.sh`; recipes `doc-links.numbered-mention-passes` and
`doc-links.numbered-mention-number-checked`.

### The secret scan scans from inside the tree

`lint-secrets.sh` runs `gitleaks detect --no-git` with a **relative** `--source .`
after `cd`-ing into the scan root, and that is load-bearing rather than stylistic:
gitleaks matches an allowlist's `paths` regex against the path it *reports*, so an
absolute `--source` makes every path-anchored rule stop matching, silently.

`.gitleaks.toml` allowlists `^out/` — build logs and artefacts, which `.gitignore:4`
already keeps out of every commit, so nothing there can reach the thing this gate
grades ("what the NEXT commit would ship"). When the consumer-repo refactor swapped
the relative source for `--source "${SCAN_ROOT}"`, that anchor stopped matching and
the gate went from **2.42 GB in 3m37s, clean** to **8.22 GB in 12m48s with 10801
findings** — every one of them `ROCM_GPG_KEY_SHA256` in a gitignored build log, i.e.
the checksum of a *public* GPG key.

The same config excludes `logs/` and Python `__pycache__/`: script tests create
synthetic credentials and downloaded dependency code there while preflight slugs
run concurrently. These are ignored outputs, not source shipped by a commit.

Consumer support is unaffected: a consumer's own `.gitleaks.toml` anchors its paths
relative to its own tree too, which is exactly what scanning from inside gives it.

### The retry classifier: anchored statuses and transient registry failures

`_cross_stage_push_error_is_transient` (`01-core/cross-stage-build.sh`) decides
whether a failed stage is worth retrying, by grepping the log tail. Three defects
found by real chains, all now pinned by mutations:

* **Anchor every HTTP status to its status TEXT or to a `status:` label.** A bare
  `[^0-9]429[^0-9]` matched BuildKit's own elapsed-time prefix — `#15 429.0 <cmd>`
  — so any step that had been running 429.x seconds made the NEXT deterministic
  failure look rate-limited. A smoke that could never pass was rebuilt three times
  before the cap. The `(500|502|503|504)` arm beside it always required the status
  text and so never had the bug; that asymmetry is the tell. The same trap waits
  at 4290–4299 s, which is where a long LLVM step sits.
* **DNS belongs in the list.** A source-stage clone blip reading
  `Could not resolve host` killed a whole chain at `sdk-riscv64`; the STAGE
  BARRIER takes every arch down, so one failed lookup cost the run.
  `could not resolve host`, `temporary failure in name resolution`, `name or
  service not known` and `network is unreachable` are all retryable now.
* **Registry ingest locks are transient.** A concurrent layer upload can report
  `ingest ref … is locked: unavailable`; retry the cached push instead of
  rebuilding the stage.

They survived because `test-cross-stage-build-cmd.sh` STUBBED the classifier to
`[ "${TRANSIENT:-0}" = "1" ]`, so its regex had zero coverage while the file
looked well tested. Thirteen assertions now drive the SHIPPED function. **A stub of
the unit under test is not coverage** — `code-size.*` likewise drove fixtures
without seeing the real `SCAN` (`code-size.llm-stack-is-a-subject` now does).

### Generated data is not source, and git alone cannot say so

A benchmark result under OrchestrANT's `benchmarks/benchmark_results/` holds MODEL
OUTPUT. A model that writes a plausible `docs/<page>.md` link into its answer is
not making a repo reference, and two such lines once failed the gate with
findings nobody could act on. `_ignored_paths()` therefore drops output trees
before scanning, and `UNTRACKED_OUTPUT` names the ones this repo still has
(`linux/webserver/dist`, `linux/llm-stack/.env`,
`linux/llm-stack/ollama-binary.tar.zst`); under a consumer `--root` the gate
lists tracked files and applies neither.

It is a **floor under both answers**, not a git-free fallback, because git is
wrong here in two separate ways. Without `.git` — the mutation gate mirrors the
repo minus `.git` before mutating — `check-ignore` exits 128 and answers
nothing, which once turned 566 scanned files into 5,467. And WITH `.git`,
`check-ignore` never reports a **tracked** file, while `.gitignore` deliberately
re-admits dated run directories (`benchmark_results/*` then
`!benchmark_results/20*/`) so a run can be committed as a record. The first
commit to use that (`28280c43`, 68 files) put 66 model-output files back into
the scan while git reported nothing ignored at all. The answer is
`git ∪ UNTRACKED_OUTPUT`; `test-doc-links.sh` pins the two to be equal on the
real tree, which is what caught it.

### Header pointers must name a section

A pointer with no `#anchor` passes every check above and still rots: rename the
section it meant and nothing complains, because the page it names still exists.
That is CL4 in the backlog, and it was found the hard way — a header pointing at
the quarantined general-Linux cheat-sheet, a page that said nothing about the
script pointing at it.

A gate over **every** bare pointer is not worth having: re-derived on 2026-09-05
there are 463 code pointers, 197 anchored and **266 bare**, and most of the bare
ones are prose naming a whole page, which is not a broken reference. So the rule
is narrowed to where the house comment convention already promises an anchor —
the **header** of a `.sh`/`.py` file, meaning the first `HEADER_LINES` (10) lines.
A `page.md § Heading` on the line is not bare: the `§` check already validates
where that lands.

Of the **110** distinct file-header pointers measured on 2026-09-05, 96 name a
section, 6 use the `§` spelling, and **8** are bare — frozen two-way in
`docs/scripts/doc-header-pointers.allow`, keyed `<file>` + TAB + `<page>` so a
header moving within its block does not re-flag it.

**The 38 rows of debt the rule shipped with are closed.** The allow file opened at
45 rows in three groups, and the two that were debt are gone:

| group | then | now |
| --- | --- | --- |
| the page IS the subject | 7 | 8 — unchanged in kind, plus `verify_gate_registry.py`, whose page is its own generated output |
| into `refactoring-backlog.md` | 9 | 0 — each re-pointed at a durable page, because an OPEN entry is archived when it closes, so an anchor there is built to rot |
| into a large multi-subject page | 29 | 0 — one anchor each, at the section that actually owns the file |

Nine of those needed a section that did not exist yet, so the section was written
rather than the pointer bent to fit: three failure classes in `failure-modes.md`
(errexit suppressed inside an `if !` condition, an unreachable checksum probe
reading as "nothing to verify", a soname resolved by an `apt-cache` prefix guess),
four in `cross-build-verification.md` (the `01-core` layer table, the cross
gobject-introspection wrapper names, `gstreamer-env.sh`, and the wrapper
generation gate), one in `shared-script-libraries.md`, and one promotion of an
already-written paragraph — "Verify the shipped BYTES, never the push" — into the
heading it always deserved. **That is the point of the rule:** a pointer that
cannot name a section is usually telling you the doc has a hole, not that the
anchor is optional.

**And that class cannot come back.** `UNFREEZABLE_PAGES` in the gate makes a
header pointer at `refactoring-backlog.md` a finding whether it is frozen or not,
and the message carries the fix: re-point at the durable page. Freezing is what
the nine rows did, and every one of them rotted the way the group comment said it
would. Mutation `doc-links.header-open-backlog` proves the rule is live.

**Its blind spots, named.** The header window stops at line 10. Dockerfiles and
`.env` files sit outside the header rule (it reads only `.sh`/`.py` headers),
though their pointers are still checked for page and anchor. An anchor can resolve and still be the
wrong section for the file quoting it. And the 266 pointers living in ordinary
prose were declined on purpose, not overlooked.

**One consequence of the scan set, and it is deliberate.** The manifest and the
three allow files under `docs/scripts/` are inside this gate's own scope, so a reference
quoted in a mutation entry is held to the same rule as one in code. Break a
pointer there and the real tree goes red — which is why
`doc-links.flutter-checks-anchor` neuters the target *heading* rather than the
pointer text. `dead-functions` exempts the manifest; this gate does not, on the
grounds that a stale pointer is stale wherever it is written.

### Links a build resolves from another directory

DocumANTation's `data/book/chapters/11-template-demo.md` links `data/book/images/figure1.jpg`. pandoc
runs from the repo root with `--resource-path .` (`md2pdfLib/pandoc_builder.py`), so the PDF finds it;
read from its page it is `no such file`. `<root>/doc-link-roots.allow` declares such a root, one
`<page glob> | <directory>` row each (`fnmatch`, so `*` crosses `/`; the directory relative to the
root): a link its page does not resolve may resolve from that directory, for matching pages only, so
a README GitHub renders keeps page-relative links. Two-way: a row no link needs is `STALE`, and a
directory that does not exist is a finding. The hub declares none (its file would sit beside the
gate). Mutations `doc-links.link-roots-*`.
