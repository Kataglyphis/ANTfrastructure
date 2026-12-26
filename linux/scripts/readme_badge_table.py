#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""Writes a README's badge block: a two-column table, one row per group, a status badge per workflow.

Usage: readme_badge_table.py --root DIR [--write | --check] [--repo OWNER/NAME] [--branch NAME]
docs/code-quality-tooling.md#readme-badge-table-readme_badge_tablepy
"""
from __future__ import annotations

import argparse
import difflib
import html
import json
import os
import re
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path
from urllib.parse import quote

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from verify_readme_badges import ALLOW, README, call_only, load_allow, workflows
from verify_readme_badges import MARKER as START
from verify_workflow_conventions import ParseError, YamlNode, load_yaml, value

HUB = Path(__file__).resolve().parents[2]
COMMUNITY = HUB / "shared" / "config" / "readme-community.json"
OVERRIDES = Path(".github") / "readme-badges.json"
END = "<!-- readme-badges:end -->"
GROUPS = ("Build", "Release", "Quality", "Security", "Tools", "Community")
# First match wins, on the workflow's name, then its file name; a group keeps this order, then the file name.
RULES: tuple[tuple[str, str], ...] = (
    (r"^on request\b", "Release"),
    (r"^release\b", "Release"),
    (r"\bsecurity\b|\baudit\b", "Security"),
    (r"\bcodeql\b", "Security"),
    (r"\bdependenc", "Security"),
    (r"\brenovate\b", "Security"),
    (r"\blint", "Quality"),
    (r"\bpins?\b", "Quality"),
    (r"\bcode quality\b", "Quality"),
    (r"\bmutation", "Quality"),
    (r"\bstatic\b", "Quality"),
    (r"\bformat", "Quality"),
    (r"\bpowershell\b", "Quality"),
    (r"\bquality\b", "Quality"),
    (r"\blinux\b.*\b(x64|x86_64|amd64)\b", "Build"),
    (r"\blinux\b.*\b(arm64|aarch64)\b", "Build"),
    (r"\blinux\b", "Build"),
    (r"\bwindows\b.*\b(x64|amd64)\b", "Build"),
    (r"\bwindows\b.*\b(arm64|aarch64)\b", "Build"),
    (r"\bwindows\b", "Build"),
    (r"\bmacos\b", "Build"),
    (r"\bbuild\b|\btests?\b|\blanes?\b", "Build"),
)
# A name says Release only at its head ("Fuzz · before a release" is no release); a file name anywhere.
FILE_RULES = {0: r"\bon request\b", 1: r"\brelease\b"}
OTHER = "Tools"
# The hub prescribes these file names, and each workflow's own name is too long for a badge or says less.
LABELS = {
    "code-quality-report.yml": "Code quality",
    "powershell-quality.yml": "PowerShell",
    "python-refactor.yml": "Refactor preview",
    "python-static.yml": "Python static",
    "renovate-entrypoint.yml": "Renovate",
    "retry-disk-refusal.yml": "Disk retry",
}
PLATFORM = re.compile(r"(?i)^(linux|windows|macos|android|ios|web|ci)\b")
BUILD_TAIL = re.compile(r"(?i)^(cross )?(build|tests?)( (\+|and) tests?)?$")
SHIELD = "https://img.shields.io/github/actions/workflow/status"
ENDPOINT = "https://img.shields.io/endpoint"
RELEASE = "https://img.shields.io/github/v/release"
KEYS = {"repo", "branch", "community", "workflows", "extra", "endpoints"}
ENTRY_KEYS = {"label", "group", "branch"}
ENDPOINT_KEYS = ENTRY_KEYS | {"url", "link"}


class TableError(Exception):
    """The block cannot be written: no markers, no repository, or a bad override file."""


@dataclass(frozen=True)
class Badge:
    group: str
    rank: int
    key: str
    html: str


def first_rule(*texts: str, file: str = "") -> tuple[str, int]:
    """(group, rule index) of the first rule a text matches; texts are tried in turn, the file name last."""
    for text, patterns in [(t, {}) for t in texts] + ([(file, FILE_RULES)] if file else []):
        low = re.sub(r"[-_]", " ", text.lower())
        for index, (pattern, group) in enumerate(RULES):
            if re.search(patterns.get(index, pattern), low):
                return group, index
    return OTHER, len(RULES)


def default_label(name: str, file: str, group: str) -> str:
    """The hub's label, or the name without a build-and-test suffix; past a platform head, the rest, except in Build."""
    if file in LABELS:
        return LABELS[file]
    if not name:
        stem = re.sub(r"[-_]+", " ", Path(file).stem)
        return stem[:1].upper() + stem[1:]
    head, sep, tail = (part.strip() for part in name.partition(" · "))
    if not sep or not tail or BUILD_TAIL.match(tail) or group == "Build":
        return head
    return tail[:1].upper() + tail[1:] if PLATFORM.match(head) else head


def main_only(doc: YamlNode) -> bool:
    """A workflow pushed only on main (a release) reports main's status, not the default branch's."""
    on = value(doc, "on")
    branches = value(value(on, "push"), "branches")
    return isinstance(on, dict) and branches == ["main"] and not {"pull_request", "pull_request_target"} & set(on)


def link(href: str, label: str, src: str) -> str:
    return (f'<a href="{html.escape(href)}"><img alt="{html.escape(label)}" '
            f'src="{html.escape(src)}"></a>')


def status(slug: str, path: str, label: str, branch: str | None) -> str:
    query = (f"branch={quote(branch, safe='')}&" if branch else "") + f"label={quote(label, safe='')}&style=flat-square"
    return link(f"https://github.com/{slug}/actions/workflows/{path}", label, f"{SHIELD}/{slug}/{path}?{query}")


def git(root: Path, *args: str) -> str:
    try:
        out = subprocess.run(["git", "-C", str(root), *args], capture_output=True, text=True, check=False)
    except OSError:
        return ""
    return out.stdout.strip() if out.returncode == 0 else ""


def repo_slug(root: Path, given: str | None, config: dict) -> str:
    """OWNER/NAME from --repo, the override file, the origin URL or GITHUB_REPOSITORY, in that order."""
    match = re.search(r"github\.com[:/]([^/\s]+)/([^/\s]+?)(?:\.git)?/?$", git(root, "remote", "get-url", "origin"))
    slug = given or config.get("repo") or (f"{match[1]}/{match[2]}" if match else os.environ.get("GITHUB_REPOSITORY"))
    if not slug or not re.fullmatch(r"[\w.-]+/[\w.-]+", slug):
        raise TableError(f"no GitHub repository for {root}: pass --repo OWNER/NAME or set \"repo\" in {OVERRIDES}")
    return slug


def default_branch(root: Path, given: str | None, config: dict) -> str:
    """--branch, the override file, origin/HEAD, then develop; CI clones have no origin/HEAD."""
    head = git(root, "symbolic-ref", "--short", "refs/remotes/origin/HEAD").removeprefix("origin/")
    return given or config.get("branch") or head or "develop"


def load_config(root: Path) -> dict:
    path = root / OVERRIDES
    if not path.is_file():
        return {}
    try:
        config = json.loads(path.read_text(encoding="utf-8"))
    except (ValueError, UnicodeDecodeError) as exc:
        raise TableError(f"{OVERRIDES}: {exc}") from exc
    if not isinstance(config, dict) or set(config) - KEYS:
        raise TableError(f"{OVERRIDES}: an object of {sorted(KEYS)} only")
    return config


def checked(entry: object, where: str, keys: set[str]) -> dict:
    if not isinstance(entry, dict) or set(entry) - keys:
        raise TableError(f"{OVERRIDES}: {where} takes {sorted(keys)} only")
    group = entry.get("group")
    if group is not None and group not in GROUPS[:-1]:
        raise TableError(f"{OVERRIDES}: {where} names group {group!r}, not one of {list(GROUPS[:-1])}")
    return entry


def group_of(entry: dict, name: str, file: str) -> str:
    return entry.get("group") or first_rule(name, file=file)[0]


def rank_of(entry: dict, group: str, name: str, file: str, label: str) -> int:
    """The rule that placed it; a group override ranks by the first rule its label or name matches, of any group."""
    found, rank = first_rule(name, file=file)
    return rank if group == found else first_rule(label, name)[1]


def workflow_badges(root: Path, slug: str, branch: str, config: dict) -> list[Badge]:
    folder = root / ".github" / "workflows"
    names = [n for n in workflows(root) if not call_only(folder / n)]
    exempt = set(load_allow(root / ALLOW)[0]) if (root / ALLOW).is_file() else set()
    overrides = config.get("workflows", {})
    for file in overrides:
        if file not in names or file in exempt:
            raise TableError(f"{OVERRIDES}: workflows.{file} names no badged workflow; delete it")
    badges = []
    for file in (n for n in names if n not in exempt):
        try:
            doc = load_yaml(folder / file)
        except (ParseError, UnicodeDecodeError):
            doc = {}
        name = str(value(doc, "name") or "")
        entry = checked(overrides.get(file, {}), f"workflows.{file}", ENTRY_KEYS)
        group = group_of(entry, name, Path(file).stem)
        label = entry.get("label") or default_label(name, file, group)
        ref = entry.get("branch") or ("main" if main_only(doc) else branch)
        rank = rank_of(entry, group, name, Path(file).stem, label)
        badges.append(Badge(group, rank, file, status(slug, file, label, ref)))
    return badges


def extra_badges(slug: str, config: dict) -> list[Badge]:
    """GitHub's dynamic workflows have no file; their badge carries no branch unless one is given."""
    badges = []
    for num, raw in enumerate(config.get("extra", [])):
        entry = checked(raw, f"extra[{num}]", ENTRY_KEYS | {"path"})
        path, label = entry.get("path"), entry.get("label")
        if not path or not label:
            raise TableError(f"{OVERRIDES}: extra[{num}] needs a path and a label")
        group = group_of(entry, label, path)
        badges.append(Badge(group, rank_of(entry, group, label, path, label), path,
                            status(slug, path, label, entry.get("branch"))))
    return badges


def endpoint_badges(config: dict) -> list[Badge]:
    """A shields.io endpoint badge for a JSON file the repository publishes (its own results, not a workflow's).

    The file is shields' schema: schemaVersion, label, message and color. `link` is where the badge goes.
    """
    badges = []
    for num, raw in enumerate(config.get("endpoints", [])):
        entry = checked(raw, f"endpoints[{num}]", ENDPOINT_KEYS)
        url, label = entry.get("url"), entry.get("label")
        if not isinstance(url, str) or not url.startswith("https://") or not label:
            raise TableError(f"{OVERRIDES}: endpoints[{num}] needs an https url and a label")
        group = group_of(entry, label, url)
        src = f"{ENDPOINT}?url={quote(url, safe='')}&style=flat-square"
        badges.append(Badge(group, rank_of(entry, group, label, url, label), url,
                            link(entry.get("link") or url, label, src)))
    return badges


def release_badge(slug: str) -> Badge:
    """The newest release GitHub calls latest, ahead of the release workflows."""
    label = "Latest release"
    return Badge("Release", -1, "", link(f"https://github.com/{slug}/releases/latest", label,
                                         f"{RELEASE}/{slug}?label={quote(label)}&style=flat-square"))


def community_badges(slug: str, config: dict) -> list[Badge]:
    if config.get("community") is False:
        return []
    owner, repo = slug.split("/")
    rows = json.loads(COMMUNITY.read_text(encoding="utf-8"))["badges"]
    fill = {"owner": owner, "repo": repo}
    return [Badge("Community", num, "", link(row["href"].format(**fill), row["label"], row["src"].format(**fill)))
            for num, row in enumerate(rows)]


def table(root: Path, repo: str | None = None, branch: str | None = None) -> str:
    config = load_config(root)
    slug = repo_slug(root, repo, config)
    badges = ([release_badge(slug)] + workflow_badges(root, slug, default_branch(root, branch, config), config)
              + extra_badges(slug, config) + endpoint_badges(config) + community_badges(slug, config))
    rows = ['<table align="center">']
    for group in GROUPS:
        cells = [b.html for b in sorted((b for b in badges if b.group == group), key=lambda b: (b.rank, b.key))]
        if cells:
            rows.append(f'<tr><td align="right"><b>{group}</b></td><td>{" ".join(cells)}</td></tr>')
    rows.append("</table>")
    return "\n".join(rows)


def spliced(text: str, block: str) -> str:
    """The README with the block between its markers; each marker once, on its own line."""
    starts, ends = text.count(START), text.count(END)
    if (starts, ends) != (1, 1) or text.index(START) > text.index(END):
        raise TableError(f"{README} needs one {START} line and, below it, one {END} line where the badge "
                         f"table goes, under the title block (found {starts} and {ends})")
    head, rest = text.split(START, 1)
    return f"{head}{START}\n{block}\n{END}{rest.split(END, 1)[1]}"


def drift(root: Path, repo: str | None = None, branch: str | None = None) -> str:
    """The unified diff from the README to what --write would write; empty when they agree."""
    text = (root / README).read_text(encoding="utf-8")
    want = spliced(text, table(root, repo, branch))
    return "".join(difflib.unified_diff(text.splitlines(True), want.splitlines(True), README, f"{README} (generated)"))


def run(args: argparse.Namespace) -> int:
    root = Path(args.root)
    if not (root / README).is_file():
        raise TableError(f"no {README} at {root}")
    if args.check:
        diff = drift(root, args.repo, args.branch)
        sys.stderr.write(diff)
        if diff:
            print(f"FAIL: {README}'s badge block is stale; run readme_badge_table.py --root {root} --write",
                  file=sys.stderr)
        return 1 if diff else 0
    block = table(root, args.repo, args.branch)
    if not args.write:
        print(block)
        return 0
    path = root / README
    path.write_text(spliced(path.read_text(encoding="utf-8"), block), encoding="utf-8", newline="")
    print(f"wrote the badge block of {path}")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=(__doc__ or "").splitlines()[0])
    parser.add_argument("--root", required=True, help="the repository whose README.md carries the block")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--write", action="store_true", help="replace the block between the markers")
    mode.add_argument("--check", action="store_true", help="exit 1 when the block differs from --write's")
    parser.add_argument("--repo", help="OWNER/NAME (default: the override file, then the origin URL)")
    parser.add_argument("--branch", help="the default branch (default: the override file, origin/HEAD, develop)")
    args = parser.parse_args(argv)
    try:
        return run(args)
    except (TableError, OSError, UnicodeDecodeError) as exc:
        print(f"ERROR: readme-badge-table: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
