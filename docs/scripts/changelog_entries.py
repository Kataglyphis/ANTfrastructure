#!/usr/bin/env python3
"""One file per change in changelog.d/, so parallel branches never edit the same lines; see docs/changelog-entries.md#write-an-entry."""

from __future__ import annotations

import argparse
import datetime
import re
import sys
from pathlib import Path

FOLDER = "changelog.d"
NAME = re.compile(r"(\d{4}-\d\d-\d\d)-[a-z0-9]+(?:-[a-z0-9]+)*\.md")
HEADING = re.compile(r"(#{1,6}) +(\S.*)")
FENCE = re.compile(r"\s{0,3}(`{3,}|~{3,})")
LINK = re.compile(r"(\]\(<?)([^)\s>]+)")
ELSEWHERE = re.compile(r"[A-Za-z][A-Za-z0-9+.-]*:|[#/]")
UNRELEASED = re.compile(r"## (\[?)Unreleased\]?\s*", re.IGNORECASE)


def entry_files(root: Path) -> list[Path]:
    """Every file waiting in changelog.d/, oldest first."""
    folder = root / FOLDER
    return sorted(path for path in folder.iterdir() if path.name != ".gitkeep") if folder.is_dir() else []


def headings(lines: list[str]) -> list[tuple[int, int, str]]:
    """(line index, level, text) of each heading outside a code fence."""
    found, fence = [], ""
    for index, line in enumerate(lines):
        mark = FENCE.match(line)
        if mark and not fence:
            fence = mark[1]
        elif mark and line.strip().startswith(fence) and not line.strip().strip(fence[0]):
            fence = ""
        elif not fence and (match := HEADING.fullmatch(line.rstrip())):
            found.append((index, len(match[1]), match[2]))
    return found


def unreleased(lines: list[str]) -> int | None:
    """The line of the changelog's "Unreleased" heading; the hub has none, its sections are dated."""
    return next((index for index, line in enumerate(lines) if UNRELEASED.fullmatch(line)), None)


def problems(path: Path, by_date: bool) -> list[str]:
    """What keeps one entry from being joined."""
    name = NAME.fullmatch(path.name)
    if not name:
        return ["the name has to be YYYY-MM-DD-some-words.md, in small letters"]
    try:
        datetime.date.fromisoformat(name[1])
    except ValueError:
        return [f"{name[1]} is no date"]
    lines = path.read_text(encoding="utf-8").splitlines()
    found = headings(lines)
    if not found or found[0][:2] != (0, 1):
        return ["the first line has to be the entry's heading, with one #"]
    faults = ["only the first line is a heading with one #"] * any(level == 1 for _, level, _ in found[1:])
    if not any(line.strip() for line in lines[1:]):
        faults.append("it has a heading and no text")
    if by_date and not found[0][2].startswith(name[1]):
        faults.append(f"this changelog is ordered by date, so the heading starts with {name[1]}")
    faults += [f"the link {target} has to start with ../, since the text moves up into CHANGELOG.md"
               for _, target in LINK.findall("\n".join(lines)) if not target.startswith("../") and not ELSEWHERE.match(target)]
    return faults


def check(root: Path) -> list[str]:
    """One line per fault of every waiting entry."""
    changelog = root / "CHANGELOG.md"
    text = changelog.read_text(encoding="utf-8") if changelog.is_file() else ""
    by_date = unreleased(text.splitlines()) is None
    return [f"{FOLDER}/{path.name}: {fault}" for path in entry_files(root) for fault in problems(path, by_date)]


def section_lines(path: Path, level: int) -> list[str]:
    """An entry as CHANGELOG.md holds it: its headings at that file's level, its links from the root."""
    lines = path.read_text(encoding="utf-8").strip("\n").splitlines()
    for index, _, _ in headings(lines):
        lines[index] = "#" * (level - 1) + lines[index]
    return [LINK.sub(lambda match: match[1] + match[2].removeprefix("../"), line) for line in lines]


def next_section(lines: list[str], after: int) -> int:
    """The line of the first ## heading below the given line, or the end."""
    return next((index for index in range(after + 1, len(lines)) if lines[index].startswith("## ")), len(lines))


def text_start(lines: list[str], heading: int) -> int:
    """The first line with text below a heading."""
    return next((index for index in range(heading + 1, len(lines)) if lines[index].strip()), len(lines))


def insert(lines: list[str], at: int, block: list[str]) -> None:
    """Put a block before a line, with one blank line on each side."""
    before = [] if at == 0 or not lines[at - 1].strip() else [""]
    lines[at:at] = [*before, *block, *([""] if at < len(lines) else [])]


def insert_unreleased(lines: list[str], start: int, entry: list[str]) -> None:
    """Put an entry into the Unreleased section, under its own heading if that is there already."""
    end = next_section(lines, start)
    # "### Added" collects the lists of many entries.
    same = next((index for index in range(start, end) if lines[index].rstrip() == entry[0]), None)
    if same is None:
        insert(lines, text_start(lines, start), entry)
        return
    at, body = text_start(lines, same), "\n".join(entry[1:]).strip("\n").splitlines()
    if at < end and lines[at].startswith("- ") and body[0].startswith("- "):
        lines[at:at] = body
    else:
        insert(lines, at, body)


def joined(root: Path, text: str) -> str:
    """The changelog's text with every waiting entry in it, the newest first."""
    lines = text.splitlines()
    for path in entry_files(root):
        start = unreleased(lines)
        if start is None:
            insert(lines, next_section(lines, -1), section_lines(path, 2))
        else:
            insert_unreleased(lines, start, section_lines(path, 3))
    return "\n".join(lines).rstrip("\n") + "\n"


def released(text: str, version: str, date: str) -> str:
    """The text with "Unreleased" turned into the version's section and a new empty "Unreleased" above it."""
    lines = text.splitlines()
    start = unreleased(lines)
    if start is None:
        raise SystemExit("CHANGELOG.md has no Unreleased section to release")
    bracket = "[" in lines[start]
    lines[start + 1 : start + 1] = ["", f"## [{version}] - {date}" if bracket else f"## {version} — {date}"]
    return "\n".join(lines) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=("check", "show", "join"))
    parser.add_argument("--root", type=Path, default=Path.cwd())
    parser.add_argument("--version", help="join: also turn Unreleased into this version's section")
    parser.add_argument("--date", default=datetime.date.today().isoformat(), help="join: the version's date")
    args = parser.parse_args()
    if faults := check(args.root):
        print("\n".join(faults), file=sys.stderr)
        return 1
    if args.command == "check":
        return 0
    changelog = args.root / "CHANGELOG.md"
    entries = entry_files(args.root)
    text = joined(args.root, changelog.read_text(encoding="utf-8"))
    if args.command == "show":
        sys.stdout.write(text)
        return 0
    changelog.write_text(released(text, args.version, args.date) if args.version else text, encoding="utf-8", newline="\n")
    for path in entries:
        path.unlink()
    print(f"{len(entries)} entries joined into CHANGELOG.md")
    return 0


if __name__ == "__main__":
    sys.exit(main())
