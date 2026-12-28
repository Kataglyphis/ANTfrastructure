<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Lane badges

Publish [lane](glossary.md#lane) results as Shields endpoint files on a Pages branch. The composite action writes
local files. The reusable workflow commits and pushes them on the caller's default branch.

## Publish from a badges job

Call the reusable workflow from the job that needs the request and every lane. Its only permission is
`contents: write`. Pass no secrets:

```yaml
badges:
  needs: [request, linux-arm64, windows-x64]
  if: ${{ always() && needs.request.result == 'success' }}
  permissions:
    contents: write
  uses: Kataglyphis/ANTfrastructure/.github/workflows/publish-lane-badges.yml@develop
  with:
    labels: |
      {
        "linux-arm64": "Linux arm64",
        "windows-x64": "Windows x64"
      }
    results: ${{ toJSON(needs) }}
```

`labels` maps each lane ID to its nonempty display label. `results` is the calling job's `toJSON(needs)`. Every
labeled lane needs a string `result` in its job entry. Other jobs are ignored.

Lane IDs start with a letter or digit. They otherwise use letters, digits, dots, underscores or dashes. Invalid
JSON, unsafe IDs, missing results and unknown results exit 2 before any write.

The publish job runs only when the caller's ref names its repository's default branch. Other refs skip it. The
called workflow has no other permission grant. It checks out no source tree and persists credentials only in the
Pages checkout.

`pages-branch` defaults to `gh-pages`. One concurrency group per repository and branch serializes pushes without
cancelling them.

## Write endpoints directly

Use `Kataglyphis/ANTfrastructure/.github/actions/publish-lane-badges@develop` beside an existing Pages checkout.
It needs no token. `labels` and `results` have the same shape as above. `pages-dir` defaults to `pages`. The
`written` output counts endpoint files written, excluding skipped lanes.

## Result mapping

Every endpoint contains only `schemaVersion: 1`, `label`, `message` and `color`. Every file from one run uses the
same UTC date.

| Result | Message | Color |
| --- | --- | --- |
| `success` | `passed <date>` | `brightgreen` |
| `failure` | `failed <date>` | `red` |
| `cancelled` | `failed <date>` | `red` |
| `skipped` | no write | unchanged |

A skipped lane's previous endpoint stays byte-for-byte intact. A missing endpoint stays absent. When every lane is
skipped, `written` is zero and the workflow exits before Git commits or pushes. Unchanged endpoints also produce no
commit.

## Checks and limits

Run `bash linux/scripts/tests/test-publish-lane-badges.sh`. The hosted `publish-lane-badges` job in
`actions-selftest.yml` exercises the composite action. These checks do not prove a live Pages push or GitHub's own
`needs` and default-branch contexts.
