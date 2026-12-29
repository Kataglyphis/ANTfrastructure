"""A push's scope for the mutation gate: the files and recipes its ranges change, which entries need a WebGPU adapter, pwsh, Gradle or the Windows lane, and the lines a run reports.

Does NOT cover a change that reaches a suite only through a file its command does not name, or a suite that needs a
WebGPU adapter without the marker line: that suite runs here and fails the push on a host without one.
See docs/mutation-gate.md#the-pre-push-hook
"""
from __future__ import annotations

import os
import re
import shlex
import shutil
import subprocess
from collections import Counter
from collections.abc import Callable, Iterable, Mapping, Sequence
from itertools import pairwise
from typing import TypeVar

from mutation_manifest import FRAGMENTS_REL, LEGACY_REL, load_at, load_tree_at
from mutation_shards import affordable, default_cost, load_costs

E = TypeVar("E", bound=Mapping[str, object])
_WEBGPU_MARKER = re.compile(r"^# mutation-gate: needs a WebGPU adapter$", re.MULTILINE)
# pwsh as its own word, bare or quoted in an argv list; a script named like test-pwsh.sh is not it.
_PWSH_WORD = re.compile(r"(?<![\w./-])pwsh(?![\w.-])")
_PWSH_MARKER = re.compile(r"\bt_skip_unless\b[^\n]*\bcommand -v pwsh\b")
_GRADLE_MARKER = re.compile(r"\bt_skip_unless\b[^\n]*\bgradle --version\b")
NEEDS_WEBGPU = "needs a WebGPU adapter"
NEEDS_PWSH = "needs pwsh, which this host lacks"
NEEDS_GRADLE = "needs gradle, which this host lacks"
OVER_BUDGET = "over this host's push budget"
COSTS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "mutation-costs.json")
_LANE_MARKER = re.compile(r"^# mutation-gate: runs on the Windows lane$", re.MULTILINE)
LANE_SUITES = os.path.join("windows", "scripts", "tests")
WINDOWS_LANE = "runs on the Windows lane"
ON_WINDOWS = os.name == "nt"
_FAILURE_LINE = re.compile(r"\bFAIL\b|^\s*not ok\b")
_RANGE = re.compile(r"[^\s.]+(?:\.[^\s.]+)*\.\.\.[^\s.]+(?:\.[^\s.]+)*")


def _git(root: str, *args: str) -> str:
    """git's stdout; a failure raises, because an empty diff would read as nothing to prove."""
    out = subprocess.run(["git", *args], cwd=root, capture_output=True, text=True, check=False)
    if out.returncode != 0:
        raise ValueError(f"git {' '.join(args)} failed: {out.stderr.strip() or out.returncode}")
    return out.stdout


def changed_files(root: str, base: str) -> set[str]:
    """Union of files committed since base, staged, and edited in the tree: --changed, the by-hand scope."""
    touched = set()
    for cmd in (["git", "diff", "--name-only", base + "...HEAD"],
                ["git", "diff", "--cached", "--name-only"],
                ["git", "diff", "--name-only"]):
        out = subprocess.run(cmd, cwd=root, capture_output=True, text=True, check=False)
        if out.returncode == 0:
            touched |= set(out.stdout.split())
    return touched


def touches(entry: Mapping[str, object], touched: Iterable[str]) -> bool:
    """By target or by test, a Windows suite passed to -Only included: a commit that only weakens a test touches no target."""
    test = str(entry["test"])
    suites = {f"{LANE_SUITES}/{name}".replace(os.sep, "/") for name in lane_suites(test)} if "-Only" in test else set()
    return any(path == entry["target"] or path in test or path in suites for path in touched)


def _changed_recipes(root: str, spec: str, manifest: str, entries: Sequence[E]) -> set[str]:
    """Ids of recipes added or edited in a range: a new recipe on old code touches neither target nor test."""
    base = _git(root, "merge-base", *spec.split("...", 1)).strip()
    # The hub's base may predate the split into fragments, so its manifest is read in whichever form it has.
    rows = load_tree_at(root, base) if manifest == FRAGMENTS_REL else load_at(root, base, manifest)
    known = {row["id"]: row for row in rows}
    return {str(e["id"]) for e in entries if known.get(e["id"]) != e}


def in_manifest(path: str, rel: str) -> bool:
    """Whether a changed path is the manifest: its file, a fragment under it, or the legacy file it replaced."""
    return path == rel or path.startswith(rel + "/") or (rel == FRAGMENTS_REL and path == LEGACY_REL)


def range_changes(entries: Sequence[E], ranges: Sequence[str], root: str, manifest: str) -> tuple[set[str], set[str]]:
    """(paths the committed <remote>...<local> ranges change, ids of recipes they add or edit)."""
    rel = os.path.relpath(manifest, root).replace(os.sep, "/")
    touched: set[str] = set()
    recipes: set[str] = set()
    for spec in ranges:
        if not _RANGE.fullmatch(spec):
            raise ValueError(f"--push-range takes <remote>...<local>, got {spec!r}")
        files = set(_git(root, "diff", "--name-only", "-z", spec).split("\0")) - {""}
        touched |= files
        if any(in_manifest(path, rel) for path in files):
            recipes |= _changed_recipes(root, spec, rel, entries)
    return touched, recipes


def _names_marked(test: str, root: str, marker: re.Pattern[str]) -> bool:
    """Whether a script the test command names carries the marker."""
    try:
        words = shlex.split(test)
    except ValueError:
        words = test.split()
    for word in words:
        path = os.path.join(root, word)
        if os.path.isfile(path):
            with open(path, encoding="utf-8", errors="replace") as fh:
                if marker.search(fh.read()):
                    return True
    return False


def needs_webgpu(test: str, root: str) -> bool:
    """Whether a script the test command names carries the marker line for a real WebGPU adapter."""
    return _names_marked(test, root, _WEBGPU_MARKER)


def needs_gradle(test: str, root: str) -> bool:
    """Whether a script the test command names demands Gradle, on a host that has none."""
    return shutil.which("gradle") is None and _names_marked(test, root, _GRADLE_MARKER)


def split_by(needs: Callable[[str, str], bool], entries: Sequence[E], root: str) -> tuple[list[E], list[E]]:
    """(entries to prove here, entries CI proves because their test needs what this host lacks), keeping manifest order."""
    verdict = {cmd: needs(cmd, root) for cmd in {str(e["test"]) for e in entries}}
    return ([e for e in entries if not verdict[str(e["test"])]],
            [e for e in entries if verdict[str(e["test"])]])


def needs_pwsh(test: str, root: str = ".") -> bool:
    """Whether the test command starts pwsh, or names a suite that requires it with t_skip_unless."""
    return bool(_PWSH_WORD.search(test)) or _names_marked(test, root, _PWSH_MARKER)


def host_has_pwsh() -> bool:
    """Whether pwsh is on PATH; recipes name harness suites only (test-mutation-pester-targets.sh), so Pester never matters."""
    return shutil.which("pwsh") is not None


def entry_needs_pwsh(entry: E, root: str = ".") -> bool:
    """Whether the entry needs pwsh: its test starts it, or its target is PowerShell, which the parse check reads with pwsh."""
    target = str(entry.get("target", ""))
    return target.endswith((".ps1", ".psm1", ".psd1")) or needs_pwsh(str(entry["test"]), root)


def split_pwsh(entries: Sequence[E], root: str, pwsh_here: Callable[[], bool]) -> tuple[list[E], list[E]]:
    """(entries to prove here, pwsh entries CI proves); asks the host only when an entry needs pwsh."""
    verdict = {id(e): entry_needs_pwsh(e, root) for e in entries}
    wanting = [e for e in entries if verdict[id(e)]]
    if not wanting or pwsh_here():
        return list(entries), []
    return [e for e in entries if not verdict[id(e)]], wanting


def refuse_without_pwsh(entries: Sequence[E], root: str, say: Callable[[str], None]) -> bool:
    """Name the tests that start pwsh on a host without it; run, each would exit 127, a vacuous bite."""
    _here, wanting = split_pwsh(entries, root, host_has_pwsh)
    if wanting:
        # The commit hook reruns its sample in the image on this line (CON279).
        say(f"FAIL: pwsh is not on PATH, so {len(wanting)} selected test(s) cannot run here: "
            + ", ".join(str(e["id"]) for e in wanting))
    return bool(wanting)


def split_budget(entries: Sequence[E], budget: int | None, table: str = COSTS) -> tuple[list[E], list[E]]:
    """(entries of the cheapest test commands that fit the budget, the rest); the cost table counts CI-runner seconds."""
    if budget is None or not entries:
        return list(entries), []
    costs = load_costs(table)
    fallback = default_cost(costs)
    counts = Counter(str(e["test"]) for e in entries)
    here = affordable({cmd: costs.get(cmd, fallback).baseline + costs.get(cmd, fallback).per_entry * n
                       for cmd, n in counts.items()}, budget)
    return [e for e in entries if e["test"] in here], [e for e in entries if e["test"] not in here]


def set_aside(entries: Sequence[E], root: str, refuse: Callable[[list[E]], tuple[list[E], int]],
              say: Callable[[str], None], budget: int | None = None) -> tuple[list[E], list[E], int]:
    """(entries to prove here, entries CI proves, refuse's code); pwsh ones leave before the parse check, which needs pwsh."""
    here, pwsh = split_pwsh(entries, root, host_has_pwsh)
    runnable, refused_rc = refuse(here)
    runnable, webgpu = split_by(needs_webgpu, runnable, root)
    runnable, gradle = split_by(needs_gradle, runnable, root)
    runnable, over = split_budget(runnable, budget)
    for line in (delegated_lines(webgpu, NEEDS_WEBGPU) + delegated_lines(pwsh, NEEDS_PWSH)
                 + delegated_lines(gradle, NEEDS_GRADLE) + delegated_lines(over, OVER_BUDGET)):
        say(line)
    return runnable, webgpu + pwsh + gradle + over, refused_rc


def delegated_lines(delegated: Sequence[E], why: str = NEEDS_WEBGPU) -> list[str]:
    """One line per suite handed to CI, and the by-hand proof of the same entries."""
    if not delegated:
        return []
    counts = Counter(str(e["test"]) for e in delegated)
    lines = [f"  delegated {n} entr(ies) to CI, {why}: {cmd}" for cmd, n in sorted(counts.items())]
    # No image of the family carries Gradle's command.
    image = "" if why == NEEDS_GRADLE else 'bash linux/scripts/run-in-ci-image.sh "$PWD" -- '
    lines.append('  by hand: ' + image + 'python3 docs/scripts/verify_mutations.py '
                 + " ".join(f"--only {e['id']}" for e in delegated[:3])
                 + (" ..." if len(delegated) > 3 else ""))
    return lines


def coverage_line(proved: int, selected: int, delegated: int, skipped: int, total: int) -> str:
    """The run's real coverage; only proving every manifest entry may call itself whole."""
    if proved == total:
        return f"coverage: proved {proved} of {total}: the whole manifest"
    return (f"coverage: proved {proved} of {selected} selected; {delegated} delegated to CI, {skipped} skipped by this host; "
            f"the manifest holds {total}, and only a full run proves them all")


def output_excerpt(output: str) -> str:
    """The first and last lines, and the failures reported between them, each with the line that says why."""
    lines = [line for line in output.strip().splitlines() if line.strip()]
    middle = lines[3:-3]
    reported = {index + step for index, line in enumerate(middle) if _FAILURE_LINE.search(line) for step in (0, 1)}
    failed = [line for index, line in enumerate(middle) if index in reported][:6]
    excerpt = lines if len(lines) <= 6 else [*lines[:3], "...", *failed, *lines[-3:]]
    return " | ".join(line[:500] for line in excerpt) or "<empty>"


def lane_suites(test: str) -> list[str]:
    """The suite file names an Invoke-Tests.ps1 or Invoke-HarnessSuite.ps1 command passes to -Only."""
    try:
        words = shlex.split(test)
    except ValueError:
        words = test.split()
    names: list[str] = []
    for flag, value in pairwise(words):
        if flag == "-Only":
            names += [n for n in value.split(",") if n]
    return names


def on_windows_lane(test: str, root: str) -> bool:
    """Whether a suite the command names carries the lane marker."""
    for name in lane_suites(test):
        path = os.path.join(root, LANE_SUITES, name)
        if os.path.isfile(path):
            with open(path, encoding="utf-8", errors="replace") as fh:
                if _LANE_MARKER.search(fh.read()):
                    return True
    return False


def split_lane(entries: Sequence[E], root: str) -> tuple[list[E], list[E]]:
    """(entries any host proves, Windows-lane entries), keeping manifest order."""
    verdict = {cmd: on_windows_lane(cmd, root) for cmd in {str(e["test"]) for e in entries}}
    return ([e for e in entries if not verdict[str(e["test"])]],
            [e for e in entries if verdict[str(e["test"])]])


def lane_selection(entries: Sequence[E], root: str, windows_lane: bool, on_windows: bool,
                   say: Callable[[str], None]) -> tuple[list[E], list[E]]:
    """(entries to prove here, entries the Windows job proves); --windows-lane keeps only the lane's, off Windows none run."""
    common, lane = split_lane(entries, root)
    if windows_lane:
        return lane, []
    if on_windows or not lane:
        return list(entries), []
    for cmd in sorted({str(e["test"]) for e in lane}):
        n = sum(1 for e in lane if str(e["test"]) == cmd)
        say(f"  delegated {n} entr(ies) to the Windows job, {WINDOWS_LANE}: {cmd}")
    return common, lane


def flag_clash(in_place: bool, setup_script: str | None, workspace_root: str | None,
               windows_lane: bool, delegate_webgpu: bool, shard: str | None, push_budget: int | None = None) -> str | None:
    """Name the first flag combination verify_mutations.py refuses, or None."""
    for clash, message in (
        (in_place and setup_script, "--setup-script requires disposable mirrors; omit --in-place"),
        (in_place and workspace_root, "--workspace-root requires disposable mirrors; omit --in-place"),
        (windows_lane and not ON_WINDOWS, "--windows-lane runs Pester and Win32 suites, which need a Windows host"),
        (delegate_webgpu and shard, "--delegate-webgpu with --shard: CI is what the entries are delegated to"),
        (push_budget is not None and not delegate_webgpu, "--push-budget hands entries to CI, so it needs --delegate-webgpu"),
    ):
        if clash:
            return message
    return None
