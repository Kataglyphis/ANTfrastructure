#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
"""Which receipts are filed, and which of the filed ones a promotion may use."""

import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from typing import Any
from unittest import mock

from gpu_release_fixture import CONFIG, PYTHON, RUN_ID, SLUG, GitHub, Repository, outputs, without_job

VARIANT = "linux-nvidia-x64"


class CommandTest(unittest.TestCase):
    """Run the module as a job does."""

    def setUp(self) -> None:
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name)
        self.output = self.folder / "output"

    def run_module(self, *args: str | Path) -> tuple[int, dict[str, str], str, str]:
        """Return the exit code, the outputs and both streams."""
        self.output.write_text("", encoding="utf-8")
        command = [sys.executable, "-I", str(PYTHON / "gpu_hand_receipt.py"), *map(str, args)]
        env = {**without_job(), "GITHUB_OUTPUT": str(self.output), "ANTFRASTRUCTURE_DIR": "/another"}
        done = subprocess.run(command, capture_output=True, text=True, check=False, env=env)
        return done.returncode, outputs(self.output), done.stdout, done.stderr


class FilingTest(CommandTest):
    """A receipt is filed only under the run and the package it is about, with the results its repository asks for."""

    def setUp(self) -> None:
        super().setUp()
        self.repository = Repository(self.folder / "checkout")
        self.github = GitHub(self.folder, self.repository)
        with mock.patch.dict("os.environ", self.github.job()):
            for variant in ("linux-nvidia-x64", "windows-amd-x64"):
                self.github.build(variant)
        self.receipt = self.github.receipt(VARIANT, "gpu-model-inference", self.folder / "receipt.json")
        self.results = self.folder / "results.json"
        self.results.write_text('{"camera": "gpu"}', encoding="utf-8")

    def file(self, receipt: Path, variant: str = VARIANT, run_id: str = RUN_ID, slug: str = SLUG, results: Path | None = None) -> tuple[int, dict[str, str], str]:
        """Judge one receipt."""
        words = ["--variant", variant, "--run-id", run_id, "--repository", slug, "--root", self.repository.root]
        code, written, _, said = self.run_module("check", receipt, *words, "--results", results or self.results)
        return code, written, said

    def about(self, variant: str = VARIANT) -> tuple[int, dict[str, str]]:
        """The answer to a good receipt: the attempt and the upload that it is about."""
        return 0, {"run-attempt": "2", "artifact-id": str(self.github.uploads[f"unverified-app-{variant}-attempt-2"]["id"])}

    def test_a_receipt_is_filed_under_its_attempt_and_its_upload(self) -> None:
        self.assertEqual(self.file(self.receipt)[:2], self.about())
        windows = self.github.receipt("windows-amd-x64", "gpu-model-inference", self.folder / "windows.json")
        self.assertEqual(self.file(windows, "windows-amd-x64")[:2], self.about("windows-amd-x64"))
        self.assertNotEqual(self.about(), self.about("windows-amd-x64"))

    def test_a_receipt_of_anything_else_is_refused(self) -> None:
        clean = self.github.receipt(VARIANT, "clean-host-inference", self.folder / "clean.json")
        for case, answer, message in (
            ("another package", self.file(self.receipt, "windows-amd-x64"), "does not match platform, vendor"),
            ("another run", self.file(self.receipt, run_id="4712"), "does not match run_id"),
            ("another repository", self.file(self.receipt, slug="Owner/Other"), "does not match repository"),
            ("another check", self.file(clean), "does not match check"),
            ("a package that never ships", self.file(self.receipt, "linux-nvidia-arm64"), "ships no linux-nvidia-arm64"),
            ("no variant", self.file(self.receipt, "linux-amd-arm64"), "ships no linux-amd-arm64"),
            ("a run id with a second output", self.file(self.receipt, run_id="1\nname=x"), "invalid run id"),
            ("no receipt", self.file(self.folder / "none.json"), "none.json"),
        ):
            code, written, said = answer
            self.assertEqual((code, written), (1, {}), case)
            self.assertRegex(said, message, case)

    def test_a_receipt_with_a_bad_attempt_a_bad_name_or_too_much_text_is_refused(self) -> None:
        data = json.loads(self.receipt.read_text(encoding="utf-8"))
        changed = self.folder / "changed.json"
        for change, message in (
            ({"identity": {**data["identity"], "run_attempt": "2\nname=x"}}, "invalid run_attempt"),
            ({"files": {"../app.deb": "0" * 64}}, "portable filenames"),
            ({"status": "failed"}, "not a passed"),
        ):
            changed.write_text(json.dumps(data | change), encoding="utf-8")
            code, written, said = self.file(changed)
            self.assertEqual((code, written), (1, {}), change)
            self.assertIn(message, said)
        changed.write_text(self.receipt.read_text(encoding="utf-8") + " " * 65536, encoding="utf-8")
        self.assertIn("too large", self.file(changed)[2])

    def test_the_repository_judges_what_else_the_run_found(self) -> None:
        bad = self.folder / "bad.json"
        bad.write_text('{"camera": "cpu"}', encoding="utf-8")
        self.assertIn("check_results.py refused the results", self.file(self.receipt, results=bad)[2])
        words = ["--variant", VARIANT, "--run-id", RUN_ID, "--repository", SLUG, "--root", self.repository.root]
        code, written, _, said = self.run_module("check", self.receipt, *words)
        self.assertEqual((code, written), (1, {}))
        self.assertIn("needs the results", said)
        plain = {key: value for key, value in CONFIG.items() if key != "results"}
        self.repository.write(".github/gpu-packages.json", json.dumps(plain))
        self.assertEqual(self.run_module("check", self.receipt, *words)[:2], self.about())
        self.assertIn("names no script that checks results", self.file(self.receipt)[2])


class PickTest(CommandTest):
    """Only a run that the owner both started and, if at all, reran counts."""

    def pick(self, runs: Any, owner: str = "Owner") -> tuple[int, dict[str, str], str, str]:
        """Choose from a list of runs."""
        path = self.folder / "runs.json"
        path.write_text(json.dumps(runs), encoding="utf-8")
        return self.run_module("pick", path, "--owner", owner)

    @staticmethod
    def filed(run_id: int, actor: str, again: str = "") -> dict[str, Any]:
        """One run of the workflow that files receipts."""
        return {"run_id": run_id, "artifact_id": run_id * 10, "actor": actor, "triggering_actor": again or actor}

    def test_the_owners_newest_receipt_wins_and_every_other_run_is_named(self) -> None:
        runs = [self.filed(7, "Owner"), self.filed(9, "someone"), self.filed(8, "owner"), self.filed(5, "Owner")]
        code, written, said, _ = self.pick(runs)
        self.assertEqual((code, written), (0, {"run-id": "8", "artifact-id": "80"}))
        self.assertIn("Ignored run 9: dispatched by someone, triggered by someone, not Owner", said)
        for older in (7, 5):
            self.assertIn(f"Ignored run {older}: an older receipt of the owner", said)

    def test_a_receipt_of_anyone_else_never_counts(self) -> None:
        for case, runs in {
            "another dispatcher": [self.filed(9, "someone")],
            "the owner reruns another's dispatch": [self.filed(9, "someone", "Owner")],
            "another reruns the owner's dispatch": [self.filed(9, "Owner", "someone")],
            "a bot": [self.filed(9, "github-actions[bot]")],
            "nobody": [],
        }.items():
            code, written, _, said = self.pick(runs)
            self.assertEqual((code, written), (1, {}), case)
            self.assertIn("no receipt filed by Owner", said, case)

    def test_a_malformed_list_is_refused(self) -> None:
        good = self.filed(9, "Owner")
        for case, runs in {
            "a run id as text": [good | {"run_id": "9"}],
            "a truth value as an id": [good | {"artifact_id": True}],
            "an id of nothing": [good | {"run_id": 0}],
            "no actor": [{key: value for key, value in good.items() if key != "actor"}],
            "a run listed twice": [good, good],
            "not a list": good,
        }.items():
            self.assertEqual(self.pick(runs)[:2], (1, {}), case)
        self.assertEqual(self.pick([self.filed(9, "")], owner="")[:2], (1, {}))
        self.assertIn("too large", self.pick([good, "x" * 1048576])[3])


if __name__ == "__main__":
    unittest.main()
