#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
"""Read shared/contracts/gpu-variants.json. See docs/gpu-hand-receipts.md#the-gpu-variants"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import NamedTuple

CONTRACT = Path(__file__).resolve().parents[1] / "contracts/gpu-variants.json"


class Variant(NamedTuple):
    """One platform, architecture and vendor, the image that builds for it and the provider that runs there."""

    platform: str
    arch: str
    vendor: str
    image_tag: str
    provider: str

    @property
    def name(self) -> str:
        """The name that artifacts, receipts and commands use, such as linux-nvidia-x64."""
        return f"{self.platform}-{self.vendor}-{self.arch}"


def variants(contract: Path = CONTRACT) -> dict[str, Variant]:
    """Return every variant by its name."""
    data = json.loads(contract.read_text(encoding="utf-8"))
    if data["schema_version"] != 1:
        raise ValueError(f"unknown schema of {contract}")
    return {row.name: row for row in (Variant(**entry) for entry in data["variants"])}


def variant(name: str) -> Variant:
    """Return the variant of that name, or say which ones there are."""
    known = variants()
    if name not in known:
        raise ValueError(f"no GPU variant {name}; there are {', '.join(known)}")
    return known[name]


def main() -> int:
    """Print one fact of one variant."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("name", help="PLATFORM-VENDOR-ARCH, such as linux-nvidia-x64")
    parser.add_argument("fact", choices=Variant._fields)
    args = parser.parse_args()
    try:
        # As bytes: a Windows text stream would end the line with a CR, which Bash keeps.
        sys.stdout.buffer.write(f"{getattr(variant(args.name), args.fact)}\n".encode())
    except (OSError, KeyError, TypeError, ValueError) as error:
        print(f"GPU variants: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
