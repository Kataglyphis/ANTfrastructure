#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""The patch register's records: where they live, how a ref is spelled, and how they are read.

docs/patch-register.md#a-record
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from strict_json import loads as strict_loads

DATA_DIR = "docs/patches"
REF = re.compile(r"^(?:(?P<gh>[\w.-]+/[\w.-]+)#(?P<num>\d+)|gitlab:(?P<gl>[\w./-]+)(?P<kind>[!#])(?P<glnum>\d+)|url:(?P<url>https?://\S+))$")


def load_records(root: Path) -> list[dict]:
    """Every record of every docs/patches/*.json, in file order."""
    records: list[dict] = []
    for path in sorted((root / DATA_DIR).glob("*.json")):
        data = strict_loads(path.read_text(encoding="utf-8"))
        if not isinstance(data, list):
            raise TypeError(f"{path.relative_to(root)}: a register file is a JSON list of records")
        records.extend(data)
    return records
