<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Consumer inventory — proving who calls this hub

## Why a grep was not enough

Three deletions in this repository have had to be restored. Every one of them
was justified the same way: a search found no caller. The search was right about
the machine it ran on and wrong about the world — the caller lived in a
repository that was not checked out there.

That failure mode cannot be fixed by grepping harder. A hub cannot see its
consumers, so the list of them has to be **declared**, kept under review, and
walked from a clean clone every time the question is asked.

## The consumer inventory

Two files, one workflow.

The declared inventory names every active repository owned by Kataglyphis: the hub, the
[family](repository-family.md#the-repositories), other projects and forks, and the three
onnxruntime source mirrors. Archived
repositories are excluded because they cannot receive this live CI integration. ModelANT
and AssetANT remain named because their release/check workflows call hub actions.
The large LLVM fork makes the weekly clean-clone check more expensive, so its job has a
60-minute timeout; clone or scan failure remains fatal.
Path reachability is supplemented by the runtime [image acceptance](image-acceptance.md)
checks; a file that exists can still reject arguments or produce the wrong result.

| Piece | Path |
|---|---|
| The declared list of consumers and of the entry-point classes | `.github/consumers.json` |
| The checker that clones them and grades the entry points | `linux/scripts/verify_consumer_inventory.py` |
| The checker for active consumer CI quality calls | `linux/scripts/verify_consumer_quality_wiring.py` |
| The family's overlap report, and the languages it reads | `docs/scripts/verify_fleet_reuse.py`, `docs/scripts/fleet_languages.py` |
| The weekly run that produces the report | `.github/workflows/consumer-inventory.yml` |

A failed weekly run **files or updates a GitHub issue** titled
`consumer-inventory: integrity failure`, labelled `documentation` (the issue-filing step in that workflow,
`if: failure()`, job-scoped `issues: write`). `linux/scripts/issue_body.py` writes the body. The
checker's `FAIL` lines come first, then `logs/reports/consumer-inventory.md`. A report past GitHub's
65536-character limit is cut at a line. A note names the run; its `consumer-inventory` artifact holds the
whole report. An uncut report once made GitHub refuse the issue. It updates the open issue instead
of opening a second one, and it does not suppress the failure: the run is still
red. This exists because the answer changes when a *consumer* changes, which this
repository never sees — so the only reader of a Monday-morning red run would
otherwise be whoever happened to open the Actions tab.

Run it against clones:

```bash
python3 linux/scripts/verify_consumer_inventory.py --report logs/reports/consumer-inventory.md
```

Run it against checkouts you already have, with no network at all:

```bash
python3 linux/scripts/verify_consumer_inventory.py --offline \
    --local-root /c/GitHub --report logs/reports/consumer-inventory.md
```

`--local-root DIR` picks up `DIR/<name>` for every consumer whose name matches a
directory there; `--local NAME=PATH` names one explicitly. Under `--offline` a
consumer with neither is a **failure**, not a skip.

## Fleet reuse report

The same weekly workflow reads GitHub's active, owned, nonfork repository list,
then measures the code overlap across those repositories using the
checkouts already obtained by the inventory. It uploads
`logs/reports/consumer-reuse.md` as a separate artifact. The script reuses the
existing token and function readers, omits generated/vendor trees, and excludes
declared shared copies. A copy that differs from this hub waits for its repository's
next pin, so the report names it. A declared copy that is gone fails the run. A
consumer such as DocumANTation needs no Hub submodule to be measured. The list
must contain the Hub and every active owned nonfork repo must have a declared
checkout; missing entries and broken inputs fail. Findings remain advisory.
CI marks private repositories in that list. The scan prints no marked name.
The run log and the integrity issue are public.

### The languages it reads

Bash and PowerShell come first, with the readers of the hub-reuse check. Python, C and C++, CMake and
JavaScript follow, one section each. `docs/scripts/fleet_languages.py` holds one row per language. A
language is compared only with itself, so a new row moves no other number.

A unit is an outermost function, or other code between two blank lines. Comments are dropped and a
text counts as one token. So a copy under a new name and with new messages is still found.

Three kinds of files stay out:

- A copy that `.antfrastructure-shared.manifest` declares. It is wanted, and its repository's own gate keeps it
  equal to the hub it pins.
- A file whose head says "do not edit". A generator wrote it.
- The runner files that `flutter create` writes for Windows and Linux. Every app gets the same ones, and
  Flutter offers no way to share them.

The first table counts the files of the last two kinds. A private repository is read for scripts only,
because the report is public.

YAML stays out. GitHub asks every caller of a reusable workflow for its own triggers, permissions and
`uses:` line. In a trial, seven of ten YAML pairs were such blocks, and they hid the rest. A long `run:`
step belongs in a script, and scripts are read.

The reader finds a JavaScript function by its name before the `{`: a declaration, a method, or a name with
`=` or `:` before `function` or an arrow. An arrow function without braces is part of the block around it.
A Python file that the running interpreter cannot parse has no units.

### Run it on local checkouts

With sibling checkouts, run:

```bash
mkdir -p logs/reports
gh api --paginate '/users/Kataglyphis/repos?type=owner&per_page=100' \
  --jq '.[] | select(.fork == false and .archived == false and .owner.login == "Kataglyphis") | .full_name' \
  > logs/reports/owned-active-repos.txt
python3 docs/scripts/verify_fleet_reuse.py --hub . --local-root .. \
  --owned-list logs/reports/owned-active-repos.txt \
  --report logs/reports/consumer-reuse.md
```

`--checkout NAME=PATH` can supply or override one checkout. CI lists the owned
repos and clones the consumers with the `GHCR_TOKEN` secret. Where secrets are
withheld, the public fallback sees only public repos. Reports and the API
list stay under ignored `logs/`. The report caps detailed unit pairs at 100 while
retaining total and per-repository counts, and lists widely copied blocks above
the scanner's idiom cutoff. A token overlap is a lead for code review; different
token structure can hide equivalent behavior.

The same run inspects each consumer's tracked CI workflows. A detected call to
`lint-gates.yml` must pass literal `ratchets: true`; a direct `run-lint-gates.sh`
call must pass `--ratchets`. `ratchets = true` in the consumer's
[`[lint-gates]` table](shared-script-libraries.md#the-lint-gates-table) counts as both.
A direct call with flags of its own does not read it. Disabled or nonfatal calls fail the inventory. The
report lists consumers with no detected call as advisory. Deleting every lint
call or hiding one behind a wrapper is outside this check; review the advisory
rows before treating the family as fully covered. To check one local consumer
without cloning the family, run `python3
linux/scripts/verify_consumer_quality_wiring.py --root <consumer-root>`.

## What counts as reachable

The report grades every entry point into exactly one of four states, and the
distinction that matters is between the second and the third:

| Verdict | Meaning | What it licenses |
|---|---|---|
| reached by a consumer | Some repository other than this one executes it | Changing it is a breaking change for the named repos |
| hub-internal only | This repository executes it; nobody else names it | Refactor freely; it is not published surface |
| mentioned, never reached | Named in prose or in a comment, run by nothing | Deleting it breaks a document, not a build |
| named by nobody | No repository in the inventory names it at all | The candidate list for deletion |

A hit is **reached** when it sits somewhere that runs: a `uses:` value, a `run:`
line, a `source`/`Import-Module`/`include()` call. It is **mentioned** when it
sits in a Markdown or reStructuredText page, in a `.allow` row, or on a line
that opens a comment. A hub script named in a consumer's changelog keeps nothing
alive, and a report that counted it would hand back the same false confidence
the grep did.

Only the hub's own file naming itself is skipped as no caller. A consumer file
at the same path as its hub callee, such as a `.github/workflows/submodule-pins.yml`
that calls the reusable workflow of that name, is graded like any other file.

## Entry points are declared, not guessed

`entry_point_classes` in the inventory expands globs into the concrete entry
points to grade. A class that expands to zero files fails the run — a silently
empty class would quietly shrink the surface being examined.

Some classes carry an `alias`, because their entry points are not always reached
by full path:

- `windows-module` — a consumer writes `Resolve-BuildModulePath -Name
  'WindowsBuild.Common'`. Grading on the path alone reported all
  twenty-two modules dead.
- `cmake-module` — a consumer puts the hub's `cmake/` on `CMAKE_MODULE_PATH`
  and writes `include(Sanitizers)`.
- `shared-python` grades the `shared/python/*.py` verifiers consumers run by hub
  path, such as `verify_ort_profile.py` and `compare_detector_parity.py`.
- `linux-shared-library` also scans complete filenames, including dynamic
  sibling paths. An unqualified
  consumer basename is an ambiguous mention, even when a local file has the same
  name; it blocks a "named by nobody" conclusion without claiming a proven call.

Windows-module and CMake aliases are discarded when the consumer owns a file of
that basename: its own module shadows the hub's. The conservative filename aliases
above do not make that assumption.

For a root file slated for deletion, a one-off class can use `"match": "root-file"`.
It counts a consumer path only when it is explicitly qualified with the hub's
name or submodule path, and a hub path only when rooted at `${REPO_ROOT}` or
`${HUB_ROOT}`. A bare `requirements.txt` may mean a consumer's own file, a
temporary export or a generic helper default, so it is not evidence about the
hub root file. Review dynamic and unqualified paths separately; the static
inventory cannot prove where they resolve at runtime. Remove the temporary
class when deleting the file, since an empty class correctly fails the run.

## What makes the run fail

Only integrity failures — never the verdicts themselves. The counts are a
report for a human; these are defects, alongside a detected CI lint call with
disabled ratchets or suppressed failure:

1. **A consumer cannot be obtained.** The clone failed, the checkout is missing,
   or `--offline` was given without a local path for it. A skip here would turn
   "no caller found" into a lie shaped exactly like the truth.
2. **A consumer is not a git checkout, or has no tracked files.** A partial tree
   would under-report callers.
3. **A dangling reference.** An executable line in any scanned repository names
   a hub path that does not exist. Comments are exempt: a comment recording that
   a path was removed is prose about the hub, not a broken call.
4. **The inventory does not parse, or declares no self consumer.** Without a row
   marked `self`, nothing can separate hub-internal use from a real caller.
5. **A workflow naming a lint call does not parse.** The quality call check
   cannot safely grade that call from partial YAML. A detected lint call with
   inactive or nonfatal settings also fails. Malformed workflows with no lint
   reference remain advisory here; their syntax is owned by the workflow lint.
6. **A consumer links a hub page or heading the hub does not have.** Fix the
   link in the consumer. A link the list lacks is no failure; the weekly run
   opens a pull request for it ([below](#hub-pages-consumers-link)).

## Hub pages consumers link

A consumer's `AGENTS.md` and docs link hub pages and headings. A rename in the
hub breaks those links at the consumer's next pin, and its doc-link lint goes red.
`docs/scripts/consumer-doc-links.txt` records each linked page and heading with
the consumers that link it. The `doc-links` gate fails when a recorded target no
longer exists in the hub.

To rename a linked page, leave the old page or heading as a [stub](writing-docs.md#moving-or-deleting-a-page) that
links the new place. Move the consumers, refresh the list, then delete the stub.
Refresh the list from local checkouts:

```bash
python3 docs/scripts/consumer_doc_links.py --local-root ~/GitHub --write
```

Rows of consumers not checked out stay as recorded. A link that is already
broken is never recorded; the refresh prints it as the consumer's defect and
exits 1.

The weekly inventory run scans fresh clones of every declared consumer, through
`--doc-links-refresh`. A link the hub already lacks fails the run and files the
integrity issue. A stale list does not fail it. The run writes the regenerated
list, and its second job runs `linux/scripts/consumer_doc_links_pr.py`. That
job force-pushes the list to the fixed branch `bot/consumer-doc-links`. It opens
one pull request against `develop`, or updates the open one. When `develop`
already holds the same list, it closes that pull request. The list reaches the
job only when every consumer was scanned. A failed clone never closes or
rewrites the pull request. Only a run on `develop` opens one.

Both jobs use the `GHCR_TOKEN` secret, the owner's token. A pull request that
the workflow token opens starts no workflow. The required `PR verdict` would
never report. So the job never falls back to the workflow token. Without the
secret it fails before it pushes. The token's login must be `kataglyphis`. It
needs:

| Job | Classic token scope | Fine-grained permission |
|---|---|---|
| `inventory` | `repo` | contents: read on every consumer |
| `doc-links-pr` | `repo` or `public_repo` | contents: write and pull-requests: write here |

A classic token reports its scopes. Both scripts check them before they clone
or push. A missing scope fails, naming `GHCR_TOKEN` and the scope. A
fine-grained token reports none. Then a refused clone, push or pull request
fails, naming `GHCR_TOKEN` and the permission it needs. A clone error prints the
token as `***`: the findings become the integrity issue's body. The check does
not prove that a fine-grained token sees every private owned repo. The owned
list then misses the repos it cannot see.

The scan reads tracked text outside `third_party/`. It does not see a page named
without its `ANTfrastructure/` prefix, or a heading cited only in prose with `§`.

## The table of who uses whom

[`repository-family.md` § Who uses whom](repository-family.md#who-uses-whom) holds a table that
`docs/scripts/family_uses.py` writes. A use is one of two things:

- a submodule: the `.gitmodules` file of a checkout names the repository;
- a release file: a tracked `*.lock` file outside `third_party/` holds a `releases/download/` address of the
  repository. A mention in prose or in a lock file's comment does not count.

The weekly run compares the table with its fresh clones. A difference fails the run and prints the new rows,
because a consumer that changes its submodules leaves this repository's page wrong. Write the table again as the
page says and open a pull request.

The table names the repositories of the page's own list and no other. So a private repository that uses one of
them never shows up. A listed repository without a checkout stops the script; it would have to guess that row.

## Keeping the list true

The inventory is only as good as its `consumers` array, so the file carries a
second array, `unconfirmed`, for repositories that an audit has *named* but
nobody has *verified*. The checker prints how many are still open on every
successful run. Each row must end one of two ways: promoted into `consumers`
with `confirmed: true`, or deleted because the repository does not exist.

Treat a `named by nobody` verdict as a lead, not a licence, while that array is
non-empty. It is a statement about the repositories in the list — nothing more.
