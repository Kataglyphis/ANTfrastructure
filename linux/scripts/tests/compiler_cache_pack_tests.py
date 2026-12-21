"""compiler-cache-pack's pack.py on made-up sccache entries; not covered: a real sccache and actions/cache (actions-selftest.yml runs both)."""

from __future__ import annotations

import importlib
import os
import random
import sys
import tarfile
import tempfile
import unittest
import zipfile
from pathlib import Path

from compression import zstd

ACTION = Path(__file__).resolve().parents[3] / ".github" / "actions" / "compiler-cache-pack"
sys.path.insert(0, str(ACTION))
pack = importlib.import_module("pack")

SHARED = random.Random(1).randbytes(200_000)
STAMP = 1_700_000_000.25


def entry(path: Path, members: dict[str, bytes], mode: int = 0o644) -> None:
    """Write an entry as sccache does: a zip of stored members, each one zstd frame."""
    path.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(path, "w", zipfile.ZIP_STORED) as out:
        for name, content in members.items():
            info = zipfile.ZipInfo(name)
            info.external_attr = mode << 16
            out.writestr(info, zstd.compress(content, 3))
    os.utime(path, (STAMP, STAMP))


def members(path: Path) -> list[tuple[str, int, int, bytes]]:
    with zipfile.ZipFile(path) as source:
        return [(i.filename, i.external_attr, i.compress_type, zstd.decompress(source.read(i))) for i in source.infolist()]


class Pack(unittest.TestCase):
    def setUp(self) -> None:
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.base = Path(folder.name)
        self.cache, self.stream, self.out = (self.base / n for n in ("cache", "stream", "out"))
        for index in range(12):
            entry(self.cache / "sccache" / str(index) / "key", {"obj": SHARED + bytes([index]), "stderr": b""}, 0o755)

    def round_trip(self) -> tuple[int, int]:
        return pack.pack(self.cache, self.stream), pack.unpack(self.stream, self.out)

    def test_entries_come_back_as_sccache_reads_them(self) -> None:
        self.assertEqual(self.round_trip(), (12, 12))
        for path in self.cache.rglob("key"):
            back = self.out / path.relative_to(self.cache)
            self.assertEqual(members(path), members(back))
            # sccache evicts by age, so a lost time would drop the wrong entries.
            self.assertEqual(back.stat().st_mtime, STAMP)

    def test_equal_content_is_stored_once(self) -> None:
        pack.pack(self.cache, self.stream)
        before = sum(p.stat().st_size for p in self.cache.rglob("key"))
        self.assertLess(self.stream.stat().st_size * 6, before)

    def test_other_files_stay_byte_for_byte(self) -> None:
        others = {
            "index": b"\x00not a zip", "empty": b"", "broken": b"PK\x03\x04 cut off",
            "frame": zstd.compress(b"a lone frame"),
        }
        for name, content in others.items():
            (self.cache / name).write_bytes(content)
        with zipfile.ZipFile(self.cache / "plain.zip", "w", zipfile.ZIP_DEFLATED) as out:
            out.writestr("crate", b"x" * 5000)
        others["plain.zip"] = (self.cache / "plain.zip").read_bytes()
        self.assertEqual(self.round_trip(), (12, 12))
        self.assertEqual({n: (self.out / n).read_bytes() for n in others}, others)

    def test_a_damaged_stream_raises(self) -> None:
        pack.pack(self.cache, self.stream)
        data = bytearray(self.stream.read_bytes())
        data[len(data) // 2] ^= 0xFF
        for content in (bytes(data), bytes(data[: len(data) // 2])):
            self.stream.write_bytes(content)
            with self.assertRaises((zstd.ZstdError, EOFError, OSError, ValueError, tarfile.TarError)):
                pack.unpack(self.stream, self.out)

    def test_a_path_outside_the_target_is_refused(self) -> None:
        with zstd.open(self.stream, "wb") as out, tarfile.open(fileobj=out, mode="w|") as tar:
            header = tarfile.TarInfo("../escaped")
            header.pax_headers = {pack.MEMBERS_FIELD: "[]"}
            tar.addfile(header)
        with self.assertRaises(tarfile.FilterError):
            pack.unpack(self.stream, self.out)
        self.assertFalse((self.base / "escaped").exists())


if __name__ == "__main__":
    unittest.main()
