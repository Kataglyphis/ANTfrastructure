<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Gate history

Part of [Code quality tooling](code-quality-tooling.md). The sections below moved here from that page unchanged; its headings stay behind as pointers, so existing links keep working.

## Nine gates that left the unproven list (2026-09-05)

`gate-proofs.allow` froze **12** preflight slugs at the 2026-09-03 baseline with
neither a suite nor a mutation. Three left on 2026-09-04. This wave closed nine
more, each the same way: a characterisation suite driving the REAL gate in a
throwaway tree, every case asserting the exit code and not only the message, plus
mutations over the gate's own script that turn that suite red.

Two rules shaped every one of them.

**A gate has to be able to be GREEN.** Each suite opens with a healthy fixture.
Without it a red case proves only that the fixture is broken.
GPU graph dry-runs set a synthetic immutable `APP_REF`: a moving default otherwise
contacts GitHub before a graph assertion. `test-app-ref.sh` retains ref-resolution coverage.

**Advisory is a contract, not an omission.** Four of these gates deliberately
report findings without failing — the extraction is heuristic, or the divergence
is sometimes legitimate. Each of those has a mutation that makes the advisory
FATAL and a case that catches it. A suite that pinned only the message would let
the two kinds swap places silently.

### Android library stage parity (`android-parity`)

`01-core/verify-android-stage-parity.sh`. The five `android-*` stages in
`Dockerfile.android` are copy-paste ON PURPOSE — separate stages are what makes
BuildKit build them concurrently — so the gate makes the copy mechanical:
normalise `ARG ANDROID_LIB`, drop comments and blanks, require the five blocks to
be byte-identical.

`tests/test-android-stage-parity.sh` pins the two deliberate differences (the
LIB value, per-stage comments) against six ways to break it, of which two are the
ones a reader would not think of: a divergence in the LAST stage (the first is
the reference, so a loop that stops early lets the tail drift), and a stage the
gate can no longer FIND — a rename that quietly drops a fifth of the Dockerfile
from the comparison. `android-parity.stage-list-complete` is the same hazard from
the other side: the script's own `STAGES` list is the contract.

### Patch integrity (`patch-integrity`)

`verify-patch-integrity.sh`. A malformed or orphaned patch only detonates hours
into a cross build, so the gate reads every `*.patch` statically: it must parse as
a unified diff (`---`, `+++`, `@@` all three), and some `*.sh` must name it.

The apply SITE is advisory: a raw `git apply` reports INFO and still passes,
because some sites legitimately pre-date `apply-patch.sh`.
`patch-integrity.raw-apply-site-is-advisory` is what keeps a later tightening from
turning a green tree red for no build reason. The corpus being `*.sh` is also
pinned: a patch named only in a doc is still applied by nothing.

### Script COPY coverage (`copy-coverage`)

`verify_script_copy_coverage.py`. The bug it was written for was TRANSITIVE:
`Dockerfile.package` COPY'd and RAN `install-deps.sh`, which sourced
`/opt/scripts/03-media/core/common.sh` that the image never had — exit 127, deep
inside a build. So the suite's load-bearing case is the transitive one; a
direct-references-only check calls that image complete.

Four more shapes are pinned because getting any of them wrong makes the gate red
on a HEALTHY tree, which is how a gate gets switched off: a directory COPY
provides everything beneath it, a per-RUN bind mount counts as provided, a COPY
wrapped over backslash-newlines is one logical line, and `KNOWN_BASE_PROVIDED` is
keyed per Dockerfile so an inherited path cannot leak to every image. Two more
cover the vacuity edges: a tree with no Dockerfiles fails rather than reporting a
clean sweep, and `--report-core-usage` stays read-only — its own docstring calls
its counts a lower bound.

### Dockerfile context paths (`context-paths`)

`verify_dockerfile_context_paths.py`, the other half of the question above:
`copy-coverage` asks whether a path referenced INSIDE a Linux image was
provided, this one asks whether the host-side source exists at all — every
`COPY`/`ADD` source and every `--mount=type=bind,source=` in every tracked
Dockerfile, Windows lane included.

It exists because two of them stood broken for weeks. An archive sweep moved
`Test-SccacheWrite.ps1` into `diagnostics/archive/` and left
`Dockerfile.sccache-write-probe` mounting the old path; #137 deleted
`windows/upstream/sccache-nvcc-quote-fix` and left `Dockerfile.probe` mounting
it, which killed EVERY `-ProbeScript` solve, live probes included. Both fail at
BuildKit's context checksum — before instruction one, so the message names a
path and not the lane that died — and both were static facts about the tree the
whole time. Both are fixed, and `diagnostics/archive/` has since been retired:
`Test-SccacheWrite.ps1` is back at `windows/scripts/diagnostics/`, which is what
`Dockerfile.sccache-write-probe` and `Dockerfile.media-builder` now name. The
paths above are the historical ones — kept because they are why this gate
exists, not because the tree still spells them.

The suite's load-bearing case is the sweep shape: the script exists SOMEWHERE,
just not where the mount says. The rest pin the false-red edges, because a gate
that is red on a healthy tree gets switched off: a `--from=`/`from=` source
names a stage and is not judged, a `${VAR}` segment is a wildcard (which value
the build arg takes is not a static fact), backslash-spelled Windows paths are
normalised, and a `# escape=` directive is honoured — read a Windows Dockerfile
with the backslash default and every source after line one is invisible.
`CONTEXTS` (the three Dockerfiles not solved from the repo root) and `GENERATED`
(sources a named script produces into the context first) are keyed per
Dockerfile, so neither can widen to another image, and both are mutated to prove
it. Untracked trees are out of scope: `external/` is somebody's local checkout
with its own build contract.

The suite deliberately has NO "the real tree is green" case. `verify_mutations.py`
mirrors the repo without `linux/webserver/dist`, so such a case would fail inside
every mutation workspace for a reason unrelated to the mutation. preflight runs
the gate over the real tree; that is where the whole-tree answer belongs.

### Ubuntu mirror consistency (`mirror-consistency`)

`01-core/verify-ubuntu-mirror-consistency.sh`. APT-HTTP is why this gate has two
halves. The original check only proved `use-fast-ubuntu-mirror.sh` was
REFERENCED — and that is exactly how the CA-bootstrap http downgrade shipped with
nothing restoring https for a custom mirror.

So the suite gives each half its own red. The WIRING half: `bootstrap_ca` must
call `restore_mirror_https_scheme`, and AFTER the ca-certificates install —
restoring earlier puts apt back into the chicken-and-egg the downgrade existed to
break. The OUTCOME half runs the real downgrade+restore pipeline on a fixture
sources file and requires it to END on https; `mirror-consistency.outcome-is-asserted`
is APT-HTTP itself, a call site that was present while the sources stayed on
http. A third case guards the fixture's own PRECONDITION: if the downgrade stops
landing there is nothing left to restore and the outcome check would pass for the
wrong reason.

### Runtime path consistency (`runtime-paths`)

`04-runtime/verify-runtime-paths.sh`, and the LOG31 note on it is literal: this
script once NEVER failed, an inner warning swallowed by an outer green. Its
contract is now split down the middle and the suite proves both sides.

Missing INFRASTRUCTURE — `runtime-paths.env`, `versions.env`,
`Dockerfile.package`, `Dockerfile.media` — is a broken tree and fails hard, all of
them reported in one run rather than one per invocation. Every path-mismatch WARN
stays advisory, because the ENV-block extraction is heuristic and produces false
positives on a healthy tree; `runtime-paths.warn-is-advisory` and
`runtime-paths.warn-scope-is-narrow` are the two mutations that keep a
well-meaning tightening from making the gate unusable.

### Version ARG consistency (`arg-consistency`)

`01-core/verify-arg-consistency.sh` is eight checks. Only one is advisory: the
`# noforward` coverage warning. Fatal: an ARG default that drifts from `versions.env`
(it wins silently on a plain `docker build`), a default-LESS ARG naming a
`versions.env` variable (the LITERTJS_VERSION class — an empty value), the script pin
checks below, the two case-mapped literals in `gcc.sh` and `common.sh`, the inline
GCC fallbacks (the gate prints how many it scanned — 33 today), and a hand-forward
duplicating the auto-forward (XC7).

The script pin checks live in `01-core/verify_pin_fallbacks.py`, whose header names
what they do not cover.

- **No literal fallback on a pin.** A pin key is a `versions.env` name ending in
  `_VERSION`, `_SHA256`, `_COMMIT`, `_REF`, `_RELEASE`, `_TOOLCHAIN`, `_TOOLS`,
  `_INDEX`, `_TAG`, `_DIGEST` or `_REV`. Any `:-` or `:=` literal on one fails.
  A matching one fails too. It is a second source, and it stays behind at the next bump.
  The scan sees nested expansions. It also sees Python `os.environ.get` and
  `os.getenv` defaults. It covers `linux/scripts` and `docs/scripts`.
  Other keys (paths, switches, arch lists) may keep a literal equal to `versions.env`.
  Two exceptions: the 'unset' log sentinel, and the switches in
  `SCRIPT_DEFAULT_DRIFT_ALLOW`. That set may only shrink.
  `GCC_VERSION` stays with the GCC literal check.
- **The pin reaches the RUN.** Take each script a `linux/Dockerfile*` RUN names.
  Each `${KEY:?…}` read of a `versions.env` key needs one route. The stage's ARG works;
  ARGs end at `FROM`. An ENV from the stage or a parent stage in the file works.
  So does a `versions.env` the RUN bind-mounts or the stage COPYs.
  A baked snapshot does not count. The sdk image carries the `versions.env` of its own
  build, and a media-only rebuild never refreshes it.
  Pins read through a sourced file are not graded.

The fix: read `${KEY:?<script>: KEY unset}`, and give the pin a route. A stage ARG
needs the key forwarded, so no `# noforward`. `sync_versions.py` holds its default.
A versions.env mount works when the script loads it.

The case worth naming is `arg-consistency.scan-vacuity-floor`. The GCC literal
scan refuses to report OK when it matched fewer than ten sites, because a refactor
that rewrites those literals into a shape the pattern cannot see would otherwise
make the gate find nothing, print a pass, and let the next bump drift unnoticed.
The suite drives that floor directly.

One trap the suite had to dodge, and the next editor will too: this file lives
under `linux/`, so a literal inline GCC fallback written out in the test source is
scanned as a REAL site. The fixture assembles the expansion from `printf`
arguments instead. The same rule applies to the version-snapshot generator's
basename — see below.

### Workflow lint (`workflow-lint`)

`lint-workflows.sh` names its own hazard: "a lint gate that checks nothing still
reports green". Two ways that happens, and both are driven against the real
`actionlint`. Linting the WRONG TREE: the optional root argument exists because a
submodule checkout puts this script inside the consumer, where the default root
resolves to ANTfrastructure; the suite gives it a broken checkout and a clean one and
requires the verdicts to follow the argument, and a root that does not exist to be
refused rather than fall back. Running an UNPINNED binary: with no `actionlint` on
`PATH` and an empty cache, a missing `ACTIONLINT_VERSION` and a missing
`ACTIONLINT_*_SHA256` each have to refuse, driven offline through a fixture tree
that carries its own `versions.env`.

`.github/actionlint.yaml` extends the known-runner-label set with the family's
`ubuntu-26.04` / `ubuntu-26.04-arm` preview labels, which the pinned actionlint
(still the newest release) predates. The config only ADDS labels — a genuinely
unknown label still fails, so the `runner-label` check stays live. actionlint resolves that config from the project it LINTS, not from this repo.
That is why every consumer that uses the preview labels carries its own copy of
the file — seven of them grew one; `lint-workflows.sh` runs actionlint from the
linted root and passes no `-config-file`, so the hub's copy never applies to a
consumer.

actionlint lints `run:` blocks by exec'ing `shellcheck` by name, and when that
name does not resolve it silently disables the rule and still reports clean. So
`lint-workflows.sh` resolves shellcheck through `lint-shell.sh --print-bin`,
refuses to grade when it cannot, and requires actionlint to report a planted
SC1010 before it trusts a clean verdict.

### The warning census

A consumer's CI runs it after a C/C++ build. It is not a preflight slug, and the hub's lint gates do not call it.
AccelerANTgine's `scripts/linux/ci-run-all.sh` runs it on each x64 lane against its committed
`scripts/linux/warning-census.txt`:

```bash
python3 "$(antfrastructure_path linux/scripts/verify_warning_census.py)" --lane "${MATRIX_ARCH}-${COMPILER}" \
  --census scripts/linux/warning-census.txt "${BUILD_DIR}/build.log"
```

`--write` rewrites that lane's rows from the logs and keeps the other lanes' rows; commit the file with the fix.

A Windows lane hands it one build's output, which `Invoke-CmakeConfigureAndBuild -BuildOutputLog <file>`
(`WindowsCMake.Common`) writes beside the combined build log, failed build or not. BeschleunigerBallett's
`Build-Windows.ps1 -WarningCensus` runs it per clang-cl configuration (lanes `windows-x64-clangcl-debug` ...).

It holds a lane's compiler warnings at a committed count per flag, the step between SYSTEM includes and warnings as
errors. It reads GCC and clang `path:line:col: warning: ... [-Wflag]` lines, clang-cl's
`path(line,col): warning: ... [-Wflag]` and MSVC cl's `path(line): warning C4244: ...`. It reads them from a ninja
log or a verbose one, after stripping the colour codes a clang on a terminal prints. It counts each `path:line:flag`
once, since a header's warning repeats in every unit that includes it, after normalising `.` and `..` in the path.
Only the repository's own code counts. A container's `/workspace/` prefix, a GitHub runner's checkout prefix and the
family's Windows container mounts (`C:/ws/`, `C:/ws-mnt/`) are stripped first. Then `third_party/`, `_deps/`,
`external/` and `vendor/` paths are foreign, and so is any path still absolute, such as a header under `/usr/`,
`/opt/` or `C:/Program Files/`. The Windows SDK's `C:/Program Files (x86)/` is foreign too, as its `(x86)` is not
read as a line number. A warning with no flag (GCC's "X redefined") counts under `-W(unnamed)`. A cl warning has no
`-W` flag either, so it counts under its code, such as `C4244`; the compiler's codes are `C4xxx` and `C5xxx`. A
clang-tidy or analyzer finding names its check instead, so it does not count: a `[modernize-...]` tag, or
`/analyze`'s `C6xxx` and `C26xxx` codes. Notes and errors never count, not even cl's `error C4996` under `/sdl`. No
lane builds with cl yet, so its form is proven on a fixture log only.

The census file holds `<lane> | <flag> | <count>` rows, one lane per CI job that compiles. A flag above its row
fails the lane. So does a flag below its row until the row is lowered in the same commit, so a fixed warning
cannot make room for a new one. A log with no compile line fails too: an incremental build that compiled nothing
would read as zero. Suite `linux/scripts/tests/test-warning-census.sh`. On a BeschleunigerBallett GCC log it
counted 37 own warnings over six flags, where the log shows 203 warning lines.

### Six fleet workflow conventions (`workflow-lint`)

`linux/scripts/verify_workflow_conventions.py`, run by `lint-workflows.sh` on the
same terms as `verify_ci_image_refs.py` — this checkout's copy, the root it was
handed, its status folded into the one `WORKFLOW LINT` verdict. Baseline
`linux/scripts/workflow-conventions.allow`, suite
`linux/scripts/tests/test-workflow-lint.sh`.

**Why it exists.** Six rules the fleet agreed on and wrote down, each enforced by
nobody:

| convention | how it was transmitted | why the backlog is what it is |
| --- | --- | --- |
| no `*-latest` runner label | restated in **seven** workflow headers | the one already clean fleet-wide, which is why it is enforced from day one with no knob |
| job-level `timeout-minutes` | nowhere but the jobs that happen to have one | worst in `BeschleunigerBallett/.github/workflows/reusable-linux.yml` (then `Linux.yml`), whose own comments price two lanes at ~25 minutes each and the whole run at 2h13m, then warn about "the 6-hour job cap" every one of its jobs is left sitting under |
| a `permissions:` block | nowhere | included `jotrockenmitlocken`'s `web.yml` (then `dart.yml`), which consumes 14 distinct secrets and ran four FTP deploys on the repository default token until it declared `permissions: contents: read` on 2026-09-14 |
| `if-no-files-found: error` | nowhere | includes the release-package uploads — the artifacts a tag actually ships, which is where an empty upload is worst |
| `sha-pin`: every third-party `uses:` at a 40-hex commit SHA | the `# vX.Y.Z` comments beside the pins | a tag can be moved to code nobody reviewed; local `./` actions and `Kataglyphis/ANTfrastructure/...@develop` are exempt, and a `docker://` image needs an `@sha256:` digest |
| `run-filter`: each `workflow_run.workflows` entry, read as GitHub's filter pattern, matches a workflow name in the tree | nowhere; the names were copied as plain text | every consumer's `retry-disk-refusal.yml` wrote `build + test`, where `+` repeats the space, so the retry never ran; armed from the start like the runner ban (2026-11-23) |

The counts are deliberately not written here. They live once, as the CENSUS rows
of `linux/scripts/workflow-conventions.allow`, where they are the gate's own
output and a gate grades them; a number restated in prose is a number that
drifts, and this pair had already drifted once.

The hub reusable Python CI uploads now require a nonempty combined path set
and keep `always()` so failed tests can publish logs. On Windows, logs can make
the upload nonempty without `dist/`; the build verdict separately requires the
distribution artifacts. The resolved hub census entry was removed.

A copied comment is not a convention: it is as strong as the last person who read
one, and it says nothing at all about the file it was never copied into.

**The ramp.** `shellcheck-warnings` can freeze its individual offenders because
they live in THIS repo. These do not: the corpus is other repositories'
workflows, and a hub-side freeze of named jobs would turn every consumer red the
moment it edited one, then demand a submodule bump to record the fix. So this
follows `lint-env-knobs.sh`'s ramp — the three checks with a backlog **report and
pass** until `WORKFLOW_CONVENTIONS_GATE` arms them (`1`, `all`, or a
comma-separated list, so a repository can clear one convention at a time;
`0`/`off`/`no`/`none`/`false`/empty disarms them again), while `runner-ban` is
armed always. `preflight.sh` runs the gate with `permissions` and `job-timeout`
armed, the way it runs `lint-env-knobs.sh` with `KNOB_GATE=1`: this repo is
measured clean of both (`job-timeout` since 2026-10-14), so a workflow added here
without a `permissions:` block or a job without `timeout-minutes` is red the day
it lands.

**The ratchet, which is what makes "advisory" safe.** A report-and-pass check can
grow for ever with nothing turning red, so each repository's count per RAMPING
check is frozen in a `CENSUS | <repo> | <check> | <count> | <reason>` row and may
only go down. Above it the gate fails whatever the arming says; a check with
findings and **no** row fails too, so the ramp cannot be dodged by omission. An
armed check counts zero — its findings already failed on their own, one finding
never gets two verdicts, and arming a check therefore retires its row. Going down
is the point, so it is cheap: in ANTfrastructure, whose commit edits this file
beside the fix, an unrecorded shrink fails like every other allow file here; in a
consumer, which reads the table through the submodule and cannot edit it, the
shrink is printed with the number to write down and passes.

**Deviations are declared, not silent.** A row in `workflow-conventions.allow`
reads `<repo> | <path> | <check> | <detail> | <reason>` — the EXCUSED-with-reason
table `verify_ci_image_refs.py` carries as a dict, moved into a file because these
rows name other repositories' files. The gate resolves the tree it is linting from
its `origin` remote and grades only that repository's rows, since one table is
shared by every consumer through the submodule. That table ships **empty on
purpose**: not one finding is excused, because excusing a finding to make a lane
green is the opposite of the job.

**What a row is graded on.** A row that matches a live finding excuses it and
prints its reason, and lowers the census count above it, so the two tables have to
agree. A row for THIS repository that matches nothing is stale and fails. A row
naming a repository `.github/consumers.json` does not declare is a typo and fails
— otherwise a mis-spelled first column would grade nothing, for ever, and look
like an excuse that worked. So does a tree whose own `origin` names an undeclared
repository: no row could ever be keyed to it, and grading its files with the
excuse table and the ratchet both inert is the same silence. A duplicate row
fails: two reasons for one deviation means one of them is unread. A missing or
malformed `consumers.json` fails rather than returning an empty set, which used
to switch the typo check off without saying so.

**`sha-pin` has no census.** It reports and passes wherever it is not armed, with
no CENSUS row needed, so a consumer that never pinned its actions keeps its verdict.
The hub's preflight arms it, and the reusable `lint-gates.yml` arms it for a caller
that passes `workflow-conventions: sha-pin`; ANTfrastructure, AccelerANTgine,
OxidANT, OrchestrANT and OmniAccelerANT are measured clean and armed. It grades
step and job-level `uses:` in workflows and in `.github/actions/*/action.yml`. It
does not check what a pinned commit contains, nor actions or images a `run:` block
fetches. Suite: `linux/scripts/tests/test-workflow-sha-pin.sh`.

**What it cannot see, said plainly.** A row about repository A is neither used nor
stale while repository B is being linted, so a deviation that repository A deleted
is only reported the next time A's own lane runs — and the same is true of its
census row. `timeout-minutes` is not asked of a job that `uses:` a reusable
workflow, because GitHub rejects the key there and the only "fix" would be an
invalid workflow.

**The parser, and what it refuses.** The YAML is read by a hand-written subset
parser, for `verify_ci_image_refs.py`'s reason: the gate runs on the stdlib alone.
The subset is block mappings, block sequences — indented **or at the same column
as their key**, which is ordinary Actions YAML and was silently dropped until
2026-09-09 — flow sequences and flow mappings, plain and quoted scalars, and block
scalars kept as one opaque string. Everything else RAISES, and a file that raises
is reported under a `parse` pseudo-check that never ramps and cannot be excused:
anchors, aliases, merge keys, multi-document files, a flow collection that spans
lines or holds a collection as a key, a top level that is not a mapping, a file
that is empty or all comments, and any line the walk did not consume. That last
one is the truncation guard: whatever is left over was graded by nothing. The
parser was validated against PyYAML over all **49** workflow and composite-action
files of the declared fleet (37 workflows, 12 actions) on 2026-09-09 — same
findings, file for file, no file unreadable.

### Secret scan (`secret-scan`)

`lint-secrets.sh` over the working tree with the pinned `gitleaks`. The suite
plants a synthetic credential — assembled at run time, since this repo scans
itself — and requires four things: the gate FAILS, the finding names the file and
line (it once failed on main saying "leaks found: 2" and naming neither, which is
what `--verbose` is for), the value is REDACTED so the CI log does not become the
leak, and the scan is scoped to the path it was handed. No case scans the whole
repo: that run is the preflight slug's own job and would cost this suite minutes.

`run-lint-gates.sh` first copies the files a commit could take to a temporary tree: tracked, or
untracked and not ignored. It never reads an ignored file, so the `out/`, `logs/` and
`quality/.venv/` entries of `.gitleaks.toml` serve the preflight slug alone.
It scans the copy's top-level entries side by side (`LINT_GATES_SECRET_JOBS`,
default one per CPU; `1` is in turn), reports them whole in scope order, and fails an entry that
wrote no status. `tests/test-lint-gates-secret-jobs.sh` holds that with a stub scanner, and
`tests/test-lint-gates.sh` holds the file set.

### Curated SBOM (`sbom`)

`generate_sbom.py --check`. The curated half of the inventory is the published
corresponding-source record for the copyleft components an image scanner cannot
see, so a document that drifts from `versions.env` is worse than none.

The gate is only possible because the document is byte-REPRODUCIBLE — hence the
frozen `1970-01-01T00:00:00Z` creation stamp, which the suite asserts directly: a
wall-clock stamp would make `--check` red on every run, and a gate that is always
red gets switched off. The other cases are the ways `--check` could be hollow: a
missing file is not an up-to-date file, comparison is byte equality rather than
existence, `--stdout` writes nothing, and a `versions.env` bump really does move
the document.

### The repo's own cmake-format gate (`cmake-format`)

An inline preflight function that drives `lib/code-quality.sh` end to end:
`code_quality_ensure_cmake_format` provisions the tool through uv into
`logs/tools/cmake-format-linux` when it is not on `PATH` (pins in
`quality/cmake-format/uv.lock` — `pyyaml` is included because
`cmake-format==0.6.13` does not depend on it and dies with
`ModuleNotFoundError` the moment it reads a YAML config; after the install
`lib/cmakelang-py315.py` gives its lexer 3.14's `re.Scanner`, which Python 3.15
refuses for capturing groups, as `Install-UvRequirements` does on Windows),
`code_quality_find_cmake_files` walks the tree, and
`code_quality_run_cmake_format --check` is the verdict. In scope is every
repo-owned `CMakeLists.txt`/`*.cmake`; excluded are `third_party/`,
`external/`, venvs, `out/` — and `windows/scripts/patches/`, whose shim bytes
are Windows layer-cache keys a reformat would invalidate. A walk that returns
zero files is a refusal, not a green: an exclude glob that eats the corpus
must not pass vacuously.

`--check` is newline-strict, and with `line_ending: unix` that is the right
strictness for this tree: `*.cmake` is `-text` with LF in the index, so the
ten `cmake/` files that carried CRLF working trees were autocrlf leftovers
from before the 2026-08-14 attributes rules, and normalising them left
`git diff` EMPTY. Re-CRLFing them instead would have kept the gate
permanently red.

### The two that stay frozen, with better reasons

Both of them took their route out on 2026-09-05, and `gate-proofs.allow`'s bare-slug
namespace is empty for the first time: **34 slugs, 34 proven, 0 frozen** (36 of 36
once `shared-config` and `cmake-format` arrived proven on 2026-09-06, and every
slug added since arrived proven — `verify_gate_registry.py` prints the live
count). The
heading keeps its name because several files point at this anchor, and because the
two stories are the reason the freeze list was worth keeping honest rather than
deleting.

**`critical-fixes` took the recommended route: the split.** It was two scripts in
one trench coat — half greps over the repo tree, half probes of
`/opt/python-cross`, `/opt/litert` and friends that exist only inside a built
image. Proving the tree half alone would have credited the slug for a suite that
never touches the checks whose findings gate a rebuild, so the script was cut in
two instead: `verify-critical-fixes.sh` keeps fix5–fix10 (fix11, the ONNX Runtime
single-source denylist, joined on 2026-09-23) and stays the slug,
`06-packaging/smoke-critical-fixes.sh` takes fix1–fix4 and is run against a
shipped image by hand. `test-critical-fixes.sh` then proves BOTH halves — the
host gate in a fixture tree, the image probes under `CF_SMOKE_ROOT`.

The cache launcher guard checks shared-utility loading and delegation, then executes
extracted selector/setup functions with disposable launcher paths and stubbed cache
operations. It verifies executable precedence, the sccache fallback and caller
launcher preservation; it does not start or prove a real cache daemon.

The split was decided by MEASURING first, not by reasoning about testability, and
the measurement is why it is right. Run in the shipped images for the first time,
the four moved probes reported four failures and **all four were the probe being
stale**, while the host half's verdict lost exactly two assertions — fix4's
amd64-cc-on-an-amd64-host tautology. A frozen slug had been carrying checks that
could not have gone green in the one place they were meant to run. The numbers,
and the real 707-header defect a corrected fix2 then found on all three shipped
arches, are in
[`cross-build-verification.md`](cross-build-verification.md#the-in-image-half-of-critical-fixes).
**The generalisable part: before writing the suite a frozen slug is asking for,
run the gate where it is supposed to run.** Two of these probes had never
executed anywhere, and no suite written against them would have said so.

**`version-snapshot` got the one-fixture-per-sub-check suite its reason demanded.**
`sync_versions.py --check` is a fan-out: `result |=` over nine sub-checks plus a
subprocess into `generate-website-licenses.py`, whose targets span `README.md`
markers, the deps table, doc literals, Dockerfile ARG defaults,
`windows/scripts/**/Build-*FromSource.ps1` and — the eighth, added 2026-09-09 — a
CONSUMER repository's own `pyproject.toml` / `.pre-commit-config.yaml`. Because
the verdict is an OR, a suite that reddens ONE sub-check would un-freeze the slug
while seven stayed unproven — the hollow-proof shape this list exists to prevent.
`test-version-snapshot.sh` reddens each one independently, plus the
subprocess — the sixth only since its KNOWN GAP (below) was closed on 2026-09-17.

### Consumer pins and uv exclusions

The consumer pin gate parses `pyproject.toml` as TOML and inspects its string values. The
`tool.uv.exclude-dependencies` list names packages that uv must not install, so it is not a
dependency declaration and its contents are not pin candidates. A same-named real dependency
or override is still checked; malformed TOML fails the gate. `test-consumer-pins-toml.sh`
and `test-version-snapshot.sh` cover exclusions, actual pins and parser failure.

**uv's own floor** is read by key, not as a string value: `[tool.uv] required-version` must be a lower bound,
`>=X.Y.Z`, at or below `UV_VERSION` (CON249). An exact pin fails, as a newer image uv would refuse the
project; a floor above the pin fails, as the image's uv refuses it today.

**The eighth arrived unproven, and that is exactly the shape described above.**
It shipped with nine mutations in the registry and none of them touching
`check_consumer_pins`, no fixture, and a registry row still reading
`test+mutation` — a slug crediting a suite for a sub-check it had never
executed. Worse, the check itself could not run: its only caller was the hub's
own `preflight.sh`, which runs in a standalone clone where no consumer root can
be named, so it printed `NOT CHECKED` and exited 0 on every run in the fleet.
Both halves are closed together, because either alone is still hollow — the
check now runs as `run-lint-gates.sh`'s `consumer pins` gate in a CONSUMER's
lane (that aggregator takes the consumer root as a mandatory argument, which is
the thing the hub lane does not have), and the suite's 8/8 cases now drive it
(a drifted pin fails through the same `result |=`, two declarations in one file
are refused, an empty `--consumer-pins` run is refused) — but until 2026-09-29 no
mutation targeted `check_consumer_pins`, so the slug was credited on its nine older ids. **The generalisable part:
"a check exists" and "a check runs" are different claims, and a registry can
only see the first one.**

**The fixture is a SYMLINK FARM, and that is what made the wave affordable.**
`collect_versions()` — which `render_snapshot()` calls, so every `--check` run
depends on it — hard-reads five fixed files (`linux/webserver/Dockerfile` and four
under `windows/`) and raises an uncaught `FileNotFoundError` on a missing one,
plus it `KeyError`s on any of six `versions.env` keys. A hand-built minimal tree
therefore cannot reach a verdict at all, and a full copy is 8 GB. So the fixture
mirrors the repo as symlinks one directory at a time, materialising only the file
under test as a real copy. `sync_versions.py` itself must always be a real copy:
it derives `REPO_ROOT` from `Path(__file__).resolve()`, and `resolve()` would
follow a symlink straight back to the real tree. The eighth sub-check's code moved
out to [`docs/scripts/consumer_pins.py`](scripts/consumer_pins.py) on 2026-09-10 —
it is the one target whose subject is a file this repo does not own, so it is
detection-only under a different contract from the seven it shared a file with.
That module takes the hub root as a PARAMETER instead of deriving one, and the
farm is precisely why: it is NOT materialised as a real copy, so a
`Path(__file__).resolve()` there would follow the symlink back to the real tree
and grade a different root than the `sync_versions.py` that called it. The suite's own first case is the
green baseline printing all eight verdict lines — without it none of the reds
would mean anything — and its last case proves the perturbations are DISJOINT,
which under an OR is the difference between proving a sub-check and hiding one.
The eighth sub-check is the one the farm cannot supply a subject for: its
subject is a different repository, so the suite writes a two-file consumer of
its own (a matching one that rides along in every case, and perturbed copies for
the reds) rather than reading a sibling checkout that a CI runner does not have.

**Since 2026-11-14 it also holds Flet** (BACKLOG CON103): Flet's Python SDK and its client speak
one release's protocol, so `FLET_VERSION` in `tool-pins.env` (no early image stage reads it) is the
pin for OrchestrANT's `"flet[desktop]==…"` and `"flet-web==…"` and its viewer job's
`--with "flet==…"` in `benchmarks.yml`. `default.json` groups flet, flet-web and flet-desktop into one
Renovate PR. Recipe `version-snapshot.consumer-pins-flet-extras` proves the extras form is read.

**Since 2026-09-29 the eighth also holds torch, torchvision and
onnxruntime-genai.** The image build force-installs `PYTORCH_VERSION` and
`TORCHVISION_VERSION` over the app lock (`enforce_torch_version_pins` in
`assemble-torch-app.sh`). So a consumer pinning an older torch ran one torch on a
dev box and another in the image, and nothing went red: OrchestrANT sat on 2.13.0
against the hub's 2.14.0 when the rows landed. Each package has two rows, the
PEP 621 `"<name>==<version>"` pins and the riscv64 `pytorch.git@v<tag>` /
`vision.git@v<tag>` source pins. `onnxruntime-genai-cuda` is graded as
`onnxruntime-genai`; the deliberately unpinned `-directml` is not a mention. These
keys carry the GitHub tag (`v2.14.0`), so `_bare()` drops a leading `v` before
comparing. Two mutations prove the rows bite: `consumer-pins-tag-prefix` (every
correct consumer reads as drifted) and `consumer-pins-torch-row` (the torch row
skips silently). The consumer's `lint-gates.yml` checks the hub out at `develop`,
not at the consumer's gitlink, so a lagging consumer goes red on its next push
once a new row is on `develop`.

**Writing that suite found a sub-check that had never checked anything.**
`script_default_target_files()` globbed `windows/scripts/build-*-from-source.ps1`
while the ten scripts live one directory deeper, in `windows/scripts/build/`, so
the glob returned an EMPTY list and `check_script_defaults` printed
`Windows build-script -DefaultValue pins match versions.env.` having scanned zero
files. The suite pinned the emptiness as a KNOWN GAP until 2026-09-17, when the
glob was fixed to `windows/scripts/**/Build-*FromSource.ps1`; the case now
perturbs `Build-TvmFromSource.ps1` and proves the sub-check reddens, and the
TVM_COMMIT→TVM_REF exception (the same one-entry map the PinParity suite
documents, #134) keeps the tag fallback from being rewritten to the commit hash.
The ten scripts are gate subjects for the first time; the only drift they carried
was that TVM default, which the exception resolves.

**A hollow mention nearly happened while writing this.** `test-arg-consistency.sh`
asserted on the gate's own fix hint, which spells `sync_versions.py` — and the
registry credits a suite that MENTIONS a gate's script. `version-snapshot` flipped
to `proven` on a suite that asserts nothing about it. The assertion now stops
short of the basename, with a comment saying why.
