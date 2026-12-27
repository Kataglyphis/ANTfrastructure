#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""test_tier.py: the list, what each runner is told to leave out, a renamed test and the slow tests nobody listed."""

import os
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "test_tier.py"
LIST = """# The slow tests of this fixture.
Suite.Slow_1        # 90 s
tests::a_slow_one   # 80 s

keep Suite.AlwaysRuns
"""


class TestTierTests(unittest.TestCase):
    def setUp(self) -> None:
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        (self.root / "scripts").mkdir()
        (self.root / "a.cpp").write_text("TEST(Suite, Slow_1) {}\nTEST(Suite, AlwaysRuns) {}\n", encoding="utf-8")
        (self.root / "b.rs").write_text("fn a_slow_one() {}\n", encoding="utf-8")
        subprocess.run(["git", "init", "-q", str(self.root)], check=True)
        subprocess.run(["git", "-C", str(self.root), "add", "a.cpp", "b.rs"], check=True)
        self.write(LIST)

    def write(self, text: str) -> None:
        (self.root / "scripts/nightly-tests.txt").write_text(text, encoding="utf-8")

    def run_script(self, *arguments: str, tier: str | None = "quick") -> subprocess.CompletedProcess[str]:
        env = {key: value for key, value in os.environ.items() if not key.startswith("TEST_TIER")}
        if tier is not None:
            env["TEST_TIER"] = tier
        return subprocess.run(
            [sys.executable, "-I", str(SCRIPT), "--root", str(self.root), *arguments],
            capture_output=True, text=True, env=env, check=False,
        )  # fmt: skip

    def test_each_runner_leaves_out_the_listed_tests_and_runs_the_kept_one(self) -> None:
        for runner, expected in {
            "ctest": [r"^(Suite\.Slow_1|tests::a_slow_one)$"],
            "cargo": ["--exact", "--skip", "Suite.Slow_1", "--skip", "tests::a_slow_one"],
            "pytest": ["--deselect=Suite.Slow_1", "--deselect=tests::a_slow_one"],
        }.items():
            with self.subTest(runner):
                result = self.run_script("skip", runner)
                self.assertEqual((result.returncode, result.stdout.splitlines()), (0, expected), result.stderr)
                self.assertIn("2 slow one(s) wait for the nightly run", result.stderr)
        self.assertIsNone(re.search(self.run_script("skip", "ctest").stdout.strip(), "Suite.Slow_10"))

    def test_the_full_tier_and_a_missing_list_leave_out_nothing(self) -> None:
        for tier in ("full", "", None):
            with self.subTest(tier):
                result = self.run_script("skip", "ctest", tier=tier)
                self.assertEqual((result.returncode, result.stdout), (0, ""), result.stderr)
        (self.root / "scripts/nightly-tests.txt").unlink()
        result = self.run_script("skip", "ctest")
        self.assertEqual((result.returncode, result.stdout), (0, ""), result.stderr)

    def test_a_wrong_tier_or_list_fails(self) -> None:
        self.assertIn("quick or full", self.run_script("skip", "ctest", tier="fast").stderr)
        for label, text, reason in (
            ("a renamed test", "Suite.Slow_2\n", "names tests that no source has: Suite.Slow_2"),
            ("a renamed test that stays", "keep Suite.Renamed\n", "no source has: Suite.Renamed"),
            ("two names", "Suite.Slow_1 Suite.AlwaysRuns\n", "expected one test name"),
            ("a pattern", "Suite.*\n", "expected one test name"),
            ("one name twice", "Suite.Slow_1\nkeep Suite.Slow_1\n", "is there twice"),
        ):
            with self.subTest(label):
                self.write(text)
                for action in (("check",), ("skip", "ctest")):
                    result = self.run_script(*action)
                    self.assertEqual((result.returncode, result.stdout), (1, ""))
                    self.assertIn(reason, result.stderr)

    def test_slow_names_only_what_the_list_does_not_have(self) -> None:
        report = self.root / "junit.xml"
        cases = {"Suite.Slow_1": 90, "Suite.AlwaysRuns": 95, "Suite.New": 40.4, "Suite.Fast": 29}
        rows = "".join(f'<testcase name="{name}" time="{seconds}"/>' for name, seconds in cases.items())
        report.write_text(f"<testsuite>{rows}</testsuite>", encoding="utf-8")
        self.assertEqual(self.run_script("slow", str(report)).stdout.splitlines(), ["Suite.New  # 40 s"])
        shorter = self.run_script("slow", "--over", "20", str(report)).stdout.splitlines()
        self.assertEqual(shorter, ["Suite.New  # 40 s", "Suite.Fast  # 29 s"])


if __name__ == "__main__":
    unittest.main()
