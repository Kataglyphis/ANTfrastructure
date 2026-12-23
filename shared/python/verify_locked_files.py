#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
"""Verify packaged files against a data lock without downloading. See docs/data-repositories.md#checking-packaged-files"""

from __future__ import annotations

import argparse
import os
import runpy
import sys
from pathlib import Path

FETCHER = Path(__file__).resolve().parents[2] / "linux/scripts/lib/fetch-data-lock.py"
MODEL_TEXTS = (".LICENSE", ".NOTICE")


def is_link(path: Path) -> bool:
    """Reject symbolic links and Windows reparse points such as junctions."""
    return path.is_symlink() or bool(
        getattr(path.lstat(), "st_file_attributes", 0) & 0x400
    )


def check_directory(root: Path, directory: Path, *, may_be_missing: bool) -> None:
    """Require real directories from the package root down, so no file is read or written through a link."""
    root = root.absolute()
    directory = directory.absolute()
    if not root.is_dir() or is_link(root):
        raise ValueError("package root must be a real directory")
    try:
        parts = directory.relative_to(root).parts
    except ValueError as error:
        raise ValueError("file directory escapes the package root") from error
    if ".." in parts:
        raise ValueError("file directory escapes the package root")
    current = root
    for part in parts:
        current = current / part
        if may_be_missing and not os.path.lexists(current):
            return
        if not current.is_dir() or is_link(current):
            raise ValueError(f"file directory is missing or linked: {current}")
    if not directory.resolve().is_relative_to(root.resolve()):
        raise ValueError("file directory escapes the package root")


def every_pinned_file(pinned: dict[str, str]) -> list[str]:
    """Every name the lock pins; a model must be pinned with the texts it ships under."""
    if not pinned:
        raise ValueError("data lock pins no file")
    stems = [name.removesuffix(".onnx") for name in pinned if name.endswith(".onnx")]
    absent = [
        stem + text for stem in stems for text in MODEL_TEXTS if stem + text not in pinned
    ]
    if absent:
        raise ValueError(f"data lock pins a model without {', '.join(absent)}")
    return list(pinned)


def chosen_files(names: list[str], pinned: dict[str, str]) -> list[str]:
    """The named files, each plain, unique and pinned."""
    if len(names) != len({name.casefold() for name in names}):
        raise ValueError("expected file names must be unique")
    if any(
        not name or name in {".", ".."} or "/" in name or "\\" in name for name in names
    ):
        raise ValueError("expected file names must be plain names")
    if not set(names).issubset(pinned):
        raise ValueError("data lock is missing a required file")
    return names


def verify(directory: Path, lock: Path, fetcher: Path, names: list[str]) -> None:
    """Require the locked bytes of the named files, or of every pinned file, as regular files."""
    api = runpy.run_path(str(fetcher))
    try:
        pinned = {name: digest for digest, name, _ in api["read_lock"](lock)}
    except Exception as error:
        raise ValueError(f"cannot read data lock: {error}") from error
    for name in chosen_files(names, pinned) if names else every_pinned_file(pinned):
        path = directory / name
        if not path.is_file() or is_link(path) or not api["matches"](path, pinned[name]):
            raise ValueError(f"locked file is missing, linked or changed: {path}")


def main() -> int:
    """Check the directory, then the locked bytes unless the files are still to be staged."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, required=True, help="runner or unpacked package")
    parser.add_argument("--directory", type=Path, required=True, help="where the files are")
    what = parser.add_mutually_exclusive_group(required=True)
    what.add_argument("--lock", type=Path, help="the data lock that pins them")
    what.add_argument(
        "--before-staging",
        action="store_true",
        help="check only that nothing on the way to the directory is a link; it may be missing",
    )
    parser.add_argument("--fetcher", type=Path, default=FETCHER, help="default: the hub's")
    parser.add_argument(
        "--file", action="append", default=[], help="default: every file the lock pins"
    )
    args = parser.parse_args()
    if args.before_staging and args.file:
        parser.error("--before-staging reads no file, so --file has no meaning")
    try:
        check_directory(args.root, args.directory, may_be_missing=args.before_staging)
        if not args.before_staging:
            verify(args.directory.absolute(), args.lock, args.fetcher, args.file)
    except (OSError, ValueError, KeyError, TypeError) as error:
        print(f"Locked package file verification failed: {error}", file=sys.stderr)
        return 1
    print(
        "The staging directory is safe to write"
        if args.before_staging
        else "Packaged files match the data lock"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
