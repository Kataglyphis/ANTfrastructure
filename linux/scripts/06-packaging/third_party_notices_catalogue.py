#!/usr/bin/env python3
# Copyright (c) 2026 Jonas Heinle
# SPDX-License-Identifier: MIT
"""The family's catalogue of native libraries: a component's license, sources and texts by its id.

A repository's notices reader keeps which files a component covers and takes the rest from here.
docs/native-license-catalogue.md#take-a-component
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
import tomllib
from pathlib import Path
from typing import TYPE_CHECKING, Any

# A reader that runs under python3 -I has its directory nowhere on sys.path.
sys.path.insert(0, str(Path(__file__).resolve().parent))
from third_party_notices_core import SOURCE_LICENSE, NoticeError, read_text

if TYPE_CHECKING:
    from collections.abc import Iterable

CATALOGUE = Path(__file__).resolve().parents[3] / "shared" / "licenses" / "native-components.json"
# The readers' own formats call the expression spdx or license.
ANSWERS = ("name", "spdx", "license", "url", "source")
# What a reader takes from the catalogue's own tables without asking.
NEEDED = {
    "components": ("id", "name", "spdx", "url"),
    "parts": ("what", "spdx"),
    "evidence": ("platforms", "version"),
    "holds": ("id", "platforms", "binaries"),
}


def names_version(address: str, evidence: Iterable[dict[str, Any]]) -> bool:
    """Whether an address names the version of the files that were read, or the commit that they lie at."""
    dotted = lambda text: re.sub(r"(?<=\d)-(?=\d)", ".", text)
    for row in evidence:
        version = row["version"].removeprefix("n").removeprefix("v")
        commits = re.findall(r"[0-9a-f]{40}", row.get("url", ""))
        if re.search(rf"(?<![\d.]){re.escape(dotted(version))}(?:\.0)?(?!\.?\d)", dotted(address)) or any(commit in address for commit in commits):
            return True
    return False


def shipped_source(row: dict[str, Any], version: str, named: str, platform: str) -> str:
    """The row's own address for a version that today's image holds and the catalogue does not, or a refusal."""
    address = row.get("shipped_sources", {}).get(version, {}).get(platform, "")
    if not names_version(address, [{"version": version}]):
        raise NoticeError(
            f"{row['id']}: the license catalogue has the source of {named}, but the package has {version}, "
            f"and the row's shipped_sources has no address of it for {platform}"
        )
    return address


def is_catalogue_row(row: dict[str, Any]) -> bool:
    """A row that gives neither a name nor a license takes both from the catalogue."""
    return not {"name", "spdx", "license"} & set(row)


def packaged_name(path: str) -> str:
    """A stored text's path below its component's folder in a package."""
    return path.partition("/")[2]


def inventory_rows(path: Path) -> list[dict[str, Any]]:
    """A repository's component rows: `components` of a JSON inventory, the `component` tables of a TOML one."""
    text = path.read_text(encoding="utf-8")
    data, key = (tomllib.loads(text), "component") if path.suffix == ".toml" else (json.loads(text), "components")
    rows = data.get(key) if isinstance(data, dict) else None
    if not isinstance(rows, list) or not rows:
        raise NoticeError(f"{path}: the inventory lists no component")
    if not all(isinstance(row, dict) for row in rows):
        raise NoticeError(f"{path}: a component of the inventory is no table")
    return rows


def known_rows(owner: dict[str, Any], key: str, where: object) -> list[dict[str, Any]]:
    """The catalogue's rows below a key; one without a value that the readers take is refused."""
    rows = owner.get(key, [])
    if not isinstance(rows, list):
        raise NoticeError(f"{where}: {key} is no list")
    for row in rows:
        gaps = [name for name in NEEDED[key] if not (isinstance(row, dict) and row.get(name))]
        if gaps:
            raise NoticeError(f"{where}: a row of {key} needs {', '.join(gaps)}: {row!r:.80}")
    return rows


class Catalogue:
    """The catalogue file and the texts beside it."""

    def __init__(self, path: Path = CATALOGUE) -> None:
        """Load the table and refuse one that the readers cannot use; each text is checked when it is read."""
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except ValueError as error:
            raise NoticeError(f"{path}: the license catalogue is no JSON: {error}") from error
        if not isinstance(data, dict) or data.get("version") != 1:
            raise NoticeError(f"{path}: the license catalogue needs version 1")
        self.folder = path.parent / "texts"
        self.hashes: dict[str, str] = data.get("texts") or {}
        self.components: dict[str, dict[str, Any]] = {row["id"]: row for row in known_rows(data, "components", path)}
        if not isinstance(self.hashes, dict) or not self.hashes or not self.components:
            raise NoticeError(f"{path}: the license catalogue needs texts and components")
        self.platforms: set[str] = set()
        for ident, row in self.components.items():
            known_rows(row, "parts", ident)
            known_rows(row, "holds", ident)
            self.platforms.update(*(proof["platforms"] for proof in known_rows(row, "evidence", ident)))

    def component(self, ident: str) -> dict[str, Any]:
        """One component's answers; an id the catalogue does not hold is refused."""
        if ident not in self.components:
            raise NoticeError(f"{ident}: the license catalogue has no such component")
        return self.components[ident]

    def check_row(self, row: dict[str, Any]) -> bool:
        """The one rule for a repository's row: True if the catalogue answers for it, False for a library of its own.

        An unknown id without a name, an answer beside a known id and a wrong `platforms` value are refused.
        """
        ident = row.get("id")
        if not isinstance(ident, str) or ident not in self.components:
            if not row.get("name"):
                raise NoticeError(f"{ident or row}: the license catalogue has no such component, and the row has no name of its own")
            return False
        own = [key for key in ANSWERS if key in row]
        if own:
            raise NoticeError(f"{ident}: leave out {', '.join(own)}; the license catalogue answers")
        if "platforms" in row:
            names = row["platforms"]
            if not isinstance(names, list) or not names or not all(isinstance(name, str) for name in names):
                raise NoticeError(f"{ident}: platforms is no list of names: {names!r}")
            self.evidence(ident, names)
        return True

    def evidence(self, ident: str, platforms: Iterable[str]) -> list[dict[str, Any]]:
        """The upstream files that answer for these platforms; one whose files nobody has read is refused."""
        rows = self.component(ident).get("evidence", [])
        wanted = set(platforms)
        read = {platform for row in rows for platform in row["platforms"]} or self.platforms
        if wanted - read:
            raise NoticeError(f"{ident}: the license catalogue has no evidence for {', '.join(sorted(wanted - read))}")
        return [row for row in rows if wanted & set(row["platforms"])]

    def held(self, ident: str, platforms: Iterable[str]) -> list[dict[str, Any]]:
        """The components linked into this one's files on these platforms; a package that ships it ships them too."""
        wanted = set(platforms)
        return [row for row in self.component(ident).get("holds", []) if wanted & set(row["platforms"])]

    def texts(self, ident: str, platforms: Iterable[str]) -> dict[str, list[dict[str, Any]]]:
        """Every stored text that ships on these platforms, each with the evidence rows it stands for."""
        found: dict[str, list[dict[str, Any]]] = {}
        for row in self.evidence(ident, platforms):
            for path in row.get("texts", []):
                found.setdefault(path, []).append(row)
        return found

    def read(self, path: str) -> bytes:
        """A stored text's bytes; an unknown text, or one that differs from its sha256, is refused."""
        if path not in self.hashes:
            raise NoticeError(f"{path}: the license catalogue has no such text")
        data = read_text(self.folder / path, "license catalogue")
        if hashlib.sha256(data).hexdigest() != self.hashes[path]:
            raise NoticeError(f"{path}: the text does not match its sha256 in the license catalogue")
        return data

    def notice(self, ident: str) -> str:
        """What a package says besides the texts: which part has which license, then the component's notice."""
        known = self.component(ident)
        parts = "; ".join(f"{part['spdx']} ({part['what']})" for part in known.get("parts", []))
        return " ".join(filter(None, (parts and f"Parts: {parts}.", known.get("notice"))))

    def source(self, ident: str, platform: str) -> str:
        """Where the source lies; for a GNU or Mozilla license, that of the shipped version or a refusal."""
        known = self.component(ident)
        exact = known.get("sources", {}).get(platform, "")
        if SOURCE_LICENSE.search(known["spdx"]) and not names_version(exact, self.evidence(ident, [platform])[:1]):
            raise NoticeError(f"{ident}: the license catalogue names no source of the version on {platform}: {exact or 'no address'}")
        return exact or known.get("source", "")

    def complete(self, row: dict[str, Any], platform: str) -> dict[str, Any]:
        """A tree-reader row with the catalogue's answers; a version or texts of its own win, notices add up."""
        ident = row["id"]
        known = self.component(ident)
        evidence = self.evidence(ident, [platform])
        full = {key: known[key] for key in ANSWERS if key in known} | row
        full["notice"] = " ".join(filter(None, (self.notice(ident), row.get("notice"))))
        full["source"] = self.source(ident, platform)
        if platform in known.get("sources", {}):
            full["source_version"] = evidence[0]["version"]
        if evidence and not {"version", "version_var"} & set(row):
            full["version"] = evidence[0]["version"]
        own = row.get("texts")
        if not (own.get(platform) if isinstance(own, dict) else own):
            full["texts"] = [{"root": "catalogue", "path": path} for path in self.texts(ident, [platform])]
        return full

    def stage(self, rows: Iterable[dict[str, Any]], platforms: Iterable[str], dest: Path) -> list[Path]:
        """Copy the texts of every component that the rows ship on these platforms to <dest>/<id>/."""
        wanted, written = set(platforms), []
        if wanted - self.platforms:
            raise NoticeError(f"{', '.join(sorted(wanted - self.platforms))}: the license catalogue knows no such platform")
        for row in [row for row in rows if self.check_row(row)]:
            if "platforms" not in row:
                raise NoticeError(f"{row['id']}: the row names no platforms")
            ships = wanted & set(row["platforms"])
            for path in self.texts(row["id"], ships):
                written.append(self.copy(path, dest / row["id"]))
            for held in self.held(row["id"], ships):
                for path in self.texts(held["id"], ships & set(held["platforms"])):
                    # The image's source offer may have brought the text of the version that is linked in.
                    if not (dest / held["id"] / packaged_name(path)).exists():
                        written.append(self.copy(path, dest / held["id"]))
        return written

    def copy(self, path: str, folder: Path) -> Path:
        """Write one stored text below a component's folder of a package."""
        target = folder / packaged_name(path)
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(self.read(path))
        return target


def main(argv: list[str]) -> int:
    """Copy the license texts of an inventory's components, for a package that is no plain installed tree."""
    parser = argparse.ArgumentParser(description=main.__doc__)
    parser.add_argument("inventory", type=Path)
    parser.add_argument("dest", type=Path)
    parser.add_argument("--platform", action="append", required=True, help="a platform of the evidence; may be repeated")
    args = parser.parse_args(argv)
    try:
        for path in Catalogue().stage(inventory_rows(args.inventory), args.platform, args.dest):
            print(path.relative_to(args.dest).as_posix())
    except (NoticeError, OSError, ValueError) as error:
        print(f"FAIL: license catalogue: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
