#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""The push-scope and concurrency workflow conventions, over verify_workflow_conventions.py's parsed documents.

See docs/ci-build-triggers.md#the-tiers
Not covered: whether a branch filter, a group or a cancel-in-progress expression is the right one, and
pull_request_target or merge_group triggers.
"""
from __future__ import annotations

from typing import Any

# The filters that keep a push off feature branches, which their pull request already covers.
PUSH_SCOPE_KEYS = ("branches", "branches-ignore", "tags", "tags-ignore")
# The triggers that queue a run per commit, so a superseded one must give its runner back.
QUEUEING_EVENTS = ("push", "pull_request")
PINS_LANE = "Kataglyphis/ANTfrastructure/.github/workflows/submodule-pins.yml@"
KEEP_DEFAULT_BRANCH = "${{ github.ref != format('refs/heads/{0}', github.event.repository.default_branch) }}"
Finding = tuple[str, str, str, int, str]


def triggers(doc: dict[str, Any]) -> dict[str, tuple[Any, int]]:
    """`on:` as {event: (config, line)}, whether written as a scalar, a sequence or a mapping."""
    on, num = doc.get("on", (None, 0))
    if isinstance(on, str):
        return {on: (None, num)}
    if isinstance(on, list):
        return {event: (None, num) for event in on if isinstance(event, str)}
    return on if isinstance(on, dict) else {}


def check_push_scope(rel: str, doc: dict[str, Any]) -> list[Finding]:
    found = triggers(doc)
    if "push" not in found:
        return []
    push, num = found["push"]
    if isinstance(push, dict) and any(key in push for key in PUSH_SCOPE_KEYS):
        return []
    return [(rel, "push-scope", "push", num,
             ("`on: push` has no branches or tags filter, so every feature-branch push runs it beside its "
              "pull request; restrict it to `branches: [main, develop]`"))]


def check_concurrency(rel: str, doc: dict[str, Any]) -> list[Finding]:
    return _missing_group(rel, doc) + _cancelled_pins(rel, doc)


def _cancel_line(node: dict[str, Any]) -> int:
    """The line where a workflow or job sets a literal `cancel-in-progress: true`, else 0."""
    block = node.get("concurrency", (None, 0))[0]
    flag, num = block.get("cancel-in-progress", (None, 0)) if isinstance(block, dict) else (None, 0)
    return num if str(flag).lower() == "true" else 0


def _cancelled_pins(rel: str, doc: dict[str, Any]) -> list[Finding]:
    """The callers of the pin check whose newer run stops the one on the default branch."""
    jobs = doc.get("jobs", (None, 0))[0]
    if set(triggers(doc)) <= {"pull_request"} or not isinstance(jobs, dict):
        return []
    callers = [job for job, _num in jobs.values()
               if isinstance(job, dict) and str(job.get("uses", (None, 0))[0]).startswith(PINS_LANE)]
    lines = {_cancel_line(doc) or _cancel_line(job) for job in callers} - {0}
    return [(rel, "concurrency", "cancel-in-progress", num,
             ("this caller of submodule-pins.yml stops its running check on the default branch; use "
              f"`cancel-in-progress: {KEEP_DEFAULT_BRANCH}`, see docs/ci-build-triggers.md#the-tiers"))
            for num in sorted(lines)]


def _missing_group(rel: str, doc: dict[str, Any]) -> list[Finding]:
    found = triggers(doc)
    if "concurrency" in doc or not any(event in found for event in QUEUEING_EVENTS):
        return []
    block = doc.get("jobs", (None, 0))[0]
    jobs = list(block.values()) if isinstance(block, dict) else []
    if jobs and all(isinstance(job, dict) and "concurrency" in job for job, _num in jobs):
        return []
    return [(rel, "concurrency", "-", doc.get("on", (None, 0))[1],
             ("a push or pull_request workflow has no top-level `concurrency:`, so a superseded run keeps "
              "its runner; see docs/ci-build-triggers.md#the-tiers"))]
