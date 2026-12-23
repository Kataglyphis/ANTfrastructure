#!/usr/bin/env python3
"""Exercise packaged data-lock verification without downloads or a GPU."""

from __future__ import annotations

import hashlib
import runpy
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import Mock

ROOT = Path(__file__).resolve().parents[3]
VERIFY = ROOT / "shared/python/verify_locked_files.py"
NAMES = ("model.onnx", "model.LICENSE", "model.NOTICE")


class LockedFilesTest(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.base = Path(self.temp.name)
        self.root = self.base / "package"
        self.files = self.root / "resources/models"
        self.files.mkdir(parents=True)
        for name in NAMES:
            (self.files / name).write_bytes(f"fixture {name}\n".encode())
        self.lock = self.base / "models.lock"
        self.pin(*NAMES)

    def run_check(self, *extra: str) -> subprocess.CompletedProcess[str]:
        return self.run_tool("--lock", str(self.lock), *extra)

    def run_tool(self, *extra: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [
                sys.executable,
                "-I",
                str(VERIFY),
                "--root",
                str(self.root),
                "--directory",
                str(self.files),
                *extra,
            ],
            capture_output=True,
            text=True,
            check=False,
        )

    def pin(self, *names: str) -> None:
        """A lock of these names; each file's contents name it."""
        self.lock.write_text(
            "".join(
                f"{hashlib.sha256(f'fixture {name}\n'.encode()).hexdigest()}  {name}  https://example.invalid/{name}\n"
                for name in names
            ),
            encoding="utf-8",
        )

    def link(self, path: Path, target: Path) -> None:
        try:
            path.symlink_to(target, target_is_directory=True)
        except OSError as error:
            self.skipTest(f"symlink creation unavailable: {error}")

    def names(self) -> tuple[str, ...]:
        return tuple(value for name in NAMES for value in ("--file", name))

    def test_exact_locked_files_pass(self) -> None:
        result = self.run_check(*self.names())
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_missing_and_changed_files_fail_named_or_not(self) -> None:
        self.assertEqual(self.run_check().returncode, 0)
        for name in NAMES:
            path = self.files / name
            original = path.read_bytes()
            for arguments in (self.names(), ()):
                with self.subTest(name=name, arguments=arguments):
                    path.write_bytes(b"changed")
                    self.assertNotEqual(self.run_check(*arguments).returncode, 0)
                    path.unlink()
                    self.assertNotEqual(self.run_check(*arguments).returncode, 0)
                    path.write_bytes(original)

    def test_a_named_file_is_the_only_one_checked(self) -> None:
        (self.files / NAMES[1]).unlink()
        self.assertEqual(self.run_check("--file", NAMES[0]).returncode, 0)

    def test_a_pinned_model_needs_its_texts(self) -> None:
        for absent in NAMES[1:]:
            with self.subTest(absent=absent):
                self.pin(*(name for name in NAMES if name != absent))
                result = self.run_check()
                self.assertEqual(result.returncode, 1)
                self.assertIn(f"pins a model without {absent}", result.stderr)
        archive = "texts-inside.tar.xz"
        (self.files / archive).write_bytes(f"fixture {archive}\n".encode())
        self.pin(archive)
        self.assertEqual(self.run_check().returncode, 0)

    def test_an_empty_lock_proves_nothing(self) -> None:
        self.lock.write_text("# sha256 file url\n", encoding="utf-8")
        result = self.run_check()
        self.assertEqual(result.returncode, 1)
        self.assertIn("pins no file", result.stderr)

    def test_another_fetcher_can_read_the_lock(self) -> None:
        fetcher = self.base / "fetcher.py"
        fetcher.write_text(
            "def read_lock(path):\n    return [('any', 'model.LICENSE', 'url')]\n"
            "def matches(path, digest):\n    return digest == 'any'\n",
            encoding="utf-8",
        )
        (self.files / NAMES[1]).write_bytes(b"changed")
        self.assertNotEqual(self.run_check().returncode, 0)
        self.assertEqual(self.run_check("--fetcher", str(fetcher)).returncode, 0)

    def test_before_staging_only_the_way_there_counts(self) -> None:
        existing = self.files
        for path in existing.iterdir():
            path.unlink()
        self.assertEqual(self.run_tool("--before-staging").returncode, 0)
        self.files = self.root / "new/models"
        self.assertNotEqual(self.run_check().returncode, 0)
        result = self.run_tool("--before-staging")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse((self.root / "new").exists())
        for unsafe in (self.base / "outside", self.root / "new/../../outside"):
            with self.subTest(unsafe=unsafe):
                self.files = unsafe
                self.assertEqual(self.run_tool("--before-staging").returncode, 1)
        self.files = self.root / "new/models"
        (self.root / "new").write_text("not a directory", encoding="utf-8")
        self.assertEqual(self.run_tool("--before-staging").returncode, 1)
        (self.root / "new").unlink()
        self.link(self.root / "new", existing)
        self.assertEqual(self.run_tool("--before-staging").returncode, 1)
        (self.root / "new").unlink()
        self.link(self.root / "new", self.root / "nowhere")
        self.assertEqual(self.run_tool("--before-staging").returncode, 1)
        self.root = self.base / "no package"
        self.files = self.root / "models"
        self.assertEqual(self.run_tool("--before-staging").returncode, 1)

    def test_before_staging_reads_neither_a_lock_nor_a_file(self) -> None:
        for extra in (("--file", NAMES[0]), ("--lock", str(self.lock))):
            with self.subTest(extra=extra):
                self.assertEqual(self.run_tool("--before-staging", *extra).returncode, 2)
        self.assertEqual(self.run_tool().returncode, 2)

    def test_a_root_reached_through_a_parent_step_is_allowed(self) -> None:
        self.root = self.base / "package/../package"
        self.files = self.root / "resources/models"
        self.assertEqual(self.run_check().returncode, 0)
        self.files = self.root / "resources/../resources/models"
        self.assertNotEqual(self.run_check().returncode, 0)

    def test_directory_outside_package_root_fails(self) -> None:
        outside = self.base / "outside"
        self.files.rename(outside)
        self.files = outside
        self.assertNotEqual(self.run_check(*self.names()).returncode, 0)

    def test_missing_or_duplicate_lock_entries_fail(self) -> None:
        rows = self.lock.read_text(encoding="utf-8").splitlines()
        self.lock.write_text("\n".join(rows[:-1]) + "\n", encoding="utf-8")
        self.assertNotEqual(self.run_check(*self.names()).returncode, 0)
        self.lock.write_text("\n".join(rows + rows[:1]) + "\n", encoding="utf-8")
        self.assertNotEqual(self.run_check(*self.names()).returncode, 0)

    def test_duplicate_or_escaping_names_fail(self) -> None:
        for names in (
            (*self.names(), "--file", NAMES[0]),
            ("--file", "model.onnx", "--file", "MODEL.ONNX"),
            ("--file", "../outside"),
            ("--file", "dir\\file"),
        ):
            with self.subTest(names=names):
                self.assertNotEqual(self.run_check(*names).returncode, 0)

    def test_windows_reparse_point_is_linked(self) -> None:
        api = runpy.run_path(str(VERIFY))
        path = Mock(spec=Path)
        path.is_symlink.return_value = False
        path.lstat.return_value = SimpleNamespace(st_file_attributes=0x400)
        self.assertTrue(api["is_link"](path))
        path.lstat.return_value = SimpleNamespace(st_file_attributes=0)
        self.assertFalse(api["is_link"](path))

    def test_linked_file_and_directory_fail(self) -> None:
        target = self.base / "outside"
        target.mkdir()
        link = self.files / NAMES[0]
        link.unlink()
        self.link(link, target / NAMES[0])
        self.assertNotEqual(self.run_check(*self.names()).returncode, 0)
        link.unlink()
        link.write_bytes(b"fixture model.onnx\n")
        self.assertEqual(self.run_check(*self.names()).returncode, 0)
        self.files.rename(self.root / "original-models")
        self.link(self.files, self.root / "original-models")
        self.assertNotEqual(self.run_check(*self.names()).returncode, 0)


if __name__ == "__main__":
    unittest.main()
