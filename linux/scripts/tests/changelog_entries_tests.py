#!/usr/bin/env python3
"""changelog_entries.py on throwaway folders: what is refused, where an entry lands, and what a release does."""

from __future__ import annotations

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[3] / "docs" / "scripts" / "changelog_entries.py"
HUB = "# Changelog\n\n> Older entries are archived.\n\n## 2026-12-30 — Older\n\n- old\n"
APP = "# Changelog\n\n## [Unreleased]\n\n### 2026-12-30 — Older\n\n- old\n\n## [1.0.0] - 2026-12-01\n\n- first\n"


class Entries(unittest.TestCase):
    def setUp(self) -> None:
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        (self.root / "changelog.d").mkdir()

    def entry(self, name: str, text: str) -> None:
        (self.root / "changelog.d" / name).write_text(text, encoding="utf-8")

    def changelog(self, text: str) -> None:
        (self.root / "CHANGELOG.md").write_text(text, encoding="utf-8")

    def run_it(self, *args: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run([sys.executable, str(SCRIPT), *args, "--root", str(self.root)],
                              capture_output=True, text=True, encoding="utf-8", check=False)

    def join(self, *args: str) -> str:
        done = self.run_it("join", *args)
        self.assertEqual(done.returncode, 0, done.stderr)
        return (self.root / "CHANGELOG.md").read_text(encoding="utf-8")

    def refused(self, name: str, text: str, why: str, changelog: str = APP) -> None:
        self.changelog(changelog)
        self.entry(name, text)
        done = self.run_it("check")
        self.assertEqual(done.returncode, 1, name)
        self.assertIn(why, done.stderr)
        # A faulty entry stops the join too, and nothing is written or deleted.
        self.assertEqual(self.run_it("join").returncode, 1)
        self.assertEqual((self.root / "CHANGELOG.md").read_text(encoding="utf-8"), changelog)
        (self.root / "changelog.d" / name).unlink()

    def test_the_hubs_dated_sections_go_above_the_newest(self) -> None:
        self.changelog(HUB)
        self.entry("2026-12-31-b.md", "# 2026-12-31 — B\n\n- b, [page](../notes/b.md#x)\n")
        self.entry("2026-12-30-a.md", "# 2026-12-30 — A\n\n- a\n")
        self.assertEqual(self.join(), "# Changelog\n\n> Older entries are archived.\n\n## 2026-12-31 — B\n\n"
                         "- b, [page](notes/b.md#x)\n\n## 2026-12-30 — A\n\n- a\n\n## 2026-12-30 — Older\n\n- old\n")
        self.assertEqual(list((self.root / "changelog.d").iterdir()), [])

    def test_an_apps_entries_go_under_unreleased_and_nowhere_else(self) -> None:
        self.changelog(APP)
        self.entry("2026-12-31-new.md", "# 2026-12-31 — New\n\nText.\n\n## Part\n\n```sh\n# no heading\n```\n")
        self.assertEqual(self.join(), "# Changelog\n\n## [Unreleased]\n\n### 2026-12-31 — New\n\nText.\n\n#### Part\n\n"
                         "```sh\n# no heading\n```\n\n### 2026-12-30 — Older\n\n- old\n\n## [1.0.0] - 2026-12-01\n\n- first\n")

    def test_a_heading_that_is_there_takes_the_list(self) -> None:
        self.changelog("# Changelog\n\n## [Unreleased]\n\n### Added\n\n- old\n\n### Fixed\n\n- bug\n\n## [1.0.0]\n\n### Added\n\n- first\n")
        self.entry("2026-12-30-one.md", "# Added\n\n- one\n")
        self.entry("2026-12-31-two.md", "# Added\n\n- two\n")
        self.assertEqual(self.join(), "# Changelog\n\n## [Unreleased]\n\n### Added\n\n- two\n- one\n- old\n\n### Fixed\n\n- bug\n\n"
                         "## [1.0.0]\n\n### Added\n\n- first\n")

    def test_an_empty_unreleased_takes_the_first_entry(self) -> None:
        self.changelog("# Changelog\n\n## Unreleased\n\n## 1.0.0 — 2026-12-01\n\n- first\n")
        self.entry("2026-12-31-new.md", "# Added\n\n- new\n")
        self.assertEqual(self.join(), "# Changelog\n\n## Unreleased\n\n### Added\n\n- new\n\n## 1.0.0 — 2026-12-01\n\n- first\n")

    def test_a_release_gets_the_entries_and_a_new_unreleased(self) -> None:
        self.changelog(APP)
        self.entry("2026-12-31-new.md", "# New\n\n- new\n")
        text = self.join("--version", "1.1.0", "--date", "2027-01-02")
        self.assertIn("## [Unreleased]\n\n## [1.1.0] - 2027-01-02\n\n### New\n\n- new\n\n### 2026-12-30", text)
        self.changelog(APP.replace("[Unreleased]", "Unreleased"))
        self.assertIn("## Unreleased\n\n## 1.1.0 — 2027-01-02\n\n### 2026-12-30", self.join("--version", "1.1.0", "--date", "2027-01-02"))

    def test_show_prints_and_changes_nothing(self) -> None:
        self.changelog(APP)
        self.entry("2026-12-31-new.md", "# New\n\n- new\n")
        done = self.run_it("show")
        self.assertIn("### New\n\n- new\n", done.stdout)
        self.assertEqual((self.root / "CHANGELOG.md").read_text(encoding="utf-8"), APP)
        self.assertEqual(len(list((self.root / "changelog.d").iterdir())), 1)

    def test_a_faulty_entry_is_named_and_nothing_is_joined(self) -> None:
        good = "# 2026-12-31 — X\n\n- x\n"
        self.refused("new.md", good, "changelog.d/new.md: the name has to be")
        self.refused("2026-13-31-x.md", good, "2026-13-31 is no date")
        self.refused("2026-12-31-x.md", "- x\n", "the first line has to be the entry's heading")
        self.refused("2026-12-31-x.md", "# X\n", "a heading and no text")
        self.refused("2026-12-31-x.md", good + "\n# Y\n", "only the first line")
        self.refused("2026-12-31-x.md", "# X\n\n[y](notes/y.md)\n", "the link notes/y.md has to start with ../")
        self.refused("2026-12-31-x.md", "# X\n\n- x\n", "the heading starts with 2026-12-31", HUB)

    def test_links_that_do_not_move_are_fine(self) -> None:
        self.changelog(APP)
        self.entry("2026-12-31-x.md", "# X\n\n[a](https://example.org/a) [b](#b) [c](../notes/c.md)\n")
        self.assertIn("[a](https://example.org/a) [b](#b) [c](notes/c.md)", self.join())

    def test_no_folder_is_no_fault(self) -> None:
        (self.root / "changelog.d").rmdir()
        self.changelog(APP)
        self.assertEqual(self.run_it("check").returncode, 0)
        self.assertEqual(self.join(), APP)


if __name__ == "__main__":
    unittest.main()
