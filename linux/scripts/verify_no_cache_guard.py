#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""BuildKit's no-cache flag empties every cache mount its build touches: no hub build may pass it over such a Dockerfile.

Each Dockerfile with a cache mount must re-run on a fresh FRESH_RUN_ID instead: every stage with a RUN declares
or inherits that ARG, without a default, before its first RUN.
NOT covered: a flag assembled from pieces or passed in from another file, a helper that reads the Dockerfile
and decides, docs, tests, and builds started outside this repository.
docs/build-cache-tiers.md#the-no-cache-flag-empties-cache-mounts
"""
from __future__ import annotations

import argparse
import os
import re
import sys
from dataclasses import dataclass
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gate_scope

HUB = Path(__file__).resolve().parents[2]
FLAG = re.compile(r"(?<![\w-])--no-" r"cache(?![\w-])")
CACHE_MOUNT = "--mount=type=cache"
NONCE = "FRESH_RUN_ID"
DOC = "docs/build-cache-tiers.md#the-no-cache-flag-empties-cache-mounts"
FIX = ("re-run with a per-run build arg instead: append_fresh_run_args (linux/scripts/01-core/build-helpers.sh) or "
       f"Get-BkFreshRunArguments (windows/Build-Buildkit.ps1); see {DOC}")
SCRIPTS = (".sh", ".bash", ".py", ".ps1", ".psm1", ".mk", ".yml", ".yaml")
DOCKERFILE_NAME = re.compile(r"^Dockerfile(?:\.[\w.-]+)?(?<!\.dockerignore)$")
NOT_DOCKERFILE = (".ps1", ".md", ".py", ".sh")
# A package tool's own cache flag (uv, pip, apk) is no build's.
PACKAGE_TOOL = re.compile(r"(?<![\w-])(?:uv|pip3?|apk)\s")
REF = re.compile(r"""(?:(?<![\w-])(?:-f|--file)['"]?[\s,=]+|filename=)['"]?([^\s'",)]+)""")
VARIABLE = re.compile(r"^\$\{?(?:env:)?([A-Za-z_]\w*)(?::-([^}]*))?\}?$")
LITERAL = re.compile(r"[\w./\\-]*Dockerfile[\w.-]*")
HEADER = re.compile(r"^\s*(?:function\s+[\w-]+|def\s+\w+|(?:function\s+)?[A-Za-z_][\w:.-]*\s*\(\)\s*\{?)")
# Not braces: a function or block body would swallow every command in it.
OPEN, CLOSE = "([", ")]"
CONTINUED = ("\\", "`", ",", "(", "[", "+", "|")
SPAN = 60
FROM = re.compile(r"^\s*FROM\s+(?:--platform=\S+\s+)?(\S+)(?:\s+AS\s+(\S+))?", re.IGNORECASE)
ARG = re.compile(r"^\s*ARG\s+(\w+)(?:=(\S*))?\s*$", re.IGNORECASE)
RUN = re.compile(r"^\s*RUN\b", re.IGNORECASE)


@dataclass
class Site:
    path: str
    line: int
    verdict: str
    detail: str


def code_lines(path: Path) -> list[str | None]:
    """The file's lines, with a PowerShell block comment's lines as None."""
    lines: list[str | None] = []
    block = False
    for raw in path.read_text(encoding="utf-8", errors="replace").splitlines():
        if path.suffix in (".ps1", ".psm1") and (block or raw.lstrip().startswith("<#")):
            block = "#>" not in raw
            lines.append(None)
            continue
        lines.append(raw)
    return lines


def depth(text: str) -> int:
    return sum(text.count(c) for c in OPEN) - sum(text.count(c) for c in CLOSE)


def statement(lines: list[str | None], index: int) -> str:
    """The command around line index: the bracket it sits in, continuation lines, at most SPAN lines each way."""
    first = last = index
    opened = 0
    for above in range(index - 1, max(index - SPAN, 0) - 1, -1):
        opened += depth(lines[above] or "")
        if opened > 0:
            first = above
            break
    while first > 0 and (lines[first - 1] or "").rstrip().endswith(CONTINUED) and index - first < SPAN:
        first -= 1
    while last + 1 < len(lines) and last - index < SPAN:
        body = "\n".join(line or "" for line in lines[first:last + 1])
        if depth(body) <= 0 and not (lines[last] or "").rstrip().endswith(CONTINUED):
            break
        last += 1
    return "\n".join(line or "" for line in lines[first:last + 1])


def literal(value: str, text: str) -> str | None:
    """A Dockerfile path the value names: itself, a default, or the one literal its variable is assigned."""
    value = value.strip("'\"")
    var = VARIABLE.match(value)
    if not var:
        return None if "$" in value else value
    if var.group(2):
        return var.group(2)
    assign = re.compile(rf"^\s*(?:local\s+(?:-\w+\s+)*|export\s+|readonly\s+)?\$?{var.group(1)}\s*=(.*)$", re.MULTILINE)
    found = {m.group(0) for rhs in assign.findall(text) for m in LITERAL.finditer(rhs)}
    return found.pop() if len(found) == 1 else None


def resolve(root: Path, script: str, name: str, dockerfiles: list[str]) -> str | None:
    """The tracked Dockerfile a literal names: from the root, beside the script, or once under its directory."""
    name = name.replace("\\", "/").removeprefix("./")
    here = os.path.dirname(script)
    for rel in (name, os.path.normpath(os.path.join(here, name))):
        if rel in dockerfiles:
            return rel
    near = [d for d in dockerfiles if d.startswith(here + "/") and os.path.basename(d) == os.path.basename(name)]
    return near[0] if len(near) == 1 else None


def guarded(lines: list[str | None], index: int) -> bool:
    """The enclosing function reads the Dockerfile for a cache mount before it picks the flag."""
    body: list[str] = []
    for line in reversed(lines[:index + 1]):
        if line is None:
            continue
        if not line.lstrip().startswith("#"):
            body.append(line)
        if HEADER.match(line):
            return any("mount=type=cache" in code for code in body)
    return False


def commented(line: str, pos: int) -> bool:
    return re.search(r"(?:^|\s)#", line[:pos]) is not None


def is_build_flag(line: str | None) -> bool:
    """The flag in code: not in a comment, an assertion or a package tool's command."""
    match = FLAG.search(line or "")
    if line is None or not match or line.lstrip().startswith("assert"):
        return False
    return not commented(line, match.start()) and not PACKAGE_TOOL.search(line[:match.start()])


def verdict(files: list[str | None], mounts: dict[str, int], decides: bool) -> tuple[str, str]:
    """FAIL over a cache-mount Dockerfile, ok over named ones without, else ok only where the function decides."""
    known = [f for f in files if f]
    hot = [f for f in known if mounts.get(f)]
    if hot:
        return "FAIL", f"over {hot[0]}, which has {mounts[hot[0]]} cache mount(s)"
    if known and len(known) == len(files):
        return "ok", f"over {known[0]}, which has no cache mount"
    if decides:
        return "ok", "its function reads the Dockerfile for a cache mount first"
    return "FAIL", "over a Dockerfile this gate cannot name"


def scan_script(root: Path, rel: str, dockerfiles: list[str], mounts: dict[str, int]) -> list[Site]:
    lines = code_lines(root / rel)
    text = "\n".join(line or "" for line in lines)
    sites = []
    for index, line in enumerate(lines):
        if not is_build_flag(line):
            continue
        refs = [literal(m.group(1), text) for m in REF.finditer(statement(lines, index))]
        files = [resolve(root, rel, name, dockerfiles) if name else None for name in refs]
        sites.append(Site(rel, index + 1, *verdict(files, mounts, guarded(lines, index))))
    return sites


@dataclass
class Stage:
    name: str
    line: int
    parent: str
    declared: bool = False
    early: bool = False
    ran: bool = False


def stages(text: str) -> tuple[list[Stage], list[str]]:
    """Each stage, whether it declares the nonce before its first RUN, and the nonce declarations with a default."""
    found: list[Stage] = []
    defaults: dict[str, str] = {}
    valued = []
    for number, line in enumerate(text.splitlines(), 1):
        start, arg = FROM.match(line), ARG.match(line)
        if start:
            image = VARIABLE.match(start.group(1))
            ref = defaults.get(image.group(1), "") if image else start.group(1)
            found.append(Stage(start.group(2) or f"#{len(found)}", number, ref))
        elif arg and not found and arg.group(2) is not None:
            defaults[arg.group(1)] = arg.group(2).strip("'\"")
        elif found and arg and arg.group(1) == NONCE:
            if arg.group(2) is not None:
                valued.append(f"line {number}")
            found[-1].declared = True
            found[-1].early = found[-1].early or not found[-1].ran
        elif found and RUN.match(line):
            found[-1].ran = True
    return found, valued


def check_dockerfile(rel: str, text: str) -> list[str]:
    """A stage with a RUN that neither declares the nonce before its first RUN nor inherits it."""
    found, valued = stages(text)
    covered: dict[str, bool] = {}
    problems = [f"{rel}: ARG {NONCE} at {where} has a default; with one, every build is keyed on it" for where in valued]
    for stage in found:
        inherited = covered.get(stage.parent.lower(), False)
        covered[stage.name.lower()] = inherited or stage.declared
        if stage.ran and not (inherited or stage.early):
            problems.append(f"{rel}:{stage.line}: stage {stage.name} RUNs without ARG {NONCE} before its first RUN; "
                            f"a fresh run would replay it from cache. Add the ARG, without a default, after its FROM")
    return problems


def is_dockerfile(rel: str) -> bool:
    name = os.path.basename(rel)
    return bool(DOCKERFILE_NAME.match(name)) and not name.endswith(NOT_DOCKERFILE)


def in_scope(rel: str) -> bool:
    parts = rel.split("/")
    if "tests" in parts or "fixtures" in parts:
        return False
    return rel.endswith(SCRIPTS) or os.path.basename(rel) == "Makefile" or "git-hooks" in parts


def run(root: Path) -> int:
    tracked = gate_scope.tracked(str(root), ["."])
    dockerfiles = [rel for rel in tracked if is_dockerfile(rel)]
    gate_scope.assert_non_empty(dockerfiles, str(root), ["Dockerfile*"], "refuse", "no-cache-guard")
    texts = {rel: (root / rel).read_text(encoding="utf-8", errors="replace") for rel in dockerfiles}
    mounts = {rel: text.count(CACHE_MOUNT) for rel, text in texts.items()}
    print(f"=== no-cache guard: {len(dockerfiles)} Dockerfile(s), {sum(1 for n in mounts.values() if n)} "
          "with a cache mount ===", flush=True)
    problems = [p for rel, text in texts.items() if mounts[rel] for p in check_dockerfile(rel, text)]
    sites = [site for rel in tracked if in_scope(rel) for site in scan_script(root, rel, dockerfiles, mounts)]
    for site in sites:
        print(f"{site.verdict:4} {site.path}:{site.line}: {site.detail}")
    for site in sites:
        if site.verdict == "FAIL":
            problems.append(f"{site.path}:{site.line}: the no-cache flag {site.detail}; it empties the build's "
                            f"cache mounts. Fix: {FIX}")
    for problem in problems:
        sys.stderr.write(f"FAIL: {problem}\n")
    print(f"{len(sites)} site(s) pass the flag, {len(problems)} finding(s)")
    return 1 if problems else 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=(__doc__ or "").splitlines()[0])
    parser.add_argument("--root", help="the checkout to grade (default: this hub)")
    args = parser.parse_args(argv)
    try:
        return run(Path(gate_scope.resolve_root(args.root, str(HUB))))
    except gate_scope.ScopeError as exc:
        return gate_scope.die(exc)
    except OSError as exc:
        print(f"ERROR: no-cache-guard: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
