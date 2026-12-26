# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""github_cleanup.py against a made-up repository whose every object says in its name whether it must stay."""

import contextlib
import datetime as dt
import http.client
import io
import pathlib
import sys
import unittest
import urllib.error
import urllib.parse
from email.message import Message
from typing import Any

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))
import github_cleanup as cleanup

NOW = dt.datetime(2026, 12, 25, tzinfo=dt.UTC)
FAM = "/repos/o/Fam"


def ago(days: float) -> str:
    return f"{NOW - dt.timedelta(days=days):%Y-%m-%dT%H:%M:%SZ}"


def row(name: str, **over: Any) -> dict[str, Any]:
    return {"name": name, "full_name": f"o/{name}", "default_branch": "develop", "fork": False, "archived": False,
            "created_at": ago(45), **over}


def run(ident: int, days: float, workflow: int = 1, **over: Any) -> dict[str, Any]:
    return {"id": ident, "created_at": ago(days), "status": "completed", "workflow_id": workflow, "event": "push",
            "head_branch": "develop", "head_sha": f"s{ident}", **over}


def artifact(ident: int, name: str, days: float, branch: str = "develop", run_id: int = 0, **over: Any) -> dict[str, Any]:
    return {"id": ident, "name": name, "created_at": ago(days), "expired": False,
            "workflow_run": {"id": run_id, "head_branch": branch, "head_sha": f"a{ident}"}, **over}


class Fake:
    """Answers like GitHub: pages, search windows and deletes that land."""

    def __init__(self) -> None:
        self.deleted, self.left, self.refuse, self.drops, self.waits = [], 5000, {}, 0, []
        self.sleep = self.waits.append
        self.repos = [row("Fam"), row("Fork", fork=True), row("Old", archived=True), row("onnxruntime")]
        self.runs, self.artifacts, self.caches = [], [], []
        self.pulls = [{"number": 7, "head": {"ref": "reviewed"}}]
        self.ahead, self.tips = {}, {}
        self.tags = [{"name": "v1", "commit": {"sha": "tagged"}}]

    def remaining(self) -> int:
        return self.left

    def branch(self, name: str, ahead: int, days: float, protected: bool = False) -> None:
        self.ahead[name], self.tips[name] = ahead, (ago(days), protected)

    def call(self, method: str, path: str, body: Any = None) -> Any:
        if method == "DELETE":
            if self.drops:
                self.drops -= 1
                raise http.client.RemoteDisconnected("dropped")
            if path in self.refuse:
                raise urllib.error.HTTPError(path, self.refuse[path], "refused", Message(), None)
            self.deleted.append(path.removeprefix(FAM))
            return {}
        path, _, query = path.partition("?")
        return self.read(path.removeprefix(FAM), dict(urllib.parse.parse_qsl(query)))

    def read(self, path: str, ask: dict[str, str]) -> Any:
        page = int(ask.get("page", 1)) - 1
        part = slice(page * 100, page * 100 + 100)
        if path == "/actions/runs":
            low, high = ask["created"].split("..")
            return {"workflow_runs": [r for r in self.runs if low <= r["created_at"] <= high][part]}
        if path.startswith("/actions/workflows/"):
            mine = [r for r in self.runs if r["workflow_id"] == int(path.split("/")[3])]
            return {"workflow_runs": sorted(mine, key=lambda r: r["created_at"], reverse=True)[:1]}
        if path.startswith("/compare/"):
            return {"ahead_by": self.ahead[urllib.parse.unquote(path.split("...")[1])]}
        if path.startswith("/commits/"):
            return {"commit": {"committer": {"date": self.tips[path.removeprefix("/commits/")][0]}}}
        lists = {
            "/user/repos": self.repos, "/pulls": self.pulls, "/tags": self.tags,
            "/branches": [{"name": n, "protected": t[1], "commit": {"sha": n}} for n, t in self.tips.items()],
        }
        if path in lists:
            return lists[path][part]
        return {"/actions/artifacts": {"artifacts": self.artifacts[part]},
                "/actions/caches": {"actions_caches": self.caches[part]}}[path]


class Cleanup(unittest.TestCase):
    def setUp(self) -> None:
        self.hub = Fake()

    def sweep(self, *only: str, **rules: Any) -> str:
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            self.rc = cleanup.sweep(self.hub, cleanup.Rules(NOW, **{"apply": True, **rules}), list(only))
        self.err = err.getvalue()
        return out.getvalue()

    def test_a_report_deletes_nothing(self) -> None:
        self.hub.runs = [run(1, 40), run(2, 35)]
        self.assertEqual("Fam: would delete 1 runs\n", self.sweep(apply=False))
        self.assertEqual([], self.hub.deleted)

    def test_forks_archived_and_upstream_copies_are_left_alone(self) -> None:
        self.assertEqual("Fam: deleted nothing\n", self.sweep())
        for name in ("Fork", "Old", "onnxruntime"):
            with self.assertRaises(SystemExit):
                self.sweep(name)

    def test_runs(self) -> None:
        self.hub.runs = [run(1, 44), run(2, 31), run(3, 29), run(4, 40, workflow=2), run(5, 40, status="in_progress"),
                         run(6, 40, event="release"), run(7, 40, head_branch="v1"), run(8, 40, head_sha="tagged")]
        self.sweep()
        self.assertEqual(["/actions/runs/1", "/actions/runs/2"], self.hub.deleted)

    def test_a_run_whose_artifact_stays_is_kept(self) -> None:
        self.hub.runs = [run(1, 40), run(2, 1)]
        self.hub.artifacts = [artifact(10, "app", 40, run_id=1)]
        self.sweep()
        self.assertEqual([], self.hub.deleted)

    def test_artifacts(self) -> None:
        self.hub.artifacts = [
            artifact(1, "app", 13, "topic"), artifact(3, "app", 21), artifact(2, "app", 20), artifact(4, "app", 22, "main"),
            artifact(5, "app", 23, "topic"), artifact(6, "app", 24, "v1"), artifact(7, "app", 25, "topic", expired=True)]
        self.sweep()
        self.assertEqual(["/actions/artifacts/3", "/actions/artifacts/5"], self.hub.deleted)

    def test_caches(self) -> None:
        self.hub.branch("develop", 0, 0)
        self.hub.branch("a/b", 1, 0)
        self.hub.caches = [{"id": i, "ref": f"refs/{ref}"} for i, ref in enumerate(
            ["heads/develop", "heads/a/b", "heads/gone", "pull/7/merge", "pull/8/merge", "tags/v1"])]
        self.sweep()
        self.assertEqual(["/actions/caches/2", "/actions/caches/4"], self.hub.deleted)

    def test_branches(self) -> None:
        for name, ahead, days, protected in (
                ("develop", 0, 9, False), ("main", 0, 9, False), ("release/1", 0, 9, False), ("locked", 0, 9, True),
                ("reviewed", 0, 9, False), ("just-cut", 0, 1, False), ("own/work", 2, 99, False), ("merged/one", 0, 9, False)):
            self.hub.branch(name, ahead, days, protected)
        self.assertIn("kept 1 branch(es) with commits of their own: own/work", self.sweep())
        self.assertEqual(["/git/refs/heads/merged/one"], self.hub.deleted)

    def test_every_page_is_read(self) -> None:
        self.hub.runs = [run(i, 40) for i in range(1, 251)] + [run(999, 1)]
        self.assertIn("deleted 250 runs", self.sweep())

    def test_it_stops_at_the_reserve(self) -> None:
        self.hub.runs, self.hub.left = [run(1, 40), run(2, 1)], 1500
        self.assertIn("the next run goes on", self.sweep())
        self.assertEqual(([], 0), (self.hub.deleted, self.rc))

    def test_a_refused_delete_fails_the_run_and_a_gone_object_does_not(self) -> None:
        self.hub.runs = [run(1, 40), run(2, 41), run(3, 1)]
        self.hub.refuse = {f"{FAM}/actions/runs/1": 404}
        self.sweep()
        self.assertEqual((0, ""), (self.rc, self.err))
        self.hub.refuse = {f"{FAM}/actions/runs/1": 403}
        self.sweep()
        self.assertEqual(1, self.rc)
        self.assertIn("failed: HTTP 403", self.err)

    def test_a_dropped_connection_is_tried_again_and_a_lasting_one_fails_the_run(self) -> None:
        self.hub.runs, self.hub.drops = [run(1, 40), run(2, 1)], 2
        self.assertIn("deleted 1 runs", self.sweep())
        self.assertEqual((0, [2, 10]), (self.rc, self.hub.waits))
        self.hub.drops = 99
        self.assertIn("deleted nothing", self.sweep())
        self.assertEqual(1, self.rc)


if __name__ == "__main__":
    unittest.main()
