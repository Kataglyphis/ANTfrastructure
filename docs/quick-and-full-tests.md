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

## Keep the list right

```bash
python3 -I third_party/ANTfrastructure/linux/scripts/test_tier.py check
python3 -I third_party/ANTfrastructure/linux/scripts/test_tier.py slow build/junit.xml
```

`check` fails when no source has a listed test, for example after a new name. The quick tests make this check too. `slow`
prints the slow tests of a JUnit report that the list does not have.
