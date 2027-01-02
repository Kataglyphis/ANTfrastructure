<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Save runner time

All repositories share one limit of parallel jobs. So a job that proves nothing new makes every other one wait.

## Bundle small changes

- Put small changes of one repository into one pull request.
- Test on your machine first, then push once. A [lane receipt](lane-receipts.md) then lets GitHub skip the build. Push again only to fix a failure or when the change is ready.
- When a bundle holds a whole smaller pull request, cancel the waiting runs of the smaller one.

## Skip a build that the pull request proved

A merge into an unmoved `develop` holds exactly the files that the pull request tested. The hub's
[`green-tree-gate.yml`](../.github/workflows/green-tree-gate.yml) finds that out for a push to `develop`. Its output
`run` is `false` only if all of this is true:

- the push is the merge of one pull request
- the merge and the pull request's last commit have the same files
- the newest run of the same workflow file for that commit was green; cancelled runs do not count

In every other case, and when GitHub does not answer, `run` is `true`. The nightly run and a release always build.
On a pull request the gate looks for a [lane receipt](lane-receipts.md#what-github-accepts) instead.

```yaml
green-tree:
  if: github.event_name == 'push' && github.ref == 'refs/heads/develop'
  permissions:
    contents: read
    actions: read
  uses: Kataglyphis/ANTfrastructure/.github/workflows/green-tree-gate.yml@develop

build:
  needs: green-tree
  if: ${{ !cancelled() && needs.green-tree.outputs.run != 'false' }}
```

The gate has an `if:` of its own, so a pull request does not wait for a runner that has nothing to decide. GitHub then
also skips every job that comes after `build`, unless its `if:` says otherwise:

```yaml
package-check:
  needs: build
  if: ${{ !cancelled() && needs.build.result == 'success' }}
```

Use the gate for long builds. A check of a few seconds costs as much as the gate.

## Keep a pull request's lane short

Make a lane shorter without taking a check out. Look at these points in this order:

1. **Read the cache hits.** Each step of a lane prints them. A lane that suddenly takes twice as long has lost its cache
   in most cases.
2. **Let nothing wait for a step that it does not read.** Give such steps a job of their own, which runs beside the others. A new job
   spends about six minutes on the image and the checkout, so move only what takes longer.
3. **Divide tests by time, not by number.** [`--share`](quick-and-full-tests.md#share-the-tests-between-jobs) does that for
   ctest.
4. **Move a slow test to the night** only if a faster one finds the same fault
   ([quick and full tests](quick-and-full-tests.md)).

An unsteady test costs a whole round each time. Repair it in the next change.

### Share the cache between the jobs

- Each job that compiles has a cache key of its own. Two jobs with one key overwrite each other.
- Set the size above what one cold run of the job writes. Below that, each run throws out what the next one needs, and
  nothing hits.
- All caches of a repository share 10 GB, and GitHub deletes the one that was not read for the longest time. So give the pull
  request's jobs their room first. A job that runs only at night may compile without a cache.
