#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""The lane rule: a family repository calls every hub quality lane its tree needs, on push and pull_request.

A lint-gates call that sets a lane's input (BUNDLED) runs that lane in its own job, which counts as a call.
A tier-2 lane (mutation-gates, code-quality-report) may run from a scheduled nightly.yml instead.

Usage: verify_consumer_lanes.py [--root DIR]; on without any file, <root>/consumer-lanes.allow
(`<lane> | <reason>` a line) exempts a lane. A missing lane prints the caller workflow to add.
docs/code-quality-tooling.md#consumer-lanes-consumer-lanes
"""
from __future__ import annotations

import argparse
import fnmatch
import os
import re
import sys
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gate_scope
from verify_workflow_conventions import ParseError, YamlNode, load_yaml, value

HUB = Path(__file__).resolve().parents[2]
ALLOW = "consumer-lanes.allow"
# Tracked only in the hub, whose own lanes run from their own files and from preflight.sh.
HUB_MARKER = "linux/scripts/verify_consumer_lanes.py"
# The hub's own recipe lists, which preflight.sh's mutations slug runs.
HUB_ONLY_MANIFESTS = ("docs/scripts/", "linux/scripts/tests/")
EVENTS = ("push", "pull_request")
LANES = ("lint-gates", "submodule-pins", "code-quality-report", "security-audit",
         "python-static", "powershell-quality", "mutation-gates")
# lint-gates.yml input: (the lane it runs, the literal values that switch it on; none listed means any path).
BUNDLED: dict[str, tuple[str, tuple[str, ...]]] = {
    "python-static": ("python-static", ("report-only", "strict")),
    "security-audit": ("security-audit", ("true",)),
    "powershell-path": ("powershell-quality", ()),
    "submodule-pins": ("submodule-pins", ("true",)),
}
HUB_CALL = re.compile(r"^Kataglyphis/ANTfrastructure/\.github/workflows/([\w.-]+)\.ya?ml@\S+$", re.IGNORECASE)
LOCAL_CALL = re.compile(r"^\./\.github/workflows/([\w.-]+\.ya?ml)$")
OFF = ("false", "${{ false }}", "${{false}}")
NIGHTLY = "nightly.yml"
# Tier 2 of docs/branch-and-release-strategy.md#the-rule: the nightly run is their push and pull_request.
NIGHTLY_LANES = frozenset({"mutation-gates", "code-quality-report"})


def lockfile_names() -> tuple[str, ...]:
    """The lockfiles security-audit.sh scans, read from its LOCKFILE_NAMES so the list has one home."""
    text = (HUB / "linux" / "scripts" / "security-audit.sh").read_text(encoding="utf-8")
    found = re.search(r"^LOCKFILE_NAMES=\(([^)]*)\)", text, re.MULTILINE)
    if not found or not found.group(1).split():
        raise ParseError("security-audit.sh declares no LOCKFILE_NAMES")
    return tuple(found.group(1).split())


def mutation_manifests(tracked: list[str], hub: bool) -> list[str]:
    return [rel for rel in tracked if fnmatch.fnmatch(rel.rsplit("/", 1)[-1], "*mutations*.json")
            and not (hub and rel.startswith(HUB_ONLY_MANIFESTS))]


def required(tracked: list[str], hub: bool) -> dict[str, str]:
    """{lane: why it is required} for this tree."""
    names = {rel.rsplit("/", 1)[-1] for rel in tracked}
    locks = sorted(names & set(lockfile_names()))
    ps = [rel for rel in tracked if rel.endswith((".ps1", ".psm1"))]
    manifests = mutation_manifests(tracked, hub)
    need = {"lint-gates": "every repository", "code-quality-report": "every repository"}
    if ".gitmodules" in tracked:
        need["submodule-pins"] = ".gitmodules is tracked"
    if locks:
        need["security-audit"] = f"{', '.join(locks)} is tracked"
    if any(rel.endswith(".py") for rel in tracked):
        need["python-static"] = "*.py is tracked"
    if ps:
        need["powershell-quality"] = f"{ps[0]} is tracked"
    if manifests:
        need["mutation-gates"] = f"{manifests[0]} is tracked"
    return {lane: need[lane] for lane in LANES if lane in need}


def events(doc: dict) -> set[str]:
    on = value(doc, "on")
    if isinstance(on, dict):
        return set(on)
    if isinstance(on, list):
        return {item for item in on if isinstance(item, str)}
    return {on} if isinstance(on, str) and on else set()


def hub_calls(job: YamlNode, workflow: str) -> list[tuple[str, str]]:
    """The hub workflow a job calls, and the lanes a lint-gates job runs through its inputs; an expression proves nothing here."""
    calls = [("hub", workflow)]
    given = value(job, "with", {}) if workflow == "lint-gates" else {}
    for name, (lane, on) in BUNDLED.items():
        text = value(given, name, "") if isinstance(given, dict) else ""
        if isinstance(text, str) and text.strip() and "${{" not in text and (not on or text.strip() in on):
            calls.append(("hub", lane))
    return calls


def read_workflows(root: Path, tracked: list[str]) -> tuple[dict[str, tuple[set[str], list[tuple[str, str]]]], list[str]]:
    """({file: (own events, [(kind, target)] of its enabled jobs)}, problems); kind is hub or local."""
    flows: dict[str, tuple[set[str], list[tuple[str, str]]]] = {}
    problems: list[str] = []
    for rel in tracked:
        parts = rel.split("/")
        if len(parts) != 3 or parts[:2] != [".github", "workflows"] or not rel.endswith((".yml", ".yaml")):
            continue
        try:
            doc = load_yaml(root / rel)
        except (ParseError, OSError, UnicodeDecodeError) as exc:
            text = (root / rel).read_text(encoding="utf-8", errors="replace")
            if "ANTfrastructure/.github/workflows/" in text or "./.github/workflows/" in text:
                problems.append(f"{rel}: cannot read a workflow that calls a lane ({exc})")
            continue
        calls = []
        jobs = value(doc, "jobs", {})
        for job, _ in (jobs.values() if isinstance(jobs, dict) else []):
            uses = value(job, "uses", "")
            cond = value(job, "if", "")
            if not isinstance(uses, str) or (isinstance(cond, str) and cond.strip() in OFF):
                continue
            hub_call, local_call = HUB_CALL.match(uses.strip()), LOCAL_CALL.match(uses.strip())
            if hub_call:
                calls += hub_calls(job, hub_call.group(1))
            elif local_call:
                calls.append(("local", local_call.group(1)))
        flows[parts[2]] = (events(doc), calls)
    return flows, problems


def effective_events(flows: dict[str, tuple[set[str], list[tuple[str, str]]]]) -> dict[str, set[str]]:
    """A workflow called from another runs on that caller's events too, through any depth of local calls."""
    eff = {name: set(own) for name, (own, _) in flows.items()}
    changed = True
    while changed:
        changed = False
        for name, (_, calls) in flows.items():
            for kind, target in calls:
                if kind == "local" and target in eff and not eff[name] <= eff[target]:
                    eff[target] |= eff[name]
                    changed = True
    return eff


def callers(flows: dict[str, tuple[set[str], list[tuple[str, str]]]], hub: bool) -> dict[str, dict[str, set[str]]]:
    """{lane: {workflow file: its effective events}} for every place that calls the lane."""
    eff = effective_events(flows)
    found: dict[str, dict[str, set[str]]] = {lane: {} for lane in LANES}
    for name, (_, calls) in flows.items():
        for kind, target in calls:
            if kind == "hub" and target in found:
                found[target][name] = eff[name]
    # In the hub a lane is its own file, on its own events or those of a local caller.
    if hub:
        for lane in LANES:
            for ext in ("yml", "yaml"):
                if f"{lane}.{ext}" in eff:
                    found[lane][f"{lane}.{ext}"] = eff[f"{lane}.{ext}"]
    return found


def nightly_reach(flows: dict[str, tuple[set[str], list[tuple[str, str]]]]) -> set[str]:
    """A scheduled nightly.yml and every workflow it reaches through local calls."""
    if "schedule" not in flows.get(NIGHTLY, (set(), []))[0]:
        return set()
    reach, todo = {NIGHTLY}, [NIGHTLY]
    while todo:
        for kind, target in flows[todo.pop()][1]:
            if kind == "local" and target in flows and target not in reach:
                reach.add(target)
                todo.append(target)
    return reach


def wired(lane: str, name: str, got: set[str], nightly: set[str]) -> bool:
    return set(EVENTS) <= got or (lane in NIGHTLY_LANES and name in nightly)


def load_allow(path: Path) -> tuple[dict[str, str], list[str]]:
    """({lane: reason}, problems): one `<lane> | <reason>` a line, `#` starts a comment line."""
    rows: dict[str, str] = {}
    problems: list[str] = []
    if not path.is_file():
        return rows, problems
    for num, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        lane, _, reason = (part.strip() for part in line.partition("|"))
        if lane not in LANES:
            problems.append(f"{ALLOW}:{num}: {lane!r} is no lane; the lanes are {', '.join(LANES)}")
        elif not reason:
            problems.append(f"{ALLOW}:{num}: {lane} needs a reason: `{lane} | <why this repo has no such lane>`")
        elif lane in rows:
            problems.append(f"{ALLOW}:{num}: {lane} is listed twice")
        else:
            rows[lane] = reason
    return rows, problems


def _hub_checkout(root: Path) -> bool:
    modules = root / ".gitmodules"
    text = modules.read_text(encoding="utf-8", errors="replace") if modules.is_file() else ""
    return not re.search(r"^\s*path\s*=\s*third_party/ANTfrastructure\s*$", text, re.MULTILINE)


def _with_lines(lane: str, tracked: list[str], hub: bool, hub_checkout: bool) -> list[list[str]]:
    """One `with:` body per job the lane needs."""
    common = ["hub-checkout: true"] if hub_checkout and lane != "security-audit" else []
    if lane == "mutation-gates":
        return [common + [f"manifest: {rel}"] for rel in mutation_manifests(tracked, hub)]
    if lane == "powershell-quality":
        tops = {rel.split("/", 1)[0] if "/" in rel else "." for rel in tracked if rel.endswith((".ps1", ".psm1"))}
        return [common + [f"lint-path: {tops.pop() if len(tops) == 1 else '.'}"]]
    if lane == "lint-gates":
        return [common + ["# The flags go into quality-report.toml's [lint-gates] table (adopting § 9)."]]
    return [common]


def snippet(lane: str, tracked: list[str], hub: bool, hub_checkout: bool) -> str:
    """The caller workflow to add, shaped like BeschleunigerBallett's."""
    lines = [f"# .github/workflows/{lane}.yml", "on:", "  push:", "    branches: [main, develop]",
             "  pull_request:", "    branches: [main, develop]", "  workflow_dispatch:",
             "permissions:", "  contents: read", "jobs:"]
    bodies = _with_lines(lane, tracked, hub, hub_checkout)
    for index, body in enumerate(bodies):
        lines.append(f"  {lane}{index + 1 if len(bodies) > 1 else ''}:")
        lines.append(f"    uses: Kataglyphis/ANTfrastructure/.github/workflows/{lane}.yml@develop")
        if body:
            lines.append("    with:")
            lines += [f"      {line}" for line in body]
    return "\n".join(lines)


def grade(root: Path) -> tuple[list[str], list[str]]:
    """(problems, snippets) for the repository at root."""
    tracked = gate_scope.tracked(str(root), [])
    hub = HUB_MARKER in tracked
    need = required(tracked, hub)
    flows, problems = read_workflows(root, tracked)
    found = callers(flows, hub)
    nightly = nightly_reach(flows)
    allow, allow_problems = load_allow(root / ALLOW)
    problems += allow_problems
    snippets: list[str] = []
    hub_checkout = _hub_checkout(root)
    for lane, why in need.items():
        good = sorted(name for name, got in found[lane].items() if wired(lane, name, got, nightly))
        if good or lane in allow:
            continue
        partial = sorted(found[lane].items())
        if partial:
            where = "; ".join(f"{name} runs on {', '.join(sorted(got)) or 'nothing'}" for name, got in partial)
            nightly_hint = f", call it from a scheduled {NIGHTLY}" if lane in NIGHTLY_LANES else ""
            problems.append(f"{lane}: called, but not on push and pull_request ({where}); "
                            f"add both to its on:{nightly_hint}, or list it in {ALLOW}")
        else:
            name = next((key for key, (target, _) in BUNDLED.items() if target == lane), None)
            bundle = f"set `{name}` on the lint-gates caller, " if name else ""
            problems.append(f"{lane}: required ({why}), but no tracked workflow calls it; "
                            f"{bundle}add the caller below, or list it in {ALLOW}")
            snippets.append(snippet(lane, tracked, hub, hub_checkout))
    for lane in allow:
        if lane not in need:
            problems.append(f"{ALLOW} lists {lane}, which this tree does not require; delete the row")
        elif any(wired(lane, name, got, nightly) for name, got in found[lane].items()):
            problems.append(f"{ALLOW} lists {lane}, which a workflow calls on push and pull_request now; delete the row")
    return problems, snippets


def run(root: Path) -> int:
    print("=== consumer lanes (every quality lane the tree needs, on push and pull_request) ===", flush=True)
    problems, snippets = grade(root)
    for problem in problems:
        sys.stderr.write(f"FAIL: {problem}\n")
    for text in snippets:
        sys.stderr.write(f"\n{text}\n")
    if problems:
        return 1
    print(f"{root} calls every quality lane it needs")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=(__doc__ or "").splitlines()[0])
    parser.add_argument("--root", help="the repository to grade (default: this hub)")
    args = parser.parse_args(argv)
    try:
        return run(Path(gate_scope.resolve_root(args.root, str(HUB))))
    except gate_scope.ScopeError as exc:
        return gate_scope.die(exc)
    except (OSError, UnicodeDecodeError, ParseError) as exc:
        print(f"ERROR: consumer-lanes: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
