# 2026-12-31 — A green local run lets GitHub skip an app's build

- `prove-lane.sh` replays the pull request jobs of an app's `linux-x64.yml` in the CI image and signs a receipt. It reads
  the commands from the workflow files, gives each job a fresh copy, and starts nothing on a busy machine.
- `green-tree-gate.yml` accepts that receipt on the owner's own pull request, for the same files, workflow file and image.
  Each app has to let the gate start on pull requests first ([lane receipts](../docs/lane-receipts.md#add-it-to-an-app)).
- `run-in-ci-image.sh --fresh-copy` copies the tracked files only and copies nothing back.
- The receipts of 2026-12-16 were never used: no signing key is registered on the account yet.
