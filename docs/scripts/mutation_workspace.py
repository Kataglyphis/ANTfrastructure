"""Own disposable mutation mirrors; path checks do not authenticate concurrent writers or prove cache hits."""

from __future__ import annotations

import ntpath
import os
import shutil
import stat
import sys
import tempfile
import time
from collections.abc import Callable, Generator
from contextlib import contextmanager
from pathlib import Path
from typing import IO

if sys.platform == "win32":
    import msvcrt
else:
    import fcntl

PREFIX = "mutation-gate-"
LOCK = ".lock"
STALE_SECONDS = 6 * 3600


def scratch_root() -> Path:
    """Disk scratch for the mirrors: /tmp is RAM on a build host; see docs/mutation-gate.md#the-mirrors-live-on-disk."""
    explicit = os.environ.get("KATAGLYPHIS_SCRATCH_DIR")
    cache = os.environ.get("XDG_CACHE_HOME") or str(Path.home() / ".cache")
    root = Path(explicit) if explicit else Path(cache) / "kataglyphis" / "scratch"
    root.mkdir(parents=True, exist_ok=True)
    return root


def try_lock(handle: IO[bytes]) -> bool:
    """Take the run's lock without waiting; the kernel drops it when its holder dies, even by SIGKILL."""
    try:
        if sys.platform == "win32":
            msvcrt.locking(handle.fileno(), msvcrt.LK_NBLCK, 1)
        else:
            fcntl.flock(handle.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        return False
    return True


def _cwd_inside(path: Path) -> bool:
    """A legacy dir has no lock, so a process working in it is the only sign of a live run (Linux only)."""
    proc = Path("/proc")
    if not proc.is_dir():
        return False
    for entry in proc.iterdir():
        try:
            if entry.name.isdigit() and Path(os.readlink(entry / "cwd")).is_relative_to(path):
                return True
        except OSError:
            continue
    return False


def _in_use(path: Path) -> bool:
    lock = path / LOCK
    if not lock.is_file():
        return _cwd_inside(path)
    with lock.open("rb") as handle:
        return not try_lock(handle)


def reap_stale(root: Path, now: float | None = None, max_age: float = STALE_SECONDS) -> list[Path]:
    """Remove this gate's dirs under root older than max_age that no live run holds."""
    now = time.time() if now is None else now
    reaped = []
    for path in sorted(root.glob(PREFIX + "*")):
        try:
            info = path.lstat()
        except OSError:
            continue
        if (not stat.S_ISDIR(info.st_mode) or now - info.st_mtime < max_age
                or (hasattr(os, "getuid") and info.st_uid != os.getuid()) or _in_use(path)):
            continue
        shutil.rmtree(path, ignore_errors=True)
        reaped.append(path)
    return reaped


def validate_workspace_root(source: str, requested: str) -> Path:
    """An explicit workspace must be a literal absolute path outside the source tree."""
    root = Path(requested)
    if not root.is_absolute() or os.path.abspath(requested) != requested:
        raise ValueError("--workspace-root must be an absolute normalized path")
    if root.parent.resolve(strict=True) != root.parent:
        raise ValueError("--workspace-root parent must not contain symlinks")
    source_path = Path(source).resolve(strict=True)
    if root.is_relative_to(source_path) or source_path.is_relative_to(root):
        raise ValueError("--workspace-root must not overlap the source tree")
    return root


@contextmanager
def mutation_workspaces(source: str, requested: str | None) -> Generator[Callable[[], str], None, None]:
    """Own fresh mirrors; fixed private roots aid Rust cache keys without sharing writable workspaces."""
    roots: list[str] = []
    explicit = validate_workspace_root(source, requested) if requested is not None else None
    identity: tuple[int, int] | None = None
    held: IO[bytes] | None = None
    if explicit is not None:
        explicit.mkdir(mode=0o700)
        info = explicit.lstat()
        identity = (info.st_dev, info.st_ino)
        run = explicit
    else:
        scratch = scratch_root()
        # Mirrors made before the move to disk still sit in the temp dir.
        for place in (scratch, Path(tempfile.gettempdir())):
            reap_stale(place)
        run = Path(tempfile.mkdtemp(prefix=PREFIX, dir=scratch))
        held = (run / LOCK).open("wb")
        try_lock(held)

    def allocate() -> str:
        path = run / f"worker-{len(roots)}"
        path.mkdir(mode=0o700)
        roots.append(str(path))
        return str(path)

    try:
        yield allocate
    finally:
        if explicit is None:
            if held is not None:
                held.close()
            shutil.rmtree(run, ignore_errors=True)
        else:
            current = explicit.lstat()
            if (current.st_dev, current.st_ino) != identity or explicit.parent.resolve(strict=True) != explicit.parent:
                raise ValueError("Explicit mutation workspace identity changed; refusing cleanup")
            shutil.rmtree(explicit)


def tree_bytes(root: str) -> int:
    """Bytes under root, links not followed: what one more mirror of it costs."""
    total = 0
    for dirpath, _dirnames, filenames in os.walk(root):
        for name in filenames:
            try:
                total += os.lstat(os.path.join(dirpath, name)).st_size
            except OSError:
                pass
    return total


def mirror_cap(mirror_bytes: int, free_bytes: int) -> int:
    """Mirrors that fit a quarter of the scratch filesystem's free space, which a build may need too."""
    return max(1, free_bytes // 4 // max(mirror_bytes, 1))


def room_for_mirror(src: str, workspace: str) -> bool:
    """False, with the reason, when not even one mirror fits a quarter of the scratch's free space."""
    size, free = tree_bytes(src), shutil.disk_usage(workspace).free
    if free // 4 >= size:
        return True
    sys.stderr.write(
        f"FAIL: one mirror of {size // 2**20} MB needs {4 * size // 2**20} MB free under "
        f"{os.path.dirname(workspace)}, which has {free // 2**20} MB; free space or set KATAGLYPHIS_SCRATCH_DIR\n"
    )
    return False


def relative_file_path(path: str, label: str) -> str:
    """Require a portable relative file name without components that could leave a mirror."""
    if (not isinstance(path, str) or not path or "\\" in path
            or ntpath.splitdrive(path)[0]
            or any(part in ("", ".", "..") for part in path.split("/"))):
        raise ValueError(f"{label} must be a normalized relative path inside the mutation root")
    return path


def drop_bytecode(path: str) -> None:
    """Python trusts a cached .pyc whose source size and mtime second match, so a same-size mutant can run stale code."""
    stem, ext = os.path.splitext(os.path.basename(path))
    if ext != ".py":
        return
    cache = os.path.join(os.path.dirname(path), "__pycache__")
    for name in os.listdir(cache) if os.path.isdir(cache) else ():
        if name.startswith(stem + ".") and name.endswith(".pyc"):
            os.unlink(os.path.join(cache, name))
