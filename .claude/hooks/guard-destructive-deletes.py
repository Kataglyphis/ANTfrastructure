#!/usr/bin/env python3
# Copyright (c) 2025 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
# See docs/failure-modes.md § The delete guard denies its own legitimate work.

import json
import re
import sys
from collections.abc import Iterator

# Exclude container flags from delete verbs.
VERB = re.compile(
    r"(?<!git )(?<!-)\brm\b|\brmdir\b|\bunlink\b|\bshred\b|\bdd\b"
    r"|\bfind\b[^\n]*-delete\b|\bmkfs(\.|\s)|\btruncate\b"
)

# Uninstalling the host's software is never the agent's call.
PKG_REMOVE = re.compile(
    r"\b(?:apt|apt-get|aptitude|dnf|yum|zypper)\b[^\n|;&]*\b(?:purge|remove|autoremove)\b"
    r"|\bdpkg\b[^\n|;&]*(?:\s-r\b|\s-P\b|--remove|--purge)"
    r"|\bsnap\s+remove\b|\bflatpak\s+uninstall\b"
)

# Remove the complete scratch glob so its slash cannot look like a root deletion.
RECLAIMABLE = (
    "<home>/.cache/kata-buildcache",
    "/var/tmp",
)

# (pattern, what) — any hit under a delete verb is a hard deny.
PROTECTED = (
    (re.compile(r"(^|[\s\"'=])/\*?([\s\"';|&]|$)"), "the filesystem root"),
    (re.compile(r"(^|[\s\"'=])/(usr|etc|var|boot|bin|sbin|lib|lib64|srv|root|opt)\b"), "a system directory"),
    (re.compile(r"<home>(/\*|/?([\s\"';|&]|$))"), "the home directory root"),
    (re.compile(
        r"<home>/\.(ssh|gnupg|aws|kube|docker|claude|config|gitconfig|bashrc|profile|vscode|cargo"
        r"|local/share/containerd|local/share/buildkit|local/bin)\b"
    ), "a credential, config or store directory in the user profile"),
    (re.compile(r"(of=)?/dev/(sd|hd|vd|nvme|mmcblk|dm-|loop)[a-z0-9]*\b"), "a block device"),
)

EXEMPT_FILES = {
    "guard-destructive-deletes.py",
    "guard-destructive-deletes.ps1",
    "test-delete-guard.sh",
    "test-image-disk.sh",
    "prune-safe.sh",
    "Clear-DiskSpace.ps1",
}


def deny(reason: str) -> None:
    print(json.dumps({
        "hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": "deny",
            "permissionDecisionReason": (
                "Blocked by guard-destructive-deletes: this " + reason + ". "
                "Host disk reclaim goes through linux/host-config/prune-safe.sh. "
                "A delete that must reach a protected root is for the user to run "
                "themselves, not the agent."
            ),
        }
    }))
    sys.exit(0)


_SEGMENT = re.compile(r"[;&|\n]+")
_CD = re.compile(r"\bcd\s+([^\s;&|]+)")


def _split_outside_quotes(text: str) -> list[str]:
    """Split on ; & | and newline, but never inside a quoted span.

    A regex split cuts through quotes, so the quote-stripping below has nothing
    to strip. docs/failure-modes.md#delete-guard-scope
    """
    out, buf, quote = [], [], ""
    for ch in text:
        if quote:
            buf.append(ch)
            if ch == quote:
                quote = ""
        elif ch in "'\"":
            quote = ch
            buf.append(ch)
        elif ch in ";&|\n":
            out.append("".join(buf))
            buf = []
        else:
            buf.append(ch)
    out.append("".join(buf))
    return [s for s in out if s.strip()]


def _delete_segments(norm: str) -> Iterator[str]:
    """Segments that carry a delete verb, each prefixed with the directory a
    preceding `cd` established. docs/failure-modes.md#delete-guard-scope"""
    cwd = ""
    for seg in _split_outside_quotes(norm):
        bare = re.sub(r"'[^']*'|\"[^\"]*\"", " ", seg)
        if VERB.search(bare):
            yield f"{cwd} {seg}" if cwd else seg
        found = _CD.search(bare)
        if found:
            cwd = found.group(1)


def verdict(text: str) -> str | None:
    if not text or not text.strip():
        return None
    # Strip quotes for verbs only; real paths usually remain quoted.
    bare = re.sub(r"'[^']*'|\"[^\"]*\"", " ", text).lower()
    if PKG_REMOVE.search(bare):
        return "command removes software from this host"
    if not VERB.search(bare):
        return None
    norm = text.lower()
    norm = re.sub(r"\$\{?home\}?|(?<![\w.])~(?=/|\s|$)", "<home>", norm)
    for ok in RECLAIMABLE:
        norm = re.sub(re.escape(ok) + r"(/\*)?", " <reclaimable> ", norm)
    # Check only deleting segments so unrelated protected paths cannot trigger a denial.
    for seg in _delete_segments(norm):
        seg_bare = re.sub(r"'[^']*'|\"[^\"]*\"", " ", seg)
        for rx, what in PROTECTED:
            if rx.search(seg_bare if what == "the filesystem root" else seg):
                return "command deletes from " + what
    return None


def main() -> None:
    try:
        ev = json.load(sys.stdin)
    except json.JSONDecodeError:
        sys.exit(0)
    tool = str(ev.get("tool_name", ""))
    tin = ev.get("tool_input") or {}

    if tool in ("Bash", "PowerShell", ""):
        v = verdict(str(tin.get("command", "")))
        if v:
            deny(v)
    if tool in ("Write", "Edit", "MultiEdit"):
        path = str(tin.get("file_path", ""))
        leaf = path.replace("\\", "/").rsplit("/", 1)[-1].lower()
        if leaf in EXEMPT_FILES:
            sys.exit(0)
        body = str(tin.get("content", "") or tin.get("new_string", ""))
        v = verdict(body)
        if v:
            deny("file content " + v.removeprefix("command "))
    sys.exit(0)


if __name__ == "__main__":
    main()
