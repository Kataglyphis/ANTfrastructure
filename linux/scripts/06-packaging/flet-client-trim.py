#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""Trim Flet's client/ to its core controls and add ANThology's, with --app under one app's name and icon; with --lock, check what pub resolved instead. See docs/consumer-image-contract.md#flets-desktop-and-web-client"""

import argparse
import json
import re
import shutil
import struct
import sys
from collections.abc import Sequence
from pathlib import Path

DEP_BLOCK = re.compile(r"^  (flet_[a-z0-9_]+):\n    path: [^\n]+\n", re.MULTILINE)
DEPS_HEAD = "dependencies:\n"
CORE_DEP = "  flet:\n    path: ../packages/flet\n"
# Unpacked beside client/ by both installers.
ANTHOLOGY_DEP = "  anthology_flet:\n    path: ../ANThology/packages/anthology_flet\n"
# No control opens a database, so the client takes no copy of SQLite along.
HOOKS = "\nhooks:\n  user_defines:\n    sqlite3:\n      source: system\n"
ANTHOLOGY_IMPORT = "import 'package:anthology_flet/anthology_flet.dart' as anthology_flet;\n"
ANTHOLOGY_ROW = "    anthology_flet.Extension(),\n"
CORE_IMPORT = "import 'package:flet/flet.dart';\n"
LIST_HEAD = "  List<FletExtension> extensions = [\n"
EXT_IMPORT = re.compile(r"^import ['\"]package:(flet_[a-z0-9_]+)/[^;]*;\n", re.MULTILINE)
LOCK_ROW = re.compile(r"^  ([a-z0-9_]+):\n((?: {4}.*\n)+)", re.MULTILINE)
EXT_ROW = re.compile(r"^\s*(flet_[a-z0-9_]+)\.Extension\(\),\n", re.MULTILINE)
# Where the client names itself: the file, the text there, how often, and an app's own text. The executable stays flet, which flet_desktop starts.
IDENTITY = (
    ("linux/my_application.cc", '"flet"', 2, '"{name}"'),
    ("linux/my_application.cc", "g_set_prgname(APPLICATION_ID)", 1, 'g_set_prgname("{command}")'),
    ("windows/runner/main.cpp", 'L"Flet"', 1, 'L"{name}"'),
    ("windows/runner/Runner.rc", '"FileDescription", "Flet description"', 1, '"FileDescription", "{name}"'),
    ("windows/runner/Runner.rc", '"ProductName", "Flet"', 1, '"ProductName", "{name}"'),
)
# Both go into C string literals as they are.
PLAIN = re.compile(r"[A-Za-z0-9][A-Za-z0-9 ._+-]*")
PNG_HEAD = b"\x89PNG\r\n\x1a\n"


def say(msg: str) -> None:
    print(f"[flet-client] {msg}", flush=True)


def fail(msg: str) -> None:
    sys.exit(f"[flet-client] ERROR: {msg}")


def trim_pubspec(text: str) -> tuple[str, list[str]]:
    """The pubspec without its extension path deps, with core flet and ANThology as direct dependencies."""
    head, sep, rest = text.partition("\ndev_dependencies:")
    if not sep:
        fail("pubspec.yaml has no dev_dependencies section; Flet's client layout moved")
    dropped = DEP_BLOCK.findall(head)
    if not dropped:
        fail("pubspec.yaml names no flet_* extension; Flet's client layout moved")
    head = DEP_BLOCK.sub("", head)
    if DEPS_HEAD not in head:
        fail("pubspec.yaml has no dependencies section")
    if "\nhooks:" in text:
        fail("pubspec.yaml has hooks of its own; Flet's client layout moved")
    head = head.replace(DEPS_HEAD, DEPS_HEAD + ANTHOLOGY_DEP + CORE_DEP, 1)
    return head + sep + rest.rstrip("\n") + "\n" + HOOKS, dropped


def trim_main(text: str, dropped: list[str]) -> str:
    """main.dart with ANThology's extension in place of Flet's own."""
    imported = {m for m in EXT_IMPORT.findall(text) if m != "flet_integration_test"}
    rows = set(EXT_ROW.findall(text))
    # The import alias differs from the package for one extension, so rows are matched by count.
    if imported != set(dropped) or len(rows) != len(dropped):
        fail(f"main.dart imports {sorted(imported)} and registers {len(rows)}, the pubspec drops {sorted(dropped)}")
    text = EXT_ROW.sub("", EXT_IMPORT.sub("", text))
    if "package:flet_" in text or ".Extension()" in text:
        fail("main.dart still references an extension after the trim")
    if CORE_IMPORT not in text or LIST_HEAD not in text:
        fail("main.dart has no import of flet or no list of extensions; Flet's client layout moved")
    text = text.replace(CORE_IMPORT, ANTHOLOGY_IMPORT + CORE_IMPORT, 1)
    return text.replace(LIST_HEAD, LIST_HEAD + ANTHOLOGY_ROW, 1)


def trim(client: Path) -> list[str]:
    pubspec, main_dart = client / "pubspec.yaml", client / "lib" / "main.dart"
    new_pubspec, dropped = trim_pubspec(pubspec.read_text(encoding="utf-8"))
    new_main = trim_main(main_dart.read_text(encoding="utf-8"), dropped)
    pubspec.write_text(new_pubspec, encoding="utf-8")
    main_dart.write_text(new_main, encoding="utf-8")
    return dropped


def square_png(path: Path) -> tuple[bytes, int]:
    """The app's icon and its edge; an .ico image holds 256 pixels at most."""
    png = path.read_bytes()
    width, height = struct.unpack(">II", png[16:24]) if png.startswith(PNG_HEAD) and len(png) > 24 else (0, 0)
    if width != height or not 1 <= width <= 256:
        fail(f"{path} is no square PNG of 1 to 256 pixels")
    return png, width


def brand(client: Path, config: Path, root: Path) -> str:
    """The client under the app's name, command and icon from its app.json, on Linux and Windows."""
    app = json.loads(config.read_text(encoding="utf-8"))
    # The desktop entry's StartupWMClass is the same command, so a dock finds the window's icon.
    name, command = str(app.get("name", "")), str(app.get("gui_script") or [*app.get("scripts", []), ""][0])
    if not PLAIN.fullmatch(name) or not PLAIN.fullmatch(command):
        fail(f"{config} names the app '{name}' and its command '{command}'; the client takes letters, digits, spaces and ._+-")
    if not app.get("icon"):
        fail(f"{config} names no icon, which an app's own client needs")
    png, edge = square_png(root / app["icon"])
    for file, old, count, new in IDENTITY:
        # Bytes: a Windows source keeps its line ends.
        source = (client / file).read_bytes()
        if source.count(old.encode()) != count:
            fail(f"{file} holds {old} {source.count(old.encode())} times, not {count}; Flet's client layout moved")
        (client / file).write_bytes(source.replace(old.encode(), new.format(name=name, command=command).encode()))
    (client / "linux/app_icon.png").write_bytes(png)
    shutil.rmtree(client / "linux/icons")
    themed = client / f"linux/icons/hicolor/{edge}x{edge}/apps"
    themed.mkdir(parents=True)
    (themed / f"{command}.png").write_bytes(png)
    # One PNG frame behind the icon directory; 256 is stored as 0.
    head = struct.pack("<HHHBBBBHHII", 0, 1, 1, edge % 256, edge % 256, 0, 0, 1, 32, len(png), 22)
    (client / "windows/runner/resources/app_icon.ico").write_bytes(head + png)
    return name


def hosted(lock: str) -> dict[str, list[str]]:
    """Each pub.dev package of a lock with its sha256, url and version; who asks for it may differ."""
    return {
        name: sorted(line for line in block.splitlines() if "dependency:" not in line)
        for name, block in LOCK_ROW.findall(lock)
        if "    source: hosted\n" in block
    }


def check_lock(client: Path, committed: Path) -> int:
    """Refuse a pub.dev package the committed lock does not hold; a path package may move, as ANThology does."""
    known = hosted(committed.read_text(encoding="utf-8"))
    resolved = hosted((client / "pubspec.lock").read_text(encoding="utf-8"))
    if not known or not resolved:
        fail("a pub lock names no hosted package; pub's lock format moved")
    foreign = [name for name, row in resolved.items() if known.get(name) != row]
    if foreign:
        fail(f"{committed.name} does not hold {' '.join(foreign)} as pub resolved it; relock it in the hub")
    return len(resolved)


def main(argv: Sequence[str]) -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--client", required=True, help="Flet's client/ directory")
    parser.add_argument("--lock", help="the committed lock that must hold every package pub resolved")
    parser.add_argument("--app", help="the app.json whose name, command and icon the client gets")
    parser.add_argument("--root", default=".", help="the directory that app.json's icon is relative to")
    args = parser.parse_args(argv)
    if args.lock:
        say(f"{check_lock(Path(args.client), Path(args.lock))} hosted packages match {Path(args.lock).name}")
        return
    dropped = trim(Path(args.client))
    say(f"dropped {len(dropped)} extensions: {' '.join(dropped)}")
    if args.app:
        say(f"named {brand(Path(args.client), Path(args.app), Path(args.root))}, with its icon")


if __name__ == "__main__":
    main(sys.argv[1:])
