#!/usr/bin/env python3
"""Print the digest the registry serves for a tag, given `nerdctl manifest inspect --verbose <tag>` on stdin and the tag as argv[1]."""
import json
import sys
from typing import NoReturn

import registry_client


def fail(message: str) -> NoReturn:
    print(f"ERROR: registry-digest.py: {message}", file=sys.stderr)
    sys.exit(1)


def index_digest(ref: str, children: list[str]) -> str:
    digest, manifest = registry_client.manifest(ref)
    listed = {m.get("digest") for m in manifest.get("manifests") or []}
    if listed:
        missing = [c for c in children if c not in listed]
        if missing:
            raise registry_client.RegistryError(f"{ref} moved between reads: index {digest} lacks {', '.join(missing)}")
    elif children != [digest]:
        raise registry_client.RegistryError(
            f"{ref} moved between reads: the registry serves {digest}, nerdctl saw {', '.join(children)}")
    return digest


def main() -> None:
    try:
        data = json.load(sys.stdin)
    except (json.JSONDecodeError, ValueError) as exc:
        fail(f"invalid JSON input: {exc}")

    entries = data if isinstance(data, list) else [data]
    if not entries:
        fail("empty JSON array")
    try:
        descriptors = [entry["Descriptor"] for entry in entries]
        children = [str(d["digest"] or "") for d in descriptors]
    except (KeyError, TypeError) as exc:
        fail(f"cannot resolve Descriptor.digest: {exc}")
    if not all(children):
        fail("empty digest")

    # A platform on the descriptor means nerdctl descended into an index, whose own digest it never prints.
    if len(entries) == 1 and not descriptors[0].get("platform"):
        print(children[0])
        return
    if len(sys.argv) < 2 or not sys.argv[1]:
        fail("an index needs its image reference as argv[1] to read its digest from the registry")
    try:
        print(index_digest(sys.argv[1], children))
    except registry_client.RegistryError as exc:
        fail(str(exc))


if __name__ == "__main__":
    main()
