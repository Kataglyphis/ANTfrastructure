#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""The push-scope and concurrency workflow conventions, over verify_workflow_conventions.py's parsed documents.

See docs/ci-build-triggers.md#the-tiers
Not covered: whether a branch filter or a group is the right one, and pull_request_target or merge_group triggers.
"""
from __future__ import annotations

from typing import Any

# The filters that keep a push off feature branches, which their pull request already covers.
PUSH_SCOPE_KEYS = ("branches", "branches-ignore", "tags", "tags-ignore")
# The triggers that queue a run per commit, so a superseded one must give its runner back.
QUEUEING_EVENTS = ("push", "pull_request")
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
