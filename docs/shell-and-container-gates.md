<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Shell and container gates

Part of [Code quality tooling](code-quality-tooling.md). The sections below moved here from that page unchanged; its headings stay behind as pointers, so existing links keep working.

## Dockerfile lint: hadolint rule selection (`dockerfile-lint`)

Windows Dockerfiles are PowerShell (`# escape=`` + SHELL ["pwsh",...]), but
hadolint's embedded shellcheck still parses RUN bodies as sh wherever it
cannot see the inherited SHELL. That happens, for example, in stages whose base
is an ARG image (`FROM ${MEDIA_CORE_FFMPEG_IMAGE} AS ...`), where the SHELL set
back in `common` is invisible to a static linter. PowerShell that happens to
parse as sh slips through. PowerShell that does not (`...; & 'C:\x.ps1'` in
`windows/Dockerfile.media-builder`) raises a shellcheck PARSE error. That error
has error severity, so it fails the gate on a pure false positive.

Suppress the "shellcheck could not parse this at all" family, and only for
windows/*: those diagnostics can never be true for a PowerShell RUN. The Linux
Dockerfiles keep the full rule set — a real sh parse error there must still
fail. Style/semantic shellcheck rules stay on everywhere.

The list is the whole parse-error family on purpose, not the codes observed so
far. The first version of this fix listed only the ones that had actually
fired (SC1070 on Dockerfile.media-builder). The very next Windows Dockerfile
added to the repo tripped SC1088 instead and broke main again. Which parse
error PowerShell happens to provoke is arbitrary — enumerating them one
outage at a time is not a policy.

### ENV instruction ordering (`dockerfile-lint`)

A `${VAR}` inside an `ENV` instruction expands to the value `VAR` held *before*
that instruction. A key set two lines up in the same `ENV` therefore expands
**empty**, and nothing says so. BuildKit emits no warning, and hadolint has no rule
for it. The `UndefinedVar` frontend check only runs in the advisory
`docker buildx build --check` pass, which is skipped on every nerdctl-only host.

Two Dockerfiles shipped that way. Both were found by reading the ENV of
an image already on the host:

| file | written | what the image actually got |
| --- | --- | --- |
| `Dockerfile.android` | `PATH="${ANDROID_HOME}/cmdline-tools/latest/bin:…:${ANDROID_NDK_HOME}:${PATH}"` | `PATH=/cmdline-tools/latest/bin:/platform-tools:/build-tools/36.0.0::…` — three entries that name no directory, and an empty one, which POSIX reads as the working directory |
| `Dockerfile.nvidia` | `PATH="${CUDA_HOME}/bin:${PATH}"`, `LD_LIBRARY_PATH="${CUDA_HOME}/lib64:…"` | a bare `/bin` fronting `PATH` and `/lib64` fronting `LD_LIBRARY_PATH`, instead of the CUDA ones |

`verify_dockerfile_env_order.py` runs as pass 0 of `lint-dockerfiles.sh` — no
download, so like pass 0b below it cannot be skipped. It reports a value that
reads a key assigned **earlier in the same instruction**. Two references are
deliberately not findings, because both resolve correctly:

* a key reading **itself** (`PATH="/opt/bin:${PATH}"`) — that is the
  inherit-and-extend idiom, and the inherited value is exactly what it wants;
* a name that is also an `ARG` **in the same stage** — the reference resolves
  from the ARG, which is why `GCC_PREFIX=/opt/gcc-${GCC_VERSION}` beside
  `ENV GCC_VERSION=${GCC_VERSION}` is correct. ARG scope resets at every `FROM`,
  and so does the excuse.

The fix is always the same: split the `ENV` in two. The second instruction sees
the first one's keys.

Proof: `tests/test-dockerfile-env-order.sh` and eight
`dockerfile-lint.env-order-*` mutations, including one that deletes the call
from `lint-dockerfiles.sh` — a gate nothing invokes is the `copy-media-payloads.sh`
defect again.

### No build-host setting in an ENV (`dockerfile-lint`)

Pass 0b, `verify_image_env.py`, is the same script whose `--env-file` mode
grades a built wrapper. What it refuses and why:
[`build-cache-tiers.md` § The shipped image carries no build-host setting](build-cache-tiers.md#the-shipped-image-carries-no-build-host-setting).
It parses Windows Dockerfiles by their own `# escape=` backtick, which the ENV-order
pass above does not. Proof: `tests/test-image-env.sh`, eleven `dockerfile-lint.image-env-*`
mutations over the script and its call, and six `image-env.*` ones: four over the
manifest's image-env gate in `build-runtime-manifest.sh` and two over real Windows
Dockerfiles.

### Step labels (`dockerfile-lint`)

Pass 0c, `verify_dockerfile_step_labels.py`, over the hub's `linux/Dockerfile.*`
only; a consumer's Dockerfiles are not graded. `nerdctl history` shows a RUN as
`RUN |12 A=… B=…`, its ARG list, so a 5 GB Android layer once read as an ORT build.
Every RUN therefore carries its own `LABEL kataglyphis.step=<name>` before it:

* the name is lowercase kebab-case and unique in its Dockerfile;
* only instructions that make no layer (`ARG`, `ENV`, `SHELL`, `USER`, another
  `LABEL`) may sit between the label and its RUN. A `COPY`, `ADD`, `WORKDIR` or
  `FROM` there would take the name instead, so the gate refuses it;
* a heredoc's body is not read as instructions.

A label is image metadata: BuildKit keys neither the RUN nor a child's `FROM`
on it, so adding or renaming one recompiles nothing. The history then shows
`LABEL kataglyphis.step=<name>` as the empty entry right above its RUN, and
`layer-audit.py` prints that name as each layer's `step=` (from the manifest's
config blob, or `--config`). A RUN that leaves no layer spends its label; a
layer without one keeps the start of its `created_by`.

What it does not cover: the Windows Dockerfiles, and whether a name describes
its RUN. Proof: `tests/test-dockerfile-step-labels.sh`, `tests/test-layer-audit.sh`,
five `dockerfile-lint.step-labels-*` mutations.

## Consumer lanes (`consumer-lanes`)

Every family repository calls the hub's quality lanes its tree needs; the lint gate cannot tell a
repository with no lane from one whose lane passed. `linux/scripts/verify_consumer_lanes.py --root DIR`
grades the tracked tree (`third_party/` left out) against this table:

| Lane | Required when |
| --- | --- |
| `lint-gates` | always |
| `submodule-pins` | `.gitmodules` is tracked |
| `code-quality-report` | always |
| `security-audit` | a lockfile `security-audit.sh` scans is tracked: its `LOCKFILE_NAMES`, today `uv.lock`, `Cargo.lock`, `pubspec.lock` and `package-lock.json`, at any depth |
| `python-static` | a `*.py` is tracked |
| `powershell-quality` | a `*.ps1` or `*.psm1` is tracked |
| `mutation-gates` | a `*mutations*.json` is tracked; in the hub, outside `docs/scripts/` and `linux/scripts/tests/`, whose lists the `mutations` slug runs |

A lane is called when a tracked `.github/workflows/*.yml` has an enabled job (no `if: false`) with
`uses: Kataglyphis/ANTfrastructure/.github/workflows/<lane>.yml@<ref>`, and that workflow runs on
both `push` and `pull_request`. A workflow called through `uses: ./.github/workflows/<file>` runs on
its callers' events too, at any depth. Every caller in the family, BeschleunigerBallett's
`mutation-gates.yml` and `security-audit.yml` included, runs on both; `workflow_dispatch` and
`schedule` may come on top. A lane called only by hand or only on push fails, named with the events
it has. A workflow the stdlib YAML subset cannot read fails when its text calls a lane.

In the hub, a lane is called when its own workflow file runs on push and pull request, or a push and
pull-request workflow calls it as `./.github/workflows/<lane>.yml`.

`<root>/consumer-lanes.allow` exempts a lane: one `<lane> | <reason>` a line, `#` starts a comment
line. It is two-way. A row fails when a workflow calls its lane on push and pull request now, or when
the tree does not require its lane. It also fails when it has no reason, when it names no lane, or
when it repeats.
Without the file the gate is on: unlike `readme-badges`, the point is no gap in any repository. The
hub's file names what runs instead of four lanes (preflight slugs, the Windows lane's PowerShell lint).

A missing lane prints the caller workflow to add. The workflow is shaped like BeschleunigerBallett's.
It runs on `push` and `pull_request` for `main` and `develop`, and on `workflow_dispatch`, and it sets
`contents: read`. It has one job per lane and one `mutation-gates` job per manifest. Its `lint-path` is
set to the folder that holds the PowerShell, and `hub-checkout: true` is set when `.gitmodules` has no
`third_party/ANTfrastructure`.

Where it runs: in every consumer through `run-lint-gates.sh`, after README badges, and here as a
preflight slug.

Not covered: branch and path filters on the triggers, a lane's inputs (the ratchet arguments are
`verify_consumer_quality_wiring.py`'s), and whether the lane passes.

`tests/test-consumer-lanes.sh` drives fixture repos and a fixture hub; `-k <section>` picks one
group. The `consumer-lanes.*` mutations prove each condition, the printed caller, the trigger rule, local calls, the
allow file both ways, the hub mode and the `run-lint-gates.sh` wiring.

## Pattern limits (`pattern-limits`)

A `kind = "pattern"` row of `quality-report.toml` is counted and reported; with `max` it also
binds. `linux/scripts/verify_pattern_limits.py --root <repo>` fails when such a row matches more
often than its `max`, and prints every match as `file:line: text`. An AGENTS.md rule that is one
pattern ("no `std::cout` in `Src/`") holds by gate this way, not by habit.

```toml
[[metric]]
name = "direct_stdout_in_src"
kind = "pattern"
pattern = '\bstd::cout\b'
include = ["Src/*"]
max = 0
```

- **Where it runs.** In every consumer through `run-lint-gates.sh`, so `lint-gates.yml` and the
  pre-push template run it. A repo without `quality-report.toml`, or without a row that has `max`,
  prints one line and passes.
- **Malformed.** A `max` that is not a whole number of zero or more (`true`, `-1`, `"0"`), a broken
  regex or a malformed TOML fails the gate. It is never read as no limit.
- **Not covered.** A match in an untracked file, and `kind = "ruff"` rows: Ruff's own gate binds those.
- **A recipe: exception-free filesystem calls** (CON295). A C++ tree built without exceptions aborts in a
  throwing `std::filesystem` overload on any OS error other than not-found. A 300-byte path component
  gives ENAMETOOLONG even as root. The row catches the one-argument throwing overloads, the iterator
  declaration (`recursive_directory_iterator it(root)`) and a bare `current_path()`. `current_path(ec)`, the
  non-throwing getter, passes. A two-argument throwing call such as `copy(from, to)` is not caught.
  AccelerANTgine and BeschleunigerBallett bind their `Src/` with it, each with a planted-tree test
  and a recipe. BeschleunigerBallett's BuildIntegrity check for the same rule could not fire on
  `create_directories(` or `directory_iterator(`, as both names contain "ec":

  ```toml
  [[metric]]
  name = "throwing_filesystem_calls"
  kind = "pattern"
  unit = "lines"
  pattern = '(std::filesystem|\bfs)::((exists|absolute|canonical|weakly_canonical|proximate|relative|is_directory|is_regular_file|is_empty|is_symlink|create_directory|create_directories|file_size|hard_link_count|last_write_time|remove|remove_all|read_symlink|status|symlink_status|space|(recursive_)?directory_iterator(\s+\w+)?)\([^,()]*\)|(current_path|temp_directory_path)\(\s*\))'
  include = ["Src/*"]
  max = 0
  ```

`tests/test-lint-gates.sh` plants a match in a fixture tree; the `lint-gates.pattern-limits-*` mutations prove
the limit, the malformed `max`, and that `run-lint-gates.sh` registers the gate.

## Stdout-return gate (`stdout-returns`)

A shell function whose STDOUT *is* its return value cannot log on fd 1.
`logging.sh` routes `log()`/`info()` to fd 1 and `warn()`/`err()`/`die()` to fd 2.
So the moment someone adds a `log()` to such a function, every `x="$(f)"` caller
captures the log line together with the value. It shipped twice. The first was the
`compiler_cache_launcher()` leak, which configured GCC with an `[INFO]` line glued to
`sccache gcc`. The second was `normalize_llvm_cmake_dir()`, which logged into three call sites
that consumed its stdout as a path.

`verify_stdout_returns.py` pins the CLASS rather than either instance. It collects
every name used in a `$( … )` anywhere under `linux/scripts`. It then reports each
definition of one of those names that opens a line with `log` or `info` and does
not redirect it. Both halves are load-bearing and both are mutated: dropping the
consumed-set filter reports functions whose stdout nobody reads, and dropping the
`>&2` check reports the documented fix. The logger must OPEN the line — matching
mid-line would flag every message that merely mentions a log file.

**Proof.** `tests/test-stdout-returns.sh`, over
throwaway trees at the gate's own depth (it derives its root from `parents[2]`),
plus 6 mutations (`stdout-returns.*`), every one proven to bite. The fifth,
`root-argument-is-the-tree`, came with `--root`. This was the
first of the fourteen `gate-proofs.allow` slugs to be closed rather than
re-frozen. The shape generalised to the tree-consistency checkers listed above,
and they are all proven.

## Shellcheck warning ratchet (`shellcheck-warnings`)

`linux/scripts/verify_shellcheck_warnings.py`, preflight slug
`shellcheck-warnings`, baseline `linux/scripts/shellcheck-warnings.allow`, suite
`linux/scripts/tests/test-shellcheck-warnings.sh`.

`shellcheck -x -f json1 -S warning` analyzes exactly the file set
`lint-shell.sh --list-files` prints, counted per `(file, SCxxxx)` and checked
against the frozen rows with the shared four-way rule. Windows runs split that
set into commands below 24,000 characters and merge their JSON findings; `-x`
keeps sourced-file analysis enabled in every batch. After the row review below, the counts
stood at **319 files in scope, 174 warning-level findings in 72 files, 92 frozen rows**. Most of the
findings were SC2034 (84), SC2155 (19), SC2154 (16), SC2178 (12), SC2046 (11), SC1090 (9) and SC2163 (8).

**Every row carries a verdict.** The 95 rows the baseline
froze all read `not yet reviewed`. Each has now been read against the
finding in its file. The reason column says why the code is right, or names the
defect and why it is not being fixed without a build. Three rows were closed by
fixing the code instead. One was an unguarded `cd` before `exec` in `lib/app-runner.sh`,
and another was in `ctest_run_execute`. Both libraries set no `-e`, so a failed `cd` ran the
app or the suite in the caller's directory. `test-lib-modules.sh` now asserts that no
bare `cd` survives anywhere under `lib/`. The third was a dead `arch` local in
`lint-dockerfiles.sh`. Four families account for most of what remains, and none of
them is a defect. They are: `local -n` namerefs SC2178/SC2034 cannot see, associative-array
subscripts SC2154 misreads as variable references, `export "${__varname}"` indirect
exports SC2163 misreads, and variables a *sourced* consumer reads. Two verdicts are
worth reading before anyone "cleans up" the rest. `verify.sh`'s SC2155 is
load-bearing: `version_major` returns 1 on an empty version, so splitting the
declaration would turn a tolerated empty `GCC_WANTED` into a `set -e` abort. The SC2034 rows that
CL6 held open were dead code in build-closure files, kept
only because nothing static can prove a chain still runs. Four are **closed**: `stage-defs.sh` and
`python_uv.sh` lost their rows entirely,
`pre-setup.sh` and `gstreamer-env.sh` their SC2034 rows, and `build-runtime-manifest.sh`
re-baselined 3 → 2. Each deletion came with a suite that executes what
survives it, not with a grep. `package_archive.sh` stays at 4 by DECISION, not
by inertia. Nothing in this repo invokes it and no stage copies it, so its three
parsed-and-ignored flags are a CLI contract for callers outside this repo. One such caller
exists: OxidANT's Linux lane runs the hub path directly. No build can rule on those flags either.
The last frozen `SC2206` row, in `cross-env.sh`, is now closed. Its operator-provided CMake
policy value stays one argument, as proven by `test-cross-cmake-argv.sh` and a mutation that
restores the unsafe split. This does not exercise a cross compiler build.

**Why it exists.** `lint-shell.sh` gates at `-S error` and prints warnings as
advisory noise (only with `--warning`). Those 177 findings were watched by nothing: the 178th was
free, and a fix nobody recorded left no trace. That the advisory tier is not
harmless is already written into `lint-shell.sh` itself. SC2215 (a `\`
followed by a comment, so the command runs with no arguments) is warning-level.
It once dropped every flag from an android ONNX Runtime build, which cost four hours of chain time.
SC2215 got its own hard-fail arm there; this gate
is the general form.

**One owner per input.** The gate computes neither its scope nor its binary:

The default `lint-shell.sh` sweep includes `linux/ansible/` along with its existing roots.
Its `--list-files` mode and the error-level ShellCheck run use the same selection; the warning
ratchet reads that list. `test-lint-shell-scope.sh` checks every Ansible `.sh` in the tree against
the list, so dropping the directory makes the suite fail. This checks selection, not backup
behavior; the Ansible suites exercise that behavior. The newly selected files have no warning
findings at the pinned ShellCheck version, so the frozen baseline did not grow.

| input | owner | why |
| --- | --- | --- |
| the file set | `lint-shell.sh --list-files` | a ratchet over a scope of its own would drift away from the linter it ratchets. List mode prints repo-relative paths and nothing else — it now returns before the `no shell scripts to check` banner, which as stdout would have become a scope entry |
| the binary | `lint-shell.sh --print-bin` | different shellcheck versions count different warnings, and a frozen count is meaningless without a frozen tool |

`SHELLCHECK_BIN` still overrides everything (the suite uses it to inject stubs);
the gate's own `shutil.which` lookup is gone.

**Version pinning, and why CI stopped installing shellcheck.**
`shellcheck_ensure` used to take any `shellcheck` on `PATH`. CI apt-installed
0.9.0 on noble while the baseline was frozen with the pin. The pin was then in `versions.env`,
and it now lives in `tool-pins.env`: `SHELLCHECK_VERSION=v0.11.0`. So CI would have gone red
on counts that are correct locally. It now accepts a `PATH` copy **only** when its reported version
equals the pin. Otherwise it falls through to the bootstrap it already had: the
pinned release, downloaded once into a version-keyed cache and SHA256-verified.
The `Install shellcheck` step in `.github/workflows/linux-x64.yml` is therefore
removed: the gate brings its own, verified.

**One rename.** shellcheck, gitleaks, hadolint and actionlint
install through `download_verified_install` (`01-core/downloads.sh`). It downloads,
verifies and unpacks in a stage beside the cache, then moves the binary into place
in one rename. Before that, each tool wrote straight into its version-keyed cache.
Parallel mutation jobs share that cache, so one job could run the binary another
was still writing, and a clean secret scan failed (hub CI run 37329252097).

**The commit hook is inside the scope.** `lint-shell.sh` admitted
extension-less shebang scripts for EXPLICITLY passed paths only. So
`git ls-files -z | xargs lint-shell.sh --list-files` answered 319 files, hook included, which is how
`crlf-guard` reached it. The argument-less default
sweep answered 312 `*.sh`, and this ratchet asked *that* one. The one file every
commit runs was therefore linted at `-S error` and watched at warning level by
nothing. The default `find` now takes `\( -name '*.sh' -o -path
'…/linux/host-config/git-hooks/*' \)`. The shebang test downstream still decides
what is a shell script, so a non-shell hook is not swept in. The hook carries
zero warning-level findings, so the baseline gained no rows — the hole was
coverage, not debt.

**The set-dependence bug this gate was born with.** Without `-x`, shellcheck
follows a `# shellcheck source=…` directive only when the sourced file is *also*
a command-line input. The 300-plus-file run therefore saw a variable consumed by
a sourced sibling as used. `--files linux/scripts/lib-orchestrator.sh` alone, however,
reported SC2034 for the same file: two verdicts, decided by who else was on
the command line. Worse, `--write-baseline --files` then wrote a row the next
whole-set run rejected as STALE. `-x` makes both modes see the same thing;
whole-set counts are unchanged by it (177 findings, the same 95 rows). A
consequence worth knowing: with `-x`, editing file B can move file A's count when
A sources B. That is the truth the whole-set run always reported, and the
recovery is `--write-baseline --files A`.

| flag | use |
| --- | --- |
| *(none)* | the whole scope against the whole baseline — preflight and CI, ~22 s |
| `--files f…` | only these files against only their own rows, ~0.2 s — the pre-commit hook's staged mode. Counts are filtered to the listed files, so a finding the tool attributes elsewhere is not a staged file's problem, and other files' rows are not read as STALE. A path outside the scope is skipped with a visible `note:`, never silently |
| `--write-baseline [--files f…]` | freeze the current counts. Existing reasons are kept verbatim; a new row gets `baseline <date>, not yet reviewed`. With `--files`, unchecked files' rows are left alone |

**Exit 2 is never a pass.** This gate can be unable to answer in three ways, and each one exits 2
with a message rather than zero findings.
`--list-files` fails (an empty scope would check nothing and pass), `--print-bin` cannot produce a
binary, or shellcheck emits something that is not json1. Each has a suite case
and a mutation.

**A reason may contain `|` and `#`.** `quality_allow.iter_rows` is the reader
every counted gate shares through `load_rows` and `load_counts`. It takes the number
of key columns from the caller. This gate passes 2, so the count is always the
third field. The rest of the line, `|` and inline `#` included, is the reason.
Only `keys=None` counts from the right. A row that fits neither shape stops the
gate with exit 2, naming the file, the line and the expected format.
`--write-baseline` reads the existing reasons through `load_rows`, the shared
`(count, reason)` reader, and writes them back verbatim.

**Coverage.** `tests/test-shellcheck-warnings.sh`, over throwaway trees whose subjects provoke SC2034,
SC2155 and a source-directive pair, plus stub binaries for the paths a real
shellcheck cannot produce. There are 22 mutations (`shellcheck-warnings.*`), and every one
is proven to bite. `tests/test-shellcheck-batching.sh` simulates Windows' process
limit and proves each input is checked once and every batch's findings are merged.
The suite's
last case runs the gate against the live tree. `SKIP_REAL_TREE=1` drops that case, which is what
every mutation `test` command sets. So no mutation can be recorded as biting because the tree
drifted rather than because the guarantee was removed.

**The rows are reviewed, not just frozen.** No row carries `not yet reviewed` any
more (see *Every row carries a verdict* above). SC2034 is still the largest
family, and it is where the real bugs are: a variable that is
genuinely unused is usually a typo'd reference somewhere else. Triage belongs in
`docs/refactoring-backlog.md`; what this gate guarantees is only that the number
matches reality, so a change lands in the diff with a reason next to it.

## Knob default order (`knob-order`)

`linux/scripts/verify_knob_order.py` fails on a bare read of a knob where its in-file
`${X:=...}` default has not run on every path. Under `set -u`, that read stops the stage. Two
GStreamer stops had this shape. One read was at top level before the function holding the default, and one
in a callback that ran before the sibling callback holding it.

The gate walks each `.sh` file under `linux/scripts`, `tests/` excluded, in execution order:
top level first, then each function nothing in the file names, then the rest. A name counts as
defined after an unconditional default or assignment, after a call whose every returning path
defines it, and after a compound whose every arm does. A default behind `&&` or `||`, in a loop, in
`$(...)`, in a pipeline or in an `if` without `else` does not hold after it. A function named as an
argument is walked where it is named. `return` with a nonzero status counts as an abort, like `exit`.

**The fix is to put the default at the top level, above the first reader.** There is no allow file.

Not covered: a read of a variable with no `:=` default in the same file. Also not covered are
definitions from a sourced
file, a Dockerfile `ENV` or a caller in another file, a same-line read ahead of the default, and heredoc
bodies. A read after a `-n`/`-z` test of `${X:-}` counts as handled for the rest of that function,
whichever way the test went. `tests/test-knob-order.sh` plants each shape and moves both GStreamer
defaults back in a copy of the real script.

## Trailing-conditional returns (`trailing-conditional`)

A shell function returns the status of its **last** command. So a function whose
last statement is `cond && action` returns 1 whenever `cond` is false. That is the
path where there was *nothing to do*. A caller under `set -e` dies there
with no message at all. Two silent build deaths in two days had exactly this
shape: `reconcile_local_wheels`, and the `logging.sh` ERR-trap case,
which is the same bug seen from the trap side.

shellcheck has no check for it. SC2015 is about `a && b || c` precedence and says
nothing about a function's exit status; `-S error`, which `lint-shell.sh` gates
at, would not fail on it even if it did. `linux/scripts/verify_trailing_conditional.py`
closes that hole over every `.sh` file under `linux/`.

### The rule

For each function the gate takes the **last statement** of the body and asks what
its status is. The statement is the last non-empty line of stripped code. It is joined
backwards over continuations (a line ending in `\`, `&&`, `||`, `|`, `(`,
`then`, `do` or `else` continues into the next). It is then cut at its last top-level
`;`. Stripping is `verify_code_size.code_lines`, the one tokenizer the size,
complexity and dead-function gates already share. Comments, quoted text and
heredoc bodies are therefore invisible, and a `&&` inside `"…"` or `$( … )` is not an
operator.

Given that statement, in this order:

| shape | verdict |
| --- | --- |
| a bare `done` / `fi` / `esac` / `}` | step INTO the block: judge its own last statement instead |
| a `{ …; }` group on one line | judge its LAST inner statement by these same rules |
| a top-level `\|\|` | judge the **last arm** by these same rules, and answer with that |
| a top-level `&&` | **finding** |
| first word is `[`, `[[`, `test` or `!` | **finding** |
| a bare call to a function this FILE defines that is itself a finding | **finding** |
| anything else | not a finding |

"Top level" means at paren depth 0 and outside `[[ … ]]`. So `[[ -n "${a}" \|\|
-n "${b}" ]]` is read as one test: its `||` is an operator of the test, not a
fallback arm. `x="$(a && b)"` returns the assignment, not the inner list.
`&&` and `||` bind looser than `|`, which is why the presence of `&&` is decided
before anything is said about pipelines.

The first and last rows are the sharpening (backlog GH3), and each has
a limit built in on purpose:

* **A closer is stepped through only when it is bare.** `done | sort -u` returns
  the pipeline, not the loop body. A closer carrying any top-level operator is
  judged as the ordinary statement it is. Inside the block, the last live line is
  taken as the block's last statement. For an `if`, that is the last branch. For a
  `case`, it is the last arm. A `;;`-only line is skipped rather than read as empty.
  The other branches are not examined: one hop, not a path enumeration.
* **The delegate hop stays inside one file.** A trailing bare call is credited to a
  definition in the SAME file, iterated to a fixed point. So `is_cross` and
  `cross_build_enabled` inherit `cross_build_is_active`'s verdict, which inherits
  `cross_target_is_foreign`'s. Reaching across files would resurrect the same-name
  masking GH6 describes: one `log()` anywhere would decide every `log()`.
* **A `||` is no longer blanket cover.** The old rule trusted any top-level `||`;
  the new one trusts only what the author put in the LAST arm. `a && b || true`
  still passes; `do_thing || [ -n "${x}" ]` and the SC2015 shape `a || b && c` do
  not. This found nothing in the tree — a rule that closes a hole rather than one
  that reports a defect.

The fix the gate asks for is to end on the action:

```sh
[ -x "${cxx}" ] || return 0
printf '%s' "${cxx}"
```

### The false-positive shape, and why there is an allow file

A trailing conditional is *idiomatic* wherever the function's status **is** the
answer: `cross_mode_requested`, `best_effort_mode`, `smoke_is_elf`,
`ancestry_run_ids_coherent` and sixteen more exist only to be read in a
condition. The gate cannot see call sites, so it cannot tell those from a defect
— and it does not try. The predicates that remain frozen, all in image closures
(`01-core/` and `03-media/`), sit in
`trailing-conditional.allow` under the two-way rule of
[the allowlist contract](gate-operations.md#the-allowlist-contract). A key that is not frozen is
NEW. A frozen function that stops ending on a conditional is STALE. The key is
`<file>\t<function>` — never a line number, which would re-flag every site
whenever something above it moved. Each group carries the reason it was kept.

Freezing one is a judgement, so make it out loud: **every** call site must read
the status as an answer. If any caller invokes it bare under `set -e`, it is a
defect, not a predicate.
The reusable Linux and Windows lane fixtures now use explicit `return 0` and
`return 1` branches for their upload-step predicates. Their callers still
assert the true and false verdicts, and the gate sees no new implicit trailing
conditional.

### Known limits

The four false negatives this section used to list — last-statement-only, the
block closer, the trusted `||`, and the one-line definition — were closed in one wave.
A one-line `f() { …; }` now presents the same body as a multi-line
one. The definition head comes off the first line and the closing brace off the
last. That trim is the only thing it is for, since a `}` on its own line is already
handled as a block closer. What remains:

* **One hop, one file.** The delegate rule does not follow a call into another
  file, and it does not follow a call made through a variable or `eval`.
* **A block written on ONE line is judged whole.** `if [ -n "${x}" ]; then
  do_thing; fi` on a single line is not stepped into: its first word is `if`, and
  an `if` with no matching branch returns 0. Only a bare closer on its own line
  opens the block.
* **A definition indented inside a block is not scanned at all.** `DEF` is
  column-anchored, and the size and dead-function gates share it. So the
  `cross_build_is_active` fallbacks defined inside `if ! command -v …` blocks in
  `01-core/common.sh` and `03-media/build/gstreamer/common/build-gstreamer-monorepo.sh`
  are invisible here.
  `tests/test-cross-fallback-parity.sh` is what watches those.
* **A `while true` loop never falls out of the loop**, so its body's trailing
  conditional is not what the function returns. `invoke_agent`
  (`lib/agentic-engines.sh`) is the one such FALSE POSITIVE in the tree today. It was
  normalised to an `if` rather than allow-listed, because a `break` added later
  would make it a real defect. The behavioural half of that one is honestly
  unproven: reverting it fails the gate, not a suite.

Every remaining limit but the last is a false NEGATIVE. The gate is deliberately
tuned that way: a noisy gate gets an allow row, and an allow row is cover.

### The four the first version found

All four were live, all four are fixed, and each has a mutation that restores the
old shape and a case that catches it:

* `derive_cxx_from_cc` (`01-core/compiler-resolution.sh`) ended on
  `[ -x "${cxx}" ] && printf …`, so a derived `c++` that is not executable
  returned 1 — against the function's own documented contract of "empty output".
  Its caller at `:131` assigns it inside a `||` list, where that status kills the
  script instead of returning the intended 1. Fixing it moved the refusal to
  `_cross_env_resolve_tools`, which now tests the value rather than the status.
* `_chain_on_exit` (`build-cross-chain.sh`) is the chain's **EXIT trap** and
  ended on `declare -F cross_cleanup_local_context_workdir … && …`. Whenever that
  helper is not defined the trap returns 1, and under `set -e` a chain that
  finished green exits 1.
* `patch_gstreamer_sources` (`03-media/…/patch-gstreamer-sources.sh`) ended on
  the last of its `[ -f … ] && bash apply_patch …` lines. Both call sites invoke
  it bare under `set -euo pipefail`, so a tree without `subprojects/gst-libav`
  would abort the GStreamer build. Only the last guarded apply (006) is converted
  to an `if`. The six `[ -f … ] && …` lines before it are not the function's
  status. The gate now guards the end of the list against another patch
  being appended.

### The five the sharpening found

Four are the same defect the gate was built for, one file deeper than the old
rule could see. Each is now an `if` whose false path returns 0, and each has a
case in part B that runs the function off-target under `set -e`.

* `csv_each` (`01-core/guard-helpers.sh`) looped `[ -n "${_item}" ] && "${_fn}"
  …`, so a CSV with a trailing comma (`a,b,`) made the loop's last iteration
  the empty one. The helper then returned 1, against its own documented contract
  that empty elements are *skipped*.
* `append_version_build_args` (`01-core/version-forwarding.sh`) did the same over
  the tracked-version list, and `append_common_build_args` ends on a call to it.
  So an empty value in the LAST versions.env key would have taken the
  orchestrator's build-arg assembly down with it. Latent today only because every
  tracked key currently has a value.
* `_dump_gst_build_logs` (`03-media/…/build-gstreamer-stage.sh`) is the GStreamer
  stage's ERR trap and ended on the last of four `[ -f … ] && echo && cat` lines.
  It is the same shape, seen from the trap side, as the `logging.sh` death.
* `wasm_opt_load_pin` (`lib/wasm-opt.sh`) returned 1 whenever the last
  `BINARYEN_*` key was already exported, which is its documented normal path
  ("unless they are already set").
* `invoke_agent` (`lib/agentic-engines.sh`) is the false positive described under
  Known limits.

The delegate hop and the one-line rule also made three predicates in
`01-core/cross-env.sh` visible for the first time.
They are `cross_build_is_active` and its two aliases, plus `is_amd64_arch` and one-line stub
predicates in suites.
A predicate outside the image closures now ends on explicit
`return 0` / `return 1` branches instead of a frozen row, so the gate tells intent
from a defect. The stubs and `build-cross-chain.sh`'s `stage_enabled` were rewritten
that way, and their rows were deleted. The rows left are in files an image build mounts,
where an edit re-keys the build.

### Proof

`linux/scripts/tests/test-trailing-conditional.sh` plants one
`subject.sh` per rule in a throwaway tree. The gate derives its root from its
own path. The test then lifts each of the fixed functions out of its file with `sed`
and runs it under `set -eu`. The reason is that none of those three files can be sourced
whole. The mutation entries neuter the `||` escape hatch, the `[[ … ]]` bracket
tracking, the `;` cut and the continuation join, plus one per fix.

The sharpening added a case per new shape (one-line body, each of the three
block closers plus the two shapes a closer must NOT open, the `||` last arm, the
delegate hop and its cross-file refusal). It added one part-B case per fix. It also
retired one assertion. `a || b \\` + `&& c` was the old proof that continuations
are joined. That shape is now a finding on its own, so the join is proven
instead by `out="$(a \\` + `&& b)"`. It is a bare `&&` list read alone, and an assignment
once joined.

`test-renovate-template-bootstrap.sh` also checks the copied bootstrap at a
consumer root. Its clean control must pass this gate, and a planted function
ending in a conditional test must fail. This covers templates that the hub's
own tracked-source scan does not grade as consumer files.

Cost: 0.49s over the whole tree, next to `dead-functions` at 0.50s and
`code-complexity` at 0.66s, both already in the hook's fast tier.
