#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
"""The gpu-packages workflow rule: the page's own examples pass, and an edit that loses a check or a package does not."""

import copy
import importlib
import json
import re
import sys
import tempfile
import textwrap
import unittest
from pathlib import Path
from typing import Any
from unittest import mock

from gpu_release_fixture import CONFIG, ROOT, Repository

sys.path.insert(0, str(ROOT / "linux/scripts"))
conventions = importlib.import_module("verify_workflow_conventions")
PAGE = (ROOT / "docs/gpu-hand-receipts.md").read_text(encoding="utf-8")
HEAD = "name: test\non: workflow_dispatch\npermissions:\n  contents: read\njobs:\n"
RELEASE = """  release:
    needs: [gpu-linux, gpu-promote]
    if: >-
      !cancelled() && needs.gpu-linux.result == 'success'
      && (needs.gpu-promote.result == 'success' || (inputs.dry-run && needs.gpu-promote.result == 'skipped'))
    uses: Kataglyphis/ANTfrastructure/.github/workflows/release-publish.yml@develop
    with:
      stage: publish
"""
NAME = "${{ matrix.candidate }}-attempt-${{ github.run_attempt }}"
LINUX = "linux-nvidia-x64"


class RuleTests(unittest.TestCase):
    def setUp(self) -> None:
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name) / "app"
        self.repository = Repository(self.root)
        upload, clean, filing, promote = re.findall(r"^```yaml\n(.*?)^```$", PAGE, re.MULTILINE | re.DOTALL)
        self.files = {
            "gpu-receipt.yml": f"name: receipt\n{filing}",
            "linux-gpu.yml": HEAD + textwrap.indent(upload + clean, "  "),
            "release.yml": HEAD + textwrap.indent(promote, "  ") + RELEASE,
        }

    def findings(self, name: str = "", old: str = "", new: str = "") -> list[str]:
        """What the rule says about the examples after one edit."""
        folder = self.root / ".github/workflows"
        folder.mkdir(parents=True, exist_ok=True)
        for file, text in self.files.items():
            if file == name:
                self.assertIn(old, text)
                text = text.replace(old, new, 1)
            (folder / file).write_text(text, encoding="utf-8")
        found = conventions.collect(self.root, conventions.yaml_files(self.root))
        return [f"{rel}:{line} {why}" for rel, check, _detail, line, why in found if check == "gpu-packages"]

    def refuses(self, expected: str, *edit: str) -> None:
        """Exactly one finding, and it says what is wrong."""
        found = self.findings(*edit)
        self.assertEqual(len(found), 1, found)
        self.assertIn(expected, found[0])

    def config(self, variant: str = "", **changes: Any) -> None:
        """Write the package list with other values for one variant, or for the file itself."""
        data = copy.deepcopy(CONFIG)
        (data["variants"][variant] if variant else data).update(changes)
        self.repository.write(".github/gpu-packages.json", json.dumps(data))

    def test_the_pages_examples_pass_and_the_rule_needs_no_switch(self) -> None:
        self.assertEqual(self.findings(), [])
        with mock.patch.dict("os.environ", {"WORKFLOW_CONVENTIONS_GATE": ""}):
            self.assertIn("gpu-packages", conventions.armed())

    def test_every_step_calls_the_candidate_by_the_same_name(self) -> None:
        look = "the hand command and the promotion look for ${{ matrix.candidate }}-attempt-"
        self.refuses(f".github/workflows/linux-gpu.yml:16 job 'build' calls the candidate 'app-attempt-1${{{{ needs.select.outputs.suffix }}}}'; {look}",
                     "linux-gpu.yml", f"name: {NAME}", "name: app-attempt-1")
        self.refuses(look, "linux-gpu.yml", f"artifact: {NAME}", "artifact: ${{ matrix.candidate }}")
        self.refuses(look, "linux-gpu.yml", "artifact: ", "other: ")
        whole = self.files["linux-gpu.yml"]
        gpu = "      gpu-vendor: ${{ matrix.vendor }}\n      gpu-arch: ${{ matrix.arch }}\n      deb-command"
        self.assertIn(gpu, whole)
        cpu = whole.replace(gpu, "      deb-command")
        self.assertEqual(self.findings("linux-gpu.yml", whole, cpu.replace(f"artifact: {NAME}", "artifact: packages")), [])
        handed = whole.replace("matrix.candidate", "inputs.candidate").replace("needs.select.outputs.suffix", "inputs.suffix")
        self.assertEqual(self.findings("linux-gpu.yml", whole, handed), [])

    def test_two_jobs_of_a_gpu_workflow_never_share_a_group(self) -> None:
        for lost in ("github.workflow", "github.ref", "matrix.variant"):
            self.refuses(f"the concurrency group of job 'build' lacks {lost}, so", "linux-gpu.yml", f"${{{{ {lost} }}}}", "")
        suffix = "${{ needs.select.outputs.suffix }}\n      cancel-in-progress"
        self.refuses("lacks .suffix, so", "linux-gpu.yml", suffix, "\n      cancel-in-progress")
        whole = self.files["linux-gpu.yml"]
        alone = whole.replace("${{ needs.select.outputs.suffix }}", "")
        self.assertEqual(self.findings("linux-gpu.yml", whole, alone), [])
        block = whole.partition("    concurrency:\n")[2].partition("    strategy:")[0]
        self.assertEqual(self.findings("linux-gpu.yml", f"    concurrency:\n{block}", ""), [])
        self.refuses("lacks github.workflow, github.ref, matrix.variant, .suffix, so", "linux-gpu.yml",
                     f"    concurrency:\n{block}", "    concurrency: build\n")

    def test_only_the_promotion_gives_a_package_the_name_that_ships(self) -> None:
        step = "      - uses: actions/upload-artifact@{}\n        with:\n          name: {}\n"
        for name, taken in (
            ("app-gpu-linux-nvidia-x64", True),
            ("app-gpu-${{ matrix.platform }}-${{ matrix.vendor }}-x64${{ needs.select.outputs.suffix }}", True),
            ("app-gpu-logs", False),
            ("${{ inputs.name }}", False),
        ):
            extra = "    steps:\n" + step.format("a" * 40, name)
            found = self.findings("linux-gpu.yml", "    steps:\n", extra)
            self.assertEqual(["only gpu-promote.yml gives" in why for why in found], [True] * taken, name)
        action = self.root / ".github/actions/pack/action.yml"
        action.parent.mkdir(parents=True)
        action.write_text("name: pack\nruns:\n  using: composite\n  steps:\n" + step.format("a" * 40, "app-gpu-windows-amd-x64"), encoding="utf-8")
        self.refuses(".github/actions/pack/action.yml:5 job 'runs' uploads 'app-gpu-windows-amd-x64'")

    def test_a_release_waits_for_the_promotion(self) -> None:
        self.refuses("job 'release' publishes without a need of 'gpu-promote'", "release.yml", "needs: [gpu-linux, gpu-promote]", "needs: gpu-linux")
        self.refuses("the if: of job 'release' does not ask for needs.gpu-promote.result == 'success'", "release.yml",
                     "(needs.gpu-promote.result == 'success' || ", "(needs.gpu-promote.result != 'failure' || ")
        self.files["release.yml"] += "  other:\n    needs: gpu-linux\n    if: needs.gpu-linux.result == 'success'\n    runs-on: ubuntu-26.04\n"
        self.assertEqual(self.findings(), [])
        self.refuses("the if: of job 'release' does not ask for needs.gpu-linux.result == 'success'", "release.yml",
                     "!cancelled() && needs.gpu-linux.result == 'success'", "!cancelled()")
        self.refuses("job 'release' takes a skipped 'gpu-promote' outside a dry run", "release.yml", "(inputs.dry-run && needs", "(needs")
        condition = RELEASE.partition("    if:")[2].partition("    uses:")[0]
        self.assertEqual(self.findings("release.yml", f"    if:{condition}", ""), [])
        self.refuses(".github/gpu-packages.json:0 no job calls gpu-promote.yml", "release.yml", "workflows/gpu-promote.yml@", "workflows/other.yml@")

    def test_the_receipt_file_hands_on_what_the_hand_command_sends(self) -> None:
        expected = ".github/workflows/gpu-receipt.yml:0 it must hand run-id, variant, receipt, results on"
        self.refuses(expected, "gpu-receipt.yml", "      results: ${{ inputs.results }}\n", "")
        self.refuses(expected, "gpu-receipt.yml", "${{ inputs.variant }}", LINUX)

    def test_a_check_that_is_not_there_is_found_before_a_build(self) -> None:
        for variant, changes in (
            (LINUX, {"profile": 'bash other.sh "$GPU_PACKAGE_DIR"'}),
            ("windows-amd-x64", {"profile": "Other.ps1"}),
            ("", {"results": "other.py"}),
        ):
            self.config(variant, **changes)
            self.refuses("which is not there")
        self.config(LINUX, profile="bash third_party/ANTfrastructure/check.sh")
        self.assertEqual(self.findings(), [])
        self.config(LINUX, candidate="app-linux-nvidia-x64")
        self.refuses(f"{LINUX}: the candidate's name needs one of the words")

    def test_a_repository_asks_for_receipts_only_if_it_ships_a_gpu_package(self) -> None:
        for name in ("gpu-receipt.yml", "release.yml"):
            self.files[name] = HEAD + "  other:\n    runs-on: ubuntu-26.04\n"
        self.assertEqual(len(self.findings()), 2)
        self.config(variants={"linux-nvidia-arm64": CONFIG["variants"]["linux-nvidia-arm64"]})
        self.assertEqual(self.findings(), [])
        self.refuses("calls the candidate", "linux-gpu.yml", f"name: {NAME}", "name: app")
        self.root = self.root.parent / "without-a-list"
        self.assertEqual(self.findings("linux-gpu.yml", f"name: {NAME}", "name: app"), [])


if __name__ == "__main__":
    unittest.main()
