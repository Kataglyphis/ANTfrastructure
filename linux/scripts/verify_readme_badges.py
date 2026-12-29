#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""The badge rule: a root README.md badges every workflow under .github/workflows, and names no other.

Usage: verify_readme_badges.py [--root DIR]; on only once <root>/readme-badges.allow exists.
A block between the readme-badges markers must be what readme_badge_table.py writes instead: the family's one set.
docs/code-quality-tooling.md#readme-badges-readme-badges
"""
from __future__ import annotations

import argparse
import os
import re
import sys
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gate_scope
from verify_workflow_conventions import ParseError, load_yaml, value

HUB = Path(__file__).resolve().parents[2]
ALLOW = "readme-badges.allow"
README = "README.md"
CALL = "workflow_call"
FILE = r"([^/\s()\[\]<>\"'?#]+)"
# The name ends the path: GitHub's dynamic workflows (`github-code-scanning/codeql`) have no file to mirror.
BADGE = re.compile(rf"actions/workflows/{FILE}/badge\.svg"
                   rf"|img\.shields\.io/github/actions/workflow/status/[^/\s]+/[^/\s]+/{FILE}(?![^?#)\s\]\"'<>])")
RULE = "https://github.com/Kataglyphis/ANTfrastructure/blob/develop/docs/repository-family.md#the-readme-rule"
MARKER = "<!-- readme-badges:start -->"


def workflows(root: Path) -> list[str]:
    folder = root / ".github" / "workflows"
    return sorted(p.name for p in folder.glob("*") if p.is_file() and p.suffix in (".yml", ".yaml"))


def triggers(path: Path) -> list[str] | None:
    """The top-level `on:` event names, in its mapping, list or scalar form; None when unreadable."""
    try:
        on = value(load_yaml(path), "on")
    except (ParseError, OSError, UnicodeDecodeError):
        return None
    if isinstance(on, dict):
        return list(on)
    if isinstance(on, list):
        return [item for item in on if isinstance(item, str)]
    return [on] if isinstance(on, str) and on else None


def call_only(path: Path) -> bool:
    """A reusable workflow never runs on its own, so its badge would only ever say "no status"."""
    return triggers(path) == [CALL]


def load_allow(path: Path) -> tuple[list[str], list[str]]:
    """(names, problems): one workflow file name a line, `#` starts a comment, a repeat is refused."""
    names: list[str] = []
    problems: list[str] = []
    for num, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        name = raw.split("#", 1)[0].strip()
        if not name:
            continue
        if name in names:
            problems.append(f"{ALLOW}:{num}: {name} is listed twice")
        else:
            names.append(name)
    return names, problems


def block_problems(root: Path) -> list[str]:
    """A generated badge block must be what readme_badge_table.py writes now."""
    import readme_badge_table  # here, not at the top: that module imports this one
    try:
        stale = readme_badge_table.drift(root)
    except readme_badge_table.TableError as exc:
        return [f"the badge block between the readme-badges markers cannot be generated: {exc}"]
    if not stale:
        return []
    return [(f"{README}'s badge block differs from what readme_badge_table.py writes; "
             f"run readme_badge_table.py --root {root} --write")]


def grade(root: Path) -> list[str]:
    readme = root / README
    if not readme.is_file():
        return [f"no README.md at {root}; it carries the workflow badges (the README rule: {RULE})"]
    text = readme.read_text(encoding="utf-8", errors="replace")
    badged = {a or b for a, b in BADGE.findall(text)}
    files = workflows(root)
    exempt, problems = load_allow(root / ALLOW)
    folder = root / ".github" / "workflows"
    automatic = {name for name in files if call_only(folder / name)}
    generated = MARKER in text
    for name in [] if generated else files:
        if name not in badged and name not in exempt and name not in automatic:
            unread = "" if triggers(folder / name) is not None else " (its `on:` could not be read)"
            problems.append(f"{name} has no badge in {README}{unread}; add one, or list it in {ALLOW}")
    problems += [f"{README} badges {name}, which is not in .github/workflows" for name in sorted(badged - set(files))]
    for name in exempt:
        if name not in files:
            problems.append(f"{ALLOW} lists {name}, which is not in .github/workflows; delete the row")
        elif name in badged:
            problems.append(f"{ALLOW} lists {name}, which {README} badges now; delete the row")
        elif name in automatic:
            problems.append(f"{ALLOW} lists {name}, which only `on: {CALL}` exempts already; delete the row")
    if generated:
        problems += block_problems(root)
    return problems


def run(root: Path) -> int:
    if not (root / ALLOW).is_file():
        print(f"readme-badges: OFF for {root} until {ALLOW} exists; an empty one turns it on")
        return 0
    print("=== README badges (one per workflow, none for a missing one) ===", flush=True)
    problems = grade(root)
    for problem in problems:
        sys.stderr.write(f"FAIL: {problem}\n")
    if problems:
        sys.stderr.write("      A badge URL holds actions/workflows/<file>/badge.svg or shields.io's "
                         "github/actions/workflow/status/<owner>/<repo>/<file>\n")
        return 1
    print(f"{README} badges {'the family set' if MARKER in (root / README).read_text(encoding='utf-8') else 'every workflow'} of {root}")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=(__doc__ or "").splitlines()[0])
    parser.add_argument("--root", help="the repository to grade (default: this hub)")
    args = parser.parse_args(argv)
    try:
        return run(Path(gate_scope.resolve_root(args.root, str(HUB))))
    except gate_scope.ScopeError as exc:
        return gate_scope.die(exc)
    except (OSError, UnicodeDecodeError) as exc:
        print(f"ERROR: readme-badges: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
