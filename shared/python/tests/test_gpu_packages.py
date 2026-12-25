#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
"""What a repository may write into gpu-packages.json, and the matrix that its jobs get from it."""

import copy
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from typing import Any

from gpu_release_fixture import CONFIG, PYTHON, ROOT, outputs, packages, without_job


class GpuPackagesTest(unittest.TestCase):
    """The file is refused as a whole when one row could ship an unproven package."""

    def setUp(self) -> None:
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        (self.root / ".github").mkdir()
        self.data: dict[str, Any] = copy.deepcopy(CONFIG)

    def load(self) -> Any:
        """Read the current data as a repository's file."""
        (self.root / packages.CONFIG).write_text(json.dumps(self.data), encoding="utf-8")
        return packages.load(self.root)

    def matrix(self, *args: str, scripts: Path = PYTHON) -> tuple[int, list[dict[str, str]], str]:
        """Run the command as a job does."""
        self.load()
        output = self.root / "output"
        output.write_text("", encoding="utf-8")
        command = [sys.executable, "-I", str(scripts / "gpu_packages.py"), "matrix", *args, "--root", str(self.root)]
        env = {**without_job(), "GITHUB_OUTPUT": str(output)}
        done = subprocess.run(command, capture_output=True, text=True, check=False, env=env)
        written = outputs(output).get("matrix", '{"include": []}')
        if done.returncode == 0:
            self.assertEqual(done.stdout.strip(), written)
        return done.returncode, json.loads(written)["include"], done.stderr

    def test_the_matrix_has_every_fact_a_job_needs(self) -> None:
        code, rows, _ = self.matrix("amd")
        self.assertEqual(code, 0)
        self.assertEqual(
            rows,
            [
                {
                    "variant": "windows-amd-x64",
                    "platform": "windows",
                    "vendor": "amd",
                    "arch": "x64",
                    "provider": "directml",
                    "image-tag": "winamd64-rocm",
                    "container-platform": "windows/amd64",
                    "runner": "windows-2025",
                    "candidate": "unverified-app-windows-amd-x64",
                    "release": "app-gpu-windows-amd-x64",
                    "layout": "installers",
                    "max-uncompressed-bytes": "8589934592",
                    "max-compression-ratio": "1000",
                }
            ],
        )

    def test_a_choice_is_all_a_vendor_an_architecture_or_a_variant(self) -> None:
        for args, names in {
            ("all",): ["linux-nvidia-x64", "linux-nvidia-arm64", "windows-amd-x64"],
            ("all", "--platform", "linux"): ["linux-nvidia-x64", "linux-nvidia-arm64"],
            ("shipped",): ["linux-nvidia-x64", "windows-amd-x64"],
            ("shipped", "--platform", "linux"): ["linux-nvidia-x64"],
            ("nvidia-arm64",): ["linux-nvidia-arm64"],
            ("linux-nvidia-x64",): ["linux-nvidia-x64"],
        }.items():
            code, rows, _ = self.matrix(*args)
            self.assertEqual((code, [row["variant"] for row in rows]), (0, names), args)
        self.assertEqual({row["runner"] for row in self.matrix("nvidia")[1]}, {"ubuntu-26.04", "ubuntu-26.04-arm"})
        for args in (("intel",), ("amd", "--platform", "linux"), ("",)):
            code, rows, said = self.matrix(*args)
            self.assertEqual((code, rows), (1, []), args)
            self.assertIn("choose all, shipped or one of", said)

    def test_a_repository_may_name_another_provider(self) -> None:
        self.data["variants"]["linux-nvidia-x64"]["provider"] = "tensorrt"
        found = self.load()
        self.assertEqual(found.packages["linux-nvidia-x64"].provider, "tensorrt")
        self.assertEqual(found.packages["linux-nvidia-arm64"].provider, "cuda")

    def test_an_upload_is_named_after_its_attempt_and_scope(self) -> None:
        package = self.load().package("linux-nvidia-x64")
        self.assertEqual(package.upload("3"), "unverified-app-linux-nvidia-x64-attempt-3")
        self.assertEqual(package.upload("3", "nightly"), "unverified-app-linux-nvidia-x64-attempt-3-scope-nightly")
        with self.assertRaisesRegex(ValueError, "invocation scope"):
            package.upload("3", "Nightly")

    def test_only_a_shipped_package_can_be_asked_for(self) -> None:
        for name in ("linux-nvidia-arm64", "linux-amd-x64", ""):
            with self.assertRaisesRegex(ValueError, "it ships linux-nvidia-x64, windows-amd-x64"):
                self.load().package(name)

    def test_a_row_that_could_ship_an_unproven_package_is_refused(self) -> None:
        for key, value, message in (
            ("candidate", "app-linux-nvidia-x64", "so that no release takes it"),
            ("candidate", "unverified app", "so that no release takes it"),
            ("candidate", None, "so that no release takes it"),
            ("release", "app-Unverified", "no release takes an upload named"),
            ("release", "app gpu", "no release takes an upload named"),
            ("release", "unverified-app-linux-nvidia-arm64", "no release takes an upload named"),
            ("release", "app-gpu-windows-amd-x64", "gives two uploads one name"),
            ("release", None, "release and profile come together"),
            ("profile", None, "release and profile come together"),
            ("profile", "a\nb", "not one line"),
            ("layout", "zip", "unknown linux layout"),
            ("runner", "gpu", "a row has candidate"),
        ):
            self.data = copy.deepcopy(CONFIG)
            row = self.data["variants"]["linux-nvidia-x64"]
            row.pop(key, None)
            if value is not None:
                row[key] = value
            with self.assertRaisesRegex(ValueError, message, msg=(key, value)):
                self.load()

    def test_a_pinned_hub_without_what_the_repository_calls_stops_the_first_job(self) -> None:
        pin = self.root / packages.PIN
        shutil.copytree(PYTHON, pin / "shared/python", ignore=shutil.ignore_patterns("tests", "__pycache__"))
        shutil.copytree(ROOT / "shared/contracts", pin / "shared/contracts")
        self.data["hub"] = {"shared/python/gpu_variants.py": ["def variants(", "class Variant"]}
        good = 'python3 "$hub/shared/python/gpu_packages.py" # once linux/scripts/old.sh\n'
        for name, text, lost in (
            ("scripts/linux/build.sh", "", ""),
            ("scripts/linux/build.sh", 'source "$hub/linux/scripts/lib/new.sh"', "linux/scripts/lib/new.sh, which scripts/linux/build.sh calls"),
            ("scripts/Build.ps1", "Join-Path $hub 'windows\\scripts\\modules\\New.psm1'", "windows/scripts/modules/New.psm1, which"),
            (".github/workflows/gpu.yml", "run: python3 $HUB/shared/python/new.py", "shared/python/new.py, which .github/workflows/gpu.yml calls"),
            ("scripts/linux/tests/test-build.sh", "touch hub/linux/scripts/fake.sh", ""),
            ("scripts/README.md", "Once we had linux/scripts/old.sh.", ""),
        ):
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(good + text, encoding="utf-8")
            code, rows, said = self.matrix("shipped", scripts=pin / "shared/python")
            self.assertEqual((code, len(rows), lost in said), (1, 0, True) if lost else (0, 2, True), (name, said))
            path.write_text(good, encoding="utf-8")
        for name, words, lost in (
            ("shared/python/gpu_variants.py", ["def variants(", "def new(", "def newer("], "lacks def new( and def newer( in shared/python/gpu_variants.py"),
            ("linux/scripts/lib/new.sh", ["new"], "lacks linux/scripts/lib/new.sh, which .github/gpu-packages.json names\n"),
            ("cmake/New.cmake", [], "lacks cmake/New.cmake, which .github/gpu-packages.json names\n"),
        ):
            self.data["hub"] = {name: words}
            self.assertIn(lost, self.matrix("all", scripts=pin / "shared/python")[2])
        # The promotion reads the file with the hub's develop, which may have moved on.
        self.assertEqual(self.matrix("all")[0], 0)

    def test_the_words_that_keep_a_candidate_unreleased_are_the_collectors(self) -> None:
        collector = (ROOT / "linux/scripts/06-packaging/collect-release-assets.sh").read_text(encoding="utf-8")
        words = " ".join(f"'*{word}*'" for word in packages.UNRELEASED)
        self.assertIn(f"\nDRAFT_SKIP=({words})\n", collector)

    def test_the_example_of_the_docs_is_valid(self) -> None:
        page = (ROOT / "docs/gpu-hand-receipts.md").read_text(encoding="utf-8")
        self.data = json.loads(page.partition("```json\n")[2].partition("```")[0])
        shipped = [name for name, row in self.load().packages.items() if row.release]
        self.assertEqual(shipped, ["linux-nvidia-x64", "windows-amd-x64"])

    def test_a_file_of_another_shape_is_refused(self) -> None:
        for key, value, message in (
            ("schema_version", 2, "not of schema version 1"),
            ("variants", [], "not of schema version 1"),
            ("variants", {"linux-amd-arm64": {}}, "no GPU variant linux-amd-arm64"),
            ("variants", {"windows-amd-x64": {"candidate": "unverified-app"}}, "unknown windows layout"),
            ("runners", {}, "has schema_version, variants, results, clean-host and hub"),
        ):
            self.data = copy.deepcopy(CONFIG) | {key: value}
            with self.assertRaisesRegex(ValueError, message, msg=(key, value)):
                self.load()
        lists: tuple[tuple[str, Any], ...] = (
            ("hub", ["a.sh"]), ("hub", {"a.sh": "word"}), ("hub", {"a.sh": [""]}), ("hub", {"a.sh": [1]}),
            ("clean-host", "app --check"), ("clean-host", ["app --check", ""]),
        )
        for key, value in lists:
            self.data = copy.deepcopy(CONFIG) | {key: value}
            with self.assertRaisesRegex(TypeError, "a list of texts, and hub gives each file a list of words", msg=value):
                self.load()
        (self.root / packages.CONFIG).write_text('{"schema_version": 1, "schema_version": 1}', encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "duplicate JSON key"):
            packages.load(self.root)


if __name__ == "__main__":
    unittest.main()
