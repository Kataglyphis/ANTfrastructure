#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""The README rule: a root README.md of at most 100 lines, 700 words and 160 characters a line, or its census rows.

Also its shape: at most six Highlights bullets, one paragraph before the first section, and no section beyond
the template's four, or the repository's row in the hub's readme-structure.census, which only falls.

Usage: verify_readme_length.py [--root DIR] [--census FILE] [--write | --seed]
docs/code-quality-tooling.md#readme-length-readme-length
"""
from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
from pathlib import Path
from typing import TypeAlias

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gate_scope
from verify_doc_prose import Census, CensusError, CensusSpec, load_census, render

HUB = Path(__file__).resolve().parents[2]
HUB_CENSUS = Path("docs/scripts/readme-length.census")
CONSUMER_CENSUS = Path("readme-length.census")
README = "README.md"
LIMIT = 100
WIDTH = 160
LIMITS = {"words": 700, "long-lines": 0, "overflow": 0}
SPEC = CensusSpec("# <page> | <metric> | <value>: a value may only fall, and a row at its limit goes. "
                  "verify_readme_length.py --write lowers the rows.", tuple(LIMITS), frozenset(LIMITS))
RULE = "https://github.com/Kataglyphis/ANTfrastructure/blob/develop/docs/repository-family.md#the-readme-rule"

# The README's shape, graded against the hub's census so a consumer needs no file of its own to start.
STRUCTURE_CENSUS = HUB / "docs/scripts/readme-structure.census"
SHAPE_LIMITS = {"highlights": 6, "paragraphs": 1, "sections": 0}
SHAPE_SPEC = CensusSpec("# <repository> | <metric> | <value>: a README's shape may not grow past its row; "
                        "a repository without one meets the README rule. Lower a row when a README improves.",
                        tuple(SHAPE_LIMITS), frozenset(SHAPE_LIMITS))
SECTIONS = frozenset({"Highlights", "Quick start", "Documentation", "Contributing and contact"})
FENCE = re.compile(r"^\s{0,3}(```|~~~)")

# Exempt from words and width: a line of badges, and a line that is one link (also in a list item or as a definition).
IMAGE = r"!\[[^\]]*\]\([^)]*\)"
LINK = r"\[[^\]]*\]\([^)]*\)"
BADGE_LINE = re.compile(rf"^\s*(?:(?:\[{IMAGE}\]\([^)]*\)|{IMAGE})\s*)+$")
LINK_LINE = re.compile(rf"^\s*(?:[-*+]\s+)?(?:{LINK}|<https?://[^>\s]+>|https?://\S+|\[[^\]]+\]:\s+\S+)\s*$")
WORD = re.compile(r"[^\W_]")
# The generated badge block, markers included, is one line toward the limit and counts neither words nor width.
BLOCK = ("<!-- readme-badges:start -->", "<!-- readme-badges:end -->")
# A line of links only, as the header's "[Docs site](…) · [Releases](…)".
LINK_ROW = re.compile(rf"^(?:{LINK}\s*(?:·\s*)?)+$")

Values: TypeAlias = dict[str, int]


def count_lines(path: Path) -> int:
    """Lines as an editor numbers them: a last line without a newline still counts."""
    data = path.read_bytes()
    return data.count(b"\n") + (1 if data and not data.endswith(b"\n") else 0)


def blocks(lines: list[str]) -> list[range]:
    """Each badge block, from its start marker to the next end marker, as line numbers; an unterminated one is none."""
    found: list[range] = []
    start = None
    for number, line in enumerate(lines, 1):
        if line.strip() == BLOCK[0] and start is None:
            start = number
        elif line.strip() == BLOCK[1] and start is not None:
            found.append(range(start, number + 1))
            start = None
    return found


def folded(count: int, text: str) -> int:
    """The line count with each badge block as one line."""
    return count - sum(len(block) - 1 for block in blocks(text.split("\n")))


def measure(text: str) -> tuple[Values, list[tuple[int, int]]]:
    """Words, and the lines over WIDTH as (number, characters); exempt lines count for neither."""
    words = 0
    wide: list[tuple[int, int]] = []
    lines = [raw.rstrip("\r") for raw in text.split("\n")]
    inside = {number for block in blocks(lines) for number in block}
    for number, line in enumerate(lines, 1):
        if number in inside or BADGE_LINE.match(line) or LINK_LINE.match(line):
            continue
        words += sum(1 for token in line.split() if WORD.search(token))
        if len(line) > WIDTH:
            wide.append((number, len(line)))
    return {"words": words, "long-lines": len(wide), "overflow": sum(n - WIDTH for _, n in wide)}, wide


def shape(text: str) -> Values:
    """Highlights bullets, paragraphs before the first section, and sections the template does not name."""
    fenced, section, before = False, None, []
    values = dict.fromkeys(SHAPE_LIMITS, 0)
    for line in text.split("\n"):
        if FENCE.match(line):
            fenced = not fenced
        elif fenced:
            continue
        elif line.startswith("## "):
            section = line[3:].strip()
            values["sections"] += section not in SECTIONS
        elif section is None:
            before.append(line.strip())
        elif section == "Highlights" and line.startswith(("- ", "* ")):
            values["highlights"] += 1
    values["paragraphs"] = _paragraphs(before)
    return values


def _paragraphs(lines: list[str]) -> int:
    """Prose paragraphs among lines: HTML blocks, headings, badges and lines of links only are none.

    An HTML block runs from a line opening with '<' to the next blank line, as in CommonMark, so a
    tagline wrapped inside the header's <h4> is no paragraph.
    """
    count, inside, html = 0, False, False
    for line in lines:
        html = bool(line) and (html or line.startswith("<"))
        prose = (bool(line) and not html and not line.startswith(("#", "![", "[!["))
                 and not LINK_ROW.match(line) and not LINK_LINE.match(line) and not BADGE_LINE.match(line))
        count += prose and not inside
        inside = prose
    return count


def repository(root: Path) -> str:
    """The repository's name: its origin remote's last path segment, else its directory's name."""
    try:
        url = subprocess.run(["git", "-C", str(root), "remote", "get-url", "origin"],
                             capture_output=True, text=True, check=True).stdout.strip()
    except (OSError, subprocess.CalledProcessError):
        return root.name
    name = url.rstrip("/").rsplit("/", 1)[-1].removesuffix(".git")
    return name or root.name


def grade_shape(name: str, values: Values, census: Census) -> list[str]:
    """Each shape figure at or under its row, or its limit without one; a fall passes and asks for a lower row."""
    problems = []
    for metric, now in values.items():
        cap = census.get((name, metric), SHAPE_LIMITS[metric])
        if now > cap:
            held = f"its row's {cap:g} in readme-structure.census" if (name, metric) in census else f"the {cap:g} allowed"
            problems.append(f"{README}: {metric} is {now}, over {held}; move the detail to a docs page")
        elif (name, metric) in census and now < cap:
            print(f"readme-length: {name}'s {metric} fell from {cap:g} to {now}; lower its row in the hub's "
                  "docs/scripts/readme-structure.census")
    return problems


def lowered(census: Census, values: Values) -> Census:
    """Each row moved down to its measurement; a row at or under its limit, or of another page, goes."""
    rows: Census = {key: min(was, values[key[1]]) for key, was in census.items() if key[0] == README}
    return {key: value for key, value in rows.items() if value > LIMITS[key[1]]}


def grade(values: Values, census: Census) -> list[str]:
    """A figure with a row rides it, one without meets its limit, and a row with nothing to hold fails."""
    problems = [f"{page}: the {metric} row holds nothing (another page, or at its limit); --write deletes it"
                for (page, metric), was in sorted(census.items()) if page != README or was <= LIMITS[metric]]
    for metric, now in values.items():
        was = census.get((README, metric))
        if was is None:
            if now > LIMITS[metric]:
                problems.append(f"{README}: {metric} is {now}, over the {LIMITS[metric]} "
                                "a README without a row may have")
        elif now > was:
            problems.append(f"{README}: {metric} grew from {was:g} to {now}; move the detail to a docs page")
        elif now < was:
            problems.append(f"{README}: {metric} fell from {was:g} to {now}; lower its row in this commit (--write)")
    return problems


def seed(census_path: Path, values: Values) -> None:
    """A first census: one row for each figure over its limit, so a README within them gets none."""
    if census_path.exists():
        raise CensusError(f"{census_path} exists; --seed writes a first census only, --write lowers this one")
    seeded: Census = {(README, m): float(v) for m, v in values.items() if v > LIMITS[m]}
    census_path.write_text(render(seeded, SPEC), encoding="utf-8")
    print(f"readme-length: seeded {census_path}")


def run(root: Path, census_path: Path, hub: bool, args: argparse.Namespace) -> int:
    readme = root / README
    print(f"=== README length (at most {LIMIT} lines, {LIMITS['words']} words, {WIDTH} characters a line) ===",
          flush=True)
    if not readme.is_file():
        sys.stderr.write(f"FAIL: no README.md at {root}; every repository has one (the README rule: {RULE})\n")
        return 1
    text = readme.read_text(encoding="utf-8", errors="replace")
    count = folded(count_lines(readme), text)
    values, wide = measure(text)
    over = f"{README} is {count} lines, over the {LIMIT} the README rule allows, badges included (the badge block is one)"
    problems = [] if count <= LIMIT else [over]
    if args.seed:
        seed(census_path, values)
    if not census_path.exists():
        if hub:
            raise CensusError(f"{census_path} is missing; the hub grades its README against it")
        print(f"readme-length: words and width OFF for {root} until {census_path.name} exists; --seed writes it")
    else:
        census = load_census(census_path, SPEC)
        if args.write:
            census = lowered(census, values)
            census_path.write_text(render(census, SPEC), encoding="utf-8")
        problems += grade(values, census)
    name = repository(root)
    figures = shape(text)
    shape_census = args.structure_census or STRUCTURE_CENSUS
    if shape_census.is_file():
        problems += grade_shape(name, figures, load_census(shape_census, SHAPE_SPEC))
    print(f"{README} is {count} lines, {values['words']} words, {values['long-lines']} line(s) over {WIDTH} characters")
    print(f"{README} has {figures['highlights']} highlight(s), {figures['paragraphs']} paragraph(s) before its first "
          f"section and {figures['sections']} section(s) the template does not name")
    for problem in problems:
        sys.stderr.write(f"FAIL: {problem}\n")
    if problems:
        sys.stderr.write("".join(f"      {README}:{n}: {chars} characters\n" for n, chars in wide))
        sys.stderr.write(f"      Move procedures, tables and history to docs/ and link them: {RULE}\n")
    return 1 if problems else 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=(__doc__ or "").splitlines()[0])
    parser.add_argument("--root", help="the repository to grade (default: this hub)")
    parser.add_argument("--census", type=Path, help="the census file (default: docs/scripts/readme-length.census in "
                                                    "the hub, <root>/readme-length.census in a consumer)")
    parser.add_argument("--structure-census", type=Path,
                        help="the shape census (default: this hub's docs/scripts/readme-structure.census)")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--write", action="store_true",
                      help="lower each row to its measurement; never raises or adds one")
    mode.add_argument("--seed", action="store_true",
                      help="write a first census: a row for each figure over its limit")
    args = parser.parse_args(argv)
    try:
        root = Path(gate_scope.resolve_root(args.root, str(HUB)))
        hub = gate_scope.is_hub(str(root), str(HUB))
        return run(root, args.census or root / (HUB_CENSUS if hub else CONSUMER_CENSUS), hub, args)
    except gate_scope.ScopeError as exc:
        return gate_scope.die(exc)
    except (CensusError, OSError) as exc:
        print(f"ERROR: readme-length: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
