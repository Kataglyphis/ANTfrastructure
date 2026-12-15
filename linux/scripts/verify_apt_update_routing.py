#!/usr/bin/env python3
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT
"""Fail on an `apt-get update` under linux/ that apt_update_retry does not run, outside the reasoned exceptions below.

Reads command text only: an update reached through a variable or an alias, or inside a double-quoted string (read as a message), is not seen. docs/shell-and-container-gates.md#apt-update-routing-apt-update-retry"""
import argparse
import os
import re
import sys
from collections.abc import Iterator, Sequence

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from verify_code_size import ROOT
from verify_code_size import subjects as code_subjects

UPDATE = re.compile(r"\bapt-get\s+update\b")
HELPER = "apt_update_retry"
# The text after the last of these starts the command the update belongs to.
SEPARATOR = re.compile(r"(?:;|&&|\|\||\||\$\(|`|\(|\{|\b(?:then|do|else)\s)")
# path -> (bare updates it may hold, why); the count must match, so a row only ever shrinks.
EXCEPTIONS: dict[str, tuple[int, str]] = {
    "linux/scripts/01-core/cross-apt.sh": (2, "frozen call shapes _apt_smart_system_update and cross_apt_update; apt-update-selection-tests.py pins them"),
    "linux/scripts/03-media/build/gstreamer/common/pre-setup.sh": (1, "frozen call shape _gst_system_apt_update behind _apt_refresh; apt-update-selection-tests.py pins it"),
    "linux/scripts/01-core/setup-host-deps.sh": (3, "host setup under sudo, never in an image build"),
    "linux/scripts/wsl-quality.sh": (1, "WSL host quality run, never in an image build"),
    "linux/scripts/ensure-pe-icon-test-tools.sh": (1, "host test tools, never in an image build"),
    "linux/scripts/install-gl-dispatch-libs.sh": (1, "host test libraries with their own install-and-update retry"),
    "linux/scripts/02-toolchain/bootstrap.sh": (1, "the fallback for a checkout without 01-core, where the helper does not exist"),
    "linux/scripts/02-toolchain/python/ci_packaging.sh": (1, "consumer CI runner packaging, never in an image build"),
    "linux/scripts/lib/app-packaging.sh": (1, "consumer app packaging on a runner, never in an image build"),
    "linux/webserver/Dockerfile": (1, "standalone docs image outside the chain, with its own allowlisted context"),
    "linux/llm-stack/Dockerfile": (1, "standalone LLM-stack image outside the chain"),
}


def subjects(root: str) -> list[str]:
    """Shell scripts and Dockerfiles under linux/, tests excluded."""
    return sorted(rel for _, rel in code_subjects(root, is_subject, ("linux",)) if "/tests/" not in "/" + rel)


def is_subject(fn: str) -> bool:
    """A shell script or a Dockerfile."""
    return fn.endswith(".sh") or os.path.basename(fn).startswith("Dockerfile")


def commands(text: str) -> Iterator[tuple[int, str]]:
    """(first line, logical line) with backslash continuations joined and comment lines dropped."""
    buffer, start = "", 0
    for lineno, raw in enumerate(text.splitlines(), 1):
        if not buffer:
            start = lineno
            if raw.lstrip().startswith("#"):
                continue
        if raw.endswith("\\"):
            buffer += raw[:-1] + " "
            continue
        yield start, buffer + raw
        buffer = ""
    if buffer:
        yield start, buffer


def bare_updates(text: str) -> list[int]:
    """Line numbers of every update whose own command does not start with the helper."""
    found = []
    for lineno, line in commands(text):
        for match in UPDATE.finditer(line):
            head = line[:match.start()]
            cut = max((m.end() for m in SEPARATOR.finditer(head)), default=0)
            if head.count('"') % 2 == 0 and HELPER not in head[cut:]:
                found.append(lineno)
    return found


def scan(root: str, exceptions: dict[str, tuple[int, str]]) -> list[str]:
    """One finding per unrouted update, plus one per exception row whose count no longer matches."""
    findings, seen = [], {}
    for rel in subjects(root):
        with open(os.path.join(root, rel), encoding="utf-8", errors="replace") as fh:
            lines = bare_updates(fh.read())
        seen[rel] = len(lines)
        if rel not in exceptions:
            findings.extend(f"{rel}:{n}: apt-get update without {HELPER}" for n in lines)
    for rel, (allowed, why) in sorted(exceptions.items()):
        if seen.get(rel, 0) != allowed:
            findings.append(f"{rel}: holds {seen.get(rel, 0)} bare update(s), its exception allows exactly {allowed} ({why})")
    return findings


def main(argv: Sequence[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", default=ROOT)
    args = parser.parse_args(argv)
    found = scan(os.path.abspath(args.root), EXCEPTIONS)
    print("\n".join(found) if found else f"apt-update-retry: every apt-get update under linux/ runs through {HELPER}")
    if found:
        print(f"apt-update-retry: {len(found)} finding(s); route the update through {HELPER} from 01-core/ubuntu-mirror.sh. "
              "docs/linux-cross-failures.md#apt-get-update-fails-with-mirror-sync-in-progress", file=sys.stderr)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
