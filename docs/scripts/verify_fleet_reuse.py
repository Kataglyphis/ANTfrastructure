#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""Report Bash, PowerShell, Python, C++, CMake and JavaScript overlap across active, owned, nonfork checkouts."""

from __future__ import annotations

import argparse
import sys
from collections import Counter, defaultdict
from collections.abc import Callable, Iterator
from dataclasses import dataclass
from pathlib import Path

import fleet_languages
import verify_code_dupes as dupes
import verify_hub_reuse as hub_reuse

Files = dict[str, list[tuple[Path, str]]]
Readers = dict[str, Callable[[Path], list[tuple[int, str]]]]
SCRIPTS = "Bash and PowerShell"


class FleetReuseError(Exception):
    """Incomplete inventory or checkout evidence cannot produce a reuse report."""


@dataclass(frozen=True)
class Overlap:
    """One language's units that two repositories share."""

    title: str
    files: dict[str, int]
    left_out: int
    findings: list[tuple[int, int, dupes.Unit, dupes.Unit]]
    spread: Counter[frozenset[str]]
    suppressed: int


def owned_names(path: Path, owner: str, known: set[str], hub_name: str) -> dict[str, bool]:
    """Read the API's full_name rows and prove inventory coverage: name -> whether it is private."""
    if not path.is_file():
        raise FleetReuseError(f"owned repository list is missing: {path}")
    names: dict[str, bool] = {}
    for line_no, raw in enumerate(path.read_text(encoding="utf-8-sig").splitlines(), 1):
        full, _, visibility = raw.strip().partition("\t")
        if not full:
            continue
        # The run log and the issue it feeds are public, so a private repository is never named.
        shown = f"(private, owned list line {line_no})" if visibility == "private" else full
        parts = full.split("/")
        if len(parts) != 2 or parts[0].casefold() != owner.casefold() or not parts[1]:
            raise FleetReuseError(f"{path}:{line_no}: unexpected repository identity {shown!r}")
        name = parts[1]
        if name in names:
            raise FleetReuseError(f"{path}:{line_no}: duplicate repository {shown}")
        if name not in known:
            raise FleetReuseError(f"active owned repository {shown} has no declared checkout")
        names[name] = visibility == "private"
    if hub_name not in names or len(names) < 2:
        raise FleetReuseError(f"{path}: expected {hub_name} and at least one owned consumer")
    return dict(sorted(names.items()))


def _measure(title: str, files: Files, roots: dict[str, Path],
             readers: Readers | None = None, left_out: int = 0) -> Overlap:
    owners: dupes.Owners = defaultdict(set)
    lines: dupes.UnitLines = {}
    for name, found in files.items():
        index, _, _, unit_lines, _ = dupes.index_units(found, root=roots[name], readers=readers)
        for shingle, units in index.items():
            owners[shingle].update((f"{name}/{rel}", line) for rel, line in units)
        lines.update({(f"{name}/{rel}", line): body
                      for (rel, line), body in unit_lines.items()})
    findings, spread, suppressed = _findings(owners, lines)
    return Overlap(title, {name: len(found) for name, found in files.items()}, left_out,
                   findings, spread, suppressed)


def _overlaps(names: dict[str, bool], roots: dict[str, Path], synced: dict[str, set[str]],
              hub: Path) -> Iterator[Overlap]:
    """The scripts first, then each language of its own; a public report names no more of a private repository."""
    scripts = {name: hub_reuse._scripts(roots[name], synced[name]) for name in names}
    if not any(found for name, found in scripts.items() if roots[name] == hub):
        raise FleetReuseError(f"no tracked Bash or PowerShell scripts in hub {hub}")
    yield _measure(SCRIPTS, scripts, roots)
    for language in fleet_languages.LANGUAGES:
        found = {name: language.files(roots[name], synced[name]) for name, private in names.items() if not private}
        files = {name: [row for row in rows if not fleet_languages.written_by_a_tool(row[0])] for name, rows in found.items()}
        left_out = sum(map(len, found.values())) - sum(map(len, files.values()))
        yield _measure(language.title, files, roots, {language.title: language.read}, left_out)


def _findings(owners: dupes.Owners, lines: dupes.UnitLines) -> tuple[
    list[tuple[int, int, dupes.Unit, dupes.Unit]], Counter[frozenset[str]], int,
]:
    shared, spread, _, suppressed = dupes.collect_shared(owners, set(), {})
    findings = []
    for (left, right), count in shared.items():
        if count <= dupes.DEFAULT_THRESHOLD or left[0].split("/", 1)[0] == right[0].split("/", 1)[0]:
            continue
        run = dupes.longest_common_run(lines[left], lines[right])
        findings.append((count, run, left, right))
    findings.sort(key=lambda row: (-row[1], -row[0], row[2], row[3]))
    return findings, spread, suppressed


def _section(overlap: Overlap, limit: int) -> list[str]:
    findings = overlap.findings
    pairs: Counter[tuple[str, str]] = Counter()
    for _, _, left, right in findings:
        pairs[(left[0].split("/", 1)[0], right[0].split("/", 1)[0])] += 1
    output = ["", f"## {overlap.title}", "", "### Cross-repository pairs", "",
              "| repositories | overlapping units |", "| --- | ---: |"]
    output += [f"| {left} / {right} | {count} |"
               for (left, right), count in sorted(pairs.items(), key=lambda row: (-row[1], row[0]))]
    if not pairs:
        output.append("| none | 0 |")
    output += ["", f"### Highest-overlap units (first {min(limit, len(findings))})", ""]
    for count, run, left, right in findings[:limit]:
        output += [f"- {count} shared shingles, {run} consecutive normalized lines:",
                   f"  `{left[0]}:{left[1]}` and `{right[0]}:{right[1]}`"]
    if len(findings) > limit:
        output.append(f"- {len(findings) - limit} more unit pairs omitted from this bounded report.")
    wide = [(count, files) for files, count in overlap.spread.items()
            if count >= dupes.FAMILY_MIN_SHINGLES and
            len({path.split("/", 1)[0] for path in files}) > 1]
    wide.sort(key=lambda row: (-row[0], sorted(row[1])))
    output += ["", "### Widespread blocks above the idiom owner limit", ""]
    for count, files in wide[:20]:
        output.append(f"- {count} shared shingles in {len(files)} files: "
                      + ", ".join(f"`{path}`" for path in sorted(files)[:5]))
    if not wide:
        output.append("_None._")
    return output


def render(names: dict[str, bool], roots: dict[str, Path], hub: Path, limit: int) -> str:
    synced: dict[str, set[str]] = {}
    lagging: dict[str, set[str]] = {}
    for name in names:
        same, lagging[name], _ = (set(), set(), "") if roots[name] == hub else hub_reuse.declared_copies(roots[name], hub)
        synced[name] = same | lagging[name]
    overlaps = list(_overlaps(names, roots, synced, hub))
    output = ["# Owned fleet code reuse", "",
              f"Active owned nonfork repositories scanned: {len(names)}", "",
              ("Overlap is a refactoring lead, not a failure or proof of equal behavior. "
               "The report cannot detect semantic copies with different token structure."), "",
              "| language | files read | files a tool wrote, left out | cross-repository unit pairs | common idiom shingles suppressed |",
              "| --- | ---: | ---: | ---: | ---: |"]
    output += [f"| {o.title} | {sum(o.files.values())} | {o.left_out} | {len(o.findings)} | {o.suppressed} |" for o in overlaps]
    output += ["", "Files per repository. This report is public, so a private repository is read for scripts only.", "",
               "| repository | synchronized copies excluded | " + " | ".join(o.title for o in overlaps) + " |",
               "| --- | ---: |" + " ---: |" * len(overlaps)]
    output += [f"| {name} | {len(synced[name])} | " + " | ".join(str(o.files.get(name, "-")) for o in overlaps) + " |"
               for name in names]
    if any(lagging.values()):
        # No error: a hub change reaches a repository with its next pin, and its own gate checks the copy against that pin.
        output += ["", "Synchronized copies that differ from this hub and wait for the next pin:", ""]
        output += [f"- {name}: " + ", ".join(f"`{path}`" for path in sorted(paths)) for name, paths in lagging.items() if paths]
    for overlap in overlaps:
        output += _section(overlap, limit)
    return "\n".join(output) + "\n"


def scan(owned: Path, checkouts: dict[str, Path], hub: Path,
         owner: str, hub_name: str, report: Path, limit: int = 100) -> str:
    names = owned_names(owned, owner, set(checkouts), hub_name)
    if limit < 1:
        raise FleetReuseError("--max-findings must be positive")
    logs = (hub / "logs").resolve()
    if not report.resolve().is_relative_to(logs):
        raise FleetReuseError(f"reuse report must be under ignored {logs}")
    roots = {name: Path(dupes.gate_scope.resolve_root(checkouts[name], hub)).resolve()
             for name in names}
    roots[hub_name] = Path(dupes.gate_scope.resolve_root(hub, hub)).resolve()
    result = render(names, roots, hub, limit)
    report.parent.mkdir(parents=True, exist_ok=True)
    report.write_text(result, encoding="utf-8")
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--owned-list", required=True,
                        help="one OWNER/REPO per line from the filtered GitHub API inventory")
    parser.add_argument("--checkout", action="append", default=[], metavar="NAME=PATH")
    parser.add_argument("--local-root", metavar="DIR",
                        help="find checkouts named after repositories directly under DIR")
    parser.add_argument("--hub", required=True)
    parser.add_argument("--owner", default="Kataglyphis")
    parser.add_argument("--hub-name", default="ANTfrastructure")
    parser.add_argument("--report", required=True)
    parser.add_argument("--max-findings", type=int, default=100)
    args = parser.parse_args()
    try:
        checkouts = {}
        if args.local_root:
            local_root = Path(args.local_root)
            if not local_root.is_dir():
                raise FleetReuseError(f"--local-root is not a directory: {local_root}")
            checkouts.update({path.name: path for path in local_root.iterdir() if path.is_dir()})
        explicit = set()
        for item in args.checkout:
            name, sep, path = item.partition("=")
            if not sep or not name or not path or name in explicit:
                raise FleetReuseError(f"--checkout expects a unique NAME=PATH, got {item!r}")
            explicit.add(name)
            checkouts[name] = Path(path)
        if args.hub_name not in checkouts:
            raise FleetReuseError(f"--checkout must include {args.hub_name}")
        report = Path(args.report)
        scan(Path(args.owned_list), checkouts, Path(args.hub).resolve(),
             args.owner, args.hub_name, report, args.max_findings)
    except (FleetReuseError, dupes.gate_scope.ScopeError, hub_reuse.HubReuseError,
            OSError, UnicodeError) as exc:
        print(f"ERROR: fleet reuse scan: {exc}", file=sys.stderr)
        return 2
    print(f"fleet reuse: report written to {report}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
