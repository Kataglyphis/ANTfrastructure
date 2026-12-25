"""Input mutations prove fleet reuse reports overlap and refuse incomplete evidence."""

from __future__ import annotations

import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from hub_reuse_tests import BASH_BODY, PS_BODY, _declared_copy, _git, _write

ROOT = Path(__file__).resolve().parents[3]
SCAN = ROOT / "docs/scripts/verify_fleet_reuse.py"
INVENTORY = ROOT / "linux/scripts/verify_consumer_inventory.py"
sys.path.insert(0, str(SCAN.parent))
import verify_fleet_reuse as fleet

PY_BODY = '''def read_rows(source, limit):
    """Alpha and beta explain it differently."""
    rows = []
    for line in source.splitlines():
        key, _, value = line.partition("=")
        if not key or key.startswith("#"):
            continue
        rows.append((key.strip(), value.strip()))
        if len(rows) >= limit:
            raise ValueError(f"more than {limit} rows")
    return dict(rows)
'''
CPP_BODY = """int read_rows(const std::string& source, int limit) {
  int rows = 0;
  std::istringstream stream(source);
  for (std::string line; std::getline(stream, line);) {
    if (line.empty() || line[0] == '#') { continue; }
    rows += 1;
    if (rows > limit) { throw std::runtime_error("too many rows"); }
  }
  return rows;
}
"""
CMAKE_BODY = """function(read_rows name source)
  if(NOT EXISTS "${source}")
    message(FATAL_ERROR "missing ${source}")
  endif()

  add_library(${name} STATIC "${source}")
  target_compile_features(${name} PUBLIC cxx_std_23)
  set_target_properties(${name} PROPERTIES POSITION_INDEPENDENT_CODE ON FOLDER libraries)
  install(TARGETS ${name} ARCHIVE DESTINATION lib LIBRARY DESTINATION lib)
endfunction()
"""
JS_BODY = """function read_rows(source, limit) {
  let rows = 0;
  for (const line of source.split('\\n')) {
    if (!line || /^#/.test(line)) { continue; }
    rows += 1;
    if (rows > limit) { throw new Error(`more than ${limit} rows`); }
  }
  return rows;
}
"""


class FleetReuseTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        base = Path(self.temp.name)
        self.roots = {name: base / name for name in
                      ("ANTfrastructure", "alpha", "beta", "DocumANTation", "fork")}
        for root in self.roots.values():
            root.mkdir()
            _git(root, "init", "-q")
        _write(self.roots["ANTfrastructure"], "scripts/hub.sh", "#!/usr/bin/env bash\ntrue\n")
        _write(self.roots["alpha"], "scripts/alpha.sh", BASH_BODY)
        _write(self.roots["beta"], "scripts/beta.sh",
               BASH_BODY.replace("fetch_asset", "download_item"))
        _write(self.roots["beta"], "scripts/beta.ps1", PS_BODY)
        _write(self.roots["DocumANTation"], "scripts/docs.ps1",
               PS_BODY.replace("Find-Widget", "Get-Gadget"))
        _write(self.roots["fork"], "scripts/fork.sh", BASH_BODY)
        for root in self.roots.values():
            _git(root, "add", "-A")
        self.owned = base / "owned.txt"
        self.owned.write_text("\n".join(f"Kataglyphis/{name}" for name in
                                            self.roots if name != "fork") + "\n",
                              encoding="utf-8")
        self.report = self.roots["ANTfrastructure"] / "logs/reports/fleet-reuse.md"

    def tearDown(self) -> None:
        self.temp.cleanup()

    def scan(self) -> subprocess.CompletedProcess[str]:
        cmd = [sys.executable, str(SCAN), "--hub", str(self.roots["ANTfrastructure"]),
               "--owned-list", str(self.owned), "--report", str(self.report)]
        for name, root in self.roots.items():
            cmd.extend(("--checkout", f"{name}={root}"))
        return subprocess.run(cmd, capture_output=True, text=True,
                              encoding="utf-8", check=False)

    def test_reports_owned_cross_consumer_overlap_without_failing(self) -> None:
        result = self.scan()
        self.assertEqual(0, result.returncode, result.stdout + result.stderr)
        report = self.report.read_text(encoding="utf-8")
        self.assertIn("Active owned nonfork repositories scanned: 4", report)
        self.assertIn("alpha/scripts/alpha.sh:1", report)
        self.assertIn("beta/scripts/beta.sh:1", report)
        self.assertIn("DocumANTation/scripts/docs.ps1:1", report)
        self.assertNotIn("fork/scripts/fork.sh", report)
        self.assertIn("Overlap is a refactoring lead", report)

    def test_mutated_owner_inventory_cannot_silently_narrow_scope(self) -> None:
        self.owned.write_text(self.owned.read_text(encoding="utf-8")
                              + "Kataglyphis/missing-owned-repo\n", encoding="utf-8")
        result = self.scan()
        self.assertEqual(2, result.returncode, result.stdout + result.stderr)
        self.assertIn("has no declared checkout", result.stderr)
        self.assertFalse(self.report.exists())

    def test_an_undeclared_private_repository_fails_without_its_name(self) -> None:
        self.owned.write_text(self.owned.read_text(encoding="utf-8")
                              + "Kataglyphis/hidden-project\tprivate\n", encoding="utf-8")
        result = self.scan()
        self.assertEqual(2, result.returncode, result.stdout + result.stderr)
        self.assertIn("has no declared checkout", result.stderr)
        self.assertNotIn("hidden-project", result.stdout + result.stderr)

    def test_a_declared_private_repository_is_scanned(self) -> None:
        self.owned.write_text(self.owned.read_text(encoding="utf-8")
                              .replace("Kataglyphis/alpha", "Kataglyphis/alpha\tprivate"),
                              encoding="utf-8")
        result = self.scan()
        self.assertEqual(0, result.returncode, result.stdout + result.stderr)
        self.assertIn("alpha/scripts/alpha.sh:1", self.report.read_text(encoding="utf-8"))

    def test_mutated_repository_owner_is_refused(self) -> None:
        self.owned.write_text(self.owned.read_text(encoding="utf-8")
                              .replace("Kataglyphis/alpha", "Elsewhere/alpha"),
                              encoding="utf-8")
        result = self.scan()
        self.assertEqual(2, result.returncode, result.stdout + result.stderr)
        self.assertIn("unexpected repository identity", result.stderr)
        self.assertFalse(self.report.exists())

    def test_windows_utf8_bom_inventory_is_supported(self) -> None:
        self.owned.write_text(self.owned.read_text(encoding="utf-8"),
                              encoding="utf-8-sig")
        result = self.scan()
        self.assertEqual(0, result.returncode, result.stdout + result.stderr)
        self.assertTrue(self.report.exists())

    def test_local_root_uses_sibling_checkouts_without_another_clone(self) -> None:
        result = subprocess.run(
            [sys.executable, str(SCAN), "--hub", str(self.roots["ANTfrastructure"]),
             "--local-root", str(self.owned.parent), "--owned-list", str(self.owned),
             "--report", str(self.report)],
            capture_output=True, text=True, encoding="utf-8", check=False,
        )
        self.assertEqual(0, result.returncode, result.stdout + result.stderr)
        self.assertIn("DocumANTation/scripts/docs.ps1:1",
                      self.report.read_text(encoding="utf-8"))

    def test_missing_selected_checkout_fails_before_reporting(self) -> None:
        self.roots["beta"] = self.roots["beta"] / "missing"
        result = self.scan()
        self.assertEqual(2, result.returncode, result.stdout + result.stderr)
        self.assertIn("is not a directory", result.stderr)
        self.assertFalse(self.report.exists())

    def test_deleted_tracked_script_fails_before_reporting(self) -> None:
        (self.roots["alpha"] / "scripts/alpha.sh").unlink()
        result = self.scan()
        self.assertEqual(2, result.returncode, result.stdout + result.stderr)
        self.assertIn("tracked file(s) are in the index but not on disk", result.stderr)
        self.assertFalse(self.report.exists())

    def test_report_outside_ignored_logs_is_refused(self) -> None:
        self.report = self.owned.parent / "tracked-report.md"
        result = self.scan()
        self.assertEqual(2, result.returncode, result.stdout + result.stderr)
        self.assertIn("reuse report must be under ignored", result.stderr)
        self.assertFalse(self.report.exists())

    def test_a_copy_that_waits_for_the_next_pin_is_named_and_no_failure(self) -> None:
        copied = _declared_copy(self.roots["ANTfrastructure"], self.roots["alpha"])
        copied.write_text(BASH_BODY, encoding="utf-8")
        for name in ("ANTfrastructure", "alpha"):
            _git(self.roots[name], "add", "-A")
        result = self.scan()
        self.assertEqual(0, result.returncode, result.stdout + result.stderr)
        report = self.report.read_text(encoding="utf-8")
        self.assertIn("- alpha: `scripts/lib/renovate-git-mode.sh`\n", report)
        self.assertIn("| alpha | 1 |", report)
        self.assertNotIn("alpha/scripts/lib/renovate-git-mode.sh", report)

    def test_a_declared_copy_that_is_gone_fails(self) -> None:
        _declared_copy(self.roots["ANTfrastructure"], self.roots["alpha"]).unlink()
        result = self.scan()
        self.assertEqual(2, result.returncode, result.stdout + result.stderr)
        self.assertIn("MISSING", result.stderr)

    def test_inventory_reuses_its_checkouts_for_the_report(self) -> None:
        specs = [{"name": name, "clone_url": "unused", "ref": "main",
                  "self": name == "ANTfrastructure"} for name in self.roots]
        inventory = self.owned.parent / "consumers.json"
        inventory.write_text(json.dumps({
            "hub": {"owner": "Kataglyphis", "repo": "ANTfrastructure",
                    "submodule_path": "third_party/ANTfrastructure"},
            "consumers": specs,
            "entry_point_classes": [{"kind": "script", "glob": "scripts/*.sh"}],
        }), encoding="utf-8")
        cmd = [sys.executable, str(INVENTORY), "--inventory", str(inventory),
               "--hub-root", str(self.roots["ANTfrastructure"]), "--offline",
               "--owned-list", str(self.owned), "--reuse-report", str(self.report)]
        for name, root in self.roots.items():
            cmd.extend(("--local", f"{name}={root}"))
        result = subprocess.run(cmd, capture_output=True, text=True,
                                encoding="utf-8", check=False)
        self.assertEqual(0, result.returncode, result.stdout + result.stderr)
        self.assertTrue(self.report.is_file())
        self.assertIn("alpha/scripts/alpha.sh:1", self.report.read_text(encoding="utf-8"))


class FleetLanguageTests(unittest.TestCase):
    """Python, C++, CMake and JavaScript copies between two consumers of one hub."""

    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        base = Path(self.temp.name).resolve()
        self.roots = {name: base / name for name in ("ANTfrastructure", "alpha", "beta")}
        for root in self.roots.values():
            root.mkdir()
            _git(root, "init", "-q")
        _write(self.roots["ANTfrastructure"], "scripts/hub.sh", "#!/usr/bin/env bash\ntrue\n")
        self.synced: dict[str, set[str]] = {}
        self.private = ""

    def tearDown(self) -> None:
        self.temp.cleanup()

    def copy(self, rel: str, body: str, other: str = "") -> None:
        """The body in alpha, a renamed copy of it in beta."""
        _write(self.roots["alpha"], rel, body)
        _write(self.roots["beta"], other or rel, body.replace("read_rows", "load_lines").replace("Alpha", "Beta"))

    def report(self) -> str:
        for root in self.roots.values():
            _git(root, "add", "-A")
        names = {name: name == self.private for name in self.roots}
        hub = self.roots["ANTfrastructure"]
        with mock.patch.object(fleet.hub_reuse, "declared_copies",
                               side_effect=lambda root, _hub: (self.synced.get(root.name, set()), set(), "")):
            return fleet.render(names, self.roots, hub, 100)

    def row(self, title: str, report: str) -> list[str]:
        """The language's row of the first table: files, left out, pairs."""
        cells = [line.split(" | ") for line in report.splitlines() if line.startswith(f"| {title} | ")]
        self.assertEqual(1, len(cells), report)
        return cells[0][1:4]

    def test_a_renamed_copy_is_found_in_each_language(self) -> None:
        cases = (("Python", "tools/rows.py", PY_BODY), ("C and C++", "src/rows.cpp", CPP_BODY),
                 ("CMake", "cmake/Rows.cmake", CMAKE_BODY), ("JavaScript", "web/rows.mjs", JS_BODY))
        for _title, rel, body in cases:
            self.copy(rel, body)
        report = self.report()
        for title, rel, _body in cases:
            with self.subTest(title):
                self.assertEqual(["2", "0", "1"], self.row(title, report))
                section = report.split(f"\n## {title}\n")[1].split("\n## ")[0]
                self.assertIn("| alpha / beta | 1 |", section)
                self.assertIn(f"`alpha/{rel}:1` and `beta/{rel}:1`", section)
        self.assertEqual(["1", "0", "0"], self.row(fleet.SCRIPTS, report))

    def test_a_copy_in_another_language_is_no_finding(self) -> None:
        self.copy("web/rows.js", JS_BODY, "src/rows.cpp")
        report = self.report()
        self.assertEqual(["1", "0", "0"], self.row("JavaScript", report))
        self.assertEqual(["1", "0", "0"], self.row("C and C++", report))

    def test_a_synchronized_copy_is_no_finding(self) -> None:
        self.copy("tools/rows.py", PY_BODY)
        self.synced["beta"] = {"tools/rows.py"}
        report = self.report()
        self.assertEqual(["1", "0", "0"], self.row("Python", report))
        self.assertIn("| beta | 1 | 0 | 0 | 0 | 0 | 0 |", report)

    def test_a_file_that_a_tool_wrote_is_left_out_and_counted(self) -> None:
        for rel in ("windows/runner/utils.cpp", "linux/my_application.cc", "example/linux/runner/my_application.cc"):
            self.copy(rel, CPP_BODY)
        self.copy("src/plugins.cc", "//\n//  Generated file. Do not edit.\n//\n" + CPP_BODY)
        self.copy("linux/runtime_paths.cc", CPP_BODY)
        report = self.report()
        self.assertEqual(["2", "8", "1"], self.row("C and C++", report))
        self.assertIn("alpha/linux/runtime_paths.cc:1", report)

    def test_a_private_repository_is_read_for_scripts_only(self) -> None:
        self.copy("tools/rows.py", PY_BODY)
        self.copy("scripts/rows.sh", BASH_BODY)
        self.private = "beta"
        report = self.report()
        self.assertEqual(["1", "0", "0"], self.row("Python", report))
        self.assertIn("| beta | 0 | 1 | - | - | - | - |", report)
        self.assertNotIn("beta/tools/rows.py", report)
        self.assertIn("beta/scripts/rows.sh:1", report)

    def test_a_python_file_that_does_not_parse_leaves_the_report_whole(self) -> None:
        self.copy("tools/rows.py", PY_BODY)
        _write(self.roots["alpha"], "tools/broken.py", "def broken(:\n")
        self.assertEqual(["3", "0", "1"], self.row("Python", self.report()))


if __name__ == "__main__":
    unittest.main()
