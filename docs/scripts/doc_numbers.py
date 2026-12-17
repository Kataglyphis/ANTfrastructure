#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""Numbers a gate can measure are never committed: a page writes {derived:<name>} and the docs build fills it in. See docs/code-quality-tooling.md#doc-numbers-are-derived"""
from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
from collections.abc import Callable, Iterable
from functools import cache

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
from mutation_manifest import default_manifest, load

# A backslash before the brace keeps a token literal, for the pages that document the tokens.
TOKEN = re.compile(r"(\\?)\{derived:([a-z0-9][a-z0-9:-]*)\}")
HOOK = "linux/host-config/git-hooks/pre-commit"
CENSUS_GATE = "linux/scripts/verify_dead_functions.py"
REGISTRY_GATE = "linux/scripts/verify_gate_registry.py"
CENSUS_LINE = re.compile(r"(\d+) definition\(s\) their own file never names again; (\d+) of those .*?; "
                         r"(\d+) share their name.*?, (\d+) of them unlinked")
CENSUS_KEYS = ("considered", "isolated", "masked", "unlinked")
# The spellings pages once typed digits into, by kind, and the token each becomes; a digit there is a retyped number.
TOKENIZE = (
    ("mutation-total", re.compile(r"\*\*\d+ entries\*\* over \*\*\d+ distinct test commands\*\*"),
     "**{derived:mutation-total} entries** over **{derived:mutation-distinct} distinct test commands**"),
    ("mutation-total", re.compile(r"still run all \d+ entries"), "still run all {derived:mutation-total} entries"),
    ("family", re.compile(r"\b\d+([^()\n\d]{0,60}?)\(`([a-z0-9][a-z0-9-]*)\.\*`\)"),
     lambda m: f"{{derived:family:{m.group(2)}}}{m.group(1)}(`{m.group(2)}.*`)"),
    ("fast-slugs", re.compile(r"the \d+ (fast|cheap whole-tree) slugs"), lambda m: f"the {{derived:fast-slugs}} {m.group(1)} slugs"),
    ("fast-span", re.compile(r"`_FAST_SLUGS` \(`:\d+-\d+`\)"), "`_FAST_SLUGS` (`{derived:fast-span}`)"),
    ("staged-shell-span", re.compile(r"staged `\.sh` files \(`:\d+-\d+`,"), "staged `.sh` files (`{derived:staged-shell-span}`,"),
    ("census", re.compile(r"\d+ definitions qualify"), "{derived:census:considered} definitions qualify"),
    ("census", re.compile(r"\*\*\d+\*\* rows remain"), "**{derived:census:isolated}** rows remain"),
    ("census", re.compile(r"reports \*\*\d+\*\* rows today"), "reports **{derived:census:masked}** rows today"),
    ("census", re.compile(r"the arm reaches \*\*\d+\*\* of them today"), "the arm reaches **{derived:census:unlinked}** of them today"),
    ("census", re.compile(r"the reachability(\s+)tier reports \d+"), lambda m: f"the reachability{m.group(1)}tier reports {{derived:census:isolated}}"),
)
SKIP_DIRS = {".git", ".venv", "_build", "node_modules", "external", "out", "logs", "third_party"}
# Records keep what was true when they were written.
RECORDS = re.compile(r"changelog|backlog|archive|(^|/)decisions\.md$|^third_party/|^logs/", re.IGNORECASE)


class Values:
    """Each derived number, measured once and only when a page names it."""

    def __init__(self, root: str = ROOT) -> None:
        self.root = root

    @cache  # noqa: B019  # one Values per run; the cache dies with it
    def _manifest(self) -> list[dict[str, str]]:
        return load(default_manifest(os.path.join(self.root, "docs", "scripts")))

    @cache  # noqa: B019
    def _hook(self) -> list[str]:
        with open(os.path.join(self.root, HOOK), encoding="utf-8") as fh:
            return fh.read().splitlines()

    def _fast(self) -> tuple[int, int, int]:
        lines = self._hook()
        first = next(i for i, ln in enumerate(lines, 1) if ln.startswith("_FAST_SLUGS="))
        last = first
        while lines[last - 1].rstrip().endswith("\\"):
            last += 1
        body = "".join(ln.rstrip().rstrip("\\") for ln in lines[first - 1:last]).split("=", 1)[1].strip().strip('"')
        return len([s for s in body.split(",") if s]), first, last

    def _staged_span(self) -> str:
        lines = self._hook()
        first = next(i for i, ln in enumerate(lines, 1) if ln.startswith("_staged_sh="))
        last = next(i for i, ln in enumerate(lines, 1) if i > first and ln == "fi")
        return f":{first}-{last}"

    def _run(self, script: str, *args: str) -> str:
        proc = subprocess.run([sys.executable, os.path.join(self.root, script), *args],
                              capture_output=True, text=True, check=False, cwd=self.root)
        if proc.returncode:
            raise SystemExit(f"doc-numbers: {script} {' '.join(args)} failed: {proc.stderr.strip()[-400:]}")
        return proc.stdout

    @cache  # noqa: B019
    def _census(self) -> dict[str, int]:
        hit = CENSUS_LINE.search(self._run(CENSUS_GATE, "--census"))
        if not hit:
            raise SystemExit(f"doc-numbers: {CENSUS_GATE} --census printed no header line")
        return dict(zip(CENSUS_KEYS, (int(g) for g in hit.groups()), strict=True))

    def get(self, name: str, measure: bool = True) -> str:
        """The value a token names; an unknown name or an empty family stops the run. measure=False skips the slow census."""
        kind, _, arg = name.partition(":")
        simple: dict[str, Callable[[], int | str]] = {
            "mutation-total": lambda: len(self._manifest()),
            "mutation-distinct": lambda: len({e["test"] for e in self._manifest()}),
            "fast-slugs": lambda: self._fast()[0],
            "fast-span": lambda: f":{self._fast()[1]}-{self._fast()[2]}",
            "staged-shell-span": self._staged_span,
        }
        if kind in simple and not arg:
            return str(simple[kind]())
        if kind == "family" and arg:
            count = sum(1 for e in self._manifest() if e["id"].split(".", 1)[0] == arg)
            if not count:
                raise SystemExit(f"doc-numbers: {{derived:{name}}} names a family no recipe id carries")
            return str(count)
        if kind == "gate-registry" and not arg:
            return self._run(REGISTRY_GATE, "--print").rstrip("\n") if measure else "?"
        if kind == "census" and arg in CENSUS_KEYS:
            return str(self._census()[arg]) if measure else "?"
        raise SystemExit(f"doc-numbers: unknown token {{derived:{name}}}")


def render(text: str, values: Values) -> str:
    """The text with every token replaced by its measured value."""
    return TOKEN.sub(lambda m: m.group(0)[1:] if m.group(1) else values.get(m.group(2)), text)


def pages(root: str) -> list[str]:
    """The tracked pages, or in a copy without .git (a mutation mirror) every page outside the skipped trees."""
    out = subprocess.run(["git", "-C", root, "ls-files", "-z", "*.md"], capture_output=True, text=True, check=False)
    tracked = os.path.exists(os.path.join(root, ".git")) and out.returncode == 0
    found = out.stdout.split("\0") if tracked else _walk(root)
    return sorted(p for p in found if p and not RECORDS.search(p))


def _walk(root: str) -> list[str]:
    found = []
    for d, dirs, files in os.walk(root):
        dirs[:] = [x for x in dirs if x not in SKIP_DIRS]
        found += [os.path.relpath(os.path.join(d, f), root).replace(os.sep, "/") for f in files if f.endswith(".md")]
    return found


def problems(root: str, rels: Iterable[str], values: Values) -> list[str]:
    """A retyped number in a measured spelling, or a token that resolves to nothing."""
    found = []
    for rel in rels:
        with open(os.path.join(root, rel), encoding="utf-8") as fh:
            text = fh.read()
        for kind, rx, _repl in TOKENIZE:
            found += [f"{rel}: {m.group(0)!r} types a {kind} number; write the {{derived:...}} token instead"
                      for m in rx.finditer(text)]
        for m in TOKEN.finditer(text):
            if m.group(1):
                continue
            try:
                values.get(m.group(2), measure=False)
            except SystemExit as exc:
                found.append(f"{rel}: {exc}")
    return found


def tokenize(root: str, rels: Iterable[str]) -> list[str]:
    """Rewrite each typed number into its token; returns the pages changed."""
    done = []
    for rel in rels:
        path = os.path.join(root, rel)
        with open(path, encoding="utf-8") as fh:
            before = fh.read()
        after = before
        for _kind, rx, repl in TOKENIZE:
            after = rx.sub(repl, after)
        if after != before:
            with open(path, "w", encoding="utf-8", newline="\n") as fh:
                fh.write(after)
            done.append(rel)
    return done


def main(argv: list[str] | None = None) -> int:
    """check [page...]: no page types a measured number and every token resolves. render <page>. tokenize [page...]."""
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("cmd", choices=("check", "render", "tokenize"))
    ap.add_argument("page", nargs="*")
    ap.add_argument("--root", default=ROOT)
    args = ap.parse_args(argv)
    values = Values(args.root)
    if args.cmd == "render":
        if len(args.page) != 1:
            ap.error("render takes one page")
        with open(os.path.join(args.root, args.page[0]), encoding="utf-8") as fh:
            sys.stdout.write(render(fh.read(), values))
        return 0
    rels = [p for p in args.page if p.endswith(".md") and not RECORDS.search(p)] if args.page else pages(args.root)
    if args.cmd == "tokenize":
        for rel in tokenize(args.root, rels):
            print(f"tokenized: {rel}")
        return 0
    found = problems(args.root, rels, values)
    for line in found:
        print(f"FAIL: {line}", file=sys.stderr)
    if not found:
        print("OK: no page types a number a gate measures, and every {derived:...} token resolves")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
