<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# The chain autopilot's pinned run

The [autopilot](linux-cross-builds.md#the-chain-autopilot) builds develop's tip, so every merge
restarts the rotation. The 3-arch index moves only when all three arches are green at one
commit, and riscv64 is emulated and takes many hours. A pinned run lets develop keep moving.

## Run one commit

```bash
bash linux/scripts/chain-autopilot.sh run --sha <full-sha> --arches amd64,arm64,riscv64 --dry-run
bash linux/scripts/run-user-unit.sh --unit chain-autopilot --max 30d --dir "$PWD" -- \
  bash linux/scripts/chain-autopilot.sh run --sha <full-sha>
```

- The pin is a full 40-hex commit reachable from `origin/develop`. A short sha, a branch name or
  a commit off develop is refused before anything builds.
- Each worktree checks out the pin. An arch with an attempt or a published wrapper at the pin is
  skipped.
- Each green wrapper is published as in the unpinned loop. The last publish tries the index
  through every gate of the manifest lane, never with `--force`.
- The loop ends once every arch of `--arches` is published and no publish still runs. A red pair
  keeps it waiting for `retry` or `stop`; it never moves to a newer tip.
- `--dry-run` lists each arch as build or skip, with its chain command.

## Nothing moves `:latest` backwards

Three checks read `org.opencontainers.image.revision` from every child of the published index:

- the pinned run, before its first build;
- the loop, before it starts a publish unit, since that unit runs the pinned commit's own script;
- the publish, right before its push.

Each refuses a commit that is an ancestor of a published revision. It also refuses an index it
cannot read and a revision it cannot order against the pin. No published index means nothing to
protect. The manifest lane itself has no such check, so a hand-run `--manifest-only` is not
covered.
