"""Minimum package versions for the version nodes and symbols a bundle needs from a host package, read from Debian symbols files.

docs/python-app-bundles.md#versioned-host-dependencies"""
from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

INFO_DIR = Path("/var/lib/dpkg/info")
SYMBOL = re.compile(r' (?:\(([^)]*)\))?("[^"]+"|\S+) (\S+)(?: \d+)?')
# A tagged name is a pattern (c++, regex, symver), never the mangled name a reference carries.
PATTERN_TAGS = {"c++", "regex", "symver"}
Refs = dict[str, set[tuple[str, str]]]


class Library:
    """One soname's dependency template, node versions, literal (symbol, node) versions and whether patterns exist."""

    def __init__(self, template: str) -> None:
        self.template = template
        self.nodes: dict[str, set[str]] = {}
        self.symbols: dict[tuple[str, str], str] = {}
        self.patterns = False


Table = dict[str, Library]


def parse_symbols(text: str, origin: str) -> Table:
    """{soname: Library}; an unreadable line fails the scan."""
    table: Table = {}
    current = ""
    for line in text.splitlines():
        if not line or line[0] in "|*#":
            continue
        if line[0] != " ":
            parts = line.split(None, 1)
            if len(parts) != 2:
                raise ValueError(f"malformed symbols header in {origin}: {line!r}")
            current = parts[0]
            table[current] = Library(parts[1])
            continue
        match = SYMBOL.fullmatch(line)
        if match is None or not current:
            raise ValueError(f"malformed symbols line in {origin}: {line!r}")
        spec = match.group(2).strip('"')
        name, node = spec.rpartition("@")[::2] if "@" in spec else (spec, "")
        library = table[current]
        if PATTERN_TAGS & set((match.group(1) or "").split("|")):
            library.patterns = True
        else:
            library.symbols[(name, node)] = match.group(3)
        if node and node != "Base":
            library.nodes.setdefault(node, set()).add(match.group(3))
    return table


def version_newer(left: str, right: str) -> bool:
    """dpkg's own order, since epochs and tildes decide it."""
    result = subprocess.run(["dpkg", "--compare-versions", left, "gt", right], capture_output=True, check=False)
    if result.returncode not in (0, 1):
        raise ValueError(f"dpkg cannot compare {left} and {right}")
    return result.returncode == 0


def newest(versions: set[str]) -> str:
    best = ""
    for version in sorted(versions):
        if not best or version_newer(version, best):
            best = version
    return best


def oldest(versions: set[str]) -> str:
    best = ""
    for version in sorted(versions):
        if not best or version_newer(best, version):
            best = version
    return best


def symbols_file(owner: str) -> Path | None:
    """The package's installed symbols file, for this host's architecture before the plain name."""
    result = subprocess.run(["dpkg", "--print-architecture"], capture_output=True, check=False, text=True)
    arch = result.stdout.strip()
    names = [f"{owner}:{arch}.symbols"] if re.fullmatch(r"[a-z0-9-]+", arch) else []
    return next((INFO_DIR / name for name in [*names, f"{owner}.symbols"] if (INFO_DIR / name).is_file()), None)


def symbol_minimums(soname: str, refs: set[tuple[str, str]], entry: Library, origin: str) -> set[str]:
    """Each referenced symbol's own first version; an unversioned one the file lacks fails, a versioned one keeps its node's."""
    minimums = set()
    for name, node in sorted(refs):
        version = entry.symbols.get((name, node or "Base"))
        if version is not None:
            minimums.add(version)
        elif not node and entry.patterns:
            print(f"deb-depends: {origin} names {name} of {soname} only through a pattern; it sets no minimum", file=sys.stderr)
        elif not node:
            raise ValueError(f"{origin} lists no symbol {name} for {soname}")
    return minimums


def soname_minimums(owner: str, soname: str, nodes: set[str], refs: set[tuple[str, str]], table: Table, origin: str) -> set[str]:
    """Each needed node's first package version and each referenced symbol's; version 0 is Debian's mark for no minimum."""
    entry = table.get(soname)
    if entry is None or entry.template != f"{owner} #MINVER#":
        print(f"deb-depends: {origin} has no plain {owner} template for {soname}; its Depends stays unversioned", file=sys.stderr)
        return set()
    minimums = set()
    for node in sorted(nodes):
        versions = entry.nodes.get(node)
        if not versions:
            raise ValueError(f"{origin} lists no version node {node} for {soname}")
        minimums.add(oldest(versions))
    return (minimums | symbol_minimums(soname, refs, entry, origin)) - {"0"}


def package_bound(owner: str, needs: dict[str, set[str]], refs: Refs | None = None) -> str:
    """The newest minimum across the sonames this bundle takes from `owner`; empty when no node or symbol decides one."""
    refs = refs or {}
    wanted = {soname: nodes for soname, nodes in needs.items() if nodes or refs.get(soname)}
    if not wanted:
        return ""
    path = symbols_file(owner)
    if path is None:
        print(f"deb-depends: {owner} installs no symbols file; its Depends stays unversioned", file=sys.stderr)
        return ""
    table = parse_symbols(path.read_text(encoding="utf-8"), str(path))
    minimums: set[str] = set()
    for soname, nodes in sorted(wanted.items()):
        minimums |= soname_minimums(owner, soname, nodes, refs.get(soname, set()), table, str(path))
    return newest(minimums) if minimums else ""
