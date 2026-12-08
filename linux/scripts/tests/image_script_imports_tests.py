#!/usr/bin/env python3
# Does not cover imports inside functions, sys.path edits, or stages beyond the two Dockerfiles.
"""A copied or mounted script's top-level sibling imports must ship beside it in the image."""

from __future__ import annotations

import re
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
DOCKERFILES = ("linux/Dockerfile.package", "linux/Dockerfile.media")
DYNSYM = (
    "linux/scripts/06-packaging/python_app_deb_dynsym.py",
    "/opt/scripts/06-packaging/python_app_deb_dynsym.py",
)
IMPORT = re.compile(r"^(?:import|from) (\w+)", re.MULTILINE)
BIND = re.compile(r"--mount=type=bind,(\S+)")


def logical_lines(text: str) -> list[str]:
    """Join backslash continuations, so a multi-line RUN reads as one line."""
    lines: list[str] = []
    pending = ""
    for raw in text.splitlines():
        if raw.rstrip().endswith("\\"):
            pending += raw.rstrip()[:-1] + " "
        else:
            lines.append(pending + raw)
            pending = ""
    return lines


def expand(root: Path, source: str, target: str) -> list[tuple[str, str]]:
    """The (repo file, image path) pairs one source contributes; a directory keeps its layout."""
    path = root / source
    if not path.is_relative_to(root):
        return []
    if path.is_dir():
        return [(f.relative_to(root).as_posix(), f"{target.rstrip('/')}/{f.relative_to(path).as_posix()}")
                for f in sorted(path.rglob("*")) if f.is_file()]
    return [(source, target + path.name if target.endswith("/") else target)]


def shipped(root: Path, dockerfile: str) -> set[tuple[str, str]]:
    """Every (repo file, image path) that a Dockerfile's COPY and bind mounts put into its image."""
    pairs: set[tuple[str, str]] = set()
    for line in logical_lines((root / dockerfile).read_text(encoding="utf-8")):
        if line.startswith("COPY "):
            words = [word for word in line.split()[1:] if not word.startswith("--")]
            for source in words[:-1]:
                pairs.update(expand(root, source, words[-1]))
        for spec in BIND.findall(line):
            fields: dict[str, str] = {}
            for part in spec.split(","):
                key, sep, value = part.partition("=")
                if sep:
                    fields[key] = value
            if "source" in fields and "target" in fields:
                pairs.update(expand(root, fields["source"], fields["target"]))
    return pairs


def missing_siblings(root: Path, dockerfile: str) -> list[str]:
    """Each top-level sibling import that the Dockerfile leaves out of the image."""
    pairs = shipped(root, dockerfile)
    problems: list[str] = []
    for source, target in sorted(pairs):
        path = root / source
        if path.suffix != ".py" or not target.endswith(".py") or not path.is_file():
            continue
        for name in sorted(set(IMPORT.findall(path.read_text(encoding="utf-8")))):
            sibling = path.parent / f"{name}.py"
            if not sibling.is_file():
                continue
            wanted = (sibling.relative_to(root).as_posix(), f"{Path(target).parent.as_posix()}/{name}.py")
            if wanted not in pairs:
                problems.append(f"{source} imports {name} at top level; {wanted[1]} is not in the image")
    return problems


def write_tree(root: Path, files: dict[str, str]) -> None:
    """Write each file under root, creating its folders."""
    for rel, text in files.items():
        (root / rel).parent.mkdir(parents=True, exist_ok=True)
        (root / rel).write_text(text, encoding="utf-8")


class ImageScriptImports(unittest.TestCase):
    def test_the_real_dockerfiles_ship_every_sibling_import(self) -> None:
        for dockerfile in DOCKERFILES:
            with self.subTest(dockerfile=dockerfile):
                self.assertEqual(missing_siblings(ROOT, dockerfile), [])

    def test_the_scanner_ships_its_dynsym_module_in_both_stages(self) -> None:
        for dockerfile in DOCKERFILES:
            with self.subTest(dockerfile=dockerfile):
                self.assertIn(DYNSYM, shipped(ROOT, dockerfile))

    def test_a_missing_sibling_is_reported(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_tree(root, {"s/main.py": "import helper\n", "s/helper.py": "X = 1\n",
                              "Dockerfile": "COPY s/main.py /opt/scripts/s/\n"})
            self.assertEqual(len(missing_siblings(root, "Dockerfile")), 1)

    def test_a_copied_sibling_satisfies_the_check(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_tree(root, {"s/main.py": "import helper\n", "s/helper.py": "X = 1\n",
                              "Dockerfile": "COPY s/main.py s/helper.py /opt/scripts/s/\n"})
            self.assertEqual(missing_siblings(root, "Dockerfile"), [])

    def test_a_directory_mount_ships_every_file_it_holds(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_tree(root, {"s/main.py": "import helper\n", "s/helper.py": "X = 1\n",
                              "Dockerfile": "RUN --mount=type=bind,source=s,target=/opt/scripts/s,readonly \\\n    true\n"})
            self.assertEqual(missing_siblings(root, "Dockerfile"), [])


if __name__ == "__main__":
    unittest.main()
