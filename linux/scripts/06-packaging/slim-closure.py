#!/usr/bin/env python3
"""List the distro packages a tree's ELF files load, and copy the libraries no package owns; docs/slim-image.md#how-it-is-built."""

from __future__ import annotations

import argparse
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

LDD_RESOLVED = re.compile(r"^\s*(\S+)\s+=>\s+(\S+)\s+\(0x[0-9a-f]+\)\s*$")
LDD_LOADER = re.compile(r"^\s*(/\S+)\s+\(0x[0-9a-f]+\)\s*$")
LDD_MISSING = re.compile(r"^\s*(\S+)\s+=>\s+not found\s*$")
# Libraries we built ourselves travel with the tree; anything else must come from a package.
OWN_PREFIXES = ["/opt/", "/usr/local/"]


def elf_files(tree: Path) -> list[Path]:
    """Every regular ELF file under the tree, symlinks skipped."""
    found = []
    for path in sorted(tree.rglob("*")):
        if path.is_symlink() or not path.is_file():
            continue
        with path.open("rb") as handle:
            if handle.read(4) == b"\x7fELF":
                found.append(path)
    return found


def loaded(ldd: str, elf: Path) -> tuple[list[tuple[str, str]], list[str]]:
    """The (name, path) pairs ldd resolves for one file, and the names it cannot find."""
    out = subprocess.run([ldd, str(elf)], capture_output=True, text=True, check=False).stdout
    pairs, missing = [], []
    for line in out.splitlines():
        if gone := LDD_MISSING.match(line):
            missing.append(gone.group(1))
        elif hit := LDD_RESOLVED.match(line):
            pairs.append((hit.group(1), hit.group(2)))
        elif loader := LDD_LOADER.match(line):
            pairs.append((os.path.basename(loader.group(1)), loader.group(1)))
    return pairs, missing


def owner(dpkg_query: str, path: str) -> str | None:
    """The package that owns a path; usrmerge registers some files under /lib and some under /usr/lib."""
    real = os.path.realpath(path)
    candidates = dict.fromkeys([path, real, *(p.removeprefix("/usr") for p in (path, real) if p.startswith("/usr/"))])
    for candidate in candidates:
        result = subprocess.run([dpkg_query, "-S", candidate], capture_output=True, text=True, check=False)
        if result.returncode != 0:
            continue
        # A diverted path (the loader under usrmerge) lists "diversion by <pkg> from|to: <path>" before its owner.
        for line in result.stdout.splitlines():
            if line and not line.startswith("diversion by "):
                return line.split(":", 1)[0].split(",", 1)[0].strip()
    return None


def inside(path: str, trees: list[Path]) -> bool:
    real = Path(os.path.realpath(path))
    return any(real.is_relative_to(tree.resolve()) for tree in trees)


def closure(args: argparse.Namespace) -> int:
    """Walk the trees; fail on a missing or unowned system library."""
    trees = [Path(t) for t in args.tree]
    libdir = Path(args.libdir)
    packages: set[str] = set()
    problems: list[str] = []
    copied = 0
    for elf in (e for tree in trees for e in elf_files(tree)):
        pairs, missing = loaded(args.ldd, elf)
        problems += [f"{elf}: {name} not found" for name in missing]
        for name, path in pairs:
            if inside(path, trees):
                continue
            package = owner(args.dpkg_query, path)
            if package:
                packages.add(package)
            elif path.startswith(tuple(args.own_prefix or OWN_PREFIXES)):
                target = libdir / name
                if not target.exists():
                    libdir.mkdir(parents=True, exist_ok=True)
                    shutil.copy2(os.path.realpath(path), target)
                    copied += 1
            else:
                problems.append(f"{elf}: {path} belongs to no package and to none of our prefixes")
    for problem in problems:
        print(f"FAIL: {problem}", file=sys.stderr)
    if problems or not packages:
        print("FAIL: no closure" if not problems else f"FAIL: {len(problems)} problem(s)", file=sys.stderr)
        return 1
    Path(args.packages).write_text("".join(f"{p}\n" for p in sorted(packages)), encoding="utf-8")
    print(f"slim-closure: {len(packages)} package(s), {copied} own librar(ies) copied into {libdir}")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tree", action="append", required=True)
    parser.add_argument("--libdir", required=True, help="where a library under /opt or /usr/local is copied")
    parser.add_argument("--packages", required=True, help="the package list to write")
    parser.add_argument("--ldd", default="ldd")
    parser.add_argument("--dpkg-query", default="dpkg-query")
    parser.add_argument("--own-prefix", action="append", help="a prefix of our own builds (default: /opt/, /usr/local/)")
    return closure(parser.parse_args())


if __name__ == "__main__":
    sys.exit(main())
