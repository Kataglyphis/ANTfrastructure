#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
"""Carry one Linux GPU upload's identity from the job that made it to the jobs that check it.

select DIRECTORY names the three packages to upload, create FILE records the upload, and resolve FILE accepts that
record only for the same commit, run attempt and GPU tuple. Everything else comes from the environment: GITHUB_*,
GPU_VENDOR, GPU_ARCH, GPU_ARTIFACT_ID, GPU_ARTIFACT_DIGEST and GPU_ARTIFACT_FILES.

A repository with package names or recorded values of its own calls main() with a Contract from one script, so that all
of its jobs apply the same rules.
"""

from __future__ import annotations

import argparse
import fnmatch
import importlib
import json
import os
import re
import sys
from collections.abc import Mapping, Sequence
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parent))
receipt = importlib.import_module("gpu_artifact_receipt")

RUN = {
    "repository": "GITHUB_REPOSITORY",
    "revision": "GITHUB_SHA",
    "run_id": "GITHUB_RUN_ID",
    "run_attempt": "GITHUB_RUN_ATTEMPT",
    "vendor": "GPU_VENDOR",
    "arch": "GPU_ARCH",
}
UPLOAD = {"artifact_id": "GPU_ARTIFACT_ID", "artifact_digest": "GPU_ARTIFACT_DIGEST"}
# The end of a recorded value's key names its format.
FORMATS = {
    "_id": re.compile(r"[1-9][0-9]*"),
    "_digest": re.compile(r"(?:sha256:)?[0-9a-f]{64}"),
    "_sha256": re.compile(r"[0-9a-f]{64}"),
}
SUFFIXES = (".deb", ".tar.gz", ".AppImage")
MACHINES = {"x64": ("amd64", "x86_64"), "arm64": ("arm64", "aarch64")}
# Stricter than a receipt's names: these cross GITHUB_OUTPUT and the callers' shell loops.
NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9._+~-]*")


@dataclass(frozen=True)
class Contract:
    """One repository's package names, and the values it records beside the upload.

    names has one shell pattern per package, in which {vendor}, {arch}, {deb} and {machine} stand for the tuple's own.
    values maps each further key of the record to the environment variable that holds it.
    """

    names: Sequence[str] = tuple("*" + suffix for suffix in SUFFIXES)
    values: Mapping[str, str] = field(default_factory=dict)

    def recorded(self) -> dict[str, str]:
        """Every recorded value beside the run and the file names, with its environment variable."""
        return {**UPLOAD, **self.values}


DEFAULT = Contract()


def identity() -> dict[str, str]:
    """Return this job's commit, run attempt and GPU tuple."""
    run = {key: os.environ[variable] for key, variable in RUN.items()}
    receipt.validate_run({**run, "platform": "linux"})
    return run


def validate_value(key: str, value: object) -> None:
    """Refuse a recorded value that is not in the format its key names."""
    formats = [rule for end, rule in FORMATS.items() if key.endswith(end)]
    if not formats:
        raise ValueError(f"{key} must end in one of {', '.join(FORMATS)}")
    if not isinstance(value, str) or not formats[0].fullmatch(value):
        raise ValueError(f"invalid {key}")


def validate_files(
    files: object, run: Mapping[str, str], contract: Contract = DEFAULT
) -> list[str]:
    """Require exactly one portable file name per package of this tuple."""
    if not isinstance(files, list) or any(
        not isinstance(name, str) or not NAME.fullmatch(name) for name in files
    ):
        raise ValueError("expected a list of portable package names")
    deb, machine = MACHINES[run["arch"]]
    unmatched = receipt.validate_files(files)
    for name in contract.names:
        pattern = name.format(
            vendor=run["vendor"], arch=run["arch"], deb=deb, machine=machine
        )
        match = next((f for f in unmatched if fnmatch.fnmatchcase(f, pattern)), None)
        if match is None:
            raise ValueError(f"expected one package named {pattern}")
        unmatched.remove(match)
    if unmatched:
        raise ValueError(f"unexpected package names: {', '.join(unmatched)}")
    return sorted(files)


def validate(
    data: Any, run: Mapping[str, str], contract: Contract = DEFAULT
) -> dict[str, Any]:
    """Return a record that has exactly the expected keys, this run's identity and well-formed values."""
    recorded = contract.recorded()
    if not isinstance(data, dict) or set(data) != {*RUN, *recorded, "files"}:
        raise ValueError("the record does not have exactly the expected keys")
    if any(data[key] != value for key, value in run.items()):
        raise ValueError(
            "the record belongs to another commit, run attempt or GPU tuple"
        )
    for key in recorded:
        validate_value(key, data[key])
    return {**data, "files": validate_files(data["files"], run, contract)}


def select(
    directory: Path, run: Mapping[str, str], contract: Contract = DEFAULT
) -> list[str]:
    """Name the one regular file per package format in the directory."""
    files = []
    for suffix in SUFFIXES:
        matches = list(directory.glob("*" + suffix))
        if len(matches) != 1 or matches[0].is_symlink() or not matches[0].is_file():
            raise ValueError(f"expected one regular {suffix} file in {directory}")
        files.append(matches[0].name)
    return validate_files(files, run, contract)


def record(run: Mapping[str, str], contract: Contract = DEFAULT) -> dict[str, Any]:
    """Build the record of the upload that the environment describes."""
    data: dict[str, Any] = dict(run)
    for key, variable in contract.recorded().items():
        data[key] = os.environ[variable]
    data["files"] = os.environ["GPU_ARTIFACT_FILES"].splitlines()
    return validate(data, run, contract)


def read(path: Path) -> Any:
    """Read a record without accepting a duplicate key."""
    return json.loads(
        path.read_text(encoding="utf-8"), object_pairs_hook=receipt.unique_object
    )


def write(path: Path, data: Mapping[str, Any]) -> None:
    """Write a new record; an existing file belongs to another upload."""
    with path.open("x", encoding="utf-8", newline="\n") as stream:
        json.dump(data, stream, sort_keys=True)
        stream.write("\n")


def output(values: Mapping[str, str | list[str]]) -> None:
    """Append step outputs, a list as a block of lines."""
    with Path(os.environ["GITHUB_OUTPUT"]).open("a", encoding="utf-8") as stream:
        for key, value in values.items():
            if isinstance(value, str):
                stream.write(f"{key}={value}\n")
            else:
                mark = f"GPU_PACKAGE_{key.upper()}"
                stream.write("\n".join((f"{key}<<{mark}", *value, mark)) + "\n")


def execute(mode: str, path: Path, contract: Contract = DEFAULT) -> None:
    """Run one of the three steps for this job's run and tuple."""
    run = identity()
    if mode == "select":
        files = select(path, run, contract)
        paths = [f"{path.as_posix()}/{name}" for name in files]
        output({"paths": paths, "files": files})
    elif mode == "create":
        write(path, record(run, contract))
    else:
        data = validate(read(path), run, contract)
        output({key: data[key] for key in (*contract.recorded(), "files")})


def main(contract: Contract = DEFAULT) -> int:
    """Expose the three steps; a caller's contract adds its package names and values."""
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("mode", choices=("select", "create", "resolve"))
    parser.add_argument("path", type=Path)
    args = parser.parse_args()
    try:
        execute(args.mode, args.path, contract)
    except (OSError, KeyError, TypeError, ValueError) as exc:
        print(f"GPU artifact metadata: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
