"""Git merge driver for the files parallel branches only append to; see docs/parallel-branch-merges.md#what-the-driver-does."""

from __future__ import annotations

import os
import re
import subprocess
import sys
import tempfile
from collections.abc import Callable

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import strict_json  # noqa: E402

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


def common_prefix(a: str, b: str) -> int:
    lo, hi = 0, min(len(a), len(b))
    while lo < hi:
        mid = (lo + hi + 1) // 2
        if a[:mid] == b[:mid]:
            lo = mid
        else:
            hi = mid - 1
    return lo


def insertions(base: str, side: str) -> dict[int, str]:
    """Each line start k of base where side is base with one whole-line block inserted at k."""
    grown = len(side) - len(base)
    if grown <= 0:
        return {}
    hi = common_prefix(base, side)
    lo = len(base) - common_prefix(base[::-1], side[::-1])
    found = {}
    for k in range(max(lo, 0), hi + 1):
        block = side[k:k + grown]
        # A block that does not end a line would join the next one: that is an edit, not an append.
        if (k == 0 or base[k - 1] == "\n") and block.endswith("\n"):
            found[k] = block
    return found


Accept = Callable[[str, str, str, str], bool]


def append_both(base: str, ours: str, theirs: str, accept: Accept) -> str | None:
    """Both sides' blocks at their shared insertion point, ours first, or None when they share none."""
    mine, other = insertions(base, ours), insertions(base, theirs)
    for k in sorted(mine.keys() & other.keys(), reverse=True):
        merged = base[:k] + mine[k] + other[k] + base[k:]
        if accept(base, ours, theirs, merged):
            return merged
    return None


def any_text(*_texts: str) -> bool:
    return True


def entries_appended(base: str, ours: str, theirs: str, merged: str) -> bool:
    """The merge is base's entries, then ours' new ones, then theirs', every id once."""
    try:
        old, mine, other, both = (strict_json.loads(t) for t in (base, ours, theirs, merged))
        ids = [e["id"] for e in both]
        return both == mine + other[len(old):] and len(set(ids)) == len(ids)
    except (ValueError, TypeError, KeyError):
        return False


def appended_text(accept: Accept) -> Callable[[str, str, str, str], str | None]:
    return lambda base, ours, theirs, _marker: append_both(base, ours, theirs, accept)


def totals_masked(base: str, ours: str, theirs: str, marker: str) -> str | None:
    """Merge with the derived totals masked, then keep ours'; the merge-commit hook re-checks them."""
    kept = TOTALS.findall(ours)
    if len(kept) != 1:
        return None
    rc, merged = merge_file(*(TOTALS.sub(MASK, t) for t in (base, ours, theirs)), marker)
    if rc or merged.count(MASK) != 1:
        return None
    return merged.replace(MASK, TOTALS.search(ours).group(0))


RESOLVERS = {
    "CHANGELOG.md": appended_text(any_text),
    "docs/scripts/mutations.json": appended_text(entries_appended),
    "docs/mutation-gate.md": totals_masked,
}


def main(argv: list[str]) -> int:
    """argv: %O %A %B %P %L; writes the result to %A, exit 1 leaves git's own conflict there."""
    base_path, ours_path, theirs_path, path, marker = argv
    base, ours, theirs = read(base_path), read(ours_path), read(theirs_path)
    rc, text = merge_file(base, ours, theirs, marker)
    if rc == 0:
        write(ours_path, text)
        return 0
    resolve = RESOLVERS.get(path.replace(os.sep, "/"))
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
