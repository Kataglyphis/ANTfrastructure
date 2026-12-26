#!/usr/bin/env python3
"""Mark shared libraries in place so that dlclose never unmaps them (DF_1_NODELETE): elf-nodelete.py FILE..."""
from __future__ import annotations

import struct
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from python_app_deb_elf import ElfSections, dynamic_entries

DT_FLAGS_1 = 0x6FFFFFFB
DF_1_NODELETE = 0x8


def flags_row(elf: ElfSections) -> tuple[int, bytes]:
    """The file offset and the bytes of a DT_FLAGS_1 row that carries NODELETE, in a spare row where none exists."""
    entries, _ = dynamic_entries(elf)
    if not entries:
        raise ValueError(f"no dynamic section: {elf.path}")
    start, length = elf.dynamic_segments[0]
    layout = elf.endian + ("qQ" if elf.bits == 2 else "iI")
    size = struct.calcsize(layout)
    tags = [tag for tag, _ in entries]
    row = tags.index(DT_FLAGS_1) if DT_FLAGS_1 in tags else len(tags)
    spare = elf.read(start, length)[len(tags) * size :]
    if row == len(tags) and (len(spare) < 2 * size or any(spare)):
        raise ValueError(f"no spare dynamic entry: {elf.path}")
    return start + row * size, struct.pack(layout, DT_FLAGS_1, dict(entries).get(DT_FLAGS_1, 0) | DF_1_NODELETE)


def keep_loaded(path: Path) -> None:
    elf = ElfSections(path)
    try:
        offset, row = flags_row(elf)
    finally:
        elf.stream.close()
    with path.open("r+b") as stream:
        stream.seek(offset)
        stream.write(row)


if __name__ == "__main__":
    for name in sys.argv[1:]:
        keep_loaded(Path(name))
        print(f"OK: {name} stays loaded after dlclose")
