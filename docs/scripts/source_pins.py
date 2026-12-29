"""The source-pins.txt rows that repeat versions.env and tool-pins.env; sync_versions.py writes and checks them."""

from __future__ import annotations

import sys
from pathlib import Path

from pin_rewrite import assert_write_within_root

SOURCE_PINS = "linux/scripts/03-media/build/onnxruntime/build/lib/source-pins.txt"

# Row name -> (tag key, commit key, mirror key); "" keeps the row's tag, or its fallbacks.
ROWS: dict[str, tuple[str, str, str]] = {
    "onnxruntime": ("ONNXRUNTIME_VERSION", "ONNXRUNTIME_WINDOWS_SOURCE_COMMIT", "ONNXRUNTIME_MIRROR_REPO"),
    "onnxruntime-genai": (
        "ONNXRUNTIME_GENAI_VERSION",
        "ONNXRUNTIME_GENAI_WINDOWS_SOURCE_COMMIT",
        "ONNXRUNTIME_GENAI_MIRROR_REPO",
    ),
    "onnxruntime-extensions": ("", "ONNXRUNTIME_GENAI_EXTENSIONS_COMMIT", "ONNXRUNTIME_EXTENSIONS_MIRROR_REPO"),
    "llguidance": ("", "ONNXRUNTIME_GENAI_LLGUIDANCE_COMMIT", ""),
}


def _wanted(fields: list[str], versions: dict[str, str]) -> list[str]:
    """The row the pin files ask for: our mirror is the first fallback, the forks keep their order after it."""
    tag_key, commit_key, mirror_key = ROWS[fields[0]]
    tag = versions[tag_key] if tag_key else fields[1]
    commit = versions[commit_key]
    mirror = [versions[mirror_key]] if mirror_key else []
    forks = [url for url in fields[3].split() if url not in mirror]
    return [fields[0], tag, commit, " ".join([*mirror, *forks]), *fields[4:]]


def _sync(root: Path, versions: dict[str, str], write: bool) -> tuple[list[str], list[str]]:
    """(stale rows, problems); a missing key or a missing or repeated row is a problem in both modes."""
    path = root / SOURCE_PINS
    problems = [f"the pin files have no {k}" for keys in ROWS.values() for k in keys if k and not versions.get(k)]
    if problems:
        return [], problems
    with open(path, encoding="utf-8", newline="") as fh:
        lines = fh.read().splitlines(keepends=True)
    seen: dict[str, int] = {}
    stale = []
    for i, line in enumerate(lines):
        body = line.rstrip("\r\n")
        fields = body.split("|")
        if fields[0] not in ROWS or len(fields) < 4:
            continue
        seen[fields[0]] = seen.get(fields[0], 0) + 1
        want = _wanted(fields, versions)
        if fields != want:
            stale.append(f"{fields[0]}: {' '.join(fields[1:4])} -> {' '.join(want[1:4])}")
            lines[i] = "|".join(want) + line[len(body):]
    problems = [f"{SOURCE_PINS} has {seen.get(n, 0)} rows named {n}, not one" for n in ROWS if seen.get(n, 0) != 1]
    if write and stale and not problems:
        assert_write_within_root(root, path)
        with open(path, "w", encoding="utf-8", newline="") as fh:
            fh.write("".join(lines))
    return stale, problems


def check_source_pins(root: Path, versions: dict[str, str]) -> int:
    stale, problems = _sync(root, versions, write=False)
    for item in problems:
        print(item, file=sys.stderr)
    if stale:
        print("ORT source pins differ from the pin files:", file=sys.stderr)
        for item in stale:
            print(f"- {item}", file=sys.stderr)
        print("Run: python3 docs/scripts/sync_versions.py --write", file=sys.stderr)
    if stale or problems:
        return 1
    print("ORT source pins match the pin files.")
    return 0


def write_source_pins(root: Path, versions: dict[str, str]) -> int:
    stale, problems = _sync(root, versions, write=True)
    for item in problems:
        print(item, file=sys.stderr)
    if problems:
        return 1
    print(f"Synced ORT source pins: {', '.join(stale)}" if stale else "ORT source pins already match the pin files.")
    return 0
