<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Hub references in consumer workflows

A consumer repository gets its CI from two places. The submodule `third_party/ANTfrastructure` is pinned to the commit the consumer records. The workflow files name the hub's reusable workflows and composite actions with `uses:`. Those references follow `develop`.

## What the fleet has decided

The fleet tracks the hub at `develop`, by owner directive. Write each call as `Kataglyphis/ANTfrastructure/...@develop`. The `hub-ref` convention refuses every other reference to the hub, in every repository and without a switch: a step that is pinned to one commit misses every later fix. A path into the submodule, `./third_party/ANTfrastructure/...`, is allowed. It runs the recorded pin. An `actions/checkout` of the hub must name `develop` too: without a `ref` it takes `main`. A `ref` with an expression is not judged.

Every other third-party `uses:` must pin a commit SHA (`sha-pin`). Both rules are in [gate-history.md](gate-history.md#six-fleet-workflow-conventions-workflow-lint).

## What following develop means

Each job then runs two sources at once.

- The scripts a job calls from `third_party/ANTfrastructure` come from the recorded pin.
- The job bodies that a `uses:` names come from the hub's `develop` at run time.

The two can disagree. Then a consumer's CI runs new job logic with old scripts, or the reverse. A hub push also changes a consumer's CI on its next run, with no commit in the consumer. No gate measures this today. So push a hub change that a consumer workflow depends on before the consumer change.

A consumer's `AGENTS.md` may state the other rule: builds are supported only against the recorded submodule gitlinks. Then the directive and that rule conflict for workflow bodies. This page does not pick a winner.

## What the gates cover

| Question | Gate | Answer today |
| --- | --- | --- |
| Is a third-party `uses:` pinned to a SHA? | sha-pin | yes, enforced by the census |
| Does a `uses:` on the hub, or a checkout of it, point at `develop`? | hub-ref | yes, always armed |
| Does the consumer call every hub quality lane? | consumer lanes | yes |
| Do the job bodies match the recorded pin? | none | not measured |

## What was decided against

- Pinning the hub references to the recorded commit, all of them or only the reusable workflows. The job bodies would then move with a submodule bump, at the cost of one more pull request per bump.
- A check of the drift between the recorded pin and `develop`. An advisory report that lists it per consumer may still come.

The decisions and their dates are in [decisions.md](decisions.md).
