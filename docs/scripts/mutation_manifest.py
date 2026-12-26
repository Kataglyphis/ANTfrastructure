#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""The mutation recipes: the hub keeps one fragment per target under mutations.d, a consumer names one file. See docs/mutation-gate.md#the-manifest-is-a-directory-of-fragments"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
from collections.abc import Iterable, Mapping, Sequence
from typing import Any

from strict_json import load_path, loads

HERE = os.path.dirname(os.path.abspath(__file__))
FRAGMENTS = os.path.join(HERE, "mutations.d")
LEGACY = os.path.join(HERE, "mutations.json")
FRAGMENTS_REL = "docs/scripts/mutations.d"
LEGACY_REL = "docs/scripts/mutations.json"
SUFFIX = ".json"
# On Windows cmd reads the command, and there a setting is no prefix, mkdir knows no -p and the other words are unknown.
NOT_IN_CMD = re.compile(r"\s*(?:[A-Za-z_]\w*=|(?:mkdir|rmdir|export|source|if|for|\.|!)(?=\s))")


def fragment_name(target: str) -> str:
    """The fragment that holds a target's recipes; '/' becomes '__' so no name looks like a Dockerfile or a script."""
    return target.replace("/", "__") + SUFFIX


def default_manifest(here: str = HERE) -> str:
    """The hub's manifest beside the scripts; a tree that still holds both forms is refused, never guessed."""
    frag, legacy = os.path.join(here, "mutations.d"), os.path.join(here, "mutations.json")
    if os.path.isdir(frag) and os.path.exists(legacy):
        raise SystemExit(f"both {frag} and {legacy} exist; the fragments replace the single file")
    return frag if os.path.isdir(frag) else legacy


def _as_list(data: Any, where: str) -> list[dict[str, Any]]:
    if not isinstance(data, list):
        raise SystemExit(f"{where}: a mutation manifest is a JSON list")
    return data


def _checked(name: str, entries: list[dict[str, Any]], where: str) -> list[dict[str, Any]]:
    """A fragment holds only its own target's recipes and is never empty, so each recipe has one home."""
    if not entries:
        raise SystemExit(f"{where}: an empty fragment; delete the file instead")
    for entry in entries:
        target = entry.get("target") if isinstance(entry, dict) else None
        if not isinstance(target, str) or fragment_name(target) != name:
            raise SystemExit(f"{where}: recipe {entry.get('id') if isinstance(entry, dict) else entry!r} "
                             f"targets {target!r}, whose fragment is {fragment_name(str(target))}")
    return entries


def _startable(entries: list[dict[str, Any]], where: str) -> list[dict[str, Any]]:
    """A recipe that cmd cannot start would fail its baseline on every Windows host."""
    for entry in entries:
        if word := NOT_IN_CMD.match(str(entry.get("test", ""))):
            raise SystemExit(f"{where}: recipe {entry.get('id')} starts its test with {word[0].strip()!r}, which no Windows host "
                             "can start; begin with the program, or with env for a setting")
    return entries


def fragment_files(directory: str) -> list[str]:
    """Fragment names in load order; anything else in the directory is refused so a stray file is never skipped."""
    names = sorted(os.listdir(directory))
    stray = [n for n in names if not n.endswith(SUFFIX) or not os.path.isfile(os.path.join(directory, n))]
    if stray:
        raise SystemExit(f"{directory}: not a fragment: {', '.join(stray[:5])}")
    return names


def load(path: str) -> list[dict[str, Any]]:
    """Every recipe: a directory's fragments in name order, or one file's list."""
    if not os.path.isdir(path):
        return _as_list(load_path(path), path)
    out: list[dict[str, Any]] = []
    for name in fragment_files(path):
        where = os.path.join(path, name)
        out.extend(_startable(_checked(name, _as_list(load_path(where), where), where), where))
    return out


def _git(root: str, *args: str, data: bytes | None = None) -> bytes:
    res = subprocess.run(["git", *args], cwd=root, input=data, capture_output=True, check=False)
    if res.returncode != 0:
        raise SystemExit(f"git {' '.join(args[:3])} failed: {res.stderr.decode(errors='replace').strip()}")
    return res.stdout


def _blobs(root: str, rev: str, rel: str) -> list[tuple[str, str]]:
    """(name, blob) of each fragment directly under rel at rev."""
    out = []
    for row in _git(root, "ls-tree", "-z", f"{rev}:{rel}").split(b"\0"):
        if row:
            meta, name = row.decode().split("\t", 1)
            kind, blob = meta.split()[1:3]
            if kind != "blob" or not name.endswith(SUFFIX):
                raise SystemExit(f"{rev}:{rel}: not a fragment: {name}")
            out.append((name, blob))
    return sorted(out)


def load_at(root: str, rev: str, rel: str) -> list[dict[str, Any]]:
    """The recipes a revision holds at rel, a fragment directory or one file, without a checkout."""
    kind = _git(root, "cat-file", "-t", f"{rev}:{rel}").decode().strip()
    if kind != "tree":
        return _as_list(loads(_git(root, "show", f"{rev}:{rel}").decode("utf-8")), f"{rev}:{rel}")
    blobs = _blobs(root, rev, rel)
    batch = _git(root, "cat-file", "--batch", data="".join(f"{b}\n" for _, b in blobs).encode())
    out: list[dict[str, Any]] = []
    at = 0
    for name, _blob in blobs:
        header_end = batch.index(b"\n", at)
        size = int(batch[at:header_end].split()[2])
        body = batch[header_end + 1:header_end + 1 + size]
        at = header_end + 1 + size + 1
        where = f"{rev}:{rel}/{name}"
        out.extend(_checked(name, _as_list(loads(body.decode("utf-8")), where), where))
    return out


def load_tree_at(root: str, rev: str) -> list[dict[str, Any]]:
    """The hub manifest of a revision, from before or after the split."""
    has_dir = subprocess.run(["git", "cat-file", "-e", f"{rev}:{FRAGMENTS_REL}"], cwd=root,
                             capture_output=True, check=False).returncode == 0
    return load_at(root, rev, FRAGMENTS_REL if has_dir else LEGACY_REL)


def load_source(source: str) -> list[dict[str, Any]]:
    """The hub manifest of a checked-out tree, from before or after the split."""
    return load(default_manifest(os.path.join(source, "docs", "scripts")))


def digest(path: str) -> str:
    """sha256 of one file's bytes, or of each fragment's name and bytes in load order."""
    h = hashlib.sha256()
    if not os.path.isdir(path):
        with open(path, "rb") as fh:
            return hashlib.file_digest(fh, "sha256").hexdigest()
    for name in fragment_files(path):
        with open(os.path.join(path, name), "rb") as fh:
            h.update(name.encode() + b"\0" + fh.read() + b"\0")
    return h.hexdigest()


def dump_text(entries: Sequence[Mapping[str, Any]]) -> str:
    """The one on-disk spelling: one-space indent, ASCII only, a final newline."""
    return json.dumps(list(entries), indent=1, ensure_ascii=True) + "\n"


def group(entries: Iterable[Mapping[str, Any]]) -> dict[str, list[Mapping[str, Any]]]:
    """Fragment name to its recipes, each fragment keeping the input order."""
    out: dict[str, list[Mapping[str, Any]]] = {}
    for entry in entries:
        out.setdefault(fragment_name(str(entry["target"])), []).append(entry)
    return out


def save(directory: str, entries: Sequence[Mapping[str, Any]]) -> list[str]:
    """Write the recipes as fragments and drop fragments left empty; returns the names written or removed."""
    os.makedirs(directory, exist_ok=True)
    want = group(entries)
    touched = []
    for name in fragment_files(directory):
        if name not in want:
            os.unlink(os.path.join(directory, name))
            touched.append(name)
    for name, rows in want.items():
        path, text = os.path.join(directory, name), dump_text(rows)
        if os.path.exists(path):
            with open(path, encoding="utf-8") as fh:
                if fh.read() == text:
                    continue
        tmp = path + ".tmp"
        with open(tmp, "w", encoding="utf-8", newline="\n") as fh:
            fh.write(text)
        os.replace(tmp, path)
        touched.append(name)
    return sorted(touched)


def main(argv: list[str] | None = None) -> int:
    """dump: print the recipes as one JSON list; count: print how many there are."""
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("cmd", choices=("dump", "count"))
    ap.add_argument("manifest", nargs="?", help="a fragment directory or one file (default: the hub's)")
    args = ap.parse_args(argv)
    entries = load(args.manifest or default_manifest())
    sys.stdout.write(dump_text(entries) if args.cmd == "dump" else f"{len(entries)}\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
