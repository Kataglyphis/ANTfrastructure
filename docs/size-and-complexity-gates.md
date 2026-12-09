<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Size and complexity gates

Part of [Code quality tooling](code-quality-tooling.md). The sections below moved here from that page unchanged; its headings stay behind as pointers, so existing links keep working.

## Code size — functions and files (`code-size`)

`linux/scripts/verify_code_size.py`, preflight slug `code-size`. One contract over four
subjects: **shell functions** and **Python functions** over `FUNCTION_SIZE_LIMIT`
(default 80) against `function-size.allow`. **Shell, Python and Dockerfile files** are
checked over `FILE_SIZE_LIMIT` (default 800) against `file-size.allow`. The offenders
that exist today are frozen in those two files, which are the inventory. This page does
not keep a second count. When an oversized file shrinks, update its recorded line count.
A stale size freeze fails the gate.

Python functions are read with `ast`, not a regex. `end_lineno` is exact, nested `def`s
are qualified (`Class.method`), and a decorator or a multi-line signature cannot fool
it. Dockerfiles have no function structure, so they are size-checked as files only.
`Dockerfile.media` at 1248 lines is the largest **Dockerfile** in the tree, and until
this gate was added, it was invisible to every gate. Two files in the gate's scan set
are bigger: `smoke-runtime-image.sh` at 2612 and `build-app-wheelhouse.sh` at 1258.

One script rather than two: the four-way contract and the allow-file handling are
shared. A second copy would have tripped the duplication gate, correctly.

### What a shell function's extent is

`shell_functions` counts braces over `code_lines`, not over the raw file. Comment text,
quoted text and heredoc bodies are blanked first, with quote and `$( )` state carried
across lines. Earlier, it counted raw `{` and `}`, and three things followed. A `}` in a
comment or a string ended the function early. `generate_pkgconfig_file` measured **5**
lines instead of 37, truncated by the comment describing the very stray-brace bug it
fixes. `_gst_monorepo_tflite_flags` measured 32 instead of 51 for the same reason. An
unbalanced `{` in a comment or a quoted `case` pattern meant the count never returned to
zero. Such a function was therefore **invisible to every extent gate**.
`override_soundtouch_codeberg_checksum` (68 lines, cc 16) and `claude_stream_render` (38
lines) had never been measured by anything. A column-0 `name() {` inside a `cat <<'SH'`
fixture was read as a definition. That gave 29 names across 62 heredoc occurrences, four
of which had been frozen in `dead-functions.allow` as dead code that never existed.

The stripper is `strip_line` / `code_lines`. It lives **here** rather than in
`verify_code_complexity.py`, which is where it was first written. `code-size` owns
`scan`, `DEF_HEAD` and `shell_functions`, and `code-complexity`, `dead-functions`,
`trailing-conditional` and `gate-registry` all import from it. So the lexer sits at the
bottom of the import graph, and every gate that reads shell source shares one copy.
Importing upward from `code-size` into `code-complexity` would have been a cycle.

**Why it exists.** Before this gate existed, the repo had no length metric at all. The
F1 and F2 queues in `docs/refactoring-backlog.md` were counted by hand, which is why
their tables went stale between rounds. They had to be re-measured five times in a
single day. Two functions over the limit (`_shipped_truth_probe` at 121 lines,
`cmake_build_parse_args` at 116) had never appeared in them.

**The contract is four-way, and each direction matters:**

| condition | verdict |
| --- | --- |
| over the limit, not frozen | FAIL — split it, or freeze it with a reason |
| grew past its frozen number | FAIL — update the entry and say why |
| **shrank** below its frozen number | FAIL — update the entry |
| frozen but no longer over the limit | FAIL — stale, delete the line |

**Growth is allowed, but never silent.** An outright ban would block a needed addition
to an already-oversized file. It would push the addition into the wrong file instead.
The gate caught exactly that within an hour of existing, when ten `ADV` probes were
added to `smoke-runtime-image.sh` for WC. What the gate guarantees is that the number
always matches reality. So a size change lands in the diff next to a reason.

The last two rows are what stop the baseline becoming cover for the next offender. An
improvement has to be recorded, and a freeze cannot outlive its subject. Same shape as
`comment-size` and `masked-assignments`.

**Length is weak evidence on its own.** This gate does not argue that a long function is
wrong. It argues that the queue should stay honest without a human re-counting. The
judgement about whether to split lives in the backlog.

Covered by `linux/scripts/tests/test-code-size.sh`, over throwaway trees, each case
proven to go red by disabling the matching branch. One of them exists because a mutation
slipped through. Asserting on the FAIL message alone let a variant pass that printed the
failure and still exited 0. So the file half now asserts the exit code too.


## Comment size (`comment-size`)

The family rule is one line, only the why ([`AGENTS.md` § Comments](../AGENTS.md#comments-one-line-only-the-why)).
`verify_comment_size.py` fails on any NEW comment block over one line
(`COMMENT_SIZE_LIMIT`) in every tracked source file of the graded repo, `third_party/` excepted:

- **Languages.** `#` comments in shell, Python, PowerShell, YAML, TOML, CMake and
  Dockerfiles. `//` and `/* */` comments in the C family, Rust, Dart, JS/TS and the
  shader languages.
- **Data, not comments.** Heredoc bodies (a `<<` inside quotes opens none), PowerShell here-strings and
  Python strings, found with Python's tokenizer.
- **Exempt.** API docs (`///`, `//!`, `/** */`, docstrings and comment-based help are
  not `#` lines). Also exempt: licence headers, tool directives, generated files and
  vendored trees (`pkg/`, `cargokit/`, Flutter runners, `windows/upstream/`).

The blocks frozen in `comment-size.allow` are the exceptions: help text a script prints from its own
header. Shrinking one means deleting its line, and a stale entry fails too, so the list cannot rot.

Entries are keyed on **file + the block's first comment line**, not on a line number. A
block must not re-flag because something above it moved. One subtlety cost a debugging
round. The key is truncated to 60 characters and must then be `rstrip()`ed, because the
allowlist reader strips each line. A key ending in whitespace reported the same block as
NEW *and* STALE at once.

A companion gate for cache blast radius (a script COPY'd into a shared stage that only
leaf RUNs use) was prototyped and **dropped**. Shared 01-core helpers are legitimately
COPY'd into base stages for their descendants, so it produced false positives. A noisy
gate teaches people to ignore gates. The verify-media-artifacts case it was meant to
catch is recorded in `docs/refactoring-backlog-archive-2026-09-02.md` § F6 instead.

## Windows Pester coverage

Captured child diagnostic checks use `ConvertTo-TestDiagnosticText` from
`TestHarness.psm1` to remove ANSI escapes and wrapped continuation gutters.
Python CI transport and Torch refusal fixtures share it; raw exit status, the
expected reason and the no-download assertion remain independent. The ORT
census-path fixture clears both inherited twin-wheel overrides, with both
deliberately populated in its control. These tests prove fixture isolation,
not real GPU inference or a consumer environment.

The shared PE-icon fixture also links actual x64 and ARM64 executables and reads their
resources. Linux preflight and mutation runners call
`bash linux/scripts/ensure-pe-icon-test-tools.sh --install-missing` first. It reuses
existing LLVM/Clang, LLD, Ninja, Rust, Cargo, CMake, Python and PowerShell, and installs
missing Ubuntu packages only when asked. Missing PowerShell and failed installation
remain fatal. This fixture does not run Windows executables.

`pwsh -NoProfile -File windows/scripts/tests/Invoke-Tests.ps1` measures command coverage
for fifteen modules, each with a focused Pester suite:

| Module | Minimum command coverage |
|---|---:|
| `WindowsAppRunner.Common.psm1` | 85% |
| `WindowsBuildSweep.Common.psm1` | 90% |
| `WindowsAgenticLoop.Common.psm1` | 60% |
| `WindowsConfig.Common.psm1` | 90% |
| `WindowsOnnx.Common.psm1` | 100% |
| `WindowsRepoHygiene.Common.psm1` | 85% |
| `WindowsPerfBaseline.Common.psm1` | 90% |
| `WindowsClang.Common.psm1` | 80% |
| `WindowsMsix.Common.psm1` | 80% |
| `WindowsSlang.Common.psm1` | 65% |
| `WindowsWasmOpt.Common.psm1` | 80% |
| `WindowsWebDav.Common.psm1` | 90% |
| `WindowsMsix.Signing.psm1` | 80% |
| `WindowsContainerImage.Bootstrap.psm1` | 100% |
| `WindowsVulkanValidation.Common.psm1` | 80% |

The target-inventory test pins every suite/module pair and floor. Mutations prove that
removing the ONNX, wasm-opt, WebDAV, MSIX signing, container-image bootstrap or Vulkan
target, or lowering its floor, fails the test. The hub runner requires at least one
passing test per Pester file. The reusable `run-pester-suite` action requires at least
one pass across its selected path, which may be a file or a directory. Individual
skipped tests remain allowed alongside a pass. The runner rejects a missing, empty,
malformed or wrong-module Cobertura XML report. It also rejects zero measured files or
commands, inconsistent counts, a missing or duplicate target, or a score below its
floor. Parallel child suites pass their results to the parent, which writes the verdict
in its JSON summary. The XML reports and summary live under ignored
`logs/windows-tests/`. Windows x64 CI uploads them even when a suite fails. Coverage
counts show executed commands, not whether test assertions prove the intended behavior.
Failure-path tests plant missing, empty, duplicate and low reports, so a zero-work or
wrong-inventory run cannot pass.

## Windows PowerShell complexity

`pwsh -File windows/scripts/Invoke-CodeComplexity.ps1` parses tracked `.ps1` and `.psm1`
files under `windows/`, `shared/windows/` and `.github/actions/` with the PowerShell 7
AST. It excludes archived trees, reports each script, function and class method, and
fails on parse errors or an incomplete file scan. It counts decision paths, deepest
control-flow nesting and code-bearing function lines. The limits are 15, 5 and 80
respectively. There is no Windows exception list. `WindowsAst.Common.psm1` owns the
parse and token result shared with the structural test harness. The scanner owns file
selection and metric rules. The harness keeps its rooted-path and missing-file policies.

The default command prints a nonblocking report. Windows x64 CI runs the full
tracked-tree scan with `-Strict` after the PowerShell lint gate. It writes the JSON
report under ignored `logs/code-quality/complexity/`, and uploads it even when the gate
fails. Use `-Path <file-or-dir> -Strict` to include a new file before Git tracks it, and
save local JSON results in the Git-ignored `logs/code-quality/complexity/` folder:

```pwsh
New-Item -ItemType Directory -Force logs/code-quality/complexity | Out-Null
pwsh -File windows/scripts/Invoke-CodeComplexity.ps1 -Strict -JsonPath logs/code-quality/complexity/windows-full.json
```

The PowerShell gate is `pwsh -File windows/scripts/Invoke-Lint.ps1` + `pwsh -File
windows/scripts/tests/Invoke-Tests.ps1` (CI: `.github/workflows/windows-x64.yml`). The suite
guards classes of defect, not instances: when you fix a bug here, prefer a guard for its class.
`Invoke-CodeComplexity.ps1 -Strict` enforces the 15/5/80 cyclomatic, nesting and function-line
limits across every tracked Windows PowerShell file in hub CI. The reusable
`powershell-quality.yml` job reports the consumer's `lint-path` under `-Root` and gates it when
`strict: true` is set. Python Windows CI calls that same job through `complexity-strict`. Parse and
scan failures are fatal. Do not add exceptions or raise limits to silence findings.

`-JsonPath` remains optional for local runs. CI supplies it to the strict gate. For a
consumer checkout, pass `-Root <consumer-root> -Path <relative-file-or-dir>`. Relative
paths and JSON report names then use the consumer root. `-Root` requires `-Path`, and a
selected file outside the root fails. The optional `lint-powershell` job in
`python-ci-windows.yml` runs the scanner on the consumer's `lint-path` after
PSScriptAnalyzer. Set `complexity-strict: true` in a consumer's workflow to fail on
findings. Parse and scan failures are fatal even in report mode. The default stays
report-only while existing consumer code is brought under the same limits. The BuildKit
driver keeps stage solves, optional child arguments, preseed setup and teardown in
separate functions. Focused variant, media, solve-order and publish-gate fixtures check
those handoffs. The driver and LiteRT wheel builder validate the ty pin in focused
helpers. The wheel still fails before Bazel starts. Pester fixtures test the metric
counts, malformed input and strict failure. This scanner does not measure duplication,
runtime-generated code or call graphs. `verify_code_dupes.py --kind ps` separately
checks PowerShell duplication.

## Shell complexity (`code-complexity`)

The Renovate bootstrap is copied into consumers that run this gate over their own tracked shell
files. `test-renovate-template-bootstrap.sh` measures a copied fixture and plants an oversized
function to prove that the consumer limit rejects new decision paths there.

`linux/scripts/verify_code_complexity.py`, preflight slug `code-complexity`, ~0.4s over
the whole tree. Two numbers per function: **cyclomatic complexity** (`COMPLEXITY_LIMIT`,
default 15, in decision paths) and **nesting depth** (`NESTING_LIMIT`, default 5, block
levels below the function body). It scans the same set as `code-size` (`linux/scripts`,
`linux/host-config`, `docs/scripts`, `linux/llm-stack`). Its frozen exceptions sit in
`code-complexity.allow` under the four-way contract. The current gate reports zero
complexity or nesting offenders and no frozen exceptions. `linux/llm-stack` remains in
the scan.

**Why, next to `code-size`.** Length is the cheap proxy. A 60-line function with a
`case` inside a `while` inside two `if`s is the one that actually resists change. It
never shows up in a line-count queue. The two gates share `quality_allow.py` and
`verify_code_size.shell_functions`. So there is one scan set, one allow contract, and no
second copy of either.

### What counts as a path

Shell: `if`, `elif`, `while`, `until`, `for` **in command position**, plus the `&&` and
`||` operators anywhere in code, and one per `case` arm. An arm is the `)` closing a
pattern at the paren depth its `case` opened at. That is how it is told apart from the
`)` of a `$(...)`, including a `$(...)` inside an arm body.

Python paths come from an `ast` walk. `If`/`IfExp`/`For`/`While`/`With` count one each,
`Try` one per handler, and `match` one per case. A `BoolOp` counts `len(values) - 1`,
and a comprehension counts one per `if`. Nested `def`s are excluded from their parent
and measured on their own.

### What counts as nesting

Shell openers `if for while until select case {`, closers `fi done esac }`. The
function's own brace is subtracted, so a body statement is depth 0. Python blocks are
the branch nodes plus `try` and `match`. An `elif` is an `If` inside its parent's
`orelse`. It continues that parent's depth instead of adding a level, so a five-arm
`elif` chain reads as depth 1, not 5.

### What the shell counter cannot see

Before tokenizing, a body is reduced to code text by `verify_code_size.code_lines`. That
module owns the stripper; see `code-size`. Heredoc bodies are dropped in every spelling
(`<<WORD`, `<<'WORD'`, `<<"WORD"`, `<<-WORD`). `<<<` is a here-string and is *not* a
heredoc. Comments are dropped from `#` to end of line. `${#x}` and `$#` are not
comments. Quoted text is blanked, and quote state is carried **across lines**. So a
multi-line `awk '...'` program is one string. A `$( )` inside `"..."` re-enters code:
the `&&` in `"$(a && b)"` is a real path.

### Command position — the fix that moved the numbers

The first cut fed every bare word to the walker and matched reserved words by equality alone.
So `err Could not resolve TFLite host tools ... for cross wheel
build` scored a path for `for` *and* opened a block that never closed.
Exactly fifteen such hits lived in `build-litert.sh` and nowhere else in the tree. `_litert_wheel_cross_args` measured 24/4 where it is really 21/2, and `_litert_wheel_run` 6/4 where it is 4/2. Its nesting was inflated by two log lines.

A reserved word now counts only in **command position**. That is at a line start, or
after `;`, `;;`, `;&`, `;;&`, `&&`, `||`, `|` or `&`. Or it follows `(`, `$(`, `{`, or
the `)` that opens a `case` arm. It also counts after one of
`then else do elif if while until ! time` that was itself in command position. Out of
position the word is text. It has no path, no block, and no command position of its own
for the token after it. Newlines are tokens for exactly this reason. Without them a line
start is invisible, and a `done` ending one line decides whether the keyword starting
the next one counts.

Membership of that set is pinned element by element. Deleting just `|` from `CMD_OPS`
used to survive the entire suite. `cmd | while read -r x; do … done` then measured cc 1,
nesting 0. It survived because every case that exercised command position gave the
walker several other ways to re-enter it. There is now one case per member, each a
construct that only that member enables. They cover a pipe-fed `while`, an `&& if` and
an `|| if`, and a backgrounded `a & if`. They also cover the first word of a subshell,
of a `$( )` and of a `{ … }` group. `x=1; if …` covers the bare `;`, and a plain line
start covers the newline. For the three arm terminators `;; ;& ;;&`, the `esac` that
closes the arm is proven by a *second* `case`. Without the terminator, the second one
would be measured as nested inside the first.

### Three parser traps, closed in the same pass

- **`$(( a << b ))` read as a heredoc.** `<<` matched the heredoc pattern with
  terminator `b`. That terminator never appeared, and the rest of the function was
  swallowed. Complexity silently collapsed toward 1. Arithmetic now pushes its own frame
  (`$((` anywhere, `((` after a delimiter), and heredoc detection is off while one is
  open. The delimiter set `" \t;(|&"` is pinned one character per case. The cases are
  `if (( x << n ))`, a tab-indented `(( x = y << n ))`, `x=1;((y << n))`,
  `cat <(((x << n)))`, `true|((x << n))` and `sleep 1 &((x << n))`. Collapsing the whole
  set to `" "` used to survive the suite. The tab case alone now bites, and each of the
  six is a mutation of its own. A **line start** is the seventh delimiter, and it had no
  case of its own. A `((` in column 0 has nothing before it, so dropping the `i == 0`
  arm sent the guard reading the line's *last* character and turned the shift back into
  a heredoc.
- **The `}` of an unquoted `${x:-$(cmd)}`.** The `)` ends the substitution token and
  leaves a bare `}` that closed a block never opened. Nesting therefore read one level
  too shallow for the remainder of the function. A `}` is a block end only when preceded
  by a line start, whitespace or `;`, which is what bash requires of it anyway. The
  guard is deliberately one-sided. Gating `{` the same way cost a real level in
  `$({ objdump …; } | awk …)`. A bare `{` token that is *not* a group opener does not
  arise, because `${…}` tokenizes as one word. That delimiter set is its own
  four-character constant (`DELIM`: space, tab, newline, `;`), unrelated to `CMD_OPS`.
  Its `;`, the `{ : ;}` spelling, is the member a case can miss. Dropping it only shows
  up in what the *unclosed* group does to the nesting of everything after.
- **Escaped quotes.** `\"` inside `"..."` and a `\'` in code were handled but
  unasserted. Both have a case now. The first one had to be rewritten. With a single
  `||` inside the string, deleting the guard gained one path from inside the string and
  lost the `&&` on the line after, for the same total. The mutation survived. Two
  interior `||` make it bite.

### The allow file

`<path> | <function> | cc|nesting | <count> | <reason>`. The metric is part of the key.
A `cc` row therefore does not cover the same function's nesting, or vice versa. A row
whose third field is neither `cc` nor `nesting` used to be filtered out of both passes
and ignored, not even reported STALE. A row missing the metric column crashed the gate
with an `IndexError` before either summary line printed. The first now fails naming the
row. The second is a named shape error
(`code-complexity.allow:<line>: expected '<path> | <function> | cc|nesting | <count> | <reason>'`,
exit 2).

### Known limits, not fixed here

- **Function extents come from `verify_code_size.shell_functions`**. That walker counts braces over stripped code. The fix belongs there, and it landed there together with the stripper this gate used to own. A nested `name() { … }` is still swallowed by its parent, because `DEF` is anchored at column 0 by design. See [what a shell function's extent
  is](#what-a-shell-functions-extent-is).
- `(( … ))` is recognised only after a delimiter. `&&` / `||` *inside* arithmetic still
  count as paths. In bash they do short-circuit, so that is arguably right rather than a
  bug.
- An unterminated quote, or a heredoc whose terminator never appears, poisons the rest
  of that one function. This is a heuristic tokenizer, not bash's parser. Where it is
  wrong, the number is frozen with a reason and stays honest in both directions, which
  is the point of the contract.

### Tests

`linux/scripts/tests/test-code-complexity.sh`. Each case installs the gate with its
three imports (`verify_code_size.py`, `quality_allow.py`, `gate_scope.py`) into a
throwaway tree. It reads the number back **through the real CLI** with
`COMPLEXITY_LIMIT=0 NESTING_LIMIT=-1`, so nothing asserts on the parser's internals. Its
last case runs the gate on the real tree. That case is what caught the gate tripping its
own limit. `_code_char` reached cc 20 while gaining the arithmetic handling, and had to
be split into `_open_group` / `_close_group` / `_code_char`.

49 mutation entries (`code-complexity.*`) carry it. They cover the four contract
directions (in `quality_allow.py`) and the tokenizer guarantees. The tokenizer
guarantees are heredocs, here-strings, quotes, cross-line quote state, comments, case
arms, the Python walk, elif depth, the metric split and the surviving verdict. There is
also one entry for each fix above. That includes **both** directions of the
command-position rule, so that neither "every word is a keyword" nor "no word ever is"
can pass. Twenty of them delete a single element from `CMD_OPS`, a single character from
the arithmetic delimiter set (its line-start arm included), or the `;` from the `}`
delimiter set. So no member of any of the three can be dropped without a case going red.

## Dead shell functions (`dead-functions`)

`linux/scripts/verify_dead_functions.py`, preflight slug `dead-functions`. Every shell
function defined under `linux/scripts` or `linux/host-config` must be named at least
once somewhere in the scanned code. Definitions come from
`verify_code_size.shell_functions()`, the extent walker `code-size` uses too. The two
gates therefore cannot disagree about what a definition is. That includes the
`function name {` form and a one-liner on a file's last line, both of which an earlier
brace walker missed. It also **excludes** the column-0 definition heads inside heredoc
fixtures, which that same walker had counted as definitions. Every function it finds no
use for is frozen in `linux/scripts/dead-functions.allow`. The gate is what makes "all
of them" true. The run prints its own totals rather than this page re-typing them,
because the one count that WAS re-typed here went stale by 106 in a day. The whole pass
costs under a second, which is why it is in the pre-commit tier.

**What counts as a use.** The corpus is every text file under `linux/`, `.github/` and
`docs/scripts/`, plus the `Makefile`. A Dockerfile `RUN bash -c "… && fn"` is a use,
which is how stages call helpers. Before matching, each file has its comments *and its
definition heads* stripped. That way, neither a mention in a comment nor a second copy
of the same function keeps the first one alive. Matching is on word boundaries.
`used_fn_extra` is not a use of `used_fn`, but `run-used_fn` is.

**Shared bootstrap calls across repositories.** A consumer can carry an exact copy of
`shared/linux/templates/antfrastructure.sh` while another consumer calls one of that
template's functions. For a tracked `antfrastructure-sh` declaration in
`.antfrastructure-shared.manifest`, the foreign-root gate also reads the validated
`shared/config/image-consumers.json` acceptance plan. It counts only a `bash -lc`
command that sources the declared mirror path and then invokes one of its functions as a
shell command. An `echo`, a quoted name, a call before the source, an undeclared mirror,
and unrelated local dead functions still fail. The gate does not inspect the mirror's
byte equality. The separate `shared-config` gate checks that copy against the canonical
template in the same lint run. The plan's Flutter command is exercised by
`test-image-consumer-bootstrap.py`, and `test-dead-functions.sh` mutates the call and
declaration to prove the verdict.

**A definition's mentions of ITSELF are subtracted.** String literals are not stripped from the corpus. So `printf 'export_clang_gcc_toolchain_env: no
GCC toolchain at %s\n'`
inside that function's own body read as a call to it. Backlog CL3 was the live instance.
`self_mentions()` counts, per name, how many times its own definitions' bodies name it.
`mentions()` subtracts that, so a diagnostic that prints the function's name is not a caller, and neither is recursion. A call anywhere else still outvotes the discount.

Stripping string literals corpus-wide is the fix that looks obvious, and it is wrong.
Measured on this tree, it turns **nine live functions dead**. Among them are the
`trap 'on_err' ERR` / `trap '_chain_on_exit' EXIT` handlers, and helpers named only
inside a generated meson cross file. A name inside a string genuinely can be a call. A
name inside a string *in its own body* cannot be one from outside. The narrow rule is
the one that holds. It costs one extra walk of the shell scan set: 0.5s → 0.9s, still
the pre-commit tier.

**What is not corpus, and why:**

| excluded | reason |
| --- | --- |
| `*.md` | prose about code is not a caller |
| `*.patch`, `*.diff`, any `patches/` directory | quoted upstream source |
| `*.allow`, `docs/scripts/mutations.json` | a gate's own baseline *describes* code; counting an `.allow` row as a use would send every freeze STALE, and a mutation's `find`/`replace` text is the same argument |
| `linux/webserver/dist` | the built Flutter bundle — minified output can name anything. Gitignored since 2026-09-15, but the exclusion stays: the gate WALKS the tree, so a working copy that still has the directory would otherwise be graded |
| `.pytest_cache`, `.dart_tool`, `__pycache__`, `_build`, `.venv`, `node_modules`, `.git` | generated, not written by anyone |
| `windows/`, `shared/` | other lanes (see below) |

The `dist` exclusion is the exact path `linux/webserver/dist`, not any directory called
`dist`. So a future `linux/scripts/dist/` is not silently dropped. Two directories that
*look* generated are deliberately kept. `linux/scripts/03-media/build/` and
`.../onnxruntime/build/` are real source. `.pytest_cache` was in the corpus before it
was excluded. Pytest writes test node ids there, which is exactly the shape that names a
function nothing calls.

**The allow file is two-way**
([the allowlist contract](gate-operations.md#the-allowlist-contract)). A key not frozen
is NEW and fails. A frozen key that gains a caller, or whose function is deleted, is
STALE and also fails. One row is left: `command_not_found_handle`, which bash calls and
nothing else does.

Consumer API whose callers live outside this tree is not frozen. A contract suite names
it. `test-lib-*.sh`, `test-agentic-loop.sh`, `test-verify-parity-checks.sh` (the
`"check_${check_name}"` dispatch), `test-app-packaging-api.sh` and
`test-flutter-lane-api.sh` run each function against stub tools that log their argv
(`lib-contract-fixture.sh`). They pin its argv, status and output. A recipe inside each
body also proves its suite. A defect such a suite finds goes to `BACKLOG.md`, not into
the function. Consumers reach it through their submodule pins.

The **DEAD** group the file carried earlier held three `cpython_ext_*` functions and
`verify_shared_lib_optional`. They were frozen only because their files sat inside an
earlier build closure. The group was deleted with its rows once that build shipped.
Deleting the two `cpython_ext_modules_*` wrappers orphaned their private
`_cpython_ext_modules_by_class`, which went with them.

### The limitation: same-name masking

The gate keeps **one name table for the whole corpus**. That is what makes it cheap, and
it is also its hole. A function is "used" as soon as *any* file names it. So a dead
`log()` in one script is kept alive by a live `log()` in another. Every short helper
name (`log`, `warn`, `pass`, `bad`, `err`, `cleanup`) is effectively unguarded. The
gate's clean run is not evidence about them.

Four real dead functions were invisible to it on the day it was written, and all four
are now deleted. They were `ghcr-delete-tags.sh log()` (its sourced `ghcr-common.sh`
never called it) and `verify-manifest-freshness.sh pass()`/`bad()`, together with the
`ok`/`fail` counters they incremented. That script's Python heredoc prints its own
`OK`/`FAIL` lines. The fourth was `cleanup()` in
`linux/scripts/03-media/build/ffmpeg/build-ffmpeg.sh`, deleted once that build shipped.
That last one never got an allow row: masking hides it from the gate, so a row would
have read STALE the moment it was written. `tests/test-dead-functions.sh` pins its
absence instead.

### The unlinked-definer arm: the part of the masking that IS provable

`unlinked()` is a second gate arm (backlog GH6). It fails a definition when all four
hold:

1. its **own file** never names it again, once comments and definition heads are gone;
2. a **second file defines the same name**, so the live verdict comes from a name this
   file does not own;
3. **every** other file naming it also defines it — no file that merely *calls* the name
   exists anywhere in the corpus;
4. and **no corpus file names two of those definers' basenames**, the subject's own text
   and the peers' included.

(4) is the whole argument. If nothing in the tree ever mentions two of these files
together, nothing can source or run them into one shell. So no mention of the name can
be about this copy. (3) has already ruled out a caller that owns no definition. It
answers scope without a call graph, by asking whether the two definitions could ever be
in scope at the same time. It costs one basename scan per surviving candidate, computed
lazily. The gate stays under a second.

**It found one row on this tree**, and it is a true one. It is
`06-packaging/verify-parity.sh`'s `check_python`, the sixth of the six
`"check_${check_name}"` dispatch targets. Its five siblings are already frozen. This one
could not be, because `06-packaging/smoke-toolchain.sh` defines a `check_python` of its
own. The name table therefore read it as used. The result was an allow file that looked
complete and was one row short. The arm makes that row **writable**. A masked function
used to send its own freeze STALE the moment it was written (the ffmpeg `cleanup()`
precedent). Now the arm that flags it is also what holds it.

**How it is disarmed, which is the thing to know before editing near it.** Any corpus
file that starts naming both definers' basenames switches (4) off. Examples are a new
test, a new runner, and a doc generator under `docs/scripts`. The arm goes quiet, and
the frozen row then reads STALE. The STALE message says so.
`tests/test-dead-functions.sh` is the live instance of the hazard. It assembles the name
and both basenames from `printf` arguments for exactly that reason, the same trap
`arg-consistency` and `lint-env-knobs` fixtures carry. The failure direction is a false
*negative* plus a loud, explained gate failure. It is never a false positive against
correct code.

**What it deliberately does NOT do.** It is not the `source_module`-aware call graph the
next section prices. Nor does it try to be. Two other rules were built and measured
against this tree first, and both are ruled out:

| rule | result |
| --- | --- |
| resolve `source`/`source_module` into a load graph, treat a candidate as dead when no file sharing a shell with it names the name | with unresolvable `source "${VAR}"` statements treated as hubs — the only conservative reading — the 478-file corpus is **one component** and the rule reports nothing |
| the same graph with the hubs dropped, restricted to files nothing else names by basename | **20 rows, 20 false positives.** Every one is a suite stub for a unit under test that the file loads through a path no resolver follows: a function body cut out with `sed` and fed to `bash -c`, a module path assembled at runtime |

That second measurement is the reason this arm asks whether two files can ever MEET
rather than trying to resolve what a call site sees.

### `--census`: the per-file pass, and why it is advisory

`python3 linux/scripts/verify_dead_functions.py --census` runs the pass masking defeats:
a definition whose **own file** never names it again. It cannot be a gate on this tree,
and the numbers say why. Nearly all of the 1222 definitions that qualify are alive. They
are library helpers called by whoever sources the file, stubs a suite defines for the
code under test, and `"check_${name}"` dispatch. Filter to files that are
self-contained: they source nothing, and no other corpus file names them by basename.
**0** rows remain. A gate on the unfiltered set would be a false-positive machine. A
gate on the filtered set would be inert.

**So there is a second tier, and it is the one that pays.** It is keyed on
`(file, name)` rather than on the file's reachability. A candidate qualifies when a
**second file also defines** its name. That is exactly the surface where the gate's
live/dead verdict comes from a name it does not own. That is the same-name masking under
"The limitation: same-name masking". This tier reports **487** rows today, where the
reachability tier reports 0. The header also carries the slice of that list the
unlinked-definer arm can decide. The arm reaches **0** of them today, and the arm, not
the census, is what fails it. `--census` prints all four counts, lists both sets, and
always exits 0.

Reading it: a row in either list is a deletion candidate. The masked list is the
stronger one, because the gate is provably blind there. The "never names again" count is
context, not a queue. The sourcing guard on the first tier is not decoration. A library
a file sources can call back into that file's own functions, which is precisely the
`command_not_found_handle` and `check_${name}` shape.

**The four numbers in this section are DERIVED, not re-typed.** They moved by 11
functions and 8 rows between two groomings before anyone noticed. So
`tests/test-doc-numbers.sh` now runs `--census` and compares its header against the
prose here. The compared counts are the considered count, the reachability tier, the
masked tier and the unlinked-definer count. `--update` rewrites the digits. Nothing else
in the repo may quote them.

**What closing the masking hole actually costs.** The census is a watch list, not a fix.
It says *where* the verdict is untrustworthy, and never whether a given definition is
dead. A verdict needs scope. Here, scope means resolving, for each call site, which
definition of that name is in scope at that point. That is a call graph over a
`source`/`source_module` topology this repo builds at RUNTIME. Concretely, it needs the
sourcing graph (`source_module <name>` resolved through `SCRIPTS_ROOT`, plus the
container-vs-repo dual layout `media_load_arch_flags` already switches on). It also
needs the Dockerfile stage graph, because a `RUN` inherits only what its stage COPYed.
And it needs a rule for the ~40 helper names two files define on purpose. That is a
second tool the size of the gate. It would still guess at `bash -c` strings, and the
20-row measurement in the arm's section above is what that guessing costs. What shipped
instead is the corner of the problem that needs no graph. The unlinked-definer arm
decides the cases where the definers can never meet. The census keeps reporting the rest
of the masked list as a watch list, to delete from by hand, with the ffmpeg `cleanup()`
precedent. The absence is pinned in `tests/test-dead-functions.sh`, since a masked
function the arm does NOT reach can never hold an allow row. It would read STALE the
moment it was written.

**The quoted `' #'` trap.** Comment stripping removes from a `#` preceded by whitespace
to end of line. `$#` and `${#arr[@]}` are safe, because there is no whitespace before
the `#`, and both are tested. But a call sitting after a quoted `' #'` earlier on the
same line is not seen. That direction is a false *negative*. It can hide a use, but it
can never invent one.

`shared/` is out of the corpus for the same reason `windows/` is. It is a template lane
shipped to consumer repos, not a caller in this tree. The cost is visible. Two
`lib/agentic-loop.sh` rows (`init_agentic_loop`, `complete_agentic_loop`) are frozen
with `shared/agentic-loop/templates/Run-AgenticLoop.sh` named in their reason instead of
being seen. Adding `shared` to `CORPUS` would send those two rows STALE. That is the
deliberate trade, not an oversight.

### Coverage

`linux/scripts/tests/test-dead-functions.sh`, over throwaway trees, each case copies the
gate plus the three modules it imports and plants a subject, callers and an allow file.
34 mutations (`dead-functions.*`), every one proven to bite, cover the corpus boundaries
one at a time. Dockerfiles are in the corpus. `.allow`, `.patch`, `.diff`, `patches/`,
`linux/webserver/dist`, `.pytest_cache`, `.dart_tool` and `mutations.json` are out, and
`dist` is matched narrowly. Both `re.MULTILINE` flags are covered. Without them, only a
comment or a definition head at byte 0 is stripped. Every fixture used to sit at byte 0,
so the flags were previously proven only by the real tree. The `(?<=\s)` lookbehind that
keeps a tab-indented comment a comment is covered too. So is `linux/host-config` being a
subject and not merely a caller. The two-way freeze contract is covered, and so are both
`--census` tiers. Those are the reachability filter and the masked `(file, name)`
keying. The suite alone pins that the pass reports and never fails. Every clause of the
unlinked-definer arm has a fixture the arm must stay quiet on. They cover the two
definers linked by a third file, by the peer, and by the subject. They also cover a
caller that owns no definition, and a definition its own file names again.
