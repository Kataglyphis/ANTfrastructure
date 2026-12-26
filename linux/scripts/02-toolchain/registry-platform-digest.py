#!/usr/bin/env python3
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT
"""Print the digest of one platform's manifest inside a multi-arch image index.

Usage: registry-platform-digest.py <repo>@<digest>|<repo>:<tag> <os/arch>; see docs/riscv64-cross-test-lanes.md#the-building-blocks-measured-2026-10-01
"""
from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "01-core"))
import registry_client


def select_platform(index: dict, platform: str) -> str:
    """The digest of the manifest for `os/arch` in an image index; attestation entries never match."""
    want_os, _, want_arch = platform.partition("/")
    hits = [
        m["digest"]
        for m in index.get("manifests", [])
        if m.get("platform", {}).get("os") == want_os
        and m.get("platform", {}).get("architecture") == want_arch
    ]
    if len(hits) != 1:
        raise LookupError(f"{len(hits)} manifests for {platform} in the index, expected exactly 1")
    return hits[0]


def main(argv: list[str]) -> int:
    if len(argv) != 3:
        sys.stderr.write(__doc__.split("\n\n")[1] + "\n")
        return 2
    try:
        print(select_platform(registry_client.manifest(argv[1])[1], argv[2]))
    except (LookupError, OSError) as exc:
        sys.stderr.write(f"registry-platform-digest.py: {exc}\n")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
