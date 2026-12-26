#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""Print the [lint-gates] table of <root>/quality-report.toml for run-lint-gates.sh, one entry a line.

docs/shared-script-libraries.md#the-lint-gates-table
"""

import argparse
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gate_scope
from quality_report_model import load_config

CONFIG = "quality-report.toml"
TABLE = "lint-gates"
SWITCHES = ("ratchets", "agents-drift", "code-dupes", "allow-empty-shell")
LISTS = ("exclude", "workflow-conventions")
# A comma would split a convention, and a path below the top level never matches an exclusion.
NAME = re.compile(r"[^\s,/]+")
# What the shell's pattern takes for the table, and lint itself, the key of [lint.gates].
OTHER_NAME = re.compile(r"lint([-_.]?gate.*)?", re.IGNORECASE)


def _names(value: object) -> list[str]:
    """A list of plain names, or nothing for any other value."""
    if isinstance(value, list) and all(isinstance(name, str) and NAME.fullmatch(name) for name in value):
        return value
    return []


def _entries(key: str, value: object) -> list[str]:
    """One key of the table; what the aggregator cannot apply stops it, since a typo would drop a gate in silence."""
    if key in SWITCHES and isinstance(value, bool):
        return [f"--{key}"] if value else []
    names = _names(value) if key in LISTS else []
    if names:
        return [f"exclude={name}" for name in names] if key == "exclude" else [f"{key}={','.join(names)}"]
    raise gate_scope.ScopeError(
        f"{CONFIG}: [{TABLE}] cannot take {key} = {value!r}; it knows {', '.join(SWITCHES)} (true or false) "
        f"and {', '.join(LISTS)} (a list of plain names)")


def entries(root: str) -> list[str]:
    """What run-lint-gates.sh applies; nothing without a table, a ScopeError for one it could only misread."""
    config, problems = load_config(root)
    if problems:
        raise gate_scope.ScopeError(problems[0])
    for key in config:
        if key != TABLE and OTHER_NAME.fullmatch(key):
            raise gate_scope.ScopeError(f"{CONFIG}: the table is [{TABLE}], not [{key}]")
    table = config.get(TABLE, {})
    if not isinstance(table, dict):
        raise gate_scope.ScopeError(f"{CONFIG}: {TABLE} must be one table")
    return [entry for key, value in table.items() for entry in _entries(key, value)]


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--root", required=True, help="the consumer checkout")
    args = ap.parse_args()
    try:
        found = entries(args.root)
    except gate_scope.ScopeError as exc:
        return gate_scope.die(exc)
    # Bytes, so Windows adds no CR, which bash would read as part of the flag.
    sys.stdout.buffer.write("".join(f"{entry}\n" for entry in found).encode())
    return 0


if __name__ == "__main__":
    sys.exit(main())
