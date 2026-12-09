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
`linux/scripts/tests/test-*.sh` suite, a `mutations.json` entry that proves the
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


Three waves in a row shipped prose quoting a manifest count that the next wave
invalidated — `180 entries` outlived 180 by two rebuilds of this page, in four
places at once. Re-typing the digit is what failed; the fix is the same one
`tests/test-preflight-slugs.sh` already applies to the slug count.

`linux/scripts/tests/test-doc-numbers.sh` measures the truth from
`docs/scripts/mutations.json`, from `_FAST_SLUGS` in the pre-commit hook, and from
`verify_dead_functions.py --census` run through its own CLI, and
fails when this page, `cross-build-verification.md` or `AGENTS.md` disagrees.
`bash linux/scripts/tests/test-doc-numbers.sh --update` rewrites the digits in
place, so tracking a new wave is one command rather than a hunt.

Two spellings are load-bearing, because they are what the gate finds:

| in prose | pinned against |
| --- | --- |
| `**<n> entries** over **<m> distinct test commands**` — [the mutation gate](mutation-gate.md), exactly once | the manifest's length and its distinct `test` commands |
| ``<n> … (`<prefix>.*`)`` — any of the three pages | how many ids carry that prefix |
| `the <n> fast slugs` / `the <n> cheap whole-tree slugs`, and ``` `_FAST_SLUGS` (`:<a>-<b>`) ``` | the hook's own list and the lines it spans; they are quoted on [gate operations](gate-operations.md) |
| `<n> definitions qualify`, `**<n>** rows remain`, `reports **<n>** rows today`, `the arm reaches **<n>** of them today`, `the reachability tier reports <n>` — [size and complexity](size-and-complexity-gates.md), each exactly once | the four counts in the `--census` header line |

A count of the whole manifest has ONE owner, the first row above; the other two
pages say "every entry" and the gate fails if a bare `all <n> entries` comes
back. The dead-function census joined the table on 2026-09-05, for the same reason
the others did: its three figures were re-typed prose and had drifted by 11
functions and 8 rows. Two numbers remain unpinnable and are written as what they
are: a wall clock moves with the machine, and a per-gate offender census belongs to
its allow file. Those carry the date they were measured, or no digit at all — a
figure a reader cannot trust is worse than a sentence without one.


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
