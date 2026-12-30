# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""fleet-health's jobs close to their time limit: the minutes come from GitHub, the limits from the workflow files.
A job whose limit cannot be read from the files is counted, never graded; see docs/fleet-health.md#tight-jobs"""

from __future__ import annotations

import datetime as dt
import functools
import os
import re
from collections.abc import Iterator
from pathlib import Path
from typing import Any

import develop_red
import verify_workflow_conventions as workflows
from fleet_health_github import (
    CODE,
    HUB,
    LOWER,
    OWNER,
    PAGE,
    Metrics,
    get,
    guarded,
    rec,
)

METRIC = "ci.tight_jobs"
TIGHT = 0.85
# One run says little: the same job takes half as long again on a slow runner.
RUNS = 3
# GitHub's own limit for a job that names none.
DEFAULT = "360"
FOLDER = ".github/workflows"
# Minutes past its limit that a job may show: GitHub still stops it then.
GRACE = 5
EXPRESSION = re.compile(r"\$\{\{.*?\}\}")
Inputs = dict[str, str]


@functools.cache
def load(path: Path) -> Any:
    """A workflow file as verify_workflow_conventions reads it, or None when it cannot be read."""
    try:
        return workflows.load_yaml(path)
    except (OSError, UnicodeError, workflows.ParseError):
        return None


def below(node: Any, *keys: str) -> Any:
    """The value under nested keys, or None."""
    for key in keys:
        node = workflows.value(node, key)
    return node


def resolved(raw: object, inputs: Inputs) -> str:
    """A value with a plain `${{ inputs.name }}` replaced by what the caller gave."""
    text = "" if raw is None else str(raw).strip()
    ref = re.fullmatch(r"\$\{\{\s*inputs\.([\w-]+)\s*\}\}", text)
    return inputs.get(ref[1], "") if ref else text


def limits(raw: object, inputs: Inputs) -> list[float]:
    """Every limit in minutes a timeout-minutes value can mean: one for a number, two for `a && 180 || 120`."""
    text = resolved(raw, inputs)
    if re.fullmatch(r"\d+(\.\d+)?", text):
        return [float(text)]
    # A matrix value is written nowhere that a reader of one line finds it.
    if "matrix." in text:
        return []
    return sorted(float(n) for n in re.findall(r"(?:&&|\|\|)\s*(\d+)\b", text))


def job_pattern(job_id: str, spec: Any) -> str:
    """The names GitHub gives a job: an expression can be anything, and a matrix may add its values, cut off with dots."""
    raw = str(below(spec, "name") or job_id)
    return ".*?".join(re.escape(part) for part in EXPRESSION.split(raw)) + r"(?: \(.*?(?:\)|\.\.\.))?"


def call_inputs(doc: Any, given: Any, outer: Inputs) -> Inputs:
    """The inputs of a called workflow: its defaults, then what the calling job passes."""
    declared = below(doc, "on", "workflow_call", "inputs")
    found = {name: str(below(declared, name, "default") or "") for name in declared} if isinstance(declared, dict) else {}
    passed = {name: resolved(below(given, name), outer) for name in given} if isinstance(given, dict) else {}
    return {**found, **passed}


def job_limits(repo: Path, hub: Path, file: Path, name: str, inputs: Inputs) -> tuple[str, list[float]] | None:
    """(where the job is defined in the repository, its possible limits) for a job name such as `lane / build (x64)`."""
    jobs = below(load(file), "jobs")
    label = f"{file.name}: {name}"
    # A name made of expressions fits every job, so the fits with the most fixed characters count, all of them.
    fits: dict[int, list[tuple[str, list[float]]]] = {}
    for job_id in jobs if isinstance(jobs, dict) else ():
        spec = below(jobs, job_id)
        found = one_job(repo, hub, file, (job_pattern(job_id, spec), spec), name, inputs)
        if found:
            fixed = len(EXPRESSION.sub("", str(below(spec, "name") or job_id)))
            fits.setdefault(fixed, []).append((label if found[0] is None else found[0], found[1]))
    if not fits:
        return None
    best = fits[max(fits)]
    return best[0][0], sorted({limit for _, possible in best for limit in possible})


def one_job(repo: Path, hub: Path, file: Path, job: tuple[str, Any], name: str,
            inputs: Inputs) -> tuple[str | None, list[float]] | None:
    """One job's possible limits when its pattern fits the name, with the label of the repository's workflow it calls."""
    pattern, spec = job
    uses = str(below(spec, "uses") or "")
    if not uses:
        fits = re.fullmatch(pattern, name)
        return (None, limits(below(spec, "timeout-minutes") or DEFAULT, inputs)) if fits else None
    inner = re.fullmatch(pattern + r" / (.+)", name)
    in_hub = uses.startswith(f"{OWNER}/{HUB}/{FOLDER}/")
    if not inner or not (in_hub or uses.startswith("./")):
        return None
    root = hub if in_hub else file.parents[2]
    called = root / FOLDER / os.path.basename(uses.partition("@")[0])
    found = job_limits(repo, hub, called, inner[1], call_inputs(load(called), below(spec, "with"), inputs))
    # A lane has one name, whoever calls it; the hub's half belongs to the repository's job that calls it.
    return (found[0] if root == repo else None, found[1]) if found else None


def recent_jobs(client: develop_red.Client, repo: str, workflow_id: int) -> Iterator[tuple[str, float]]:
    """(name, minutes) of every job in a workflow's newest develop runs, the cancelled included: a limit cancels."""
    listed = get(client, f"/repos/{OWNER}/{repo}/actions/workflows/{workflow_id}/runs"
                         f"?branch=develop&status=completed&per_page={PAGE}")["workflow_runs"]
    ran = [r for r in listed if r["event"] in develop_red.EVENTS and r["conclusion"] != "skipped"]
    for run in sorted(ran, key=lambda r: r["id"], reverse=True)[:RUNS]:
        for page in range(1, 11):
            answer = get(client, f"/repos/{OWNER}/{repo}/actions/runs/{run['id']}/jobs?filter=latest&per_page={PAGE}&page={page}")
            for job in answer["jobs"]:
                # Without a runner a job only waited, until somebody cancelled its run.
                if job["conclusion"] != "skipped" and job.get("runner_id") and job.get("completed_at"):
                    start, end = (dt.datetime.fromisoformat(job[key]) for key in ("started_at", "completed_at"))
                    yield job["name"], (end - start).total_seconds() / 60
            if page * PAGE >= answer["total_count"]:
                break


def tight_jobs(client: develop_red.Client, repo: str, checkout: str, hub: str) -> Metrics:
    """The jobs that took at least TIGHT of their time limit in one of their workflow's newest runs."""
    def collect() -> Metrics:
        root, hub_root = Path(checkout), Path(hub)
        tight: dict[str, tuple[float, float]] = {}
        unread: set[str] = set()
        listed = get(client, f"/repos/{OWNER}/{repo}/actions/workflows?per_page={PAGE}")["workflows"]
        for workflow in (w for w in listed if w.get("state") == develop_red.ACTIVE):
            for name, used in recent_jobs(client, repo, workflow["id"]):
                found = job_limits(root, hub_root, root / workflow["path"], name, {})
                # Far past every limit means that the file has changed since that run.
                if not found or not found[1] or used > found[1][-1] + GRACE:
                    unread.add(f"{os.path.basename(workflow['path'])}: {name}")
                    continue
                label, possible = found
                # Of two possible limits a job had one that it did not pass; the smaller such one warns early.
                limit = next((n for n in possible if used <= n), possible[-1])
                if used >= TIGHT * limit and used / limit > tight.get(label, (0, 1))[0] / tight.get(label, (0, 1))[1]:
                    tight[label] = (used, limit)
        row = rec(len(tight), "jobs", LOWER, CODE,
                  f"jobs of the last {RUNS} develop runs; {len(unread)} without a readable limit", list(tight))
        row["detail"] = {label: f"{used:.0f} of {limit:.0f} min" for label, (used, limit) in sorted(tight.items())}
        return {METRIC: row}
    return guarded({METRIC: ("jobs", LOWER, CODE)}, "actions/runs/<id>/jobs", collect)
