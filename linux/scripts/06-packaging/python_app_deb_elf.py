"""Bounded ELF reads: each offset is checked against the file and the loader mappings before use."""
from __future__ import annotations

import re
import struct
import subprocess
from pathlib import Path

VERSION_NEED = 0x6FFFFFFE
VERSION_NEED_NUM = 0x6FFFFFFF
SECTION_NEED = 0x6FFFFFFE
SECTION_DYNAMIC = 6
SECTION_STRTAB = 3
LIMIT = 128 * 1024 * 1024


class ElfSections:
    """Read bounded ELF section data, including both ELF classes and byte orders."""

    def __init__(self, path: Path) -> None:
        self.path = path
        self.size = path.stat().st_size
        self.stream = path.open("rb")
        ident = self.read(0, 16)
        if ident[:4] != b"\x7fELF" or ident[4] not in (1, 2) or ident[5] not in (1, 2):
            raise ValueError(f"invalid ELF identity: {path}")
        self.bits = ident[4]
        self.endian = "<" if ident[5] == 1 else ">"
        header = self.read(0, 64 if self.bits == 2 else 52)
        if self.bits == 2:
            offset = self.unpack("Q", header, 40)[0]
            entry_size, count = self.unpack("HH", header, 58)
            program_offset = self.unpack("Q", header, 32)[0]
            program_size, program_count = self.unpack("HH", header, 54)
            minimum = 64
        else:
            offset = self.unpack("I", header, 32)[0]
            entry_size, count = self.unpack("HH", header, 46)
            program_offset = self.unpack("I", header, 28)[0]
            program_size, program_count = self.unpack("HH", header, 42)
            minimum = 40
        if not offset or entry_size < minimum:
            raise ValueError(f"ELF section headers missing or invalid: {path}")
        first = self.section(offset, entry_size)
        count = count or first[2]  # ELF extended section count in section zero.
        if not count or count > 65536:
            raise ValueError(f"invalid ELF section count: {path}")
        self.sections = [self.section(offset + i * entry_size, entry_size) for i in range(count)]
        if program_count == 0xFFFF:
            program_count = first[4]
        self.section_table = offset
        self.section_size = entry_size
        self.load_segments: list[tuple[int, int, int]] = []
        self.dynamic_addresses: list[int] = []
        self.has_interpreter = False
        self.dynamic_segments = self.program_dynamic(program_offset, program_size, program_count)

    def program_dynamic(self, offset: int, size: int, count: int) -> list[tuple[int, int]]:
        minimum = 56 if self.bits == 2 else 32
        if count and (not offset or size < minimum or count > 65536):
            raise ValueError(f"invalid ELF program table: {self.path}")
        segments = []
        for index in range(count):
            data = self.read(offset + index * size, size)
            kind = self.unpack("I", data)[0]
            if self.bits == 2:
                start = self.unpack("Q", data, 8)[0]
                length = self.unpack("Q", data, 32)[0]
                address, memory = self.unpack("Q", data, 16)[0], self.unpack("Q", data, 40)[0]
            else:
                start = self.unpack("I", data, 4)[0]
                length = self.unpack("I", data, 16)[0]
                address, memory = self.unpack("I", data, 8)[0], self.unpack("I", data, 20)[0]
            if kind == 1:  # PT_LOAD
                if length > memory or start + length > self.size:
                    raise ValueError(f"invalid ELF load segment: {self.path}")
                self.load_segments.append((address, address + length, start))
            if kind == 2:  # PT_DYNAMIC
                segments.append((start, length))
                self.dynamic_addresses.append(address)
            if kind == 3:  # PT_INTERP
                self.register_interpreter(start, length)
        return segments

    def register_interpreter(self, offset: int, length: int) -> None:
        if self.has_interpreter or not length or length > 4096:
            raise ValueError(f"invalid ELF interpreter: {self.path}")
        value = self.read(offset, length)
        if not value.endswith(b"\0") or b"\0" in value[:-1]:
            raise ValueError(f"invalid ELF interpreter path: {self.path}")
        self.has_interpreter = True

    def read(self, offset: int, size: int) -> bytes:
        if offset < 0 or size < 0 or size > LIMIT or offset + size > self.size:
            raise ValueError(f"invalid ELF bounds: {self.path}")
        self.stream.seek(offset)
        result = self.stream.read(size)
        if len(result) != size:
            raise ValueError(f"short ELF read: {self.path}")
        return result

    def unpack(self, fmt: str, data: bytes, offset: int = 0) -> tuple:
        try:
            return struct.unpack_from(self.endian + fmt, data, offset)
        except struct.error as error:
            raise ValueError(f"truncated ELF structure: {self.path}") from error

    def section(self, offset: int, size: int) -> tuple[int, int, int, int, int]:
        data = self.read(offset, size)
        kind = self.unpack("I", data, 4)[0]
        if self.bits == 2:
            start, length = self.unpack("QQ", data, 24)
            link, info = self.unpack("II", data, 40)
        else:
            start, length, link, info = self.unpack("IIII", data, 16)
        return kind, start, length, link, info

    def data(self, section: tuple[int, int, int, int, int]) -> bytes:
        return self.read(section[1], section[2])

    def section_address(self, index: int) -> int:
        header = self.read(self.section_table + index * self.section_size, self.section_size)
        return self.unpack("Q" if self.bits == 2 else "I", header, 16 if self.bits == 2 else 12)[0]

    def loader_bytes(self, address: int, size: int) -> bytes:
        if size > LIMIT:
            raise ValueError(f"oversized ELF loader data: {self.path}")
        result = bytearray()
        while len(result) < size:
            cursor = address + len(result)
            matches = [segment for segment in self.load_segments if segment[0] <= cursor < segment[1]]
            if len(matches) != 1:
                raise ValueError(f"ambiguous ELF loader mapping: {self.path}")
            begin, end, offset = matches[0]
            length = min(end - cursor, size - len(result))
            for start, _, _ in self.load_segments:
                if cursor < start < cursor + length:
                    length = start - cursor
            result.extend(self.read(offset + cursor - begin, length))
        return bytes(result)


def checked_dynamic_strings(elf: ElfSections, entries: list[tuple[int, int]], section: tuple[int, int, int, int, int]) -> bytes:
    strings = elf.data(elf.sections[section[3]])
    address = [value for tag, value in entries if tag == 5]
    sizes = [value for tag, value in entries if tag == 10]
    if len(address) != 1 or sizes != [len(strings)] or address[0] != elf.section_address(section[3]):
        raise ValueError(f"invalid ELF dynamic string table: {elf.path}")
    if elf.loader_bytes(address[0], len(strings)) != strings:
        raise ValueError(f"ELF dynamic strings differ from loader mapping: {elf.path}")
    return strings


def dynamic_entries(elf: ElfSections) -> tuple[list[tuple[int, int]], bytes]:
    sections = [item for item in elf.sections if item[0] == SECTION_DYNAMIC]
    if len(sections) > 1 or [(item[1], item[2]) for item in sections] != elf.dynamic_segments:
        raise ValueError(f"ELF dynamic sections do not match program headers: {elf.path}")
    if not sections:
        return [], b""
    section = sections[0]
    if (len(elf.dynamic_addresses) != 1 or elf.dynamic_addresses[0] != elf.section_address(elf.sections.index(section)) or
            elf.loader_bytes(elf.dynamic_addresses[0], section[2]) != elf.data(section)):
        raise ValueError(f"ELF dynamic entries differ from loader mapping: {elf.path}")
    if section[3] >= len(elf.sections) or elf.sections[section[3]][0] != SECTION_STRTAB:
        raise ValueError(f"invalid ELF dynamic string table: {elf.path}")
    data = elf.data(section)
    fmt = "qQ" if elf.bits == 2 else "iI"
    size = struct.calcsize(fmt)
    if len(data) % size:
        raise ValueError(f"invalid ELF dynamic entries: {elf.path}")
    entries = []
    for offset in range(0, len(data), size):
        tag, value = elf.unpack(fmt, data, offset)
        if tag == 0:
            return entries, checked_dynamic_strings(elf, entries, section)
        entries.append((tag, value))
    raise ValueError(f"ELF dynamic section is missing DT_NULL: {elf.path}")


def dynamic_version_count(elf: ElfSections) -> int:
    tags: dict[int, int] = {}
    entries, _ = dynamic_entries(elf)
    for tag, value in entries:
        if tag in (VERSION_NEED, VERSION_NEED_NUM):
            if tag in tags:
                raise ValueError(f"duplicate ELF version tag: {elf.path}")
            tags[tag] = value
    if bool(VERSION_NEED in tags) != bool(VERSION_NEED_NUM in tags):
        raise ValueError(f"incomplete ELF version tags: {elf.path}")
    return tags.get(VERSION_NEED_NUM, 0)


def version_name(elf: ElfSections, strings: bytes, offset: int) -> str:
    if offset >= len(strings) or (end := strings.find(b"\0", offset)) < 0:
        raise ValueError(f"invalid ELF version name: {elf.path}")
    return strings[offset:end].decode("utf-8")


def needed_version_pairs(elf: ElfSections, section: tuple[int, int, int, int, int]) -> list[tuple[str, str]]:
    """(needed file, version node) per version-needs record."""
    _, _, _, link, count = section
    if link >= len(elf.sections) or elf.sections[link][0] != SECTION_STRTAB:
        raise ValueError(f"invalid ELF version string table: {elf.path}")
    strings = elf.data(elf.sections[link])
    data = elf.data(section)
    versions: list[tuple[str, str]] = []
    offset = 0
    for index in range(count):
        version, aux_count, file_name, aux, following = elf.unpack("HHIII", data, offset)
        if version != 1 or not aux_count or not aux:
            raise ValueError(f"invalid ELF version needs record: {elf.path}")
        needed_file = version_name(elf, strings, file_name)
        aux_offset = offset + aux
        for aux_index in range(aux_count):
            _, _, _, name, next_aux = elf.unpack("IHHII", data, aux_offset)
            versions.append((needed_file, version_name(elf, strings, name)))
            if (aux_index + 1 < aux_count) != bool(next_aux) or (next_aux and next_aux < 16):
                raise ValueError(f"incomplete ELF version auxiliary records: {elf.path}")
            aux_offset += next_aux
        if (index + 1 < count) != bool(following) or (following and following < 16):
            raise ValueError(f"incomplete ELF version needs records: {elf.path}")
        offset += following
    return versions


def checked_version_needs(path: Path) -> tuple[list[tuple[str, str]], list[tuple[int, int]]]:
    """Version-needs pairs that match the loader-mapped bytes, and the dynamic entries."""
    elf = ElfSections(path)
    try:
        sections = [item for item in elf.sections if item[0] == SECTION_NEED]
        if sum(item[4] for item in sections) != dynamic_version_count(elf):
            raise ValueError(f"ELF version sections do not match dynamic tags: {path}")
        entries, strings = dynamic_entries(elf)
        if sections:
            address = [value for tag, value in entries if tag == VERSION_NEED]
            if (len(sections) != 1 or len(address) != 1 or
                    address[0] != elf.section_address(elf.sections.index(sections[0])) or
                    elf.loader_bytes(address[0], sections[0][2]) != elf.data(sections[0])):
                raise ValueError(f"ELF version needs differ from loader mapping: {path}")
            if sections[0][3] >= len(elf.sections) or elf.data(elf.sections[sections[0][3]]) != strings:
                raise ValueError(f"ELF version needs use different strings: {path}")
        return [pair for item in sections for pair in needed_version_pairs(elf, item)], entries
    finally:
        elf.stream.close()


def glibc_versions(path: Path, *, require_host: bool = True) -> list[tuple[int, int]]:
    pairs, entries = checked_version_needs(path)
    return glibc_requirements(path, [name for _, name in pairs], entries, require_host=require_host)


def version_needs(path: Path) -> dict[str, set[str]]:
    """{needed soname: version nodes} of one ELF."""
    needs: dict[str, set[str]] = {}
    for soname, node in checked_version_needs(path)[0]:
        needs.setdefault(soname, set()).add(node)
    return needs


def glibc_requirements(path: Path, versions: list[str], entries: list[tuple[int, int]], *, require_host: bool = True) -> list[tuple[int, int]]:
    result = [(int(match.group(1)), int(match.group(2))) for name in versions
              if (match := re.fullmatch(r"GLIBC_(\d+)\.(\d+)(?:\.\d+)*", name))]
    for name in versions:
        if name.startswith("GLIBC_ABI_"):
            if name != "GLIBC_ABI_DT_RELR" and require_host:
                raise ValueError(f"unknown glibc ABI version {name}: {path}")
            if name == "GLIBC_ABI_DT_RELR":
                result.append((2, 36))
    relr = [tag for tag, _ in entries if tag in (35, 36, 37)]
    if relr:
        if sorted(relr) != [35, 36, 37]:
            raise ValueError(f"invalid ELF DT_RELR entries: {path}")
        result.append((2, 36))
    return result


def needed(path: Path) -> list[str]:
    helper = Path(__file__).with_name("elf-needed.sh")
    command = 'source "$1"; elf_dynamic_needed "$2"'
    result = subprocess.run(["bash", "-c", command, "_", str(helper), str(path)],
                            text=True, capture_output=True, check=True)
    return result.stdout.splitlines()
