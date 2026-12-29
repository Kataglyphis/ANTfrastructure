"""A push or pull request's mutation scope: the entries its committed ranges touch, or the whole manifest when it cannot tell.

Selection is deterministic from the diff, never a sample: an entry is in scope when the range changes its target, a file
its test command names, or its recipe. CI fails open to the whole manifest on a core file and on a failed selection. A path
that selects no entry and is neither prose nor an unread member of UNREAD is named, and the nightly full run proves the rest. Unread is proved per path against
every recipe's target, test command and named suite, so a recipe that starts reading a member makes it unknown again. Does NOT cover a suite that reads a changed file its command does not name
when another entry names that file: the range selects that entry only, and the nightly full run proves the rest.
See docs/mutation-gate.md#the-pull-request-check
"""
from __future__ import annotations

import fnmatch
import hashlib
import os
import posixpath
import re
import shlex
import sys
from collections.abc import Callable, Mapping, Sequence
from dataclasses import dataclass, field
from typing import Generic, TypeVar

from mutation_push import (
    LANE_SUITES,
    changed_files,
    in_manifest,
    lane_suites,
    range_changes,
    touches,
)

E = TypeVar("E", bound=Mapping[str, object])
# The runner and the shared harnesses: a change here can move every entry's verdict.
CORE = ("docs/scripts/verify_mutations.py", "docs/scripts/mutation_*.py", "docs/scripts/strict_json.py",
        "linux/scripts/tests/test-harness.sh", "linux/scripts/lib/test-harness.sh")
# Prose, pictures and the shard cost table: no suite's verdict depends on them.
INERT = ("*.md", "docs/*", "logs/*", "*.census", "*.png", "*.svg", "*.jpg", "*.gif", "*.ico")
# Categories whose members select nothing while no recipe reads them; a read member is an unknown path again.
UNREAD = {
    "workflow": (".github/workflows/*", ".github/actions/*"),
    "test fixture": ("*/fixtures/*", "*/testdata/*"),
    "Pester suite": ("windows/scripts/tests/*.Tests.ps1",),
    "compose file": ("*compose.yaml", "*compose.yml", "*compose.*.yaml", "*compose.*.yml"),
}
_TOKEN = re.compile(r"[\w.-]+(?:/[\w.-]+)*")


@dataclass
class Scope(Generic[E]):
    """The entries the range touches, and why CI must prove the whole manifest instead, if it must."""
    entries: list[E] = field(default_factory=list)
    full_reason: str = ""
    unknown: str = ""

    @property
    def full(self) -> bool:
        return bool(self.full_reason)


def is_inert(path: str) -> bool:
    """Prose and pictures; docs/scripts/ holds code and data, so only its pages and the cost table are inert there."""
    if path.startswith("docs/scripts/") and not path.endswith((".md", ".census")):
        return path == "docs/scripts/mutation-costs.json"
    return any(fnmatch.fnmatchcase(path, p) for p in INERT)


def unread_category(path: str) -> str:
    """The UNREAD category a path belongs to, or ''."""
    return next((name for name, globs in UNREAD.items() if any(fnmatch.fnmatchcase(path, g) for g in globs)), "")


def recipe_words(entries: Sequence[E], root: str) -> set[str]:
    """Every path-like word, and each of its trailing parts, in the test commands, the suites they name and the scripts beside those that they name."""
    texts: dict[str, str] = {}
    for test in {str(e["test"]) for e in entries}:
        try:
            words = shlex.split(test)
        except ValueError:
            words = test.split()
        named = [w for w in words if os.path.isfile(os.path.join(root, w))]
        named += [f"{LANE_SUITES}/{n}".replace(os.sep, "/") for n in lane_suites(test)]
        texts[test] = test
        while named:
            rel = named.pop()
            if rel in texts or not os.path.isfile(os.path.join(root, rel)):
                continue
            with open(os.path.join(root, rel), encoding="utf-8", errors="replace") as fh:
                texts[rel] = fh.read()
            # A helper or a Python suite beside it spells the fixtures.
            named += [posixpath.join(posixpath.dirname(rel), t.rsplit("/", 1)[-1])
                      for t in _TOKEN.findall(texts[rel]) if t.endswith((".sh", ".py"))]
    found: set[str] = set()
    for text in texts.values():
        for token in _TOKEN.findall(text):
            parts = token.split("/")
            found.update("/".join(parts[i:]) for i in range(len(parts)))
    return found


def read_by_recipes(path: str, words: set[str]) -> bool:
    """Whether a recipe's command, suite or helper spells the file name, alone or as the end of a longer path."""
    return path.rsplit("/", 1)[-1] in words


def push_scope(entries: Sequence[E], ranges: Sequence[str], root: str, manifest: str) -> Scope[E]:
    """The entries the committed ranges touch; a failed diff raises, as the pre-push hook refuses on it."""
    touched, recipes = range_changes(entries, ranges, root, manifest)
    rel_manifest = os.path.relpath(manifest, root).replace(os.sep, "/")
    reasons: list[str] = []
    unknown: list[str] = []
    words: set[str] | None = None
    for path in sorted(p for p in touched if not in_manifest(p, rel_manifest)):
        if any(fnmatch.fnmatchcase(path, p) for p in CORE):
            reasons.append(f"core file {path}")
            continue
        if is_inert(path) or any(touches(e, (path,)) for e in entries):
            continue
        category = unread_category(path)
        if category:
            words = recipe_words(entries, root) if words is None else words
            if not read_by_recipes(path, words):
                continue
            unknown.append(f"unknown path {path}: a recipe reads this {category}, yet no entry names it")
            continue
        unknown.append(f"unknown path {path}: no entry's target or test command names it")
    chosen = [e for e in entries if e["id"] in recipes or touches(e, touched)]
    return Scope(chosen, "; ".join(reasons), "; ".join(unknown))


def changed_entries(entries: Sequence[E], root: str, base: str) -> list[E]:
    """--changed: the entries the commits since base, the staged files and the edited files touch."""
    touched = changed_files(root, base)
    return [e for e in entries if touches(e, touched)]


def push_entries(entries: Sequence[E], ranges: Sequence[str], root: str, manifest: str, say: Callable[[str], None]) -> list[E]:
    """The hook's selection; it names why CI will prove every entry, and still proves only the selection here."""
    scope = push_scope(entries, ranges, root, manifest)
    if scope.full:
        say(f"  CI proves the whole manifest for this range: {scope.full_reason}")
    if scope.unknown:
        say(f"  The nightly run proves the rest for this range: {scope.unknown}")
    return scope.entries


def ci_scope(entries: Sequence[E], ranges: Sequence[str], root: str, manifest: str) -> Scope[E]:
    """push_scope for CI, where a failed selection proves every entry instead of refusing."""
    try:
        return push_scope(entries, ranges, root, manifest)
    except (ValueError, OSError) as exc:
        return Scope(list(entries), f"selection failed: {exc}")


def selection_digest(entries: Sequence[E]) -> str:
    """The SHA-256 of the sorted ids a --push-range run proves; a proof receipt binds its run to it."""
    return hashlib.sha256("\n".join(sorted(str(e["id"]) for e in entries)).encode()).hexdigest()


def print_scope(entries: Sequence[E], ranges: Sequence[str] | None, root: str, manifest: str) -> int:
    """GITHUB_OUTPUT lines for the pull request check: the scope, how many entries it proves, and why."""
    if not ranges:
        sys.stderr.write("ERROR: --print-scope needs --push-range\n")
        return 2
    scope = ci_scope(entries, ranges, root, manifest)
    print(f"scope={'full' if scope.full else 'selected'}")
    print(f"selected={len(entries) if scope.full else len(scope.entries)}")
    print(f"reason={scope.full_reason or scope.unknown or 'every changed path maps to its entries'}")
    print(f"selection_sha256={selection_digest(scope.entries)}")
    return 0
