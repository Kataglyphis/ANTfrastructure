"""Git merge driver for the files parallel branches only append to; see docs/parallel-branch-merges.md#what-the-driver-does."""

from __future__ import annotations

import os
import re
import subprocess
import sys
import tempfile
from collections.abc import Callable

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import strict_json

TOTALS = re.compile(r"\*\*(\d+) entries\*\* over \*\*(\d+) distinct test commands\*\*")
MASK = "**# entries** over **# distinct test commands**"


def read(path: str) -> str:
    with open(path, encoding="utf-8", newline="") as fh:
        return fh.read()


def write(path: str, text: str) -> None:
    with open(path, "w", encoding="utf-8", newline="") as fh:
        fh.write(text)


def merge_file(base: str, ours: str, theirs: str, marker: str) -> tuple[int, str]:
    """git merge-file over three texts: (number of conflicts, merged text with markers)."""
    with tempfile.TemporaryDirectory() as tmp:
        paths = []
        for name, text in (("ours", ours), ("base", base), ("theirs", theirs)):
            paths.append(os.path.join(tmp, name))
            write(paths[-1], text)
        run = subprocess.run(["git", "merge-file", "-p", f"--marker-size={marker}", "-L", "ours", "-L", "base",
                              "-L", "theirs", *paths], capture_output=True, check=False)
    if run.returncode < 0 or run.returncode > 127:
        raise SystemExit(f"merge-append-only: git merge-file failed: {run.stderr.decode(errors='replace')}")
    return run.returncode, run.stdout.decode("utf-8")


HUNK = re.compile(r"^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@", re.MULTILINE)
SENTINEL = "merge-append-only: both sides' inserted lines go here\n"


def lines(text: str) -> list[str]:
    """Lines split on LF only, ends kept: str.splitlines also splits on characters JSON strings may hold."""
    parts = text.split("\n")
    return [p + "\n" for p in parts[:-1]] + ([parts[-1]] if parts[-1] else [])


def insertions(base: str, side: str) -> dict[int, tuple[int, list[str]]]:
    """Pure line insertions of side over base: base line they follow -> (index in side, the lines)."""
    with tempfile.TemporaryDirectory() as tmp:
        paths = [os.path.join(tmp, "base"), os.path.join(tmp, "side")]
        write(paths[0], base)
        write(paths[1], side)
        diff = subprocess.run(["git", "diff", "--no-index", "--no-color", "--no-ext-diff", "-U0",
                               "--diff-algorithm=myers", "--indent-heuristic", *paths],
                              capture_output=True, check=False).stdout.decode("utf-8")
    side_lines = lines(side)
    found = {}
    for after, old_count, start, count in HUNK.findall(diff):
        if old_count == "0":
            first = int(start) - 1
            found[int(after)] = (first, side_lines[first:first + int(count or 1)])
    return found


def union_at(base: str, sides: tuple[str, str], at: int, blocks: tuple[tuple[int, list[str]], ...],
             marker: str) -> str | None:
    """Merge everything but the two insertions after base line `at`, then put both there, ours first."""
    if any(SENTINEL in t for t in (base, *sides)):
        return None
    stripped = []
    for text, (first, block) in zip(sides, blocks):
        side_lines = lines(text)
        stripped.append("".join(side_lines[:first] + [SENTINEL] + side_lines[first + len(block):]))
    base_lines = lines(base)
    rc, merged = merge_file("".join(base_lines[:at] + [SENTINEL] + base_lines[at:]), *stripped, marker)
    if rc or merged.count(SENTINEL) != 1:
        return None
    return merged.replace(SENTINEL, "".join(blocks[0][1] + blocks[1][1]))


Accept = Callable[[str, str, str], bool]


def append_both(base: str, ours: str, theirs: str, marker: str, accept: Accept) -> str | None:
    """Both sides' lines inserted at one shared base line, ours first, the rest merged as git would."""
    mine, other = insertions(base, ours), insertions(base, theirs)
    for at in sorted(mine.keys() & other.keys(), reverse=True):
        merged = union_at(base, (ours, theirs), at, (mine[at], other[at]), marker)
        if merged is not None and accept(ours, theirs, merged):
            return merged
    return None


def any_text(*_texts: str) -> bool:
    return True


def entries_from_one_side(ours: str, theirs: str, merged: str) -> bool:
    """Every merged entry is ours' or theirs' version of its id, and every id of both sides is there once."""
    try:
        mine, other, both = (strict_json.loads(t) for t in (ours, theirs, merged))
        by_id = ({e["id"]: e for e in mine}, {e["id"]: e for e in other})
        ids = [e["id"] for e in both]
        return (sorted(ids) == sorted(by_id[0].keys() | by_id[1].keys())
                and all(e in (by_id[0].get(e["id"]), by_id[1].get(e["id"])) for e in both))
    except (ValueError, TypeError, KeyError):
        return False


def appended_text(accept: Accept) -> Callable[[str, str, str, str], str | None]:
    return lambda base, ours, theirs, marker: append_both(base, ours, theirs, marker, accept)


def totals_masked(base: str, ours: str, theirs: str, marker: str) -> str | None:
    """Merge with the derived totals masked, then keep ours'; the merge-commit hook re-checks them."""
    kept = TOTALS.search(ours)
    if kept is None or len(TOTALS.findall(ours)) != 1:
        return None
    rc, merged = merge_file(*(TOTALS.sub(MASK, t) for t in (base, ours, theirs)), marker)
    if rc or merged.count(MASK) != 1:
        return None
    return merged.replace(MASK, kept.group(0))


RESOLVERS = {
    "CHANGELOG.md": appended_text(any_text),
    "docs/mutation-gate.md": totals_masked,
}
FRAGMENT_DIR = "docs/scripts/mutations.d/"


def resolver(path: str) -> Callable[[str, str, str, str], str | None] | None:
    """The resolver for a path; every mutation fragment shares one, since each is a JSON list of recipes."""
    if path.startswith(FRAGMENT_DIR) and path.endswith(".json"):
        return appended_text(entries_from_one_side)
    return RESOLVERS.get(path)


def main(argv: list[str]) -> int:
    """argv: %O %A %B %P %L; writes the result to %A, exit 1 leaves git's own conflict there."""
    base_path, ours_path, theirs_path, path, marker = argv
    base, ours, theirs = read(base_path), read(ours_path), read(theirs_path)
    rc, text = merge_file(base, ours, theirs, marker)
    if rc == 0:
        write(ours_path, text)
        return 0
    resolve = resolver(path.replace(os.sep, "/"))
    resolved = resolve(base, ours, theirs, marker) if resolve else None
    if resolved is None:
        write(ours_path, text)
        print(f"merge-append-only: {path}: not a pure append on both sides; resolve the conflict by hand",
              file=sys.stderr)
        return 1
    write(ours_path, resolved)
    print(f"merge-append-only: {path}: kept both sides' appended text, ours first", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
