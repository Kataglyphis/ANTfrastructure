#!/usr/bin/env python3
"""Verify the physical vendor of a specific DXGI adapter used by DirectML."""

import argparse
import json
import sys
from pathlib import Path

# check_detector_parity.py starts this file with -I, which leaves sys.path without the hub.
sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "shared/python"))
from dxgi_adapters import VENDORS, AdapterDescription, describe_adapter, is_physical


def require_vendor(desc: AdapterDescription, vendor: str) -> None:
    if not is_physical(desc, (vendor,)):
        raise ValueError(
            f"DXGI adapter is software or not {vendor}: vendor={desc.vendor:#06x}, flags={desc.flags:#x}"
        )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--vendor", choices=tuple(VENDORS), required=True)
    parser.add_argument("--index", type=int, required=True)
    args = parser.parse_args()
    if not 0 <= args.index <= 0x7FFFFFFF:
        parser.error("--index must be a non-negative 32-bit integer")
    try:
        desc = describe_adapter(args.index)
        require_vendor(desc, args.vendor)
    except (OSError, RuntimeError, ValueError) as error:
        print(error, file=sys.stderr)
        return 1
    print(
        json.dumps(
            {
                "index": args.index,
                "vendor": args.vendor,
                "description": desc.description,
                "vendor_id": desc.vendor,
            }
        )
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
