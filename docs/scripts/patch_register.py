#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""The local-patch register: docs/patches/*.json renders the register tables, and --check fails on a gap or a stale table.

Usage: patch_register.py [--root DIR] [--check | --write]
docs/patch-register.md#the-gate-patch-register
"""

from __future__ import annotations

import argparse
import os
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from deps_table import read_dependency_versions
from strict_json import loads as strict_loads
from verify_doc_links import HEADING, HTML_ANCHOR, slug, strip_fenced

FIELDS = ("id", "group", "lane", "repo", "change", "paths", "class", "importance", "status", "retired_by", "next", "evidence")
LANES = ("linux", "windows", "shared")
CLASSES = ("required", "optimisation", "workaround", "policy")
STATES = ("filed", "draft-ready", "fixed-upstream", "not-filed", "wont-file", "withdrawn")
UPSTREAM_STATES = ("open", "draft", "merged", "closed")
# Each tree holds upstream changes only; the two tool files beside them are not changes.
PATCH_TREES = ("linux/scripts/patches", "windows/scripts/patches", "linux/scripts/03-media/build/onnxruntime/build/patches")
SHARED_GLOB = "shared/upstream/*/patches"
NOT_CHANGES = {"linux/scripts/patches/generate-patches.sh", "windows/scripts/patches/README.md"}
DATA_DIR = "docs/patches"
PINS = "linux/scripts/01-core/versions.env"
NA = "n/a: "
REF = re.compile(r"^(?:(?P<gh>[\w.-]+/[\w.-]+)#(?P<num>\d+)|gitlab:(?P<gl>[\w./-]+)(?P<kind>[!#])(?P<glnum>\d+)|url:(?P<url>https?://\S+))$")
PATH = re.compile(r"^(?P<file>[^:]+?)(?::(?P<first>\d+)(?:-(?P<last>\d+))?|::(?P<symbol>.+))?$")
BLOCK = re.compile(r"<!-- generated:patch-register\.(?P<group>[a-z0-9-]+):start -->\n.*?<!-- generated:patch-register\.(?P=group):end -->",
                   re.DOTALL)
COLUMNS = ("ID", "Upstream", "Change", "Where", "Class", "Breaks without it", "Status", "Retired by", "Next")


def load_records(root: Path) -> list[dict]:
    """Every record of every docs/patches/*.json, in file order."""
    records: list[dict] = []
    for path in sorted((root / DATA_DIR).glob("*.json")):
        data = strict_loads(path.read_text(encoding="utf-8"))
        if not isinstance(data, list):
            raise TypeError(f"{path.relative_to(root)}: a register file is a JSON list of records")
        records.extend(data)
    return records


def change_files(root: Path) -> list[str]:
    """Every tracked-shaped file under the patch trees, repo-relative."""
    dirs = [root / d for d in PATCH_TREES] + sorted(root.glob(SHARED_GLOB))
    found = {p.relative_to(root).as_posix() for d in dirs if d.is_dir() for p in d.rglob("*") if p.is_file()}
    return sorted(found - NOT_CHANGES)


def _empty(value: object) -> bool:
    if isinstance(value, str):
        return not value.strip()
    if isinstance(value, (list, dict)):
        return not value or (isinstance(value, list) and any(_empty(v) for v in value))
    return value is None


def check_fields(rec: dict, pins: set[str]) -> list[str]:
    """A record's own faults: a missing or empty field, a word outside its vocabulary, a malformed ref or retirement."""
    rid = rec.get("id", "?")
    out = [f"{rid}: field '{f}' is missing or empty" for f in FIELDS if _empty(rec.get(f))]
    out += [f"{rid}: unknown field '{f}'" for f in rec if f not in FIELDS]
    for field, allowed in (("lane", LANES), ("class", CLASSES)):
        if rec.get(field) and rec[field] not in allowed:
            out.append(f"{rid}: {field} '{rec[field]}' is not one of {', '.join(allowed)}")
    status = rec.get("status")
    if isinstance(status, dict):
        out += check_status(rid, status)
    elif status is not None:
        out.append(f"{rid}: status is an object with state, refs and an optional note")
    retired = rec.get("retired_by")
    if isinstance(retired, str) and retired.strip() and not retired.startswith(NA):
        key = retired.split()[0]
        if key not in pins:
            out.append(f"{rid}: retired_by names '{key}', which is no pin in {PINS} or tool-pins.env; write '{NA}<reason>' instead")
    if retired == NA.strip() or retired == NA:
        out.append(f"{rid}: retired_by '{NA}' needs a reason")
    return out


def check_status(rid: str, status: dict) -> list[str]:
    out = []
    if status.get("state") not in STATES:
        out.append(f"{rid}: status.state '{status.get('state')}' is not one of {', '.join(STATES)}")
    out += [f"{rid}: unknown status field '{k}'" for k in status if k not in ("state", "refs", "note")]
    refs = status.get("refs", [])
    for ref in refs:
        if not isinstance(ref, dict) or not REF.match(str(ref.get("ref", ""))):
            out.append(f"{rid}: ref {ref!r} is not owner/repo#N, gitlab:<path>!N, gitlab:<path>#N or url:<https URL>")
        elif ref.get("upstream") not in UPSTREAM_STATES:
            out.append(f"{rid}: ref {ref['ref']} has upstream '{ref.get('upstream')}', not one of {', '.join(UPSTREAM_STATES)}")
    if status.get("state") == "filed" and not refs:
        out.append(f"{rid}: a filed record names its upstream issue or pull request in status.refs")
    return out


def check_path(root: Path, rid: str, entry: str) -> list[str]:
    """A path exists; a line range lies inside the file; a ::symbol occurs in it."""
    m = PATH.match(entry)
    if not m or not (root / m.group("file")).is_file():
        return [f"{rid}: path '{entry}' does not exist"]
    target = root / m.group("file")
    if m.group("first"):
        lines = target.read_text(encoding="utf-8", errors="replace").count("\n") + 1
        last = int(m.group("last") or m.group("first"))
        if int(m.group("first")) > last or last > lines:
            return [f"{rid}: path '{entry}' names lines past the file's {lines}"]
    if m.group("symbol") and m.group("symbol") not in target.read_text(encoding="utf-8", errors="replace"):
        return [f"{rid}: path '{entry}': '{m.group('symbol')}' no longer occurs in {m.group('file')}"]
    return []


def page_anchors(path: Path) -> set[str]:
    raw = path.read_text(encoding="utf-8")
    return {slug(m.group(2)) for m in HEADING.finditer(strip_fenced(raw))} | set(HTML_ANCHOR.findall(raw))


def check_evidence(root: Path, rid: str, entry: str) -> list[str]:
    page, _, anchor = entry.partition("#")
    if not (root / page).is_file():
        return [f"{rid}: evidence '{entry}' names no file"]
    if anchor and page.endswith(".md") and anchor not in page_anchors(root / page):
        return [f"{rid}: evidence '{entry}' names no heading or anchor of {page}"]
    return []


def _cell(text: str) -> str:
    return text.replace("|", "\\|").replace("\n", " ")


def _link(page: str, target: str) -> str:
    """A repo-relative target as seen from page."""
    file, _, anchor = target.partition("#")
    rel = "" if file == page else os.path.relpath(file, os.path.dirname(page))
    return rel + (f"#{anchor}" if anchor else "")


def _ref_url(ref: str) -> str:
    m = REF.match(ref)
    if m and m.group("gh"):
        return f"https://github.com/{m.group('gh')}/issues/{m.group('num')}"
    if m and m.group("gl"):
        kind = "merge_requests" if m.group("kind") == "!" else "issues"
        return f"https://gitlab.freedesktop.org/{m.group('gl')}/-/{kind}/{m.group('glnum')}"
    return m.group("url") if m else ""


def _ref_label(ref: str) -> str:
    m = REF.match(ref)
    if m and m.group("gl"):
        return f"{m.group('gl')}{m.group('kind')}{m.group('glnum')}"
    return ref.removeprefix("url:")


def render_status(status: dict) -> str:
    refs = ", ".join(f"[{_ref_label(r['ref'])}]({_ref_url(r['ref'])}) {r['upstream']}" for r in status.get("refs", []))
    parts = [status["state"]] + ([refs] if refs else []) + ([status["note"]] if status.get("note") else [])
    return "; ".join(parts)


def render_row(page: str, rec: dict) -> str:
    where = ", ".join(f"`{p}`" for p in rec["paths"])
    cells = (f"[{rec['id']}]({_link(page, rec['evidence'][0])})", rec["repo"], rec["change"], where, rec["class"],
             rec["importance"], render_status(rec["status"]), rec["retired_by"], rec["next"])
    return "| " + " | ".join(_cell(c) for c in cells) + " |"


def render_block(page: str, group: str, records: list[dict]) -> str:
    lines = [f"<!-- generated:patch-register.{group}:start -->",
             f"<!-- Written by docs/scripts/patch_register.py --write from {DATA_DIR}/; edit the records, not this table. -->",
             "", "| " + " | ".join(COLUMNS) + " |", "|" + " --- |" * len(COLUMNS)]
    lines += [render_row(page, r) for r in records]
    lines += ["", f"<!-- generated:patch-register.{group}:end -->"]
    return "\n".join(lines)


def find_blocks(root: Path) -> dict[str, list[str]]:
    """Group name to the pages that hold its block."""
    blocks: dict[str, list[str]] = {}
    for path in sorted((root / "docs").rglob("*.md")):
        for m in BLOCK.finditer(path.read_text(encoding="utf-8")):
            blocks.setdefault(m.group("group"), []).append(path.relative_to(root).as_posix())
    return blocks


def grade(root: Path, records: list[dict]) -> list[str]:
    """Every finding of the gate but the stale-table one."""
    pins = set(read_dependency_versions(root / PINS)) if (root / PINS).is_file() else set()
    findings: list[str] = []
    seen: set[str] = set()
    for rec in records:
        rid = str(rec.get("id"))
        if rid in seen:
            findings.append(f"{rid}: id used by two records")
        seen.add(rid)
        findings += check_fields(rec, pins)
        for entry in rec.get("paths") or []:
            findings += check_path(root, rid, entry)
        for entry in rec.get("evidence") or []:
            findings += check_evidence(root, rid, entry)
    matches = (PATH.match(p) for r in records for p in r.get("paths") or [])
    covered = {m.group("file") for m in matches if m}
    findings += [f"{f}: a local change with no record in {DATA_DIR}/" for f in change_files(root) if f not in covered]
    blocks = find_blocks(root)
    groups = {r.get("group") for r in records}
    findings += [f"group '{g}': no generated:patch-register.{g} block in docs/" for g in sorted(groups - set(blocks), key=str)]
    findings += [f"group '{g}': blocks in {', '.join(p)}; a group renders once" for g, p in blocks.items() if len(p) > 1]
    findings += [f"group '{g}': a block in {p[0]} that no record fills" for g, p in blocks.items() if g not in groups]
    return findings


def rendered_pages(root: Path, records: list[dict]) -> dict[str, str]:
    """Each page holding a block, with every block rendered from the records."""
    by_group: dict[str, list[dict]] = {}
    for rec in records:
        by_group.setdefault(rec["group"], []).append(rec)
    out: dict[str, str] = {}
    for group, pages in find_blocks(root).items():
        if group not in by_group or len(pages) != 1:
            continue
        page = pages[0]
        text = out.get(page) or (root / page).read_text(encoding="utf-8")
        out[page] = BLOCK.sub(lambda m, g=group, p=page: render_block(p, g, by_group[g]) if m.group("group") == g else m.group(0), text)
    return out


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--write", action="store_true", help="rewrite the generated tables")
    parser.add_argument("--check", action="store_true", help="fail on a finding or a stale table (the default)")
    parser.add_argument("--page", action="append", default=[], help="only this page's tables (repeatable)")
    args = parser.parse_args(argv)
    root = args.root.resolve()
    try:
        records = load_records(root)
    except (TypeError, ValueError) as exc:
        print(f"patch-register: {exc}", file=sys.stderr)
        return 1
    findings = grade(root, records)
    if findings:
        print("\n".join(f"patch-register: {f}" for f in findings), file=sys.stderr)
        print(f"patch-register: {len(findings)} finding(s); the schema is in docs/patch-register.md", file=sys.stderr)
    stale = []
    for page, text in rendered_pages(root, records).items():
        if args.page and page not in args.page:
            continue
        if text != (root / page).read_text(encoding="utf-8"):
            stale.append(page)
            if args.write:
                (root / page).write_text(text, encoding="utf-8", newline="\n")
    if stale and not args.write:
        print(f"patch-register: stale tables in {', '.join(stale)}; run python3 docs/scripts/patch_register.py --write",
              file=sys.stderr)
        return 1
    if findings:
        return 1
    verb = "rewrote" if stale else "checked"
    print(f"patch-register: {len(records)} records, {len(change_files(root))} patch files covered, {verb} the tables")
    return 0


if __name__ == "__main__":
    sys.exit(main())
