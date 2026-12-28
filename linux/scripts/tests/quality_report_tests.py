"""quality-report grades fixture checkouts; it does not prove the scanners' own counts or GitHub lookups."""

from __future__ import annotations

import contextlib
import io
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
import unittest.mock
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SCRIPTS))

import quality_report
import quality_report_compare as compare
import quality_report_github as github
from quality_report_model import CODE, HIGHER, LOWER, Item, Metric
from quality_report_text import row_pattern

GIT_ENV = {"GIT_AUTHOR_NAME": "fixture", "GIT_AUTHOR_EMAIL": "fixture@example.invalid",
           "GIT_COMMITTER_NAME": "fixture", "GIT_COMMITTER_EMAIL": "fixture@example.invalid"}
BLOCK = """stage_payload() {
  local source="$1" target="$2" mode="$3"
  if [ ! -d "$source" ]; then
    printf 'missing payload %s\\n' "$source" >&2
    return 1
  fi
  mkdir -p "$target" || return 1
  find "$source" -type f -name '*.bin' -print0 | sort -z | xargs -0 -r cp -t "$target"
  case "$mode" in
    strict) sha256sum "$target"/*.bin > "$target/SHA256SUMS" ;;
    loose) : ;;
  esac
  printf 'staged %s into %s for %s\\n' "$source" "$target" "$mode"
}
"""
# Split so this suite is not itself a suppression site.
MARKER = "# shell" + "check disable=SC2034"
JUNIT = ('<?xml version="1.0"?>\n<testsuite>\n  <testcase classname="a" name="one"/>\n'
         '  <testcase classname="a" name="two">\n    <skipped/>\n  </testcase>\n</testsuite>\n')


def git(cwd: Path, *args: str) -> None:
    """One fixture git command; a failure fails the fixture."""
    subprocess.run(["git", "-c", "commit.gpgsign=false", *args], cwd=cwd, check=True,
                   capture_output=True, env={**os.environ, **GIT_ENV})


def repo(base: Path, name: str, files: dict[str, str]) -> Path:
    """A committed fixture checkout."""
    root = base / name
    for rel, body in {".gitignore": "logs/\n", **files}.items():
        (root / rel).parent.mkdir(parents=True, exist_ok=True)
        (root / rel).write_text(body, encoding="utf-8")
    git(root.parent, "init", "-q", str(root))
    git(root, "add", "-A")
    git(root, "commit", "-qm", "fixture")
    return root


def run(root: Path, hub: Path, *extra: str) -> tuple[int, str]:
    """quality_report.main in-process; (exit status, stdout)."""
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        rc = quality_report.main(["--root", str(root), "--hub", str(hub), "--offline", *extra])
    return rc, out.getvalue()


def probe(root: Path, hub: Path, name: str = "ci-artifacts") -> tuple[int, str, str]:
    """A capability query in-process; (exit status, stdout, stderr)."""
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        rc = quality_report.main(["--root", str(root), "--hub", str(hub), "--offline",
                                  "--print-capability", name])
    return rc, out.getvalue(), err.getvalue()


def metric(name: str, value: float, better: str = LOWER,
           members: list[str] | None = None) -> Metric:
    return Metric(name, value, "n", better, CODE, "fixture", members=members)


def record(*metrics: Metric) -> dict[str, dict[str, object]]:
    return {m.name: m.record() for m in metrics}


class Grading(unittest.TestCase):
    def test_rise_regresses(self) -> None:
        result = compare.grade([metric("dupes", 5)], record(metric("dupes", 3)))
        self.assertEqual(result.regressed, [("dupes", "3", "5")])
        self.assertEqual(result.verdict([metric("dupes", 5)]), "regressed")

    def test_fall_improves(self) -> None:
        result = compare.grade([metric("dupes", 3)], record(metric("dupes", 5)))
        self.assertEqual((result.regressed, result.improved), ([], [("dupes", "5", "3")]))

    def test_higher_is_better_falls(self) -> None:
        result = compare.grade([metric("cov", 70.5, HIGHER)], record(metric("cov", 80.0, HIGHER)))
        self.assertEqual(result.regressed, [("cov", "80", "70.5")])

    def test_same_count_set_swap_regresses(self) -> None:
        result = compare.grade([metric("s", 2, members=["a|x|0", "c|x|0"])],
                               record(metric("s", 2, members=["a|x|0", "b|x|0"])))
        self.assertEqual(result.regressed, [("s", "2", "2")])
        self.assertEqual(result.new_members, {"s": ["c|x|0"]})

    def test_failed_collector_is_incomplete(self) -> None:
        broken = Metric("ps", None, "n", LOWER, CODE, "fixture", status="failed", reason="x")
        self.assertEqual(compare.Grade().verdict([broken]), "incomplete")

    def test_empty_queue_says_so(self) -> None:
        text = compare.queue([metric("dupes", 0), metric("cov", 50, HIGHER)], "fixture")
        self.assertIn("No nonzero lower-is-better code metric.", text)

    def test_queue_lists_worst_first(self) -> None:
        busy = metric("dupes", 2)
        busy.items = [Item("a.sh", 3, 1, "small"), Item("b.sh", 9, 7, "large")]
        text = compare.queue([busy], "fixture")
        self.assertLess(text.index("- b.sh:9 large"), text.index("- a.sh:3 small"))


class NamedPatterns(unittest.TestCase):
    def test_a_throwing_filesystem_call_is_found_in_every_form(self) -> None:
        for line in ("std::filesystem::create_directories(dir);", "if (fs::exists(path)) {",
                     "std::filesystem::recursive_directory_iterator it(root);",
                     "for (const auto &entry : std::filesystem::directory_iterator(root)) {",
                     "auto cwd = std::filesystem::current_path();",
                     "auto when = std::filesystem::last_write_time(path);"):
            with self.subTest(line):
                self.assertRegex(line, row_pattern({"use": "cxx-throwing-filesystem"}))

    def test_a_filesystem_call_with_an_error_code_passes(self) -> None:
        for line in ("std::filesystem::create_directories(dir, ec);",
                     "std::filesystem::directory_iterator it(root, ec);",
                     "auto cwd = std::filesystem::current_path(ec);",
                     "const std::filesystem::directory_iterator end;", "vfs::exists(path);"):
            with self.subTest(line):
                self.assertIsNone(re.search(row_pattern({"use": "cxx-throwing-filesystem"}), line))

    def test_a_row_takes_one_regex_or_one_known_rule(self) -> None:
        self.assertEqual(row_pattern({"pattern": "x"}), "x")
        refused: list[dict[str, object]] = [{}, {"pattern": "x", "use": "cxx-throwing-filesystem"},
                                            {"use": "cxx-throwing-filesytem"}]
        for row in refused:
            with self.subTest(row), self.assertRaises(ValueError):
                row_pattern(row)


class Capabilities(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp(prefix="quality-capability-"))
        self.hub = repo(self.tmp, "hub", {"tools/hub.sh": "hub_only() {\n  echo hub\n}\n"})

    def tearDown(self) -> None:
        shutil.rmtree(self.tmp, ignore_errors=True)

    def assertProbe(self, root: Path, status: int, out: str, name: str = "ci-artifacts") -> str:
        rc, stdout, stderr = probe(root, self.hub, name)
        self.assertEqual((rc, stdout), (status, out), stderr)
        self.assertFalse((root / "logs").exists(), "a capability query must not create report output")
        return stderr

    def test_ci_artifacts_uses_only_remote_artifact_rows(self) -> None:
        missing = repo(self.tmp, "missing", {"tools/a.sh": "a() {\n  :\n}\n"})
        self.assertProbe(missing, 1, "false\n")

        local = repo(self.tmp, "local", {"quality-report.toml": '''[[output]]
name = "benchmark"
path = "out/bench.json"
artifact = "bench-history"

[[artifact]]
name = "local"
kind = "junit"
path = "out/local.xml"

[perf]
baseline = "baseline.json"

[[metric]]
name = "pattern"
kind = "pattern"
path = "*.py"
pattern = "x"
'''})
        self.assertProbe(local, 1, "false\n")

        remote = repo(self.tmp, "remote", {"quality-report.toml": '''[[artifact]]
name = "remote"
kind = "junit"
path = "out/remote.xml"
artifact = "test-reports-*"
'''})
        self.assertProbe(remote, 0, "true\n")

    def test_capability_rejects_bad_configuration_and_unknown_names(self) -> None:
        malformed = repo(self.tmp, "malformed", {"quality-report.toml": "[artifact\n"})
        self.assertIn("malformed", self.assertProbe(malformed, 2, ""))

        schema = repo(self.tmp, "schema", {"quality-report.toml": "schema_version = 2\n"})
        self.assertIn("schema_version", self.assertProbe(schema, 2, ""))

        row = repo(self.tmp, "row", {"quality-report.toml": '[[artifact]]\nname = "broken"\n'})
        self.assertIn("needs a path", self.assertProbe(row, 2, ""))

        unknown = repo(self.tmp, "unknown", {"tools/a.sh": "a() {\n  :\n}\n"})
        self.assertIn("unknown capability", self.assertProbe(unknown, 2, "", "other"))

    def test_capability_rejects_wrong_typed_artifact_fields(self) -> None:
        for field in ("artifact", "workflow"):
            with self.subTest(field=field):
                root = repo(self.tmp, f"wrong-{field}", {"quality-report.toml":
                    '[[artifact]]\nname = "broken"\nkind = "junit"\npath = "out.xml"\n'
                    f'{field} = 1\n'})
                self.assertIn(field, self.assertProbe(root, 2, ""))

    def test_capability_rejects_missing_non_string_and_unknown_kinds(self) -> None:
        declarations = (("missing", ""), ("non-string", "kind = 1\n"),
                        ("unknown", 'kind = "bogus"\n'))
        for label, declaration in declarations:
            with self.subTest(kind=label):
                root = repo(self.tmp, f"kind-{label}", {"quality-report.toml":
                    '[[artifact]]\nname = "broken"\npath = "out.xml"\n'
                    f'{declaration}artifact = "reports"\n'})
                self.assertIn("kind", self.assertProbe(root, 2, ""))

    def test_capability_rejects_non_integer_schema_versions(self) -> None:
        for label, value in (("boolean", "true"), ("float", "1.0")):
            with self.subTest(schema=label):
                root = repo(self.tmp, f"schema-{label}",
                            {"quality-report.toml": f"schema_version = {value}\n"})
                self.assertIn("schema_version", self.assertProbe(root, 2, ""))

    def test_capability_rejects_invalid_utf8_without_a_traceback(self) -> None:
        root = repo(self.tmp, "invalid-utf8", {"quality-report.toml": "schema_version = 1\n"})
        (root / "quality-report.toml").write_bytes(b"\xff\xfe\x00")
        stderr = self.assertProbe(root, 2, "")
        self.assertIn("malformed", stderr)
        self.assertNotIn("Traceback", stderr)

    def test_capability_rejects_toml_parser_resource_errors(self) -> None:
        cases = (
            ("huge-integer", "schema_version = " + "9" * 5000 + "\n"),
            ("deep-inline-table", "a = " + "{a=" * 600 + "0" + "}" * 600 + "\n"),
        )
        for label, text in cases:
            with self.subTest(parser=label):
                root = repo(self.tmp, label, {"quality-report.toml": text})
                stderr = self.assertProbe(root, 2, "")
                self.assertIn("malformed", stderr)
                self.assertNotIn("Traceback", stderr)

    def test_capability_rejects_invalid_reader_options(self) -> None:
        cases = (
            ("coverage-format", "format", 'kind = "coverage"\nformat = "bogus"\n'),
            ("coverage-format-type", "format", 'kind = "coverage"\nformat = 1\n'),
            ("mutation-selected", "selected", 'kind = "mutation"\nselected = "["\n'),
            ("mutation-caught", "caught", 'kind = "mutation"\ncaught = "["\n'),
            ("count-pattern", "pattern", 'kind = "count"\npattern = "["\n'),
            ("count-overflow", "pattern", 'kind = "count"\npattern = "a{4294967296}"\n'),
            ("count-recursion", "pattern", 'kind = "count"\npattern = "' + "(" * 2000 + "a" + ")" * 2000 + '"\n'),
            ("count-location", "location", 'kind = "count"\nlocation = "["\n'),
            ("count-pattern-type", "pattern", 'kind = "count"\npattern = 1\n'),
            ("count-unit-type", "unit", 'kind = "count"\nunit = 1\n'),
        )
        for label, key, declaration in cases:
            with self.subTest(option=label):
                root = repo(self.tmp, label, {"quality-report.toml":
                    '[[artifact]]\nname = "broken"\npath = "out.xml"\nartifact = "reports"\n'
                    f'{declaration}'})
                self.assertIn(key, self.assertProbe(root, 2, ""))

    def test_capability_rejects_blank_identity_fields(self) -> None:
        cases = (
            ("artifact-empty", "artifact", 'name = "broken"\nkind = "junit"\npath = "out.xml"\nartifact = ""\n'),
            ("artifact-blank", "artifact", 'name = "broken"\nkind = "junit"\npath = "out.xml"\nartifact = "   "\n'),
            ("workflow-empty", "workflow", 'name = "broken"\nkind = "junit"\npath = "out.xml"\nartifact = "reports"\nworkflow = ""\n'),
            ("name-empty", "name", 'name = ""\nkind = "junit"\npath = "out.xml"\nartifact = "reports"\n'),
            ("path-empty", "path", 'name = "broken"\nkind = "junit"\npath = ""\nartifact = "reports"\n'),
        )
        for label, key, fields in cases:
            with self.subTest(field=label):
                root = repo(self.tmp, label, {"quality-report.toml": f'[[artifact]]\n{fields}'})
                self.assertIn(key, self.assertProbe(root, 2, ""))


class Checkouts(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp(prefix="quality-report-"))
        # uv drops its lock files in TMPDIR, which the suite runner reports as leftovers.
        (self.tmp / "tmp").mkdir()
        self.addCleanup(os.environ.__setitem__, "TMPDIR", os.environ.get("TMPDIR", tempfile.gettempdir()))
        os.environ["TMPDIR"] = str(self.tmp / "tmp")
        self.hub = repo(self.tmp, "hub", {"tools/hub.sh": "hub_only() {\n  echo hub\n}\n"})

    def tearDown(self) -> None:
        shutil.rmtree(self.tmp, ignore_errors=True)

    def measured(self, root: Path) -> dict[str, dict[str, object]]:
        doc = json.loads((root / "logs/code-quality/measurements.json").read_text())
        return doc["metrics"]

    def test_invalid_reader_options_are_incomplete_before_lookup(self) -> None:
        coverage = repo(self.tmp, "invalid-coverage", {"quality-report.toml":
            '[[artifact]]\nname = "broken"\nkind = "coverage"\npath = "missing.xml"\n'
            'artifact = "reports"\nformat = "bogus"\n'})
        rc, out = run(coverage, self.hub)
        self.assertEqual(rc, 2, out)
        self.assertIn("verdict=incomplete", out)
        self.assertIn("unknown coverage format", out)

        count = repo(self.tmp, "invalid-count", {
            "quality-report.toml":
                '[[artifact]]\nname = "broken"\nkind = "count"\npath = "out.txt"\n'
                'artifact = "reports"\npattern = "["\n',
            "out.txt": "x\n"})
        rc, out = run(count, self.hub)
        self.assertEqual(rc, 2, out)
        self.assertIn("verdict=incomplete", out)
        self.assertIn("invalid pattern regex", out)
        self.assertNotIn("Traceback", out)

    def test_added_duplicate_regresses_and_queues(self) -> None:
        root = repo(self.tmp, "c", {"tools/a.sh": BLOCK})
        rc, _out = run(root, self.hub)
        self.assertEqual(rc, 0)
        shutil.copy(root / "logs/code-quality/measurements.json", self.tmp / "before.json")
        (root / "tools/b.sh").write_text(BLOCK.replace("stage_payload", "copy_payload"))
        git(root, "add", "-A")
        rc, out = run(root, self.hub, "--compare", str(self.tmp / "before.json"))
        self.assertEqual(rc, 1, out)
        self.assertIn("quality-report: verdict=regressed regressed=1", out)
        self.assertIn("REGRESSED duplicated_blocks 0 -> 1", out)
        self.assertRegex((root / "logs/code-quality/queue.md").read_text(), r"- tools/[ab]\.sh:1 ")

    def test_oversized_rust_function_regresses_and_dart_test_main_does_not(self) -> None:
        body = "".join(f"    let v{i} = {i};\n" for i in range(79))
        test_main = "void main() {\n" + "".join(f"  test('t{i}', () {{}});\n" for i in range(85)) + "}\n"
        root = repo(self.tmp, "c", {"src/lib.rs": "fn small() {\n}\n", "test/a_test.dart": test_main})
        rc, out = run(root, self.hub)
        self.assertEqual(rc, 0, out)
        self.assertEqual(self.measured(root)["functions_over_80_lines_extra_languages"]["value"], 0)
        shutil.copy(root / "logs/code-quality/measurements.json", self.tmp / "before.json")
        (root / "src/lib.rs").write_text("fn small() {\n}\nfn big() {\n" + body + "}\n")
        git(root, "add", "-A")
        rc, out = run(root, self.hub, "--compare", str(self.tmp / "before.json"))
        self.assertEqual(rc, 1, out)
        self.assertIn("REGRESSED functions_over_80_lines_extra_languages 0 -> 1", out)

    def test_moved_set_member_holds(self) -> None:
        root = repo(self.tmp, "c", {"tools/s.sh": f"#!/usr/bin/env bash\n{MARKER}\nx=1\n"})
        run(root, self.hub)
        shutil.copy(root / "logs/code-quality/measurements.json", self.tmp / "before.json")
        (root / "tools/s.sh").write_text(f"#!/usr/bin/env bash\n\n\n{MARKER}\nx=1\n")
        rc, out = run(root, self.hub, "--compare", str(self.tmp / "before.json"))
        self.assertEqual(rc, 0, out)
        self.assertNotIn("REGRESSED", out)
        (root / "tools/s.sh").write_text(f"#!/usr/bin/env bash\n{MARKER} SC2154\nx=1\n")
        rc, out = run(root, self.hub, "--compare", str(self.tmp / "before.json"))
        self.assertIn("REGRESSED suppressions.shellcheck_disable 1 -> 1", out)

    def test_missing_tree_collector_is_incomplete(self) -> None:
        root = repo(self.tmp, "c", {"tools/x.ps1": "#requires -Version 7.0\nWrite-Output 1\n"})
        bare = self.tmp / "bin"
        bare.mkdir()
        for tool in ("git", "uv"):
            if shutil.which(tool):
                (bare / tool).symlink_to(shutil.which(tool) or "")
        old = os.environ["PATH"]
        os.environ["PATH"] = str(bare)
        try:
            rc, out = run(root, self.hub)
        finally:
            os.environ["PATH"] = old
        self.assertEqual(rc, 2, out)
        self.assertIn("quality-report: verdict=incomplete", out)
        self.assertIn("not-collected: powershell_complexity_findings (pwsh is not on PATH)", out)

    def test_absent_artifact_is_not_collected(self) -> None:
        toml = ('[[artifact]]\nname = "unit"\nkind = "junit"\npath = "out/junit.xml"\n'
                'artifact = "test-reports-*"\n\n'
                '[[artifact]]\nname = "local"\nkind = "junit"\npath = "out/local.xml"\n')
        root = repo(self.tmp, "c", {"quality-report.toml": toml})
        rc, out = run(root, self.hub)
        self.assertEqual(rc, 0, out)
        self.assertIn("not-collected: tests_skipped.unit (", out)
        self.assertIn("not-collected: tests_skipped.local (no file matches out/local.xml)", out)
        self.assertIsNone(self.measured(root)["tests_skipped.unit"]["value"])
        self.assertIsNone(self.measured(root)["tests_passed.local"]["value"])
        (root / "out").mkdir()
        (root / "out/junit.xml").write_text(JUNIT)
        rc, out = run(root, self.hub)
        metrics = self.measured(root)
        self.assertEqual((metrics["tests_passed.unit"]["value"],
                          metrics["tests_skipped.unit"]["value"]), (1, 1))
        self.assertIn("- out/junit.xml:4 a.two", (root / "logs/code-quality/queue.md").read_text())

    def test_only_code_and_comments_count_as_suppressions(self) -> None:
        allow, noqa, lint, ignore = "#[al" + "low(", "# no" + "qa", "NO" + "LINT", "// " + "ignore:"
        files = {
            "src/lib.rs": (f'const RAW: &str = r#"{allow}unsafe_code)]"#;\n'
                           f'const PLAIN: &str = "{allow}unsafe_code)]";\n'
                           f"// {allow}x)]\n/* {allow}y)] */\n{allow}dead_code)]\nfn unused() {{}}\n"),
            "tools/a.py": f'x = "{noqa}"\ny = """\n{noqa}\n"""\nz = 1  {noqa}: E501\n',
            "tools/s.sh": f"#!/usr/bin/env bash\necho '{MARKER}'\n{MARKER}\nx=1\n",
            "fixtures/m.json": f'{{"text": "{allow}unsafe_code)]"}}\n',
            "lib/a.dart": f"final s = '{ignore} x';\n{ignore} unused_local\nvar t = 1;\n",
            "src/a.cc": f'const char* s = "{lint}";\nint x = 1;  // {lint}\n',
        }
        root = repo(self.tmp, "c", files)
        rc, out = run(root, self.hub)
        self.assertEqual(rc, 0, out)
        metrics = self.measured(root)
        counts = {slug: metrics[f"suppressions.{slug}"]["value"]
                  for slug in ("rust_allow", "no_qa", "shellcheck_disable", "dart_ignore", "no_lint")}
        self.assertEqual(counts, dict.fromkeys(counts, 1))
        rust, noqa = (metrics[f"suppressions.{slug}"]["members"] for slug in ("rust_allow", "no_qa"))
        self.assertIsInstance(rust, list)
        self.assertIsInstance(noqa, list)
        assert isinstance(rust, list) and isinstance(noqa, list)
        self.assertIn("dead_code", " ".join(map(str, rust)))
        self.assertIn("E501", " ".join(map(str, noqa)))

    def test_a_named_rule_is_counted_like_a_regex(self) -> None:
        call = "std::filesystem::create_directories(dir"
        root = repo(self.tmp, "c", {"Src/engine/load.cpp": f"{call});\n{call}, ec);\n", "quality-report.toml":
                                    '[[metric]]\nname = "throwing"\nkind = "pattern"\nuse = "cxx-throwing-filesystem"\n'})
        run(root, self.hub)
        found = self.measured(root)["throwing"]
        self.assertEqual((found["value"], found["members"]), (1, [f"Src/engine/load.cpp|{call});|0"]))
        self.assertIn(row_pattern({"use": "cxx-throwing-filesystem"}), str(found["source"]))

    def test_agents_drift_is_measured_with_its_rows(self) -> None:
        files = {"AGENTS.md": "# AGENTS.md\n", "l.txt": "", "d/p.md": "# page\n",
                 "quality-report.toml": '[docs]\nbuild_list = "l.txt"\nsource = "d"\n'}
        root = repo(self.tmp, "c", files)
        rc, out = run(root, self.hub)
        self.assertEqual(rc, 0, out)
        self.assertEqual(self.measured(root)["agents_drift_findings"]["value"], 2)
        self.assertIn("- l.txt:1 the docs build list leaves out d/p.md", (root / "logs/code-quality/queue.md").read_text())

    def test_agents_drift_without_agents_md_is_not_collected(self) -> None:
        root = repo(self.tmp, "c", {"tools/a.sh": "a() {\n  :\n}\n"})
        rc, out = run(root, self.hub)
        self.assertEqual(rc, 0, out)
        self.assertIn("not-collected: agents_drift_findings (no AGENTS.md)", out)

    def test_agents_drift_without_a_docs_table_is_not_collected(self) -> None:
        root = repo(self.tmp, "c", {"AGENTS.md": "# AGENTS.md\n", "tools/a.sh": "a() {\n  :\n}\n"})
        rc, out = run(root, self.hub)
        self.assertEqual(rc, 0, out)
        self.assertIn("not-collected: agents_drift_findings (no [docs] build_list and source)", out)

    def test_malformed_compare_is_incomplete(self) -> None:
        root = repo(self.tmp, "c", {"tools/a.sh": "a() {\n  :\n}\n"})
        (self.tmp / "bad.json").write_text("{not json")
        rc, out = run(root, self.hub, "--compare", str(self.tmp / "bad.json"))
        self.assertEqual(rc, 2, out)
        self.assertIn("quality-report: verdict=incomplete", out)
        self.assertEqual(out.count("quality-report: verdict="), 1)

    def test_record_carries_every_field(self) -> None:
        root = repo(self.tmp, "c", {"tools/a.sh": "a() {\n  :\n}\n"})
        run(root, self.hub)
        doc = json.loads((root / "logs/code-quality/measurements.json").read_text())
        self.assertTrue({"schema_version", "repo", "sha", "tools", "metrics"} <= set(doc))
        row = doc["metrics"]["duplicated_blocks"]
        self.assertEqual({k: row[k] for k in ("value", "unit", "better", "class")},
                         {"value": 0, "unit": "pairs", "better": "lower", "class": "code"})
        self.assertIn("verify_code_dupes.py", row["source"])
        self.assertIn("No nonzero", (root / "logs/code-quality/queue.md").read_text())


class Download(unittest.TestCase):
    """`gh run download` replaced by a fake that refuses as often as told; the pause is recorded, not slept."""

    def fetch(self, refusals: int, tries: int = github.DOWNLOAD_TRIES) -> tuple[list[list[str]], list[float], Exception | None]:
        calls: list[list[str]] = []
        slept: list[float] = []

        def gh_run(argv: list[str], **_: object) -> subprocess.CompletedProcess[str]:
            calls.append(argv)
            Path(argv[argv.index("-D") + 1], "measurements.json").write_text("{}")
            refused = len(calls) <= refusals
            return subprocess.CompletedProcess(argv, 1 if refused else 0, "", "HTTP 503: refused" if refused else "")

        with tempfile.TemporaryDirectory() as tmp, \
                unittest.mock.patch.object(github, "_gh", lambda: "gh"), \
                unittest.mock.patch.object(github.subprocess, "run", gh_run), \
                unittest.mock.patch.object(github.time, "sleep", slept.append):
            dest = os.path.join(tmp, "previous")
            try:
                github.download("o/r", 42, "code-quality-measurements", dest, tries=tries)
            except github.Broken as exc:
                self.assertFalse(os.path.exists(dest), "a refused download leaves no partial directory")
                return calls, slept, exc
            self.assertTrue(os.path.isfile(os.path.join(dest, "measurements.json")))
            return calls, slept, None

    def test_a_download_refused_once_is_tried_again_after_the_pause(self) -> None:
        calls, slept, failed = self.fetch(1)
        self.assertIsNone(failed)
        self.assertEqual(len(calls), 2)
        self.assertEqual(slept, [github.DOWNLOAD_PAUSE_S])

    def test_a_download_refused_every_time_is_broken_after_three_tries(self) -> None:
        calls, slept, failed = self.fetch(99)
        self.assertEqual(len(calls), github.DOWNLOAD_TRIES)
        self.assertEqual(github.DOWNLOAD_TRIES, 3)
        self.assertEqual(slept, [github.DOWNLOAD_PAUSE_S] * 2, "the pause comes between tries only")
        self.assertIn("HTTP 503: refused", str(failed))
        self.assertIn("gh run download 42 -n code-quality-measurements", str(failed))

    def test_a_caller_with_its_own_loop_asks_once(self) -> None:
        calls, slept, failed = self.fetch(99, tries=1)
        self.assertEqual((len(calls), slept), (1, []))
        self.assertIsNotNone(failed)


class PreviousDevelop(unittest.TestCase):
    """The baseline lookup against a fake API: only a green run of the repository's own develop counts."""

    def test_the_baseline_is_this_repositorys_newest_green_develop_run(self) -> None:
        def row(run: int, branch: str, head: int = 1, expired: bool = False) -> dict[str, object]:
            return {"created_at": f"2026-12-{run:02}T00:00:00Z", "expired": expired, "workflow_run": {
                "id": run, "head_branch": branch, "head_sha": "a" * 40, "repository_id": 1, "head_repository_id": head}}
        rows = [row(9, "develop"), row(10, "develop"), row(11, "develop"), row(12, "develop", expired=True),
                row(13, "feature"), row(14, "develop", head=2), row(15, "develop")]

        def api(path: str) -> dict[str, object]:
            # Run 11 failed; a verdict that is red there is no yardstick here.
            return {"artifacts": rows} if "artifacts?" in path else {"conclusion": "failure" if path.endswith("/11") else "success"}

        def download(_slug: str, run_id: int, _name: str, dest: str) -> None:
            os.makedirs(dest)
            Path(dest, "measurements.json").write_text(str(run_id))
        with tempfile.TemporaryDirectory() as tmp, unittest.mock.patch.object(github, "api", api), \
                unittest.mock.patch.object(github, "download", download), \
                unittest.mock.patch.dict(os.environ, {"GITHUB_RUN_ID": "15"}):
            path, where = github.previous_develop("o/r", tmp)
            self.assertEqual(Path(path).read_text(), "10", "14 is a fork's develop, 15 is this run")
        self.assertEqual(where, "run 10 at " + "a" * 12)


if __name__ == "__main__":
    unittest.main()
