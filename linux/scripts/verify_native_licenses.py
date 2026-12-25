#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""Hold a repository's native inventories to the shared license catalogue: no answer and no text kept twice.

docs/native-license-catalogue.md#check-a-repository
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parent / "06-packaging"))
from third_party_notices_catalogue import Catalogue, inventory_rows
from third_party_notices_core import NoticeError


def plain(name: str) -> str:
    """A listed name without its remarks in brackets, case, spaces and punctuation."""
    return re.sub(r"[^a-z0-9+]", "", re.sub(r"\([^()]*\)", "", name).lower())


def folded(data: bytes) -> bytes:
    """A text without its line breaks and indents, which editors and archives change."""
    return b" ".join(data.split())


def row_findings(row: dict[str, Any], catalogue: Catalogue, names: dict[str, str]) -> list[str]:
    """What one inventory row says that the catalogue answers, or takes from it in vain."""
    try:
        answered = catalogue.check_row(row)
    except NoticeError as error:
        return [str(error)]
    name = str(row.get("name"))
    if not answered and plain(name) in names:
        return [f"{name}: the license catalogue has it as {names[plain(name)]!r}; give that id instead of the answers"]
    return []


def text_findings(folder: Path, catalogue: Catalogue) -> list[str]:
    """Every file below the folder that repeats a text of the catalogue."""
    shared = {folded(catalogue.read(path)): path for path in catalogue.hashes}
    files = sorted(path for path in folder.rglob("*") if path.is_file())
    if not files:
        raise NoticeError(f"{folder}: no text to check; leave the folder out")
    found = [(path, shared.get(folded(path.read_bytes()))) for path in files]
    return [f"{path.as_posix()}: a copy of the license catalogue's {text}" for path, text in found if text]


def main(argv: list[str]) -> int:
    """Print every finding; 1 if there is one, or if an inventory or folder cannot be read."""
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("inventory", type=Path, nargs="+", help="a JSON or TOML list of native components")
    parser.add_argument("--texts", type=Path, action="append", default=[], metavar="DIR", help="license texts the repository stores")
    args = parser.parse_args(argv)
    findings, total, shared = [], 0, 0
    try:
        catalogue = Catalogue()
        names = {plain(row["name"]): ident for ident, row in catalogue.components.items()}
        for path in args.inventory:
            rows = inventory_rows(path)
            shared += sum(str(row.get("id")) in catalogue.components for row in rows)
            total += len(rows)
            findings += [f"{path.as_posix()}: {finding}" for row in rows for finding in row_findings(row, catalogue, names)]
        for folder in args.texts:
            findings += text_findings(folder, catalogue)
    except (NoticeError, OSError, ValueError) as error:
        findings.append(str(error))
    for finding in findings:
        print(f"FAIL: native licenses: {finding}", file=sys.stderr)
    if not findings:
        print(f"OK: {shared} of {total} native components take their license from the shared catalogue")
    return 1 if findings else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
