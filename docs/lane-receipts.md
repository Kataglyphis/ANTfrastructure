<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Lane receipts: a green local run lets GitHub skip an app's build

Your machine has more threads than a GitHub runner. When it is free, it can build and test a pull request first. A
signed receipt then tells GitHub that the lane was green, and GitHub skips it. When your machine is busy, push as
usual and GitHub does the work.

This page covers the long Linux builds of the apps. [Proof receipts](proof-receipts.md) does the same for the hub's own
gates, and owns the signature, the storage and the threat model of both.

## Use it

Once per machine, the owner [makes a signing key](proof-receipts.md#owner-setup). Then, in the app's checkout:

```bash
git merge origin/develop
bash third_party/ANTfrastructure/linux/scripts/prove-lane.sh --push
git push
```

- `prove-lane.sh` runs the jobs of `linux-x64.yml`. Name another workflow file to run that one.
- It stops at once when no receipt could match. That is so without a signing key, with uncommitted files, on a branch
  without the newest `develop`, and on one that changes `.github/`.
- On a busy machine it starts nothing and exits with 75. Busy means a load of half the threads, or less than 16 GB of
  free memory. `--force` runs anyway.
- It runs several jobs at a time, as many as the threads and the memory allow. `--parallel` sets the number.
- `--plan` prints every command and runs nothing.
- A red job shows the end of its log and signs nothing. The full logs are in `~/.cache/kataglyphis/lanes/`.

## What is replayed

`lane_replay.py` reads the app's own workflow files, so a local run cannot drift from GitHub's. It resolves them as
your pull request into `develop` does, and writes one script per job and matrix entry:

- Every step in the image runs with its exact arguments. It sees the variables its `-e` flags name, not the job's.
- Every `run:` step runs too, in the same container.
- Checkout, caches, uploads and reports are left out. They move files between runners.

Each job gets a container of its own and a [fresh copy](shared-script-libraries.md#run-in-ci-imagesh--run-a-command-in-the-ci-image)
of the tracked files, as on a new runner. No old build directory can make it green. Only the compiler cache is kept
between runs.

The tool refuses what it does not know: an unknown action or container flag, a value that only GitHub has, or another
kind of runner. It also refuses a job that waits for the lane and would be skipped with it. So a receipt never
covers a check that did not run.

A workflow of another repository is refused as well, because the app's files do not fix what it does. `OrchestrANT`
builds with the hub's `python-ci-linux.yml` and has no lane receipts yet.

## What GitHub accepts

The [green-tree gate](save-runner-time.md#skip-a-build-that-the-pull-request-proved) looks for a receipt before the lane
starts. It skips the lane only if all of this is true:

- The [conditions for the hub's receipts](proof-receipts.md#what-ci-accepts) hold: your own pull request into
  `develop`, no change under `.github/`, and a valid signature for exactly these files.
- The receipt names this workflow file.
- The image tag still names the image the run used. After an image rebuild, the lane runs again.

In every other case, and when GitHub or the registry does not answer, the lane runs. The gate's summary names the reason.

After the merge, the push to `develop` skips the lane too, since the pull request's run was green. The nightly run and
a release never read a receipt. So a fault that only a runner shows is found within a day.

## Add it to an app

1. Move the `third_party/ANTfrastructure` submodule to a hub with `prove-lane.sh`.
2. Let the gate start on your pull requests:

   ```yaml
   green-tree:
     if: >-
       (github.event_name == 'push' && github.ref == 'refs/heads/develop')
       || (github.event_name == 'pull_request' && github.actor == github.repository_owner)
   ```

3. Check that `prove-lane.sh --plan` prints every step you expect.

Your pull requests wait about half a minute for the gate, with a receipt or without. Those of Renovate do not.

## Tests

`test-lane-replay.sh` holds what is taken from a workflow file and what is refused, `test-prove-lane.sh` when a run
starts and signs, and `test-lane-receipt.sh` each case that GitHub must not skip. Not covered: a real container, GitHub's
API and the registry.
