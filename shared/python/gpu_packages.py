#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
"""Read .github/gpu-packages.json, where a repository names its GPU packages. See docs/gpu-hand-receipts.md#what-a-repository-names"""

from __future__ import annotations

import argparse
import importlib
import json
import os
import re
import sys
from pathlib import Path
from typing import Any, NamedTuple

sys.path.insert(0, str(Path(__file__).resolve().parent))
receipt = importlib.import_module("gpu_artifact_receipt")
scopes = importlib.import_module("gpu_invocation_scope")
table = importlib.import_module("gpu_variants")

CONFIG = Path(".github/gpu-packages.json")
NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]{0,99}")
# collect-release-assets.sh skips every upload with one of these words, whatever the repository asks for.
UNRELEASED = ("candidate", "unverified", "inventory-only")
LAYOUTS = {"linux": {""}, "windows": {"zip", "installers", "zip-installers", "accelerantgine"}}
MAX_BYTES = {"linux": 40 * 1024**3, "windows": 8 * 1024**3}
MAX_RATIO = 1000
RUNNERS = {
    ("linux", "x64"): "ubuntu-26.04",
    ("linux", "arm64"): "ubuntu-26.04-arm",
    ("windows", "x64"): "windows-2025",
}
CONTAINERS = {"x64": "amd64", "arm64": "arm64"}


class Package(NamedTuple):
    """One variant's packages. Without a release name the repository builds and checks them but never ships them."""

    variant: Any
    provider: str
    candidate: str
    release: str = ""
    profile: str = ""
    layout: str = ""

    def upload(self, attempt: str, scope: str = "default") -> str:
        """The name of the candidate's upload in one run attempt; its receipts put their kind before it."""
        return f"{self.candidate}-attempt-{attempt}{scopes.invocation_suffix(scope)}"

    def row(self) -> dict[str, str]:
        """This package as one row of a workflow's matrix."""
        variant = self.variant
        return {
            "variant": variant.name,
            "platform": variant.platform,
            "vendor": variant.vendor,
            "arch": variant.arch,
            "provider": self.provider,
            "image-tag": variant.image_tag,
            "container-platform": f"{variant.platform}/{CONTAINERS[variant.arch]}",
            "runner": RUNNERS[variant.platform, variant.arch],
            "candidate": self.candidate,
            "release": self.release,
            "layout": self.layout,
            "max-uncompressed-bytes": str(MAX_BYTES[variant.platform]),
            "max-compression-ratio": str(MAX_RATIO),
        }


class Packages(NamedTuple):
    """Every GPU package of a repository, and the script that checks its hand runs' own results, if it has one."""

    packages: dict[str, Package]
    results: str

    def package(self, name: str) -> Package:
        """The package of a variant that the repository ships."""
        shipped = {key: row for key, row in self.packages.items() if row.release}
        if name not in shipped:
            raise ValueError(f"{CONFIG} ships no {name or 'variant without a name'}; it ships {', '.join(shipped) or 'none'}")
        return shipped[name]

    def select(self, choice: str, platform: str = "", *, shipped: bool = False) -> list[Package]:
        """The packages that all, a vendor, VENDOR-ARCH or a variant's name stands for."""
        rows = [
            row
            for row in self.packages.values()
            if platform in {"", row.variant.platform} and (row.release or not shipped)
        ]
        found = [row for row in rows if choice in {"all", *names(row.variant)}]
        if not found:
            known = sorted({name for row in rows for name in names(row.variant)})
            raise ValueError(f"no GPU package is {choice!r}; choose all or one of {', '.join(known) or 'none'}")
        return found


def names(variant: Any) -> tuple[str, str, str]:
    """What a caller may call a variant."""
    return variant.vendor, f"{variant.vendor}-{variant.arch}", variant.name


def text(row: dict[str, Any], key: str) -> str:
    """A string of the file, empty when the file leaves it out."""
    value = row.get(key, "")
    if not isinstance(value, str) or any(ord(char) < 32 for char in value):
        raise TypeError(f"{key} is not one line of text")
    return value


def package(name: str, row: Any) -> Package:
    """Check one row: its keys, its upload names and that a shipped package has a check on the GPU."""
    variant = table.variant(name)
    if not isinstance(row, dict) or not set(row) <= {"candidate", "release", "profile", "layout", "provider"}:
        raise ValueError("a row has candidate, release, profile, layout and provider")
    found = Package(
        variant,
        text(row, "provider") or variant.provider,
        text(row, "candidate"),
        text(row, "release"),
        text(row, "profile"),
        text(row, "layout"),
    )
    if not NAME.fullmatch(found.candidate) or not any(word in found.candidate.lower() for word in UNRELEASED):
        raise ValueError(f"the candidate's name needs one of the words {', '.join(UNRELEASED)}, so that no release takes it")
    if bool(found.release) != bool(found.profile):
        raise ValueError("release and profile come together: a package ships only after its check on the GPU")
    if found.release and (not NAME.fullmatch(found.release) or any(word in found.release.lower() for word in UNRELEASED)):
        raise ValueError(f"no release takes an upload named {found.release}")
    if found.layout not in LAYOUTS[variant.platform]:
        raise ValueError(f"unknown {variant.platform} layout {found.layout!r}")
    return found


def load(root: Path) -> Packages:
    """Read a repository's file, or say which row is wrong."""
    data = json.loads((root / CONFIG).read_text(encoding="utf-8"), object_pairs_hook=receipt.unique_object)
    if not isinstance(data, dict) or not set(data) <= {"_comment", "schema_version", "results", "variants"}:
        raise ValueError(f"{CONFIG} has schema_version, variants and results")
    if data.get("schema_version") != 1 or not isinstance(data.get("variants"), dict):
        raise ValueError(f"{CONFIG} is not of schema version 1")
    packages = {}
    for name, row in data["variants"].items():
        try:
            packages[name] = package(name, row)
        except (TypeError, ValueError) as error:
            raise ValueError(f"{CONFIG}, {name}: {error}") from error
    uploads = [upload for row in packages.values() for upload in (row.candidate, row.release) if upload]
    if len({upload.casefold() for upload in uploads}) != len(uploads):
        raise ValueError(f"{CONFIG} gives two uploads one name")
    return Packages(packages, text(data, "results"))


def main() -> int:
    """Print the matrix of the chosen packages and, inside a job, write it to GITHUB_OUTPUT."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("operation", choices=("matrix",))
    parser.add_argument("choice", help="all, a vendor, VENDOR-ARCH or a variant's name")
    parser.add_argument("--platform", choices=("linux", "windows"), default="")
    parser.add_argument("--shipped", action="store_true", help="only the packages with a release name")
    parser.add_argument("--root", type=Path, default=Path(), help="the repository's checkout")
    args = parser.parse_args()
    try:
        chosen = load(args.root).select(args.choice, args.platform, shipped=args.shipped)
        matrix = json.dumps({"include": [row.row() for row in chosen]}, separators=(",", ":"))
        if "GITHUB_OUTPUT" in os.environ:
            with Path(os.environ["GITHUB_OUTPUT"]).open("a", encoding="utf-8", newline="\n") as stream:
                stream.write(f"matrix={matrix}\n")
    except (OSError, KeyError, TypeError, ValueError) as error:
        print(f"GPU packages: {error}", file=sys.stderr)
        return 1
    print(matrix)
    return 0


if __name__ == "__main__":
    sys.exit(main())
