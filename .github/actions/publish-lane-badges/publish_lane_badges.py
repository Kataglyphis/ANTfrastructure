#!/usr/bin/env python3
"""Write caller-labelled Shields endpoint badges without replacing skipped lanes."""

from __future__ import annotations

import json
import os
import re
import sys
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

LANE_ID = re.compile(r"[A-Za-z0-9][A-Za-z0-9_.-]*")
RESULT_STYLES = {
    "success": ("passed", "brightgreen"),
    "failure": ("failed", "red"),
    "cancelled": ("failed", "red"),
    "skipped": ("", ""),
}


class UsageError(ValueError):
    """Report an invalid labels or results payload."""


def _object_env(name: str) -> dict[str, Any]:
    try:
        value = json.loads(os.environ[name])
    except (KeyError, json.JSONDecodeError) as error:
        raise UsageError(f"{name} must be a JSON object") from error
    if not isinstance(value, dict):
        raise UsageError(f"{name} must be a JSON object")
    return value


def _entries(labels: dict[str, Any], results: dict[str, Any]) -> list[tuple[str, str, str]]:
    entries = []
    for lane, label in labels.items():
        if not isinstance(lane, str) or not LANE_ID.fullmatch(lane):
            raise UsageError(f"invalid lane ID {lane!r}; use letters, digits, dot, underscore or dash")
        if not isinstance(label, str) or not label.strip():
            raise UsageError(f"{lane} needs a nonempty string label")
        record = results.get(lane)
        result = record.get("result") if isinstance(record, dict) else None
        if result is None:
            raise UsageError(f"{lane} has no result")
        if not isinstance(result, str) or result not in RESULT_STYLES:
            raise UsageError(f"{lane} has the result '{result}'")
        entries.append((lane, label, result))
    return entries


def publish(pages: Path, labels: dict[str, Any], results: dict[str, Any], stamp: str) -> int:
    """Write one Shields endpoint per non-skipped lane and return the write count."""
    entries = _entries(labels, results)
    badges = pages / "badges"
    badges.mkdir(parents=True, exist_ok=True)
    written = 0
    for lane, label, result in entries:
        if result == "skipped":
            continue
        verb, color = RESULT_STYLES[result]
        payload = {
            "schemaVersion": 1,
            "label": label,
            "message": f"{verb} {stamp}",
            "color": color,
        }
        rendered = json.dumps(payload, separators=(",", ":")) + "\n"
        (badges / f"{lane}.json").write_bytes(rendered.encode("utf-8"))
        written += 1
    return written


def main() -> int:
    """Read the action's environment, publish its badges and export the write count."""
    try:
        labels = _object_env("LABELS")
        results = _object_env("RESULTS")
        pages_name = os.environ.get("PAGES_DIR", "pages")
        if not pages_name:
            raise UsageError("PAGES_DIR must not be empty")
        stamp = datetime.now(UTC).date().isoformat()
        written = publish(Path(pages_name), labels, results, stamp)
    except UsageError as error:
        print(f"publish-lane-badges: {error}", file=sys.stderr)
        return 2
    output = os.environ.get("GITHUB_OUTPUT")
    if output:
        with open(output, "a", encoding="utf-8") as stream:
            stream.write(f"written={written}\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
