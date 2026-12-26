#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""What a `uses:` or a checkout may point at: a commit for other people's code, develop for the hub's own.

See docs/consumer-workflow-refs.md#what-the-fleet-has-decided
Not covered: what a pinned commit contains.
"""
from __future__ import annotations

import re

SHA_REF = re.compile(r"^[^@\s]+@[0-9a-f]{40}$")
DOCKER_REF = re.compile(r"^docker://[^@\s]+@sha256:[0-9a-f]{64}$")
# GitHub reads owner and repository without regard to case.
HUB_REF = re.compile(r"^Kataglyphis/ANTfrastructure(?=[/@]|$)", re.IGNORECASE)


def sha_pin_fault(uses: str) -> str:
    """Why this ref needs a commit SHA, or nothing; hub refs are hub_ref_fault's."""
    if uses.startswith("./") or HUB_REF.match(uses):
        return ""
    if (DOCKER_REF if uses.startswith("docker://") else SHA_REF).match(uses):
        return ""
    return f"`uses: {uses}` is not pinned to a 40-hex commit SHA; a moved tag runs code nobody reviewed"


def hub_checkout_fault(uses: str, given: dict[str, str]) -> str:
    """Why this checkout of the hub takes a wrong ref, or nothing; what an expression becomes is not known here."""
    if not uses.casefold().startswith("actions/checkout@") or not HUB_REF.fullmatch(given.get("repository", "")):
        return ""
    ref = given.get("ref", "")
    if ref.removeprefix("refs/heads/") == "develop" or "${{" in ref:
        return ""
    return f"a checkout of the hub at {ref or 'its default branch'} misses every later fix; write `ref: develop`"


def hub_ref_fault(uses: str) -> str:
    """Why this hub ref is wrong, or nothing; a path into the submodule carries no ref."""
    if not HUB_REF.match(uses) or uses.partition("@")[2] == "develop":
        return ""
    return (f"`uses: {uses}` does not call the hub at develop, so no later fix of the hub reaches it; write "
            f"{uses.partition('@')[0]}@develop, or a ./ path into the submodule")
