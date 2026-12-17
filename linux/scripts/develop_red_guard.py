#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""Refuse a push to develop or main while the hub holds an open develop-red issue the push does not acknowledge.

Usage: develop_red_guard.py --remote-url URL [--ref REF ...] [--replay FILE];
see docs/github-cli-pipeline-monitoring.md#the-pre-push-hook-asks-first
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys

from develop_red import HUB, ISSUE_PAGE, LABEL, OWNER, TRANSIENT, Client, issue_mark

GUARDED = ("refs/heads/develop", "refs/heads/main")
ACK = "KATAGLYPHIS_DEVELOP_RED_ACK"
REMOTE = re.compile(r"github\.com[:/]" + OWNER + r"/([A-Za-z0-9._-]+?)(?:\.git)?/?$")
SAY = "pre-push: develop-red"


def repo_of(url: str) -> str | None:
    """The family repository a push URL names, in https or ssh form; None for any other remote."""
    match = REMOTE.search(url)
    return match.group(1) if match else None


def token() -> str:
    """GITHUB_TOKEN, GH_TOKEN or gh's own login; empty reads the public hub unauthenticated."""
    found = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
    if found:
        return found
    gh = shutil.which("gh")
    if gh is None:
        return ""
    done = subprocess.run([gh, "auth", "token"], capture_output=True, text=True, timeout=30, check=False)
    return done.stdout.strip() if done.returncode == 0 else ""


def open_issues(client: Client, repo: str) -> dict[int, str]:
    """Number to title of every open develop-red issue the watch wrote for this repository."""
    found: dict[int, str] = {}
    page = 1
    while True:
        batch = client.call(
            "GET", f"/repos/{OWNER}/{HUB}/issues?labels={LABEL}&state=open&per_page={ISSUE_PAGE}&page={page}"
        )
        for issue in batch:
            mark = issue_mark(issue)
            if mark is not None and mark["repo"] == repo:
                found[issue["number"]] = issue["title"]
        if len(batch) < ISSUE_PAGE:
            return found
        page += 1


def acknowledged() -> set[int]:
    """The issue numbers KATAGLYPHIS_DEVELOP_RED_ACK names, comma- or space-separated, '#' allowed."""
    words = os.environ.get(ACK, "").replace(",", " ").split()
    numbers = set()
    for word in words:
        digits = word.lstrip("#")
        if not digits.isdigit():
            raise SystemExit(f"{SAY}: {ACK} takes issue numbers like 831,815, got {word!r}")
        numbers.add(int(digits))
    return numbers


def verdict(repo: str, issues: dict[int, str], guarded: list[str]) -> int:
    """0 lets the push through, 1 refuses it; every open issue is named either way."""
    if not issues:
        print(f"{SAY}: no open develop-red issue for {repo}")
        return 0
    for number in sorted(issues):
        print(f"{SAY}: open #{number}: {issues[number]}", file=sys.stderr)
    if not guarded:
        print(f"{SAY}: {repo}'s develop is red; this push touches neither develop nor main, so it goes on", file=sys.stderr)
        return 0
    missing = sorted(set(issues) - acknowledged())
    if missing:
        names = ",".join(str(n) for n in missing)
        print(
            f"{SAY}: REFUSED: {' '.join(guarded)} of {repo} while develop is red. Fix it first; a push that does names "
            f"the issues it answers: {ACK}={names} git push",
            file=sys.stderr,
        )
        return 1
    print(f"{SAY}: pushing to a red develop, acknowledged by {ACK} for #{', #'.join(str(n) for n in sorted(issues))}")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--remote-url", required=True, help="the URL git pushes to (the hook's $2)")
    parser.add_argument("--ref", action="append", default=[], help="a remote ref the push updates")
    parser.add_argument("--replay", help="JSON file mapping each GET path to its answer (tests)")
    args = parser.parse_args(argv)
    repo = repo_of(args.remote_url)
    if repo is None:
        print(f"{SAY}: {args.remote_url or 'no remote URL'} is no {OWNER} GitHub repository, nothing to ask")
        return 0
    guarded = [ref for ref in GUARDED if ref in args.ref]
    replay = None
    if args.replay:
        with open(args.replay, encoding="utf-8") as handle:
            replay = json.load(handle)
    client = Client(token() if replay is None else "", False, replay)
    try:
        issues = open_issues(client, repo)
    except TRANSIENT as error:
        if not guarded:
            print(f"{SAY}: the hub's issues could not be read ({error}); not develop or main, so the push goes on", file=sys.stderr)
            return 0
        print(f"{SAY}: REFUSED: the hub's issues could not be read ({error}), and a push to develop or main needs that answer", file=sys.stderr)
        return 1
    return verdict(repo, issues, guarded)


if __name__ == "__main__":
    sys.exit(main())
