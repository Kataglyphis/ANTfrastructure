#!/usr/bin/env python3
"""The Renovate sweep's lock step for linux/scripts/06-packaging/flet-build.requirements.txt (CON305).

The lock follows FLET_BUILD_VERSION (flet-cli). When it names another flet-cli, --write re-locks it with uv
and writes nothing unless the result names flet-cli and flet at that version, carries no comment, and hashes
every entry. The uv must be the one FLET_LOCK_UV_VERSION pins; any other uv is refused before a lock is written.
Python's minor comes from FLET_PYTHON_VERSION. Other requirements files keep the rule in dependency-updates.md.
"""
from __future__ import annotations

import argparse
import re
import subprocess
import sys
import tempfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
LOCK = REPO_ROOT / "linux/scripts/06-packaging/flet-build.requirements.txt"
VERSIONS_ENV = REPO_ROOT / "linux/scripts/01-core/versions.env"
HASH_LINE = re.compile(r"^    --hash=sha256:[0-9a-f]{64}( \\)?$")


def read_pin(key: str, text: str) -> str:
    m = re.search(rf"^{re.escape(key)}=(\S+)$", text, re.MULTILINE)
    if not m:
        raise SystemExit(f"flet_lock: {VERSIONS_ENV.name} has no {key}")
    return m.group(1)


def locked_flet_cli(text: str) -> str | None:
    m = re.search(r"^flet-cli==(\S+) \\$", text, re.MULTILINE)
    return m.group(1) if m else None


def problems(text: str, version: str) -> list[str]:
    """Why a freshly locked file must not replace the committed one (empty when it may)."""
    lines = text.splitlines()
    out = []
    for name in ("flet-cli", "flet"):
        if f"{name}=={version} \\" not in lines:
            out.append(f"{name}=={version} is not in the lock")
    if any(line.startswith("#") for line in lines):
        out.append("the lock carries comment lines; uv must run with --no-header --no-annotate")
    entries, hashed, current = 0, set(), None
    for line in lines:
        if re.match(r"^[a-zA-Z0-9]", line):
            entries += 1
            current = entries
            if not line.endswith(" \\"):
                out.append(f"entry without a continuation: {line}")
        elif line.startswith("    "):
            if not HASH_LINE.match(line):
                out.append(f"unexpected continuation line: {line}")
            elif current is not None:
                hashed.add(current)
        elif line.strip():
            out.append(f"unexpected line: {line}")
    if entries < 2:
        out.append(f"only {entries} entries")
    unhashed = [i for i in range(1, entries + 1) if i not in hashed]
    if unhashed:
        out.append(f"{len(unhashed)} entries without a hash")
    return out


def uv_version(uv: str) -> str:
    out = subprocess.run([uv, "--version"], capture_output=True, text=True, check=False).stdout
    m = re.match(r"uv (\S+)", out)
    return m.group(1) if m else ""


def relock(uv: str, version: str, python_minor: str, out: Path) -> None:
    with tempfile.TemporaryDirectory() as tmp:
        src = Path(tmp) / "flet-cli.in"
        src.write_text(f"flet-cli=={version}\n", encoding="utf-8")
        argv = [uv, "pip", "compile", "--generate-hashes", "--universal", "--python-version", python_minor,
                "--no-header", "--no-annotate", str(src), "-o", str(out)]
        subprocess.run(argv, check=True)


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Re-lock flet-build.requirements.txt when FLET_BUILD_VERSION moves.")
    mode = ap.add_mutually_exclusive_group(required=True)
    mode.add_argument("--check", action="store_true", help="report whether the lock names the pinned flet-cli")
    mode.add_argument("--write", action="store_true", help="re-lock with the pinned uv when the lock is stale")
    ap.add_argument("--uv", default="uv", help="the uv binary; it must be the FLET_LOCK_UV_VERSION pin")
    args = ap.parse_args(argv)
    env = VERSIONS_ENV.read_text(encoding="utf-8")
    want = read_pin("FLET_BUILD_VERSION", env)
    pinned_uv = read_pin("FLET_LOCK_UV_VERSION", env)
    python_minor = ".".join(read_pin("FLET_PYTHON_VERSION", env).split(".")[:2])
    have = locked_flet_cli(LOCK.read_text(encoding="utf-8"))
    if have == want:
        print(f"flet lock: current, flet-cli {want}")
        return 0
    if args.check:
        print(f"flet lock: STALE, names flet-cli {have}, FLET_BUILD_VERSION is {want}")
        return 1
    got = uv_version(args.uv)
    if got != pinned_uv:
        print(f"flet_lock: refusing: {args.uv} is uv {got or 'unknown'}, FLET_LOCK_UV_VERSION pins {pinned_uv}",
              file=sys.stderr)
        return 2
    with tempfile.TemporaryDirectory() as tmp:
        out = Path(tmp) / "lock.txt"
        relock(args.uv, want, python_minor, out)
        new = out.read_text(encoding="utf-8")
        bad = problems(new, want)
        if bad:
            print("flet_lock: refusing to write, the new lock fails its checks:", file=sys.stderr)
            for item in bad:
                print(f"  {item}", file=sys.stderr)
            return 1
        LOCK.write_text(new, encoding="utf-8", newline="")
    entries = sum(1 for line in new.splitlines() if re.match(r"^[a-zA-Z0-9]", line))
    print(f"flet lock: re-locked flet-cli {have} -> {want} with uv {got}, {entries} entries")
    return 0


if __name__ == "__main__":
    sys.exit(main())
