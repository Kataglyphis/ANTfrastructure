#!/usr/bin/env python3
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT
"""Which pull requests must pass the full preflight before they merge. See docs/ci-build-triggers.md#risky-pull-requests"""
from __future__ import annotations

import argparse
import fnmatch
import subprocess
import sys
from collections.abc import Iterable

# The owner's list: Dockerfiles, hooks, workflows, gates and their harness; a suite, recipe or quality list is not on it.
RISKY_PATTERNS = (
    "Dockerfile*",
    "*/Dockerfile",
    "*/Dockerfile.*",
    "*.dockerignore",
    ".github/workflows/*",
    ".github/actions/*",
    ".githooks/*",
    "linux/host-config/git-hooks/*",
    "shared/linux/templates/git-hooks/*",
    "linux/scripts/lib/git-hooks-check.sh",
    "linux/scripts/preflight.sh",
    "linux/scripts/pr-verdict.sh",
    "linux/scripts/pr_risk.py",
    "linux/scripts/lib/needs-verdict.sh",
    "linux/scripts/lib/code-quality.sh",
    "linux/scripts/verify[-_]*.sh",
    "linux/scripts/verify[-_]*.py",
    "linux/scripts/lint-*.sh",
    "linux/scripts/tests/run-tests.sh",
    "linux/scripts/tests/test-harness.sh",
    "linux/scripts/test_impact.py",
    "docs/scripts/verify_*.py",
    "docs/scripts/mutation_*.py",
)

# The linux-x64.yml jobs a risky pull request must show green; a skipped one proved nothing.
REQUIRED_CHECKS = ("preflight", "pr-mutations", "PR verdict")


def risky_paths(paths: Iterable[str]) -> list[str]:
    """The changed paths any risky pattern matches, in input order."""
    return [p for p in paths if any(fnmatch.fnmatchcase(p, pat) for pat in RISKY_PATTERNS)]


def missing_checks(checks_tsv: str) -> list[str]:
    """Each required check that is absent or has any run not passing, from `gh pr checks` tab output."""
    seen: dict[str, list[str]] = {}
    for line in checks_tsv.splitlines():
        cols = line.split("\t")
        if len(cols) >= 2:
            seen.setdefault(cols[0], []).append(cols[1])
    return [f"{name}: {','.join(seen.get(name, ['absent']))}" for name in REQUIRED_CHECKS
            if not seen.get(name) or any(state != "pass" for state in seen[name])]


def changed_files(rng: str) -> list[str]:
    """The paths a git range changes; renames off so a blob-less clone needs no blob."""
    out = subprocess.run(["git", "diff", "--no-renames", "--name-only", rng],
                         capture_output=True, check=False, text=True, encoding="utf-8")
    if out.returncode != 0:
        print(f"pr_risk: git diff {rng} failed: {(out.stderr.strip().splitlines() or [''])[0]}", file=sys.stderr)
        raise SystemExit(2)
    return [p for p in out.stdout.splitlines() if p]


def classify(paths: list[str]) -> int:
    """0 risky, 1 not risky, 2 when the list is empty: no diff is a broken scope, so callers treat it as risky."""
    if not paths:
        print("pr_risk: no changed paths; treat the pull request as risky", file=sys.stderr)
        return 2
    hits = risky_paths(paths)
    if hits:
        print(f"risky: {len(hits)} of {len(paths)} changed path(s), e.g. {', '.join(hits[:5])}")
        return 0
    print(f"not risky: none of {len(paths)} changed path(s) is in the risky set")
    return 1


def main(argv: list[str] | None = None) -> int:
    """classify: rc 0 risky, 1 not, 2 unknown. checks: rc 0 when every required check passed, else 1."""
    ap = argparse.ArgumentParser(description=__doc__)
    sub = ap.add_subparsers(dest="cmd", required=True)
    cl = sub.add_parser("classify", help="paths on stdin, or --range")
    cl.add_argument("--range", dest="rng", help="git range such as origin/develop...HEAD")
    sub.add_parser("checks", help="`gh pr checks` tab output on stdin")
    args = ap.parse_args(argv)
    if args.cmd == "checks":
        missing = missing_checks(sys.stdin.read())
        for item in missing:
            print(f"required check not green: {item}")
        return 1 if missing else 0
    paths = changed_files(args.rng) if args.rng else [p.strip() for p in sys.stdin if p.strip()]
    return classify(paths)


if __name__ == "__main__":
    sys.exit(main())
