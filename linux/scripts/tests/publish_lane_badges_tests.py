"""Lane-badge JSON, skipped-lane preservation and reusable-workflow guards; no live Pages push."""

from __future__ import annotations

import contextlib
import importlib
import io
import json
import os
import sys
import tempfile
import unittest
from datetime import UTC, datetime, tzinfo
from pathlib import Path
from typing import Any
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
ACTION = ROOT / ".github" / "actions" / "publish-lane-badges"
sys.path.insert(0, str(ACTION))
badges = importlib.import_module("publish_lane_badges")
sys.path.insert(0, str(ROOT / "linux" / "scripts"))
V = importlib.import_module("verify_workflow_conventions")


def yaml_value(node: Any, key: str) -> Any:
    """Read a dynamic YAML value in the workflow contract tests."""
    return V.value(node, key)


class FixedDateTime(datetime):
    @classmethod
    def now(cls, tz: tzinfo | None = None) -> FixedDateTime:
        return cls(2026, 12, 27, 23, 30, tzinfo=tz or UTC)


class PublishTests(unittest.TestCase):
    def setUp(self) -> None:
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.base = Path(folder.name)
        self.pages = self.base / "pages"
        self.output = self.base / "output"

    def run_json(self, labels: str, results: str) -> tuple[int, str]:
        self.output.write_text("", encoding="utf-8")
        env = {
            "LABELS": labels,
            "RESULTS": results,
            "PAGES_DIR": str(self.pages),
            "GITHUB_OUTPUT": str(self.output),
        }
        errors = io.StringIO()
        with (
            mock.patch.dict(os.environ, env, clear=True),
            mock.patch.object(badges, "datetime", FixedDateTime),
            contextlib.redirect_stderr(errors),
        ):
            rc = badges.main()
        return rc, errors.getvalue()

    def run_publish(self, labels: object, results: object) -> tuple[int, str]:
        return self.run_json(json.dumps(labels), json.dumps(results))

    def written(self) -> str:
        values = dict(
            line.split("=", 1) for line in self.output.read_text(encoding="utf-8").splitlines()
        )
        return values["written"]

    def test_shields_schema_and_every_published_result(self) -> None:
        labels = {
            "linux-arm64": "Linux arm64",
            "windows-x64": "Windows x64",
            "gpu-win": 'Windows "GPU" \\ arm64',
        }
        results = {
            "request": {"result": "success"},
            "linux-arm64": {"result": "success"},
            "windows-x64": {"result": "failure"},
            "gpu-win": {"result": "cancelled"},
        }
        rc, errors = self.run_publish(labels, results)
        self.assertEqual((rc, errors), (0, ""))
        self.assertEqual(self.written(), "3")
        expected = {
            "linux-arm64": ("Linux arm64", "passed 2026-12-27", "brightgreen"),
            "windows-x64": ("Windows x64", "failed 2026-12-27", "red"),
            "gpu-win": ('Windows "GPU" \\ arm64', "failed 2026-12-27", "red"),
        }
        self.assertEqual(
            {path.name for path in (self.pages / "badges").iterdir()},
            {f"{lane}.json" for lane in expected},
        )
        for lane, (label, message, color) in expected.items():
            with self.subTest(lane=lane):
                payload = {
                    "schemaVersion": 1,
                    "label": label,
                    "message": message,
                    "color": color,
                }
                rendered = json.dumps(payload, separators=(",", ":")) + "\n"
                self.assertEqual(
                    (self.pages / "badges" / f"{lane}.json").read_bytes(),
                    rendered.encode("utf-8"),
                )

    def test_skipped_lanes_keep_old_bytes_and_missing_files_stay_absent(self) -> None:
        old = self.pages / "badges" / "windows-x64.json"
        old.parent.mkdir(parents=True)
        old.write_bytes(b"previous\r\n")
        rc, errors = self.run_publish(
            {"windows-x64": "Windows x64", "android": "Android", "web": "Web"},
            {
                "windows-x64": {"result": "skipped"},
                "android": {"result": "skipped"},
                "web": {"result": "success"},
            },
        )
        self.assertEqual((rc, errors), (0, ""))
        self.assertEqual(self.written(), "1")
        self.assertEqual(old.read_bytes(), b"previous\r\n")
        self.assertFalse((self.pages / "badges" / "android.json").exists())
        self.assertTrue((self.pages / "badges" / "web.json").is_file())

    def test_all_skipped_writes_no_endpoint_and_reports_zero(self) -> None:
        rc, errors = self.run_publish(
            {"windows-x64": "Windows x64", "android": "Android"},
            {
                "windows-x64": {"result": "skipped"},
                "android": {"result": "skipped"},
            },
        )
        self.assertEqual((rc, errors), (0, ""))
        self.assertEqual(self.written(), "0")
        self.assertEqual(list((self.pages / "badges").iterdir()), [])

    def test_invalid_payloads_are_refused_before_any_write(self) -> None:
        cases = [
            ("not json", "{}", "LABELS must be a JSON object"),
            ("[]", "{}", "LABELS must be a JSON object"),
            ('{"../escape":"Bad"}', '{"../escape":{"result":"success"}}', "invalid lane ID"),
            ('{"lane":""}', '{"lane":{"result":"success"}}', "nonempty string label"),
            ('{"lane":"   "}', '{"lane":{"result":"success"}}', "nonempty string label"),
            ('{"lane":"Lane"}', "[]", "RESULTS must be a JSON object"),
            ('{"lane":"Lane"}', "{}", "lane has no result"),
            (
                '{"lane":"Lane"}',
                '{"lane":{"result":"unknown"}}',
                "lane has the result 'unknown'",
            ),
            (
                '{"lane":"Lane"}',
                '{"lane":{"result":["success"]}}',
                "lane has the result",
            ),
        ]
        for labels, results, message in cases:
            with self.subTest(message=message, labels=labels, results=results):
                rc, errors = self.run_json(labels, results)
                self.assertEqual(rc, 2)
                self.assertIn(message, errors)
                self.assertFalse((self.base / "escape.json").exists())
                self.assertEqual(list(self.pages.rglob("*.json")), [])


class WorkflowTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.action = V.load_yaml(ACTION / "action.yml")
        cls.workflow_path = ROOT / ".github" / "workflows" / "publish-lane-badges.yml"
        cls.workflow_text = cls.workflow_path.read_text(encoding="utf-8")
        cls.workflow = V.load_yaml(cls.workflow_path)
        cls.job = yaml_value(yaml_value(cls.workflow, "jobs"), "publish")
        cls.steps = yaml_value(cls.job, "steps") or []

    def step(self, name: str) -> dict:
        return next(step for step in self.steps if yaml_value(step, "name") == name)

    def test_action_contract_exposes_all_inputs_and_the_write_count(self) -> None:
        inputs = yaml_value(self.action, "inputs")
        self.assertEqual(set(inputs), {"labels", "results", "pages-dir"})
        for name in ("labels", "results"):
            self.assertEqual(yaml_value(yaml_value(inputs, name), "required"), "true")
        pages = yaml_value(inputs, "pages-dir")
        self.assertEqual(yaml_value(pages, "default"), "pages")
        output = yaml_value(yaml_value(self.action, "outputs"), "written")
        self.assertEqual(yaml_value(output, "value"), "${{ steps.write.outputs.written }}")

    def test_only_the_default_branch_gets_the_write_grant(self) -> None:
        self.assertEqual(set(yaml_value(self.workflow, "on")), {"workflow_call"})
        self.assertEqual(yaml_value(self.workflow, "permissions"), {})
        self.assertEqual(
            yaml_value(self.job, "if"),
            "${{ github.ref == format('refs/heads/{0}', github.event.repository.default_branch) }}",
        )
        permissions = yaml_value(self.job, "permissions")
        self.assertEqual(set(permissions), {"contents"})
        self.assertEqual(yaml_value(permissions, "contents"), "write")

    def test_pages_checkout_writer_and_commit_are_wired_with_least_privilege(self) -> None:
        checkout = self.step("Check out gh-pages")
        self.assertTrue(yaml_value(checkout, "uses").startswith("actions/checkout@"))
        checkout_with = yaml_value(checkout, "with")
        self.assertEqual(yaml_value(checkout_with, "ref"), "${{ inputs.pages-branch }}")
        self.assertEqual(yaml_value(checkout_with, "path"), "pages")
        self.assertEqual(yaml_value(checkout_with, "persist-credentials"), "true")

        writer = self.step("Write lane badges")
        self.assertEqual(
            yaml_value(writer, "uses"),
            "Kataglyphis/ANTfrastructure/.github/actions/publish-lane-badges@develop",
        )
        writer_with = yaml_value(writer, "with")
        self.assertEqual(yaml_value(writer_with, "labels"), "${{ inputs.labels }}")
        self.assertEqual(yaml_value(writer_with, "results"), "${{ inputs.results }}")
        self.assertEqual(yaml_value(writer_with, "pages-dir"), "pages")

        commit = self.step("Commit and push the badges")
        self.assertEqual(yaml_value(commit, "working-directory"), "pages")
        env = yaml_value(commit, "env")
        self.assertEqual(yaml_value(env, "WRITTEN"), "${{ steps.badges.outputs.written }}")
        self.assertEqual(self.workflow_text.count("        run: |"), 1)
        run = self.workflow_text.split("        run: |\n", 1)[1]
        self.assertIn('if [ "${WRITTEN}" = 0 ]', run)
        self.assertIn("git diff --cached --quiet", run)
        self.assertIn('git push -q origin "${PAGES_BRANCH}"', run)

    def test_publish_is_serial_and_the_pages_branch_is_an_input(self) -> None:
        inputs = yaml_value(yaml_value(yaml_value(self.workflow, "on"), "workflow_call"), "inputs")
        self.assertEqual(yaml_value(yaml_value(inputs, "labels"), "required"), "true")
        self.assertEqual(yaml_value(yaml_value(inputs, "results"), "required"), "true")
        self.assertEqual(yaml_value(yaml_value(inputs, "pages-branch"), "default"), "gh-pages")
        concurrency = yaml_value(self.job, "concurrency")
        self.assertEqual(yaml_value(concurrency, "cancel-in-progress"), "false")
        self.assertIn("github.repository", str(yaml_value(concurrency, "group")))
        self.assertIn("inputs.pages-branch", str(yaml_value(concurrency, "group")))


if __name__ == "__main__":
    unittest.main()
