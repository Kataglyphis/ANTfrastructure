#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""The gpu-packages workflow convention: a repository's workflows do what its .github/gpu-packages.json names.

See docs/gpu-hand-receipts.md#what-the-lint-compares
Not covered: what an upload holds, a name that a script makes up, and what a repository's own check on the GPU really does.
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
OWN_CANDIDATE = re.compile(r"\$\{\{ *(?:matrix|inputs)\.candidate *\}\}")
CHOICE = re.compile(r"\$\{\{[^'|]*&& *'([^']*)' *\|\| *'([^']*)' *\}\}")
UPLOAD = re.compile(r"actions/upload-artifact(?:/merge)?@.*", re.IGNORECASE)
# These take a name too, but it is what they read, or the title of a release.
NO_UPLOAD = re.compile(r"actions/download-artifact@.*|.*/release-publish\.yml@.*", re.IGNORECASE)
UPLOAD_KEY = re.compile(r"name|.*artifact-name", re.IGNORECASE)
# The folder of sources that a licence wants beside the packages. It holds no package, and a release has to collect it.
SOURCES = re.compile(r".*/source-offer\*?(?:/\*{0,2})?")
# What gives a GPU package away: a word of its name, or a column of the package list.
GPU_NAME = re.compile(
    r"gpu|nvidia|cuda|rocm|migraphx|directml|(?<![a-z0-9])amd(?![a-z0-9])|\.(?:release|vendor|variant|provider)\b",
    re.IGNORECASE,
)
# gh takes an option with its value before the word that says what to do.
OPTIONS = r"""(?:-\S+\s+(?:(?:"[^"]*"|'[^']*'|\$\{\{.*?\}\}|[^-\s]\S*)\s+)?)*"""
OWN_RELEASE = re.compile(rf"^[^#]*(?:\bgh\s+{OPTIONS}release\s+{OPTIONS}(?:create|upload)\b|/action-gh-release@|/release-action@)")
RELEASES_API = re.compile(r"^[^#]*\bgh\s+api\s.*/releases\b")
# gh api writes when it is told to, and by itself as soon as it has a field.
METHOD = re.compile(r"\s(?:-X|--method)[\s=]*[\"']?(\w+)")
FIELD = re.compile(r"\s(?:-[fF]|--field|--raw-field|--input)")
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


def kept_out(name: str) -> bool:
    """Whether no release takes an upload of this name, whatever its expressions become."""
    words = importlib.import_module("gpu_packages").UNRELEASED
    texts = [(EXPRESSION.sub(" ", name),)]
    for part in EXPRESSION.findall(name):
        if OWN_CANDIDATE.fullmatch(part):
            return True
        if choice := CHOICE.fullmatch(part):
            texts.append(choice.groups())
    return any(all(any(word in text.casefold() for word in words) for text in both) for both in texts)


def ships_as(name: str, releases: list[str]) -> str:
    """What the name gives an upload out for: a package that the repository ships, any GPU package, or nothing."""
    if kept_out(name):
        return ""
    fixed = EXPRESSION.split(name)
    pattern = re.compile(".*".join(re.escape(part) for part in fixed), re.IGNORECASE)
    for release in releases:
        if release.casefold() in name.casefold() or (fixed[0] and pattern.fullmatch(release)):
            return release
    return "a GPU package" if GPU_NAME.search(name) else ""


def check_candidate(call: Call, clean_host: list[str]) -> Iterator[Finding]:
    """A step that uploads or checks a candidate calls it by the name that the later steps make up."""
    if not CANDIDATE.fullmatch(call.candidate or ""):
        yield call.fault(f"job '{call.job}' calls the candidate {call.candidate!r}; the hand command and the promotion look "
                         "for ${{ matrix.candidate }}-attempt-${{ github.run_attempt }} and the scope's suffix")
    if call.hub == "clean-host.yml" and not clean_host:
        yield call.fault(f"{CONFIG} does not say under clean-host what the commands of job '{call.job}' must start")


def upload_fault(call: Call, key: str, text: str, releases: list[str], *, beside: bool) -> str:
    """What is wrong with one input of a call, or nothing."""
    ours = UPLOAD.fullmatch(call.uses) or call.hub or call.uses.startswith("./")
    upload = ours and UPLOAD_KEY.fullmatch(key)
    if upload and not text:
        return "writes the name of an upload over several lines, where no rule reads it"
    taken = ships_as(text, releases) if key.casefold().endswith("name") else ""
    if taken or (upload and beside and not kept_out(text)):
        return (f"uploads {text!r}, which a release can take for {taken or 'a GPU package'}; only gpu-promote.yml gives such a "
                "name, so put candidate, unverified or inventory-only into this one")
    if beside and key.startswith("overwrite") and text != "false":
        return f"has {key}: {text}, so it can replace an upload that a receipt names"
    return ""


def check_uploads(call: Call, releases: list[str], *, beside: bool) -> Iterator[Finding]:
    """The names that a call gives to uploads; beside a candidate, each one must keep the releases away."""
    given = call.given
    if UPLOAD.fullmatch(call.uses):
        if SOURCES.fullmatch(given.get("path", "")):
            return
        given = {"name": "artifact", **given}
    for key, text in given.items():
        if why := upload_fault(call, key, text, releases, beside=beside):
            yield call.fault(f"job '{call.job}' {why}")


def check_groups(rel: str, doc: dict[str, Any], names: list[str]) -> Iterator[Finding]:
    """The concurrency groups of a workflow that builds or checks these candidates; a composite action has none."""
    wanted = (*GROUP, ".suffix") if any(".suffix" in name for name in names) else GROUP
    for name, (job, _line) in doc.get("jobs", ({}, 0))[0].items():
        if not isinstance(job, dict) or not {"strategy", "concurrency"} <= job.keys():
            continue
        group, line = job["concurrency"]
        group, line = group.get("group", ("", line)) if isinstance(group, dict) else (group, line)
        if missing := [part for part in wanted if part not in str(group)]:
            yield rel, CHECK, name, line, (f"the concurrency group of job '{name}' lacks {', '.join(missing)}, "
                                           "so one variant or call can cancel another")


def entry(path: Path, line: int) -> str:
    """The key and value that start in that line, with the folded text that the gate's reader drops."""
    first, *rest = path.read_text(encoding="utf-8").splitlines()[line - 1:]
    indent = len(first) - len(first.lstrip())
    return "\n".join([first, *itertools.takewhile(lambda text: len(text) - len(text.lstrip()) > indent, rest)])


def condition_faults(asked: str, needs: list[str], promotion: str) -> Iterator[str]:
    """How this if: lets a job go on although one of its needs did not succeed."""
    plain = re.sub(r"(?m)(?:^|\s)#.*|^\s*if:\s*(?:[>|][+-]?)?|\$\{\{|\}\}|[\s\"]", "", asked)
    plain = re.sub(r"\['([\w-]+)'\]", r".\1", plain).casefold()
    if not re.search(r"\b(?:always|cancelled|failure|success)\(\)", plain):
        return  # GitHub then asks for the success of every need by itself.
    results = {need: f"needs.{need.casefold()}.result==" for need in needs}
    promoted = f"{results[promotion]}'success'"
    plain = plain.replace(f"({promoted}||(inputs.dry-run&&{results[promotion]}'skipped'))", promoted)
    plain = plain.replace("!cancelled()", "true")
    if loose := re.search(r"\|\||!(?!=)|(?:always|failure)\(\)", plain):
        yield f"has {loose[0]} outside the dry-run form of docs/gpu-hand-receipts.md#promote-the-packages"
        return
    terms = re.sub(r"[()]", "", plain).split("&&")
    for need, result in results.items():
        if f"{result}'success'" not in terms:
            yield f"does not ask for needs.{need}.result == 'success'"


def check_publish(root: Path, job: dict[str, Any], call: Call, promotion: str) -> Iterator[Finding]:
    """A job that publishes waits for the promotion."""
    needs = job.get("needs", ([], 0))[0]
    needs = [needs] if isinstance(needs, str) else needs
    if promotion not in needs:
        missing = f"'{promotion}'" if promotion else "a job of the same file that calls gpu-promote.yml"
        yield call.fault(f"job '{call.job}' publishes without a need of {missing}")
    elif "if" in job:
        for why in condition_faults(entry(root / call.rel, job["if"][1]), needs, promotion):
            yield call.fault(f"the if: of job '{call.job}' {why}")


def commands(text: str) -> Iterator[tuple[int, str]]:
    """Each line with its number; a backslash at the end takes the next line in."""
    start, parts = 1, []
    for line, part in enumerate(text.splitlines(), 1):
        start = start if parts else line
        parts.append(part.removesuffix("\\"))
        if not part.endswith("\\"):
            yield start, " ".join(parts)
            parts = []
    if parts:
        yield start, " ".join(parts)


def makes_release(command: str) -> bool:
    """Whether the line makes a release or puts a file into one, past the hub's release-publish.yml."""
    if OWN_RELEASE.search(command):
        return True
    method = METHOD.search(command)
    writes = method[1].upper() != "GET" if method else FIELD.search(command)
    return bool(writes and RELEASES_API.search(command))


def check_release(root: Path, documents: dict[str, dict[str, Any]], found: list[Call]) -> Iterator[Finding]:
    """A repository that ships GPU packages files their receipts, promotes them and releases nothing without them."""
    wanted = {name: f"${{{{ inputs.{name} }}}}" for name in RECEIPT_INPUTS}
    filing = [call.given for call in found if call.rel == RECEIPT and call.hub == "gpu-receipt.yml"]
    if filing != [wanted]:
        yield RECEIPT, CHECK, "-", 0, f"it must hand {', '.join(RECEIPT_INPUTS)} on to the hub's gpu-receipt.yml"
    for rel in documents:
        for line, text in commands((root / rel).read_text(encoding="utf-8")):
            if makes_release(text):
                yield rel, CHECK, "-", line, "a release of its own waits for no promotion; use the hub's release-publish.yml"
    promotions = {call.rel: call.job for call in found if call.hub == "gpu-promote.yml"}
    if not promotions:
        yield CONFIG, CHECK, "-", 0, "no job calls gpu-promote.yml, so a release never gets these packages"
        return
    for call in found:
        # Every stage but check publishes, also one that an expression names.
        if call.hub == "release-publish.yml" and call.given.get("stage") != "check":
            yield from check_publish(root, documents[call.rel]["jobs"][0][call.job][0], call, promotions.get(call.rel, ""))


def check_gpu_packages(root: Path, documents: dict[str, dict[str, Any]]) -> list[Finding]:
    """The findings of a repository with a package list; the others have no GPU packages."""
    if not (root / CONFIG).is_file():
        return []
    config = importlib.import_module("gpu_packages")
    try:
        packages = config.load(root)
        findings = [(CONFIG, CHECK, "-", 0, why) for why in missing_scripts(root, packages)]
        findings += [(CONFIG, CHECK, "-", 0, f"the pinned hub lacks {what}") for what in config.lacking(root, packages.hub)]
    except (OSError, KeyError, TypeError, ValueError) as error:
        return [(CONFIG, CHECK, "-", 0, str(error))]
    releases = [row.release for row in packages.packages.values() if row.release]
    found = [call for rel, doc in documents.items() for call in calls(rel, doc)]
    candidates = {rel: [call.candidate for call in found if call.rel == rel and call.candidate is not None] for rel in documents}
    # A composite action runs in its caller's job, so the caller's uploads stand beside its candidate too.
    actions = {"./" + rel.rpartition("/")[0] for rel, names in candidates.items() if names}
    beside = {call.rel for call in found if candidates[call.rel] or call.uses in actions}
    for call in found:
        if call.candidate is not None:
            findings += check_candidate(call, packages.clean_host)
        elif not NO_UPLOAD.fullmatch(call.uses):
            findings += check_uploads(call, releases, beside=call.rel in beside)
    for rel, names in candidates.items():
        findings += check_groups(rel, documents[rel], names) if names else []
    return findings + (list(check_release(root, documents, found)) if releases else [])
