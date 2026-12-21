#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""The GitHub settings every family repository shares: report what differs, or set it with --apply.
docs/repository-family.md#the-shared-github-settings"""

from __future__ import annotations

import argparse
import json
import os
import sys
import urllib.error
from collections.abc import Callable
from typing import Any

import develop_red

RULESET = "standard"
REFS = ("~DEFAULT_BRANCH", "refs/heads/main")
RULES = ("deletion", "non_fast_forward")
TOKEN = {"default_workflow_permissions": "read", "can_approve_pull_request_reviews": False}
SCANNERS = ("secret_scanning", "secret_scanning_push_protection")
CODEQL_CALLER = ".github/workflows/codeql.yml"

# One write: method, path under the repository, body.
Write = tuple[str, str, dict | None]
# One difference: what is wrong, and the writes that set it right.
Drift = tuple[str, list[Write]]


def _get(client: develop_red.Client, path: str) -> Any:
    """The answer, or None for the 404 GitHub gives for both "off" and "absent"."""
    try:
        return client.call("GET", path)
    except urllib.error.HTTPError as error:
        if error.code == 404:
            return None
        raise


def reporting(client: develop_red.Client, base: str) -> list[Drift]:
    answer = _get(client, f"{base}/private-vulnerability-reporting")
    if answer and answer.get("enabled"):
        return []
    return [("private vulnerability reporting is off", [("PUT", "/private-vulnerability-reporting", None)])]


def alerts(client: develop_red.Client, base: str) -> list[Drift]:
    if _get(client, f"{base}/vulnerability-alerts") is not None:
        return []
    return [("Dependabot alerts are off, so Renovate sees no advisory", [("PUT", "/vulnerability-alerts", None)])]


def secrets(client: develop_red.Client, base: str) -> list[Drift]:
    status = (_get(client, base) or {}).get("security_and_analysis") or {}
    off = [name for name in SCANNERS if (status.get(name) or {}).get("status") != "enabled"]
    if not off:
        return []
    body = {"security_and_analysis": {name: {"status": "enabled"} for name in off}}
    return [(f"off: {', '.join(off)}", [("PATCH", "", body)])]


def token(client: develop_red.Client, base: str) -> list[Drift]:
    found = _get(client, f"{base}/actions/permissions/workflow") or {}
    if all(found.get(key) == value for key, value in TOKEN.items()):
        return []
    return [("the default workflow token is not read-only", [("PUT", "/actions/permissions/workflow", TOKEN)])]


def codeql(client: develop_red.Client, base: str) -> list[Drift]:
    """GitHub rejects the hub lane's upload while the default setup is on; alone, the default setup stays."""
    setup = _get(client, f"{base}/code-scanning/default-setup")
    if not setup or setup.get("state") != "configured" or _get(client, f"{base}/contents/{CODEQL_CALLER}") is None:
        return []
    return [("CodeQL default setup is on beside codeql.yml",
             [("PATCH", "/code-scanning/default-setup", {"state": "not-configured"})])]


def _fixed_ruleset(found: dict) -> dict | None:
    """The ruleset with what is missing added, or None when nothing is; extra refs and rules stay."""
    refs = found.get("conditions", {}).get("ref_name", {})
    include, rules = list(refs.get("include", [])), list(found.get("rules", []))
    add_refs = [ref for ref in REFS if ref not in include and "~ALL" not in include]
    add_rules = [name for name in RULES if name not in {rule["type"] for rule in rules}]
    if not add_refs and not add_rules and found.get("enforcement") == "active":
        return None
    return {
        "name": RULESET,
        "target": "branch",
        "enforcement": "active",
        "bypass_actors": found.get("bypass_actors", []),
        "conditions": {"ref_name": {"include": include + add_refs, "exclude": refs.get("exclude", [])}},
        "rules": rules + [{"type": name} for name in add_rules],
    }


def ruleset(client: develop_red.Client, base: str) -> list[Drift]:
    listed = [item for item in _get(client, f"{base}/rulesets") or []
              if item["name"].casefold() == RULESET and item.get("target", "branch") == "branch"]
    if not listed:
        return [(f"no '{RULESET}' ruleset", [("POST", "/rulesets", _fixed_ruleset({}))])]
    wanted = _fixed_ruleset(_get(client, f"{base}/rulesets/{listed[0]['id']}") or {})
    if wanted is None:
        return []
    return [(f"the '{RULESET}' ruleset does not protect both branches",
             [("PUT", f"/rulesets/{listed[0]['id']}", wanted)])]


CHECKS: dict[str, Callable[[develop_red.Client, str], list[Drift]]] = {
    "reporting": reporting, "alerts": alerts, "secrets": secrets,
    "token": token, "codeql": codeql, "ruleset": ruleset,
}


def settle(client: develop_red.Client, repo: str, apply: bool) -> tuple[int, int]:
    """One repository: how many settings differ, and how many checks or writes the API refused."""
    base = f"/repos/{develop_red.OWNER}/{repo}"
    differs = failed = 0
    for name, check in CHECKS.items():
        try:
            for what, writes in check(client, base):
                differs += 1
                print(f"{repo}: {what}")
                for method, path, body in writes if apply else ():
                    client.call(method, base + path, body)
        except (urllib.error.HTTPError, *develop_red.TRANSIENT) as error:
            failed += 1
            print(f"FAILED: {repo}: {name}: {error}", file=sys.stderr)
    return differs, failed


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--apply", action="store_true", help="set what differs")
    parser.add_argument("--dry-run", action="store_true", help="with --apply, print the writes only")
    parser.add_argument("--repo", action="append", help="only this repository; repeatable")
    parser.add_argument("--replay", help="JSON file mapping each GET path to its answer (tests)")
    args = parser.parse_args(argv)
    replay = None
    if args.replay:
        with open(args.replay, encoding="utf-8") as handle:
            replay = json.load(handle)
    key = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN") or ""
    if not key and replay is None:
        print("FAILED: set GH_TOKEN to a token with admin rights on the repositories", file=sys.stderr)
        return 2
    client = develop_red.Client(key, args.dry_run, replay)
    repos = args.repo or develop_red.family_repos(client)
    results = [settle(client, repo, args.apply) for repo in repos]
    differs, failed = sum(r[0] for r in results), sum(r[1] for r in results)
    print(f"checked: {len(repos)} repositories; {differs} settings differ")
    if failed or not repos:
        return 2
    return 1 if differs and not args.apply else 0


if __name__ == "__main__":
    sys.exit(main())
