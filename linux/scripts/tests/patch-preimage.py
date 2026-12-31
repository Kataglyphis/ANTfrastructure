#!/usr/bin/env python3
"""Rebuild the files that patches expect: each hunk's old lines at their old line numbers. Usage: patch-preimage.py <out dir> <patch>..."""

import re
import sys
from pathlib import Path


def preimages(patch: str) -> dict[str, list[str]]:
    files: dict[str, list[str]] = {}
    lines: list[str] = []
    for line in patch.splitlines():
        if line.startswith("--- a/"):
            lines = files.setdefault(line[6:], [])
        elif start := re.match(r"@@ -(\d+)", line):
            lines += [""] * (int(start[1]) - 1 - len(lines))
        elif line[:1] in (" ", "-") and not line.startswith("---"):
            lines.append(line[1:])
    return files


def main(out: Path, patches: list[str]) -> None:
    for patch in patches:
        for name, lines in preimages(Path(patch).read_text(encoding="utf-8")).items():
            target = out / name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text("\n".join(lines) + "\n" * 10, encoding="utf-8", newline="\n")


if __name__ == "__main__":
    main(Path(sys.argv[1]), sys.argv[2:])
