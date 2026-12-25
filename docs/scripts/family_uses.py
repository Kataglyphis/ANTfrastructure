#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""Write or check the table of who uses which family repository: docs/repository-family.md#who-uses-whom"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

HUB_ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(Path(__file__).resolve().parent), str(HUB_ROOT / "linux" / "scripts")]
import consumer_doc_links
import gate_scope

HUB = "ANTfrastructure"
PAGE = "docs/repository-family.md"
START, END = "<!-- generated:family-uses:start -->", "<!-- generated:family-uses:end -->"
# The rows of the page's own list. The table names no other repository, since a private one must not show up here.
FAMILY = re.compile(r"^\| \[([\w.-]+)\]\(https://github\.com/([\w.-]+/[\w.-]+)\) \|", re.MULTILINE)
SUBMODULE = re.compile(r"^\s*url\s*=\s*https://github\.com/([\w.-]+/[\w.-]+?)(?:\.git)?\s*$", re.MULTILINE)
RELEASE = re.compile(r"https://github\.com/([\w.-]+/[\w.-]+)/releases/download/")


def submodules(root: Path) -> set[str]:
    """OWNER/NAME of the repositories a checkout mounts."""
    path = root / ".gitmodules"
    return set(SUBMODULE.findall(path.read_text(encoding="utf-8"))) if path.is_file() else set()


def locked_releases(root: Path) -> set[str]:
    """OWNER/NAME of the repositories whose release files a tracked lock file of a checkout names."""
    locks = gate_scope.tracked(root, (":(glob)**/*.lock",))
    return {repo for rel in locks for repo in RELEASE.findall((root / rel).read_text(encoding="utf-8", errors="replace"))}


def table(family: dict[str, str], checkouts: dict[str, Path]) -> list[str]:
    absent = [name for name in family if name not in checkouts]
    if absent:
        raise gate_scope.ScopeError(f"{PAGE} lists {', '.join(absent)}, but there is no checkout to read")
    mounted = {name: submodules(checkouts[name]) for name in family}
    fetched = {name: locked_releases(checkouts[name]) for name in family}

    def users(uses: dict[str, set[str]], name: str) -> str:
        found = [user for user, repos in uses.items() if family[name] in repos and user != name]
        return ", ".join(sorted(found, key=str.casefold)) or "none"

    return ["| Repository | Submodule of | Release files fetched by |", "| --- | --- | --- |",
            *(f"| {name} | {users(mounted, name)} | {users(fetched, name)} |" for name in family)]


def refreshed(page: str, checkouts: dict[str, Path]) -> str:
    """The page with a fresh table between its markers."""
    head, start, rest = page.partition(START)
    _old, end, tail = rest.partition(END)
    if not (start and end):
        raise gate_scope.ScopeError(f"{PAGE} has no block between {START} and {END}")
    return "\n".join([head + START, "", *table(dict(FAMILY.findall(page)), checkouts), "", END + tail])


def failures(checkouts: dict[str, Path], hub_root: Path) -> list[str]:
    """What makes the table of a hub checkout wrong; a hub without the page has none."""
    path = hub_root / PAGE
    if not path.is_file():
        return []
    page = path.read_text(encoding="utf-8")
    try:
        fresh = refreshed(page, checkouts | {HUB: hub_root})
    except gate_scope.ScopeError as exc:
        return [str(exc)]
    if fresh == page:
        return []
    known = set(page.splitlines())
    rows = "; ".join(line for line in fresh.splitlines() if line not in known)
    return [f"{PAGE}: the table of who uses whom is out of date, run family_uses.py --write. New rows: {rows or 'none'}"]


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--local-root", metavar="DIR", help="read every family checkout under DIR")
    ap.add_argument("--checkout", action="append", metavar="NAME=PATH", help="read one family checkout")
    ap.add_argument("--write", action="store_true", help="write the table instead of checking it")
    args = ap.parse_args()
    checkouts = consumer_doc_links.checkouts(args)
    path = HUB_ROOT / PAGE
    if args.write:
        try:
            page = refreshed(path.read_text(encoding="utf-8"), checkouts | {HUB: HUB_ROOT})
            path.write_text(page, encoding="utf-8", newline="\n")
        except gate_scope.ScopeError as exc:
            print(f"FAIL: {exc}", file=sys.stderr)
            return 2
    wrong = failures(checkouts, HUB_ROOT)
    for line in wrong:
        print(f"FAIL: {line}", file=sys.stderr)
    print("who uses whom: " + ("out of date" if wrong else "the table matches the checkouts"))
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main())
