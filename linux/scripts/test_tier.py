#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""One list of slow tests for ctest, cargo and pytest: the quick tier leaves them out, the full tier runs them. See docs/quick-and-full-tests.md#the-list"""

import argparse
import io
import json
import os
import re
import subprocess
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

DEFAULT_LIST = "scripts/nightly-tests.txt"
SOURCES = ("*.c", "*.cc", "*.cpp", "*.cxx", "*.h", "*.hpp", "*.rs", "*.py", "*CMakeLists.txt", "*.cmake")
NAME = re.compile(r"[\w./:\[\]-]+")
SECONDS = re.compile(r"(\d+(?:\.\d+)?) s\b")


def read_list(path: Path) -> tuple[list[str], list[str]]:
    """The tests that only the full tier runs, and the slow ones that stay in the quick tier."""
    nightly: list[str] = []
    kept: list[str] = []
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        words = line.split("#", 1)[0].split()
        if not words:
            continue
        target = nightly
        if words[0] == "keep":
            target, words = kept, words[1:]
        if len(words) != 1 or not NAME.fullmatch(words[0]):
            raise ValueError(f"{path}:{number}: expected one test name, or keep and one test name")
        if words[0] in nightly or words[0] in kept:
            raise ValueError(f"{path}:{number}: {words[0]} is there twice")
        target.append(words[0])
    return nightly, kept


def read_seconds(path: Path) -> dict[str, float]:
    """What the comment behind a listed test says it takes."""
    found: dict[str, float] = {}
    for line in path.read_text(encoding="utf-8").splitlines() if path.is_file() else []:
        test, _, comment = line.partition("#")
        if test.split() and (seconds := SECONDS.match(comment.strip())):
            found[test.split()[-1]] = float(seconds[1])
    return found


def share_of(tests: list[str], seconds: dict[str, float], number: int, count: int) -> list[int]:
    """One share's places in tests, from 1: a listed test goes where the least time is, the others go round in turn."""
    load = [0.0] * count
    shares: list[list[int]] = [[] for _ in range(count)]
    listed = [place for place, test in enumerate(tests, 1) if test in seconds]
    for place in sorted(listed, key=lambda place: -seconds[tests[place - 1]]):
        lightest = load.index(min(load))
        load[lightest] += seconds[tests[place - 1]]
        shares[lightest].append(place)
    lightest_first = sorted(range(count), key=load.__getitem__)
    for turn, place in enumerate(place for place, test in enumerate(tests, 1) if test not in seconds):
        shares[lightest_first[turn % count]].append(place)
    return sorted(shares[number - 1])


def ctest_plan(seconds: dict[str, float], share: str | None) -> str:
    """ctest's -I value for this share of the listing on stdin; without a share its CTestCostData.txt."""
    if share is None:
        return "".join(f"{test} 1 {cost:g}\n" for test, cost in seconds.items())
    number, count = (int(word) for word in share.split("/"))
    places = share_of([test["name"] for test in json.load(sys.stdin)["tests"]], seconds, number, count)
    # Without a number ctest would run every test.
    if not places:
        raise ValueError(f"share {share} has no test")
    # Start, end and stride 0: only the numbered tests.
    return "0,0,0," + ",".join(map(str, places)) + "\n"


def own_name(test: str) -> str:
    """The word that the test's source must have: Suite.Name, module::name and file.py::Class::name[case] end with it."""
    return re.split(r"::|\.", test.split("[", 1)[0])[-1]


def unknown(root: Path, tests: list[str]) -> list[str]:
    """Listed tests that no tracked source names, such as a renamed one."""
    listed = subprocess.run(
        ["git", "-c", f"safe.directory={root.as_posix()}", "-C", str(root), "grep", "-howE", r"\w{4,}", "--", *SOURCES],
        capture_output=True, text=True, encoding="utf-8", errors="replace", check=False,
    )  # fmt: skip
    if listed.returncode not in (0, 1):
        raise ValueError(f"git grep failed: {listed.stderr.strip()}")
    words = set(listed.stdout.split())
    return [test for test in tests if own_name(test) not in words]


def skip_arguments(runner: str, tests: list[str]) -> list[str]:
    if not tests:
        return []
    if runner == "ctest":
        # One expression: ctest reads only one -E.
        return ["^(" + "|".join(re.escape(test).replace(r"\-", "-") for test in tests) + ")$"]
    if runner == "cargo":
        return ["--exact", *(word for test in tests for word in ("--skip", test))]
    return [f"--deselect={test}" for test in tests]


def slow_tests(reports: list[Path], limit: float) -> list[tuple[float, str]]:
    found: dict[str, float] = {}
    for report in reports:
        for case in ET.parse(report).getroot().iter("testcase"):
            seconds = float(case.get("time") or 0)
            if seconds > limit:
                name = case.get("name", "")
                found[name] = max(seconds, found.get(name, 0))
    return sorted(((seconds, name) for name, seconds in found.items()), reverse=True)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path.cwd(), help="the repository")
    parser.add_argument("--list", type=Path, default=Path(os.environ.get("TEST_TIER_LIST") or DEFAULT_LIST), help="its list, from the root")
    actions = parser.add_subparsers(dest="action", required=True)
    skip = actions.add_parser("skip", help="print what TEST_TIER makes this runner leave out, one argument per line")
    skip.add_argument("runner", choices=("ctest", "cargo", "pytest"))
    share = actions.add_parser("share", help="read ctest --show-only=json-v1 and print the -I value of share K of N, which take equally long")
    share.add_argument("share", metavar="K/N")
    actions.add_parser("costs", help="print the list's seconds as ctest's CTestCostData.txt, so that the slowest tests start first")
    actions.add_parser("check", help="fail when the list names a test that no source has")
    slow = actions.add_parser("slow", help="name the slow tests of JUnit reports that the list does not have")
    slow.add_argument("reports", nargs="+", type=Path)
    slow.add_argument("--over", type=float, default=30, help="seconds")
    args = parser.parse_args()
    # Bash reads these lines on Windows too.
    if isinstance(sys.stdout, io.TextIOWrapper):
        sys.stdout.reconfigure(newline="\n")
    root = args.root.resolve()
    path = root / args.list
    try:
        tier = os.environ.get("TEST_TIER") or "full"
        if tier not in ("quick", "full"):
            raise ValueError(f"TEST_TIER must be quick or full, not {tier}")
        nightly, kept = read_list(path) if path.is_file() else ([], [])
        if args.action == "slow":
            for seconds, name in slow_tests(args.reports, args.over):
                if not any(own_name(test) == own_name(name) for test in (*nightly, *kept)):
                    print(f"{name}  # {seconds:.0f} s")
            return 0
        if lost := unknown(root, [*nightly, *kept]):
            raise ValueError(f"{args.list.as_posix()} names tests that no source has: {', '.join(lost)}")
        if args.action in ("share", "costs"):
            sys.stdout.write(ctest_plan(read_seconds(path), getattr(args, "share", None)))
        if args.action == "skip" and tier == "quick":
            print(f"Quick tests: {len(nightly)} slow one(s) wait for the nightly run ({args.list.as_posix()})", file=sys.stderr)
            for argument in skip_arguments(args.runner, nightly):
                print(argument)
    except (OSError, ValueError, ET.ParseError) as error:
        print(f"test tier: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
