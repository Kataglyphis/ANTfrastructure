#!/usr/bin/env python3
"""Give an exported stage its previous digest back when only timestamps differ. See docs/stage-uploads.md#the-same-content-keeps-its-digest"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
from pathlib import Path
from typing import Any

MANIFEST_TYPES = ("application/vnd.oci.image.manifest.v1+json", "application/vnd.docker.distribution.manifest.v2+json")
# BuildKit's embedded cache lists the same layers with their creation times.
TIMED_KEYS = ("created", "moby.buildkit.cache.v0")
REMEMBERED = ("manifest.json", "config.json")


def blob(layout: Path, descriptor: dict[str, Any]) -> bytes:
    algorithm, _, name = str(descriptor["digest"]).partition(":")
    return (layout / "blobs" / algorithm / name).read_bytes()


def digest_of(data: bytes) -> str:
    return "sha256:" + hashlib.sha256(data).hexdigest()


def content(manifest: bytes, config: bytes) -> tuple[dict[str, Any], dict[str, Any]]:
    """Everything a child build can see: the layers, the annotations and the settings, without any time."""
    outer = json.loads(manifest)
    outer.pop("config", None)
    inner = {key: value for key, value in json.loads(config).items() if key not in TIMED_KEYS}
    inner["history"] = [{key: value for key, value in step.items() if key != "created"} for step in inner.get("history", [])]
    return outer, inner


def write(path: Path, data: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    part = path.with_name(path.name + ".part")
    part.write_bytes(data)
    os.replace(part, path)


def previous(memory: Path) -> tuple[bytes, bytes] | None:
    """The remembered manifest and config, or nothing when they are missing or do not belong together."""
    try:
        manifest, config = ((memory / name).read_bytes() for name in REMEMBERED)
        return (manifest, config) if json.loads(manifest)["config"]["digest"] == digest_of(config) else None
    except (OSError, ValueError, KeyError, TypeError):
        return None


def keep(layout: Path, memory: Path) -> str:
    index_path = layout / "index.json"
    index = json.loads(index_path.read_bytes())
    if len(index["manifests"]) != 1 or index["manifests"][0].get("mediaType") not in MANIFEST_TYPES:
        return "not one plain image, so its digest stays"
    entry = index["manifests"][0]
    manifest = blob(layout, entry)
    config = blob(layout, json.loads(manifest)["config"])
    old = previous(memory)
    if old is None or content(*old) != content(manifest, config):
        for name, data in zip(REMEMBERED, (manifest, config), strict=True):
            write(memory / name, data)
        return f"new content {entry['digest']}"
    if digest_of(old[0]) == entry["digest"]:
        return f"unchanged {entry['digest']}"
    for data in old:
        write(layout / "blobs" / "sha256" / digest_of(data).removeprefix("sha256:"), data)
    was = entry["digest"]
    entry.update(digest=digest_of(old[0]), size=len(old[0]))
    write(index_path, json.dumps(index).encode())
    return f"only timestamps differ from the last build: {was} keeps the digest {entry['digest']}"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("layout", type=Path, help="the OCI layout BuildKit just wrote")
    parser.add_argument("memory", type=Path, help="the folder that holds this stage's last manifest and config")
    args = parser.parse_args()
    try:
        print(keep(args.layout, args.memory))
    except (OSError, ValueError, KeyError, TypeError) as error:
        print(f"cannot compare {args.layout} with the last build: {error!r}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
