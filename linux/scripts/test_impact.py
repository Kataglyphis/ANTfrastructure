#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""Which linux/scripts/tests suites a change can break, for the pre-push hook and T1 CI. See docs/test-tiers.md#how-the-selector-picks

Usage: test_impact.py select [--range A...B]... [--stdin] [--tier unit|integration|all] [--budget SECONDS] [--explain]
       test_impact.py check
"""
from __future__ import annotations

import argparse
import collections
import fnmatch
import os
import re
import subprocess
import sys
from collections.abc import Iterable

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
TESTS = "linux/scripts/tests"
SUITE = re.compile(r"^linux/scripts/tests/test-[^/]+\.sh$")
NOT_SUITES = frozenset({"test-harness.sh"})
# Every suite reads these, or they decide what runs: a change to one runs everything.
CORE = (
    "linux/scripts/tests/test-harness.sh",
    "linux/scripts/tests/run-tests.sh",
    "linux/scripts/lib/*",
    "linux/scripts/lib-ordered-jobs.sh",
    "linux/scripts/01-core/versions.env",
    "linux/scripts/01-core/tool-pins.env",
    "linux/scripts/test_impact.py",
    ".gitmodules",
)
# A file this share of suites reaches is core too, so a new shared helper needs no list edit.
CORE_SHARE = 0.3
DEPTH = 3
# Data files count when the suite or a file it names directly names them; deeper, every suite would reach every list.
DATA_DEPTH = 1
# Prose and pictures no suite reads by name; the doc gates and the tree-scope suites read them. Anything else unreached runs every suite.
UNREAD = ("CHANGELOG.md", "BACKLOG.md", "*.md", "docs/*.rst", "logs/*", "LICENSE", "*.png", "*.svg", "*.jpg", "*.ico")
TOKEN = re.compile(r"[A-Za-z0-9_.\-/]+")
# Whole-line comments name doc pages and history, not inputs; a marker line is read apart from this.
COMMENT = re.compile(r"^[ \t]*#.*$", re.MULTILINE)
LOAD = re.compile(r"^[ \t]*(?:source|\.|source_module)[ \t]+\S.*$", re.MULTILINE)
IMPORT = re.compile(r"^[ \t]*(?:from[ \t]+([A-Za-z_][\w]*)[ \t]+import|import[ \t]+([A-Za-z_][\w]*))", re.MULTILINE)
CODE = (".sh", ".py", ".psm1", ".ps1", ".env", ".js", ".mjs")
# Named so often that a bare basename says nothing about which copy a file means.
GENERIC = frozenset({"README.md", "CHANGELOG.md", "__init__.py", ".gitignore", "LICENSE", "Makefile",
                     "AGENTS.md", "BACKLOG.md", "action.yml", "conftest.py", "setup.py", "main.py"})
DEPS = re.compile(r"^# test-deps: (.+)$", re.MULTILINE)
SCOPE = re.compile(r"^# test-scope: (.+)$", re.MULTILINE)
TIER = re.compile(r"^# test-tier: (.+)$", re.MULTILINE)
TIERS = ("unit", "integration")
# tree: reads the whole repository, so every selection runs it; fixtures: walks only what it builds itself.
SCOPES = ("tree", "fixtures")
# Reads the tree by walking it, so its inputs have no name the graph could follow.
SCANS = re.compile(r"git ls-files|os\.walk|\.rglob\(|glob\.glob\(|find \"\$\{?(?:REPO|ROOT)")
# Needs a real browser or container engine, so it runs in the nightly integration job: see docs/test-tiers.md#tiers
INTEGRATION_NEEDS = re.compile(r"^\s*t_skip_unless_chrome\b|findChrome\(\)|command -v (?:nerdctl|docker|podman)\b", re.MULTILINE)


def _text(path: str) -> str:
    try:
        with open(path, encoding="utf-8", errors="replace") as fh:
            return fh.read()
    except OSError:
        return ""


class Graph:
    """Suites and the tracked files each reaches through names in its text, three levels deep through code."""

    def __init__(self, root: str = ROOT) -> None:
        self.root = root
        out = subprocess.run(["git", "-C", root, "ls-files", "-z"], capture_output=True, check=True)
        self.files = [p for p in out.stdout.decode("utf-8", "replace").split("\0") if p]
        self.fset = frozenset(self.files)
        self.dirs: dict[str, list[str]] = collections.defaultdict(list)
        self.by_base: dict[str, list[str]] = collections.defaultdict(list)
        self.by_tail: dict[str, list[str]] = collections.defaultdict(list)
        for p in self.files:
            base = os.path.basename(p)
            if base not in GENERIC and len(base) > 4 and "." in base:
                self.by_base[base].append(p)
            self.by_tail["/".join(p.split("/")[-2:])].append(p)
            parent = os.path.dirname(p)
            while parent:
                self.dirs[parent].append(p)
                parent = os.path.dirname(parent)
        self.suites = sorted(p for p in self.files if SUITE.match(p) and os.path.basename(p) not in NOT_SUITES)
        self._names: dict[str, frozenset[str]] = {}
        self._loads: dict[str, frozenset[str]] = {}
        self.text = {s: _text(os.path.join(root, s)) for s in self.suites}
        self.deps = {s: self._reach(s) for s in self.suites}
        self.reverse: dict[str, set[str]] = collections.defaultdict(set)
        for s, reached in self.deps.items():
            for p in reached:
                self.reverse[p].add(s)
        floor = CORE_SHARE * len(self.suites)
        self.shared = frozenset(p for p, users in self.reverse.items() if len(users) >= floor)

    def _resolve(self, rel: str, text: str) -> frozenset[str]:
        """Tracked paths a text names: a repo path, one from rel's directory, or a distinctive basename."""
        here = os.path.dirname(rel)
        found: set[str] = set()
        for word in set(TOKEN.findall(text)):
            word = word.strip("./")
            if not word:
                continue
            local = os.path.normpath(os.path.join(here, word)).replace(os.sep, "/")
            for cand in (word, local):
                if cand in self.fset:
                    found.add(cand)
                # A fixture directory the suite names stands for every file in it.
                elif rel in self.text and cand.startswith(TESTS + "/") and cand in self.dirs:
                    found.update(self.dirs[cand])
            found.update(self.by_base.get(os.path.basename(word), ()))
            # A dotless file such as git-hooks/pre-push is named by its directory and name.
            if "/" in word:
                found.update(self.by_tail.get("/".join(word.split("/")[-2:]), ()))
        return frozenset(found)

    def names(self, rel: str) -> frozenset[str]:
        """Every tracked path rel's code names; comment lines name doc pages and history, not inputs."""
        if rel not in self._names:
            self._names[rel] = self._resolve(rel, COMMENT.sub("", _text(os.path.join(self.root, rel))))
        return self._names[rel]

    def loads(self, rel: str) -> frozenset[str]:
        """What rel sources or imports: a chain the graph follows to its end, since each link runs."""
        if rel not in self._loads:
            text = _text(os.path.join(self.root, rel))
            lines = "\n".join(LOAD.findall(text))
            mods = {(a or b) + ".py" for a, b in IMPORT.findall(text)} if rel.endswith(".py") else set()
            found = set(self._resolve(rel, lines))
            here = os.path.dirname(rel)
            for mod in mods:
                cands = self.by_base.get(mod, [])
                found.update(c for c in cands if os.path.dirname(c) == here or len(cands) == 1)
            self._loads[rel] = frozenset(found)
        return self._loads[rel]

    def _reach(self, suite: str) -> frozenset[str]:
        seen = {suite}
        front = collections.deque([(suite, 0)])
        while front:
            f, depth = front.popleft()
            named = self.names(f) if depth < DEPTH else frozenset()
            for n in named | self.loads(f):
                if n in seen:
                    continue
                if not (n.endswith(CODE) or depth <= DATA_DEPTH):
                    continue
                seen.add(n)
                if n.endswith((".sh", ".py")) and (not n.startswith("docs/") or n.startswith("docs/scripts/")):
                    front.append((n, depth + 1))
        return frozenset(seen)

    def header(self, suite: str) -> tuple[list[str], list[str], list[str]]:
        """(test-deps globs, test-scope values, test-tier values) a suite declares."""
        t = self.text[suite]
        globs = [g for line in DEPS.findall(t) for g in line.split()]
        return globs, [v.strip() for v in SCOPE.findall(t)], [v.strip() for v in TIER.findall(t)]

    def tier(self, suite: str) -> str:
        tiers = self.header(suite)[2]
        return tiers[0] if tiers and tiers[0] in TIERS else "unit"


def _match(path: str, patterns: Iterable[str]) -> str | None:
    return next((p for p in patterns if fnmatch.fnmatchcase(path, p)), None)


def select(graph: Graph, changed: list[str]) -> tuple[list[str], str]:
    """(suites, reason); every suite when a core file changed, a path is unreached, or nothing changed."""
    every = list(graph.suites)
    if not changed:
        return every, "ALL: no changed paths, so the scope is unknown"
    core = [p for p in changed if _match(p, CORE) or p in graph.shared]
    if core:
        return every, f"ALL: core file changed: {', '.join(core[:3])}"
    declared = {s: graph.header(s) for s in graph.suites}
    picked: set[str] = set()
    unknown = []
    for p in changed:
        hit = graph.reverse.get(p, set()) | {s for s, (globs, _sc, _t) in declared.items() if _match(p, globs)}
        if not hit and not _match(p, UNREAD):
            unknown.append(p)
        picked |= hit
    if unknown:
        return every, f"ALL: no suite reaches {', '.join(unknown[:3])}"
    picked |= {s for s, (_g, scope, _t) in declared.items() if "tree" in scope}
    return sorted(picked), f"selected by {len(changed)} changed path(s)"


def changed_paths(ranges: list[str], root: str = ROOT) -> list[str]:
    """Union of the paths each git range changes; a failed diff raises, so the caller runs everything."""
    out: set[str] = set()
    for rng in ranges:
        res = subprocess.run(["git", "-C", root, "diff", "--no-renames", "--name-only", rng],
                             capture_output=True, check=False, text=True, encoding="utf-8")
        if res.returncode != 0:
            raise RuntimeError(f"git diff {rng} failed: {(res.stderr.strip().splitlines() or [''])[0]}")
        out.update(p for p in res.stdout.splitlines() if p)
    return sorted(out)


def check(graph: Graph) -> list[str]:
    """The declaration contract: a tree scanner says what it reads, a real browser or engine is integration."""
    problems = []
    for s in graph.suites:
        globs, scope, tiers = graph.header(s)
        name = os.path.basename(s)
        text = graph.text[s]
        if SCANS.search(COMMENT.sub("", text)) and not globs and not scope:
            problems.append(f"{name}: walks the tree; declare '# test-deps: <glob>...', '# test-scope: tree' or '# test-scope: fixtures'")
        for g in globs:
            if not any(fnmatch.fnmatchcase(p, g) for p in graph.files):
                problems.append(f"{name}: test-deps glob {g!r} matches no tracked file")
        for v in scope:
            if v not in SCOPES:
                problems.append(f"{name}: test-scope {v!r} is not one of {', '.join(SCOPES)}")
        for v in tiers:
            if v not in TIERS:
                problems.append(f"{name}: test-tier {v!r} is not one of {', '.join(TIERS)}")
        if INTEGRATION_NEEDS.search(text) and "integration" not in tiers:
            problems.append(f"{name}: needs a real browser or container engine; declare '# test-tier: integration'")
    return problems


def _selection(args: argparse.Namespace) -> tuple[Graph, list[str], str] | None:
    try:
        graph = Graph()
    except (OSError, subprocess.CalledProcessError, ValueError) as exc:
        print(f"test-impact: ALL: the selector failed ({exc}); no suite list either, so the caller must run every suite",
              file=sys.stderr)
        return None
    try:
        paths = sorted({p.strip() for p in sys.stdin if p.strip()}) if args.stdin else changed_paths(args.ranges)
        return (graph, *select(graph, paths))
    # Fail open: whatever broke, the caller still gets every suite.
    except (OSError, RuntimeError, subprocess.CalledProcessError, ValueError) as exc:
        return graph, list(graph.suites), f"ALL: the selector failed ({exc})"


def within_budget(suites: list[str], budget: int, root: str = ROOT) -> list[str]:
    """The cheapest suites that fit the budget by the mutation gate's cost table, a suite without a row at the median."""
    sys.path.insert(0, os.path.join(root, "docs", "scripts"))
    from mutation_shards import affordable, default_cost, load_costs
    costs = load_costs(os.path.join(root, "docs", "scripts", "mutation-costs.json"))
    known: dict[str, float] = {}
    for cmd, cost in costs.items():
        for word in cmd.split():
            known[word] = max(known.get(word, 0.0), cost.baseline)
    here = affordable({s: known.get(s, default_cost(costs).baseline) for s in suites}, budget)
    return [s for s in suites if s in here]


def _budgeted(suites: list[str], budget: int | None) -> list[str]:
    """The suites to run here, naming those left to CI; a table that cannot be read defers none."""
    if budget is None:
        return suites
    try:
        here = within_budget(suites, budget)
    except (ImportError, KeyError, OSError, ValueError) as exc:
        print(f"test-impact: no push budget, the cost table failed ({exc}); every selected suite runs here", file=sys.stderr)
        return suites
    over = [os.path.basename(s) for s in suites if s not in here]
    if over:
        print(f"test-impact: over this host's push budget of {budget}s, left to the pull request's CI: "
              f"{len(over)} suite(s): {' '.join(over)}", file=sys.stderr)
    return here


def _cmd_select(args: argparse.Namespace) -> int:
    picked = _selection(args)
    if picked is None:
        return 2
    graph, suites, reason = picked
    tiered = [s for s in suites if args.tier == "all" or graph.tier(s) == args.tier]
    for s in _budgeted(tiered, args.budget):
        print(os.path.basename(s))
    print(f"test-impact: {reason}; {len(tiered)} of {len(graph.suites)} suites, tier {args.tier}", file=sys.stderr)
    deferred = sorted(set(suites) - set(tiered))
    if deferred and args.tier == "unit":
        print(f"test-impact: left to the nightly integration job: {' '.join(os.path.basename(s) for s in deferred)}",
              file=sys.stderr)
    if args.explain:
        for s in tiered:
            print(f"  {os.path.basename(s)}: {len(graph.deps[s])} reached file(s)", file=sys.stderr)
    return 0


def main(argv: list[str] | None = None) -> int:
    """select prints suite basenames (rc 0, every suite on any doubt); check is the declaration gate (rc 1 on a finding)."""
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    sel = sub.add_parser("select", help="suites a change can break")
    sel.add_argument("--range", dest="ranges", action="append", default=[], help="git range, e.g. origin/develop...HEAD")
    sel.add_argument("--stdin", action="store_true", help="read changed paths from stdin instead of a range")
    sel.add_argument("--tier", choices=("unit", "integration", "all"), default="all")
    sel.add_argument("--budget", type=int, metavar="SECONDS", help="a slow host's push: print only the cheapest suites that fit")
    sel.add_argument("--explain", action="store_true")
    sub.add_parser("check", help="every suite's declarations hold")
    args = ap.parse_args(argv)
    if args.cmd == "select":
        if not args.ranges and not args.stdin:
            ap.error("select needs --range or --stdin")
        return _cmd_select(args)
    problems = check(Graph())
    for p in problems:
        print(f"test-deps: {p}")
    if problems:
        print(f"test-deps: {len(problems)} finding(s); see docs/test-tiers.md#declaring-what-a-suite-reads", file=sys.stderr)
        return 1
    print("test-deps: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
