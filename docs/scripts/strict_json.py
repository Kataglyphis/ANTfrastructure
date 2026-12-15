"""JSON that refuses a key written twice: json alone keeps the last one, so a text merge silently drops the first."""

from __future__ import annotations

import json
from typing import Any


class DuplicateKey(ValueError):
    """A JSON object names one key twice."""


def _pairs(pairs: list[tuple[str, Any]]) -> dict[str, Any]:
    out: dict[str, Any] = {}
    for key, value in pairs:
        if key in out:
            raise DuplicateKey(f"duplicate key {key!r} in one JSON object (a text merge joined two objects?)")
        out[key] = value
    return out


def loads(text: str) -> Any:
    return json.loads(text, object_pairs_hook=_pairs)


def load_path(path: str) -> Any:
    """The file's JSON; a duplicate key stops the run with the path named."""
    with open(path, encoding="utf-8") as fh:
        text = fh.read()
    try:
        return loads(text)
    except DuplicateKey as e:
        raise SystemExit(f"{path}: {e}") from None
