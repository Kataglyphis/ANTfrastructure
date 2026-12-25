#!/usr/bin/env python3
# Copyright (c) 2026 Jonas Heinle
# SPDX-License-Identifier: MIT
"""The pieces the family's third-party notice tools share: native binaries, license texts, matching, dist metadata.

third_party_notices_tree.py stages the notices of an installed tree; a consumer's archive checker imports the same
helpers. docs/third-party-notices.md#third-party-notices
"""

from __future__ import annotations

import fnmatch
import re
from pathlib import Path, PurePosixPath
from typing import IO, TYPE_CHECKING

if TYPE_CHECKING:
    import email.message

ELF_MAGIC = b"\x7fELF"
PE_MAGIC = b"MZ"
# A license text past this is a wrong file, not a text; an archive member may be larger.
TEXT_LIMIT = 8 * 1024 * 1024
MEMBER_LIMIT = 16 * 1024 * 1024
TEXT_STEMS = ("LICEN", "COPYING", "NOTICE", "COPYRIGHT", "AUTHORS", "THIRDPARTYNOTICES")
TEXT_SUFFIXES = ("", ".txt", ".md", ".rst")
# The licenses that ask for the source, as docs/scripts/license_obligations.py has them.
SOURCE_LICENSE = re.compile(r"(?<![\w.])(?:[AL]?GPL|MPL|CPL)-|\bSleepycat\b")


class NoticeError(RuntimeError):
    """A shipped binary, license text or notice that cannot be accounted for."""


def native_kind(header: bytes) -> str | None:
    """'elf' or 'pe' by the first bytes, since a Linux executable has no suffix; None for anything else."""
    if header.startswith(ELF_MAGIC):
        return "elf"
    if header.startswith(PE_MAGIC):
        return "pe"
    return None


def read_env_file(path: Path) -> dict[str, str]:
    """KEY=VALUE lines the way versions.env writes them; comments and blank lines are skipped."""
    values: dict[str, str] = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        stripped = line.strip()
        if not stripped or stripped.startswith("#") or "=" not in stripped:
            continue
        key, value = stripped.split("=", 1)
        values[key.strip()] = value.strip().strip('"').strip("'")
    return values


def parse_pairs(items: list[str], what: str) -> dict[str, str]:
    """NAME=VALUE command-line pairs; anything else is refused with the option's name."""
    result: dict[str, str] = {}
    for item in items:
        if "=" not in item:
            msg = f"{what} needs NAME=VALUE: {item}"
            raise NoticeError(msg)
        key, value = item.split("=", 1)
        result[key] = value
    return result


def read_text(path: Path, owner: str, limit: int = TEXT_LIMIT) -> bytes:
    """A license text's bytes; a missing, dangling, empty or oversized one is refused."""
    if path.is_symlink() and not path.resolve().is_file():
        msg = f"{owner}: license text is a dangling link: {path}"
        raise NoticeError(msg)
    if not path.is_file():
        msg = f"{owner}: license text is missing: {path}"
        raise NoticeError(msg)
    data = path.read_bytes()
    if len(data) > limit or not data.strip():
        msg = f"{owner}: license text is empty or too large: {path}"
        raise NoticeError(msg)
    return data


def read_limited(archive: str, relative: str, stream: IO[bytes], limit: int = MEMBER_LIMIT) -> bytes:
    """One archive member's bytes, refused past the limit instead of read whole."""
    data = stream.read(limit + 1)
    if len(data) > limit:
        msg = f"{archive}: {relative} exceeds {limit} bytes"
        raise NoticeError(msg)
    return data


def name_matches(name: str, patterns: list[str], platform: str) -> bool:
    """A file name against shell patterns; Windows names compare case-insensitively, as its file system does."""
    if platform == "windows":
        return any(fnmatch.fnmatch(name.lower(), pattern.lower()) for pattern in patterns)
    return any(fnmatch.fnmatchcase(name, pattern) for pattern in patterns)


def path_matches(path: str, pattern: str) -> bool:
    """A package path against a shell pattern whose `*` stays in one directory, so `*.exe` is the root only."""
    return path.count("/") == pattern.count("/") and fnmatch.fnmatchcase(path, pattern)


def canonical(name: str) -> str:
    """PEP 503 normalization, so dist-info spellings of one distribution compare equal."""
    return re.sub(r"[-_.]+", "-", name).lower()


def license_of(metadata: email.message.Message) -> str:
    """A Python distribution's license: its SPDX expression, then a short License field, then trove classifiers."""
    expression = (metadata.get("License-Expression") or "").strip()
    if expression:
        return expression
    declared = (metadata.get("License") or "").strip()
    if declared and "\n" not in declared and len(declared) <= 80 and declared.upper() != "UNKNOWN":
        return declared
    classifiers = [
        c.split("::")[-1].strip() for c in metadata.get_all("Classifier") or [] if c.startswith("License ::")
    ]
    return ", ".join(classifiers) or "see its license text"


def is_license_text(entry: str) -> bool:
    """A path that names a license or notice text rather than code, such as LICENSE, COPYING.txt or NOTICE.md."""
    name = PurePosixPath(entry).name
    stem, dot, suffix = name.partition(".")
    plain = stem.upper().replace("-", "").replace("_", "")
    return plain.startswith(TEXT_STEMS) and (f"{dot}{suffix}".lower() in TEXT_SUFFIXES or "." not in name)
