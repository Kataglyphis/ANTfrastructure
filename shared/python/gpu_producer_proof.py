#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
"""Prove before the upload that the packages are the ones the build checked. See docs/gpu-hand-receipts.md#prove-the-bytes-before-the-upload

capture records the DEB, tarball and AppImage right after the build, seal requires the same bytes after the checks, and
verify requires a sealed proof of them. The identity comes from GITHUB_*, GPU_VENDOR and GPU_ARCH.
"""

from __future__ import annotations

import argparse
import importlib
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
receipt = importlib.import_module("gpu_artifact_receipt")
metadata = importlib.import_module("gpu_artifact_metadata")

MAX_BYTES = 65536
CAPTURED = "before-check"
SEALED = "producer-verified"


def identity(check: str) -> dict[str, str]:
    """Return this job's commit, run attempt and GPU tuple, for one phase of the proof."""
    return {**metadata.identity(), "platform": "linux", "check": check}


def packages(directory: Path) -> dict[str, str]:
    """Hash the one package per format; the directory may hold other build output too."""
    if receipt.is_link(directory) or not directory.is_dir():
        raise ValueError("package directory must be a real directory")
    names = metadata.select(directory, metadata.identity())
    return {name: receipt.digest_file(directory / name) for name in names}


def verify(directory: Path, proof: Path, check: str = SEALED) -> dict[str, str]:
    """Require this job's proof of that phase and the same package names and bytes; returns their hashes."""
    if receipt.is_link(proof) or proof.stat().st_size > MAX_BYTES:
        raise ValueError("the proof must be a small regular file")
    data = receipt.read_receipt(proof, receipt.PROOF_IDENTITY)
    if data["identity"] != identity(check):
        raise ValueError("the proof is of another run, GPU tuple or phase")
    hashes = packages(directory)
    if data["files"] != hashes:
        raise ValueError("the packages are not the ones in the proof")
    return hashes


def main() -> int:
    """Run one phase."""
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("mode", choices=("capture", "seal", "verify"))
    parser.add_argument("directory", type=Path)
    parser.add_argument("proof", type=Path)
    parser.add_argument("--before", type=Path, help="seal: what capture wrote")
    args = parser.parse_args()
    if (args.mode == "seal") != (args.before is not None):
        parser.error("seal, and only seal, needs --before")
    try:
        if args.mode == "capture":
            receipt.write_receipt(args.proof, identity(CAPTURED), packages(args.directory))
        elif args.mode == "seal":
            hashes = verify(args.directory, args.before, CAPTURED)
            receipt.write_receipt(args.proof, identity(SEALED), hashes)
        else:
            verify(args.directory, args.proof)
    except (OSError, KeyError, TypeError, ValueError) as error:
        print(f"GPU producer proof: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
