<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Dependency fleet and sources

Part of [Dependency updates](dependency-updates.md): the fleet of repositories, the source of truth and the CMake dependencies.

## Nothing else in the repo moved

[`renovate_audit.py`](../linux/scripts/renovate_audit.py) proves **exactly one
value changed in this file**. Before this guard existed, nothing proved **and nothing else
in the repo changed** — and an ecosystem updater touches more than the manifest
and its lockfile.

On OmniAccelerANT that day, `dart pub upgrade --major-versions` moved ONE
constraint (`permission_handler ^12.0.1 -> ^13.0.2`), 204 lines of
`pubspec.lock` with it. The same command also **deleted three tracked files** —
`lib/l10n/app_localizations*.dart`, generated outputs whose `.arb` sources had
not changed. Committing that would have removed three translation files under a
message about `permission_handler`.

Provenance, because a number nobody re-measured is how a page goes wrong: the
constraint and the 204 lines are read off `599507a`, the commit that landed the
bump. The three deletions are the **owner's report**. The commit is
consistent with it — `599507a` touches `pubspec.yaml` and `pubspec.lock` and
nothing else, so the deletion happened in the working tree and was caught before
it was staged. Catching it is what this guard makes automatic.

### What counts as collateral

Not a list of suspect directories. The boundary is **the rollback's own reach**:

* **EXPECTED** — everything the run took a copy of (`BACKUP_PATHS`: every
  manifest it edited and every lockfile a lock job named). It also covers every gitlink it
  snapshotted (`APPLY_PATHS`).
* **COLLATERAL** — every other path git reports as moved.

Tying the guard to the undo means the two cannot drift apart: a path the tool can
put back is a path it is allowed to have moved. There is no third category to
keep in step by hand.

**Not collateral: anything `.gitignore` covers.** Those paths cannot reach a
commit — `git add -A` does not stage them — so they cannot be the accident this
guard prevents. `.dart_tool/`, `build/`, `node_modules/` and `target/` are
therefore silent, by the repo's own declaration rather than by a table in the
script. A file that is both ignored and **tracked** is still caught: git reports
a tracked path under its real status whatever `.gitignore` says.

**Silent is not the same as unmentioned.** That argument is about
*committability*, and it says nothing about the human's loss. Earlier, a lock tool deleted an ignored, untracked `secrets.env` with real
content in it, and the run printed that everything had been put back without
ever naming the file. So the ignored paths are listed before the run and again
after it, and any that **vanished** are named. The report also states that nothing here can put them back, because no copy of an ignored path is taken. It
is still not a refusal; (K18) pins that it is not silent either.

That listing is `--ignored=traditional -unormal`, which collapses an ignored
*directory* to one entry while still naming an ignored *file* individually. That
is what keeps the second walk affordable. It is exactly the resolution the
report can honestly claim: a file deleted from **inside** an ignored directory is not visible to it. The run says so where it prints the list.

**Ownership is an exact match, not a substring.** `tree_owned` tested
`case " ${BACKUP_PATHS[*]} " in *" $1 "*`, a substring test over a space-joined
list. Git also C-quotes a path that needs it — a plain space is enough
(` M "app one/pubspec.yaml"`). Measured on one fixture, both directions were wrong at
once: the run **refused over its own manifest**, because
`"app one/pubspec.yaml"` never equals the plain path it copied aside. The two tracked files the tool really deleted — `app` and `one/pubspec.lock`, each a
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

Measured with the real toolchain
(`ghcr.io/kataglyphis/kataglyphis_beschleuniger:winamd64`) over a copy of the
repo, per file:

| | `app_localizations*.dart` | `pubspec.lock` (owned by the run) |
|---|---|---|
| `git status --porcelain` | ` M` | ` M` |
| `git diff --quiet HEAD` | 1 | 1 |
| `git diff --quiet --ignore-cr-at-eol HEAD` | **0** | 1 |
| identical once CR is removed | yes | no |

`flutter pub get` writes LF; the checkout holds CRLF. The bytes moved and the
**content** did not. `--ignore-cr-at-eol` separates that from a real rewrite
cleanly. It says 0 for the three generated files and 1 for the lockfile the run
legitimately changed, in the same reading.

Treated as ordinary collateral, that would refuse **every** `pub` update on this
repo forever over a difference that is not one. A guard that cries wolf on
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
git holds the bytes and no copy was taken. A tracked path is checked out, a file
the tool created is removed, and the result is **proven** by re-reading the same
comparison.

**From `HEAD`, never from the index.** It was `git checkout -- <path>`, which
restores from the **index**, so any tool that stages what it did defeated the
undo completely. Both shapes were measured:

| what the tool did | `git checkout -- <path>` | left behind |
|---|---|---|
| staged a **deletion** | exits 1, `pathspec … did not match` | file **gone**, `D  lib/gen.dart` |
| staged a **modification** | a **no-op** | the **tool's** bytes, `M  lib/gen.dart` |

and in both the run then printed that the path had been put back. `git checkout
HEAD -- <path>` rewrites the index as well as the working tree. It unstages in the same move (measured: status clean afterwards). A file the tool *created* and
staged is removed from the index too, or it reads `AD` — which is not "as it
started" by any reading. (K12) and (K13).

**And the proof was dead code.** `restore_collateral` re-reads the tree
afterwards and calls a path that still moved *stuck*. This is what keeps the copies beside the run and the in-flight marker in place. Under this file's
`set -uo pipefail` that check could never fire. The set difference it ran ends
with `grep -Fxv -f`, which exits **1 when it selects no lines**. That is, when no porcelain line *disappeared*, which is the normal case and always the case
over a tree that was clean before the run. The 1 propagated out of the pipeline,
the condition was false for every path. `TREE_STUCK` stayed empty, and the run
reported a full undo, cleared the wreckage marker and deleted the only copies of
the bytes. Deterministic, 10 runs out of 10.

The fix is that "no lines selected" is **data**, so the function that produces
the answer says so with an explicit `return 0`. It is not a `|| true` sprinkled at
each call site, which would have hidden a genuine `grep` failure along with it.
The one failure those greps can really have, an input they cannot read, is ruled
out first in the main shell, where a refusal is still possible. Inside a pipeline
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
is the case that proved it. A path that was ` M` before and is ` M` after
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
look inside submodules". Earlier, a lock tool deleted a **tracked**
file and created an untracked one inside a submodule, and the whole run exited
**0** having reported nothing. Not hypothetical for this family — OmniAccelerANT's
pubspec declares `anthology: path: third_party/ANThology`, that path **is** a
submodule, and a superproject's `.gitignore` does not apply inside one.

What the guard can then do about it is limited, and it says so. A gitlink reads
` M` for anything at all inside it, and no checkout of that path reaches what
moved. So it is named as a submodule, the run is undone and **refused**. The path is reported under *could NOT be put back* with the copies kept — rather than
undone silently or, as before, not seen. (K14).

### What the guard does not watch

The scope was never stated, and a passing run closed with `Nothing is staged or
committed. Stage the paths you reviewed.` — which a human reading it just after
an undo message will over-read. Earlier, a lock tool deleted a file
in a **sibling** directory, created another there, and wrote into the home directory. The run said not one word about any of it.

Watching outside the checkout is not the ask. Every ecosystem tool writes to
`~/.pub-cache`, `~/.cargo/registry` and `~/.npm` as a matter of course, and a
guard that refused over those would be useless. **Saying so** is the ask. Every `--apply` that gets as far as running an ecosystem tool now prints what it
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

A lockfile is legitimately rewritten **wholesale**. One constraint bump moved 204
lines of OmniAccelerANT's `pubspec.lock`, 46 resolved versions across 48 packages
(read off `599507a`, the commit that landed it). So there is no "exactly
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

**Run it from WSL, not from Git Bash.** `renovate-local.sh` needs a python that runs. On this machine both `python3` and `python` on the Git Bash `PATH` are
the Microsoft Store app-execution-alias stub. When measured, `python3 -c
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
are git checkouts whose remote has **the same owner as the root's**. The owner is read from
the root's own `origin`, never from a name list here.

One level deep, and not a recursive sweep. On this machine, eight checkouts
under `D:\GitHub` carry the ANTfrastructure identity and **none** of them is under `_ratchet/` or `_hubgate_logs/`. But those two directories do hold **six**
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
a member by the rule above and hiding it would be a name list by another name. It is also 180,573 tracked files, which is why the per-repo budget below exists.
The plan prints every member before anything runs, and `--skip llvm-project` (or
`--only`) narrows it. A default that quietly dropped repos would be the same
silence this whole page is about — which is also why the run now names what it
could **not** place.

Three headings say what was found and not run, so "not touched" is a statement
rather than a silence:

* **a sibling with no `origin`.** Identity here *is* `remote.origin.url`, so a
  checkout without one has no owner to compare and cannot be placed. It used to
  be dropped by a bare `|| continue` and appeared in no plan, no summary and no
  heading at all. Measured on this machine, that silently skipped a
  real directory: `_flutter-probe`, a checkout with no remotes at all. Now it is
  named, with the remotes it *does* have, and `git -C <dir> remote add origin
  <url>` is the way to bring one in. A repo whose only remote is called
  `upstream` is the same case and reads the same way.
* **a sibling belonging to somebody else**, named and not run.
* **an uninitialised submodule** — see *Order* below.

Measured over the real family (report mode, injected report, no
network, 16s): seven members, ordered ANTfrastructure → Kataglyphis → llvm-project
→ BeschleunigerBallett → OmniAccelerANT → OrchestrANT → jotrockenmitlocken. Seven vendored ANTfrastructure copies were named and not touched. Six repos of the owner's were named as having no own checkout. Twenty further vendored checkouts were counted as somebody else's, and one unplaceable sibling was named.

### Order

ANTfrastructure is pinned by everyone; a consumer bumped before the hub lands points
at a commit that does not exist yet. So a repo runs **after** every fleet repo it
vendors.

The rank is the number of distinct fleet identities the repo vendors,
transitively. Sorting on it **is** a valid topological order for one reason:
if A vendors B then A's dependency set contains B's *and* B itself, so
`|deps(A)| > |deps(B)|`, always. No topological sort, and the number it sorts on
is a fact a reader can check by eye.

**That proof assumes the walk can SEE deps(B), and an uninitialised submodule
means it cannot.** Measured against the first version: `acon` vendors
`zdep`, `zdep` vendors `hub`. And `acon`'s copy of `zdep` has `hub` de-initialised. Everything beneath the missing checkout was invisible, both
ranks came out 1, and `acon` was ordered **before** the repo it vendors. A fresh
clone that has not run `git submodule update --init --recursive` is exactly that
state, and nothing said a word about it. Two things changed:

* the walk no longer skips an uninitialised submodule. `.gitmodules` still
  carries its url, so the dependency **edge** is kept even though the subtree
  under it is not readable. Every such hole is **named** in the plan with the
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
B vendors A. That is checked for directly over the sets the walk produced
(before the closure above, which would make a three-repo cycle look like a
mutual pair it is not). It is **reported**, because with a cycle there is no correct
order.

**The honest limit, which no ordering can fix:** this tool commits nothing and
pushes nothing. Inside one fleet run a consumer cannot see a hub change that has
not been pushed — the gitlink half moves to the default-branch tip on the
**remote**. The order is therefore the order to **land** the results in, and the
run prints it as exactly that.

### The same repo, checked out several times

Measured on this machine by remote identity, and re-measured:
ANTfrastructure has **eight** checkouts: its own, plus seven vendored inside the family. One each is in BeschleunigerBallett, OrchestrANT and jotrockenmitlocken;
three are under OmniAccelerANT, via its own `third_party`, via OxidANT and via
AccelerANTgine; one is under BeschleunigerBallett's OxidANT. DocumANTation also has
eight, OxidANT two, ANThology two. (The brief for this work said six; eight is
what the tree says.) A fleet that ran `--apply` in each would leave several
divergent working trees of **one** repository and hand a human the job of
deciding which to commit. That is how work got lost twice in one day.

So: **a repo is updated where it lives as a repository, and its pointers are moved where it is vendored.** Those are two different jobs and both already exist. The second is the gitlink half of the vendoring repo's own run. A
vendored checkout is therefore never a fleet member, and it is **named**, with
the repo that owns the pointer to it.

**"Named" is not "never written", and the heading used to claim it was.** No
Renovate manifest update is *applied* inside a vendored copy. Moving its pointer
still fetches and checks out a new commit **inside that working tree**. The
former `git submodule update --remote` path demonstrated this: the
vendored hub went `31a4445 → 256c4c6` and a new tracked file appeared in it.
The current path takes the exact `origin` default-branch tip and retains the
same visible worktree change.

#### Two OWN checkouts of one repository

A second clone beside the first, a `git worktree`, a `ANTfrastructure-2` kept for a bisect. All three carry the same `origin`, so all three used to be **members**,
and `--apply` wrote the same update into every one of them. Measured
on a fixture: `hub` and `hub2` with one identity both appeared in the run order,
both had `pubspec.yaml` rewritten, and both rows said rc 0. `hub2` was named nowhere — not even under the heading above, which is about *vendored* copies.
That is precisely the accident the design exists to prevent.

The fleet cannot know which of the two a human pushes from, and guessing is how
work gets lost. So it **refuses**, by name, before anything is written, and the
human answers with `--only` or `--skip <directory name>`. The check runs over the
*selected* set, so `--skip hub2` really does settle it and the run goes ahead.

A repo of the owner's with **no own checkout** — DocumANTation, awesome-beamer,
smile, OxidANT, ANThology and AccelerANTgine, **six** of them on this machine — gets its own heading. An earlier draft said four; six is what the tool prints and what a later re-run measured. The fleet moves the pointers to it
and does not update it, and says to clone it beside the others to bring it in.
Somebody else's upstreams (glm, imgui, fuzztest, …) are pointer targets and
nothing else. They are counted rather than listed: twenty of them, measured
over 56 vendored rows in all, 36 of which are the owner's.

#### `--vendored`: the two cases where writing in place is right

The default above is the answer to the accident, and it stays the default. But
two situations are not that accident, and earlier a consumer had
written its own submodule walker to deal with them. It was a second tool making the
same decisions, with none of the refusals.

1. **A repo of the owner's with no own checkout at all.** Its vendored copy is
   not a *second* working tree; it is the only one there is. Refusing to update
   it is not protecting anything. The alternative the tool suggested —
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
  checkout**. A second copy of a repo the fleet updates in its own tree is
  never a member;
* it takes the **first** copy of each such identity. A second copy of the same
  identity is the duplicate question again, and a run is not the place to
  choose between two of them;
* and they go **last**, because a vendored copy is downstream of everything
  that declares it.

It is opt-in and must stay opt-in: the default answer to "this repo is checked
out eight times" is to write in exactly one of them.

### Stopping it

**Ctrl-C stops the fleet.** That is a fix, not a description: before this change,
`renovate-fleet.sh` had no `INT`/`TERM`/`HUP`/`PIPE` trap at all. The one trap it did have was `EXIT`. Measured on a six-repo fixture, SIGINT sent to the
process **group** while repo 1 was mid-apply. The repo did the right thing, but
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

One trap for the suite that tests this, worth knowing anywhere else. A background command in a **non-interactive** shell has SIGINT set to `SIG_IGN`. An ignored disposition survives `exec`, and a shell cannot trap a signal that was
ignored on entry. A test that launches the fleet with `cmd &` and no `set -m`
therefore proves nothing. It passes against a fixed tool and a broken one alike
(measured: `setsid` → rc 0 and "FINISHED WITHOUT INTERRUPT"; `set -m` → rc 130
and the trap firing).

### One repo failing does not stop the others

Each repo runs in its own invocation and its rc is recorded. The summary is one
row per repo — **which repo, which phase, what exit code, and what that code
means for that phase**. This is because a report writes nothing and "every reported
update is at its new value" would be a claim about an apply that never happened.

Two phases have their own rcs: `preflight`, which the fleet itself runs, and then
`report` / `plan` / `apply`, which is `renovate-local.sh`'s own contract.
Preflight refuses a repo when:

* git will not name a git dir there;
* an earlier `--apply` left its in-flight wreckage marker;
* **a merge, cherry-pick, revert, rebase or bisect is still in progress.** HEAD
  is on a branch and the git dir is nameable, so nothing else catches it. In one measurement, the fleet applied straight into a conflicted merge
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
before the KILL). Its row says it ran past the budget, and **the fleet goes on to
the next one**.

Why it exists: measured once, one
`git status --porcelain --ignore-submodules=dirty` over `llvm-project` did not
finish in **300s** from WSL across the `/mnt/d` mount. The same command takes
**1s** natively in Git Bash on `D:`. So the cost is the mount, not the repo, and
that is exactly the point. A fleet cannot know in advance which repo on which
path will be slow. Before this, a run that reached one could not be stopped
from the keyboard either.

`timeout --foreground` is load-bearing rather than decoration. Without it, `timeout` puts the child in a **new process group**, and the Ctrl-C that signals
*this* group would never reach `renovate-local.sh`. The repo would keep writing
while the fleet was trying to stop. And a budget nothing can enforce is not a budget. So a run with `--timeout` above zero and no `timeout` on `PATH` is **refused**. The refusal names `--timeout 0` as the thing a human can type to accept that
one repo may hold the run for ever.

The fleet's own exit code composes the per-repo ones: **1 beats 2 beats 0**.
"Something is broken" is a different answer from "something needs a human". Any rc outside the contract at all — a crash, a budget kill — is the first, never
the second. An interrupt overrides all of them with 128 + the signal.

`--dry-run` prints the whole plan, passes `--dry-run` down to every repo, and
writes nothing anywhere.

## The source of truth has to be visible too

`RUFF_VERSION` in
[`tool-pins.env`](../linux/scripts/01-core/tool-pins.env) (formerly `versions.env`) is the family's one pin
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
(`git ls-remote`) before it was written. The `pypi` datasource is used for `RUFF_VERSION`,
whose value is the bare `0.16.4` that PyPI and the consumer's `ruff==` pin both use. The `github-tags` datasource is used for the four whose value is a `v`-prefixed tag carried
verbatim. A datasource returning a differently *shaped* string is worse than no
annotation: it reports an "update" that is not the same kind of value.

[`test-renovate-annotations.sh`](../linux/scripts/tests/test-renovate-annotations.sh)
holds the shipped files to it: every `# renovate:` line in `versions.env` must be
**matched** by the customManager regex in `.github/renovate.json`. An annotation
the regex does not match — a stray blank line, a second comment between it and
its key, a datasource carrying a character outside its class. That is the same silence, and nothing checked for it before.

### 2026-09-11: the annotation pass, 18 -> 68

`bump_versions.py` tracks **99 keys**; **68 now carry an annotation** (up from
18) and a live local run proves the whole set resolves: `renovate-local.sh
--managers custom.regex .` (with `GITHUB_COM_TOKEN`) printed 20 pending updates
across the datasource families: `uv 0.12.13`, LLVM `23.1.1`, LiteRT-LM
`0.17.0`, ComputeLibrary `v53.3.0`, openh264 `2.6.0`, flutter `3.47.3`, syft
`v1.51.1`. There were **zero lookup warnings**. The datasources in use are
`github-tags`/`github-releases` (most), `pypi` (the Python build executors),
`npm` (the vendored web runtimes), `node-version`, `python-version`,
`flutter-version`, and `crate`.

Two details the pass needed:

* **A `v`-prefixed tag carried verbatim uses no `extractVersion`. A bare value
  derived from a prefixed tag uses one.** Every tag shape was checked against
  `git ls-remote` first, per the paragraph above. A datasource returning a
  differently-*shaped* string reports an update that is not the same kind of
  value.
* **`versioning=` is a new capture** in the customManager, with the standard
  `versioningTemplate`. It exists for the two tags whose numeric parts carry
  leading zeros (`ARM-software/armnn` `v26.07`, `microsoft/vcpkg`
  `2026.07.29`), which strict semver rejects. The regex can capture the group
  and still ignore it without the template. `test-renovate-annotations.sh`
  now asserts the two cannot drift apart.

Two bumps Renovate would otherwise propose are guarded by `packageRules`, to
match the writer's own tiers: `NODE_VERSION` within its major and
`PYTHON_VERSION` within its minor.

### 2026-09-11 (later): 68 -> 89, and the vendor feeds

The first pass stopped where a standard datasource stopped. The later ones
closed most of that gap with `customDatasources`, `versioning=regex` and the
regex manager's `currentDigest` capture:

* **Three custom datasources** -- `custom.cuda` (the redist index is HTML). The `html` fetcher turns every href into a candidate, and a JSONata transform
  strips `redistrib_*.json` down to the version the key carries. `custom.vulkan` (LunarG's `latest.json`, its WINDOWS value, because the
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
  nv-codec-headers' `n13.1.15.0`. The PyPI twins whose versions are
  4-part (`nvidia-cudnn-cu13`, `tensorrt`). PROTOC's `31.1` needed a
  major.minor-only scheme, because strict semver wants three parts.
* **`currentDigest` for the two registry digests** -- a second customManager
  whose hint carries the tag and whose KEY= line carries the sha256 (`UBUNTU_DIGEST`, `WINDOWS_BASE_DIGEST`). So the docker datasource reports
  when a tag's digest moves.
* **Two more same-major/range guards** -- the WiX pair behind
  `allowedVersions <8` (it was `<5` until the owner accepted the wix7 OSMF EULA). A new major is a new licence decision, and `Install-ScoopTools.ps1` refuses one. `PY_SETUPTOOLS_LT82_VERSION` behind
  `allowedVersions <82` scoped with a slashed `matchCurrentValue` regex (both
  keys are `depName=setuptools`, which is why the scope needs one).
* **Proven on the live report**: 29 pending updates with zero lookup
  warnings. Two iterations were measured, not guessed: `custom.cuda`, where
  `format: plain` maps each LINE to a version. A `skipReason:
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
  test artifacts and PyPI has no package). `FLATPAK_RUNTIME_VERSION` (a
  freedesktop branch, not a release), `JRE_VERSION` (a major-only selector;
  every feed returns full versions). `LIBFFI_MESON_VERSION` (a GStreamer wrap
  port), and the 28 `TORCH_ROCM_WINDOWS_*_URL`/`_SHA256` wheel pins (no feed,
  no published hashes).
* **Base platform matrices with no version feed** -- the `ANDROID_*` keys
  other than `ANDROID_NDK_VERSION` and `ANDROID_SDK_VERSION`. These follow Google's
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

Renovate DETECTS every annotated `versions.env` key, and the local
`--apply` half can now also WRITE the self-contained ones. This is the arm that
retires the manual `bump_versions.py --check`/`--write` ritual where it was
never needed -- and leaves the script exactly where it was needed.

* **`regex` is a manager the locator knows.** The `customManager` reports rows
  under manager `regex`. `renovate_locator.find_annotated_env` anchors on the
  hint's `depName` and returns the KEY= line under it (through the blank lines
  and the optional `# noforward` the regex allows). `renovate_audit._parse_env` reads the file back independently. A KEY, not a
  dep name, identifies a leaf: `NODE_VERSION` and `RENOVATE_NODE_VERSION` share
  `depName=node`, and the count rule decides which line a report row means. A
  hint with no readable KEY= line is a refusal, never a fallback.
* **Which keys are writable is POLICY, not inference** -- the file-scoped
  `packageRules` in `.github/renovate.json`. The first sends every
  `versions.env` key to a human (`dependencyDashboardApproval: true`). The second clears it for the self-contained set: the Rust security-tool and
  Python build-executor installs, the npm web runtimes, `rust-lang/rust`,
  `lu-zero/cargo-c`, `Kataglyphis/OrchestrANT` and `anchore/syft`. These versions move ALONE, because no paired `*_SHA256`/`*_COMMIT` goes stale and the
  build consumes them at download/install time.
* **Everything else still goes through `bump_versions.py`** -- coupled
  checksum/commit pins, source-patched libraries and the keys with no annotation
  (106 in its tiers). So the script is now the LOCK TOOL and the detector-of-last-resort, not the
  only way to move a pin.

[`test-renovate-env.sh`](../linux/scripts/tests/test-renovate-env.sh) holds the
write, the file-scoped refusal and the unreadable-hint refusal. It deliberately does NOT cover which keys belong in the allowlist (that is the policy above)
nor any `*_SHA256` refresh.

## CMake dependencies

Renovate has no CMake manager, and earlier the shared preset had no
`customManagers` at all. So no `FetchContent_Declare` in the family was seen by
anything, except where a consumer wrote its own regex manager (AccelerANTgine and
BeschleunigerBallett did, for their `third_party/CMakeLists.txt`). The preset in [`default.json`](../default.json) carries two regex managers over every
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
reason. Pin such a dependency to a tag first. Where the build must compile one exact commit, add a
`<NAME>_COMMIT` key beside the tag: the build fails when the tag moves off it. ACL is the example:
`ACL_VERSION` keeps Renovate on the tag, `ACL_COMMIT` names the commit that is compiled.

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

Measured with Renovate 44.82.0's own regex manager and its RE2 engine, the real AccelerANTgine file reports abseil, GSL and cxxbridge-cmd once each. BeschleunigerBallett's reports abseil and GSL, and the googletest commit
archive, both `GIT_TAG master` and the vendored KTX `GIT_TAG main` report
nothing. `renovate-config-validator --strict` accepts the preset. The CMake reader
read all 671 tracked CMake files of the fleet's checkouts without a refusal.

[`test-renovate-cmake.sh`](../linux/scripts/tests/test-renovate-cmake.sh) holds
the detection of every form and every skip. It also covers the RE2 restriction (no lookaround, no backreference). It also covers each `--apply` form, the `URL_HASH` refusal, the commented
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
`RENOVATE_LOCAL_REPORT` and a resolved config through `RENOVATE_LOCAL_CONFIG`. This is also how a human re-runs `--apply` over a report they already have.
Lock tools are proved by stub binaries that record the argv they were handed —
all nine, `uv` included (`renovate-fixtures.sh`). `uv lock` was also run once for
real against a copy of OrchestrANT's own `pyproject.toml` and `uv.lock` (278
packages resolved, `ruff v0.16.4 -> v0.16.5`, 42 lines of `uv.lock` rewritten). No suite repeats that run.
