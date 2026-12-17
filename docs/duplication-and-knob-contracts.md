<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Duplication and knob contracts

Part of [Code quality tooling](code-quality-tooling.md). The sections below moved here from that page unchanged; its headings stay behind as pointers, so existing links keep working.

## Contract tightening 2026-09-03 (`code-dupes`, `env-knobs`)

Two allowlisted gates were leaking in the same direction: their baselines could
only ever get *looser*. `code-dupes` froze a budget and never noticed when the
measurement fell below it; `env-knobs` printed a registry of operator knobs and
never noticed when a knob left the tree. A baseline that can only loosen is not
a baseline, it is a memo. Both now carry the four-way rule from
[The allowlist contract](gate-operations.md#the-allowlist-contract), with the bookkeeping half
enforced as hard as the growth half.

### `code-dupes` — the budget must EQUAL the measurement

`docs/scripts/verify_code_dupes.py` against `docs/scripts/code-dupes.allow`,
rows of `fileA | fileB | budget | reason`. Four ways to fail:

| condition | what the gate does |
| --- | --- |
| new offender | an unlisted pair over the threshold is a finding |
| growth | a pair above its budget is a finding, printed with `over its budget of N` |
| unrecorded shrink | the budget is above the measurement — prints `shrank from W to N` **and the exact row to paste**, reason carried over verbatim |
| stale freeze | the pair is no longer over the threshold — prints `is no longer over the threshold (N shared, threshold T)` |

The stale line names the count measured **before** the threshold cut. So a pair
that merely dropped under the line reads differently from one that stopped
overlapping entirely (`0 shared`). The earlier wording, `no longer overlaps`,
was simply false for the first case and sent the reader looking for a deletion
that had not happened.

The key is an **unordered** pair, so `a | b` and `b | a` are the same row —
which means listing both is a bookkeeping error, not a redundancy. It exits 2
naming both line numbers rather than silently letting the last one win. A
same-file twin collapses to a one-element key and is written with the name
twice.

All bookkeeping is printed **before** the new-findings early return, so one run
shows everything: a stale row does not hide behind a fresh copy you were going
to fix anyway.

**The suppression side effect, now a mandatory edit.** A shingle held by more
than `MAX_OWNERS` (6) units is treated as idiom and dropped from pair counting.
That makes *mass-copying* the one reliable way to hide duplication from this
gate: paste a block into a seventh place and every pair count that block feeds
goes **down**. Before the shrink rule that just made the gate quieter. Now the
drop is an unrecorded shrink, and the gate refuses to pass until the new, lower
budget is written into the allow file. The mass-copy therefore lands in the diff with
a human's reason beside it. The widest blocks are still surfaced as a ranked
worklist under `--report` (`widely-copied blocks`) rather than being thrown away.

**`--kind` scopes the allowlist too.** `--kind shell` judges only rows whose
files are both shell; other kinds' rows are neither judged stale nor counted in
the `N allowlisted pair(s)` total. Two caveats that follow from that:
`--kind md` on a tree with no Markdown in scope exits 2 (`nothing in scope`),
and **`--baseline` refuses `--kind`** (argparse, exit 2). It rewrites the WHOLE
file, so a scoped rewrite would drop every other kind's row. Re-baseline without `--kind`.

**`--baseline` is destructive by design.** It keeps the five header comment
lines and nothing else. Rows are re-sorted by budget descending, existing
reasons are carried over verbatim, and new rows are dated `baseline <today>, not yet
reviewed`. Pairs at or under the threshold are dropped entirely. The live file
is hand-ordered and carries per-row review notes, so the earlier re-baseline
was done **in place** rather than by running `--baseline`. Treat the flag as a
first-freeze tool.

**`--explain <file> [file]` answers the question a row review actually asks.**
`--report` gives a pair and a number. Deciding whether that number is a deliberate
twin or a real copy needs the units behind it. `--explain` prints them: which unit in
A overlaps which unit in B, on which lines, the longest identical run, and the head of
each. One path for a self-pair, two for a cross-file pair. Cross-file diagnostics
accept either path order; self-pairs report each distinct unit pair once. These
diagnostic rules do not change enforcement counts or thresholds.

It also prints the half the count hides. Shingles held by more than `MAX_OWNERS`
units are dropped as idiom BEFORE the pair is counted. So a pair can look small while
sharing a lot that is merely widespread. `--explain` reports those separately as
`(+N dropped as idiom)`. That is what makes a budget move without any code changing,
and it is the single most confusing thing about this gate to someone reading a diff.

It exists because it was written four times as a throwaway during the PowerShell
review, each time importing this module to walk `_index_units()` by hand.
It reads only; it can never write the allow file.

No census number is kept here: the scanned-unit and file counts move with every
file added, so a copy in prose is stale the day after it is written. The gate's
own OK line prints them — run `python3 docs/scripts/verify_code_dupes.py`. The
stable parts are the shape: no block over 10 shared 12-token shingles, deliberate
twins budgeted in `code-dupes.allow`, and shingles with more than 6 owners
suppressed as idiom.

PowerShell function boundaries count braces only outside strings, comments and
here-strings. Literal contents remain in the token stream; masking applies only
while finding the function end, so a regex quantifier or generated source block
cannot absorb later functions. `linux/scripts/tests/test-code-dupes.sh` covers
unbalanced regex and comment braces plus a here-string terminator followed by code.

Shell function boundaries use `verify_code_size.code_lines`, so braces inside
quoted strings, comments and here-doc bodies cannot absorb later functions.
The shingle stream still uses the original source text. The regression suite
covers a quoted `${` opener that previously merged every later function into one unit.

#### PowerShell param blocks are idiom

Functions that take the same inputs declare the same parameters (owner decision).
So a shingle that reaches into a `param(...)` block never counts toward a pair.
That holds at script, function and script-block level, attributes, types and
defaults included. The body after the block is compared as before.

The block stays in the idiom census. Dropping it from the census would push
common body shapes under `MAX_OWNERS`, and unrelated pairs would grow. Kept
there, it can only lower a pair's count. The gate finds each block on the whole
file before it cuts units, because a blank line splits a script-level block
across loose chunks. `--explain` lists the dropped shingles as idiom.

Not covered: an inline list such as `function Get-X([string]$Name)`, and the
`[CmdletBinding()]` attribute before a block. Both still count.

### Consumer-to-hub Bash and PowerShell reuse

`python3 docs/scripts/verify_hub_reuse.py --root <consumer> --hub <hub>
--report-only` compares Git-tracked consumer `.sh`, `.ps1` and `.psm1` units with
the hub's units. It reuses this gate's tokenization, function and loose-block
readers, shingle threshold and widespread-idiom suppression, so renamed copies
remain visible. Each candidate names both files and lines, the shared-shingle
count and the longest consecutive normalized-line run. These are overlap
measurements, not a claim that every short match is the same behavior.

Submodule contents, generated files and declared bootstrap copies are outside
the consumer's own code scope. A bootstrap copy is excluded only after the
existing shared-config checker verifies that it is synchronized; drift or a
broken scan exits 2 even with `--report-only`. The default exits 1 for any
over-threshold pair. The reusable `code-quality-report.yml` runs report mode
for nonfork callers and writes `logs/code-quality/measurements/hub-reuse.txt`;
the directory is ignored by Git and uploaded with the other measurements.
Older consumer pins receive an explicit upgrade notice until their hub gitlink
contains the scanner. For owned nonfork repositories, that missing scanner also
fails the job and keeps the upgrade notice in the uploaded report; external
callers may retain the notice without a failed job. The fixture executes the
measurement step with and without a pinned scanner, and a mutation proves the
owned-caller failure cannot be dropped. Refactor matches into a shared API
before changing overlap findings to a strict verdict.
On Windows, the scanner uses the PowerShell shared-config checker first so a
`bash` command that enters WSL cannot misread Windows checkout paths.

The weekly [fleet reuse report](consumer-inventory.md#fleet-script-reuse-report)
also compares consumers with one another, using the inventory's existing clones
and the same unit/token readers. Code overlap is advisory; missing owned nonfork
checkouts, tracked source files or shared-copy drift fail. Its bounded report and
API inventory are written under ignored `logs/reports/`.

### `env-knobs` — a stale allow row always fails

`linux/scripts/lint-env-knobs.sh` against `linux/scripts/lint-env-knobs.allow`,
preflight slug `env-knobs`. A knob is CONSUMED if some `*.sh` under
`linux/scripts` reads it as `${VAR:-...}`. It is OWNED by any of four things.
A key in a `.env` file that a build stage SOURCES is one. A Dockerfile `ARG`/`ENV` is another,
and so is an assignment or `: "${VAR:=…}"` anywhere in the scripts. A row in the allow file is the fourth.
The consumed scan and both script-side owner scans run the one `_KNOB_AWK`
walker. Readers and the `: "${VAR:=…}"` form go through `_scan` (its line-prefix
mode), and command-position assignments go through its default mode. So *reader* and
*owner* follow the same comment and quote rules.

**Which `.env` files own.** `ENV_OWNER_FILES` is
`01-core/versions.env` plus `03-media/core/arch-flags-*.env`. The arch-flags files
had been left out of that list, and that was the gap. `MEDIA_SKIP_CSOUND` and its
five siblings are knobs whose value is **data, not an operator choice**. The
riscv64 file sets `MEDIA_SKIP_CSOUND=1` and the arm64 file `=0`, and
`media_load_arch_flags` (`03-media/core/common.sh`) sources whichever matches the
target arch. Re-homing them to a `: "${MEDIA_SKIP_CSOUND:=0}"` at the reader would
have been a second, competing claim on the value. Teaching the scan the file that
already owns them retired all six registry rows instead (215 → 209).

`04-runtime/runtime-paths.env` is deliberately NOT in that list. It is reference
data `verify-runtime-paths.sh` compares Dockerfile `ENV` blocks against, and no
stage sources it, so counting its 39 keys would invent an owner for every path
knob. `tests/test-env-knobs.sh` pins both directions, and a mutation each way
holds them.

**The prefix says who owns a knob**, and the vocabulary is family-wide.
`KATAGLYPHIS_*` is a build/tree knob shared by every repo. `ANTFRASTRUCTURE_*`
configures this hub's own machinery (the pin suite, the shared-config sync). `AGENTIC_*`
belongs to the agentic loop. A consumer-private knob takes that
repo's name (`ORCHESTRANT_*`). Written down once in
[`adopting-in-a-new-project.md` § 8](adopting-in-a-new-project.md). Nothing
grades a knob's prefix. This gate only asks whether each consumed knob has an
owner.

Unowned knobs stay advisory unless `KNOB_GATE=1` (preflight always sets it).
A **stale** row — one whose knob no reader consumes any more — fails
unconditionally, `KNOB_GATE` or not, because it is bookkeeping, not a judgement
call. The registry claims to describe the operator surface, and a row for a knob
nothing reads describes nothing. For the same reason the
`OK: every consumed knob has an owner` line is withheld while a stale row is
failing. That line was technically true in exactly that state, which is what
made it worth removing.

**A comment is not a reader.** The scan drops full-line and trailing comments before
extracting knob names, so prose about a knob does not keep its row alive.

Three properties of that filter, stated so nobody rediscovers them:

- The comment cut is quote-aware: `_scan` runs each line through the
  `_KNOB_AWK` walker (`MODE=prefix`), which tracks `'…'`, `"…"` and `$( )`. So a
  `#` ends the line only where it opens a real comment. `${#arr[@]}` is safe,
  and so is a knob to the right of a ` #` inside a quoted string
  (`env-knobs.quoted-hash-strip`). Quote state resets at each newline.
- Full-line `#` inside a heredoc is dropped like any other comment. For the
  shell and Python bodies this repo emits that is correct; a heredoc in a
  language where `#` is not a comment would lose a reader.
- `$VAR`, `${VAR}` and `${VAR:?}` readers are invisible **by design**. The gate
  is about the *default-carrying* operator surface: `${VAR:-x}` is a knob with a
  documented fallback, a bare `$VAR` is an internal variable.

**A comment is not an OWNER either.** The fix above was applied to
the consumed side only. The owner scan still `grep -o`'d the raw file, so one
`# FOO=1` written anywhere under `linux/scripts` made `FOO` owned and silenced
the unowned check for it. That is the worse half of the bug. The consumed side
fails loud (a live row reported stale), and this one fails silent. Owners fell from
1272 to 1219 when the same filter was applied, and **fifteen** live knobs turned
out to have no owner but prose. None were fixed at the reader. Every one is a
real `${NAME:-default}` operator switch that nothing in the repo assigns, so all
fifteen were first re-homed as documented rows in `lint-env-knobs.allow`.
`SKIP_REAL_TREE` is the one that shows the shape of the hazard. It was
introduced by the same batch that added the consumed-side filter, and its only
owner in the whole tree was the sentence in `test-shellcheck-warnings.sh`
explaining it.

**A row is not a home.** Thirteen of the fifteen were
then given a `: "${NAME:=default}"` at the reader and their rows deleted with
them. The default is therefore greppable where it is read, not in a registry. The knobs given one were:
`IREE_CROSS_BUILD_COMPILER`, `LINT_DOCKERFILES_BUILD_CHECK`,
`LLVM_INSTALL_PROFILE`, `MEDIA_STRIP`, `NODE_RISCV64_MAJOR_REQUIRED`,
`OPENCV_GSTREAMER_PASS`, `PYTHON_LTO`, `RUNTIME_CLANG_VERSION_SMOKE`,
`RUNTIME_COMPILER_SMOKE`, `RUNTIME_IMAGE_SMOKE`, `SKIP_REAL_TREE`,
`STV_COMPUTE`, and the renamed `CROSS_GCC_TOOLCHAIN_PATH`. That last one was deleted
outright along with the function that read it (backlog CL3), leaving
twelve. `:=` and `:-` share
their empty-or-unset fallback rule. The only behavioural difference is that
the variable is now SET in the reading shell. That is why a knob whose value
is data rather than an operator choice must not be converted. `MEDIA_SKIP_CSOUND`
is exactly that knob. It stayed a row until the arch-flags fix: its real value comes
from `03-media/core/arch-flags-<arch>.env` (`=1` on riscv64, `=0` on arm64).
It is sourced by `media_load_arch_flags`, which the owner scan could not see until it
learned to read those files (*Which `.env` files own*, above).
`PREFLIGHT_ONLY`/`PREFLIGHT_SKIP` were the other two; `preflight.sh` now owns
both with `: "${…:=}"`.

**Nor is a message, a usage line or a test argument.** The comment
filter above is line-wise. The owner scan still `grep -o`'d raw line text, so
an assignment-shaped substring *inside a quoted string* owned the knob. For example:
`err "…; FORCE_LOW_DISK=1 accepts the risk"` owned `FORCE_LOW_DISK`, and
`_lane_run FORCE_LOW_DISK=1`, an argument to a test helper, owned it a second
time. **Forty-five** live knobs had no other owner. Of those, 36 were real operator escape
hatches (`FORCE_LOW_DISK`, `GCC_REQUIRE_GPG`, `RUNTIME_REGISTER_BINFMT`,
`OPENCV_ALLOW_NO_PNG`, `WRAPPER_CONTENT_GATE`, …), 5 test-fixture knobs
(`BUILD_RC`, `DISK_OK`, `HAS_PINNED_BASE`, `TRANSIENT`, `MODRES_POISON_SOURCED`). Three more were
values injected into the smoke container rather than assigned in a shell
(`RT_PROBE_SH`, `SMOKE_ONNX_PY`, `STV_ASSERT_ONLY`). The last was `VERSION`, which CI
exports after `version_util.sh` writes it to `$GITHUB_ENV`. All 45 are documented
rows in `lint-env-knobs.allow`. None was silenced by widening the scan.

The owner scan is now a ~50-line `awk` tokenizer instead of a grep. It drops
comments, single- and double-quoted text and heredoc bodies. It counts a
`NAME=` only in **command position**. That is the line start, or a position after `;` `&&` `||` `|` `(`
`)` `{`, a `case` arm's `)`, `then`/`else`/`elif`/`do`/`if`/`while`/`until`, or
`export`/`local`/`declare`/`readonly`/`typeset`/`env`/`time`/`!` (with their
option words). Another assignment word in an env-prefix chain counts too. Two details
carry their weight: `"$( … )"` re-enters code, so `_out="$(VULKAN_CROSS_STRICT=1
_trace)"` still owns. Without it, four live knobs lost their only owner. The
`{` guard stays, so a `${VAR=x}` expansion is not an assignment. The owner form
is the documented `: "${VAR:=…}"`. Heredoc bodies deliberately own nothing: the
`NAME=value` lines in `runtime_write_artifact_metadata`'s `artifact.env` are data
this repo *emits*, not settings it applies to itself. Script-side owners fell
1271 → 912.

This is the same command-position idea the shell complexity gate implements in
the complexity gate (`verify_code_size.code_lines` + `_Walker`). It is deliberately
**not** shared. That one is a Python module that returns metrics for a scan set,
this one is an awk filter inside a bash pipeline. Making the bash gate import
the Python one would buy a duplicated 40 lines at the price of a cross-language
dependency in a 0.5 s gate. If a third consumer ever needs it, extract one
tokenizer then.

Its one limitation is also worth stating: quote state resets at each newline
(the complexity gate's `code_lines` carries it across lines; this awk does not).
A `NAME=1` line in the middle of a
multi-line `'…'` argument therefore still reads as an assignment. It can only
*add* an owner, never remove one, and the heredoc skip already covers the form
this repo actually writes multi-line program text in.

**A backslash-escaped `\${NAME:-}` is not a reader.** A sixteenth knob, `VAR`,
surfaced — the gate's own output strings say `consumed \${VAR:-} knobs:`. That
is literal text, not an expansion, so an allowlist row would have been a lie.
`_scan` now deletes `\$` sequences before extracting. Measured over the tree,
`VAR` is the only name that ever appears escaped-only; `LD_LIBRARY_PATH` and
`SUDO` also appear escaped but have real readers elsewhere.

**The private-prefix promise lives in the extraction regex.** A trailing
`grep -vE '^_'` used to sit after extraction, where it could never match: the
regex before it already demands `[A-Z]` first. It is deleted. The `_scan`
selector is now deliberately loose (`[A-Za-z_][A-Za-z0-9_]*`), so the
extract pattern is the only thing enforcing the rule. A mutation that widens
it to `[A-Z_]` surfaces `_PRIVATE_KNOB` as unowned.

**Scope gotcha.** `linux/scripts/**/*.sh` is a recursive scan and it includes
`linux/scripts/tests/`. A suite that spells a literal `${MY_FIXTURE_KNOB:-}` in
its own source registers as a real consumer of that name in the live census.
This bit while writing `test-env-knobs.sh`, where two fixture knobs surfaced as
UNOWNED against the real tree. The suite therefore spells every fixture knob
through `printf '${%s:-}' NAME`, the trick the original `_consume` helper
already used.

Census at the time of writing: `consumed ${VAR:-} knobs: 643 |
owners: versions.env=174 dockerfiles=116 scripts=912 allowlist=225 | stale allow
rows: 0`.

### The owner tokenizer, 2026-09-04

Two holes in the tokenizer were making the census lie, and both are closed.

**A heredoc redirection is matched in the character loop, BEFORE quote state.**
`<<X`, `<<-X`, `<<'X'`, `<<"X"` and `<<\X` all now mark their body as data.
The earlier code matched the terminator on the *post-quote* text. So
`cat <<'EOT'` had already been reduced to `cat <<` by the time the heredoc was
looked for, and the whole usage block was scanned as code. That is how ~45
operator switches came to be "owned" by their own help text. `hdpush()` parses
the delimiter itself and returns the index past it, so the delimiter never reaches
quote state.

**Heredocs are a QUEUE.** Several opened on one line end one at a time:
`cat <<'ONE' <<'TWO'` ends ONE at `ONE` and TWO at `TWO`. It does not treat the
second body as code. A heredoc opened inside `$( )` works in both nesting shapes,
because `$( )` is already a code frame and the detection lives in code state.

**Unquoted delimiters must start `[A-Za-z_]`** — the same shape the old regex
demanded. That single rule is what keeps `<<<` here-strings and `$(( a << 2 ))`
from opening one; its bail returns past the second `<`, so a here-string cannot
re-enter as a heredoc. KNOWN LIMIT, unchanged: an arithmetic shift by a NAMED
variable (`$(( x << SHIFT ))`) still looks like a delimiter. Nothing in the tree
hits it today, and an END-rule probe over every script the owner scan reads
(295 at the time) finds no unterminated
heredoc at EOF.

**Ownership follows the whole env-prefix chain.** `FOO=1 BAR=2 cmd` credits both.
The match loop no longer truncates the line as it walks it. It fed `cmdpos` the
VALUE of the previous assignment as the whole prefix. So only the FIRST name of a
chain owned, while the doc already CLAIMED chain support. `cmdpos` walks the
prefix back over preceding assignments, so `cmd A=1 B=2` still credits neither:
a word after a command name stays an argument even when it is assignment-shaped.

Census after: `consumed ${VAR:-} knobs: 643 | owners: versions.env=174
dockerfiles=116 scripts=946 allowlist=225 | stale allow rows: 0`. Five script-side
owners were LOST, every one a quoted-delimiter heredoc body (a `python3 <<'PY'`
program, a `versions.env` fixture, a `<<'EOF'` fixture); none of those names went
unowned. 29 were GAINED, all genuine env-prefix chains. Both censuses are
snapshots of that one change, kept because the deltas are what they explain. The
live figure after the integration wave is `637 | 176 / 116 / 982 / 214`. The gate is the authority
for it, not this page.

### Proof

`linux/scripts/tests/test-code-dupes.sh` and
`linux/scripts/tests/test-env-knobs.sh` each copy their gate into
a throwaway tree. The gates derive their root from their own path. They parse
the measured overlap rather than hardcoding it, so the fixtures cannot rot.
{derived:family:code-dupes} entries (`code-dupes.*`) and {derived:family:env-knobs} (`env-knobs.*`) in
`docs/scripts/mutations.d/` neuter one guarantee each, and they are proven to make
those suites fail. They cover the shrink and stale detections and their
exit codes, the pre-threshold count, the stale wording, the duplicate-row exit,
the `--kind` scoping, the bookkeeping ordering, `--baseline`'s reason carry-over, and
the two comment filters. They also cover the `KNOB_GATE`-independence of stale, the withheld
all-clear line, the trailing strip's cut point, the escaped-`\$` deletion, and the
extraction regex that bars `_`-prefixed privates. The rest neuter one piece each
of the owner tokenizer. They cover quoted text, command position, comments, heredoc bodies,
`$( )` re-entry, the keyword prefixes, the env-prefix chain, the case arm, and
the `${VAR=x}` guard. The heredoc rewrite above adds the body-is-data rule, the
quoted delimiter, the `<<-` tab-stripped terminator, the queue, the here-string
bail, single-quoted text in command position, and both halves of the env-prefix
chain.
