#!/usr/bin/env python3
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT
"""Compose a GitHub issue body from an intro and a report, cut to fit GitHub's body limit (docs/consumer-inventory.md#the-consumer-inventory)."""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

# GitHub refuses a body over 65536 characters; the margin covers its own counting.
GITHUB_BODY_LIMIT = 65536
DEFAULT_LIMIT = 60000


def units(text: str) -> int:
    """Length as GitHub counts it, in UTF-16 code units."""
    return len(text.encode("utf-16-le")) // 2


def compose(intro: str, report: str, run_url: str, limit: int = DEFAULT_LIMIT) -> str:
    """Intro, run link and report; a report too long for `limit` is cut at a line and says where the rest is."""
    head = f"{intro.rstrip()}\n\nRun: {run_url}\n\n---\n\n"
    body = head + report
    if units(body) <= limit:
        return body
    note = (f"\n\n---\n\n_The report is cut here: it has {units(report)} characters and an issue holds "
            f"{GITHUB_BODY_LIMIT}. The whole report is the run's artifact: {run_url}_\n")
    room = limit - units(head) - units(note)
    if room <= 0:
        raise ValueError(f"limit {limit} leaves no room for the report")
    kept, used = [], 0
    for line in report.splitlines(keepends=True):
        if used + units(line) > room:
            break
        kept.append(line)
        used += units(line)
    return head + "".join(kept).rstrip("\n") + note


def findings_block(log: str) -> str:
    """The run's FAIL lines, which the report does not carry, as a block above it."""
    lines = [line for line in log.splitlines() if line.startswith(("FAIL", "CONSUMER INVENTORY FAILED"))]
    return "## Findings\n\n```text\n" + "\n".join(lines) + "\n```\n\n" if lines else ""


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--intro", required=True, help="the paragraph above the report")
    ap.add_argument("--report", required=True, metavar="PATH", help="the report; a missing file is said so")
    ap.add_argument("--findings", metavar="PATH", help="the checker's stderr; its FAIL lines lead the body")
    ap.add_argument("--run-url", required=True, help="the run that holds the whole report")
    ap.add_argument("--out", required=True, metavar="PATH", help="where the body is written")
    ap.add_argument("--limit", type=int, default=DEFAULT_LIMIT, help="the most UTF-16 units the body may have")
    args = ap.parse_args()
    if not 0 < args.limit <= GITHUB_BODY_LIMIT:
        ap.error(f"--limit must be in 1..{GITHUB_BODY_LIMIT}")
    report_path = Path(args.report)
    report = (report_path.read_text(encoding="utf-8") if report_path.is_file()
              else "_No report was produced - the run failed before any consumer was graded._")
    if args.findings and Path(args.findings).is_file():
        report = findings_block(Path(args.findings).read_text(encoding="utf-8", errors="replace")) + report
    try:
        body = compose(args.intro, report, args.run_url, args.limit)
    except ValueError as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        return 1
    Path(args.out).write_text(body, encoding="utf-8")
    print(f"issue body: {units(body)} of {args.limit} characters, report {units(report)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
