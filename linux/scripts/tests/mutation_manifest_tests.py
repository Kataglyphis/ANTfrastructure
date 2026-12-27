"""The fragment manifest's loader, writer and push selection on throwaway trees; not covered: a merge of two fragment edits, which test-merge-append-only.sh owns."""

from __future__ import annotations

import importlib
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HUB = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(HUB / "docs/scripts"))
M = importlib.import_module("mutation_manifest")
SCOPE = importlib.import_module("mutation_scope")


def recipe(rid: str, target: str) -> dict[str, str]:
    return {"id": rid, "target": target, "find": "a", "replace": "b", "test": "true", "why": "fixture"}


class ManifestTests(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory(prefix="ant-manifest-")
        self.addCleanup(tmp.cleanup)
        self.tree = Path(tmp.name)
        self.scripts = self.tree / "docs" / "scripts"
        self.frag = self.scripts / "mutations.d"
        self.legacy = self.scripts / "mutations.json"

    def put(self, name: str, rows: list[dict[str, str]]) -> None:
        self.frag.mkdir(parents=True, exist_ok=True)
        (self.frag / name).write_text(json.dumps(rows), encoding="utf-8")

    def refused(self, needle: str) -> None:
        with self.assertRaises(SystemExit) as caught:
            M.load(str(self.frag))
        self.assertIn(needle, str(caught.exception))

    def git(self, *args: str) -> str:
        env = dict(os.environ, GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@t", GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@t")
        return subprocess.run(["git", "-C", str(self.tree), *args], check=True, capture_output=True, text=True, env=env).stdout

    def split_repo(self, legacy: list[dict[str, str]]) -> None:
        """A repo whose first commit holds the old single file and whose second holds the same recipes as fragments."""
        self.git("init", "-q", "-b", "develop")
        self.scripts.mkdir(parents=True)
        self.legacy.write_text(json.dumps(legacy))
        self.git("add", "-A")
        self.git("commit", "-qm", "legacy")
        self.git("branch", "base")
        self.git("rm", "-q", str(self.legacy))
        M.save(str(self.frag), legacy)
        self.git("add", "-A")
        self.git("commit", "-qm", "split")

    def test_fragments_load_in_name_order_each_in_its_own_order(self) -> None:
        self.put("b.sh.json", [recipe("x.b1", "b.sh"), recipe("x.b2", "b.sh")])
        self.put("a__c.sh.json", [recipe("x.a", "a/c.sh")])
        self.assertEqual([e["id"] for e in M.load(str(self.frag))], ["x.a", "x.b1", "x.b2"])

    def test_a_recipe_in_another_targets_fragment_is_refused(self) -> None:
        self.put("a.sh.json", [recipe("x.a", "a.sh"), recipe("x.b", "b.sh")])
        self.refused("whose fragment is b.sh.json")

    def test_a_nested_target_needs_the_flattened_name(self) -> None:
        self.put("c.sh.json", [recipe("x.c", "a/c.sh")])
        self.refused("whose fragment is a__c.sh.json")

    def test_an_empty_fragment_is_refused(self) -> None:
        self.put("a.sh.json", [])
        self.refused("an empty fragment")

    def test_a_stray_file_is_refused_not_skipped(self) -> None:
        self.put("a.sh.json", [recipe("x.a", "a.sh")])
        (self.frag / "notes.txt").write_text("x")
        self.refused("not a fragment: notes.txt")

    def test_a_fragment_that_is_not_a_list_is_refused(self) -> None:
        self.frag.mkdir(parents=True)
        (self.frag / "a.sh.json").write_text(json.dumps(recipe("x.a", "a.sh")))
        self.refused("a mutation manifest is a JSON list")

    def test_a_duplicate_key_is_refused(self) -> None:
        self.frag.mkdir(parents=True)
        (self.frag / "a.sh.json").write_text('[{"id": "x.a", "id": "x.b", "target": "a.sh"}]')
        self.refused("duplicate key")

    def test_a_recipe_that_no_windows_host_can_start_is_refused(self) -> None:
        for word, rest in (("mkdir", " -p logs && pwsh -File x.ps1"), ("LC_ALL=", "C bash x.sh"), ("export", " A=b; bash x.sh")):
            with self.subTest(word):
                self.put("a.sh.json", [recipe("x.a", "a.sh"), {**recipe("x.b", "a.sh"), "test": word + rest}])
                self.refused(f"recipe x.b starts its test with {word!r}, which no Windows host can start")
        for test in ("env LC_ALL=C bash x.sh", "pwsh -File x.ps1 -Name a=b", "bash mkdir.sh"):
            self.put("a.sh.json", [{**recipe("x.a", "a.sh"), "test": test}])
            self.assertEqual(M.load(str(self.frag))[0]["test"], test)

    def test_an_older_revision_still_loads(self) -> None:
        old = [{**recipe("x.a", "a.sh"), "test": "mkdir -p logs && bash x.sh"}]
        self.split_repo(old)
        self.assertEqual(M.load_tree_at(str(self.tree), "HEAD"), old)

    def test_one_file_loads_as_a_consumer_manifest(self) -> None:
        one = self.tree / "quality.json"
        one.write_text(json.dumps([recipe("x.a", "deep/a.sh")]))
        self.assertEqual(M.load(str(one))[0]["id"], "x.a")

    def test_the_default_is_the_fragments_and_the_old_file_only_without_them(self) -> None:
        self.scripts.mkdir(parents=True)
        self.legacy.write_text("[]")
        self.assertEqual(M.default_manifest(str(self.scripts)), str(self.legacy))
        self.put("a.sh.json", [recipe("x.a", "a.sh")])
        with self.assertRaises(SystemExit) as caught:
            M.default_manifest(str(self.scripts))
        self.assertIn("both", str(caught.exception))
        self.legacy.rename(self.tree / "moved.json")
        self.assertEqual(M.default_manifest(str(self.scripts)), str(self.frag))

    def test_save_groups_by_target_and_drops_an_emptied_fragment(self) -> None:
        rows = [recipe("x.a", "a.sh"), recipe("x.c", "d/c.sh"), recipe("x.a2", "a.sh")]
        M.save(str(self.frag), rows)
        self.assertEqual(sorted(os.listdir(self.frag)), ["a.sh.json", "d__c.sh.json"])
        self.assertEqual([e["id"] for e in M.load(str(self.frag))], ["x.a", "x.a2", "x.c"])
        self.assertEqual((self.frag / "a.sh.json").read_text(), M.dump_text(rows[0::2]))
        M.save(str(self.frag), rows[:1])
        self.assertEqual(os.listdir(self.frag), ["a.sh.json"])

    def test_digest_follows_every_fragment(self) -> None:
        self.put("a.sh.json", [recipe("x.a", "a.sh")])
        self.put("b.sh.json", [recipe("x.b", "b.sh")])
        before = M.digest(str(self.frag))
        self.put("b.sh.json", [recipe("x.b", "b.sh"), recipe("x.b2", "b.sh")])
        self.assertNotEqual(before, M.digest(str(self.frag)))

    def test_a_revision_loads_without_a_checkout_in_either_form(self) -> None:
        legacy = [recipe("x.a", "a.sh"), recipe("x.b", "b/c.sh")]
        self.split_repo(legacy)
        self.assertEqual(M.load_tree_at(str(self.tree), "base"), legacy)
        self.assertEqual(M.load_tree_at(str(self.tree), "HEAD"), M.load(str(self.frag)))

    def test_a_push_selects_a_recipe_added_to_a_fragment_but_not_the_split_itself(self) -> None:
        legacy = [recipe("x.a", "a.sh"), recipe("x.b", "b.sh")]
        self.split_repo(legacy)
        rows = M.load(str(self.frag))
        split = SCOPE.push_scope(rows, ["base...HEAD"], str(self.tree), str(self.frag))
        self.assertEqual((split.entries, split.full_reason, split.unknown), ([], "", ""), "a fragment is the manifest, not an unknown path")
        self.git("branch", "-f", "base", "HEAD")
        M.save(str(self.frag), [*legacy, recipe("x.b2", "b.sh")])
        self.git("add", "-A")
        self.git("commit", "-qm", "new recipe")
        rows = M.load(str(self.frag))
        picked = SCOPE.push_scope(rows, ["base...HEAD"], str(self.tree), str(self.frag))
        self.assertEqual(([e["id"] for e in picked.entries], picked.full_reason, picked.unknown), (["x.b2"], "", ""))

    def test_the_real_manifest_loads_and_counts(self) -> None:
        rows = M.load(M.default_manifest())
        self.assertEqual(len(rows), len({e["id"] for e in rows}))
        out = subprocess.run([sys.executable, str(HUB / "docs/scripts/mutation_manifest.py"), "count"],
                             check=True, capture_output=True, text=True).stdout
        self.assertEqual(out.strip(), str(len(rows)))


if __name__ == "__main__":
    unittest.main()
