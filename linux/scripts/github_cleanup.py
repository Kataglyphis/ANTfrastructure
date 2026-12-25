#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""Deletes what piles up in the owner's repositories: old workflow runs and artifacts, orphaned caches, merged branches.

Usage: github_cleanup.py [--apply] [--repo NAME]...; without --apply it only reports. See docs/github-cleanup.md#what-goes-and-what-stays
"""

from __future__ import annotations

import argparse
import dataclasses
import datetime as dt
import os
import subprocess
import sys
import urllib.error
import urllib.parse
from collections.abc import Iterator
from typing import Any

import develop_red

# Upstream copies the owner keeps patched; GitHub does not mark them as forks.
UPSTREAM_COPIES = frozenset({"onnxruntime", "onnxruntime-genai", "onnxruntime-extensions"})
PERMANENT = ("main", "master", "develop", "gh-pages")
PAGE = 100
# GitHub answers at most 1000 runs per search, so runs are asked for in windows of days.
WINDOW = dt.timedelta(days=10)
SEARCH_PAGES = 10
# GitHub keeps no artifact longer than this in a public repository.
ARTIFACT_LIFE = dt.timedelta(days=90)
BRANCH_REST = dt.timedelta(days=3)
DELETE_DELAYS = (2, 10, 30)
Row = dict[str, Any]


class Budget(Exception):
    """The request allowance is down to the reserve; the next run goes on."""


@dataclasses.dataclass
class Rules:
    """The ages, the switch between report and delete, and the requests left for everyone else."""

    now: dt.datetime
    run_days: int = 30
    artifact_days: int = 14
    apply: bool = False
    reserve: int = 1500

    def before(self, stamp: str, age: dt.timedelta) -> bool:
        return parse(stamp) < self.now - age


def parse(stamp: str) -> dt.datetime:
    return dt.datetime.fromisoformat(stamp.replace("Z", "+00:00"))


def quoted(text: str) -> str:
    return urllib.parse.quote(text, safe="")


class Repo:
    """One repository's reads and deletes."""

    def __init__(self, client: Any, row: Row, rules: Rules) -> None:
        self.client, self.rules = client, rules
        self.name, self.default = row["name"], row["default_branch"]
        self.created = parse(row["created_at"])
        self.path = f"/repos/{row['full_name']}"
        self.done: dict[str, int] = {}
        self.failed = 0

    def get(self, path: str) -> Any:
        return self.client.call("GET", self.path + path)

    def pages(self, path: str, key: str | None = None, limit: int = 1000) -> Iterator[list[Row]]:
        join = "&" if "?" in path else "?"
        for page in range(1, limit + 1):
            answer = self.get(f"{path}{join}per_page={PAGE}&page={page}")
            rows = answer[key] if key else answer
            if rows:
                yield rows
            if len(rows) < PAGE:
                return

    def rows(self, path: str, key: str | None = None, limit: int = 1000) -> list[Row]:
        return [row for page in self.pages(path, key, limit) for row in page]

    def sent(self, path: str) -> bool:
        """One DELETE; it is safe to repeat, since an object that went the first time answers 404."""
        for delay in (*DELETE_DELAYS, None):
            try:
                self.client.call("DELETE", self.path + path)
                return True
            except urllib.error.HTTPError as error:
                error.close()
                if error.code == 404:
                    return False
                reason = f"HTTP {error.code}"
                if error.code < 500:
                    break
            except develop_red.TRANSIENT as error:
                reason = type(error).__name__
            if delay is not None:
                self.client.sleep(delay)
        self.failed += 1
        print(f"{self.name}: DELETE {path} failed: {reason}", file=sys.stderr)
        return False

    def delete(self, kind: str, path: str) -> None:
        if self.rules.apply:
            if self.client.remaining() <= self.rules.reserve:
                raise Budget
            if not self.sent(path):
                return
        self.done[kind] = self.done.get(kind, 0) + 1


def permanent(repo: Repo, branch: str) -> bool:
    return branch in (repo.default, *PERMANENT) or branch.startswith("release/")


def clean_branches(repo: Repo) -> None:
    """Deletes a branch whose every commit is in the default branch; one with work of its own is only named."""
    in_review = {pull["head"]["ref"] for pull in repo.rows("/pulls?state=open")}
    own_work = []
    for branch in repo.rows("/branches"):
        name = branch["name"]
        if permanent(repo, name) or branch["protected"] or name in in_review:
            continue
        compared = repo.get(f"/compare/{quoted(repo.default)}...{quoted(name)}?per_page=1")
        if compared["ahead_by"]:
            own_work.append(name)
            continue
        # A branch somebody just cut has no commit of its own yet.
        tip = repo.get(f"/commits/{branch['commit']['sha']}")["commit"]["committer"]["date"]
        if repo.rules.before(tip, BRANCH_REST):
            repo.delete("branches", f"/git/refs/heads/{urllib.parse.quote(name)}")
    if own_work:
        print(f"{repo.name}: kept {len(own_work)} branch(es) with commits of their own: {', '.join(own_work)}")


def clean_caches(repo: Repo) -> None:
    """Deletes the caches of closed pull requests and of branches that are gone."""
    entries = repo.rows("/actions/caches", "actions_caches")
    if not entries:
        return
    pulls = {str(pull["number"]) for pull in repo.rows("/pulls?state=open")}
    branches = {branch["name"] for branch in repo.rows("/branches")}
    for entry in entries:
        kind, _, rest = entry["ref"].removeprefix("refs/").partition("/")
        live = {"pull": rest.split("/")[0] in pulls, "heads": rest in branches}.get(kind, True)
        if not live:
            repo.delete("caches", f"/actions/caches/{entry['id']}")


def release_marks(repo: Repo) -> tuple[set[str], set[str]]:
    tags = repo.rows("/tags")
    return {tag["name"] for tag in tags}, {tag["commit"]["sha"] for tag in tags}


def of_release(run: Row, marks: tuple[set[str], set[str]]) -> bool:
    names, commits = marks
    return run.get("event") == "release" or run["head_branch"] in names or run["head_sha"] in commits


def clean_artifacts(repo: Repo, marks: tuple[set[str], set[str]]) -> set[int]:
    """Deletes old artifacts and returns the runs whose artifact stays: the newest of its name on a permanent branch, or a release's."""
    age = dt.timedelta(days=repo.rules.artifact_days)
    live: list[Row] = []
    for page in repo.pages("/actions/artifacts", "artifacts"):
        live += [row for row in page if not row["expired"]]
        if all(row["expired"] and repo.rules.before(row["created_at"], ARTIFACT_LIFE) for row in page):
            break
    # GitHub lists them only roughly by date, so the newest is looked up, never taken from the order.
    newest: dict[tuple[str, str], Row] = {}
    for row in live:
        branch = row["workflow_run"]["head_branch"] or ""
        if permanent(repo, branch):
            newest[row["name"], branch] = max(row, newest.get((row["name"], branch), row), key=lambda a: str(a["created_at"]))
    kept = {row["id"] for row in newest.values()} | {row["id"] for row in live if of_release(row["workflow_run"], marks)}
    for row in live:
        if row["id"] not in kept and repo.rules.before(row["created_at"], age):
            repo.delete("artifacts", f"/actions/artifacts/{row['id']}")
    return {row["workflow_run"]["id"] for row in live if row["id"] in kept}


def newest_run(repo: Repo, workflow: int) -> int:
    runs = repo.get(f"/actions/workflows/{workflow}/runs?status=completed&per_page=1")["workflow_runs"]
    return runs[0]["id"] if runs else 0


def clean_runs(repo: Repo, marks: tuple[set[str], set[str]], keep: set[int]) -> None:
    """Deletes finished runs past the age, oldest first; each workflow's newest run stays."""
    end = repo.rules.now - dt.timedelta(days=repo.rules.run_days)
    newest: dict[int, int] = {}
    start = repo.created
    while start < end:
        stop = min(start + WINDOW, end)
        span = f"{start:%Y-%m-%dT%H:%M:%SZ}..{stop:%Y-%m-%dT%H:%M:%SZ}"
        for run in repo.rows(f"/actions/runs?created={quoted(span)}", "workflow_runs", SEARCH_PAGES):
            if run["status"] != "completed" or run["id"] in keep or of_release(run, marks):
                continue
            workflow = run["workflow_id"]
            if workflow not in newest:
                newest[workflow] = newest_run(repo, workflow)
            if run["id"] != newest[workflow]:
                repo.delete("runs", f"/actions/runs/{run['id']}")
        start = stop


def clean(repo: Repo) -> None:
    clean_branches(repo)
    clean_caches(repo)
    marks = release_marks(repo)
    clean_runs(repo, marks, clean_artifacts(repo, marks))


class Client(develop_red.Client):
    """The shared client, plus the request allowance every write is held against."""

    def __init__(self, token: str) -> None:
        super().__init__(token, False, None)
        self._left, self._writes = 0, 0

    def remaining(self) -> int:
        if self._writes % 50 == 0:
            self._left = self.call("GET", "/rate_limit")["resources"]["core"]["remaining"]
        self._writes += 1
        return self._left


def wanted(rows: list[Row], only: list[str]) -> list[Row]:
    """The owner's active repositories that are neither a fork nor a copy of an upstream."""
    live = [row for row in rows if not row["fork"] and not row["archived"] and row["name"] not in UPSTREAM_COPIES]
    missing = set(only) - {row["name"] for row in live}
    if missing:
        raise SystemExit(f"not an active repository of the owner: {', '.join(sorted(missing))}")
    return [row for row in live if not only or row["name"] in only]


def sweep(client: Any, rules: Rules, only: list[str]) -> int:
    rows = wanted(client.call("GET", f"/user/repos?affiliation=owner&per_page={PAGE}"), only)
    verb, failed = ("deleted" if rules.apply else "would delete"), 0
    for row in sorted(rows, key=lambda row: str(row["name"])):
        repo, spent = Repo(client, row, rules), False
        try:
            clean(repo)
        except Budget:
            spent = True
        except develop_red.TRANSIENT as error:
            repo.failed += 1
            print(f"{repo.name}: {error}; the rest of it is left for the next run", file=sys.stderr)
        counts = ", ".join(f"{count} {kind}" for kind, count in repo.done.items()) or "nothing"
        print(f"{repo.name}: {verb} {counts}", flush=True)
        failed += repo.failed
        if spent:
            print("stopped: GitHub's hourly allowance is down to the reserve; the next run goes on")
            break
    return 1 if failed else 0


def login_token() -> str:
    token = os.environ.get("GH_TOKEN", "")
    return token or subprocess.run(["gh", "auth", "token"], capture_output=True, text=True, check=True).stdout.strip()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apply", action="store_true", help="delete; without it the run only reports")
    parser.add_argument("--repo", action="append", default=[], help="only this repository (repeatable)")
    parser.add_argument("--run-days", type=int, default=30)
    parser.add_argument("--artifact-days", type=int, default=14)
    args = parser.parse_args()
    if min(args.run_days, args.artifact_days) < 1:
        parser.error("an age is at least one day")
    rules = Rules(dt.datetime.now(dt.UTC), args.run_days, args.artifact_days, args.apply)
    return sweep(Client(login_token()), rules, args.repo)


if __name__ == "__main__":
    sys.exit(main())
