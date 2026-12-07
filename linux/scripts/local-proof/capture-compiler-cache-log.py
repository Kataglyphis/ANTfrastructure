#!/usr/bin/env python3
"""Retain the image's existing cache error log; file presence does not attribute errors to a build phase."""

import hashlib
import json
import os
import stat
import sys
from pathlib import Path


def error_log() -> Path:
    """The log this uid's server wrote, found as the drain finds it: docs/build-cache-tiers.md#disabled-caching-and-the-error-log."""
    named = os.environ.get("SCCACHE_ERROR_LOG", "/tmp/sccache.log")
    user = Path(os.environ.get("TMPDIR") or "/tmp") / f"sccache-{os.getuid()}.log"
    if not named or (not (os.path.isfile(named) and os.access(named, os.W_OK)) and user.is_file()):
        return user
    return Path(named)


def main() -> None:
    source = error_log()
    output = Path(sys.argv[1])
    assert output.is_dir() and not (output / "capture.json").exists()
    record = {"source": str(source), "status": "missing", "scope": __doc__}
    if source.exists() or source.is_symlink():
        info = source.lstat()
        assert stat.S_ISREG(info.st_mode) and info.st_size <= 64 * 1024 * 1024
        raw = source.read_bytes()
        assert len(raw) == info.st_size
        target = output / "sccache-error.log"
        with target.open("xb") as stream:
            stream.write(raw)
        target.chmod(0o600)
        record.update(status="captured", size=len(raw), sha256=hashlib.sha256(raw).hexdigest())
    (output / "capture.json").write_text(json.dumps(record, indent=2) + "\n")
    print(json.dumps(record))


if __name__ == "__main__":
    main()
