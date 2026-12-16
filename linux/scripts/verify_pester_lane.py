#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""A Pester suite whose It, Describe or Context runs only on Windows carries the Windows-lane marker.

Without it a Linux mutation shard proves the suite's recipes with those tests skipped, so a mutant they kill survives.
Windows-only means: inside `if ($IsWindows)`, in the else of `if (-not $IsWindows)`, after an `if (-not $IsWindows)
{ return }` in the same block, or with `-Skip:(-not $IsWindows)`. Does NOT cover: an assertion inside an It that
tests $IsWindows, a variable holding $IsWindows, $IsLinux or $IsMacOS, Set-ItResult -Skipped, a suite outside
windows/scripts/tests, and a marked suite whose Linux-only tests the Windows job skips.
docs/mutation-gate-windows-lane.md#the-lane-marker-gate-pester-lane
"""
from __future__ import annotations

import argparse
import os
import re
import sys
from collections.abc import Iterator

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gate_scope

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SUITES = os.path.join("windows", "scripts", "tests")
MARKER = re.compile(r"^# mutation-gate: runs on the Windows lane$", re.MULTILINE)
DOC = "docs/mutation-gate-windows-lane.md#the-lane-marker-gate-pester-lane"
# A test block is a Pester keyword at a statement start followed by its name or a parameter.
BLOCK = re.compile(r"(?:^|(?<=[;{(]))[ \t]*(It|Describe|Context)[ \t]+(?=['\"$-])", re.IGNORECASE | re.MULTILINE)
IF = re.compile(r"(?<![\w$-])(if|elseif)[ \t]*\(", re.IGNORECASE)
ELSE = re.compile(r"\s*else\b\s*\{", re.IGNORECASE)
WIN = re.compile(r"\$IsWindows\b", re.IGNORECASE)
NEGATED = re.compile(r"^\s*(?:-not\s+|!\s*)\(?\s*\$IsWindows\s*\)?\s*$", re.IGNORECASE)
SKIP = re.compile(r"-Skip\s*:\s*\$?\(\s*(?:-not\s+|!\s*)\(?\s*\$IsWindows\b", re.IGNORECASE)
RETURN_ONLY = re.compile(r"^\s*return\s*;?\s*$", re.IGNORECASE)

type Span = tuple[int, int, int]


def _skip_string(text: str, i: int, quote: str) -> int:
    """Index after the string opening at i; '' or "" inside it is an escaped quote, and a backtick escapes in "."""
    i += 1
    while i < len(text):
        c = text[i]
        if c == "`" and quote == '"':
            i += 2
            continue
        if c == quote:
            if text[i + 1:i + 2] == quote:
                i += 2
                continue
            return i + 1
        if quote == '"' and text.startswith("$(", i):
            i = _skip_code(text, i + 2, ")")
            continue
        i += 1
    return i


def _skip_here(text: str, i: int) -> int:
    """Index after the here-string whose @' or @" opens at i: it ends at a line starting with '@ or "@."""
    end = re.compile("^" + re.escape(text[i + 1] + "@"), re.MULTILINE).search(text, i + 2)
    return end.end() if end else len(text)


def _skip_code(text: str, i: int, closer: str) -> int:
    """Index after the closer that balances code starting at i, stepping over strings and comments."""
    depth = 0
    while i < len(text):
        nxt = _skip_token(text, i)
        if nxt != i:
            i = nxt
            continue
        c = text[i]
        if c in "({[":
            depth += 1
        elif c in ")}]":
            if depth == 0 and c == closer:
                return i + 1
            depth -= 1
        i += 1
    return i


def _skip_token(text: str, i: int) -> int:
    """Index after the string, here-string or comment starting at i, or i itself."""
    if text.startswith(("@'", '@"'), i) and text[i + 2:i + 3] in ("\n", "\r"):
        return _skip_here(text, i)
    if text[i] in "'\"":
        return _skip_string(text, i, text[i])
    if text.startswith("<#", i):
        end = text.find("#>", i + 2)
        return len(text) if end < 0 else end + 2
    if text[i] == "#" and (i == 0 or text[i - 1] in " \t\r\n;{("):
        end = text.find("\n", i)
        return len(text) if end < 0 else end
    return i


def mask(text: str) -> str:
    """The source with every string, here-string and comment blanked, newlines kept, so lines and braces stay put."""
    out = list(text)
    i = 0
    while i < len(text):
        nxt = _skip_token(text, i)
        if nxt == i:
            i += 1
            continue
        for k in range(i + 1, nxt - 1):
            if out[k] not in "\r\n":
                out[k] = " "
        i = nxt
    return "".join(out)


def _block_after(code: str, i: int) -> tuple[int, int] | None:
    """(start, end) of the brace block that follows i past whitespace, or None."""
    m = re.compile(r"\s*\{").match(code, i)
    if not m:
        return None
    return m.end() - 1, _skip_code(code, m.end(), "}")


def _else_of(code: str, end: int) -> tuple[int, int] | None:
    """The else block of an if whose last branch closed at end, past any elseif."""
    while True:
        m = re.compile(r"\s*elseif\s*\(", re.IGNORECASE).match(code, end)
        if not m:
            break
        branch = _block_after(code, _skip_code(code, m.end(), ")"))
        if not branch:
            return None
        end = branch[1]
    m = ELSE.match(code, end)
    return (m.end() - 1, _skip_code(code, m.end(), "}")) if m else None


def windows_only(code: str) -> Iterator[Span]:
    """(start, end, condition offset) of each region only Windows runs."""
    for m in IF.finditer(code):
        close = _skip_code(code, m.end(), ")")
        cond = code[m.end():close - 1]
        then = _block_after(code, close)
        if not then or not WIN.search(cond):
            continue
        if not NEGATED.match(cond):
            yield then[0], then[1], m.start()
            continue
        other = _else_of(code, then[1])
        if other:
            yield other[0], other[1], m.start()
        if m.group(1).lower() == "if" and RETURN_ONLY.match(code[then[0] + 1:then[1] - 1]):
            yield then[1], _skip_code(code, then[1], "}"), m.start()


def _line(code: str, offset: int) -> int:
    return code.count("\n", 0, offset) + 1


def findings(text: str) -> list[tuple[int, str]]:
    """(line, why) for each test block only Windows runs, one per region or skipped block."""
    code = mask(text)
    found: dict[int, tuple[int, str]] = {}
    regions = list(windows_only(code))
    for m in BLOCK.finditer(code):
        start = m.start(1)
        brace = code.find("{", start)
        head = code[start:brace if brace >= 0 else len(code)]
        if SKIP.search(head):
            found.setdefault(start, (_line(code, start), f"{m.group(1)} -Skip:(-not $IsWindows)"))
            continue
        for lo, hi, cond in regions:
            if lo < start < hi:
                found.setdefault(cond, (_line(code, start), f"{m.group(1)} under the $IsWindows test on line {_line(code, cond)}"))
                break
    return sorted(found.values())


def scan(root: str) -> tuple[int, list[str]]:
    """(suites read, one finding per line) over the top-level suites under windows/scripts/tests."""
    folder = os.path.join(root, SUITES)
    names = sorted(n for n in os.listdir(folder) if n.endswith(".Tests.ps1")) if os.path.isdir(folder) else []
    problems = []
    for name in names:
        with open(os.path.join(folder, name), encoding="utf-8-sig", errors="replace") as fh:
            text = fh.read()
        if MARKER.search(text):
            continue
        rel = f"{SUITES}/{name}".replace(os.sep, "/")
        problems += [f"{rel}:{line}: {why} runs only on Windows" for line, why in findings(text)]
    return len(names), problems


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--root", help="checkout to grade (default: this one)")
    args = ap.parse_args()
    try:
        root = gate_scope.resolve_root(args.root, ROOT)
    except gate_scope.ScopeError as exc:
        print(f"pester-lane: {exc}", file=sys.stderr)
        return 2
    count, problems = scan(root)
    if count == 0:
        print(f"pester-lane: no *.Tests.ps1 under {SUITES} in {root}; a gate that reads nothing must not pass", file=sys.stderr)
        return 1
    if problems:
        print("\n".join(problems))
        print(f"\n{len(problems)} Windows-only test block(s) in suite(s) without '# mutation-gate: runs on the Windows lane'.\n"
              "A Linux mutation shard skips them, so a mutant only they kill survives. Fix: make the test run on every\n"
              f"host, or move it to a suite that carries the marker right after #requires. See {DOC}", file=sys.stderr)
        return 1
    print(f"pester-lane: {count} suite(s), every Windows-only test block sits in a marked suite")
    return 0


if __name__ == "__main__":
    sys.exit(main())
