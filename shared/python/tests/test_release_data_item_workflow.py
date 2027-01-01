#!/usr/bin/env python3
"""Contract checks for the reusable data-item finalization workflow."""

from __future__ import annotations

import re
import shutil
import subprocess
import sys
import unittest
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "linux/scripts"))
import verify_workflow_conventions as conventions

WORKFLOW = ROOT / ".github/workflows/release-data-item.yml"
SHA_PIN = re.compile(r"[0-9a-f]{40}\Z")
# Windows searches System32 first, whose bash.exe is WSL's launcher.
BASH = shutil.which("bash") or "bash"


def plain(node: Any) -> Any:
    """Drop the convention parser's source-line metadata."""
    if isinstance(node, dict):
        return {key: plain(value) for key, (value, _) in node.items()}
    return [plain(item) for item in node] if isinstance(node, list) else node


class WorkflowContractTest(unittest.TestCase):
    """The caller supplies only kind, artifact and revision; Python owns identity."""

    def setUp(self) -> None:
        self.text = WORKFLOW.read_text(encoding="utf-8")
        self.data = plain(conventions.load_yaml(WORKFLOW))
        self.job = self.data["jobs"]["finalization"]
        self.steps = self.job["steps"]
        marker = "      - name: Finalize through the shared Python layer\n"
        self.final_run = self.text.split(marker, 1)[1]
        guard_marker = "      - name: Require a tag ref before checkout\n"
        checkout_marker = "      - name: Check out the caller and its pinned hub\n"
        guard = self.text.split(guard_marker, 1)[1].split(checkout_marker, 1)[0]
        self.guard_run = guard.split("        run: |\n", 1)[1]

    def step(self, action: str) -> dict[str, Any]:
        """Find one step by its action prefix."""
        matches = [step for step in self.steps if step.get("uses", "").startswith(action + "@")]
        self.assertEqual(len(matches), 1)
        return matches[0]

    def test_workflow_call_inputs_are_exact_and_required(self) -> None:
        call = self.data["on"]["workflow_call"]
        inputs = call["inputs"]
        self.assertEqual(set(inputs), {"kind", "artifact", "revision"})
        for name, row in inputs.items():
            with self.subTest(name=name):
                self.assertIn(row["required"], (True, "true"))
                self.assertEqual(row["type"], "string")
        self.assertIn("model or asset", inputs["kind"]["description"])
        self.assertNotIn("concurrency", self.data)
        self.assertNotIn("concurrency", self.job)

    def test_tag_type_guard_precedes_checkout_and_rejects_branch_name_collisions(self) -> None:
        guard = self.steps[0]
        self.assertEqual(guard["name"], "Require a tag ref before checkout")
        self.assertNotIn("uses", guard)
        self.assertNotIn("if", guard)
        self.assertEqual(guard["env"]["REF_TYPE"], "${{ github.ref_type }}")
        self.assertTrue(self.steps[1]["uses"].startswith("actions/checkout@"))
        self.assertNotIn("github.ref_name", self.guard_run)
        for ref_type, expected in (("branch", 1), ("tag", 0)):
            with self.subTest(ref_type=ref_type):
                script = f"REF_TYPE={ref_type}\nGITHUB_REF_NAME=demo-v1\nexport REF_TYPE GITHUB_REF_NAME\n{self.guard_run}"
                result = subprocess.run([BASH], input=script.encode("utf-8"), capture_output=True, check=False)
                self.assertEqual(result.returncode, expected, result.stderr.decode("utf-8"))

    def test_checkout_uses_the_caller_revision_and_pinned_hub_submodule(self) -> None:
        checkout = self.step("actions/checkout")
        pin = checkout["uses"].partition("@")[2].split()[0]
        self.assertRegex(pin, SHA_PIN)
        self.assertEqual(checkout["with"]["ref"], "${{ inputs.revision }}")
        self.assertIn(checkout["with"]["submodules"], (True, "true"))
        self.assertIn(checkout["with"]["persist-credentials"], (False, "false"))
        self.assertNotIn("repository", checkout["with"])
        self.assertNotIn("path", checkout["with"])

    def test_named_artifact_downloads_to_the_validated_flat_payload(self) -> None:
        download = self.step("actions/download-artifact")
        pin = download["uses"].partition("@")[2].split()[0]
        self.assertRegex(pin, SHA_PIN)
        self.assertEqual(download["with"], {
            "name": "${{ inputs.artifact }}",
            "path": "${{ runner.temp }}/data-item-payload",
        })
        final = self.steps[-1]
        self.assertEqual(final["env"]["PAYLOAD"], "${{ runner.temp }}/data-item-payload")
        self.assertIn('--payload "${PAYLOAD}"', self.final_run)

    def test_final_step_uses_only_the_shared_explicit_publish_interface(self) -> None:
        final = self.steps[-1]
        environment = final["env"]
        self.assertEqual(environment["GH_TOKEN"], "${{ github.token }}")
        self.assertEqual(environment["GH_REPO"], "${{ github.repository }}")
        self.assertEqual(environment["DATA_ITEM_TAG"], "${{ github.ref_name }}")
        self.assertEqual(environment["KIND"], "${{ inputs.kind }}")
        self.assertEqual(environment["REVISION"], "${{ inputs.revision }}")
        run = self.final_run
        self.assertIn("python3 -I third_party/ANTfrastructure/shared/python/release_data_item.py", run)
        self.assertIn('--kind "${KIND}"', run)
        self.assertIn('--revision "${REVISION}"', run)
        self.assertIn('--repo "${GH_REPO}" --publish', run)
        self.assertNotIn("--name", run)
        self.assertNotRegex(run, r"%-v|\bjq\b|\byq\b")

    def test_least_privilege_pinned_runner_actions_and_timeout(self) -> None:
        self.assertEqual(self.data["permissions"], {})
        self.assertEqual(set(self.data["jobs"]), {"finalization"})
        self.assertEqual(self.job["permissions"], {"contents": "write"})
        self.assertEqual(self.job["runs-on"], "ubuntu-26.04")
        self.assertEqual(str(self.job["timeout-minutes"]), "20")
        for step in self.steps:
            if "uses" in step:
                pin = step["uses"].partition("@")[2].split()[0]
                self.assertRegex(pin, SHA_PIN)
            self.assertNotIn("permissions", step)

    def test_yaml_has_no_direct_publish_repair_or_caller_concurrency(self) -> None:
        lowered = self.text.lower()
        for forbidden in ("gh release", "release upload", "release delete", "release edit", "--clobber"):
            self.assertNotIn(forbidden, lowered)
        self.assertNotRegex(self.text, r"(?m)^\s*gh\s")
        self.assertNotIn("concurrency:", self.text)


if __name__ == "__main__":
    unittest.main()
