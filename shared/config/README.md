<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Shared tool configuration

Canonical `.clang-format`, `.clang-tidy`, `.gersemirc`, `gcovr.cfg` and
`.pre-commit-config.yaml` for Kataglyphis C++ projects, the bootstrap templates in
`shared/windows/templates/` and `shared/linux/templates/`, and a few files that are
read in place. `shared-assets.manifest` next to this file lists the copied ones; a
consumer declares which of those rows it takes. The runners of the C++ configs are
`linux/scripts/lib/code-quality.sh`, `coverage.sh` and
`linux/host-config/git-hooks/pre-commit`.

## Why these are COPIED into consumers, not referenced

Every other shared thing in this repo is consumed by reference — CMake modules
via `CMAKE_MODULE_PATH`, PowerShell modules via a resolver, composite actions via
`uses:`. These five cannot be, because **the tools that read them discover them
by walking up the directory tree from the file being processed**. A config
sitting in `third_party/ANTfrastructure/shared/config/` is never found:
it is below the source tree, not above it.

Two configs here ARE referenced, so they have no row in `shared-assets.manifest`.
`analysis_options.yaml` configures the Dart analyzer, which follows an explicit
`include: third_party/ANTfrastructure/shared/config/analysis_options.yaml` and
merges `analyzer.exclude` as a union, so a consumer adds its own excludes without
copying. The other is [the Ruff base](#the-ruff-base).

`readme-community.json` is read in place too. It is the Community row of every README badge table
that `linux/scripts/readme_badge_table.py` writes
([`code-quality-tooling.md` § README badge table](../../docs/code-quality-tooling.md#readme-badge-table-readme_badge_tablepy)).

Passing explicit paths (`clang-format --style=file:<path>`, `clang-tidy
--config-file=<path>`) fixes the *scripted* invocations, but not editors —
VS Code, clangd and every IDE format-on-save look for `.clang-format` in the
tree. Dropping the local copy would silently stop formatting in the editor while
CI kept passing, which is worse than the duplication.

`.gersemirc` is found the same way by an editor. The runners fail without it, because gersemi's default
is 80 columns. `code_quality_run_gersemi` reads it in the current folder, `Invoke-CmakeFormatStep` in the
workspace.

So those copies stay, and a gate finds every drift:

```pwsh
pwsh -File third_party/ANTfrastructure/shared/config/Sync-SharedConfig.ps1 -RepoRoot . -Check
pwsh -File third_party/ANTfrastructure/shared/config/Sync-SharedConfig.ps1 -RepoRoot . -Write
```

```bash
bash third_party/ANTfrastructure/shared/config/sync-shared-config.sh --repo-root . --check
bash third_party/ANTfrastructure/shared/config/sync-shared-config.sh --repo-root . --write
```

`-Check` exits non-zero on any difference and is meant to run as a test in the
consumer; `-Write` copies the canonical files over the local ones. Exit 2 is
reserved for "this gate or its input is broken" so it never reads as drift.

## The Ruff base

`ruff-base.toml` holds the Ruff settings of the family's Python packages. A consumer's
`pyproject.toml` extends it and adds its own:

```toml
[tool.ruff]
extend = "third_party/ANTfrastructure/shared/config/ruff-base.toml"
target-version = "py313"

[tool.ruff.lint.extend-per-file-ignores]
"tests/**/*.py" = ["S101", "PLR2004"]
```

Three settings work only in the consumer's own file:

- `target-version`: without it Ruff takes the consumer's `requires-python`, never the base's value.
- A pattern with a folder: Ruff starts it at the folder of the file that holds it.
- A second list. `ignore` and `extend-per-file-ignores` add to the base. An own `select` or
  `per-file-ignores` replaces the base's list, so repeat the rows you still want.

`test-ruff-base.sh` runs this example with the pinned Ruff.

## Changing a config

`python-wheel-rewrite` is the exact copy of `shared/python/kataglyphis_wheel.py` at
`build_support/kataglyphis_wheel.py` in WebDavClient and OrchestrANT. A standalone sdist
cannot import a hub submodule. Both
sdists include the helper. It holds the clang setup, the Cython directives, the Linux
hardening, both setuptools commands and an atomic wheel rewrite; module selection and
metadata stay local. Its checks are `linux/scripts/tests/test-wheel-rewrite.sh`.

Edit it here, then run `-Write` in each consumer and commit both. Editing a
consumer's copy directly is what the check exists to catch.

That includes this repository. Its own root `.gersemirc` is a consumer copy,
because its runners resolve the config at the repo root, like every consumer's.
Refresh it with the same `-Write` run. `linux/scripts/preflight.sh` (slug `shared-config`) goes red when it drifts
from — or goes missing against — the canonical file here. It declares what it
takes the same way every consumer does, in the root
`.antfrastructure-shared.manifest`.

## From cmake-format to gersemi

Until a consumer moves, a new hub pin changes nothing. `code_quality_gate_cmake_format` and
`Invoke-CmakeFormatStep` run the old tool where `.cmake-format.yaml` exists and `.gersemirc` does not.
To move:

1. In `.antfrastructure-shared.manifest`, write `gersemi` for `cmake-format`. Delete
   `.cmake-format.yaml` and sync with `--write`.
2. In the scripts, check with `code_quality_gate_cmake_format`, and rewrite with `code_quality_run_gersemi`
   after `code_quality_ensure_gersemi`. On Windows, call `Invoke-CmakeFormatStep` with `quality/gersemi` as
   `-UvProjectPath`. Then search for `cmake-format` in tool checks, error texts, test stubs, the
   pre-commit hook, `pyproject.toml` and `uv.lock`.
3. Reformat the CMake files, and fix each test and mutation recipe that searches their text.

A row leaves `shared-assets.manifest` only when no consumer's manifest names its id. The
[consumer inventory](../../docs/consumer-inventory.md) does not count those rows, so search.

## MISSING is not DRIFTED

These are two different facts and they used to arrive as one. A consumer that
does not carry `.clang-tidy` is not broken — it has no C++ for clang-tidy to
read. A consumer whose `.clang-tidy` says something other than the canonical one
*is* broken. Reporting both as "differs" is what made this gate unrunnable for
three of the four consumers. They failed on files they had never taken, so
nobody wired the check in. So the files that *were* shared drifted unwatched.

So the two are separated, and which is which comes from a declaration, not
from a flag on the command line:

| State | Verdict | Exit |
|---|---|---|
| declared, present, identical | `OK` | 0 |
| declared, present, differs | `DRIFTED` | 1 |
| declared, absent | `MISSING` (its own paragraph) | 1 |
| not declared | nothing at all | 0 |

The last row is the one that matters. An undeclared file is not skipped, not
warned about and not counted — it is not this mechanism's business, and it is
never mentioned in the output.

## The two manifests

**Owner side — `shared-assets.manifest`, next to this file.** One row per file
ANTfrastructure is the source of truth for: `id | canonical path here | default
path in a consumer | mode | knob prefixes`. Adding a shared file is one row.

**Consumer side — `.antfrastructure-shared.manifest` at the consumer's repo root.**
One row per asset that repo takes: the id, and optionally the path if the file
does not sit where the registry's default says. It is picked up automatically;
`-Manifest` / `--manifest` points at one elsewhere. An example, with one file at its own path:

```
cmake-format
antfrastructure-sh   scripts/lib/antfrastructure.sh
resolve-build-module
```

An id the registry does not know is a hard error that names the valid ones. So a typo
anywhere in the declaration is found.

Passing `-Ignore` *together* with a manifest is refused: a stale ignore silently
overriding a declaration is precisely the confusion being removed.

## Intentional per-project overrides

A project that genuinely owns one of these files simply does not declare it. The
declaration is the record of the exception, and it lives in the consumer next to
the files it describes rather than in a flag inside somebody's CI YAML.

A boundary case first: **OrchestrANT takes none of the five configs.** It is
Python-only, so the clang tools, `gersemi` and `gcovr` have nothing to read. Its
`.pre-commit-config.yaml` is its own ruff configuration, not a divergent copy
of the canonical C++ one. Its manifest names none of the five, so nothing looks at
its ruff file.

**AccelerANTgine** owns three of the five: it declares `clang-format` and
`cmake-format` and leaves the other three out.

- `.clang-tidy` — it additionally disables `clang-diagnostic-error` and sets a
  `HeaderFilterRegex`. Both are its own answer to clang-tidy seeing an `import`
  without the BMIs on the command line. BeschleunigerBallett answers the same
  question differently, by skipping module TUs entirely
  (`Test-IsCxxModuleTranslationUnit` in `WindowsClang.Common`). Two valid
  strategies; forcing either on the other would weaken it.
- `gcovr.cfg` — coverage excludes follow the directory layout.
- `.pre-commit-config.yaml` — it runs an extra `clang-tidy` hook on commit,
  and its `cmake-format` hook predates the canonical one (2026-09-06, which
  also covers `CMakeLists.txt` — the model's `files:` regex stopped at
  `\.cmake$`). Which hooks a project runs locally is a workflow choice.

Its `.clang-format` is NOT an override: it was ahead of canonical, and canonical
was corrected to match (below).

## The 2026-08-11 correction: canonical was the stale copy

Three canonical files were wrong for **every** C++ consumer, and the drift
report had been reading as "AccelerANTgine deviates" when it was in fact
"AccelerANTgine is ahead":

- `Standard: c++20` while BeschleunigerBallett sets `CMAKE_CXX_STANDARD 23`.
- `.pre-commit-config.yaml`'s clang-format `files:` regex omitted `.ixx`, so
  BeschleunigerBallett's **63 module interface units were never formatted**.
- `misc-include-cleaner` left enabled, which is noise on module-using code.

All three fixed here and written out to the consumers. The lesson for anyone
reading a `-Check` failure: confirm which side is actually right before running
`-Write`.

## `ReflowComments: Never` (2026-10-12)

The family rule is one-line comments (AGENTS.md § *Comments: one line, only the
why*), and `linux/scripts/verify_comment_size.py` enforces it. With
`ReflowComments: true` at `ColumnLimit: 120`, clang-format split any one-line
comment longer than 120 columns into two lines, which that gate then rejects. The
OmniAccelerANT plugin sweep hit it in `linux/runtime_paths.cc`. With `Never`,
clang-format leaves comment text as written, so a long comment stays one line and
the fix is to shorten it.

`Never` is the spelling clang-format 23 dumps; the old `false` maps to it.
Turning reflow off changes one thing in formatted code: a `//` line that continues
the trailing comment above it is no longer aligned under that comment. It moves to
the code's indent, where it reads as a comment on the next line. `IndentOnly` does
the same. Join such a pair into one line. BeschleunigerBallett had three. The
other consumers had none.

## The template trees are owners too

`shared/windows/templates/Resolve-BuildModule.ps1` and
`shared/linux/templates/antfrastructure.sh` are the two files a consumer cannot
consume by reference, because each one is what *finds* the submodule. They were
copied into consumers and then nothing watched them: on 2026-09-08
`Resolve-BuildModule.ps1` existed in four copies under three distinct headers,
and `antfrastructure.sh` sat in all four consumers. They are now registry rows like
any other shared file, in `body` mode.

`body` mode exists because a verbatim compare would be wrong here. Two deltas
are legitimate and one is not:

- **The header prose.** Every consumer replaces the template's "TEMPLATE — copy
  to …" block with its own "copied from ANTfrastructure, do not hand-edit" note.
  OrchestrANT's also records what it verified and when. So the comparison starts
  at the file's **first line of code**: `Set-StrictMode` in the PowerShell file,
  the load guard in the bash one. Everything above it is the consumer's to write.
- **The declared knob.** `antfrastructure.sh` documents
  `KATAGLYPHIS_REPO_ROOT_RELATIVE` as an adjustable, and jotrockenmitlocken
  really does set `../..` because its copy sits two levels down rather than
  three. `Resolve-BuildModule.ps1` has the same knob in
  `$script:RepoRootRelativeToHere`. A line whose start matches a declared knob
  prefix is masked before comparing, so the *value* is free — but only the
  value: rewrite the line itself and it is drift again.
- Everything else is drift, including comments below the first code line.

The agentic-loop runners are rows too: `agentic-loop-sh` and
`agentic-loop-ps1`, the two files OmniAccelerANT and BeschleunigerBallett copied from
`shared/agentic-loop/templates/`. In a PowerShell file a leading `<# … #>` block counts as
header prose, since a script's comment-based help names its repository; the first line after it
is code. `Run-AgenticLoop.sh` now prints explicit help from `_agentic_template_usage`,
independent of the consumer header length. That help body is canonical shared code; there is no
header-range knob. Consumers adopting this template keep their leading header and copy the new
body, as for any body-mode update. Older header-reading bodies are reported as drift.

## The web shell

[`shared/web/`](../web/README.md) is registry rows too, all `exact`. `index.html` and `manifest.json`
stay each app's own: title, description, CSP, Open Graph and app-only scripts differ.
`theme-brand-css` and `theme-sky-js` are for this repository alone, declared in
`shared/web/theme.manifest`. `flutter-web-htaccess` is a `body` row
for the Apache template in `linux/webserver/templates/`, which jotrockenmitlocken deploys as
`web/.htaccess` under its own header.

## The COCO class list

`coco-classes` is an `exact` row for `coco-classes.txt`: the 80 COCO class names the family's
detectors report, one per line, so line N is class id N-1. It has no header because every
loader reads it whole. OxidANT, AccelerANTgine and OrchestrANT each hold a copy beside the code
that embeds or loads it, under their own path in `.antfrastructure-shared.manifest`, and their
shared-config check fails on a drifted copy. OmniAccelerANT keeps no copy: it asks OxidANT's
`detector_labels()`. `linux/scripts/tests/test-coco-classes.sh` pins the count, the exact names
and the row's mode.

## The bash twin

`sync-shared-config.sh` is a full reimplementation, not a wrapper. No Linux image of the hub
ships pwsh, so without it this gate could not run there. Both read the same two manifests. They
must print the same lines and end with the same exit code. On 2026-09-08 their output was
byte-identical on all four consumer trees, on the Windows host and inside `latest-cross`.

Two portability notes worth keeping, both found by running the pair against each
other rather than by reading them:

- PowerShell unrolls a returned array of one element, so a manifest with a
  single row came back as that row's *characters*. `return , $rows`.
- bash 5.3 does not apply ANSI-C quoting to a `$'\r'` inside a `${x%…}` that is
  inside an array-element assignment. So CRLF survived the strip, and every
  CRLF-checked-out canonical file read as drift. The CR lives in a variable now.

## Completeness is enforced

Every row in `shared-assets.manifest` must have a file behind it. Do not add a
row without adding the file: `-Write` would die inside `Copy-Item` with a bare
"path not found" and `-Check` would blame the *consumer* for a file that is
actually missing *here* — both readings send the reader to the wrong repo. The
scripts throw a message naming this repo instead, and they throw it only for
assets the consumer actually declared, because an asset nobody takes is nobody's
failure.

`-Write` copies verbatim, so it serves `exact` assets only. On a `body` asset it
refuses and says why. Putting a canonical body under the consumer's own header,
with its knob values kept, is a merge and not a copy. A merge that went quietly
wrong would defeat the gate it was fixing.

## Why a manifest, and not an --ignore list

A consumer declares what it TAKES, in a root `.antfrastructure-shared.manifest`. It
used to be able to declare what it does not take, as an `--ignore` list passed at
the call site, and the two cannot be combined — passing both is a deliberate
exit 2.

The ignore form is gone because it made the gate unusable and therefore unused.
Without a manifest, `sync-shared-config.sh` falls back to its legacy list. It then
grades all five shared config names at the consumer root, taken or not. So every
repo with no C++ saw four MISSING. That is why nobody wired this gate into an
aggregator, and why the shared files then drifted unwatched in every repo at once.

An absent manifest is a FAILURE in the aggregator, not a skip
(`_lint_gates_shared_config` in `linux/scripts/run-lint-gates.sh`, gate `shared-config`).
A skip would leave a gate that is green and compares nothing. The error message spells
out the two lines of a declaration.

The standalone syncer still falls back. Run by hand against a root with no
manifest, `sync-shared-config.sh` loads the legacy list and prints `NOTE  no
consumer manifest; using the legacy -Ignore list.` (`ssc_load_legacy`). So a repo
can be graded before it declares anything, and CI, which calls the aggregator,
still refuses it.

The bash half runs in CI, since no hub Linux image ships pwsh.
`test-shared-config-sync.sh` pins it to the verdicts, exit codes and modes the two
share. Only OmniAccelerANT's `linux-x64.yml` runs the PowerShell half too.
