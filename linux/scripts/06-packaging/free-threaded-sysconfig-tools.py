#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""fix|check PREFIX...: each Python tree, X.Y or X.Yt, names only compiler tools that run here, and links libpython into nothing. See docs/consumer-image-contract.md#the-free-threaded-python"""

import ast
import glob
import os
import re
import shutil
import sys
from collections.abc import Sequence

# What setuptools and meson read to compile, archive and link an extension.
TOOL_VARS = ("CC", "CXX", "AR", "LDSHARED", "LDCXXSHARED", "BLDSHARED", "LINKCC")

SYSCONFIG_VALUE = r"""(["']LIBPYTHON["']: ["'])([^"']+)"""
# What hands LIBPYTHON to a build, as (before)(value), and False where a cross-built X.Y has no such file; an embedding program keeps its -embed.pc and LIBS_EMBED. docs/linux-cross-failures.md#could-not-run-sizeof-test-binary
LIBPYTHON_AT = (
    ("lib/pkgconfig/python-{v}.pc", r"(?m)^(Libs:.*)(-lpython[\w.]+)", True),
    ("{data}/_sysconfigdata_*.py", SYSCONFIG_VALUE, True),
    ("{data}/_sysconfig_vars_*.json", SYSCONFIG_VALUE, True),
    ("lib/python{v}/config-*/Makefile", r"(?m)^(LIBPYTHON=[ \t]*)(\S+)", False),
    ("bin/python{v}-config", r'(?m)^(LIBS=")(-lpython[\w.]+)', False),
)


def say(msg: str) -> None:
    print(f"[ft-sysconfig] {msg}", flush=True)


def read(path: str) -> str:
    with open(path, encoding="utf-8") as f:
        return f.read()


def save(path: str, old: str, new: str, what: str) -> None:
    if new == old:
        return
    with open(path, "w", encoding="utf-8") as f:
        f.write(new)
    say(f"{path}: {what}")


def data_file(prefix: str) -> str:
    data = [path for lib in ("lib/python3.*", "lib/python3.*/lib-dynload")
            for path in glob.glob(os.path.join(prefix, lib, "_sysconfigdata_*.py"))]
    if len(data) != 1:
        sys.exit(f"[ft-sysconfig] ERROR: {prefix} holds {len(data)} _sysconfigdata_*.py under lib/python3.*, want 1")
    return data[0]


def libpython_at(prefix: str) -> list[tuple[str, str, list[str]]]:
    """Each place of this tree as (name, pattern, files)."""
    data = os.path.relpath(os.path.dirname(data_file(prefix)), prefix)
    version = data.split(os.sep)[1].removeprefix("python")
    places = []
    for place, pattern, always in LIBPYTHON_AT:
        name = place.format(v=version, data=data)
        files = sorted(glob.glob(os.path.join(prefix, name)))
        if files or always or os.path.basename(data) != "lib-dynload":
            places.append((name, pattern, files))
    return places


def build_time_vars(path: str) -> dict[str, object]:
    tree = ast.parse(read(path), path)
    for node in tree.body:
        if isinstance(node, ast.Assign) and any(getattr(t, "id", "") == "build_time_vars" for t in node.targets):
            return ast.literal_eval(node.value)
    sys.exit(f"[ft-sysconfig] ERROR: {path} assigns no build_time_vars")


def runs(tool: str) -> bool:
    if os.path.isabs(tool):
        return os.path.isfile(tool) and os.access(tool, os.X_OK)
    return shutil.which(tool) is not None


def missing(variables: dict[str, object]) -> list[tuple[str, str]]:
    out = []
    for var in TOOL_VARS:
        words = str(variables.get(var) or "").split()
        if words and not runs(words[0]):
            out.append((var, words[0]))
    return out


def check(prefix: str) -> int:
    data = data_file(prefix)
    bad = missing(build_time_vars(data))
    errors = []
    for name, pattern, files in libpython_at(prefix):
        if not files:
            errors.append(f"{prefix} has no {name}, so its LIBPYTHON went unread")
        errors += [f"{path} links libpython: {hit[0]}" for path in files for hit in re.finditer(pattern, read(path))]
    if bad:
        errors.append(f"{data} names tools this image lacks: " + " ".join(f"{v}={t}" for v, t in bad))
    for error in errors:
        say("ERROR: " + error)
    if errors:
        return 1
    say(f"every compiler tool {os.path.basename(data)} names runs here, and the tree links libpython into nothing")
    return 0


def fix(prefix: str) -> int:
    # A cross build records the toolchain stage's path; the target image carries the same name on PATH.
    swaps = {tool: os.path.basename(tool) for _, tool in missing(build_time_vars(data_file(prefix)))
             if os.path.isabs(tool) and shutil.which(os.path.basename(tool))}
    for path, pattern in [(path, pattern) for _, pattern, files in libpython_at(prefix) for path in files]:
        text = read(path)
        unlinked = new = re.sub(pattern, r"\1", text)
        save(path, text, unlinked, "links no libpython any more")
        for old, name in swaps.items():
            # The lookahead keeps .../riscv64-linux-gnu-gcc from matching inside .../riscv64-linux-gnu-gcc-ar.
            new = re.sub(re.escape(old) + r"(?![\w.+-])", name, new)
        save(path, unlinked, new, ", ".join(f"{old} -> {name}" for old, name in swaps.items()))
    return check(prefix)


def main(argv: Sequence[str]) -> int:
    if len(argv) < 3 or argv[1] not in ("fix", "check"):
        print(__doc__, file=sys.stderr)
        return 2
    return max([fix(prefix) if argv[1] == "fix" else check(prefix) for prefix in argv[2:]])


if __name__ == "__main__":
    sys.exit(main(sys.argv))
