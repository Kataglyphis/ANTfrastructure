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
