<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Quick tests for every change, all tests every night

This is an owner rule for every repository of the family.

| Tests | Run on | Contain |
| --- | --- | --- |
| Quick | a pull request and a push to `develop` | every fast test, and a few slow ones that catch the worst faults |
| Full | the nightly run, a release and a run by hand | every test |

No test may be missing from the full tests. An error that only a slow test finds shows up the next morning, and never
reaches a release.

## The list

A repository names its slow tests in `scripts/nightly-tests.txt`. Without that file the quick tests are all tests.

```text
# Path tracing on the processor.
GoldenRender.AddedModelAppearsInPathTracing        # 417 s
keep GoldenRender.PathTracingPassesTheWhiteFurnaceTest  # 285 s: the one check of the light's energy
```

- A name alone runs only in the full tests.
- `keep` marks a slow test that stays in the quick ones. Say why.
- A test belongs on the list when it takes over 30 seconds on a CI runner.
- Put the seconds first in the comment, as in `# 417 s`. The shares below and the start order of `ctest` go by them.

| Runner | A name looks like |
| --- | --- |
| ctest | `Suite.Test` |
| cargo | `module::test`, as `cargo test` prints it |
| pytest | `tests/unit/test_x.py::test_y` |

## Choose the tests

Set `TEST_TIER` to `quick` or `full`. Without it every test runs. The hub's runners read it: `ctest-run.sh`,
`cargo_test.sh` and `ci_tests.sh`. The reusable `python-ci-linux.yml` has the input `test-tier`.

```yaml
env:
  TEST_TIER: ${{ (github.event_name == 'pull_request' || (github.event_name == 'push' && github.ref != 'refs/heads/main')) && 'quick' || 'full' }}
```

A container sees the variable only if the step hands it on, with `-e TEST_TIER`.

## How many tests run at once

A runner has 4 cores, your machine may have 32. So the script that runs the tests picks the number, not the workflow file.
`ctest-run.sh --jobs auto` runs as many tests as the cores and the free memory allow, also under a container's limits. A
wrapper turns it on for all its callers:

```bash
CTEST_RUN_DEFAULT_JOBS=auto
CTEST_RUN_TEST_THREADS=2   # threads one test keeps busy; 1 without it
CTEST_RUN_TEST_MB=3000     # the most memory one test takes; 2000 without it
```

A number instead of `auto`, or a `-j` after `--`, still wins. Without any of them `ctest` runs the tests one after another.

## Share the tests between jobs

Several jobs can each run a share of the same tests, so a change waits only for the longest share:

```bash
run-ctest.sh --share 1/2   # the other job runs --share 2/2
```

- Listed tests are spread so that every share takes equally long. The other tests go round in turn.
- Every test runs in exactly one share, behind the same filters. A share without a test fails.
- With `--jobs`, a fresh build tree starts its slowest tests first, so none of them is left running alone at the end.

## Keep the list right

```bash
python3 -I third_party/ANTfrastructure/linux/scripts/test_tier.py check
python3 -I third_party/ANTfrastructure/linux/scripts/test_tier.py slow build/junit.xml
```

`check` fails when no source has a listed test, for example after a new name. The quick tests make this check too. `slow`
prints the slow tests of a JUnit report that the list does not have.
