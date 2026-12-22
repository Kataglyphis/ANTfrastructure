#!/usr/bin/env python3
"""Reject empty, failed or (with --no-skips) skipping test reports, and thin coverage, before CI accepts a leg."""

import argparse
import sys
import xml.etree.ElementTree as ET
from decimal import Decimal, InvalidOperation
from pathlib import Path

# ctest writes skipped, disabled and not-run tests as a status attribute beside or instead of <skipped>.
NOT_RUN_STATUSES = frozenset({"notrun", "disabled", "skipped"})


def not_run(case: ET.Element) -> bool:
    return case.find("skipped") is not None or case.get("status", "").lower() in NOT_RUN_STATUSES


def skipped_names(path: Path) -> list[str]:
    cases = ET.parse(path).getroot().iter("testcase")
    return [
        f"{path}: {case.get('classname', '')}.{case.get('name', '')}".rstrip(".").replace(": .", ": ")
        for case in cases
        if not_run(case)
    ]


def junit_passes(path: Path) -> int:
    root = ET.parse(path).getroot()
    suites = list(root.iter("testsuite"))
    if not suites:
        raise ValueError(f"{path}: no JUnit testsuite")
    cases = list(root.iter("testcase"))
    if not cases:
        raise ValueError(f"{path}: no tests ran")
    if any(int(suite.get(name, "0")) for suite in suites for name in ("failures", "errors")):
        raise ValueError(f"{path}: JUnit records failed or errored tests")
    passed = sum(not not_run(case) and case.find("failure") is None and case.find("error") is None for case in cases)
    if passed == 0:
        raise ValueError(f"{path}: every test was skipped or failed")
    if any(case.find(tag) is not None for case in cases for tag in ("failure", "error")):
        raise ValueError(f"{path}: JUnit contains failed or errored test cases")
    return passed


def coverage_percent(path: Path) -> Decimal:
    root = ET.parse(path).getroot()
    if root.tag != "coverage":
        raise ValueError(f"{path}: expected a Cobertura coverage report")
    valid = int(root.attrib["lines-valid"])
    covered = int(root.attrib["lines-covered"])
    if valid <= 0 or covered <= 0 or covered > valid:
        raise ValueError(f"{path}: no measured, covered package lines")
    return Decimal(covered) * 100 / Decimal(valid)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--junit", required=True, type=Path, action="append", help="a JUnit report; repeat for each")
    parser.add_argument("--coverage", type=Path, help="a Cobertura report; without it no coverage is checked")
    parser.add_argument("--min-coverage", default="0", help="minimum covered line percent, 0-100")
    parser.add_argument("--label", default="package", help="what the coverage report measures, for the verdict line")
    parser.add_argument("--no-skips", action="store_true", help="fail on any skipped, disabled or not-run testcase")
    args = parser.parse_args()
    skipped: list[str] = []
    try:
        floor = Decimal(args.min_coverage)
        if not floor.is_finite() or not 0 <= floor <= 100:
            raise ValueError("--min-coverage must be a finite number from 0 to 100")
        if floor and args.coverage is None:
            raise ValueError("--min-coverage needs --coverage")
        if args.no_skips:
            skipped = [name for path in args.junit for name in skipped_names(path)]
            # Named first: a report whose every case skipped fails below without its names.
            for name in skipped:
                print(f"test report check: skipped: {name}", file=sys.stderr)
        passed = sum(junit_passes(path) for path in args.junit)
        percent = coverage_percent(args.coverage) if args.coverage else None
        if percent is not None and percent < floor:
            raise ValueError(f"{args.coverage}: {percent:.2f}% is below the {floor}% floor")
    except (OSError, ET.ParseError, ValueError, KeyError, InvalidOperation) as exc:
        print(f"test report check failed: {exc}", file=sys.stderr)
        return 1
    if skipped:
        print(
            f"test report check failed: {len(skipped)} testcase(s) skipped under --no-skips",
            file=sys.stderr,
        )
        return 1
    verdict = f"test report check: {passed} passed"
    if len(args.junit) > 1:
        verdict += f" in {len(args.junit)} reports"
    if args.no_skips:
        verdict += ", none skipped"
    if percent is not None:
        verdict += f"; {args.label} coverage {percent:.2f}% (minimum {floor}%)"
    print(verdict)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
