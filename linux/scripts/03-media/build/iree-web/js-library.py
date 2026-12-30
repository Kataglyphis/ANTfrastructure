#!/usr/bin/env python3
"""Write Emscripten's JavaScript library for what IREE's browser headers import. See docs/web-ai-runtimes.md § IREE"""

from __future__ import annotations

import re
import sys
from pathlib import Path

HEADERS = {"webgpu": "hal/drivers/webgpu/webgpu_imports.h", "proactor": "async/platform/js/imports.h"}
IMPORT = re.compile(r'import_name\("(\w+)"\)\)\)\s*extern\s+\w+\s+(\w+)\(')


def library(runtime: Path) -> str:
    """Each imported C symbol forwards to the function of the same name in Module.iree.<host>."""
    lines = []
    for host, header in HEADERS.items():
        found = IMPORT.findall((runtime / header).read_text(encoding="utf-8"))
        if not found:
            raise SystemExit(f"{header} declares no import: upstream changed its form")
        lines += [f"  {symbol}: (...a) => Module['iree'].{host}.{name}(...a)," for name, symbol in found]
    return "addToLibrary({\n" + "\n".join(lines) + "\n});\n"


if __name__ == "__main__":
    Path(sys.argv[2]).write_text(library(Path(sys.argv[1]) / "runtime/src/iree"), encoding="utf-8")
