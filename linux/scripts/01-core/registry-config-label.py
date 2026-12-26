#!/usr/bin/env python3
"""Print one image-config LABEL of a remote image without pulling it; `nerdctl image inspect` sees only the local store.

Exit 0 found, 2 absent, 1 unreadable; an auth failure is 1, never 2, so it cannot pass for missing provenance.
"""
import sys

import registry_client

EXIT_OK = 0
EXIT_UNREADABLE = 1
EXIT_ABSENT = 2


def read_label(ref: str, key: str) -> str:
    """The label's value, or "" when the image has none."""
    if registry_client.split_ref(ref)[0] == registry_client.DOCKER_HUB:
        raise registry_client.RegistryError(f"{ref} names no registry")
    # An index has no single config, and picking one would answer about the wrong image.
    config = (registry_client.manifest(ref)[1].get("config") or {}).get("digest")
    if not config:
        raise registry_client.RegistryError(f"{ref} is not one image")
    labels = (registry_client.image_config(ref, config).get("config") or {}).get("Labels") or {}
    return str(labels.get(key) or "")


def main(argv: list[str]) -> int:
    if len(argv) != 3:
        print(f"usage: {argv[0]} <image-ref> <label-key>", file=sys.stderr)
        return EXIT_UNREADABLE
    try:
        value = read_label(argv[1], argv[2])
    except registry_client.RegistryError as exc:
        print(f"ERROR: registry-config-label.py: {exc}", file=sys.stderr)
        return EXIT_UNREADABLE
    sys.stdout.write(value)
    return EXIT_OK if value else EXIT_ABSENT


if __name__ == "__main__":
    sys.exit(main(sys.argv))
