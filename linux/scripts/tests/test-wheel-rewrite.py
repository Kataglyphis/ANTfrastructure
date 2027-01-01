#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""Verify the wheel rewrite on actual archives, and the compiler setup and commands of the Cython build."""
import csv
import io
import runpy
import shutil
import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

HELPER = Path(__file__).resolve().parents[3] / "shared/python/kataglyphis_wheel.py"
MODULE = runpy.run_path(str(HELPER))
# An exported function with an array the compiler can bound, as Cython's own helpers have.
EXTENSION_SOURCE = """
#include <string.h>
__attribute__((visibility("default"))) int copied(const char *text) {
  char buffer[32];
  strcpy(buffer, text);
  return (int)strlen(buffer);
}
"""
rewrite_wheel = MODULE["rewrite_wheel"]


class WheelRewriteTests(unittest.TestCase):
    def test_compression_record_quoting_and_metadata(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "test.whl"
            data = b"extension" * 10000
            with zipfile.ZipFile(path, "w") as archive:
                item = zipfile.ZipInfo("module,one.so", (2026, 1, 2, 3, 4, 6))
                item.external_attr = 0o755 << 16
                archive.writestr(item, data)
                archive.writestr("module.py", "source")
                archive.writestr("pkg.dist-info/METADATA", "Name: pkg\n")
                archive.writestr("pkg.dist-info/RECORD", "old")
                archive.writestr("pkg.dist-info/RECORD.jws", "signature")
            rewrite_wheel(path, (".py",))
            with zipfile.ZipFile(path) as archive:
                info = archive.getinfo("module,one.so")
                self.assertEqual(info.compress_type, zipfile.ZIP_DEFLATED)
                self.assertLess(info.compress_size, len(data) // 10)
                self.assertEqual(info.date_time, item.date_time)
                self.assertEqual(info.external_attr, item.external_attr)
                self.assertNotIn("module.py", archive.namelist())
                self.assertNotIn("pkg.dist-info/RECORD.jws", archive.namelist())
                rows = list(csv.reader(io.StringIO(archive.read("pkg.dist-info/RECORD").decode())))
                self.assertEqual(rows[0][0], "module,one.so")
                self.assertEqual(rows[0][2], str(len(data)))
                self.assertEqual(rows[-1], ["pkg.dist-info/RECORD", "", ""])

    def test_invalid_wheel_preserves_original_and_leaves_no_temporary(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "test.whl"
            with zipfile.ZipFile(path, "w") as archive:
                archive.writestr("module.so", b"code")
            original = path.read_bytes()
            with self.assertRaisesRegex(ValueError, "exactly one"):
                rewrite_wheel(path, (".py",))
            self.assertEqual(path.read_bytes(), original)
            self.assertEqual(list(Path(directory).iterdir()), [path])


class _BuildExt:
    plat_name = "win-amd64"
    compiler: SimpleNamespace
    parallel: int | None = None
    extensions = ("one", "two")

    def finalize_options(self) -> None:
        self.finalized = True

    def build_extensions(self) -> None:
        self.built = [(ext, self.compiler.cc, self.compiler.linker, self.compiler.linker_so) for ext in self.extensions]


class _BdistWheel:
    dist_dir = "dist"

    def run(self) -> None:
        with zipfile.ZipFile(Path(self.dist_dir) / "pkg.whl", "w") as archive:
            archive.writestr("module.py", "source")
            archive.writestr("module.so", b"code")
            archive.writestr("pkg.dist-info/RECORD", "old")


def _commands(linker: str, *, wheel: bool = True) -> dict:
    stubs = {
        "setuptools.command.build_ext": SimpleNamespace(build_ext=_BuildExt),
        "wheel.bdist_wheel": SimpleNamespace(bdist_wheel=_BdistWheel) if wheel else None,
    }
    with mock.patch.dict(sys.modules, stubs):
        return MODULE["build_commands"](linker)


class CythonBuildTests(unittest.TestCase):
    def test_cythonize_is_opt_in(self) -> None:
        for value in ("1", "TRUE", " yes ", "on"):
            self.assertTrue(MODULE["cythonize_requested"]({"CYTHONIZE": value}), value)
        for environ in ({}, {"CYTHONIZE": "0"}, {"CYTHONIZE": "no"}):
            self.assertFalse(MODULE["cythonize_requested"](environ), environ)

    def test_clang_is_the_default_and_a_set_compiler_wins_outside_windows(self) -> None:
        for platform, before, after in (
            ("linux", {"CXX": "g++", "DISTUTILS_USE_SDK": "1"}, {"CC": "clang", "CXX": "g++"}),
            ("win32", {"CC": "cl"}, {"CC": "clang-cl", "CXX": "clang-cl", "DISTUTILS_USE_SDK": "1"}),
        ):
            with self.subTest(platform), mock.patch.object(sys, "platform", platform):
                MODULE["use_clang"](before)
                self.assertEqual(before, after)

    def test_an_arm64_cross_environment_names_the_target(self) -> None:
        target = "--target=aarch64-pc-windows-msvc"
        with mock.patch.object(sys, "platform", "win32"):
            self.assertNotIn(target, MODULE["optimisation_args"]({})[0])
            self.assertIn(target, MODULE["optimisation_args"]({"VSCMD_ARG_TGT_ARCH": "ARM64"})[0])
        with mock.patch.object(sys, "platform", "darwin"):
            self.assertEqual(MODULE["optimisation_args"]({})[1], ["-flto"])

    @unittest.skipUnless(sys.platform == "linux" and shutil.which("cc"), "needs a compiler on Linux")
    def test_a_linux_extension_passes_the_packages_hardening_gate(self) -> None:
        gate = HELPER.parents[2] / "linux/scripts/06-packaging/verify-elf-hardening.sh"
        # Off first, so a distro compiler's defaults cannot stand in for a missing argument.
        weak = ["-fno-stack-protector", "-Wl,-z,norelro", "-Wl,-z,lazy"]
        compile_args, link_args = MODULE["optimisation_args"]({})
        with tempfile.TemporaryDirectory() as directory:
            source, module = Path(directory) / "module.c", Path(directory) / "module.so"
            source.write_text(EXTENSION_SOURCE, encoding="utf-8")
            command = ["cc", "-shared", "-fPIC", *weak, *compile_args, *link_args, str(source), "-o", str(module)]
            subprocess.run(command, check=True)
            verdict = subprocess.run(["bash", str(gate), f"{module}:library"], capture_output=True, text=True, check=False)
        self.assertEqual(verdict.returncode, 0, verdict.stderr)

    def test_msvc_is_initialized_before_clang_cl_takes_over(self) -> None:
        command = _commands("lld-link")["build_ext"]()
        started = []

        def initialize(plat_name: str) -> None:
            started.append(plat_name)
            command.compiler.cc = command.compiler.linker = command.compiler.linker_so = "cl.exe"

        command.compiler = SimpleNamespace(
            compiler_type="msvc", initialized=False, cc="", linker="", linker_so="", initialize=initialize
        )
        command.build_extensions()
        self.assertEqual(started, ["win-amd64"])
        self.assertEqual(command.built, [(ext, "clang-cl", "lld-link", "lld-link") for ext in ("one", "two")])

    def test_the_extensions_build_side_by_side_unless_the_caller_says_how_many(self) -> None:
        for asked, cpus, expected in ((None, 6, 6), (2, 6, 2), (None, None, 1)):
            command = _commands("link.exe")["build_ext"]()
            command.parallel = asked
            with self.subTest(asked=asked, cpus=cpus), mock.patch.object(
                MODULE["os"], "process_cpu_count", lambda count=cpus: count, create=True
            ):
                command.finalize_options()
                self.assertTrue(command.finalized)
                self.assertEqual(command.parallel, expected)

    def test_the_built_wheel_loses_its_sources(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            command = _commands("link.exe")["bdist_wheel"]()
            command.dist_dir = directory
            command.run()
            with zipfile.ZipFile(Path(directory) / "pkg.whl") as archive:
                self.assertEqual(archive.namelist(), ["module.so", "pkg.dist-info/RECORD"])

    def test_without_the_wheel_package_only_build_ext_is_replaced(self) -> None:
        self.assertEqual(list(_commands("link.exe", wheel=False)), ["build_ext"])


if __name__ == "__main__":
    unittest.main()
