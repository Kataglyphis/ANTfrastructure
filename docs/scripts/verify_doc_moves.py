#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""Moved-page gate: a stub names a live page, links it and lies in its 90-day window; whether one is needed is verify_doc_links.py's.

Usage: verify_doc_moves.py [--today YYYY-MM-DD]
docs/writing-docs.md#how-the-gate-checks-it-doc-moves
"""

from __future__ import annotations

import argparse
import datetime as dt
import posixpath
import re
import sys
from pathlib import Path

HUB_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).resolve().parent))
from consumer_doc_links import Links, load
from verify_doc_links import MD_LINK

# The first line of a stub; the gate reads nothing else to know a page is one.
MARKER = re.compile(r"^<!-- moved-to: (?P<target>[A-Za-z0-9._/-]+\.md); until: (?P<until>\d{4}-\d{2}-\d{2}) -->$")
MARKER_LEAD = "<!-- moved-to:"
MARKER_FORMAT = "<!-- moved-to: <page>.md; until: YYYY-MM-DD -->"
# Long enough for every consumer to take one pin bump; a stub past it is deleted, not extended.
MAX_DAYS = 90
# The list verify_doc_links.py holds the hub to, read from the same place.
LIST = Path(__file__).with_name("consumer-doc-links.txt")
SKIP_PARTS = {"_build", ".venv"}
RULE = "docs/writing-docs.md#moving-or-deleting-a-page"


def is_stub_text(text: str) -> bool:
    return text.split("\n", 1)[0].strip().startswith(MARKER_LEAD)


def current_pages(root: Path) -> dict[str, str]:
    """{rel: text} of every page under docs/ in the working tree."""
    docs = root / "docs"
    out: dict[str, str] = {}
    for path in sorted(docs.rglob("*.md")) if docs.is_dir() else []:
        if path.is_file() and not SKIP_PARTS & set(path.parts):
            out[path.relative_to(root).as_posix()] = path.read_text(encoding="utf-8")
    return out


def linked_by(rel: str, links: Links) -> list[str]:
    """Consumers the list records as linking this page or one of its anchors."""
    return sorted({n for target, names in links.items() if target.partition("#")[0] == rel for n in names})


def expired(rel: str, until: str, links: Links) -> str:
    """The finding for a stub past its date, naming who must move before it can go."""
    who = linked_by(rel, links)
    if who:
        return (f"[expired] {rel}: until {until} has passed and {', '.join(who)} still link it; "
                f"they move first, then refresh {LIST.name} and delete the stub")
    return f"[expired] {rel}: until {until} has passed; delete it and its rows in docs/index.rst and docs/INDEX.md"


def check_stub(rel: str, text: str, pages: dict[str, str], today: dt.date, links: Links) -> list[str]:
    """A stub's marker parses, its target is a live page it links, and its date lies in the window."""
    hit = MARKER.match(text.split("\n", 1)[0].strip())
    if hit is None:
        return [f"[marker]  {rel}: first line is not '{MARKER_FORMAT}'"]
    target, until_text = hit.group("target"), hit.group("until")
    try:
        until = dt.date.fromisoformat(until_text)
    except ValueError:
        return [f"[marker]  {rel}: until {until_text} is no date"]
    findings: list[str] = []
    key = posixpath.normpath(posixpath.join(posixpath.dirname(rel), target))
    if key not in pages:
        findings.append(f"[target]  {rel} -> {target}  (no such page)")
    elif is_stub_text(pages[key]):
        findings.append(f"[target]  {rel} -> {target}  (a stub; point at the live page)")
    if target not in {m.group(1).partition("#")[0] for m in MD_LINK.finditer(text)}:
        findings.append(f"[target]  {rel}: the page never links {target}")
    if until < today:
        findings.append(expired(rel, until_text, links))
    elif (until - today).days > MAX_DAYS:
        findings.append(f"[expired] {rel}: until {until_text} is more than {MAX_DAYS} days ahead")
    return findings


def _today(text: str | None) -> dt.date:
    return dt.date.fromisoformat(text) if text else dt.datetime.now(dt.UTC).date()


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--today", metavar="YYYY-MM-DD", help="the date stubs expire against (default: today, UTC)")
    args = ap.parse_args()
    try:
        today = _today(args.today)
    except ValueError as exc:
        print(f"ERROR: --today: {exc}", file=sys.stderr)
        return 2
    # A missing list is verify_doc_links.py's finding; here it only means nobody is named.
    links = load(LIST, bootstrap=True)
    pages = current_pages(HUB_ROOT)
    stubs = [rel for rel, text in pages.items() if is_stub_text(text)]
    findings = [f for rel in stubs for f in check_stub(rel, pages[rel], pages, today, links)]
    if findings:
        print(f"moved-page gate: {len(findings)} finding(s)\n", file=sys.stderr)
        for f in findings:
            print("  " + f, file=sys.stderr)
        print(f"\nA page that moves keeps a stub at its old path for at most {MAX_DAYS} days: {RULE}", file=sys.stderr)
        return 1
    print(f"moved-page gate OK: {len(pages)} pages, {len(stubs)} stub(s), {len(links)} consumer-linked target(s) read.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
