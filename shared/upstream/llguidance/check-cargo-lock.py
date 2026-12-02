#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""Fail when llguidance's Cargo.lock holds a pinned crate at any version but its security fix."""

from __future__ import annotations

import argparse
import sys
import tomllib
from pathlib import Path


def read_pins(path: Path) -> dict[str, tuple[str, str]]:
    pins: dict[str, tuple[str, str]] = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        fields = line.split("|")
        if len(fields) != 3 or not all(fields) or fields[0] in pins:
            raise ValueError(f"{path}: expected one 'crate|version|advisory' row per crate, got {line!r}")
        pins[fields[0]] = (fields[1], fields[2])
    if not pins:
        raise ValueError(f"{path} pins no crate")
    return pins


def findings(lock: Path, pins: dict[str, tuple[str, str]]) -> list[str]:
    packages = tomllib.loads(lock.read_text(encoding="utf-8")).get("package", [])
    errors = []
    for name, (version, advisory) in sorted(pins.items()):
        locked = sorted({p.get("version", "") for p in packages if p.get("name") == name})
        if not locked:
            errors.append(f"{lock} has no {name}, so the pin for {advisory} names nothing")
        for other in (v for v in locked if v != version):
            errors.append(f"{lock} locks {name} {other}, not {version} ({advisory})")
    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--lock", required=True, type=Path)
    parser.add_argument("--pins", required=True, type=Path)
    args = parser.parse_args()
    try:
        errors = findings(args.lock, read_pins(args.pins))
    except (OSError, ValueError, tomllib.TOMLDecodeError) as error:
        errors = [str(error)]
    for error in errors:
        print(f"FAIL: llguidance lock: {error}", file=sys.stderr)
    if errors:
        return 1
    print(f"PASS: llguidance lock {args.lock} carries every security pin of {args.pins}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
