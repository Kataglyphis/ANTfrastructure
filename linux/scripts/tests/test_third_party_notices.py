#!/usr/bin/env python3
"""The shared notice core and the tree stager on synthetic trees; a consumer's real inventory is its own suite's."""

from __future__ import annotations

import email.parser
import importlib.util
import io
import json
import os
import sys
import tempfile
import types
import unittest
import unittest.mock
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parents[1] / "06-packaging"
sys.path.insert(0, str(SCRIPT_DIR))


def _load(name: str) -> types.ModuleType:
    spec = importlib.util.spec_from_file_location(name, SCRIPT_DIR / f"{name}.py")
    assert spec and spec.loader
    module = importlib.util.module_from_spec(spec)
    # A dataclass looks its module up in sys.modules while the class is made.
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


core = _load("third_party_notices_core")
tree = _load("third_party_notices_tree")

INVENTORY = {
    "version": 1,
    "project_binaries": ["Demo.exe", "Demo.dll", "demo"],
    "components": [
        {
            "id": "zlib",
            "name": "zlib",
            "version_var": "ZLIB_VERSION",
            "spdx": "Zlib",
            "url": "https://zlib.net",
            "binaries": ["zlib1.dll", "libz.so.*"],
            "texts": [{"root": "repo", "path": "texts/zlib/LICENSE"}],
        },
        {
            "id": "ort",
            "name": "ONNX Runtime",
            "version": "1.31.0",
            "spdx": "MIT",
            "binaries": ["onnxruntime*.dll"],
            "texts": {"windows": [{"root": "install", "path": "licenses/ort/LICENSE"}], "linux": []},
            "notice": "the upstream notices ship beside the DLL",
        },
        {
            "id": "abseil",
            "name": "Abseil",
            "version": "20250814",
            "spdx": "Apache-2.0",
            "linked": ["native"],
            "texts": [{"root": "abseil", "tree": "licenses"}],
        },
    ],
}


class Core(unittest.TestCase):
    """The helpers both readers call."""

    def test_native_kind_reads_the_magic_not_the_name(self) -> None:
        self.assertEqual(core.native_kind(b"\x7fELF\x02"), "elf")
        self.assertEqual(core.native_kind(b"MZ\x90\x00"), "pe")
        self.assertIsNone(core.native_kind(b"#!/bin"))
        self.assertIsNone(core.native_kind(b""))

    def test_name_matches_folds_case_on_windows_only(self) -> None:
        self.assertTrue(core.name_matches("ZLIB1.DLL", ["zlib1.dll"], "windows"))
        self.assertFalse(core.name_matches("LIBZ.so.1", ["libz.so.*"], "linux"))
        self.assertTrue(core.name_matches("libz.so.1", ["libz.so.*"], "linux"))

    def test_path_matches_keeps_a_star_in_one_directory(self) -> None:
        self.assertTrue(core.path_matches("app.exe", "*.exe"))
        self.assertFalse(core.path_matches("bin/app.exe", "*.exe"))
        self.assertTrue(core.path_matches("bin/app.exe", "bin/*.exe"))

    def test_read_text_refuses_missing_empty_oversized_and_dangling(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / "empty").write_text("  \n")
            (root / "big").write_bytes(b"x" * 11)
            (root / "ok").write_bytes(b"MIT\n")
            os.symlink(root / "gone", root / "dangling")
            self.assertEqual(core.read_text(root / "ok", "c"), b"MIT\n")
            for name, pattern in (
                ("missing", "is missing"),
                ("empty", "is empty or too large"),
                ("dangling", "is a dangling link"),
            ):
                with self.assertRaisesRegex(core.NoticeError, f"^c: license text {pattern}"):
                    core.read_text(root / name, "c")
            with self.assertRaisesRegex(core.NoticeError, "empty or too large"):
                core.read_text(root / "big", "c", limit=10)

    def test_read_limited_refuses_a_member_past_the_limit(self) -> None:
        self.assertEqual(core.read_limited("a.zip", "x", io.BytesIO(b"1234"), limit=4), b"1234")
        with self.assertRaisesRegex(core.NoticeError, r"^a\.zip: x exceeds 3 bytes$"):
            core.read_limited("a.zip", "x", io.BytesIO(b"1234"), limit=3)

    def test_parse_pairs_and_env_file(self) -> None:
        self.assertEqual(core.parse_pairs(["A=1", "B=x=y"], "--define"), {"A": "1", "B": "x=y"})
        with self.assertRaisesRegex(core.NoticeError, "^--define needs NAME=VALUE: A$"):
            core.parse_pairs(["A"], "--define")
        with tempfile.TemporaryDirectory() as temporary:
            env = Path(temporary) / "versions.env"
            env.write_text("# pins\nZLIB_VERSION=\"1.3.1\"\n\nORT='1.31'\nnoise\n")
            self.assertEqual(core.read_env_file(env), {"ZLIB_VERSION": "1.3.1", "ORT": "1.31"})

    def test_license_of_prefers_the_expression_then_a_short_field_then_classifiers(self) -> None:
        parse = email.parser.Parser().parsestr
        self.assertEqual(core.license_of(parse("License-Expression: MIT\nLicense: BSD\n\n")), "MIT")
        self.assertEqual(core.license_of(parse("License: BSD-3-Clause\n\n")), "BSD-3-Clause")
        classifiers = "License: UNKNOWN\nClassifier: License :: OSI Approved :: Apache Software License\n\n"
        self.assertEqual(core.license_of(parse(classifiers)), "Apache Software License")
        self.assertEqual(core.license_of(parse("Name: x\n\n")), "see its license text")

    def test_is_license_text_and_canonical(self) -> None:
        for name in ("LICENSE", "pkg/COPYING.txt", "NOTICE.md", "LICENSE-APACHE", "ThirdPartyNotices.txt"):
            self.assertTrue(core.is_license_text(name), name)
        for name in ("license.py", "README.md", "src/licence_check.c"):
            self.assertFalse(core.is_license_text(name), name)
        self.assertEqual(core.canonical("Foo_Bar.baz"), "foo-bar-baz")


class Tree(unittest.TestCase):
    """third_party_notices_tree.py on a Windows-shaped and a Linux-shaped install tree."""

    def setUp(self) -> None:
        self._temporary = tempfile.TemporaryDirectory()
        self.base = Path(self._temporary.name)
        self.repo = self.base / "repo"
        (self.repo / "texts" / "zlib").mkdir(parents=True)
        (self.repo / "texts" / "zlib" / "LICENSE").write_text("zlib license\n")
        self.abseil = self.base / "abseil"
        (self.abseil / "licenses" / "sub").mkdir(parents=True)
        (self.abseil / "licenses" / "LICENSE").write_text("Apache abseil\n")
        (self.abseil / "licenses" / "sub" / "LICENSE").write_text("Apache abseil part\n")
        self.manifest = self.base / "components.json"
        self.write_manifest(INVENTORY)
        self.env = self.base / "versions.env"
        self.env.write_text("ZLIB_VERSION=1.3.1\n")

    def tearDown(self) -> None:
        self._temporary.cleanup()

    def write_manifest(self, inventory: dict) -> None:
        self.manifest.write_text(json.dumps(inventory))

    def windows_tree(self, *names: str) -> Path:
        root = self.base / "win"
        (root / "bin").mkdir(parents=True, exist_ok=True)
        for name in names or ("Demo.exe", "Demo.dll", "ZLIB1.DLL", "onnxruntime.dll"):
            (root / "bin" / name).write_bytes(b"MZ")
        (root / "licenses" / "ort").mkdir(parents=True, exist_ok=True)
        (root / "licenses" / "ort" / "LICENSE").write_text("ort license\n")
        (root / "LICENSE").write_text("MIT demo\n")
        return root

    def stage(self, root: Path, platform: str = "windows", *extra: str) -> int:
        # main() prints PASS on stdout; the cases read only its exit code and stderr.
        argv = [
            "--manifest", str(self.manifest), "--root", str(root), "--dest", str(root / "licenses"),
            "--platform", platform, "--repo", str(self.repo), "--project", "Demo", "--project-license", "LICENSE",
            "--versions-env", str(self.env), "--text-root", f"abseil={self.abseil}",
            # No row here names only an id, so the catalogue must stay unread.
            "--catalogue", str(self.base / "none.json"), *extra,
        ]
        with unittest.mock.patch("sys.stdout", io.StringIO()):
            return tree.main(argv)

    def test_windows_tree_lists_each_component_with_its_files_texts_and_version(self) -> None:
        root = self.windows_tree()
        self.assertEqual(self.stage(root), 0)
        notices = (root / "licenses" / "THIRD-PARTY-NOTICES.txt").read_text()
        self.assertTrue(notices.startswith("Demo third-party notices\n"))
        self.assertIn("Demo's own license: LICENSE", notices)
        for line in (
            (
                "zlib\n  Version: 1.3.1\n  License: Zlib\n  Homepage: https://zlib.net\n  File: bin/ZLIB1.DLL\n"
                "  License text: licenses/third-party/zlib/LICENSE\n"
            ),
            (
                "ONNX Runtime\n  Version: 1.31.0\n  License: MIT\n"
                "  Notice: the upstream notices ship beside the DLL\n"
                "  File: bin/onnxruntime.dll\n  License text: licenses/ort/LICENSE\n"
            ),
            (
                "Abseil\n  Version: 20250814\n  License: Apache-2.0\n"
                "  File: (statically linked into this project's binaries)\n"
                "  License text: licenses/third-party/abseil/licenses/LICENSE\n"
                "  License text: licenses/third-party/abseil/licenses/sub/LICENSE\n"
            ),
        ):
            self.assertIn(line, notices)
        self.assertNotIn("Demo.exe", notices)
        self.assertEqual((root / "licenses" / "third-party" / "zlib" / "LICENSE").read_text(), "zlib license\n")
        inventory = json.loads((root / "licenses" / "third-party-inventory.json").read_text())
        self.assertEqual([c["id"] for c in inventory["components"]], ["abseil", "ort", "zlib"])
        self.assertEqual((inventory["platform"], inventory["scope"]), ("windows", "native"))

    def test_an_unlicensed_binary_fails_and_names_itself(self) -> None:
        root = self.windows_tree("Demo.exe", "zlib1.dll", "onnxruntime.dll", "mystery.dll")
        stderr = io.StringIO()
        with unittest.mock.patch("sys.stderr", stderr):
            self.assertEqual(self.stage(root), 1)
        self.assertIn("binaries with no license source: bin/mystery.dll", stderr.getvalue())

    def test_refusals_name_their_cause(self) -> None:
        cases = {
            "no project binary": (("zlib1.dll",), None, "no project binary in"),
            "missing text": (None, lambda inv: inv["components"][0]["texts"][0].update(path="texts/none"), "is missing"),
            "undefined version": (None, lambda inv: inv["components"][0].update(version_var="NOPE"), "NOPE is not defined"),
            "duplicate id": (None, lambda inv: inv["components"].append(dict(inv["components"][0])), "duplicate component id: zlib"),
            "no text nor notice": (None, lambda inv: inv["components"][1].update(notice="", texts=[]), "ort: needs license texts or a notice"),
            "bad version": (None, lambda inv: inv.update(version=2), "needs version 1"),
            "empty tree": (None, lambda inv: inv["components"][2]["texts"][0].update(tree="none"), "abseil: license tree is missing or empty"),
        }
        for name, (binaries, change, pattern) in cases.items():
            with self.subTest(name):
                inventory = json.loads(json.dumps(INVENTORY))
                if change:
                    change(inventory)
                self.write_manifest(inventory)
                root = self.windows_tree(*(binaries or ()))
                stderr = io.StringIO()
                with unittest.mock.patch("sys.stderr", stderr):
                    self.assertEqual(self.stage(root), 1)
                self.assertIn(pattern, stderr.getvalue())
                self.write_manifest(INVENTORY)
                for leftover in root.rglob("*"):
                    if leftover.is_file():
                        leftover.unlink()

    def test_a_component_under_a_gnu_or_mozilla_license_needs_a_source_address(self) -> None:
        for spdx, owed in (("LGPL-2.1-or-later", True), ("(MPL-2.0 OR MIT)", True), ("GPL-3.0-or-later WITH GCC-exception-3.1", True),
                           ("Sleepycat", True), ("MIT", False), ("LicenseRef-NotGPL-1", False)):
            for source in ("", "https://example.org/zlib-1.3.1.tar.gz"):
                with self.subTest(spdx, source=source):
                    inventory = json.loads(json.dumps(INVENTORY))
                    inventory["components"][0].update(spdx=spdx, source=source)
                    self.write_manifest(inventory)
                    root, stderr = self.windows_tree(), io.StringIO()
                    with unittest.mock.patch("sys.stderr", stderr):
                        self.assertEqual(self.stage(root), int(owed and not source))
                    if owed and not source:
                        self.assertIn(f"asks for a source address, but the inventory gives none: zlib ({spdx})", stderr.getvalue())

    def test_a_crate_is_listed_with_the_address_of_its_own_source(self) -> None:
        rows = [{"name": "serialport", "version": "4.10.1", "license": "MPL-2.0", "source": tree.CRATES_IO, "repository": "https://example.org/repo"},
                {"name": "forked", "version": "1.0.0", "license": "MPL-2.0", "source": "git+https://example.org/forked?rev=ab12#ab12"}]
        stager = self.base / "stager.py"
        stager.write_text(
            "import json, pathlib, sys\n"
            "out = pathlib.Path(sys.argv[sys.argv.index('--output-dir') + 1]); out.mkdir()\n"
            "(out / 'LICENSE').write_text('crate license')\n"
            f"rows = [dict(row, files=[dict(path='LICENSE')]) for row in {rows!r}]\n"
            "(out / 'manifest.json').write_text(json.dumps(dict(packages=rows)))\n")
        root = self.windows_tree()
        self.assertEqual(self.stage(root, "windows", "--cargo-stager", str(stager), "--cargo-workspace", ".", "--cargo-root-package", "demo",
                                    "--cargo-target", "t", "--cargo-policy", "p"), 0)
        notices = (root / "licenses" / "THIRD-PARTY-NOTICES.txt").read_text()
        self.assertIn("serialport (Rust crate)\n  Version: 4.10.1\n  License: MPL-2.0\n  Homepage: https://example.org/repo\n"
                      "  Source: https://static.crates.io/crates/serialport/serialport-4.10.1.crate\n", notices)
        self.assertIn("  Source: git+https://example.org/forked?rev=ab12#ab12\n", notices)

    def test_a_distribution_package_is_listed_with_its_source_package(self) -> None:
        stager = tree.Stager.__new__(tree.Stager)
        stager.components, stager.common_licenses = {}, set()
        stager.root = self.base
        stager.dest = self.base / "licenses"
        stager.args = types.SimpleNamespace(dpkg_query="dpkg-query", doc_root=self.base / "doc")
        for package in ("libass9", "old", "none"):
            (self.base / "doc" / package).mkdir(parents=True)
            (self.base / "doc" / package / "copyright").write_text("ISC\n")
        answers = {"libass9": "1:0.17.4-2 libass 1:0.17.4-2", "old": "1.0", "none": ""}
        run = lambda command, **_: types.SimpleNamespace(returncode=0, stdout=answers[command[-1]])
        with unittest.mock.patch.object(tree.subprocess, "run", run):
            listed = stager.deb_component("libass9")
            old = stager.deb_component("old")
            with self.assertRaisesRegex(tree.NoticeError, "^none: dpkg-query has no version$"):
                stager.deb_component("none")
        self.assertEqual((old.version, old.source), ("1.0", "the distribution's old source package"))
        self.assertEqual((listed.version, listed.source), ("1:0.17.4-2", "https://launchpad.net/ubuntu/+source/libass/1:0.17.4-2"))

    def test_linux_tree_finds_elf_by_magic_and_skips_links_and_scripts(self) -> None:
        root = self.base / "lin"
        (root / "lib").mkdir(parents=True)
        (root / "bin").mkdir()
        (root / "bin" / "demo").write_bytes(b"\x7fELF\x02")
        (root / "lib" / "libz.so.1.3.1").write_bytes(b"\x7fELF\x02")
        os.symlink("libz.so.1.3.1", root / "lib" / "libz.so.1")
        (root / "bin" / "helper.sh").write_text("#!/bin/sh\n")
        (root / "LICENSE").write_text("MIT demo\n")
        self.assertEqual(self.stage(root, "linux"), 0)
        notices = (root / "licenses" / "THIRD-PARTY-NOTICES.txt").read_text()
        self.assertIn("  File: lib/libz.so.1.3.1\n", notices)
        self.assertNotIn("libz.so.1\n", notices)
        self.assertNotIn("ONNX Runtime", notices)

    def test_a_rerun_drops_texts_a_component_no_longer_has(self) -> None:
        root = self.windows_tree()
        stale = root / "licenses" / "third-party" / "gone" / "LICENSE"
        stale.parent.mkdir(parents=True)
        stale.write_text("old\n")
        self.assertEqual(self.stage(root), 0)
        self.assertFalse(stale.exists())

    def test_dest_outside_root_and_missing_project_are_refused(self) -> None:
        root = self.windows_tree()
        base = ["--manifest", str(self.manifest), "--root", str(root), "--platform", "windows", "--repo", str(self.repo),
                "--project-license", "LICENSE"]
        for argv in (base + ["--dest", str(self.base / "elsewhere"), "--project", "Demo"], base + ["--dest", str(root / "l")]):
            with self.subTest(argv[-1]), unittest.mock.patch("sys.stderr", io.StringIO()), self.assertRaises(SystemExit):
                tree.parse_args(argv)


if __name__ == "__main__":
    unittest.main(verbosity=1)
