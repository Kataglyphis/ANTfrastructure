#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""The gpu-packages workflow convention: a repository's workflows do what its .github/gpu-packages.json names.

See docs/gpu-hand-receipts.md#what-the-lint-compares
Not covered: what a repository's own check on the GPU really does.
"""
from __future__ import annotations

import importlib
import itertools
import re
import shlex
import sys
from collections.abc import Iterator
from pathlib import Path
from typing import Any, NamedTuple

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "shared/python"))

CHECK = "gpu-packages"
CONFIG = ".github/gpu-packages.json"
RECEIPT = ".github/workflows/gpu-receipt.yml"
RECEIPT_INPUTS = ("run-id", "variant", "receipt", "results")
HUB = re.compile(
    r"(?:Kataglyphis/ANTfrastructure|\./third_party/ANTfrastructure)/\.github/(?:actions|workflows)/([^@/]+)(?:@.*)?",
    re.IGNORECASE,
)
# The hand command and the promotion build the same name from the table.
CANDIDATE = re.compile(
    r"\$\{\{ (?:matrix|inputs)\.candidate \}\}-attempt-\$\{\{ github\.run_attempt \}\}"
    r"(?:\$\{\{ (?:needs\.[\w-]+\.outputs|inputs)\.suffix \}\})?"
)
EXPRESSION = re.compile(r"\$\{\{.*?\}\}")
# What tells two jobs of a GPU matrix apart; the scope's suffix comes on top where the candidate's name has it.
GROUP = ("github.workflow", "github.ref", "matrix.variant")
Finding = tuple[str, str, str, int, str]


class Call(NamedTuple):
    """A step or job that uses an action or a workflow."""

    rel: str
    line: int
    job: str
    uses: str
    given: dict[str, str]

    @property
    def hub(self) -> str:
        """The hub's action or workflow it names, or nothing."""
        found = HUB.fullmatch(self.uses)
        return found[1] if found else ""

    @property
    def candidate(self) -> str | None:
        """The candidate that the call uploads or checks; none for another call."""
        if self.hub == "upload-gpu-candidate":
            return self.given.get("name", "")
        if self.hub == "windows-clean-host.yml" or (self.hub == "clean-host.yml" and "gpu-vendor" in self.given):
            return self.given.get("artifact", "")
        return None

    def fault(self, why: str) -> Finding:
        return self.rel, CHECK, self.job, self.line, why


def calls(rel: str, doc: dict[str, Any]) -> Iterator[Call]:
    """Every call of one workflow or composite action."""
    jobs = doc.get("jobs", (None, 0))[0]
    owners = {name: job for name, (job, _line) in jobs.items()} if isinstance(jobs, dict) else {}
    if isinstance(runs := doc.get("runs", (None, 0))[0], dict):
        owners["runs"] = runs
    for name, owner in owners.items():
        if not isinstance(owner, dict):
            continue
        steps = owner.get("steps", (None, 0))[0]
        for node in (owner, *(steps if isinstance(steps, list) else ())):
            uses, line = node.get("uses", (None, 0)) if isinstance(node, dict) else (None, 0)
            if isinstance(uses, str):
                given = node.get("with", (None, 0))[0]
                texts = given.items() if isinstance(given, dict) else ()
                yield Call(rel, line, name, uses, {key: text for key, (text, _line) in texts if isinstance(text, str)})


def missing_scripts(root: Path, packages: Any) -> Iterator[str]:
    """What the package list calls and the repository does not have; a submodule may not be checked out."""
    named = [(name, shlex.split(row.profile)) for name, row in packages.packages.items()]
    for name, words in [*named, ("results", [packages.results])]:
        for word in words:
            if word.endswith((".sh", ".py", ".ps1")) and not word.startswith("third_party/") and not (root / word).is_file():
                yield f"{name} names {word}, which is not there"


def check_call(call: Call, releases: list[str]) -> list[Finding]:
    """One call against the names of the package list."""
    if call.candidate is not None and not CANDIDATE.fullmatch(call.candidate):
        return [call.fault(f"job '{call.job}' calls the candidate {call.candidate!r}; the hand command and the promotion look "
                           "for ${{ matrix.candidate }}-attempt-${{ github.run_attempt }} and the scope's suffix")]
    if call.uses.startswith("actions/upload-artifact@"):
        name = call.given.get("name", "")
        pattern = ".*".join(re.escape(part) for part in EXPRESSION.split(name))
        taken = [release for release in releases if EXPRESSION.sub("", name) and re.fullmatch(pattern, release)]
        if taken:
            return [call.fault(f"job '{call.job}' uploads {name!r}, which can be {taken[0]}; only gpu-promote.yml gives a "
                               "GPU package the name that a release collects")]
    return []


def check_groups(rel: str, doc: dict[str, Any], names: list[str]) -> Iterator[Finding]:
    """The concurrency groups of a workflow that builds or checks these candidates."""
    wanted = (*GROUP, *([".suffix"] if any(".suffix" in name for name in names) else []))
    for name, (job, _line) in doc["jobs"][0].items() if names else ():
        if not isinstance(job, dict) or not {"strategy", "concurrency"} <= job.keys():
            continue
        group, line = job["concurrency"]
        group, line = group.get("group", ("", line)) if isinstance(group, dict) else (group, line)
        if missing := [part for part in wanted if part not in str(group)]:
            yield rel, CHECK, name, line, (f"the concurrency group of job '{name}' lacks {', '.join(missing)}, "
                                           "so one variant or call can cancel another")


def condition(path: Path, line: int) -> str:
    """The if: that starts in that line, with the folded text that the gate's reader drops."""
    first, *rest = path.read_text(encoding="utf-8").splitlines()[line - 1:]
    indent = len(first) - len(first.lstrip())
    return "\n".join([first, *itertools.takewhile(lambda text: len(text) - len(text.lstrip()) > indent, rest)])


def check_release(root: Path, documents: dict[str, dict[str, Any]], found: list[Call]) -> list[Finding]:
    """A repository that ships GPU packages files their receipts, promotes them and releases nothing without them."""
    wanted = {name: f"${{{{ inputs.{name} }}}}" for name in RECEIPT_INPUTS}
    filing = [call.given for call in found if call.rel == RECEIPT and call.hub == "gpu-receipt.yml"]
    findings = []
    if filing != [wanted]:
        findings.append((RECEIPT, CHECK, "-", 0, f"it must hand {', '.join(RECEIPT_INPUTS)} on to the hub's gpu-receipt.yml"))
    promotions = {call.rel: call.job for call in found if call.hub == "gpu-promote.yml"}
    if not promotions:
        findings.append((CONFIG, CHECK, "-", 0, "no job calls gpu-promote.yml, so a release never gets these packages"))
    for call in found:
        if call.hub != "release-publish.yml" or call.given.get("stage") != "publish" or call.rel not in promotions:
            continue
        promotion, job = promotions[call.rel], documents[call.rel]["jobs"][0][call.job][0]
        needs = job.get("needs", ([], 0))[0]
        needs = [needs] if isinstance(needs, str) else needs
        if promotion not in needs:
            findings.append(call.fault(f"job '{call.job}' publishes without a need of '{promotion}'"))
        elif "if" in job:
            asked = condition(root / call.rel, job["if"][1])
            findings += [call.fault(f"the if: of job '{call.job}' does not ask for needs.{need}.result == 'success'")
                         for need in needs if f"needs.{need}.result == 'success'" not in asked]
            if re.search(rf"(?<!inputs\.dry-run && )needs\.{promotion}\.result == 'skipped'", asked):
                findings.append(call.fault(f"job '{call.job}' takes a skipped '{promotion}' outside a dry run"))
    return findings


def check_gpu_packages(root: Path, documents: dict[str, dict[str, Any]]) -> list[Finding]:
    """The findings of a repository with a package list; the others have no GPU packages."""
    if not (root / CONFIG).is_file():
        return []
    try:
        packages = importlib.import_module("gpu_packages").load(root)
        findings = [(CONFIG, CHECK, "-", 0, why) for why in missing_scripts(root, packages)]
    except (OSError, KeyError, TypeError, ValueError) as error:
        return [(CONFIG, CHECK, "-", 0, str(error))]
    releases = [row.release for row in packages.packages.values() if row.release]
    found = [call for rel, doc in documents.items() for call in calls(rel, doc)]
    for call in found:
        findings += check_call(call, releases)
    for rel, doc in documents.items():
        findings += check_groups(rel, doc, [call.candidate for call in found if call.rel == rel and call.candidate])
    return findings + (check_release(root, documents, found) if releases else [])
