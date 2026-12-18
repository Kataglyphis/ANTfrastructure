#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""Compare every GitHub ref of the patch register with upstream, and keep one hub issue listing the records that drifted.

Usage: upstream_staleness.py [--root DIR] [--repo OWNER/NAME] [--dry-run]
docs/patch-register.md#the-nightly-staleness-job
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from patch_records import REF, load_records

HUB = "Kataglyphis/ANTfrastructure"
TITLE = "Patch register: upstream states drifted"
MARK = "<!-- upstream-staleness -->"
# The states live_state can read; a record stores one, so the gate refuses any other.
UPSTREAM_STATES = ("open", "draft", "merged", "closed")


class GhError(RuntimeError):
    """A gh call that failed for a reason other than a missing issue."""


def gh(*args: str) -> str:
    proc = subprocess.run(["gh", *args], capture_output=True, text=True, check=False)
    if proc.returncode != 0:
        raise GhError(f"gh {' '.join(args)}: {proc.stderr.strip() or proc.stdout.strip()}")
    return proc.stdout


def live_state(repo: str, number: str) -> str:
    """open, draft, merged, closed or missing, read with GETs only."""
    try:
        issue = json.loads(gh("api", f"repos/{repo}/issues/{number}"))
    except GhError as exc:
        if "404" in str(exc) or "Not Found" in str(exc):
            return "missing"
        raise
    if "pull_request" not in issue:
        return issue["state"]
    pull = json.loads(gh("api", f"repos/{repo}/pulls/{number}"))
    if pull.get("merged_at") or pull.get("merged"):
        return "merged"
    if pull["state"] == "open" and pull.get("draft"):
        return "draft"
    return pull["state"]


def compare(records: list[dict]) -> tuple[list[tuple[str, str, str, str]], list[tuple[str, str]], list[tuple[str, str, str]]]:
    """Drifted (id, ref, stored, live), unchecked (id, ref) for non-GitHub refs, and failed (id, ref, error) lookups."""
    drifted, unchecked, failed = [], [], []
    cache: dict[str, str] = {}
    for rec in records:
        for ref in rec.get("status", {}).get("refs", []):
            m = REF.match(ref["ref"])
            if not m or not m.group("gh"):
                unchecked.append((rec["id"], ref["ref"]))
                continue
            try:
                if ref["ref"] not in cache:
                    cache[ref["ref"]] = live_state(m.group("gh"), m.group("num"))
            except GhError as exc:
                failed.append((rec["id"], ref["ref"], str(exc)))
                continue
            if cache[ref["ref"]] != ref["upstream"]:
                drifted.append((rec["id"], ref["ref"], ref["upstream"], cache[ref["ref"]]))
    return drifted, unchecked, failed


def report(drifted: list, unchecked: list, failed: list) -> str:
    lines = [MARK, "The nightly staleness job compared each GitHub ref in `docs/patches/*.json` with upstream.",
             "Update each record's `status` (and `retired_by` or `next` where the change can now go), then run",
             "`python3 docs/scripts/patch_register.py --write`. See docs/patch-register.md.", ""]
    if drifted:
        lines += ["| Record | Ref | Stored | Upstream now |", "| --- | --- | --- | --- |"]
        lines += [f"| {rid} | {ref} | {stored} | {live} |" for rid, ref, stored, live in drifted]
    if failed:
        lines += ["", "Not checked, the lookup failed:", ""] + [f"- {rid} {ref}: {err}" for rid, ref, err in failed]
    if unchecked:
        lines += ["", f"{len(unchecked)} refs outside GitHub are not checked: "
                  + ", ".join(sorted({ref for _, ref in unchecked})) + "."]
    return "\n".join(lines) + "\n"


def tracking_issue(repo: str) -> str | None:
    """The open tracking issue's number, found by its title."""
    rows = json.loads(gh("issue", "list", "--repo", repo, "--state", "open", "--search", f'in:title "{TITLE}"',
                         "--json", "number,title"))
    return next((str(r["number"]) for r in rows if r["title"] == TITLE), None)


def publish(repo: str, body: str, stale: bool) -> str:
    """Open, update or close the one tracking issue; nothing is written outside the hub."""
    number = tracking_issue(repo)
    if stale and number:
        gh("issue", "edit", number, "--repo", repo, "--body", body)
        return f"updated #{number}"
    if stale:
        return "opened " + gh("issue", "create", "--repo", repo, "--title", TITLE, "--body", body).strip()
    if number:
        gh("issue", "close", number, "--repo", repo, "--comment", "Every GitHub ref in the register matches upstream again.")
        return f"closed #{number}"
    return "no issue needed"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--repo", default=HUB, help="where the tracking issue lives")
    parser.add_argument("--dry-run", action="store_true", help="print the report and write nothing")
    args = parser.parse_args(argv)
    drifted, unchecked, failed = compare(load_records(args.root.resolve()))
    body = report(drifted, unchecked, failed)
    print(f"upstream-staleness: {len(drifted)} drifted, {len(failed)} failed lookups, {len(unchecked)} refs outside GitHub")
    if args.dry_run:
        print(body)
    else:
        print(f"upstream-staleness: {publish(args.repo, body, bool(drifted or failed))}")
    # A failed lookup is listed in the issue and fails the job too, so a broken token is not read as "nothing drifted".
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
