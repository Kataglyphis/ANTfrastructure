<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# The mutation gate

Part of [Code quality tooling](code-quality-tooling.md).

## The mutation gate (`mutations`)

`docs/scripts/verify_mutations.py` with `docs/scripts/mutations.json`, preflight
slug `mutations`. For each recorded entry it makes a literal edit that **neuters
one guarantee**, runs the named test, and requires the test to FAIL. A mutation
the tests survive is reported and fails the gate.

A key written twice in one entry fails the load (`strict_json.py`), or a merge drops a mutant.

Prepare recurring require-removal data with
`python3 docs/scripts/generate_require_mutations.py --root ROOT --target RELATIVE_PYTHON --test TEST_COMMAND --prefix FAMILY.PREFIX --why LIMITS --output FRESH_JSON`.
It selects require expressions inside top-level functions and preserves the exact source
segment. This is recipe preparation, not proof that every gate is covered or that
mutations bite. Independent fixtures cover selection, parse-valid replacements,
empty/syntax refusal and output preservation.

Use `python3 docs/scripts/merge_mutation_recipes.py <manifest>` to preview
adding reviewed recipes; pass `--write` to apply and `--replace <id>` for an
intentional change to an existing recipe. It checks unique in-repo anchors before
writing atomically. JSON output escapes non-ASCII characters without changing any
decoded recipe value. Deliberately corrupt strings used by encoding mutations must
remain data: writing them literally makes source encoding checks reject the clean
baseline before the mutation runs. The merger fixture checks semantic preservation,
escaped Unicode and repeated writes; it does not prove that recipe tests bite.
Run the mutation gate afterwards: an applicable anchor does
not prove the test catches the mutation.

`--root` selects both the files executed and the Git checkout used by `--changed` or
`--push-range`. Running a Hub-installed driver against another checkout must not select
from the Hub's own history. The external-root fixture independently stages and commits
changes in another local repository and requires an actual bite and nonempty coverage.
`nothing selected` is not a mutation proof. This checks scope, not the consumer's
semantics.

Consumers can call `.github/workflows/mutation-gates.yml@develop` with a tracked
`manifest` path and an optional tracked `setup-script`. The shared validator rejects
missing or empty recipes, absolute or parent-traversal recipe targets, paths outside the
caller checkout and empty shards before running `verify_mutations.py --root <caller>`. The
runner checks target containment again before reading or writing, including through a
symlinked parent. An optional setup script runs once inside each disposable mirror before
any baseline test. This makes a local `.venv` created by `uv sync` available to that
mirror's tests. Setup failure is fatal and the caller checkout is not modified. With
`in-image: true` the proving step runs inside the family CI image
(`IMAGE_REGISTRY_PREFIX:CI_IMAGE_LINUX_TAG` from `versions.env`), mounted at the caller's
own path. This gives a recipe the image's pinned `PYTHON_VERSION` and its chain-built
wheels, and `KATAGLYPHIS_IN_CONTAINER=1`, so a recipe may run a consumer's guarded entry script.
The bare-runner path does not set it. PyPI has no ORT or GenAI wheel for that Python, so the bare runner cannot install
an app extra on it. Mutation logs are uploaded from ignored
`logs/code-quality/mutations/`. Each consumer owns its recipes because each recipe must
break one of that consumer's guarantees.

**Why it exists.** Reading a test cannot tell you whether it can fail. In one session,
eight tests written to guard a fix turned out to pass with the fix removed. Among the
causes were a window-grep that matched the wrong `|| die` and a stub that bypassed the
extraction under test. Others were an `if` wrapper that suppressed the very errexit it
meant to prove and a fixture whose short definition came first. Every one was caught by
breaking the guarded code by hand. This gate is that habit, written down.

**A recurring shape worth naming:** most vacuous tests assert on the failure MESSAGE and
never on the exit code. So the tool prints a failure and returns 0. Assert both.

**A bite is only evidence if the suite was green first.** Earlier, a mutation counted as
biting whenever its test came back non-zero. That included a test that was *already* red
from unrelated drift in a tree several agents were editing. Every entry under a broken
suite then read `bites` and the gate passed, which is the same false green it exists to
find. Each DISTINCT test command is now run once unmutated per invocation (cached by
command string) before any entry using it is applied. If that baseline fails, the entry is
reported as `FAIL: <id> -- baseline test already fails unmutated (vacuous bite)`, the gate
exits 1, and the file is never mutated. The cost is one extra suite run per distinct
command, paid once per command, not once per entry. The manifest holds **10188 entries** over **1258 distinct test commands**; both digits are derived, not typed
(`## Doc numbers are derived`). A full uncapped run took 5m58s when the manifest held 180
entries. That was a one-off measurement that scales with the manifest, not a current
figure.

If a baseline times out, its failure reports whether the test leader was still running or
had exited while a child kept a capture pipe open. It includes at most the first and last
three nonblank output lines, clipped to 500 characters per line. That lets the CI log show
the last case reached without flooding the summary. Cleanup of a retained pipe has its own
two-second limit.

**On a Git Bash host a skip is a skip, not a vacuous bite**. A suite that cannot run there
exits 77 with its `SKIP` line (`t_skip_unless`,
[`cross-build-verification.md` § *The `linux/scripts/tests` suites*](cross-build-verification.md#the-linuxscriptstests-suites)).
The gate reports such an entry as `skip`, with that line, and does not fail it. A survivor
is a `skip` too, never `SURVIVED`, when its suite skipped or waived any case on this host.
That covers a `SKIP` line from `t_needs` or an older `_posix_host`, or a waived count. The
case that would catch it may never have run. The closing line then counts the skips
instead of claiming every mutation was caught. On Linux, where CI grades, exit 77 stays a
vacuous bite and nothing is ever waived. `test-mutation-gate.sh` proves both sides there,
running the gate once as itself and once with `sys.platform` set to `msys`.

**The gate never edits the tree it is given**. Earlier, `apply_and_run()` wrote the
mutated text straight into `--root` (default: this repo) and restored it in a `finally`.
Preflight and the pre-commit hook both run it that way. This repo builds *from its own
working directory* — buildkit is handed `--local
context=.`. Entries target scripts that
are `COPY`'d into an image (`linux/scripts/01-core/*`, `03-media/*`, `06-packaging/*`). So
a cross build running at the same time could snapshot a deliberately neutered script into
a shipped layer. Anything else reading the tree during that window saw a gate with its
guarantee removed. Restoring afterwards does not help — the hazard is the window, not the
end state.

Every invocation now builds ONE throwaway copy of the root. The copy is made by
`mirror_tree()`, an `os.walk` + `copy2` that skips every git-ignored path plus
`COPY_EXCLUDES`. Those excludes are `.git`, `external`, `out`, `logs`, `archive`,
`linux/webserver/dist` and `linux/llm-stack/ollama-binary.tar.zst`. The whole run is
pointed at that copy, and `rmtree`s it in a `finally`. Tests still run with `cwd` = that
copy, so the relative commands every entry uses (`bash linux/scripts/tests/test-*.sh`)
resolve unchanged. `--changed` still asks git about the REAL repo. Measured once, it took
0.58s for 6.4k files / 131MB. That cost is paid per invocation, whether it runs one entry
or all of them, and it was under 1% of a full run on the same day.

**One mirror per shard; the proof is still one mutation at a time.** Measured after the
integration wave, all **309** entries were biting. Each run was alone on an otherwise idle
32-core host. A full serial run costs **12m14s**, one process per mutant. None of that can
be batched: two mutations proven in one suite run prove neither. They are independent,
though, so `--jobs` shards drain one shared queue, each with its OWN `mirror_tree` copy,
each applying, running and restoring inside it. Now a free shard takes the next entry,
where round-robin dealing once queued two slow suites on one shard. Each extra shard
copies its own mirror inside the pool instead of waiting for the others' copies. Baselines
stay shared across shards (one unmutated run per distinct command, whichever shard reaches
it first). Same 309 entries, same verdicts: **1m59s** at `--jobs 8`, then the default
(6.2x), and **1m24s** at `--jobs 16` (8.7x). The test transport reaps its session when the
test shell exits. A surviving child can hold captured stdout or stderr open after the
shell is gone. Waiting for pipe EOF first used to turn a completed test into a 300-second
baseline timeout. Each test starts with stdin closed, so inherited terminal input cannot
stall a fixture. `test-mutation-gate.sh` pipes a marker to the parent and proves the child
cannot consume it. `test-mutation-pipe-reaping.sh` proves the transport closes captured
pipes on both the baseline and its mutant. Its own mutation removes the exit watcher. The
Windows harness proof writes its JSON result under ignored `logs/code-quality/` inside its
throwaway copy. Now every verdict is printed the moment its entry completes, flushed and
tagged `[j/J]` with the shard that proved it. A closing
`FAILED: n of m
entr(ies), in manifest order: …` line puts the failures back in manifest
order. It used to be buffered and printed in manifest order at the end. Python's block
buffering of a piped stdout turned that into NOTHING when CI killed the job, not even the
header (§ [The mutation gate in CI, sharded](#the-mutation-gate-in-ci-sharded)). Measure
one run at a time. Two runs racing each other on one host report numbers that mean
nothing, which is how the first attempt at this paragraph was thrown away. The default is
every CPU the process may use (`os.process_cpu_count()`, so `taskset` counts), capped at
the number of entries. So a one-id run still makes one copy. The count is also capped at
how many mirrors a quarter of the temp filesystem's free space holds. Each shard is a full
copy of the tree, and on tmpfs that copy is RAM a build may need. The run says so when
that cap bites. `--jobs 1` is the old serial behaviour; `--in-place` is always serial.

`--workspace-root /mutation-work` opts into fixed `worker-0`, `worker-1`, … paths inside a
fresh private root. Use the same container-private absolute path in separate containers.
The earlier pinned
[sccache Rust implementation](https://github.com/mozilla/sccache/blob/965c01943a40c9df96264474bbe28ba98f2e1487/src/compiler/rust.rs#L1753-L1794)
hashes Cargo environment values and the compile directory. So random mirror paths prevent
reuse, even for unchanged dependency sources. The option still copies and restores each
mutant separately, shares the existing baselines and retains worker, timeout and disk
caps. Worker assignment can still change cache hits.

The root must not exist, overlap the source or use a symlinked parent. Allocation
is exclusive; cleanup checks root identity and the literal parent, and a cleanup
failure fails the run. Each invocation owns its root until cleanup completes.
The option refuses `--in-place`; check-only modes allocate nothing. Default
temporary mirrors retain their existing behavior. `test-mutation-workspaces.sh`
checks real child commands, fixed parallel slots, refusals and cleanup failures;
it does not prove compiler hits, concurrent-writer authentication or native Windows
behavior. Measure real cache deltas separately after cleaning only the owned Cargo
target. Source and compiler caches stay outside the disposable root.
Copies of `verify_mutations.py` carry `mutation_workspace.py` beside
`mutation_parse.py`, `mutation_push.py` and `mutation_shards.py`; workspace and
relative-target path checks share that owner. The real consumer-hook fixtures carry
the same closure: their local Git pushes check both successful delivery and
stale-recipe refusal. Removing the workspace companion must fail those assertions;
linter doubles and local remotes do not qualify downloaded tools or public pushes.
The fixture clears both inherited Git configuration transports before setting its
own hook paths. Parameter and counted-environment canaries prove this isolation
when the suite itself runs from a hook.
Copy-failure coverage also injects a transport error through the shared Python
fixture, so rootful containers exercise the same fatal-copy verdict as other users.

Symlinks carry TWO properties here, not one. `mirror_tree` copies with
`follow_symlinks=False`, so a link stays a link. Dereferencing would pull whatever it
points at (a host binary, a device node) into a copy made once per commit. It would also
turn a path the tests see as a link into a regular file. This repo has a live instance
inside the copied scope: `docs/.venv/bin/python` → `/usr/bin/python3`, an absolute escape.
Keeping such a link AS a link is not enough by itself. A test running inside the copy can
still read and write through it to the host path. So `mirror_tree` now does not copy a
link whose `realpath` falls outside the tree at all. Four symlinks exist in the copied
scope, all under `docs/.venv`, and exactly one of them escapes. And precisely BECAUSE the
copy holds links rather than contents, a write through one would land outside the copy. So
`apply_and_run()` refuses a symlink target outright and fails with
`target is a
symlink -- a write through it escapes the copy`. The check sits before the
existence test, because `os.path.exists` follows links and a dangling one would otherwise
be reported as `target missing`. Restoring afterwards is not a defence. The outside file
would hold the mutation *while the test runs*. That is exactly the transient-write hazard
this whole rewrite was about. Selection happens first, so a `--changed` hook run that
selects nothing (the common commit) copies nothing at all.

| flag | use |
| --- | --- |
| *(none)* | every entry — CI, or before a release |
| `--changed` | only entries whose target — or a file their `test` command names — is committed since `--base` (default `origin/main`), staged, or edited. The by-hand proof (the pre-push hook uses `--push-range`, CI runs every entry, sharded); the commit hook no longer uses it (see the cost budget below — those are push semantics, and a hook re-paid them once per commit). Until 2026-09-03 this took the FIRST non-empty of those three, so a staged file was never selected while unpushed commits existed: the hook let a stale mutation through and the next, unrelated commit tripped on it |
| `--push-range <remote>...<local>` | only entries the committed range changes, plus recipes it adds or edits; repeatable. The pre-push hook's scope ([the pre-push hook](#the-pre-push-hook)) |
| `--delegate-webgpu` | count entries whose suite needs a real WebGPU adapter, or pwsh on a host without it, as CI's to prove, and print the count per suite. Chrome suites run here. Refused with `--shard` |
| `--only <id>` | one entry, while writing it |
| `--root <dir>` | which tree to copy and check. It is copied too — pointing the gate at a mirror is a second belt, not the isolation mechanism |
| `--jobs <n>` | how many mutations to prove at once, one mirror each (default: the CPUs the process may use, capped at the entry count and at a quarter of the temp filesystem's free space). Every mutation is still applied, run and restored alone, inside its own shard's copy |
| `--workspace-root <absolute-path>` | fresh private root with fixed per-worker paths; refuses existing paths, source overlap and symlinked parents. Cleanup failure is fatal. Use a container-private path; check-only modes allocate nothing |
| `--shard K/N` | prove only `entries[K::N]` of the selection (`K` from 0), after `--only`/`--changed`. N runs over the same manifest prove every entry exactly once between them; a `K` outside `0..N-1` exits 2. CI's mutations jobs are the one caller, through preflight's `PREFLIGHT_MUTATION_SHARD` |
| `--shard-costs <table>` | with `--shard`: prove shard K of the plan built from the cost table instead of `entries[K::N]` ([the shard plan](#the-shard-plan)). The hub's CI passes it through preflight's `PREFLIGHT_MUTATION_COSTS`; consumers keep the round-robin slice |
| `--parse-check` | refuse every selected recipe whose mutant does not parse, and run no test ([mutants must parse](#mutants-must-parse)) |
| `--in-place` | mutate `--root` itself, no copy. The pre-2026-09-03 behaviour, kept for the gate's OWN fixtures: their test commands name the subject by absolute path, so nothing would bite inside a copy. Never point it at the repo |

### Mutants never run stale bytecode

Python reuses a cached `.pyc` when its source has the same size and the same
mtime second. Two same-size mutants of one module, run back to back in one
worker, could therefore run the first mutant's code for the second. That mutant
then survived only on fast hosts (`handoff.runtime-source-selected-checkout`, seen
in the pre-push hook). `apply_and_run` deletes the target's `__pycache__`
entries after it writes the mutant and after it restores the original. Other
importers of the target are not covered; they read their own unchanged files.

### Mutants must parse

A mutant that no longer parses bites for its syntax error, not for the guarantee it
removed. Any test that sources or imports the file then fails. Five recipes once bit only
that way. The gate now refuses such a recipe before its test runs, with
`FAIL: <id> -- the mutant does not parse (...)`, and `verify_mutations.py --parse-check`
runs that check alone, without a test.

The check (`docs/scripts/mutation_parse.py`) reads `*.sh` files and files with a `bash` or
`sh` shebang through `bash -n` after stripping CR. It reads `*.py` through `compile()`,
and every `*.ps1`/`*.psm1` text through one `pwsh` process. It refuses a recipe only when
the original target parses. A missing parser fails the run; it never skips. It does not
read other languages (YAML, JSON, JavaScript, Dockerfiles, CMake) or code embedded in
another file (heredocs, workflow `run:` blocks). It also does not catch names that parse
but cannot resolve at run time. A rewritten recipe keeps the edit valid: replace a removed
branch body with `true` or `pass` rather than deleting the only statement in it.

`test-mutation-parse.sh` proves each arm, and the `mutations.parse-*` recipes
prove that suite.

Mutation fixtures pass temporary paths as Python arguments so native Windows
receives the same path used by the actual gate. Synthetic host-skip cases override
only the gate's host-skip fact; changing `sys.platform` also changes executable
lookup and can falsely hide bash.exe from the required mutant parser.

The torchvision patch fixture loads its temporary patched module through
`runpy.run_path` with explicit compiler and environment facts. It executes the
real patch's launcher selection, drift refusal and reverse check. Isolated
fixture controls cover this harness; complete source qualification and actual
wheel/cache measurements require their own results.

### The mutation gate in CI, sharded

A slow suite is fixed at its source
([`onnxruntime-single-source.md` § How G4 runs](onnxruntime-single-source.md#how-g4-runs-one-judging-pass)
is one). The timeout is not raised, and these nightly jobs do not sample.

**The current layout.** `preflight.sh` stays the one source of the slug:

| job | runs | timeout |
| --- | --- | --- |
| `preflight` | `PREFLIGHT_SKIP=mutations bash linux/scripts/preflight.sh` — every other slug | 45 min |
| `mutations` × 9 (`shard: [0, 1, 2, 3, 4, 5, 6, 7, 8]`, `fail-fast: false`) | `PREFLIGHT_ONLY=mutations PREFLIGHT_MUTATION_SHARD=K/9 PREFLIGHT_MUTATION_COSTS=docs/scripts/mutation-costs.json bash linux/scripts/preflight.sh`, which passes `--shard K/9 --shard-costs …` to `verify_mutations.py` | 30 min each |

The nine jobs prove shard K of one deterministic plan, so they prove every entry exactly
once. Suites pin that the plan partitions the manifest and that the matrix lists `0..N-1`
for the `N` its jobs pass. Every `mutations` job repeats the preflight job's setup (uv,
pytest, PyYAML). Without them the baselines fail unmutated, as they once did. Each job
still shards its slice over `--jobs` mirrors, and each job runs the baseline of every
distinct command it holds.

### The pull request check

A pull request runs `preflight` and `submodule-cycles` as the nightly run does, plus
`pr-mutations`: `verify_mutations.py --push-range "origin/${BASE_REF}...HEAD"`, the
pre-push hook's selection over the base branch ([§ The pre-push hook](#the-pre-push-hook)).
It is the one sampled CI run, by owner decision. The selection is deterministic, and the
nightly shards still prove every entry.

- The checkout fetches full history. A shallow merge commit has no merge base, and the
  diff exits 2.
- No `--delegate-webgpu`: CI has the adapter.
- `PR verdict` (`linux/scripts/pr-verdict.sh`) runs with `if: always()` and needs every
  pull request job. A skipped required check counts as passed, so only `success` is
  green. Branch protection on `develop` requires it.

`test-hub-nightly.sh` holds the wiring; `test-pr-verdict.sh` holds the script.

### The Windows lane

Some suites only Windows can run: Pester-style suites, and suites that test Win32
behaviour, Windows drives or Windows path semantics. On a Linux shard such a suite fails
before any mutation, a vacuous bite. Such a suite carries this line, alone and unindented,
right after `#requires`:

```text
# mutation-gate: runs on the Windows lane
```

Off Windows, `verify_mutations.py` hands every recipe whose `-Only` list names a marked
suite to the Windows job. It prints `delegated N entr(ies) to the Windows job` and counts
them as delegated in the coverage line. On Windows every recipe runs. `--windows-lane`
selects only the marked recipes and is refused off Windows.

The `mutations-windows` job in `windows-x64.yml` installs the pinned Python and Pester 6.2
and runs `verify_mutations.py --windows-lane`. The workflow also triggers on changes to
`mutations.json` and the runner scripts, so a recipe change reaches the job.

Mark a suite only when porting it is not the fix. A suite that fails on Linux only because
it calls `Join-Path` on a `C:` path, or names `$env:SystemDrive`, gets the portable form
instead. Moving a suite moves every recipe that names it.

`test-mutation-lane.sh` covers the selection and the delegation on Linux. Not covered: the
Windows job itself, which runs only in CI.

### One build cache per mirror

Each `--jobs` worker proves its entries in a mirror of its own and hands every test it
runs the mirror's directory name as `MUTATION_MIRROR`. A recipe that keeps a build cache
outside the mirror must key it by that name,
`CARGO_TARGET_DIR="${RUNNER_TEMP:-/tmp}/<name>-${MUTATION_MIRROR}"`. Cargo names a
workspace member's artefacts without its absolute path. So two mirrors on one target
directory overwrite each other's fingerprints, and a mutant runs the other mirror's
unmutated binary. OxidANT's text recipes survived that way in CI while they bit with
`--jobs 1`. `test-mutation-shards.sh` holds two jobs to two names; recipe
`mutations.mirror-name-unset`.

Each test run also starts with an empty `XDG_CACHE_HOME`. So a suite that runs `uv` pins
`UV_CACHE_DIR` to a persistent cache of its own. A cold cache downloads from PyPI on every
run, and the shared `~/.cache/uv` lock is held by other uv users (`test-python-types.sh`).

### The shard plan

Earlier the jobs proved `entries[K::N]`, so a command whose entries spread over all eight
slices paid its baseline eight times. That came to 2,269 baseline runs for 469 commands, a
third of the gate's work. `docs/scripts/mutation_shards.py` now groups each test command's
entries onto one shard, so its baseline runs once per round. It packs the commands longest
first onto the lightest shard, by the cost table `docs/scripts/mutation-costs.json`. It
splits only a command that costs more than a whole shard. Inside a shard it interleaves
the commands, so a free mirror starts another baseline instead of waiting on one command's
baseline lock. Each job prints its plan line: how many commands it holds and how many had
no recorded cost (they get the median).

The table holds each command's baseline seconds and seconds per entry. The gate
prints them on stderr, one `cost` line per command when its last entry ends;
refresh the table from a green run's log:

```bash
gh run view <run-id> -R Kataglyphis/ANTfrastructure --log > logs/code-quality/mutations-run.log
python3 docs/scripts/mutation_shards.py --from-log logs/code-quality/mutations-run.log \
  --manifest docs/scripts/mutations.json --write docs/scripts/mutation-costs.json
```

**Measured on the round-robin and planned runs**. On round-robin slices (run 41183472080,
3,968 entries) the eight jobs summed 11,287 s, 2.85 s per recipe, and the slowest took
1,562 s of its 30 minutes. Over the first six green planned runs (41189788344 to
41204714575, about 4,040 entries), they summed 7,340-8,227 s, a median of 1.92 s per
recipe. The slowest job took 1,060-1,155 s. Every id bit exactly once, and the shards held
491 or 492 distinct commands between them, one baseline each.

A stale table still proves every entry exactly once; it only balances worse. Refresh it
when a suite got markedly faster or slower, from runs after that change only. The table
takes each command's median, so older runs keep the old weight. A table built across a
speedup of `test-runtime-image-gates.sh` (25.6 s to 14.9 s per run) planned the shards
26.6% apart. Rebuilt from the four runs after the speedup, they came out even. Without
`--shard-costs` the gate keeps `entries[K::N]`, which is what consumers and
`validate_consumer_mutations.py` use. `test-mutation-shards.sh` proves the partition, the
grouping, the split, the balance and the interleaving.

Keep each job under about 24 minutes. When one gets close, make the costliest commands
cheaper first. Give a suite `-k` sections and prove each recipe on the cheapest section
that bites it.

The 30-minute budget includes job setup and cleanup. In one CI run,
[shard 0](https://github.com/Kataglyphis/ANTfrastructure/actions/runs/39793092934/job/119873728596)
proved all 532 selected entries, printed a passed preflight summary, and was then canceled
at the job boundary. Eight shards halve that 532-entry slice without sampling or raising
the timeout. Baseline failures still fail.

The shards install no Pester. So a recipe whose test is a Pester-style suite (`BeforeAll`,
`Context` and the other Pester-only keywords) skips there. It then fails every run as a
vacuous bite. Put the cases a recipe needs in a harness-style suite, or mark the suite for
[the Windows lane](#the-windows-lane). `test-mutation-pester-targets.sh` refuses a recipe
that names an unmarked Pester-style suite.
`CMake.CPackDiagnostics.Tests.ps1` runs the CPack export, log selection, sorted tails and
missing-directory cases through the harness on both hosts. It lifts the canonical batch
logger over a state fixture. The remaining CMake Pester cases keep their separate full-run
coverage. The cleanup unit-boundary recipes use `Stevedore.StorageUnits.Tests.ps1` through
`Invoke-HarnessSuite.ps1`. Existing Pester reclaim controls remain in the full Windows
run. Copied-module source views use the portable `BuildKit.MountStub.Tests.ps1` fixture.
`BuildKit.ModuleClosure.Tests.ps1` retains its separate Pester closure checks.

`CrossBundle.PackageCheck.Tests.ps1` proves package callback output and failure contracts
under a cold harness on both hosts. Its install fixture is shared with the Windows-only
CMake/batch suite; real archive validation remains in the package licence suites.

A recipe's cost is one run of its command, so name the narrowest command that bites. Use
`-k <section>` on a bash suite using `t_sections`
([the harness](cross-build-verification.md#the-linuxscriptstests-suites)), `-k <test>` on
a unittest file, or
`pwsh -NoProfile -File windows/scripts/tests/Invoke-HarnessSuite.ps1 -Only <suite>` for a
harness-style suite that needs only `TestHarness.psm1`. That driver skips the modules,
Pester detection and tally of `Invoke-Tests.ps1`. A suite that depends on implicit imports
fails its baseline rather than losing a bite. Import required modules in the suite. The
same cases must stay in unfiltered discovery, so preflight and Windows CI still run them.

A failed baseline reports its first three and last three nonempty lines, capped
at 500 characters per line. This retains the first diagnostic and final summary
when a multiline browser report would otherwise hide the failure. It changes
the diagnostic only; a failed or timed-out baseline never counts as a bite.

**Locally nothing changes**: `make preflight` and `bash linux/scripts/preflight.sh`
without the variables run every entry. To reproduce one CI job, set the same two
variables; to time one, give it the runner's 4 CPUs as well (below).

**Measured in one session**, in the CI-parity container, one run at a time. The image ran
as uid 1001, with gawk as `awk` and the image's venv python off `PATH`. The serial cost —
one run of each distinct test command × (entries + 1) — fell from **11469 s** on
`fd3a8e1f` to **6633 s**. For `test-critical-fixes.sh` alone, the share fell from **6044
s** to **901 s**. A second session measured the new tree at 5816 s. Sessions differ by up
to 17%, so compare numbers from one session only. The whole 1172-entry manifest took
**18m39s** at `--jobs 16` on 32 cores. 1164 entries bite, and the 8 under
`test-compiler-cache.sh` are vacuous there only because the image ships a real sccache.

**Measured before the plan, on four slices.** A lab run pinned to 4 CPUs was not a runner.
Under `taskset`, `os.cpu_count()` still reports the host's 32, so `verify_mutations.py`
picked `--jobs 8` where the runner's 4 vCPUs gave it 4. It now reads
`os.process_cpu_count()`, which honours `taskset`. An early lab slice timed that way
(6m16s) is no CI figure. Run as the runner runs it — `taskset -c 0-3` plus
`PYTHON_CPU_COUNT=4` — slice `1/4` took **12m09s**. For the runner, each slice's serial
cost is scaled by the gate's measured CI time on `2943b70d`. That measurement covered 843
entries: 1333 s on a fast runner, 1693 s on a slow one. The scale is the CI time over that
tree's serial cost in the same session. Three sessions put a slice at 10.0-12.4 min on a
fast runner and 12.7-15.7 min on a slow one. The spread comes from the session, not the
slice. The one entry that sits out the gate's 300-s per-entry timeout
(`mutations.timeout-kills-tree`) is paid by whichever shard holds it. The same scaling
puts `fd3a8e1f`'s whole gate, in one job, at 66-84 min; CI killed it at 45. The first CI
run is the proof.

### The pre-commit hook's cost budget

The hook advertised ~11 s. Measured on this tree, the batch commit `06e1e24e` (43 files)
took it **5m26s**. The mutation step was all of it: a full uncapped run of the 132 entries
those files own measures **322 s**. AGENTS.md was wrong by a factor of thirty. A hook that
slow is the one its own header warns about — it teaches `--no-verify`, which is worse than
no hook.

Two things were wrong, and both are fixed in the hook, not in the gate:

**Scope.** `--changed` unions three sets, one of which is *everything committed since
`origin/main`*. Those are PUSH semantics. In a pre-commit hook they mean every commit of a
batch re-pays for all the commits before it. So the tenth commit of a session is the most
expensive one, even if it touched one file. The hook now selects on the STAGED changed
lines, not on the staged files. An entry runs only when a changed line falls inside the
lines its find occupies. The staged file list still scopes `shellcheck` (`--files`) and
the doc gates. `--changed` keeps its meaning for a by-hand proof; the pre-push hook uses
`--push-range`.

**Which index.** The staged list is read once, from the index git names in
`GIT_INDEX_FILE`. `git commit -a` and `git commit <path>` build the commit's index in a
lock file (`index.lock`, `next-index-<pid>.lock`). The plain index does not list their
files yet. Read from it, the staged `shellcheck`, the doc gates and the mutation sample
saw no file, and the hook said OK. The hook unsets the variable for everything it starts,
so only the staged-list read and the plan's own `git` reads get the path. A list that
cannot be read stops the commit. `tests/test-precommit-hook.sh` commits for real with
`-a`, with a path and plain; recipes `pre-commit.commit-a-reads-its-own-index`,
`pre-commit.plan-reads-the-commit-index` and `pre-commit.unreadable-index-stops`.

**A host without a parser** (CON279). A mutant is parsed before its suite runs, so a host
with no `pwsh` (a Raspberry Pi dev host) failed every PowerShell sample with
`pwsh is not on PATH, so ...`. When the gate's output says `is not on PATH, so` and the
clone sets `git config kataglyphis.imageRunner "<command> --"`, the hook runs the same
`--only` sample once more through that command. That run decides. A surviving mutant, or a
clone without the setting, stops the commit as before. It is the pre-push hook's CON277
rule. The host part of that rerun passes `--delegate-webgpu`, so Chrome samples prove here
and only a WebGPU-adapter sample leaves.

**Cost.** Even staged-only, the mass is lopsided. The totals above spread over a handful
of suites, and `test-code-complexity.sh` alone owned more than a fifth of the manifest
when it was measured. Each entry costs one full run of its suite: 0.5 s for a cheap one,
3.2 s for `test-code-complexity.sh`. Touching one gate script can therefore be a minute on
its own. No selection rule makes that both complete and fast. So the hook **samples**, and
says so:

- only entries whose find sits on a staged changed line: each is placed in the staged
  blob, and one whose find does not occur exactly once is sampled, not skipped,
- at most `PRECOMMIT_MUTATION_CAP` entries (default **16**; `0` = uncapped),
- **newest first** — `mutations.json` is appended to, so the newest entries are the ones
  written in the commit being made, the ones most likely never to have bitten,
- and when it cut, it prints `SAMPLED <n> of <m> entries on changed lines … NOT full coverage`.
  A green hook must never imply coverage it did not pay for; that rule has cost
  this repo enough already (`## Proving a gate can go red`). `make preflight`
  and CI still run every entry.

Measured against the merged 309-entry manifest on a 32-core host. The whole hook ran end
to end against a real staged index, with the parts timed separately.

| step | one-file commit (`linux/scripts/preflight.sh`) | this wave's own 77-file diff |
| --- | --- | --- |
| 18 fast whole-tree slugs | 6.4 s | 6.4 s |
| `shellcheck -S error` + warning ratchet, staged only | 0.3 s (1 file) | 14.1 s (45 files) |
| doc-duplication gate, only when `docs/*.md` moves | — | 0.2 s (8 files) |
| mutation step | 8.7 s — all 9 matched entries, no sampling | 13.4 s — 16 of 264, sampled |
| **hook, end to end** | **15.0 s** | **33.0 s** |

Both columns predate the changed-line selection: they timed the by-file sample. Neither
column is a worst case. The sample is newest-first and NOT cost-aware. Its cost depends on
which suite the newest matched entries belong to, not on how many files are staged. A
one-file commit that happens to stage a *gate* script can cost more than a wide one. A
commit that touches no mutation target at all skips the step entirely.

**Derived doc numbers**. When `docs/scripts/mutations.json`, the hook itself or a page
that quotes their numbers is staged, the hook also runs `test-doc-numbers.sh`. It costs
8.1 s on the Windows dev host and nothing on a commit that stages none of those files. It
is here because adding a mutation changes the total the owning page quotes. The hook said
OK over a stale one, and CI's preflight and all four mutation shards went red on it (run
36022089345).

**The cap moved 6 → 16**, when the gate learned to shard. Same rig, and the same
newest-first sample of the 77-file diff, measured both ways. 6 entries cost **9.3 s**
sharded against **15.5 s** serial. 16 cost **13.4 s** against **44.9 s**. Sixteen sharded
therefore costs 4 s more wall time than six used to, while proving 2.7× as many entries.
That is the whole trade. The hook's budget is seconds of WALL time, and sharding is the
only thing that buys coverage without spending more of it. End to end the same commit is
**33.0 s** at 16 and **29.0 s** at 6.

`--print-mutation-plan <cap> <manifest> <file-of-staged-paths>` prints
`plan <run> <matched>` and the ids, without running anything. It reads the staged lines
from the repository it runs in. So `tests/test-precommit-hook.sh` drives it from a fixture
repository. git never passes arguments to a `pre-commit` hook, so it cannot fire by
accident.

The suite also drives the hook END TO END. A stub `git` feeds it a staged-file list, and a
stub `verify_mutations.py` records the argv it is handed. Each of these is pinned by a
mutation: the `SAMPLED` notice, the agreement between the number it states and the ids
actually run, and the abort on a surviving mutation. Their recipes are
`pre-commit.notice-is-printed`, `pre-commit.notice-count-is-the-run`,
`pre-commit.uncapped-claims-no-sample` and `pre-commit.mutation-failure-aborts`. Before
that, deleting the notice call left every suite, the registry and preflight green.


Adding a fix without a mutation entry is allowed; adding a *gate* without one is how the
next inert check gets in. The gate guards itself. 132 entries (`mutations.*`) neuter its
survivor-reporting, its file restore, its baseline pass and its use of the copy. They also
neuter the opt-in-ness of `--in-place`, the cleanup of the copy and both production call
sites. The rest cover the exclude list, the single-match rule, `copy2`, both halves of the
symlink contract, the streamed report and the CI shard split. The isolation proof is a
witness file. The fixture's test command `cp`s the pointed-at subject somewhere else
*while the mutation is applied*. The suite asserts that snapshot still reads `GUARD=on`.
An after-the-fact byte comparison cannot tell isolation from a successful restore.

**Isolation is a DEFAULT, and a default is one flag from being off**. Nothing in the code
stops `--in-place` being appended to preflight's `run_check mutations` line. It could
equally be appended to the hook's `verify_mutations.py "${_only[@]}"` line. Every suite in
the repo survives that edit, and the consequence is precisely the hazard above.
`test-mutation-gate.sh` therefore reads the call sites out of
`linux/scripts/preflight.sh`, `linux/host-config/git-hooks/pre-commit` and `pre-push`. It
asserts that each still invokes the gate. Those calls are `run_check mutations`, the
hook's single `verify_mutations.py "${_only[@]}" ||` staged-file run, and pre-push's
`--stale-check` and `--changed` runs. It also asserts that no invocation line carries
`--in-place`. Four entries (`mutations.preflight-callsite-isolated`,
`mutations.hook-callsite-isolated`, `mutations.preflight-runs-the-gate`,
`mutations.hook-runs-the-gate`) flip each call site and must bite. The test only READS
those files; they belong to other gates.

**Three properties of the copy are pinned rather than assumed**. `COPY_EXCLUDES` is
membership, so emptying it is invisible to every functional test — the run just gets
slower and clones `.git`. The suite plants a payload in each excluded tree. It has the
fixture's test command list what it can see from *inside* the copy, and asserts none of
them arrived. That keeps each invocation from becoming a whole-checkout clone, at the
mirror cost measured above. `copy2`, not `copyfile`, carries the mode across, so a mutated
`.sh` is still executable in the copy. The suite chmods its subject and has the test
command require `-x`. Losing that would turn every shell test red for the wrong reason — a
vacuous-bite storm, not a verdict. A `find` string matching MORE than once is now an error
(`ambiguous, name one edit`). Earlier, that was a silent first-occurrence edit that
neuters one of several copies, leaves the guarantee half-standing, and reports a false
`SURVIVED`. Zero matches was already `stale`. Every entry matched exactly once when the
rule landed.

### The pre-push hook

Like pre-commit, it first clears the `GIT_DIR` family git exports to hooks; the
gate's fixtures otherwise act on this repository ([failure-modes.md](linux-cross-failures.md#a-push-leaves-the-repo-bare-corebare-and-coreworktree-do-not-make-sense)).

The commit hook samples and CI runs everything. The push hook catches recipes that stopped
applying. `--stale-check` runs `applicable()` over every entry without running any test.
It costs one read per target, not a suite run. It reports a missing target, a symlink
target, a `find` string that matches zero times or more than once, and a no-op `replace`.

What it does NOT do is ask whether a test can fail. The suite pins that: a manifest whose
mutation the tests SURVIVE passes `--stale-check` and fails the gate. A caller that ran
only the cheap pass and called it coverage would be the exact false green the gate exists
to find.

`linux/host-config/git-hooks/pre-push` runs four steps, cheapest first, and stops at
the first red:

1. **The remote's tip.** Git hands the hook the tip it saw at connect time. A tip this
   clone has not fetched means another push landed since the last fetch. Git rejects that
   push after the hook, so the hook refuses at once and says to rebase.
2. **`test-doc-numbers.sh` and `verify_comment_size.py`** over the whole tree, about
   10 s. A rebase changes both with no commit hook firing: a doc-number mismatch and a
   two-line comment each reached `develop` that way.
3. **`--stale-check` over the WHOLE manifest**, the only thing in the repo, outside CI,
   that reads every entry: under a second.
4. **The mutation gate with `--push-range <remote>...<local> --delegate-webgpu`**, one
   range per pushed ref. If its only failures are baselines already red on this host, and
   the clone sets `kataglyphis.imageRunner`, the hook proves those ids again through that
   command. That run decides (`linux/scripts/lib/hook-host-red.sh`). The pre-commit sample
   does the same. On the Windows dev host, where a few suites expect POSIX paths or a
   Linux interpreter (CON338), a clone sets
   `git config kataglyphis.imageRunner "bash linux/scripts/run-in-ci-image.sh . -- bash -c"`.

A new ref counts from `origin/develop`, or `origin/main` where no develop exists.
A deleted ref proves nothing. `PREPUSH_MUTATION_JOBS` caps the gate's own default, one
job per CPU.

**What a push proves.** `--push-range` selects entries whose target or test file the
committed range changes. It also selects recipes the range adds or edits, since a new
recipe on old code touches neither file. Unlike `--changed`, it ignores staged and edited
files, which the push does not carry. A failed `git diff` exits 2 instead of reading as an
empty push. The gate's `coverage:` line states the result: proved, selected, delegated and
skipped against the manifest total. Only a run that proved every entry says
`the whole
manifest`, and only that run closes on `every recorded mutation is caught`.

**Chrome suites run here; only a real WebGPU adapter goes to CI**. Since Chrome stopped
waiting on the desktop keyring
([docs-sites.md](docs-sites.md#a-locked-keyring-stalls-every-http-page)), the sidebar,
live-site and canvas suites pass on the build host. So a push proves them. A suite whose
cases need a real adapter has no adapter here and would fail the push. It carries the line
`# mutation-gate: needs a WebGPU adapter`, today only `test-ort-web-loader-chrome.sh`.
`--delegate-webgpu` keeps entries out of this run when a script their command names
carries that line. It prints one count per suite, and it still checks that those mutants
apply and parse. CI's Linux x64 `mutations` jobs prove them, and Linux treats a suite's
exit 77 as a failed baseline. The gate refuses `--delegate-webgpu --shard`, and
`test-mutation-push.sh` fails if preflight or a CI workflow passes either push flag. To
prove them before CI, run the gate in the image; it prints the line:
`bash linux/scripts/run-in-ci-image.sh "$PWD" -- python3 docs/scripts/verify_mutations.py --only <id>`.

**So do `pwsh` suites on a host without `pwsh`**. An arm64 dev host has none, so such a
recipe could never bite there. With `--delegate-webgpu`, an entry goes to CI if its test
command starts `pwsh`. The same goes for a suite that demands it with
`t_skip_unless "…" command -v pwsh`. Such an entry is sent to CI with the line
`needs pwsh, which this host lacks` when `pwsh` is not on `PATH`. The gate asks
`mutation_push.host_has_pwsh` only when such an entry is selected. It is set aside before
the parse check, since parsing a PowerShell mutant needs `pwsh` too, so CI both parses and
proves it. Pester matters only on [the Windows lane](#the-windows-lane):
`test-mutation-pester-targets.sh` refuses an unmarked Pester-style suite, since the Linux
shards would skip it. The Linux image carries Pester at `PESTER_VERSION` for running a
Pester-style suite by hand.

**`git push --no-verify`** bypasses all of it. It is allowed only with a by-hand proof
named in the report: `python3 docs/scripts/verify_mutations.py --changed --base origin/develop --delegate-webgpu`
plus `bash linux/scripts/tests/test-doc-numbers.sh` and
`python3 linux/scripts/verify_comment_size.py`. `make hooks` installs both hooks.

**What it does not cover.** The checks read the working tree, not the pushed commit, so
the hook names any uncommitted paths. A change that reaches a suite only through a file
its command does not name selects nothing; CI proves that. A suite that needs an adapter
without the marker line runs here and fails the push. A push that lands during the
proof still loses the race: git rejects, and the retry after a rebase pays again.

Measured on 32 cores with load between 5 and 62 from parallel work. Each row replays one
past commit as a push; *after* includes the 10 s of cheap checks.

| commit | entries selected | before | after |
| --- | --- | --- | --- |
| `11c90771` | 10, 1 Chrome | 306 s, failed on the Chrome stall | 16 s |
| `2a3d52e3` | 55 | 38 s | 51 s |
| `3052e9ff` | 106 | 331 s | 339 s |
| `cf88896d` | 481, 50 Chrome | 487 s, failed on the Chrome stall | 205 s |

Half of the last 60 commits selected at most 2 entries. `test-runtime-push-queue.sh`
owns most of the `3052e9ff` row, at about a minute per entry.

`tests/test-prepush-hook.sh` drives the hook over a stub git for its flags and abort
paths, and over the real gate for a rotted entry. `tests/test-mutation-push.sh` pushes
for real into a local bare remote: scope, delegation, the coverage line and each refusal.

## Mutation namespace repairs

Recipe IDs use a preflight slug or a declared descriptive family. Move a misplaced
recipe into its existing owning family while preserving its target, edit, test and
reason. Record a one-to-one old/new ID map with the validation evidence and retain
every recipe. The AMD package-provenance recipes belong to `packaging`; declaring
a second family for those same checks is unnecessary. Use the canonical mutation
merge driver for the validated additions after removing only the mapped old IDs.
