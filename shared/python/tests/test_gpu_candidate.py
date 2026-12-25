#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
"""What the upload-gpu-candidate action puts into an upload, and what its receipt says about it."""

import hashlib
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from gpu_release_fixture import FILES, PYTHON, RUN_ID, SLUG, without_job

REVISION = "a" * 40


class CandidateTest(unittest.TestCase):
    """Only the packages of one variant, all of them, and their exact bytes."""

    def setUp(self) -> None:
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.built = self.root / "built"
        self.built.mkdir()
        for name in FILES["linux-nvidia-x64"]:
            (self.built / name).write_text(name, encoding="utf-8")
        self.folder = self.root / "packages"

    def step(self, mode: str, *words: str, vendor: str = "nvidia", platform: str = "linux", attempt: str = "2") -> tuple[int, str]:
        """Run one step of the action."""
        job = {"GITHUB_REPOSITORY": SLUG, "GITHUB_SHA": REVISION, "GITHUB_RUN_ID": RUN_ID, "GITHUB_RUN_ATTEMPT": attempt}
        facts = ["--directory", str(self.folder), "--platform", platform, "--vendor", vendor, "--arch", "x64"]
        command = [sys.executable, "-I", str(PYTHON / "gpu_candidate.py"), mode, *facts, *words]
        done = subprocess.run(command, capture_output=True, text=True, check=False, env={**without_job(), **job})
        return done.returncode, done.stderr

    def stage(self, packages: str, **facts: str) -> tuple[int, str]:
        """Collect packages, which leaves no folder behind when it fails."""
        code, said = self.step("stage", "--packages", packages, **facts)
        self.assertEqual(self.folder.exists(), code == 0, said)
        return code, said

    def test_the_receipt_names_the_uploads_bytes(self) -> None:
        packages = f"{self.built}/*.deb\n\n  {self.built}/app.tar.gz\n{self.built}/*.AppImage\n"
        self.assertEqual(self.stage(packages), (0, ""))
        path = self.root / "producer-receipt.json"
        words = ["--artifact-id", "31", "--artifact-digest", "sha256:" + "b" * 64, "--receipt", str(path)]
        self.assertEqual(self.step("record", *words), (0, ""))
        data = json.loads(path.read_text(encoding="utf-8"))
        self.assertEqual(data["files"], {name: hashlib.sha256(name.encode()).hexdigest() for name in FILES["linux-nvidia-x64"]})
        self.assertEqual(
            data["identity"],
            {
                "repository": SLUG,
                "revision": REVISION,
                "run_id": RUN_ID,
                "run_attempt": "2",
                "artifact_id": "31",
                "artifact_digest": "b" * 64,
                "platform": "linux",
                "vendor": "nvidia",
                "arch": "x64",
                "check": "producer-verified",
            },
        )
        self.assertEqual(self.step("record", *words)[0], 1, "a receipt is never overwritten")

    def test_a_missing_or_foreign_package_stops_the_upload(self) -> None:
        for packages, message in (
            (f"{self.built}/*.deb\n{self.built}/*.tar.gz", "expected one DEB, tarball and AppImage"),
            (f"{self.built}/*\n{self.built}/*.rpm", "no package matches"),
            ("\n", "nonempty portable filenames"),
            (f"{self.built}/*\n{self.built}/app.deb", "duplicate expected filenames"),
            (f"{self.root}/*", "not a regular file"),
        ):
            code, said = self.stage(packages)
            self.assertEqual(code, 1, packages)
            self.assertIn(message, said)

    def test_a_link_never_stands_for_a_package(self) -> None:
        try:
            (self.built / "link.deb").symlink_to(self.built / "app.deb")
        except OSError as error:
            print(f"\nSKIP [link] this host makes no links: {error}")
            self.skipTest("needs symbolic links")
        code, said = self.stage(f"{self.built}/link.deb\n{self.built}/*.tar.gz\n{self.built}/*.AppImage")
        self.assertEqual(code, 1)
        self.assertRegex(said, "not a regular file: .*link.deb")

    def test_a_wrong_variant_or_run_stops_before_the_upload(self) -> None:
        for facts, message in (
            ({"vendor": "intel"}, "unsupported GPU platform"),
            ({"platform": "windows"}, "explicit supported layout"),
            ({"attempt": "0"}, "invalid run_attempt"),
        ):
            code, said = self.stage(f"{self.built}/*", **facts)
            self.assertEqual(code, 1, facts)
            self.assertIn(message, said)


if __name__ == "__main__":
    unittest.main()
