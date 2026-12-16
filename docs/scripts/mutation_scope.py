"""A push or pull request's mutation scope: the entries its committed ranges touch, or the whole manifest when it cannot tell.

Selection is deterministic from the diff, never a sample: an entry is in scope when the range changes its target, a file
its test command names, or its recipe. CI fails open to the whole manifest on a core file, on a path that selects no entry
and is not prose, and on a failed selection. Does NOT cover a suite that reads a changed file its command does not name
when another entry names that file: the range selects that entry only, and the nightly full run proves the rest.
See docs/mutation-gate.md#the-pull-request-check
"""
from __future__ import annotations

import fnmatch
import os
import sys
from collections.abc import Callable, Mapping, Sequence
from dataclasses import dataclass, field
from typing import Generic, TypeVar

from mutation_push import changed_files, range_changes, touches

E = TypeVar("E", bound=Mapping[str, object])
# The runner and the shared harnesses: a change here can move every entry's verdict.
CORE = ("docs/scripts/verify_mutations.py", "docs/scripts/mutation_*.py", "docs/scripts/strict_json.py",
        "linux/scripts/tests/test-harness.sh", "linux/scripts/lib/test-harness.sh")
# Prose, pictures and the shard cost table: no suite's verdict depends on them.
INERT = ("*.md", "docs/*", "logs/*", "*.census", "*.png", "*.svg", "*.jpg", "*.gif", "*.ico")


@dataclass
class Scope(Generic[E]):
    """The entries the range touches, and why CI must prove the whole manifest instead, if it must."""
    entries: list[E] = field(default_factory=list)
    full_reason: str = ""

    @property
    def full(self) -> bool:
        return bool(self.full_reason)


def is_inert(path: str) -> bool:
    """Prose and pictures; docs/scripts/ holds code and data, so only its pages and the cost table are inert there."""
    if path.startswith("docs/scripts/") and not path.endswith((".md", ".census")):
        return path == "docs/scripts/mutation-costs.json"
    return any(fnmatch.fnmatchcase(path, p) for p in INERT)


def push_scope(entries: Sequence[E], ranges: Sequence[str], root: str, manifest: str) -> Scope[E]:
    """The entries the committed ranges touch; a failed diff raises, as the pre-push hook refuses on it."""
    touched, recipes = range_changes(entries, ranges, root, manifest)
    rel_manifest = os.path.relpath(manifest, root).replace(os.sep, "/")
    reasons: list[str] = []
    for path in sorted(touched - {rel_manifest}):
        if any(fnmatch.fnmatchcase(path, p) for p in CORE):
            reasons.append(f"core file {path}")
        elif not is_inert(path) and not any(touches(e, (path,)) for e in entries):
            reasons.append(f"unknown path {path}: no entry's target or test command names it")
    chosen = [e for e in entries if e["id"] in recipes or touches(e, touched)]
    return Scope(chosen, "; ".join(reasons))


def changed_entries(entries: Sequence[E], root: str, base: str) -> list[E]:
    """--changed: the entries the commits since base, the staged files and the edited files touch."""
    touched = changed_files(root, base)
    return [e for e in entries if touches(e, touched)]


def push_entries(entries: Sequence[E], ranges: Sequence[str], root: str, manifest: str, say: Callable[[str], None]) -> list[E]:
    """The hook's selection; it names why CI will prove every entry, and still proves only the selection here."""
    scope = push_scope(entries, ranges, root, manifest)
    if scope.full:
        say(f"  CI proves the whole manifest for this range: {scope.full_reason}")
    return scope.entries


def ci_scope(entries: Sequence[E], ranges: Sequence[str], root: str, manifest: str) -> Scope[E]:
    """push_scope for CI, where a failed selection proves every entry instead of refusing."""
    try:
        return push_scope(entries, ranges, root, manifest)
    except (ValueError, OSError) as exc:
        return Scope(list(entries), f"selection failed: {exc}")


def print_scope(entries: Sequence[E], ranges: Sequence[str] | None, root: str, manifest: str) -> int:
    """GITHUB_OUTPUT lines for the pull request check: the scope, how many entries it proves, and why."""
    if not ranges:
        sys.stderr.write("ERROR: --print-scope needs --push-range\n")
        return 2
    scope = ci_scope(entries, ranges, root, manifest)
    print(f"scope={'full' if scope.full else 'selected'}")
    print(f"selected={len(entries) if scope.full else len(scope.entries)}")
    print(f"reason={scope.full_reason or 'every changed path maps to its entries'}")
    return 0
