"""The table of who uses whom: what counts as a use, and that nothing outside the page's own list is named."""

from __future__ import annotations

import contextlib
import io
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "docs/scripts"))
import family_uses

URL = "https://github.com/Kataglyphis/"
PAGE = f"""# Family

| Repository | What it is |
| --- | --- |
| [OxidANT]({URL}OxidANT) | core |
| [ModelANT]({URL}ModelANT) | models |
| [OrchestrANT]({URL}OrchestrANT) | lab |

{family_uses.START}
{family_uses.END}

After.
"""
HEAD = ["| Repository | Submodule of | Release files fetched by |", "| --- | --- | --- |"]


class FamilyUsesTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        base = Path(self.temp.name)
        self.roots = {name: base / name for name in ("OxidANT", "ModelANT", "OrchestrANT")}
        for root in self.roots.values():
            root.mkdir()
            subprocess.run(["git", "-C", str(root), "init", "-q"], check=True)
        self.hub = base / "hub"
        self.put(self.hub, family_uses.PAGE, PAGE)

    def tearDown(self) -> None:
        self.temp.cleanup()

    def put(self, root: Path, rel: str, text: str) -> None:
        path = root / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")
        if (root / ".git").exists():
            subprocess.run(["git", "-C", str(root), "add", "-A"], check=True, capture_output=True)

    def mount(self, name: str, *repos: str) -> None:
        self.put(self.roots[name], ".gitmodules", "".join(
            f'[submodule "{repo}"]\n\tpath = third_party/{repo}\n\turl = {URL}{repo}\n' for repo in repos))

    def rows(self) -> list[str]:
        page = family_uses.refreshed(PAGE, self.roots)
        block = page.split(family_uses.START)[1].split(family_uses.END)[0].strip().splitlines()
        self.assertEqual(HEAD, block[:2])
        return block[2:]

    def test_submodules_and_locked_releases_are_uses(self) -> None:
        self.mount("OrchestrANT", "OxidANT.git", "someone-else")
        self.mount("OxidANT", "ModelANT")
        for name in ("OrchestrANT", "OxidANT"):
            self.put(self.roots[name], "resources/models.lock", f"0123  a.onnx  {URL}ModelANT/releases/download/a-v1/a.onnx\n")
        self.assertEqual(["| OxidANT | OrchestrANT | none |", "| ModelANT | OxidANT | OrchestrANT, OxidANT |",
                          "| OrchestrANT | none | none |"], self.rows())

    def test_a_mention_is_no_use(self) -> None:
        release = f"{URL}ModelANT/releases/download/a-v1/a.onnx\n"
        self.put(self.roots["OxidANT"], "README.md", release)
        self.put(self.roots["OxidANT"], "third_party/other/models.lock", release)
        self.put(self.roots["OxidANT"], "models.lock", f"# built by {URL}ModelANT\n")
        self.put(self.roots["ModelANT"], "prior.lock", release)
        self.assertEqual({"none"}, {cell for row in self.rows() for cell in row.split(" | ")[1:2]})
        self.assertIn("| ModelANT | none | none |", self.rows())

    def test_a_repository_outside_the_list_is_never_named(self) -> None:
        self.roots["hidden"] = self.roots["OxidANT"].with_name("hidden")
        self.roots["hidden"].mkdir()
        self.mount("hidden", "OxidANT")
        self.assertEqual("| OxidANT | none | none |", self.rows()[0])

    def test_a_missing_checkout_is_refused(self) -> None:
        del self.roots["ModelANT"]
        self.assertEqual([f"{family_uses.PAGE} lists ModelANT, but there is no checkout to read"],
                         family_uses.failures(self.roots, self.hub))

    def test_a_page_without_the_markers_is_refused(self) -> None:
        self.put(self.hub, family_uses.PAGE, PAGE.replace(family_uses.END, ""))
        self.assertIn("has no block between", family_uses.failures(self.roots, self.hub)[0])

    def test_the_command_writes_what_it_checks(self) -> None:
        self.mount("OrchestrANT", "OxidANT")
        argv = ["family_uses.py", *(arg for name, root in self.roots.items() for arg in ("--checkout", f"{name}={root}"))]

        def run(*more: str) -> tuple[int, str]:
            with (mock.patch.object(family_uses, "HUB_ROOT", self.hub), mock.patch.object(sys, "argv", [*argv, *more]),
                  contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()) as err):
                return family_uses.main(), err.getvalue()

        rc, err = run()
        self.assertEqual(1, rc)
        self.assertIn("| OxidANT | OrchestrANT | none |", err)
        self.assertEqual((0, ""), run("--write"))
        self.assertEqual((0, ""), run())
        page = (self.hub / family_uses.PAGE).read_text(encoding="utf-8")
        self.assertTrue(page.startswith("# Family\n") and page.endswith("\nAfter.\n"), page)
        self.assertNotIn(b"\r", (self.hub / family_uses.PAGE).read_bytes(), "Windows line ends")


if __name__ == "__main__":
    unittest.main()
