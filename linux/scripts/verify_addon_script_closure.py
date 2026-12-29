#!/usr/bin/env python3
"""An add-on stage runs a hub script with the libraries and pins of the same checkout, never :latest's baked copy.

docs/addon-images.md#the-addon-closure-gate
"""
from __future__ import annotations

import argparse
import re
import sys
from dataclasses import dataclass, field
from importlib import import_module
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from verify_script_copy_coverage import add_bundle, join_continuations

HUB = Path(__file__).resolve().parents[2]
CORE_REL = "linux/scripts/01-core"
BUNDLE = "/${HUB_SCRIPTS_KEY}/files/"
BAKED = "/opt/scripts"
ARG_RE = re.compile(r"^ARG\s+([A-Za-z_][A-Za-z0-9_]*)=(\S+)", re.IGNORECASE)
FROM_RE = re.compile(r"^FROM\s+(?:--platform=\S+\s+)?(\S+)(?:\s+AS\s+([A-Za-z0-9_.-]+))?", re.IGNORECASE)
VAR_RE = re.compile(r"^\$\{?([A-Za-z_][A-Za-z0-9_]*)\}?$")
MOUNT_RE = re.compile(r"--mount=type=bind,(\S+)")
KV_RE = re.compile(r"(from|source|target)=([^,\s]+)")
ENTRY_RE = re.compile(r"(?:^|[\s;&|(])(?:bash|sh|source|\.)\s+(/[^\s;&|)]+\.sh)\b")
ENV_RE = re.compile(r"(?:^|[\s;])([A-Z][A-Z0-9_]*)=(\S+)")
NAME_RE = re.compile(r"[A-Za-z0-9_.-]+\.(?:sh|env|py|txt)\b")
BAKED_SOURCE_RE = re.compile(r"(?:^|[\s;&|])(?:source|\.)\s+[\"']?" + re.escape(BAKED) + r"/")


@dataclass
class Stage:
    name: str
    published: bool
    provided: dict[str, Path] = field(default_factory=dict)


def code_lines(text: str) -> list[str]:
    """The lines a shell runs: comments and blank lines dropped."""
    return [line for line in text.splitlines() if line.strip() and not line.lstrip().startswith("#")]


def published_default(image: str, args: dict[str, str]) -> bool:
    """True when the FROM resolves, through an ARG default, to the published :latest index."""
    match = VAR_RE.match(image)
    resolved = args.get(match[1], "") if match else image
    return resolved.endswith(":latest")


def hub_scripts(root: Path, dockerfile: Path) -> dict[str, Path]:
    """The hub-scripts bundle the builder stages from the Dockerfile's script-closure profile, by its path in the context."""
    closure = import_module("script_closure")
    profile = closure.profile_for(dockerfile)
    if profile is None:
        return {}
    return {BUNDLE + target: source for target, source in closure.read_profile(root / "linux/scripts", profile).items()}


def provisions(root: Path, line: str, bundles: dict[str, dict[str, Path]]) -> dict[str, Path]:
    """Container path -> repo file for the context and hub-scripts (or alias) bind mounts and COPYs of one instruction."""
    out: dict[str, Path] = {}
    for value in MOUNT_RE.findall(line):
        kv = dict(KV_RE.findall(value))
        if "source" not in kv or "target" not in kv:
            continue
        if "from" not in kv:
            out[kv["target"]] = root / kv["source"]
        elif kv["from"] in bundles:
            add_bundle(out, bundles[kv["from"]], kv["source"], kv["target"])
    if line.upper().startswith("COPY ") and "--from=" not in line:
        tokens = [t for t in line.split()[1:] if not t.startswith("--")]
        for src in tokens[:-1]:
            dest = tokens[-1]
            out[dest.rstrip("/") + "/" + Path(src).name if dest.endswith("/") else dest] = root / src
    return out


def run_env(line: str) -> dict[str, str]:
    """NAME=value assignments a RUN line hands its scripts."""
    return {name: value.strip("\"'") for name, value in ENV_RE.findall(line)}


@dataclass
class Walk:
    root: Path
    provided: dict[str, Path]
    env: dict[str, str]
    where: str
    problems: list[str] = field(default_factory=list)
    seen: set[str] = field(default_factory=set)

    def need(self, path: str, repo: Path, why: str) -> bool:
        """Records a finding unless <path> is mounted from <repo>; True when it is."""
        if self.provided.get(path) == repo:
            return True
        self.problems.append(f"{self.where}: {why} reads {path}, which is not mounted from {repo.relative_to(self.root)}")
        return False

    def script(self, path: str, repo: Path) -> None:
        if path in self.seen or not repo.is_file():
            return
        self.seen.add(path)
        lines = code_lines(repo.read_text(encoding="utf-8", errors="replace"))
        names = {name for line in lines for name in NAME_RE.findall(line)}
        rel = repo.relative_to(self.root)
        for line in lines:
            if BAKED_SOURCE_RE.search(line):
                self.problems.append(f"{self.where}: {rel} sources the parent's baked copy: {line.strip()}")
        here = path.rsplit("/", 1)[0]
        for name in sorted(names - {repo.name}):
            sibling = repo.parent / name
            if sibling.is_file() and self.need(f"{here}/{name}", sibling, str(rel)) and name.endswith(".sh"):
                self.script(f"{here}/{name}", sibling)
        if any("TR_CORE_DIR" in line for line in lines) and repo.parent != self.root / CORE_REL:
            self.core(path, rel, names)

    def core(self, path: str, rel: Path, names: set[str]) -> None:
        # Unset, an installer looks for 01-core beside its own directory, as in a checkout.
        core_dir = self.env.get("TR_CORE_DIR") or path.rsplit("/", 2)[0] + "/01-core"
        if core_dir.startswith(BAKED):
            self.problems.append(f"{self.where}: {rel} reads its libraries from {core_dir}, the parent's baked copy")
            return
        for name in sorted(names):
            lib = self.root / CORE_REL / name
            if lib.is_file() and self.need(f"{core_dir}/{name}", lib, str(rel)) and name.endswith(".sh"):
                self.script(f"{core_dir}/{name}", lib)


def check_run(root: Path, line: str, provided: dict[str, Path], where: str) -> list[str]:
    env = run_env(line)
    walk = Walk(root, provided, env, where)
    for name, value in sorted(env.items()):
        if value.startswith(BAKED):
            walk.problems.append(f"{where}: {name}={value} points a script at the parent's baked copy")
    for entry in ENTRY_RE.findall(line):
        if entry.startswith(BAKED):
            walk.problems.append(f"{where}: runs {entry}, the parent's baked copy, not this checkout's")
        elif entry in provided:
            walk.script(entry, provided[entry])
        else:
            walk.problems.append(f"{where}: runs {entry}, which no context or hub-scripts mount provides, so it cannot be followed")
    return walk.problems


def check_dockerfile(root: Path, dockerfile: Path) -> tuple[int, list[str]]:
    """(published-parent RUNs checked, findings) for one Dockerfile."""
    args: dict[str, str] = {}
    stages: dict[str, Stage] = {}
    stage: Stage | None = None
    checked, problems = 0, []
    bundles = {"hub-scripts": hub_scripts(root, dockerfile)}
    for line in join_continuations(dockerfile.read_text(encoding="utf-8", errors="replace")):
        s = line.strip()
        arg, frm = ARG_RE.match(s), FROM_RE.match(s)
        if arg and stage is None:
            args[arg[1]] = arg[2]
        elif frm:
            if frm[1] == "hub-scripts" and frm[2]:
                bundles[frm[2]] = bundles["hub-scripts"]
            parent = stages.get(frm[1])
            stage = Stage(frm[2] or "", parent.published if parent else published_default(frm[1], args),
                          dict(parent.provided) if parent else {})
            stages[stage.name] = stage
        elif stage and stage.published:
            if s.upper().startswith("RUN "):
                checked += 1
                problems += check_run(root, s, {**stage.provided, **provisions(root, s, bundles)},
                                      f"{dockerfile.name} [{stage.name}]")
            else:
                stage.provided.update(provisions(root, s, bundles))
    return checked, problems


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=(__doc__ or "").splitlines()[0])
    parser.add_argument("--root", default=str(HUB), help="the checkout to grade (default: this hub)")
    root = Path(parser.parse_args(argv).root).resolve()
    dockerfiles = sorted(p for p in (root / "linux").glob("Dockerfile.*") if p.suffix != ".dockerignore")
    if not dockerfiles:
        print(f"ERROR: addon-closure: no linux/Dockerfile.* under {root}", file=sys.stderr)
        return 2
    total, problems = 0, []
    for dockerfile in dockerfiles:
        checked, found = check_dockerfile(root, dockerfile)
        total += checked
        problems += found
        if checked:
            print(f"{'FAIL' if found else 'ok  '} {dockerfile.name}: {checked} RUN(s) on the published :latest")
    if not total:
        print("ERROR: addon-closure: no Dockerfile derives from the published :latest; nothing was graded", file=sys.stderr)
        return 2
    for problem in problems:
        print(f"FAIL: {problem}", file=sys.stderr)
    print(f"{total} RUN(s) graded, {len(problems)} finding(s)")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
