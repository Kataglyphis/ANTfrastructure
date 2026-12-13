"""Which host library each undefined dynamic symbol of a bundle ELF binds to, and under which version node.

An unversioned reference goes to the first host library in the importer's DT_NEEDED order that exports
it. A bundled exporter earlier in the loader's scope is not modelled, which can only raise a bound.
docs/python-app-bundles.md#versioned-host-dependencies"""
from __future__ import annotations

import struct
from collections.abc import Callable
from functools import cache
from pathlib import Path
from typing import Any

SECTION_STRTAB = 3
SECTION_DYNAMIC = 6
SECTION_HASH = 5
SECTION_DYNSYM = 11
SECTION_GNU_HASH = 0x6FFFFFF6
SECTION_VERDEF = 0x6FFFFFFD
SECTION_VERNEED = 0x6FFFFFFE
SECTION_VERSYM = 0x6FFFFFFF
DT_HASH = 4
DT_GNU_HASH = 0x6FFFFEF5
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


def elf_hash(name: bytes) -> int:
    value = 0
    for byte in name:
        value = ((value << 4) + byte) & 0xFFFFFFFF
        high = value & 0xF0000000
        if high:
            value ^= high >> 24
        value &= ~high & 0xFFFFFFFF
    return value


def gnu_hash(name: bytes) -> int:
    value = 5381
    for byte in name:
        value = (value * 33 + byte) & 0xFFFFFFFF
    return value


def _dynamic_tags(elf: Any) -> dict[int, int]:
    """{tag: value} of the dynamic section's first entry per tag, read from the section bytes."""
    tables = [item for item in elf.sections if item[0] == SECTION_DYNAMIC]
    if len(tables) != 1:
        raise ValueError(f"ELF needs one dynamic section for its hash table: {elf.path}")
    fmt = "qQ" if elf.bits == 2 else "iI"
    data = elf.data(tables[0])
    tags: dict[int, int] = {}
    for offset in range(0, len(data), struct.calcsize(fmt)):
        tag, value = elf.unpack(fmt, data, offset)
        if tag == 0:
            break
        tags.setdefault(tag, value)
    return tags


def _gnu_chain_hit(elf: Any, name: str, value: int, index: int, chains: tuple[int, ...], symoffset: int,
                   count: int, names: list[str]) -> bool:
    if index and not symoffset <= index < count:
        raise ValueError(f"ELF GNU hash bucket outside the dynamic symbols: {elf.path}")
    while index:
        if index >= count:
            raise ValueError(f"ELF GNU hash chain runs past the dynamic symbols: {elf.path}")
        chain = chains[index - symoffset]
        if (chain | 1) == (value | 1) and names[index - 1] == name:
            return True
        if chain & 1:
            return False
        index += 1
    return False


def _gnu_lookup(elf: Any, data: bytes, count: int, names: list[str]) -> set[str]:
    """Names glibc's GNU hash lookup reaches: the bloom filter, the bucket, then the chain, as ld.so walks them."""
    nbuckets, symoffset, bloom_size, bloom_shift = elf.unpack("IIII", data, 0)
    word = 8 if elf.bits == 2 else 4
    bits = 8 * word
    chains_start = 16 + bloom_size * word + 4 * nbuckets
    if not nbuckets or not bloom_size or not 1 <= symoffset <= count or chains_start > len(data) or (len(data) - chains_start) % 4:
        raise ValueError(f"invalid ELF GNU hash table: {elf.path}")
    chains = elf.unpack(f"{(len(data) - chains_start) // 4}I", data, chains_start)
    if len(chains) != count - symoffset:
        raise ValueError(f"ELF GNU hash chains do not match the dynamic symbols: {elf.path}")
    blooms = elf.unpack(f"{bloom_size}{'Q' if word == 8 else 'I'}", data, 16)
    buckets = elf.unpack(f"{nbuckets}I", data, 16 + bloom_size * word)
    reachable: set[str] = set()
    for name in names:
        value = gnu_hash(name.encode("utf-8"))
        mask = (1 << (value % bits)) | (1 << ((value >> bloom_shift) % bits))
        if blooms[(value // bits) % bloom_size] & mask != mask:
            continue
        if _gnu_chain_hit(elf, name, value, buckets[value % nbuckets], chains, symoffset, count, names):
            reachable.add(name)
    return reachable


def _sysv_lookup(elf: Any, data: bytes, count: int, names: list[str]) -> set[str]:
    """Names the SysV hash lookup reaches; its chain count is the dynamic symbol count, so that must match too."""
    nbucket, nchain = elf.unpack("II", data, 0)
    if nchain != count or not nbucket or len(data) != 8 + 4 * (nbucket + nchain):
        raise ValueError(f"ELF SysV hash count does not match the dynamic symbols: {elf.path}")
    buckets = elf.unpack(f"{nbucket}I", data, 8)
    chains = elf.unpack(f"{nchain}I", data, 8 + 4 * nbucket)
    reachable: set[str] = set()
    for name in names:
        index = buckets[elf_hash(name.encode("utf-8")) % nbucket]
        for _ in range(count):
            if not index:
                break
            if index >= count:
                raise ValueError(f"ELF SysV hash chain runs past the dynamic symbols: {elf.path}")
            if names[index - 1] == name:
                reachable.add(name)
                break
            index = chains[index]
    return reachable


def loader_names(elf: Any, symbols: list[Symbol]) -> set[str]:
    """Dynamic symbol names the loader's own hash lookup reaches; a table that disagrees with the symbols or the loader's bytes fails."""
    if not symbols:
        return set()
    tags = _dynamic_tags(elf)
    gnu = tags.get(DT_GNU_HASH)
    address = gnu if gnu is not None else tags.get(DT_HASH)
    if address is None:
        raise ValueError(f"ELF has dynamic symbols but no hash table: {elf.path}")
    kind = SECTION_GNU_HASH if gnu is not None else SECTION_HASH
    matches = [index for index, item in enumerate(elf.sections) if item[0] == kind and elf.section_address(index) == address]
    if len(matches) != 1:
        raise ValueError(f"ELF hash table has no single section at its address: {elf.path}")
    section = elf.sections[matches[0]]
    data = elf.data(section)
    if elf.loader_bytes(address, section[2]) != data:
        raise ValueError(f"ELF hash table differs from loader mapping: {elf.path}")
    names = [name for name, _, _, _ in symbols]
    if gnu is not None:
        return _gnu_lookup(elf, data, len(symbols) + 1, names)
    return _sysv_lookup(elf, data, len(symbols) + 1, names)


@cache
def exports(path: str, open_elf: Callable[[Path], Any]) -> dict[str, str]:
    """{name: default version node, empty when unversioned} of a host library's global definitions, each one the loader can look up."""
    elf = open_elf(Path(path))
    try:
        names, symbols = version_names(elf), dynamic_symbols(elf)
        reachable = loader_names(elf, symbols)
    finally:
        elf.stream.close()
    found = {name: names.get(index, ("", ""))[1] for name, defined, binding, index in symbols
             if defined and binding in (1, 2, 10) and not index & HIDDEN}
    unreachable = sorted(set(found) - reachable)
    if unreachable:
        raise ValueError(f"{path} exports {unreachable[0]}, which its hash table cannot look up")
    return found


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
