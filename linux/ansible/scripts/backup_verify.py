#!/usr/bin/env python3
"""Reads the backups on the NAS back and prints what it found for node_exporter's textfile collector.

Run by playbooks/backup.yml while the share is mounted; see ../README.md#backups-to-the-nas. It needs no key, so it
proves that each copy is whole and current, not that it decrypts: the age bundle's header names every recipient, the
Home Assistant archive opens and its backup.json reads, and the Nextcloud Borg mirror has its config and an index.
"""

from __future__ import annotations

import argparse
import json
import tarfile
from pathlib import Path

AGE_MAGIC = b"age-encryption.org/v1\n"


def newest(directory: Path, pattern: str) -> Path | None:
    files = [p for p in directory.glob(pattern) if p.is_file()]
    return max(files, key=lambda p: p.stat().st_mtime) if files else None


def check_secrets(target: Path, host: str, recipients: int) -> tuple[bool, float]:
    bundle = newest(target / "secrets" / host, f"{host}-*.tar.gz.age")
    if bundle is None:
        return False, 0.0
    with bundle.open("rb") as f:
        head = f.read(8192)
    end = head.find(b"\n--- ")
    stanzas = head[:end].count(b"\n-> X25519 ") if end > 0 else 0
    payload = bundle.stat().st_size - head.find(b"\n", end + 1) - 1 if end > 0 else 0
    whole = head.startswith(AGE_MAGIC) and stanzas == recipients and payload > 0
    return whole, bundle.stat().st_mtime


def check_homeassistant(target: Path) -> tuple[bool, float]:
    archive = newest(target / "homeassistant", "*.tar")
    if archive is None:
        return False, 0.0
    try:
        with tarfile.open(archive) as tar:
            member = next(m for m in tar.getmembers() if m.name.lstrip("./") == "backup.json")
            extracted = tar.extractfile(member)
            if extracted is None:
                return False, archive.stat().st_mtime
            meta = json.load(extracted)
    except (tarfile.TarError, StopIteration, OSError, ValueError, TypeError):
        return False, archive.stat().st_mtime
    return bool(meta.get("name") and meta.get("date")), archive.stat().st_mtime


def check_nextcloud(target: Path, host: str) -> tuple[bool, float]:
    repo = target / "nextcloud" / host / "borg"
    config = repo / "config"
    index = newest(repo, "index.*")
    if not config.is_file() or index is None:
        return False, 0.0
    return "[repository]" in config.read_text(errors="replace"), index.stat().st_mtime


def metric(name: str, kind: str, text: str, rows: dict[str, float]) -> str:
    lines = [f"# HELP {name} {text}", f"# TYPE {name} {kind}"]
    lines += [f'{name}{{source="{source}"}} {value:.0f}' for source, value in sorted(rows.items())]
    return "\n".join(lines) + "\n"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--target", type=Path, required=True)
    parser.add_argument("--recipients", type=int, default=1)
    parser.add_argument("--secrets", default="", help="comma-separated hosts whose secrets are bundled")
    parser.add_argument("--nextcloud", default="", help="comma-separated hosts whose AIO repo is mirrored")
    parser.add_argument("--homeassistant", action="store_true")
    args = parser.parse_args()

    results: dict[str, tuple[bool, float]] = {}
    for host in filter(None, args.secrets.split(",")):
        results[f"secrets-{host}"] = check_secrets(args.target, host, args.recipients)
    for host in filter(None, args.nextcloud.split(",")):
        results[f"nextcloud-{host}"] = check_nextcloud(args.target, host)
    if args.homeassistant:
        results["homeassistant"] = check_homeassistant(args.target)

    print(metric("fleet_backup_verified", "gauge", "The newest copy on the NAS read back whole (1) or not (0)",
                 {k: float(v[0]) for k, v in results.items()}), end="")
    print(metric("fleet_backup_newest_timestamp_seconds", "gauge", "When the newest copy on the NAS was written",
                 {k: v[1] for k, v in results.items()}), end="")


if __name__ == "__main__":
    main()
