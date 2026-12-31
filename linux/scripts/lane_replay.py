#!/usr/bin/env python3
"""One shell script per job of a lane, resolved from its workflow file as a pull request into develop runs it. See docs/lane-receipts.md#what-is-replayed"""

from __future__ import annotations

import argparse
import itertools
import json
import re
import shlex
import sys
from pathlib import Path
from typing import Any

HUB_ACTIONS = "Kataglyphis/ANTfrastructure/.github/actions/"
GATE = "/green-tree-gate.yml"
CONTAINER = "run-in-linux-container"
# They move bytes between runners or draw reports, so a local run has nothing to prove with them.
IGNORED = {"prepare-linux-ci-host", "compiler-cache-restore", "compiler-cache-save", "bench-history", "frontend-perf-report",
           "actions/upload-artifact", "codecov/codecov-action", "./.github/actions/cargo-cache"}
RUNNERS = {"x86_64": ("X64", r"ubuntu-\d\d\.\d\d"), "aarch64": ("ARM64", r"ubuntu-\d\d\.\d\d-arm")}
TOKEN = re.compile(r"\s*(?:(?P<text>'(?:[^']|'')*')|(?P<number>\d+(?:\.\d+)?)|(?P<op>&&|\|\||==|!=|[!(),])"
                   r"|(?P<name>[A-Za-z_][\w-]*(?:\.[A-Za-z_][\w-]*)*))")
SPLICE = re.compile(r"\$\{\{((?:(?!\}\}).)*)\}\}", re.DOTALL)
STATUS = {"always": True, "success": True, "cancelled": False, "failure": False}


class Unprovable(Exception):
    """The lane holds something this tool does not know; a guess could sign for a check that never ran."""


class Nullable(dict):
    """A context whose missing key is null on GitHub too, such as a dispatch input on a pull request."""


def lookup(name: str, scope: dict[str, Any]) -> Any:
    value: Any = scope
    for part in name.split("."):
        if not isinstance(value, dict) or (part not in value and not isinstance(value, Nullable)):
            raise Unprovable(f"no local value for {name}")
        value = value.get(part)
    return value


def number(value: Any) -> float:
    if value is None or value == "":
        return 0.0
    try:
        return float(value)
    except (TypeError, ValueError):
        return float("nan")


def equal(left: Any, right: Any) -> bool:
    """GitHub's loose equality: strings ignore case, and unlike types compare as numbers."""
    if isinstance(left, str) and isinstance(right, str):
        return left.casefold() == right.casefold()
    return number(left) == number(right)


def as_text(value: Any) -> str:
    if value is None:
        return ""
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, (dict, list)):
        raise Unprovable("an object where text belongs")
    return str(int(value)) if isinstance(value, float) and value.is_integer() else str(value)


def call(name: str, args: list[Any]) -> Any:
    if name in STATUS and not args:
        return STATUS[name]
    if name == "format" and args:
        return re.sub(r"\{(\d+)\}", lambda m: as_text(args[int(m[1]) + 1]), as_text(args[0]))
    if name == "fromJSON" and len(args) == 1:
        return json.loads(as_text(args[0]))
    raise Unprovable(f"the expression function {name}()")


class Expression:
    """A recursive-descent reader; `live` is false in a branch that && or || skips, where no value is looked up."""

    def __init__(self, text: str, scope: dict[str, Any]) -> None:
        self.text, self.scope, self.tokens, at = text, scope, [], 0
        while text[at:].strip():
            match = TOKEN.match(text, at)
            if not match:
                raise Unprovable(f"the expression {text.strip()!r}")
            self.tokens.append((str(match.lastgroup), match[match.lastgroup or 0]))
            at = match.end()

    def take(self, *wanted: str) -> str:
        if self.tokens and self.tokens[0][0] == "op" and self.tokens[0][1] in wanted:
            return self.tokens.pop(0)[1]
        return ""

    def value(self) -> Any:
        result = self.either(True)
        if self.tokens:
            raise Unprovable(f"the expression {self.text.strip()!r}")
        return result

    def either(self, live: bool) -> Any:
        left = self.both(live)
        while self.take("||"):
            right = self.both(live and not left)
            left = left or right
        return left

    def both(self, live: bool) -> Any:
        left = self.compared(live)
        while self.take("&&"):
            right = self.compared(live and bool(left))
            left = left and right
        return left

    def compared(self, live: bool) -> Any:
        left = self.single(live)
        while sign := self.take("==", "!="):
            right = self.single(live)
            left = equal(left, right) == (sign == "==")
        return left

    def single(self, live: bool) -> Any:
        if self.take("!"):
            return not self.single(live)
        if self.take("("):
            inner = self.either(live)
            if not self.take(")"):
                raise Unprovable(f"the expression {self.text.strip()!r}")
            return inner
        kind, word = self.tokens.pop(0) if self.tokens else ("", "")
        if kind == "text":
            return word[1:-1].replace("''", "'")
        if kind == "number":
            return float(word)
        if kind != "name":
            raise Unprovable(f"the expression {self.text.strip()!r}")
        if self.take("("):
            return self.called(word, live)
        if word in ("true", "false", "null"):
            return {"true": True, "false": False, "null": None}[word]
        return lookup(word, self.scope) if live else None

    def called(self, name: str, live: bool) -> Any:
        args: list[Any] = []
        while not self.take(")"):
            args.append(self.either(live))
            if not self.take(",") and (not self.tokens or self.tokens[0] != ("op", ")")):
                raise Unprovable(f"the expression {self.text.strip()!r}")
        return call(name, args) if live else None


def resolve(raw: Any, scope: dict[str, Any]) -> Any:
    """A workflow value: one whole expression keeps its type, a mixed text becomes text."""
    if not isinstance(raw, str):
        return raw
    whole = SPLICE.fullmatch(raw.strip())
    if whole:
        return Expression(whole[1], scope).value()
    return SPLICE.sub(lambda match: as_text(Expression(match[1], scope).value()), raw)


def holds(raw: Any, scope: dict[str, Any]) -> bool:
    if raw is None or isinstance(raw, bool):
        return raw is not False
    whole = SPLICE.fullmatch(str(raw).strip())
    return bool(Expression(whole[1] if whole else str(raw), scope).value())


def load(path: Path) -> dict[str, Any]:
    try:
        import yaml
    except ImportError as exc:
        raise Unprovable("PyYAML is missing: PREFLIGHT_PYTHON='uv run --no-project --with pyyaml python'") from exc
    return yaml.safe_load(path.read_text(encoding="utf-8"))


def env_of(*blocks: Any, scope: dict[str, Any]) -> dict[str, str]:
    """The env blocks from the outermost in; a later one reads the earlier ones."""
    merged: dict[str, str] = {}
    for block in blocks:
        merged |= {name: as_text(resolve(raw, {**scope, "env": merged})) for name, raw in (block or {}).items()}
    return merged


def container_flags(extra: str) -> tuple[list[str], bool]:
    """The NAME=value pairs and whether --privileged is among an action's extra docker arguments."""
    words, pairs, privileged = shlex.split(extra), [], False
    while words:
        word = words.pop(0)
        if word in ("-e", "--env") and words and re.match(r"[A-Za-z_]\w*=", words[0]) and "$" not in words[0]:
            pairs.append(words.pop(0))
        elif word == "--platform" and words:
            words.pop(0)
        elif word == "--privileged":
            privileged = True
        else:
            raise Unprovable(f"the docker argument {word}")
    return pairs, privileged


def container_step(step: dict[str, Any], env: dict[str, str], scope: dict[str, Any]) -> tuple[str, bool]:
    """The action's command line: the job's env expands its words, but only the -e pairs reach the command."""
    given = {name: as_text(resolve(raw, scope)).strip() for name, raw in (step.get("with") or {}).items()}
    if unknown := set(given) - {"script", "extra-args", "log-file"}:
        raise Unprovable(f"the input {min(unknown)} of {CONTAINER}")
    if "\n" in given["script"]:
        raise Unprovable(f"a script of several lines for {CONTAINER}")
    pairs, privileged = container_flags(given.get("extra-args", ""))
    pairs = ["GATES_GITHUB_ANNOTATIONS=1", "KATAGLYPHIS_IN_CONTAINER=1", *pairs]
    hidden = sorted(set(env) - {pair.split("=", 1)[0] for pair in pairs})
    lines = [f"export {name}={shlex.quote(value)}" for name, value in env.items()]
    lines += [f"set -- {given['script']}",
              " ".join(["exec env", *(f"-u {name}" for name in hidden), *map(shlex.quote, pairs), '"$@"'])]
    body = "(\n" + "\n".join(lines) + "\n)"
    if log := given.get("log-file"):
        body = f"mkdir -p \"$(dirname {shlex.quote(log)})\"\n{body} 2>&1 | tee {shlex.quote(log)}"
    return body, privileged


def runner_step(step: dict[str, Any], env: dict[str, str], scope: dict[str, Any]) -> str:
    if step.get("shell", "bash") != "bash":
        raise Unprovable(f"a {step['shell']} step")
    lines = [f"export {name}={shlex.quote(value)}" for name, value in env.items()]
    if where := step.get("working-directory"):
        lines.append(f"cd {shlex.quote(as_text(resolve(where, scope)))}")
    lines.append(f"exec bash --noprofile --norc -eo pipefail -c {shlex.quote(as_text(resolve(step['run'], scope)))}")
    return "(\n" + "\n".join(lines) + "\n)"


def short_name(uses: str) -> str:
    return uses.split("@", 1)[0].removeprefix(HUB_ACTIONS)


def job_script(workflow: dict[str, Any], job: dict[str, Any], scope: dict[str, Any]) -> tuple[str, bool]:
    """The job's steps in order, in the one container that stands for the runner."""
    env = env_of(workflow.get("env"), job.get("env"), scope=scope)
    steps: dict[str, Any] = {}
    parts, privileged = [], False
    for step in job["steps"]:
        uses = short_name(step.get("uses", ""))
        ident = step.get("id", "")
        if uses in IGNORED:
            steps[ident] = {"outcome": "success", "conclusion": "success", "outputs": Nullable()}
            continue
        here = {**scope, "env": env, "steps": steps}
        if not holds(step.get("if"), here):
            steps[ident] = {"outcome": "skipped", "conclusion": "skipped", "outputs": Nullable()}
            continue
        # A run step's outputs exist only once it ran, so an expression that reads one is unprovable.
        steps[ident] = {"outcome": "success", "conclusion": "success"}
        here["env"] = env | env_of(step.get("env"), scope=here)
        if uses == CONTAINER:
            body, raised = container_step(step, here["env"], here)
            privileged |= raised
        elif not uses and "run" in step:
            body = runner_step(step, here["env"], here)
        else:
            raise Unprovable(f"the step {uses or step.get('name')}")
        name = as_text(resolve(step.get("name") or uses or "run", here))
        allowed = "true" if holds(step.get("continue-on-error", False), here) else "false"
        parts += [f"lane_begin {shlex.quote(name)}", body, f"lane_end $? {allowed}"]
    if not parts:
        raise Unprovable("a job without a step to replay")
    return "\n\n".join(parts), privileged


def cells(job: dict[str, Any], scope: dict[str, Any]) -> list[dict[str, Any]]:
    """Each combination of the job's matrix; one empty combination without a matrix."""
    matrix = resolve((job.get("strategy") or {}).get("matrix"), scope) or {}
    if set(matrix) & {"include", "exclude"}:
        raise Unprovable("a matrix with include or exclude")
    axes = {name: resolve(values, scope) for name, values in matrix.items()}
    return [dict(zip(axes, combination, strict=True)) for combination in itertools.product(*axes.values())]


def called_inputs(workflow: dict[str, Any], given: dict[str, Any], scope: dict[str, Any]) -> dict[str, Any]:
    # PyYAML reads the key `on` as true.
    keys: dict[Any, Any] = workflow
    declared = (keys.get("on") or keys[True])["workflow_call"].get("inputs") or {}
    empty = {"boolean": False, "number": 0.0}
    values = {name: spec.get("default", empty.get(spec.get("type"), "")) for name, spec in declared.items()}
    return values | {name: resolve(raw, scope) for name, raw in given.items()}


def pull_request(owner: str, machine: str) -> dict[str, Any]:
    """The contexts of the owner's pull request into develop; what a run number or a secret decides stays unprovable."""
    event = {"schedule": None, "repository": {"default_branch": "develop"}}
    return {"github": {"event_name": "pull_request", "base_ref": "develop", "ref": "refs/pull/0/merge", "ref_name": "0/merge",
                       "run_id": "0", "run_number": "0", "actor": owner, "repository_owner": owner, "event": event},
            "runner": {"arch": RUNNERS[machine][0], "os": "Linux"}, "inputs": Nullable()}


def gated_jobs(workflow: dict[str, Any], scope: dict[str, Any]) -> list[str]:
    """The jobs that a receipt skips: those which need the green-tree gate and which a pull request starts."""
    jobs = workflow["jobs"]
    needs = {name: [job["needs"]] if isinstance(job.get("needs"), str) else list(job.get("needs") or [])
             for name, job in jobs.items()}
    gates = [name for name, job in jobs.items() if GATE in job.get("uses", "")]
    if len(gates) != 1:
        raise Unprovable(f"{len(gates)} green-tree gates instead of one")
    results = {name: {"result": "success", "outputs": {}} for name in jobs}
    results[gates[0]]["outputs"] = {"run": "true"}
    here = {**scope, "needs": results}
    gated = [name for name in jobs if gates[0] in needs[name] and holds(jobs[name].get("if"), here)]
    for name in jobs:
        # GitHub skips it together with the lane, and nothing here would have run it.
        if name not in gated and set(needs[name]) & set(gated) and holds(jobs[name].get("if"), here):
            raise Unprovable(f"the job {name}, which waits for the lane and starts on a pull request")
    if not gated:
        raise Unprovable("no job behind the green-tree gate")
    return gated


def lane(root: Path, workflow_file: str, owner: str, machine: str) -> list[dict[str, Any]]:
    """Every job of the lane: its name, its script, and whether its container is privileged."""
    if machine not in RUNNERS:
        raise Unprovable(f"a {machine} machine")
    scope = pull_request(owner, machine)
    folder = root / ".github" / "workflows"
    caller = load(folder / workflow_file)
    found = []
    for name in gated_jobs(caller, scope):
        uses = caller["jobs"][name].get("uses", "")
        if not uses.startswith("./.github/workflows/"):
            raise Unprovable(f"{name}: {uses or 'steps in the calling file'}; only a workflow file of this tree is fixed by the tree")
        workflow = load(folder / uses.rsplit("/", 1)[-1])
        inner = {**scope, "inputs": called_inputs(workflow, caller["jobs"][name].get("with") or {}, scope)}
        for key, job in workflow["jobs"].items():
            if not holds(job.get("if"), inner):
                continue
            combinations = cells(job, inner)
            for index, cell in enumerate(combinations):
                here = {**inner, "matrix": cell, "strategy": {"job-total": len(combinations), "job-index": index}}
                title = "-".join([name, key, *map(as_text, cell.values())])
                runner = as_text(resolve(job["runs-on"], here))
                if not re.fullmatch(RUNNERS[machine][1], runner):
                    raise Unprovable(f"{title}: runs on {runner}, not on a {machine} machine")
                try:
                    script, privileged = job_script(workflow, job, here)
                except Unprovable as exc:
                    raise Unprovable(f"{title}: {exc}") from None
                found.append({"name": re.sub(r"[^A-Za-z0-9_.-]+", "-", title), "script": script, "privileged": privileged})
    return found


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("workflow", help="the lane's file name under .github/workflows, such as linux-x64.yml")
    parser.add_argument("--root", type=Path, default=Path("."))
    parser.add_argument("--owner", default="owner", help="the repository's owner, for an expression that asks")
    parser.add_argument("--machine", required=True, help="uname -m of the machine that replays")
    parser.add_argument("--out", type=Path, help="write one <job>.sh per job here; without it only the plan is printed")
    args = parser.parse_args(argv)
    try:
        jobs = lane(args.root, args.workflow, args.owner, args.machine)
    except Unprovable as exc:
        print(f"lane-replay: {args.workflow} cannot be proved here: {exc}", file=sys.stderr)
        return 1
    prelude = (Path(__file__).parent / "lane-prelude.sh").read_text(encoding="utf-8")
    for job in jobs:
        if args.out:
            (args.out / f"{job['name']}.sh").write_text(f"{prelude}\n{job['script']}\n", encoding="utf-8", newline="\n")
            print(f"{job['name']}\t{'privileged' if job['privileged'] else 'plain'}")
        else:
            print(f"# {job['name']}{' (privileged)' if job['privileged'] else ''}\n{job['script']}\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
