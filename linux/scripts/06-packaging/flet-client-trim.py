#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""Trim Flet's client/ to its core controls. See docs/consumer-image-contract.md#flets-desktop-and-web-client"""

import argparse
import re
import sys
from collections.abc import Sequence
from pathlib import Path

DEP_BLOCK = re.compile(r"^  (flet_[a-z0-9_]+):\n    path: [^\n]+\n", re.MULTILINE)
DEPS_HEAD = "dependencies:\n"
CORE_DEP = "  flet:\n    path: ../packages/flet\n"
EXT_IMPORT = re.compile(r"^import ['\"]package:(flet_[a-z0-9_]+)/[^;]*;\n", re.MULTILINE)
EXT_ROW = re.compile(r"^\s*(flet_[a-z0-9_]+)\.Extension\(\),\n", re.MULTILINE)


def say(msg: str) -> None:
    print(f"[flet-client] {msg}", flush=True)


def fail(msg: str) -> None:
    sys.exit(f"[flet-client] ERROR: {msg}")


def trim_pubspec(text: str) -> tuple[str, list[str]]:
    """The pubspec without its extension path deps, with core flet as a direct dependency."""
    head, sep, rest = text.partition("\ndev_dependencies:")
    if not sep:
        fail("pubspec.yaml has no dev_dependencies section; Flet's client layout moved")
    dropped = DEP_BLOCK.findall(head)
    if not dropped:
        fail("pubspec.yaml names no flet_* extension; Flet's client layout moved")
    head = DEP_BLOCK.sub("", head)
    if DEPS_HEAD not in head:
        fail("pubspec.yaml has no dependencies section")
    head = head.replace(DEPS_HEAD, DEPS_HEAD + CORE_DEP, 1)
    return head + sep + rest, dropped


def trim_main(text: str, dropped: list[str]) -> str:
    """main.dart without the extensions' imports and Extension() rows."""
    imported = {m for m in EXT_IMPORT.findall(text) if m != "flet_integration_test"}
    rows = set(EXT_ROW.findall(text))
    # The import alias differs from the package for one extension, so rows are matched by count.
    if imported != set(dropped) or len(rows) != len(dropped):
        fail(f"main.dart imports {sorted(imported)} and registers {len(rows)}, the pubspec drops {sorted(dropped)}")
    text = EXT_ROW.sub("", EXT_IMPORT.sub("", text))
    if "package:flet_" in text or ".Extension()" in text:
        fail("main.dart still references an extension after the trim")
    return text


def trim(client: Path) -> list[str]:
    pubspec, main_dart = client / "pubspec.yaml", client / "lib" / "main.dart"
    new_pubspec, dropped = trim_pubspec(pubspec.read_text(encoding="utf-8"))
    new_main = trim_main(main_dart.read_text(encoding="utf-8"), dropped)
    pubspec.write_text(new_pubspec, encoding="utf-8")
    main_dart.write_text(new_main, encoding="utf-8")
    return dropped


def main(argv: Sequence[str]) -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--client", required=True, help="Flet's client/ directory")
    args = parser.parse_args(argv)
    dropped = trim(Path(args.client))
    say(f"dropped {len(dropped)} extensions: {' '.join(dropped)}")


if __name__ == "__main__":
    main(sys.argv[1:])
