<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Code Quality Tooling

Two audiences share this page. The first half is the C++ formatter and linter
guidance that is true for any Kataglyphis C++ project (the configs live here,
the consumers copy them). The second half is this repository's OWN quality
gates — the scripts under `linux/scripts/verify_*.py`, `docs/scripts/` and
`lint-*.sh` that `preflight.sh` runs, the pre-commit hook runs in its fast tier,
and CI runs in full. Every gate ships as a set: the script, its allowlist, a
`linux/scripts/tests/test-*.sh` suite, a mutation recipe that proves the
suite can fail, a `preflight.sh` slug, and a section below. The table of all
slugs with their proof status is generated, not hand-written — see
`docs/code-quality-gates.md`.

The gate sections below moved to topic pages. Each heading stays here as a pointer, so links still resolve.

## Installer import fixture scope

Moved to [Gate operations](gate-operations.md#installer-import-fixture-scope).

## Git Bash symlink prerequisites

Moved to [Gate operations](gate-operations.md#git-bash-symlink-prerequisites).

## Preserved local proof workflows

Moved to [Gate operations](gate-operations.md#preserved-local-proof-workflows).

## C++ formatters and linters (clang-format, clang-tidy, cmake-format)

Moved to [C++ and Python tooling](cpp-and-python-tooling.md#c-formatters-and-linters-clang-format-clang-tidy-cmake-format).

#### Dart file enumeration

`code_quality_find_dart_files [root]` prints every tracked `*.dart` path
(default root `.`), excluding `build/`, `ExternalLib/`, `third_party/`,
`flutter/` and `rust_builder/`. It is the twin of `Get-ProjectDartFiles`
(`windows/scripts/modules/WindowsFormatting.Common.psm1`) and both return the
same set for a given repo.

That exclusion set has ONE owner: `code_quality_find_tracked_files <root>
<pathspec>...`, which lists tracked files matching any git pathspec and drops
the build output and the vendored trees. `code_quality_find_dart_files` is a
one-line call into it, and so is `_find_pubspecs` in
`05-frameworks/flutter/flutter_checks.sh`. The pubspec gate used to restate the
list and omitted `rust_builder/` — Cargokit's generated `flutter_rust_bridge`
package, which every other gate in this family exempts — so it graded a package
nobody in this fleet writes. A caller that copies the `case` arms instead of
calling this helper drifts the same way.

**One test run, coverage included (2026-10-15).** `flutter_checks.sh --coverage <file>`
makes the gate's own `flutter test` write its lcov there, so a lane with a coverage floor
reads that file instead of running the suite a second time. OmniAccelerANT's native lane
ran it twice, 70 s and then 55 s for the coverage report. It is refused with
`--test-platform chrome`, since `flutter test` collects coverage on the VM only.


## Where the gates run

Moved to [Gate operations](gate-operations.md#where-the-gates-run).

## This repository's own gates

Moved to [Gate operations](gate-operations.md#this-repositorys-own-gates).

## Python that lives in shell heredocs

Moved to [C++ and Python tooling](cpp-and-python-tooling.md#python-that-lives-in-shell-heredocs).

## Proving a gate can go red

Moved to [Gate operations](gate-operations.md#proving-a-gate-can-go-red).

## Python refactor preview

Moved to [C++ and Python tooling](cpp-and-python-tooling.md#python-refactor-preview).

## Python type analysis

Moved to [C++ and Python tooling](cpp-and-python-tooling.md#python-type-analysis).

## Dockerfile lint: hadolint rule selection (`dockerfile-lint`)

Moved to [Shell and container gates](shell-and-container-gates.md#dockerfile-lint-hadolint-rule-selection-dockerfile-lint).

## The allowlist contract

Moved to [Gate operations](gate-operations.md#the-allowlist-contract).

## The mutation gate (`mutations`)

Moved to [The mutation gate](mutation-gate.md#the-mutation-gate-mutations).

## Doc numbers are derived

A page never types a number a gate can measure. It writes a token, and the docs build fills it
in. So no pull request commits a derived digit, and two branches never conflict over one.

| token | value |
| --- | --- |
| `\{derived:mutation-total}`, `\{derived:mutation-distinct}` | the manifest's entries and its distinct `test` commands |
| `{derived:family:<prefix>}` | how many recipe ids carry that prefix |
| `\{derived:fast-slugs}`, `\{derived:fast-span}` | the pre-commit hook's `_FAST_SLUGS` list and the lines it spans |
| `\{derived:staged-shell-span}` | the lines of the hook's staged-shell block |
| `{derived:census:<key>}` | a count in the `verify_dead_functions.py --census` header: `considered`, `isolated`, `masked` or `unlinked` |

`docs/scripts/doc_numbers.py` owns the tokens. `docs/conf.py` calls its `render` on every
page at Sphinx's `source-read`, so the site shows the tree's own numbers.
`doc_numbers.py render <page>` prints a page the same way. A backslash before the brace keeps a
token literal, as in the table above.

`doc_numbers.py check` fails a page that types a digit in one of the spellings these numbers
once had, such as `**<n> entries** over` or ``<n> … (`<prefix>.*`)``. It also fails a token
that names no family or no known number. `test-doc-numbers.sh` runs it over the tree, and
`test-doc-numbers.sh --update` turns each typed number back into its token.

The commit hook checks the staged pages, and the push hook checks the tree. Records keep the
numbers that were true when they were written: the changelogs, the backlog and `decisions.md`
are not checked.

It does not find a number in some other spelling. A wall clock moves
with the machine, and a per-gate offender count belongs to its allow file. Those carry the date
they were measured, or no digit at all.


## Code size — functions and files (`code-size`)

Moved to [Size and complexity gates](size-and-complexity-gates.md#code-size--functions-and-files-code-size).

## Comment size (`comment-size`)

Moved to [Size and complexity gates](size-and-complexity-gates.md#comment-size-comment-size).

## README length (`readme-length`)

Moved to [README and documentation gates](readme-and-docs-gates.md#readme-length-readme-length).

## README badges (`readme-badges`)

Moved to [README and documentation gates](readme-and-docs-gates.md#readme-badges-readme-badges).

## README badge table (`readme_badge_table.py`)

Moved to [README and documentation gates](readme-and-docs-gates.md#readme-badge-table-readme_badge_tablepy).

## Consumer lanes (`consumer-lanes`)

Moved to [Shell and container gates](shell-and-container-gates.md#consumer-lanes-consumer-lanes).

## Pattern limits (`pattern-limits`)

Moved to [Shell and container gates](shell-and-container-gates.md#pattern-limits-pattern-limits).

## AGENTS drift (`agents-drift`)

Moved to [README and documentation gates](readme-and-docs-gates.md#agents-drift-agents-drift).

## Consumer pages against the hub (`doc-dupes --against-hub`)

Moved to [README and documentation gates](readme-and-docs-gates.md#consumer-pages-against-the-hub-doc-dupes---against-hub).

## Doc prose (`doc-prose`)

Moved to [README and documentation gates](readme-and-docs-gates.md#doc-prose-doc-prose).

## Code-to-docs pointers (`doc-links`)

Moved to [README and documentation gates](readme-and-docs-gates.md#code-to-docs-pointers-doc-links). Its gate is `docs/scripts/verify_doc_links.py`.

## Gate proof registry (`gate-registry`)

Moved to [Gate reports and the proof registry](gate-reports.md#gate-proof-registry-gate-registry).

## Python test report integrity

Moved to [Gate reports and the proof registry](gate-reports.md#python-test-report-integrity).

## Generated quality reports

Moved to [Gate reports and the proof registry](gate-reports.md#generated-quality-reports).

## Measurements as JSON

Moved to [Gate reports and the proof registry](gate-reports.md#measurements-as-json).

## quality-report

Moved to [Gate reports and the proof registry](gate-reports.md#quality-report).

## Windows Pester coverage

Moved to [Size and complexity gates](size-and-complexity-gates.md#windows-pester-coverage).

## Windows PowerShell complexity

Moved to [Size and complexity gates](size-and-complexity-gates.md#windows-powershell-complexity).

## Shell complexity (`code-complexity`)

Moved to [Size and complexity gates](size-and-complexity-gates.md#shell-complexity-code-complexity).

## Dead shell functions (`dead-functions`)

Moved to [Size and complexity gates](size-and-complexity-gates.md#dead-shell-functions-dead-functions).

## Stdout-return gate (`stdout-returns`)

Moved to [Shell and container gates](shell-and-container-gates.md#stdout-return-gate-stdout-returns).

## Shellcheck warning ratchet (`shellcheck-warnings`)

Moved to [Shell and container gates](shell-and-container-gates.md#shellcheck-warning-ratchet-shellcheck-warnings).

## Contract tightening 2026-09-03 (`code-dupes`, `env-knobs`)

Moved to [Duplication and knob contracts](duplication-and-knob-contracts.md#contract-tightening-2026-09-03-code-dupes-env-knobs).

## Knob default order (`knob-order`)

Moved to [Shell and container gates](shell-and-container-gates.md#knob-default-order-knob-order).

## Trailing-conditional returns (`trailing-conditional`)

Moved to [Shell and container gates](shell-and-container-gates.md#trailing-conditional-returns-trailing-conditional).

## Nine gates that left the unproven list (2026-09-05)

Moved to [Gate history](gate-history.md#nine-gates-that-left-the-unproven-list-2026-09-05).

## The scan-root contract

Moved to [Gate operations](gate-operations.md#the-scan-root-contract).

## Mutation namespace repairs

Moved to [The mutation gate](mutation-gate.md#mutation-namespace-repairs).

## Test harness and lint invariants

Moved to [Gate operations](gate-operations.md#test-harness-and-lint-invariants).

### ENV instruction ordering (`dockerfile-lint`)

Moved to [Shell and container gates](shell-and-container-gates.md#env-instruction-ordering-dockerfile-lint).
