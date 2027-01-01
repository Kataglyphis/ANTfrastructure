<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Test tiers and change-impact selection

A change runs only the script suites it can break, and the nightly run on `develop` runs them
all. `linux/scripts/test_impact.py` is the one selector. Each suite declares what its text
cannot show, and a `test-deps` preflight gate holds those declarations. This page owns the
selector, the declarations, the two suite tiers, where each tier runs and how a consumer runs
its own suites.

## Run a selection by hand

```bash
python3 linux/scripts/test_impact.py select --range origin/develop...HEAD --tier unit --explain
RUN_TESTS_RANGE=origin/develop...HEAD RUN_TESTS_TIER=unit bash linux/scripts/tests/run-tests.sh
```

`select` prints one suite name per line. Its last stderr line names the reason: the
changed paths that picked the suites, or why it picked every suite. `--range` repeats, and the
selection is the union. `--stdin` reads changed paths instead of a range.

`run-tests.sh` takes three knobs:

| Knob | Effect |
|---|---|
| `RUN_TESTS_RANGE` | Space-separated git ranges. Only the suites the selector prints run. |
| `RUN_TESTS_TIER` | `unit`, `integration` or `all` (the default). Any other value exits 2. |
| `RUN_TESTS_SHARD` | `K/N`: one of N [shares](#shares-for-parallel-jobs) of the selection. Any other form exits 2. |

The runner strips a trailing CR from each selected name: Windows python writes CRLF into the pipe,
and an unstripped CR matches no suite basename — every line but the last (command substitution
strips the final CR with the newline), so a CRLF selection silently ran one arbitrary suite.

No knob is set by default, so `make preflight` still runs every suite.

## Shares for parallel jobs

The suites take most of a preflight on a four-core runner. The `script-tests` jobs of `linux-x64.yml`
therefore run them beside the `preflight` job, which runs every other gate. `RUN_TESTS_SHARD=K/N` takes
every Nth selected suite in name order, starting with the Kth, K from 0. The N shares hold each selected
suite exactly once.

A pull request can select fewer suites than there are shares. A share left empty says so and passes. A
selection that matches no suite at all still fails, in every share.

## A consumer's script suites

`run-tests.sh --root <repo>` runs a consumer's script suites like the hub's own: side by side, each with its own
`TMPDIR`, git config and time limit. The consumer's `scripts/linux/pre-push-checks.sh` needs only this:

```bash
#!/usr/bin/env bash
# This repository's script suites, run by the hub's push hook and by the lint workflow.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
exec bash third_party/ANTfrastructure/linux/scripts/tests/run-tests.sh --root "$PWD" "$@"
```

The push hook runs that file. With `script-suites: true`, the reusable `lint-gates.yml` runs it with `--lane`. On Git Bash
the run moves into the CI image when the consumer has `scripts/linux/run-in-container.sh`.

A suite is any tracked `test-*.sh`, `test-*.py` or `test_*.py` in a `tests/` folder below `scripts/`. A new one needs no
entry anywhere. A Python suite starts its tests in a `__main__` block, or the run fails: without one, the file would pass
and run none. A marker in the first 15 lines changes where a suite runs:

| Marker | Effect |
| --- | --- |
| `# suite-runner: <file>` | Another lane runs it. That file must name the suite. |
| `# suite-lane-only: <what it needs>` | Only a run with `--lane` starts it. |

`RUN_TESTS_ONLY="test-a.sh"` runs the named suites. `RUN_TESTS_JOBS` sets how many run at once.

## How the selector picks

It reads the tracked tree with `git ls-files` and builds one graph per suite:

1. A suite reaches every tracked file its code names: a repo path, a path from its own
   directory, a distinctive basename, or a directory and name such as `git-hooks/pre-push`.
   Whole-line comments do not count; they name doc pages and history, not inputs.
2. It follows named code files three levels deep. It follows `source`, `.` and
   `source_module` lines and Python imports to the end of the chain, since each link runs.
3. A non-code file counts when the suite, or a file the suite names directly, names it.
4. A fixture directory a suite names stands for every file in it.

A change then selects:

- every suite that reaches a changed path;
- every suite whose `# test-deps:` glob matches a changed path;
- every suite with `# test-scope: tree`.

### When it runs every suite

The selector fails open. Any doubt runs every suite:

| Cause | Reason line |
|---|---|
| A core file changed: the harness, `run-tests.sh`, `linux/scripts/lib/`, `lib-ordered-jobs.sh`, `versions.env`, `tool-pins.env`, `.gitmodules` or the selector | `ALL: core file changed` |
| A changed file that 30% or more of the suites reach | `ALL: core file changed` |
| A changed path no suite reaches and no declaration matches | `ALL: no suite reaches` |
| An empty diff | `ALL: no changed paths` |
| A failed `git diff`, an unreadable tree or another selector error | `ALL: the selector failed` |

Markdown pages, `docs/*.rst`, `logs/` and images are not unknown when no suite reaches
them: the preflight doc gates read them, and the selector narrows only the `script-tests`
slug. A deleted file reaches no suite, so a deletion runs everything.

`run-tests.sh` passes `RUN_TESTS_TIER` to the selector, so the summary line names the tier
that runs, and a unit run lists the suites it leaves to the nightly integration job. It adds its
own fallback: when the selector exits non-zero or prints nothing, it runs every suite of the
tier and says so.

### What it does not cover

- A dependency no file names: an environment variable set in one script and read in
  another, a generated file, or a path built at run time.
- A suite that reads a file through a glob it did not declare.
- Flakes. A suite that fails on load or leaves files in `TMPDIR` fails whether or not it
  was selected.

The nightly full run catches each of these within a day. A red there files a `develop-red`
issue and nothing else; a person adds the missing declaration
([A red develop opens an issue](github-cli-pipeline-monitoring.md#a-red-develop-opens-an-issue)).

## Declaring what a suite reads

Three marker lines, each alone on its line at column 0 of the suite:

| Marker | Meaning |
|---|---|
| `# test-deps: <glob>...` | The suite also reads these paths. A glob is `fnmatch`, so `*` crosses `/`. |
| `# test-scope: tree` | The suite reads the whole tree, so every selection includes it. |
| `# test-scope: fixtures` | The suite walks only a tree it builds itself, so the walk is no input. |
| `# test-tier: integration` | The suite needs a real browser, a container engine or Gradle. |

The `test-deps` preflight slug (`test_impact.py check`) fails when:

- a suite walks the tree (`git ls-files`, `os.walk`, `rglob`, `glob.glob`, `find` from the
  repo root) outside a comment and declares neither `test-deps` nor a `test-scope`;
- a `test-deps` glob matches no tracked file;
- a `test-scope` or `test-tier` value is unknown;
- a suite calls `t_skip_unless_chrome`, Chrome's `findChrome()` or `command -v` on a
  container engine without `# test-tier: integration`.

It does not prove a declaration complete. A suite that reads a glob of shell files through a
variable, `"${DIR}"/*.sh`, matches no walk pattern; its declaration was written from a trace.

### How the declarations were found

Each suite ran once under `strace -f -y -e trace=openat,execve`. Every tracked file it opened
that the graph did not reach became a declaration: a glob where it read a directory, the
tree scope where it read most of the repository. To check a new suite the same way:

```bash
strace -f -qq -y -e trace=openat,execve -o /tmp/t.strace bash linux/scripts/tests/test-x.sh
grep -oE '= [0-9]+<[^>]+>' /tmp/t.strace | sed -E 's/^= [0-9]+<//; s/>$//' | sort -u
```

## Tiers

A suite is `unit` unless it carries `# test-tier: integration`, so the two tiers split the
suites with no overlap and no gap. Integration suites need a real Chrome (the live-site,
docs-sidebar, ORT Web loader and WebGPU read-back checks), a real container engine
(`run-in-ci-image.sh`'s memory cap) or Gradle (an app's Android SDK versions). Under load the
DevTools waits time out, so they run apart from the unit suites.

## Where each tier runs

| Where | Unit suites | Integration suites |
|---|---|---|
| The pre-push hook | Those the push can break, over the ranges the mutation gate grades | None |
| A pull request `pr_risk.py` calls safe (T1) | Those the pull request can break, over `origin/<base>...HEAD` | None |
| A risky pull request, or one `pr_risk.py` cannot read | Every suite | Every suite |
| The nightly run on `develop`, and a dispatch | Every suite, in `script-tests` | Every suite, in the `integration` job |
| `make preflight` | Every suite | Every suite |

[`preflight-ci.sh`](../linux/scripts/preflight-ci.sh) makes the choice in CI; only an exit
code 1 from `pr_risk.py classify`, "not risky", narrows a run. The `integration` job of
`linux-x64.yml` never runs on a pull request. Its red, like any nightly job's, opens the
`develop-red` issue and waits for a person
([A red develop opens an issue](github-cli-pipeline-monitoring.md#a-red-develop-opens-an-issue)).
It also holds the nightly docs publish, which needs the whole Linux lane.

This does not cover a suite that turns red on a pull request's merge commit only through
`develop`: the selection reads the pull request's own diff. The nightly run catches it.

## Suites red on a host

A suite fails on a Linux host that lacks its tool. The integration suites need Chrome, a
container engine, and Gradle with a JDK. `make preflight` runs them all, so its host needs
these too.

CI runs the suites on an x86-64 runner. Another host can lack a tool they need. In a clone
that sets `git config kataglyphis.imageRunner "<command> --"`, the pre-push hook runs the
suites that are red on the host again through that command, and that run decides.

[`rerun-host-red.sh`](../linux/scripts/tests/rerun-host-red.sh) is what it runs:

- The image starts as root, so the script switches to the checkout's owner, or to the
  image's own user where a rootless engine hides it. As root, a read-only fixture is writable.
- A suite whose only failures read `prerequisite missing:` is named and left to CI. Any
  other failure stops the push, and so does a suite that ends without a verdict.

A suite must not depend on what the image holds: its `/opt/scripts`, its exported
variables, its `cc` wrapper. Point such a path or variable at the fixture in the suite.
