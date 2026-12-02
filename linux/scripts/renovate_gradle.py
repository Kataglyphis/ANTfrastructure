#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""Gradle build scripts read as Groovy/Kotlin tokens, for the audit; it never reuses the locator's line regexes.

See docs/dependency-updates.md#how-one-value-gets-rewritten
"""
import re
from typing import TypedDict

_WORD = re.compile(r"[A-Za-z_$][\w$]*")
_COORD = re.compile(r"([\w.-]+):([\w.-]+):([^:@]*)(?::[\w.-]+)?(?:@[\w.-]+)?")


class GradleToken(TypedDict):
    kind: str
    text: str


GradleSite = tuple[tuple[int, str], str, int, int, str]


def _string_end(text: str, i: int) -> int:
    """The index of the quote closing the one-line string opening at i; `${...}` may not hold a quote."""
    quote = text[i]
    j = i + 1
    while j < len(text) and text[j] != "\n":
        if text[j] == "\\":
            j += 2
        elif text[j] == quote:
            return j
        elif quote == '"' and text.startswith("${", j):
            close = text.find("}", j)
            if close < 0 or any(q in text[j:close] for q in "\"'\n"):
                raise ValueError(f"the template opening at offset {j} is not one this reader can follow")
            j = close + 1
        else:
            j += 1
    raise ValueError(f"the {quote} string opening at offset {i} never closes on its line")


def _skip(text: str, i: int) -> int:
    """The index past whitespace or a comment at i, or i when neither starts there."""
    if text[i].isspace():
        return i + 1
    if text.startswith("//", i):
        end = text.find("\n", i)
        return len(text) if end < 0 else end
    if text.startswith("/*", i):
        end = text.find("*/", i + 2)
        if end < 0:
            raise ValueError(f"the comment opening at offset {i} never closes")
        return end + 2
    return i


def parse(text: str) -> list[GradleToken]:
    """Every string, word and operator character of a build script; comments and whitespace carry no meaning."""
    out: list[GradleToken] = []
    i = 0
    while i < len(text):
        if (after := _skip(text, i)) != i:
            i = after
        elif text.startswith(('"""', "'''"), i):
            end = text.find(text[i:i + 3], i + 3)
            if end < 0:
                raise ValueError(f"the triple-quoted text opening at offset {i} never closes")
            out.append({"kind": "text", "text": text[i + 3:end]})
            i = end + 3
        elif text[i] in "\"'":
            end = _string_end(text, i)
            out.append({"kind": "str", "text": text[i + 1:end]})
            i = end + 1
        elif word := _WORD.match(text, i):
            out.append({"kind": "word", "text": word.group()})
            i = word.end()
        else:
            out.append({"kind": "op", "text": text[i]})
            i += 1
    return out


def _is(tokens: list[GradleToken], i: int, kind: str, text: str | None = None) -> bool:
    return 0 <= i < len(tokens) and tokens[i]["kind"] == kind and text in (None, tokens[i]["text"])


def _plugin_version(tokens: list[GradleToken], i: int, dep: str) -> int | None:
    """The index of the version string of `id("<dep>") version "v"` starting at word i, or None."""
    j = i + 1 + _is(tokens, i + 1, "op", "(")
    if not (_is(tokens, i, "word", "id") and _is(tokens, j, "str", dep)):
        return None
    j += 1 + _is(tokens, j + 1, "op", ")")
    if not _is(tokens, j, "word", "version"):
        return None
    j += 1 + _is(tokens, j + 1, "op", "(")
    return j if _is(tokens, j, "str") else None


def _argument(tokens: list[GradleToken], i: int) -> bool:
    """A string at i passed to a call: after a word, or after `(` that follows one."""
    return _is(tokens, i - 1, "word") or (_is(tokens, i - 1, "op", "(") and _is(tokens, i - 2, "word"))


def declarations(tokens: list[GradleToken], dep: str) -> list[GradleSite]:
    """(path, leaf, start, end, why) for each plugin version or coordinate naming dep; a template cannot move."""
    out = []
    for i, token in enumerate(tokens):
        if (at := _plugin_version(tokens, i, dep)) is not None:
            leaf = tokens[at]["text"]
            out.append(((at, "text"), leaf, 0, len(leaf), _template(leaf)))
        coord = _COORD.fullmatch(token["text"]) if token["kind"] == "str" else None
        if coord and f"{coord.group(1)}:{coord.group(2)}" == dep and _argument(tokens, i):
            out.append(((i, "text"), token["text"], coord.start(3), coord.end(3), _template(coord.group(3))))
    return out


def _template(version: str) -> str:
    """Why a version that is a Groovy/Kotlin template, not a literal, may not move, or ""."""
    return "its version is a template, which a literal rewrite would break" if "$" in version else ""
