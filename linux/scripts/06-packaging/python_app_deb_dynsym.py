"""Which host library each undefined dynamic symbol of a bundle ELF binds to, and under which version node.

An unversioned reference goes to the first host library in the importer's DT_NEEDED order that exports
it. A bundled exporter earlier in the loader's scope is not modelled, which can only raise a bound.
docs/python-app-bundles.md#versioned-host-dependencies"""
from __future__ import annotations

from collections.abc import Callable
from functools import cache
from pathlib import Path
from typing import Any

SECTION_STRTAB = 3
SECTION_DYNSYM = 11
SECTION_VERDEF = 0x6FFFFFFD
SECTION_VERNEED = 0x6FFFFFFE
SECTION_VERSYM = 0x6FFFFFFF
HIDDEN = 0x8000
Symbol = tuple[str, bool, int, int]
Refs = dict[str, set[tuple[str, str]]]


def _string(elf: Any, strings: bytes, offset: int) -> str:
    end = strings.find(b"\0", offset)
    if offset >= len(strings) or end < 0:
        raise ValueError(f"invalid ELF symbol string: {elf.path}")
    return strings[offset:end].decode("utf-8")


def _strings(elf: Any, section: tuple[int, int, int, int, int]) -> bytes:
    if section[3] >= len(elf.sections) or elf.sections[section[3]][0] != SECTION_STRTAB:
        raise ValueError(f"invalid ELF symbol string table: {elf.path}")
    return elf.data(elf.sections[section[3]])


def _records(elf: Any, section: tuple[int, int, int, int, int], head: str, aux: str) -> list[tuple[tuple, list[tuple]]]:
    """Each version needs or definitions record with its auxiliary entries, both chains checked."""
    data, offset, records = elf.data(section), 0, []
    for index in range(section[4]):
        record = elf.unpack(head, data, offset)
        count, first, following = (record[1], record[3], record[4]) if head == "HHIII" else (record[3], record[5], record[6])
        entries, cursor = [], offset + first
        for entry_index in range(count):
            entry = elf.unpack(aux, data, cursor)
            if (entry_index + 1 < count) != bool(entry[-1]):
                raise ValueError(f"incomplete ELF version auxiliary records: {elf.path}")
            entries.append(entry)
            cursor += entry[-1]
        if not count or (index + 1 < section[4]) != bool(following):
            raise ValueError(f"incomplete ELF version records: {elf.path}")
        records.append((record, entries))
        offset += following
    return records


def version_names(elf: Any) -> dict[int, tuple[str, str]]:
    """{version index: (needed file, node)}; a definition's file is empty and its base entry is left out."""
    names: dict[int, tuple[str, str]] = {}
    for section in elf.sections:
        if section[0] == SECTION_VERNEED:
            strings = _strings(elf, section)
            for record, entries in _records(elf, section, "HHIII", "IHHII"):
                for entry in entries:
                    names[entry[2] & ~HIDDEN] = (_string(elf, strings, record[2]), _string(elf, strings, entry[3]))
        elif section[0] == SECTION_VERDEF:
            strings = _strings(elf, section)
            for record, entries in _records(elf, section, "HHHHIII", "II"):
                if not record[1] & 1:
                    names[record[2]] = ("", _string(elf, strings, entries[0][0]))
    return names


def dynamic_symbols(elf: Any) -> list[Symbol]:
    """(name, defined, binding, version index) per dynamic symbol after the null one."""
    tables = [item for item in elf.sections if item[0] == SECTION_DYNSYM]
    if len(tables) > 1:
        raise ValueError(f"more than one ELF dynamic symbol table: {elf.path}")
    if not tables:
        return []
    strings, data = _strings(elf, tables[0]), elf.data(tables[0])
    size = 24 if elf.bits == 2 else 16
    if len(data) % size:
        raise ValueError(f"invalid ELF dynamic symbol table: {elf.path}")
    count = len(data) // size
    versym = [item for item in elf.sections if item[0] == SECTION_VERSYM]
    indexes = [1] * count
    if versym:
        raw = elf.data(versym[0])
        if len(versym) > 1 or len(raw) != 2 * count:
            raise ValueError(f"ELF version symbols do not match the dynamic symbols: {elf.path}")
        indexes = list(elf.unpack(f"{count}H", raw))
    symbols = []
    for index in range(1, count):
        name, info, shndx = (elf.unpack("IBxH", data, index * size) if elf.bits == 2 else
                             elf.unpack("I8xBxH", data, index * size))
        symbols.append((_string(elf, strings, name), shndx != 0, info >> 4, indexes[index]))
    return symbols


def _read(open_elf: Callable[[Path], Any], path: Path) -> tuple[dict[int, tuple[str, str]], list[Symbol]]:
    elf = open_elf(path)
    try:
        return version_names(elf), dynamic_symbols(elf)
    finally:
        elf.stream.close()


@cache
def exports(path: str, open_elf: Callable[[Path], Any]) -> dict[str, str]:
    """{name: default version node, empty when unversioned} of a host library's global definitions."""
    names, symbols = _read(open_elf, Path(path))
    return {name: names.get(index, ("", ""))[1] for name, defined, binding, index in symbols
            if defined and binding in (1, 2, 10) and not index & HIDDEN}


def host_refs(path: Path, direct: list[str], host: set[str], cache_paths: dict[str, str],
              open_elf: Callable[[Path], Any]) -> Refs:
    """{host soname: {(symbol, node)}} for each strong undefined symbol of `path`; node is empty when unversioned."""
    names, symbols = _read(open_elf, path)
    order = [soname for soname in direct if soname in host and soname in cache_paths]
    refs: Refs = {}
    for name, defined, binding, index in symbols:
        if defined or binding != 1 or not name:
            continue
        needed_file, node = names.get(index & ~HIDDEN, ("", ""))
        if needed_file:
            if needed_file in host:
                refs.setdefault(needed_file, set()).add((name, node))
            continue
        for soname in order:
            found = exports(cache_paths[soname], open_elf).get(name)
            if found is not None:
                refs.setdefault(soname, set()).add((name, found))
                break
    return refs
