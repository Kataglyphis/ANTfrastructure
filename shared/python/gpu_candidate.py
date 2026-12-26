#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
"""Collect a build's GPU packages for one flat upload, and record which bytes the upload holds.

stage puts the packages that the given paths and globs name into a new folder. record writes the producer receipt of
that folder once the upload has an id. The upload-gpu-candidate action runs both around the upload. See
docs/gpu-hand-receipts.md#upload-a-candidate
"""

from __future__ import annotations

import argparse
import glob
import importlib
import os
import shutil
import sys
from argparse import Namespace
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
receipt = importlib.import_module("gpu_artifact_receipt")
resolver = importlib.import_module("resolve_gpu_producer_receipt")

RUN = {
    "repository": "GITHUB_REPOSITORY",
    "revision": "GITHUB_SHA",
    "run_id": "GITHUB_RUN_ID",
    "run_attempt": "GITHUB_RUN_ATTEMPT",
}


def find(patterns: list[str]) -> list[Path]:
    """The files that the patterns name; a pattern without one is a missing package."""
    found = []
    for pattern in patterns:
        matches = sorted(glob.glob(pattern))
        if not matches:
            raise ValueError(f"no package matches {pattern}")
        found += [Path(match) for match in matches]
    return found


def stage(args: Namespace) -> None:
    """Link the packages into the new folder, after checking that they are all a release of this variant needs."""
    files = find([line.strip() for line in args.packages.splitlines() if line.strip()])
    wrong = [str(file) for file in files if receipt.is_link(file) or not file.is_file()]
    if wrong:
        raise ValueError(f"not a regular file: {', '.join(wrong)}")
    names = receipt.validate_files([file.name for file in files])
    receipt.validate_run({**{key: os.environ[name] for key, name in RUN.items()}, **device(args)})
    resolver.validate_layout(args.platform, args.layout, names, args.vendor)
    args.directory.mkdir()
    for file in files:
        target = args.directory / file.name
        try:
            os.link(file, target)
        except OSError:
            shutil.copyfile(file, target)


def device(args: Namespace) -> dict[str, str]:
    """What the packages are for."""
    return {"platform": args.platform, "vendor": args.vendor, "arch": args.arch}


def record(args: Namespace) -> None:
    """Bind the folder's bytes to the upload that was made from it."""
    receipt.execute(
        Namespace(
            **{key: os.environ[name] for key, name in RUN.items()},
            **device(args),
            artifact_id=args.artifact_id,
            artifact_digest=args.artifact_digest,
            check="producer-verified",
            file=[entry.name for entry in args.directory.iterdir()],
            directory=str(args.directory),
            receipt=str(args.receipt),
            operation="create",
        )
    )


def main() -> int:
    """Expose both steps to the action."""
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    modes = parser.add_subparsers(dest="mode", required=True)
    staging, recording = modes.add_parser("stage"), modes.add_parser("record")
    for mode in (staging, recording):
        mode.add_argument("--directory", type=Path, required=True, help="the folder that is uploaded")
        for name in ("platform", "vendor", "arch"):
            mode.add_argument("--" + name, required=True)
    staging.add_argument("--packages", required=True, help="paths and globs, one per line")
    staging.add_argument("--layout", default="", help="which package formats Windows needs, as in resolve-gpu-producer")
    staging.set_defaults(step=stage)
    recording.add_argument("--artifact-id", required=True)
    recording.add_argument("--artifact-digest", required=True)
    recording.add_argument("--receipt", type=Path, required=True)
    recording.set_defaults(step=record)
    args = parser.parse_args()
    try:
        args.step(args)
    except (OSError, KeyError, TypeError, ValueError) as error:
        print(f"GPU candidate: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
