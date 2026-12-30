#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""A tracked Python file holds git's executable flag exactly when it starts with #!. See docs/gate-operations.md#proving-a-gate-can-go-red"""
# Ruff's EXE001 and EXE002 ask the file system, so on Windows and under WSL they pass whatever git holds.
import argparse
import io
import os
import shlex
import sys

from verify_blob_eol import GateError, blobs, git

PLAIN = "100644"
EXECUTABLE = "100755"


def mismatches(root: str, scope: list[str]) -> tuple[int, list[tuple[str, str]]]:
    """(files graded, [(path, the --chmod value that repairs it)]), read from git's index."""
    # git add -N holds an empty blob until the real add, so whether a #! line comes is still open.
    pending = git(root, "diff-files", "--relative", "--diff-filter=A", "--name-only", "-z", "--", *scope).split(b"\0")
    rows = set()
    for entry in filter(None, git(root, "ls-files", "-s", "-z", "--", *scope).split(b"\0")):
        meta, path = entry.split(b"\t", 1)
        mode, blob, _stage = meta.decode().split()
        # A symlink holds a path, not a program.
        if mode in (PLAIN, EXECUTABLE) and path not in pending:
            rows.add((path.decode("utf-8", "surrogateescape"), mode, blob))
    data = blobs(root, sorted({blob for _path, _mode, blob in rows}))
    found = []
    for path, mode, blob in sorted(rows):
        shebang = data[blob].startswith(b"#!")
        if shebang and mode == PLAIN:
            found.append((path, "+x"))
        elif not shebang and mode == EXECUTABLE:
            found.append((path, "-x"))
    return len(rows), found


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", default=".", help="the checkout to grade")
    parser.add_argument("scope", nargs="*", default=["*.py"], help="git pathspecs (default: *.py)")
    args = parser.parse_args()
    # Python before 3.15 writes cp1252 on Windows and fails on a file name outside it.
    if isinstance(sys.stdout, io.TextIOWrapper):
        sys.stdout.reconfigure(encoding="utf-8", errors="surrogateescape")
    root = os.path.abspath(args.root)
    try:
        graded, found = mismatches(root, args.scope)
    except (GateError, OSError) as exc:
        print(f"verify_python_exec_flag.py: git cannot read {root}: {exc}", file=sys.stderr)
        return 2
    if not found:
        print(f"executable flag and #! line agree in git's index: {graded} Python file(s) graded")
        return 0
    print(f"{len(found)} tracked Python file(s) whose executable flag and #! line disagree (Ruff EXE001 and EXE002):")
    for path, flag in found:
        what = "has a #! line but no executable flag" if flag == "+x" else "has the executable flag but no #! line"
        print(f"  {path} {what}\n    git update-index --chmod={flag} {shlex.quote(path)}")
    print("On Linux and macOS chmod the file too, or the next git add takes the old flag back.")
    return 1


if __name__ == "__main__":
    sys.exit(main())
