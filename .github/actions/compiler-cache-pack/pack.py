"""Writes a compiler cache as one zstd stream for actions/cache, and restores it.

sccache compresses each object on its own, so actions/cache finds nothing left to compress across files.
Here the objects go into the stream uncompressed, and unpack compresses each one again, as sccache reads it.
"""

from __future__ import annotations

import collections
import io
import json
import os
import pathlib
import sys
import tarfile
import zipfile
from concurrent.futures import Future, ThreadPoolExecutor
from typing import TYPE_CHECKING, Any

from compression import zstd

if TYPE_CHECKING:
    from collections.abc import Callable, Iterable, Iterator

STREAM_NAME = "compiler-cache.tar.zst"
# The tar header field that lists a rewritten entry's zip members.
MEMBERS_FIELD = "KATAGLYPHIS.sccache"
FRAME_MAGIC = b"\x28\xb5\x2f\xfd"
# sccache's own default (SCCACHE_CACHE_ZSTD_LEVEL), so an entry keeps its size.
ENTRY_LEVEL = 3
# 1 GiB, what actions/cache itself passes to zstd (--long=30).
WINDOW_LOG = 30
# tarfile's own 10 KiB blocks tripled the run time.
BLOCKS: dict[str, Any] = {"bufsize": 1 << 20, "copybufsize": 1 << 20}
WORKERS = min(os.process_cpu_count() or 1, 8)

type Stamp = tuple[int, int, int, int, int, int]
type Member = tuple[str, int, int, Stamp, int]


def _open_entry(data: bytes) -> tuple[list[Member], bytes] | None:
    """Return an sccache entry's members and their joined raw content, or None for any other file."""
    if data[:4] != b"PK\x03\x04":
        return None
    members: list[Member] = []
    raw: list[bytes] = []
    try:
        with zipfile.ZipFile(io.BytesIO(data)) as entry:
            for info in entry.infolist():
                frame = entry.read(info)
                if info.compress_type != zipfile.ZIP_STORED or frame[:4] != FRAME_MAGIC:
                    return None
                raw.append(zstd.decompress(frame))
                members.append((info.filename, info.external_attr, info.create_system, info.date_time, len(raw[-1])))
    except (zipfile.BadZipFile, zstd.ZstdError):
        return None
    return members, b"".join(raw)


def _close_entry(members: list[Member], raw: bytes) -> bytes:
    """Rebuild the sccache entry that _open_entry took apart."""
    out = io.BytesIO()
    start = 0
    with zipfile.ZipFile(out, "w", zipfile.ZIP_STORED) as entry:
        for name, external_attr, create_system, date_time, size in members:
            year, month, day, hour, minute, second = date_time
            info = zipfile.ZipInfo(name, (year, month, day, hour, minute, second))
            info.external_attr, info.create_system = external_attr, create_system
            entry.writestr(info, zstd.compress(raw[start : start + size], ENTRY_LEVEL))
            start += size
    return out.getvalue()


def _in_order[Item, Result](work: Callable[[Item], Result], items: Iterable[Item]) -> Iterator[Result]:
    """Map in threads, in order, with few results in memory at a time."""
    pending: collections.deque[Future[Result]] = collections.deque()
    with ThreadPoolExecutor(WORKERS) as pool:
        for item in items:
            pending.append(pool.submit(work, item))
            if len(pending) > 2 * WORKERS:
                yield pending.popleft().result()
        while pending:
            yield pending.popleft().result()


def pack(source: pathlib.Path, stream: pathlib.Path) -> int:
    """Write source's tree to stream; return how many sccache entries went in uncompressed."""
    options: dict[int, int] = {
        zstd.CompressionParameter.compression_level: 3,
        zstd.CompressionParameter.window_log: WINDOW_LOG,
        zstd.CompressionParameter.enable_long_distance_matching: 1,
        zstd.CompressionParameter.checksum_flag: 1,
        zstd.CompressionParameter.nb_workers: WORKERS,
    }
    opened_count = 0

    def load(path: pathlib.Path) -> tuple[pathlib.Path, bytes, tuple[list[Member], bytes] | None]:
        data = path.read_bytes() if path.is_file() and not path.is_symlink() else b""
        return path, data, _open_entry(data)

    with zstd.open(stream, "wb", options=options) as out, tarfile.open(fileobj=out, mode="w|", **BLOCKS) as tar:
        for path, data, opened in _in_order(load, sorted(source.rglob("*"))):
            header = tar.gettarinfo(path, path.relative_to(source).as_posix())
            if header.islnk():
                header.type, header.linkname = tarfile.REGTYPE, ""
            if opened:
                members, data = opened
                header.pax_headers = {MEMBERS_FIELD: json.dumps(members)}
                opened_count += 1
            header.size = len(data)
            tar.addfile(header, io.BytesIO(data))
    return opened_count


def _write_entry(job: tuple[pathlib.Path, tarfile.TarInfo, bytes]) -> None:
    target, header, raw = job
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes(_close_entry(json.loads(header.pax_headers[MEMBERS_FIELD]), raw))
    target.chmod(header.mode | 0o600)
    os.utime(target, (header.mtime, header.mtime))


def unpack(stream: pathlib.Path, target: pathlib.Path) -> int:
    """Restore the tree that pack read; return how many sccache entries were rebuilt."""
    decode: dict[int, int] = {zstd.DecompressionParameter.window_log_max: WINDOW_LOG}

    def entries(tar: tarfile.TarFile) -> Iterator[tuple[pathlib.Path, tarfile.TarInfo, bytes]]:
        for header in tar:
            if MEMBERS_FIELD not in header.pax_headers:
                tar.extract(header, target, filter="data")
                continue
            safe = tarfile.data_filter(header, str(target))
            content = tar.extractfile(header)
            if safe is None or content is None:
                raise tarfile.ExtractError(header.name)
            yield target / safe.name, header, content.read()

    with zstd.open(stream, "rb", options=decode) as source, tarfile.open(fileobj=source, mode="r|", **BLOCKS) as tar:
        return sum(1 for _ in _in_order(_write_entry, entries(tar)))


def main(arguments: list[str]) -> int:
    """Run `pack <directory> <stream>` or `unpack <stream> <directory>`."""
    actions = {"pack": pack, "unpack": unpack}
    if len(arguments) != 3 or arguments[0] not in actions:
        print("usage: pack.py pack <directory> <stream> | unpack <stream> <directory>", file=sys.stderr)
        return 2
    count = actions[arguments[0]](pathlib.Path(arguments[1]), pathlib.Path(arguments[2]))
    print(f"{arguments[0]}: {count} sccache entries")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
