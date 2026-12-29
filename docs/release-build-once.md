# Build a release once

A release candidate is a run of `release.yml` on `develop` that does everything but publish. `main` then publishes its
files in a few minutes and builds nothing.

1. `gh workflow run release.yml --ref develop -f candidate=true` runs every lane. GPU packages wait there for their
   receipts and the owner's approval.
2. The run keeps the finished files in the upload `release-candidate-files`.
3. `git push origin <sha>:main` for exactly that commit. [`release-finished.yml`](../.github/workflows/release-finished.yml)
   finds the green candidate and publishes its bytes.

## What counts

- Only a green, hand-started run of the same `release.yml`, commit and repository on `develop` counts. A merge commit on `main` is another
  commit, so move `main` by fast-forward.
- Without a candidate, or after its upload expired, `main` builds as before.
- When GitHub cannot be read, the run fails. Rerun it.
- A script that is stricter on `main`, for example about a signing certificate, has to be as strict in a candidate.
- `main` skips the lanes, and with them whatever they publish. A lane that calls `build-docs.yml` sets
  `publish-on-dispatch: true`, so the candidate publishes the docs site.
- A site that may go online only with the release is kept as an upload, and a job of its own deploys it from `main`:
  [jotrockenmitlocken](https://github.com/Kataglyphis/jotrockenmitlocken/blob/develop/.github/workflows/release.yml) and
  [OmniAccelerANT](https://github.com/Kataglyphis/OmniAccelerANT/blob/develop/.github/workflows/release.yml) do so. With
  `build-docs.yml`, pass `retention-days`, or the site is gone after a week.
- A job that depends on a lane by name, such as `await-green-jobs`, never finds it on `main` after a candidate.

## Opt in

A repository opts in with one job, one input and one condition per lane:

```yaml
on:
  workflow_dispatch:
    inputs:
      candidate:
        description: Finish the release on develop; main then publishes these files without building again
        type: boolean
        default: false

jobs:
  version:
    if: github.ref == 'refs/heads/main' || inputs.dry-run || inputs.candidate
    # with: candidate: ${{ inputs.candidate == true }} in this call and in the release job's

  finished:
    needs: version
    permissions:
      contents: write
      actions: read
    uses: Kataglyphis/ANTfrastructure/.github/workflows/release-finished.yml@develop
    with:
      name: OxidANT
      version-file: Cargo.toml
      dry-run: ${{ inputs.dry-run == true }}

  linux-x64:
    needs: finished
    if: needs.finished.outputs.run == ''
```

A job after the release, such as winget's, needs `release` and `finished` and runs when one of them published.
