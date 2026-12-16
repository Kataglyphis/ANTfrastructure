#!/usr/bin/env python3
"""Refuse a committed blob that gained CR over an LF base blob. See docs/line-endings.md#the-crlf-blobs-gate"""
# Not covered: a new file (no base blob), a base blob that already had CR, and the working tree, which crlf-guard grades.
import argparse
import os
import subprocess
import sys

UPSTREAM = "origin/develop"
GITLINK = "160000"
# git's own binary test: a NUL in the first 8000 bytes.
SNIFF = 8000
FIX = ("Fix: in a core.autocrlf=true clone, git add --renormalize <file>; in an LF clone, "
       "sed -i 's/\\r$//' <file> && git add <file>. Then commit. Agent clones on Windows use "
       "git -c core.autocrlf=false clone, then git config core.autocrlf false in it (docs/line-endings.md#agent-clones-are-lf)")


class GateError(Exception):
    """A git call this gate needs failed, which must not read as a clean tree."""


def git(root: str, *args: str, data: bytes | None = None) -> bytes:
    done = subprocess.run(["git", *args], cwd=root, input=data, capture_output=True, check=False)
    if done.returncode != 0:
        raise GateError(f"git {' '.join(args)}: {done.stderr.decode('utf-8', 'replace').strip()}")
    return done.stdout


def rev(root: str, name: str) -> str | None:
    done = subprocess.run(["git", "rev-parse", "--verify", "-q", name + "^{commit}"],
                          cwd=root, capture_output=True, check=False)
    return done.stdout.decode().strip() if done.returncode == 0 else None


def resolve_base(root: str, base: str | None) -> str:
    """The merge-base with origin/develop, or HEAD's first parent when HEAD is on develop itself."""
    if base:
        found = rev(root, base)
        if not found:
            raise GateError(f"--base {base} is not a commit here")
        return found
    head = rev(root, "HEAD")
    upstream = rev(root, UPSTREAM)
    if head and upstream:
        merged = git(root, "merge-base", head, upstream).decode().strip()
        if merged != head:
            return merged
    parent = rev(root, "HEAD^1")
    if parent:
        return parent
    raise GateError(f"no base to grade HEAD against: neither {UPSTREAM} below HEAD nor a parent "
                    "commit (a depth-1 clone needs fetch-depth: 2, or pass --base)")


def changed(raw: bytes) -> list[tuple[str, str, str]]:
    """[(base blob, new blob, path)] of `git diff --raw -z` records that change an existing file."""
    out, fields, i = [], raw.split(b"\0"), 0
    while i < len(fields) and fields[i].startswith(b":"):
        old_mode, new_mode, old, new, status = fields[i][1:].decode().split()
        paths = 2 if status[0] in "RC" else 1
        path = fields[i + paths].decode("utf-8", "surrogateescape")
        i += 1 + paths
        if status[0] in "MTRC" and GITLINK not in (old_mode, new_mode):
            out.append((old, new, path))
    return out


def blobs(root: str, shas: list[str]) -> dict[str, bytes]:
    """Every blob in one `git cat-file --batch` call."""
    if not shas:
        return {}
    stream, out, at = git(root, "cat-file", "--batch", data="".join(s + "\n" for s in shas).encode()), {}, 0
    for sha in shas:
        end = stream.index(b"\n", at)
        size = int(stream[at:end].split()[2])
        out[sha] = stream[end + 1:end + 1 + size]
        at = end + 1 + size + 1
    return out


def lf_text(data: bytes) -> bool:
    return b"\0" not in data[:SNIFF] and b"\r" not in data


def gained_cr(old: bytes, new: bytes) -> bool:
    return lf_text(old) and b"\0" not in new[:SNIFF] and b"\r" in new


def crlf_allowed(root: str, paths: list[str], source: list[str]) -> set[str]:
    """Paths whose attributes ask for CR in the blob: -text (binary included) or eol=crlf."""
    if not paths:
        return set()
    data = "".join(p + "\0" for p in paths).encode("utf-8", "surrogateescape")
    fields = git(root, "check-attr", "-z", "--stdin", *source, "text", "eol", data=data).split(b"\0")
    allowed = set()
    for i in range(0, len(fields) - 2, 3):
        attr, value = fields[i + 1].decode(), fields[i + 2].decode()
        if (attr, value) in (("text", "unset"), ("eol", "crlf")):
            allowed.add(fields[i].decode("utf-8", "surrogateescape"))
    return allowed


def offenders(root: str, staged: bool, base: str | None) -> tuple[str, int, list[str]]:
    """(what was graded against, blobs graded, paths whose LF base blob now carries CR)."""
    if staged:
        if not rev(root, "HEAD"):
            return "no HEAD (first commit)", 0, []
        against, diff, source = "HEAD", ["--cached", "HEAD"], ["--cached"]
    else:
        against = resolve_base(root, base)
        diff, source = [against, "HEAD"], ["--source", "HEAD"]
    pairs = changed(git(root, "diff", "--raw", "-z", "--no-abbrev", "-M", "--no-ext-diff", *diff))
    data = blobs(root, sorted({s for old, new, _p in pairs for s in (old, new)}))
    suspects = [p for old, new, p in pairs if gained_cr(data[old], data[new])]
    allowed = crlf_allowed(root, suspects, source)
    return against, len(pairs), [p for p in suspects if p not in allowed]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", default=".")
    parser.add_argument("--staged", action="store_true", help="grade the index against HEAD (the commit hook)")
    parser.add_argument("--base", help=f"grade HEAD against this commit (default: merge-base with {UPSTREAM})")
    args = parser.parse_args()
    if args.staged and args.base:
        parser.error("--staged grades against HEAD; drop --base")
    root = os.path.abspath(args.root)
    try:
        against, graded, bad = offenders(root, args.staged, args.base)
    except GateError as exc:
        print(f"verify_blob_eol.py: {exc}", file=sys.stderr)
        return 2
    what = "staged" if args.staged else "committed"
    if bad:
        print(f"CR in {len(bad)} {what} blob(s) whose base blob at {against} is LF (core.autocrlf damage):")
        for path in bad:
            print(f"  {path}")
        print(FIX)
        return 1
    print(f"no {what} blob gained CR over an LF base: {graded} changed blob(s) graded against {against}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
