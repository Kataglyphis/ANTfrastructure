#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
"""Test the proof from before an upload on stand-in packages; no build, CI service or GPU is exercised."""

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SHARED = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SHARED))
import gpu_artifact_receipt as receipt  # noqa: E402

NAMES = ("app_1_amd64.deb", "app-1.tar.gz", "app-1.AppImage")


class ProducerProofTest(unittest.TestCase):
    """The proof follows the bytes from the build to the upload, and nothing else passes for it."""

    def setUp(self) -> None:
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.build = self.root / "build"
        self.build.mkdir()
        for name in (*NAMES, "app.o"):
            (self.build / name).write_bytes(name.encode())
        self.before = self.build / "before.json"
        self.proof = self.build / "proof.json"
        self.env = {
            **os.environ,
            "GITHUB_REPOSITORY": "Kataglyphis/Example",
            "GITHUB_SHA": "a" * 40,
            "GITHUB_RUN_ID": "41",
            "GITHUB_RUN_ATTEMPT": "2",
            "GPU_VENDOR": "nvidia",
            "GPU_ARCH": "x64",
        }

    def run_tool(self, *args: object, **env: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [sys.executable, "-I", str(SHARED / "gpu_producer_proof.py"), *map(str, args)],
            env={**self.env, **env}, capture_output=True, text=True, check=False,
        )

    def accept(self, *args: object) -> None:
        result = self.run_tool(*args)
        self.assertEqual(result.returncode, 0, result.stderr)

    def refuse(self, reason: str, *args: object, **env: str) -> None:
        result = self.run_tool(*args, **env)
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn(reason, result.stderr)

    def sealed(self) -> None:
        self.accept("capture", self.build, self.before)
        self.accept("seal", self.build, self.proof, "--before", self.before)

    def test_same_bytes_pass_beside_other_build_output(self) -> None:
        self.sealed()
        self.accept("verify", self.build, self.proof)
        data = json.loads(self.proof.read_text(encoding="utf-8"))
        self.assertEqual(sorted(data["files"]), sorted(NAMES))
        self.assertEqual(set(data["identity"]), set(receipt.PROOF_IDENTITY))

    def test_bytes_changed_during_or_after_the_checks_fail(self) -> None:
        self.accept("capture", self.build, self.before)
        package = self.build / NAMES[0]
        package.write_bytes(b"repacked by a check")
        self.refuse("not the ones in the proof", "seal", self.build, self.proof, "--before", self.before)
        self.assertFalse(self.proof.exists())
        package.write_bytes(NAMES[0].encode())
        self.accept("seal", self.build, self.proof, "--before", self.before)
        package.write_bytes(b"swapped before the upload")
        self.refuse("not the ones in the proof", "verify", self.build, self.proof)

    def test_a_second_or_missing_package_fails(self) -> None:
        self.sealed()
        (self.build / "old.deb").write_bytes(b"left over")
        self.refuse("expected one regular .deb file", "verify", self.build, self.proof)
        (self.build / "old.deb").unlink()
        (self.build / NAMES[1]).unlink()
        self.refuse("expected one regular .tar.gz file", "verify", self.build, self.proof)

    def test_an_unsealed_proof_and_another_job_fail(self) -> None:
        self.accept("capture", self.build, self.before)
        self.refuse("or phase", "verify", self.build, self.before)
        self.refuse("another run", "seal", self.build, self.proof, "--before", self.before, GITHUB_RUN_ATTEMPT="3")
        self.accept("seal", self.build, self.proof, "--before", self.before)
        self.refuse("another run", "verify", self.build, self.proof, GITHUB_SHA="b" * 40)
        self.refuse("another run", "verify", self.build, self.proof, GPU_ARCH="arm64")
        self.refuse("unsupported GPU", "verify", self.build, self.proof, GPU_VENDOR="amd", GPU_ARCH="arm64")

    def test_a_written_proof_stays(self) -> None:
        self.sealed()
        written = self.proof.read_bytes()
        self.assertEqual(self.run_tool("seal", self.build, self.proof, "--before", self.before).returncode, 1)
        self.assertEqual(self.proof.read_bytes(), written)

    def test_a_proof_is_no_receipt_and_a_receipt_no_proof(self) -> None:
        self.sealed()
        with self.assertRaisesRegex(ValueError, "invalid receipt identity"):
            receipt.read_receipt(self.proof)
        data = json.loads(self.proof.read_text(encoding="utf-8"))
        data["identity"].update(artifact_id="7", artifact_digest="c" * 64)
        self.proof.write_text(json.dumps(data), encoding="utf-8")
        self.refuse("invalid receipt identity", "verify", self.build, self.proof)

    def test_a_padded_or_repeated_proof_fails(self) -> None:
        self.sealed()
        text = self.proof.read_text(encoding="utf-8")
        self.proof.write_text(text + " " * 65536, encoding="utf-8")
        self.refuse("small regular file", "verify", self.build, self.proof)
        self.proof.write_text(text.replace('"status"', '"status": "passed", "status"'), encoding="utf-8")
        self.refuse("duplicate JSON key", "verify", self.build, self.proof)

    def test_seal_alone_takes_the_captured_proof(self) -> None:
        self.assertEqual(self.run_tool("seal", self.build, self.proof).returncode, 2)
        self.assertEqual(self.run_tool("verify", self.build, self.proof, "--before", self.before).returncode, 2)


if __name__ == "__main__":
    unittest.main()
