#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""fix|check PREFIX: the X.Yt tree names only compiler tools that run here, and links libpython into nothing. See docs/consumer-image-contract.md#the-free-threaded-python"""

import ast
import glob
import os
import re
import shutil
import sys
from collections.abc import Sequence

# What setuptools and meson read to compile, archive and link an extension.
TOOL_VARS = ("CC", "CXX", "AR", "LDSHARED", "LDCXXSHARED", "BLDSHARED", "LINKCC")

# Every place that hands LIBPYTHON to a build, as (before)(value); only an embedding program needs it, so -embed.pc and LIBS_EMBED keep it. docs/linux-cross-failures.md#could-not-run-sizeof-test-binary
LIBPYTHON_AT = (
    ("lib/pkgconfig/python-3.*t.pc", r"(?m)^(Libs:.*)(-lpython[\w.]+)"),
    ("lib/python3.*t/_sysconfig*_t_*", r"""(["']LIBPYTHON["']: ["'])([^"']+)"""),
    ("lib/python3.*t/config-*/Makefile", r"(?m)^(LIBPYTHON=[ \t]*)(\S+)"),
    ("bin/python3.*t-config", r'(?m)^(LIBS=")(-lpython[\w.]+)'),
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


def tree_files(prefix: str) -> tuple[str, list[str]]:
    data = sorted(glob.glob(os.path.join(prefix, "lib", "python3.*t", "_sysconfigdata_t_*.py")))
    if len(data) != 1:
        sys.exit(f"[ft-sysconfig] ERROR: {prefix} holds {len(data)} lib/python3.*t/_sysconfigdata_t_*.py, want 1")
    lib = os.path.dirname(data[0])
    # sysconfig reads the .py; the 3.14+ JSON twin and the config Makefile carry the same values for other readers.
    twins = glob.glob(os.path.join(lib, "_sysconfig_vars_t_*.json")) + glob.glob(os.path.join(lib, "config-*", "Makefile"))
    return data[0], sorted(twins)


def libpython_at(prefix: str) -> list[tuple[str, str]]:
    return [(path, pattern) for name, pattern in LIBPYTHON_AT for path in sorted(glob.glob(os.path.join(prefix, name)))]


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
    data, _ = tree_files(prefix)
    bad = missing(build_time_vars(data))
    errors = [f"{path} links libpython: {hit[0]}" for path, pattern in libpython_at(prefix)
              for hit in re.finditer(pattern, read(path))]
    if bad:
        errors.append(f"{data} names tools this image lacks: " + " ".join(f"{v}={t}" for v, t in bad))
    for error in errors:
        say("ERROR: " + error)
    if errors:
        return 1
    say(f"every compiler tool {os.path.basename(data)} names runs here, and the tree links libpython into nothing")
    return 0


def fix(prefix: str) -> int:
    data, twins = tree_files(prefix)
    # A cross build records the toolchain stage's path; the target image carries the same name on PATH.
    swaps = {tool: os.path.basename(tool) for _, tool in missing(build_time_vars(data))
             if os.path.isabs(tool) and shutil.which(os.path.basename(tool))}
    for path in [data, *twins]:
        text = new = read(path)
        for old, name in swaps.items():
            # The lookahead keeps .../riscv64-linux-gnu-gcc from matching inside .../riscv64-linux-gnu-gcc-ar.
            new = re.sub(re.escape(old) + r"(?![\w.+-])", name, new)
        save(path, text, new, ", ".join(f"{old} -> {name}" for old, name in swaps.items()))
    for path, pattern in libpython_at(prefix):
        text = read(path)
        save(path, text, re.sub(pattern, r"\1", text), "links no libpython any more")
    return check(prefix)


def main(argv: Sequence[str]) -> int:
    if len(argv) != 3 or argv[1] not in ("fix", "check"):
        print(__doc__, file=sys.stderr)
        return 2
    return fix(argv[2]) if argv[1] == "fix" else check(argv[2])


if __name__ == "__main__":
    sys.exit(main(sys.argv))
