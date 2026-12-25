# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""What the weekly reuse report reads beside Bash and PowerShell: each language's files and their comparable units.

docs/consumer-inventory.md#fleet-reuse-report
"""

from __future__ import annotations

import re
import sys
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "linux/scripts"))
import lang_units
import verify_hub_reuse as hub_reuse

Units = list[tuple[int, str]]
# CMake ignores the case of a command, and no function holds another one.
CMAKE_BLOCK = re.compile(r"^[ \t]*(function|macro)[ \t]*\(.*?^[ \t]*end\1[ \t]*\(", re.IGNORECASE | re.MULTILINE | re.DOTALL)
# A generator repeats itself on purpose, and its files say so at the top.
GENERATED = re.compile(r"\bdo not edit\b|\bshould not be edited\b", re.IGNORECASE)
HEAD_CHARS = 400
# `flutter create` writes these into every app without such a line.
FLUTTER_RUNNER = re.compile(r"(?:^|/)(?:windows/runner/(?:flutter_window|utils|win32_window)|linux/(?:runner/)?my_application)\.\w+$")


def _masked(path: Path, lang: str) -> tuple[str, list[str]]:
    text = path.read_text(encoding="utf-8", errors="replace")
    return lang_units.mask(text, lang, quotes=True), text.split("\n")


def _brace_units(path: Path, lang: str) -> Units:
    """Outermost functions, the rest cut at blank lines."""
    masked, raw = _masked(path, lang)
    spans = {first: first + count - 1 for _name, first, count in lang_units.functions(masked, lang)}
    return lang_units.chunks(masked.split("\n"), spans, raw)


def cpp_units(path: Path) -> Units:
    return _brace_units(path, "c-cpp")


def js_units(path: Path) -> Units:
    return _brace_units(path, "javascript")


def cmake_units(path: Path) -> Units:
    """Functions and macros, the rest cut at blank lines."""
    masked, raw = _masked(path, "cmake")
    spans = {masked.count("\n", 0, m.start()) + 1: masked.count("\n", 0, m.end()) + 1 for m in CMAKE_BLOCK.finditer(masked)}
    return lang_units.chunks(masked.split("\n"), spans, raw)


def written_by_a_tool(path: Path) -> bool:
    if FLUTTER_RUNNER.search(path.as_posix()):
        return True
    with path.open(encoding="utf-8", errors="replace") as handle:
        return GENERATED.search(handle.read(HEAD_CHARS)) is not None


@dataclass(frozen=True)
class Language:
    """Files that are indexed apart, so one language's numbers never move another's."""

    title: str
    globs: tuple[str, ...]
    read: Callable[[Path], Units]

    def files(self, root: Path, synced: set[str]) -> list[tuple[Path, str]]:
        """The tracked files, without the declared shared copies."""
        return hub_reuse.tracked_files(root, synced, tuple(f":(glob)**/{glob}" for glob in self.globs), lambda _name: self.title)


LANGUAGES = (
    Language("Python", ("*.py",), lang_units.py_units),
    Language("C and C++", ("*.c", "*.cc", "*.cpp", "*.h", "*.hpp", "*.ixx"), cpp_units),
    Language("CMake", ("CMakeLists.txt", "*.cmake"), cmake_units),
    Language("JavaScript", ("*.js", "*.mjs", "*.cjs"), js_units),
)
