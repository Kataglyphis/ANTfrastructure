"""fleet_health_limits.py over workflow files in a temporary folder and recorded answers; no live GitHub."""

from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path
from typing import Any

SCRIPTS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SCRIPTS))

import develop_red  # noqa: E402
import fleet_health_limits as limits  # noqa: E402

LANE = """on: push
jobs:
  own:
    name: Own job
    timeout-minutes: 30
  silent:
    name: No limit
  either:
    name: Weekly or not
    timeout-minutes: ${{ github.event_name == 'schedule' && 180 || 120 }}
  matrix:
    timeout-minutes: 10
  local:
    name: Local
    uses: ./.github/workflows/part.yml
  hub:
    name: Hub
    uses: Kataglyphis/ANTfrastructure/.github/workflows/shared.yml@develop
    with:
      minutes: 45
  foreign:
    uses: somebody/else/.github/workflows/x.yml@v1
"""
PART = "on: workflow_call\njobs:\n  test:\n    name: Test\n    timeout-minutes: 15\n"
SHARED = """on:
  workflow_call:
    inputs:
      minutes:
        default: 60
      other:
        default: 25
jobs:
  any:
    name: ${{ matrix.arch }}
    timeout-minutes: ${{ matrix.timeout || 60 }}
  build:
    name: build (${{ inputs.arch }})
    timeout-minutes: ${{ inputs.minutes }}
  after:
    name: after
    timeout-minutes: ${{ inputs.other }}
"""


class LimitTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.repo, self.hub = Path(self.tmp.name) / "repo", Path(self.tmp.name) / "hub"
        for root, name, text in ((self.repo, "lane.yml", LANE), (self.repo, "part.yml", PART), (self.hub, "shared.yml", SHARED)):
            (root / ".github/workflows").mkdir(parents=True, exist_ok=True)
            (root / ".github/workflows" / name).write_text(text)

    def found(self, name: str) -> tuple[str, list[float]] | None:
        return limits.job_limits(self.repo, self.hub, self.repo / ".github/workflows/lane.yml", name, {})

    def tight(self, *jobs: tuple[str, int], conclusion: str = "success", runner: int = 5) -> dict[str, Any]:
        base = "/repos/Kataglyphis/Fam/actions"
        rows = [{"name": name, "conclusion": conclusion, "runner_id": runner, "started_at": "2026-12-30T00:00:00Z",
                 "completed_at": f"2026-12-30T{used // 60:02}:{used % 60:02}:00Z"} for name, used in jobs]
        client = develop_red.Client("", True, {
            f"{base}/workflows?per_page=100": {"workflows": [
                {"id": 1, "path": ".github/workflows/lane.yml", "state": "active"}]},
            f"{base}/workflows/1/runs?branch=develop&status=completed&per_page=100": {"workflow_runs": [
                {"id": 7, "event": "schedule", "conclusion": "cancelled"},
                {"id": 8, "event": "pull_request", "conclusion": "success"},
                {"id": 9, "event": "push", "conclusion": "skipped"}]},
            f"{base}/runs/7/jobs?filter=latest&per_page=100&page=1": {"total_count": len(rows), "jobs": rows}})
        return limits.tight_jobs(client, "Fam", str(self.repo), str(self.hub))[limits.METRIC]

    def test_a_limit_is_found_where_the_job_is_defined(self) -> None:
        for name, expected in (
                ("Own job", ("lane.yml: Own job", [30])),
                ("No limit", ("lane.yml: No limit", [360])),
                ("Weekly or not", ("lane.yml: Weekly or not", [120, 180])),
                ("matrix (linux, x64)", ("lane.yml: matrix (linux, x64)", [10])),
                ("matrix (a name that GitHub cut, ...", ("lane.yml: matrix (a name that GitHub cut, ...", [10])),
                ("Local / Test", ("part.yml: Test", [15])),
                ("Hub / after", ("lane.yml: Hub / after", [25])),
                ("Hub / build (x64)", ("lane.yml: Hub / build (x64)", [45]))):
            with self.subTest(name=name):
                self.assertEqual(self.found(name), expected)

    def test_a_limit_that_only_the_run_knows_is_not_guessed(self) -> None:
        self.assertEqual(self.found("Hub / riscv64"), ("lane.yml: Hub / riscv64", []))
        self.assertIsNone(self.found("foreign / job"))
        self.assertIsNone(self.found("a job that is gone"))
        row = self.tight(("Hub / riscv64", 58), ("a job that is gone", 58))
        self.assertEqual((row["value"], row["members"]), (0, []))
        self.assertIn("2 without a readable limit", row["source"])

    def test_a_job_near_its_limit_is_named_with_its_minutes(self) -> None:
        row = self.tight(("Own job", 26), ("Local / Test", 12), ("Hub / build (x64)", 45))
        self.assertEqual(row["members"], ["lane.yml: Hub / build (x64)", "lane.yml: Own job"])
        self.assertEqual(row["detail"]["lane.yml: Own job"], "26 of 30 min")
        self.assertEqual((row["better"], row["class"], row["status"]), ("lower", "code", "collected"))

    def test_a_job_that_its_limit_cancelled_counts(self) -> None:
        self.assertEqual(self.tight(("Own job", 30), conclusion="cancelled")["value"], 1)
        self.assertEqual(self.tight(("Own job", 30), conclusion="skipped")["value"], 0)

    def test_a_job_that_was_cancelled_while_it_waited_never_ran(self) -> None:
        self.assertEqual(self.tight(("Own job", 30), conclusion="cancelled", runner=0)["value"], 0)

    def test_minutes_far_past_the_limit_mean_that_the_file_has_changed(self) -> None:
        row = self.tight(("Own job", 90))
        self.assertEqual(row["value"], 0)
        self.assertIn("1 without a readable limit", row["source"])

    def test_of_two_limits_the_one_the_job_did_not_pass_counts(self) -> None:
        self.assertEqual(self.tight(("Weekly or not", 130))["value"], 0, "130 of 180, since 120 would have ended it")
        self.assertEqual(self.tight(("Weekly or not", 110))["detail"], {"lane.yml: Weekly or not": "110 of 120 min"})


if __name__ == "__main__":
    unittest.main()
