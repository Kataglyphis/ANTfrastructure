#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""The owner lets Claude Code's agents free disk space on this host. See docs/automatic-reclaim.md#on-a-new-host"""

from __future__ import annotations

import argparse
import codecs
import json
import os
import re
import shutil
import sys
import tempfile
import time
from pathlib import Path
from typing import NamedTuple

CONTRACT = Path(__file__).resolve().parents[1] / "contracts/reclaim-permission.json"
HELP = """The owner runs this once per host, in a terminal of their own. An agent never runs it for itself.

It adds one text to autoMode.allow in Claude Code's user settings (~/.claude/settings.json), and replaces an
older version of that text. Nothing else in the file changes, and a copy of the old file stays beside it."""
# A list without it drops Claude Code's own rules.
DEFAULTS = "$defaults"
SPACE = re.compile(r"[ \t\r\n]*")
DECODER = json.JSONDecoder()


class Entry(NamedTuple):
    """One value of an object or a list and its place in the text; a list's values have no key."""

    key: str
    value: object
    start: int
    end: int


def skip(text: str, at: int) -> int:
    """The first place from `at` on that is no white space."""
    match = SPACE.match(text, at)
    return match.end() if match else at


def entries(text: str, at: int) -> list[Entry]:
    """Each value of the object or list that opens at `at`; the text is valid JSON."""
    keyed, found = text[at] == "{", []
    at = skip(text, at + 1)
    while text[at] not in "}]":
        key = ""
        if keyed:
            key, at = DECODER.raw_decode(text, at)
            at = skip(text, skip(text, at) + 1)
        value, end = DECODER.raw_decode(text, at)
        found.append(Entry(key, value, at, end))
        at = skip(text, end)
        if text[at] == ",":
            at = skip(text, at + 1)
    return found


def member(text: str, at: int, key: str) -> Entry | None:
    """The member `key` of the object that opens at `at`; of a repeated key the last one counts, as in every reader."""
    return next((entry for entry in reversed(entries(text, at)) if entry.key == key), None)


def insert(text: str, at: int, value: object, key: str = "") -> str:
    """The text with `value` in the object or list that opens at `at`, behind $defaults or else last, laid out like its neighbours."""
    found = entries(text, at)
    first = skip(text, at + 1)
    eol = "\r\n" if "\r\n" in text else "\n"
    root = skip(text, 0) + 1
    step = text[root : skip(text, root)].rpartition("\n")[2] or "  "
    line = text.rfind("\n", 0, at) + 1
    margin = eol + text[line : skip(text, line)]
    lead = text[at + 1 : first] if found else margin + step
    body = json.dumps(value, ensure_ascii=False, indent=step if "\n" in lead else None)
    body = (json.dumps(key) + ": " if key else "") + body.replace("\n", eol + lead.rpartition("\n")[2])
    if not found:
        return text[: at + 1] + lead + body + margin + text[first:]
    end = next((entry.end for entry in found if entry.value == DEFAULTS), found[-1].end)
    return text[:end] + "," + (lead or " ") + body + text[end:]


def grant(text: str, wanted: str, older: list[str]) -> str:
    """The settings with the permission in autoMode.allow; the same text when nothing is left to change."""
    if not isinstance(json.loads(text), dict):
        raise ValueError("it holds no JSON object")
    root = skip(text, 0)
    mode = member(text, root, "autoMode")
    if mode is None:
        return insert(text, root, {"allow": [DEFAULTS, wanted]}, "autoMode")
    if not isinstance(mode.value, dict):
        raise ValueError("autoMode is no object")
    allow = member(text, mode.start, "allow")
    if allow is None:
        return insert(text, mode.start, [DEFAULTS, wanted], "allow")
    if not isinstance(allow.value, list):
        raise ValueError("autoMode.allow is no list")
    found = entries(text, allow.start)
    stale = [index for index, entry in enumerate(found) if entry.value in older]
    if not stale:
        return text if wanted in allow.value else insert(text, allow.start, wanted)
    last = stale[-1]
    if wanted not in allow.value:
        text = text[: found[last].start] + json.dumps(wanted, ensure_ascii=False) + text[found[last].end :]
    elif last:
        text = text[: found[last - 1].end] + text[found[last].end :]
    else:
        text = text[: found[0].start] + text[found[1].start :]
    return grant(text, wanted, older)


def settings_file() -> Path:
    """Claude Code's user settings, at the place where Claude Code looks for them."""
    folder = os.environ.get("CLAUDE_CONFIG_DIR")
    return (Path(folder) if folder else Path.home() / ".claude") / "settings.json"


def save(path: Path, raw: bytes) -> None:
    """Writes the settings in place, so a link and the file's rights stay, after a copy of the old file."""
    if not path.exists():
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(raw)
        return
    # Opened before the copy is made, so settings that cannot be written leave no copy behind.
    with path.open("r+b") as settings:
        # A name nothing has yet, since a run in the same second would write over the earlier copy.
        handle, copy = tempfile.mkstemp(".bak", f"{path.name}.{time.strftime('%Y%m%d-%H%M%S')}.", path.parent)
        os.close(handle)
        shutil.copy2(path, copy)
        print(f"the old file is {copy}")
        settings.write(raw)
        settings.truncate()


def main() -> int:
    """Give the permission, or only say what is missing; 1 when the check finds a gap or the settings are unreadable."""
    parser = argparse.ArgumentParser(description=HELP, formatter_class=argparse.RawDescriptionHelpFormatter)
    only = parser.add_mutually_exclusive_group()
    only.add_argument("--dry-run", action="store_true", help="say what would change, and change nothing")
    only.add_argument("--check", action="store_true", help="name what this host lacks, or print nothing")
    arguments = parser.parse_args()
    contract = json.loads(CONTRACT.read_text(encoding="utf-8"))
    path = settings_file()
    # Without its folder Claude Code never ran here, so nobody needs the permission.
    if arguments.check and not path.parent.is_dir():
        return 0
    raw = path.read_bytes() if path.exists() else b""
    mark = codecs.BOM_UTF8 if raw.startswith(codecs.BOM_UTF8) else b""
    try:
        text = raw.removeprefix(mark).decode()
        # An empty file holds no settings, like a missing one.
        text = text if text.strip() else "{}\n"
        new = grant(text, contract["text"], contract["replaces"])
    except ValueError as error:
        print(f"{path} is not readable as Claude Code's settings, so it stays as it is: {error}")
        return 1
    held = json.loads(text).get("autoMode", {}).get("allow", [])
    older = any(old in held for old in contract["replaces"])
    if new == text:
        if not arguments.check:
            print(f"nothing to do: {path} has the permission")
        return 0
    if arguments.check:
        print(f"agents have {'an older' if older else 'no'} permission to free disk space here")
        return 1
    print(f"{'would ' if arguments.dry_run else ''}{'replace the older' if older else 'add the'} text in autoMode.allow of {path}:")
    print(f"\n{contract['text']}\n")
    if not arguments.dry_run:
        save(path, mark + new.encode())
        print("done")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except OSError as problem:
        sys.exit(f"nothing is granted: {problem}")
