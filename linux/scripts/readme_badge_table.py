#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""Writes a README's badge block: a two-column table, one row per group, the family's one badge set.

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
from verify_readme_badges import MARKER as START
from verify_readme_badges import README, workflows
from verify_workflow_conventions import ParseError, YamlNode, load_yaml, value

HUB = Path(__file__).resolve().parents[2]
COMMUNITY = HUB / "shared" / "config" / "readme-community.json"
OVERRIDES = Path(".github") / "readme-badges.json"
END = "<!-- readme-badges:end -->"
GROUPS = ("Build", "Platforms", "Release", "Quality", "Security", "Community")
# The set every repository shows, in this order: group, label, and the file names that carry it; the first one present wins.
CORE: tuple[tuple[str, str, tuple[str, ...]], ...] = (
    ("Build", "Build", ("linux-x64.yml", "check.yml", "web.yml")),
    ("Build", "Nightly", ("nightly.yml",)),
    ("Build", "Docs", ("docs.yml",)),
    ("Release", "Release", ("release.yml",)),
    ("Quality", "Lint gates", ("lint-gates.yml",)),
    ("Quality", "Code quality", ("code-quality-report.yml",)),
    ("Quality", "Python static", ("python-static.yml",)),
    ("Quality", "PowerShell", ("powershell-quality.yml",)),
    ("Quality", "Submodule pins", ("submodule-pins.yml",)),
    ("Security", "Security audit", ("security-audit.yml",)),
    ("Security", "CodeQL", ("codeql.yml",)),
    ("Security", "Renovate", ("renovate-entrypoint.yml",)),
)
# A platform lane runs inside Nightly, so its own status is the last manual run's; the badge names it and claims none.
PLATFORMS: tuple[tuple[str, tuple[str, ...]], ...] = (
    ("Linux x64", ("linux-x64.yml",)),
    ("Linux arm64", ("linux-arm64.yml",)),
    ("Linux riscv64", ("linux-riscv64.yml",)),
    ("Windows x64", ("windows-x64.yml",)),
    ("Windows arm64", ("windows-arm64.yml", "windows-arm64-cross.yml")),
    ("Android", ("android.yml",)),
    ("Web", ("web.yml", "web-browser.yml")),
    ("Linux GPU", ("linux-gpu-candidates.yml", "linux-gpu-candidate.yml", "linux-gpu-inventory.yml")),
    ("Windows GPU", ("windows-gpu-candidates.yml", "windows-directml.yml")),
)
SHIELD = "https://img.shields.io/github/actions/workflow/status"
ENDPOINT = "https://img.shields.io/endpoint"
RELEASE = "https://img.shields.io/github/v/release"
STATIC = "https://img.shields.io/badge"
KEYS = {"repo", "branch", "community", "endpoints"}
ENDPOINT_KEYS = {"label", "url", "link"}


class TableError(Exception):
    """The block cannot be written: no markers, no repository, or a bad override file."""


@dataclass(frozen=True)
class Badge:
    group: str
    html: str


def reported(doc: YamlNode, branch: str) -> tuple[str | None, str | None] | None:
    """(branch, event) of the runs that speak for the default branch; None when nothing starts the workflow by itself.

    A pull request from develop to main has develop as its head too, so a pushed workflow counts its push runs only.
    """
    on = value(doc, "on")
    events = [on] if isinstance(on, str) else on
    if not isinstance(events, (dict, list)):
        return None
    push = value(on, "push")
    names, tags = value(push, "branches"), value(push, "tags")
    pushed = [names] if isinstance(names, str) else names or []
    if "push" in events and (branch in pushed or not (pushed or tags)):
        return branch, "push"
    if "schedule" in events:
        return branch, None
    if "main" in pushed:
        return "main", "push"
    return (None, "push") if tags else None


def link(href: str, label: str, src: str) -> str:
    return (f'<a href="{html.escape(href)}"><img alt="{html.escape(label)}" '
            f'src="{html.escape(src)}"></a>')


def status(slug: str, path: str, label: str, branch: str | None, event: str | None) -> str:
    query = "".join(f"{key}={quote(text, safe='')}&" for key, text in (("branch", branch), ("event", event)) if text)
    return link(f"https://github.com/{slug}/actions/workflows/{path}", label,
                f"{SHIELD}/{slug}/{path}?{query}label={quote(label, safe='')}&style=flat-square")


def static(href: str, label: str, color: str) -> str:
    return link(href, label, f"{STATIC}/{quote(label, safe='')}-{color}?style=flat-square")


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


def core_badges(root: Path, slug: str, branch: str) -> list[Badge]:
    folder, present = root / ".github" / "workflows", set(workflows(root))
    badges = []
    for group, label, files in CORE:
        for file in (f for f in files if f in present):
            try:
                runs = reported(load_yaml(folder / file), branch)
            except (ParseError, UnicodeDecodeError):
                runs = None
            if runs:
                badges.append(Badge(group, status(slug, file, label, *runs)))
                break
    return badges


def endpoints(config: dict) -> dict[str, str]:
    """A platform's own result, by label: a shields.io endpoint badge for a JSON file the repository publishes."""
    badges = {}
    for num, entry in enumerate(config.get("endpoints", [])):
        where = f"{OVERRIDES}: endpoints[{num}]"
        if not isinstance(entry, dict) or set(entry) - ENDPOINT_KEYS:
            raise TableError(f"{where} takes {sorted(ENDPOINT_KEYS)} only")
        url, label = entry.get("url"), entry.get("label")
        if not isinstance(url, str) or not url.startswith("https://"):
            raise TableError(f"{where} needs an https url")
        if label not in {name for name, _ in PLATFORMS}:
            raise TableError(f"{where} needs a platform's label, not {label!r}")
        badges[label] = link(entry.get("link") or url, label,
                             f"{ENDPOINT}?url={quote(url, safe='')}&style=flat-square")
    return badges


def platform_badges(root: Path, slug: str, config: dict) -> list[Badge]:
    present, results = set(workflows(root)), endpoints(config)
    badges = []
    for label, files in PLATFORMS:
        file = next((f for f in files if f in present), None)
        if file:
            page = f"https://github.com/{slug}/actions/workflows/{file}"
            badges.append(Badge("Platforms", results.get(label) or static(page, label, "blue")))
    return badges


def release_badge(slug: str) -> Badge:
    """The newest release GitHub calls latest, ahead of the release workflows."""
    label = "Latest release"
    return Badge("Release", link(f"https://github.com/{slug}/releases/latest", label,
                                 f"{RELEASE}/{slug}?label={quote(label)}&style=flat-square"))


def community_badges(slug: str, config: dict) -> list[Badge]:
    if config.get("community") is False:
        return []
    owner, repo = slug.split("/")
    rows = json.loads(COMMUNITY.read_text(encoding="utf-8"))["badges"]
    fill = {"owner": owner, "repo": repo}
    return [Badge("Community", link(row["href"].format(**fill), row["label"], row["src"].format(**fill)))
            for row in rows]


def table(root: Path, repo: str | None = None, branch: str | None = None) -> str:
    config = load_config(root)
    slug = repo_slug(root, repo, config)
    every = Badge("Build", static(f"https://github.com/{slug}/actions", "All workflows", "lightgrey"))
    badges = ([release_badge(slug), *core_badges(root, slug, default_branch(root, branch, config)), every]
              + platform_badges(root, slug, config) + community_badges(slug, config))
    rows = ['<table align="center">']
    for group in GROUPS:
        cells = [b.html for b in badges if b.group == group]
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
