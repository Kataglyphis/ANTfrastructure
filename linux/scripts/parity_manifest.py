#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""A consumer's target x feature parity manifest, and the support matrix page rendered from it.

Every cell names a test, an approved n/a or the backlog row that closes it; the page's block must be the rendering.
docs/readme-and-docs-gates.md#parity-manifest-parity
"""
import argparse
import os
import re
import sys
import tomllib
from collections.abc import Iterator
from typing import NamedTuple

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gate_scope

HUB = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CONFIG = "quality-report.toml"
BACKLOG = "BACKLOG.md"
BEGIN = "<!-- parity-matrix:begin -->"
END = "<!-- parity-matrix:end -->"
CELL_KEYS = frozenset({"test", "gap", "na", "approved"})
APPROVED = re.compile(r"^\S.*\b\d{4}-\d{2}-\d{2}\b")
WORD = {"test": "yes", "partial": "part", "gap": "no", "na": "n/a"}
LEGEND = ("`yes` a test proves it, `part` a test proves part and a row closes the rest, "
          "`no` a row closes it, `n/a` approved as not applicable.")


class Problem(NamedTuple):
    """One finding, in the row shape verify_agents_drift.Finding has."""

    check: str
    path: str
    line: int
    detail: str


class Parity(NamedTuple):
    """Where quality-report.toml's [parity] table puts the manifest and the page."""

    manifest: str
    matrix: str


def declared(root: str) -> Parity | None:
    """The [parity] table, or None for a consumer that keeps no manifest."""
    path = os.path.join(root, CONFIG)
    if not os.path.isfile(path):
        return None
    table = _toml(root, CONFIG).get("parity")
    if table is None:
        return None
    if not table.get("manifest") or not table.get("matrix"):
        raise gate_scope.ScopeError(f"{CONFIG} [parity] must declare manifest and matrix")
    return Parity(table["manifest"], table["matrix"])


def _read(root: str, rel: str) -> str:
    with open(os.path.join(root, rel), encoding="utf-8") as fh:
        return fh.read()


def _toml(root: str, rel: str) -> dict:
    """Malformed input stops the gate rather than shrink it."""
    try:
        return tomllib.loads(_read(root, rel))
    except (tomllib.TOMLDecodeError, OSError) as exc:
        raise gate_scope.ScopeError(f"{rel}: {exc}") from exc


def _as_list(value: object) -> list[str]:
    return [value] if isinstance(value, str) else list(value) if isinstance(value, list) else []


def status(cell: dict) -> str:
    """test, partial (a test and a row for the rest), gap or na."""
    if "na" in cell:
        return "na"
    if "test" in cell:
        return "partial" if "gap" in cell else "test"
    return "gap"


def _rows(doc: dict, key: str, fields: tuple[str, ...], rel: str) -> Iterator[Problem]:
    seen: set[str] = set()
    for row in doc.get(key, []):
        missing = [f for f in fields if not isinstance(row.get(f), str) or not row[f]]
        if missing:
            yield Problem("parity-schema", rel, 1, f"a [[{key}]] row lacks {', '.join(missing)}")
        elif row["id"] in seen:
            yield Problem("parity-schema", rel, 1, f"[[{key}]] {row['id']} is declared twice")
        else:
            seen.add(row["id"])


def check_schema(doc: dict, rel: str) -> Iterator[Problem]:
    """The version, the target and feature rows, and one cell table per target with one cell per feature."""
    if doc.get("schema_version") != 1:
        yield Problem("parity-schema", rel, 1, "schema_version must be 1")
    yield from _rows(doc, "target", ("id", "name", "accelerator"), rel)
    yield from _rows(doc, "feature", ("id", "title"), rel)
    targets = [t.get("id") for t in doc.get("target", [])]
    features = [f.get("id") for f in doc.get("feature", [])]
    if not targets or not features:
        yield Problem("parity-schema", rel, 1, "the manifest needs at least one [[target]] and one [[feature]]")
    cells = doc.get("cells", {})
    for target in sorted(set(cells) - set(targets)):
        yield Problem("parity-schema", rel, 1, f"[cells.{target}] names no declared target")
    for target in targets:
        row = cells.get(target, {})
        for feature in features:
            if feature not in row:
                yield Problem("parity-cell", rel, 1, f"{target} {feature} has no test, n/a or gap")
        for feature in sorted(set(row) - set(features)):
            yield Problem("parity-schema", rel, 1, f"[cells.{target}] names undeclared feature {feature}")


def _open_ids(backlog: str) -> set[str]:
    """Every ID-like word the backlog names outside a ticked row."""
    found: set[str] = set()
    for line in backlog.splitlines():
        if not line.lstrip().startswith("- [x]"):
            found.update(re.findall(r"[A-Za-z][\w-]*\d(?:\.\d+)*", line))
    return found


def _test_problem(root: str, ref: str, tracked: frozenset[str]) -> str | None:
    """`path` or `path::text`: a tracked file, and the text in it."""
    path, _, text = ref.partition("::")
    if path not in tracked:
        return f"test {path} is not a tracked file"
    if text and text not in _read(root, path):
        return f"test {path} does not contain {text!r}"
    return None


def check_cell(root: str, where: str, cell: object, ctx: tuple[str, frozenset[str], set[str]]) -> Iterator[Problem]:
    """One cell: its shape, its tests, its approval and its open rows."""
    rel, tracked, open_ids = ctx
    if not isinstance(cell, dict) or not cell or set(cell) - CELL_KEYS:
        yield Problem("parity-cell", rel, 1, f"{where} must be a table of {', '.join(sorted(CELL_KEYS))}")
        return
    if "na" in cell:
        if set(cell) != {"na", "approved"} or not APPROVED.match(str(cell["approved"])):
            yield Problem("parity-cell", rel, 1, f"{where} n/a needs only `approved = \"<who> <YYYY-MM-DD>...\"`")
        return
    if "approved" in cell:
        yield Problem("parity-cell", rel, 1, f"{where} approves nothing: only an n/a is approved")
    if "test" not in cell and "gap" not in cell:
        yield Problem("parity-cell", rel, 1, f"{where} has no test, n/a or gap")
    for ref in _as_list(cell.get("test")):
        problem = _test_problem(root, ref, tracked)
        if problem:
            yield Problem("parity-test", rel, 1, f"{where}: {problem}")
    for row in _as_list(cell.get("gap")):
        if row not in open_ids:
            yield Problem("parity-gap", rel, 1, f"{where}: gap {row} is no open row of {BACKLOG}")


def check_cells(root: str, rel: str, doc: dict, tracked: frozenset[str]) -> Iterator[Problem]:
    """Every declared cell against the tree and the backlog."""
    path = os.path.join(root, BACKLOG)
    open_ids = _open_ids(_read(root, BACKLOG)) if os.path.isfile(path) else set()
    ctx = (rel, tracked, open_ids)
    for target, row in sorted(doc.get("cells", {}).items()):
        for feature, cell in sorted(row.items()):
            yield from check_cell(root, f"{target} {feature}", cell, ctx)


def _cell_word(cell: dict) -> str:
    return WORD[status(cell)] if isinstance(cell, dict) and cell else "?"


def _open_lines(doc: dict) -> list[str]:
    """Per backlog row, the features it closes and where; `every target` when it is all of them."""
    by_row: dict[str, dict[str, list[str]]] = {}
    for feature in doc["feature"]:
        for target in doc["target"]:
            for row in _as_list(doc.get("cells", {}).get(target["id"], {}).get(feature["id"], {}).get("gap")):
                by_row.setdefault(row, {}).setdefault(feature["id"], []).append(target["name"])
    total = len(doc["target"])
    return [f"- **{row}**: " + "; ".join(
        f"{fid} on {'every target' if len(where) == total else ', '.join(where)}" for fid, where in features.items())
        for row, features in sorted(by_row.items(), key=lambda kv: _natural(kv[0]))]


def _natural(text: str) -> list[tuple[int, str]]:
    """TP-W2.1 before TP-W11.1."""
    return [(int(part), "") if part.isdigit() else (-1, part) for part in re.split(r"(\d+)", text)]


def _na_lines(doc: dict) -> list[str]:
    grouped: dict[tuple[str, str, str], list[str]] = {}
    for target in doc["target"]:
        row = doc.get("cells", {}).get(target["id"], {})
        for feature in doc["feature"]:
            cell = row.get(feature["id"], {})
            if status(cell) == "na":
                grouped.setdefault((feature["id"], cell["na"], cell["approved"]), []).append(target["name"])
    return [f"- **{fid}** on {', '.join(where)}: {why} ({who})" for (fid, why, who), where in grouped.items()]


def render(doc: dict, manifest: str) -> str:
    """The block between the markers: the matrix, then the open and the n/a cells."""
    targets = doc["target"]
    head = "| Feature | " + " | ".join(f"{t['name']} ({t['accelerator']})" for t in targets) + " |"
    rule = "| --- | " + " | ".join(":---:" for _ in targets) + " |"
    rows = [f"| {f['id']} {f['title']} | "
            + " | ".join(_cell_word(doc.get("cells", {}).get(t["id"], {}).get(f["id"], {})) for t in targets) + " |"
            for f in doc["feature"]]
    out = [BEGIN, f"<!-- Rendered from {manifest} by the hub's parity_manifest.py --write; edit the manifest. -->",
           "", head, rule, *rows, "", LEGEND, ""]
    opened, na = _open_lines(doc), _na_lines(doc)
    if opened:
        out += ["The rows that close the `part` and `no` cells:", "", *opened, ""]
    if na:
        out += ["Not applicable, with the approval:", "", *na, ""]
    return "\n".join([*out, END])


def _block(text: str) -> str | None:
    start, stop = text.find(BEGIN), text.find(END)
    if start < 0 or stop < start:
        return None
    return text[start:stop + len(END)]


def _cells(line: str) -> list[str]:
    return [c.strip() for c in line.strip().strip("|").split("|")]


def _row_diffs(want: str, have: str) -> list[str]:
    """The cells a table row of the page says differently from the rendering."""
    head = next((_cells(line) for line in want.splitlines() if line.startswith("| Feature |")), [])
    want_rows = {_cells(line)[0]: _cells(line) for line in want.splitlines() if line.startswith("| ")}
    diffs = []
    for line in have.splitlines():
        cells = _cells(line) if line.startswith("| ") else []
        expected = want_rows.get(cells[0]) if cells else None
        if expected and len(expected) == len(cells) and expected != cells:
            diffs += [f"{cells[0]}, {head[i] if i < len(head) else i}: the page says {cells[i]!r}, the manifest {expected[i]!r}"
                      for i in range(1, len(cells)) if cells[i] != expected[i]]
    return diffs


def check_matrix(root: str, parity: Parity, doc: dict) -> Iterator[Problem]:
    """The page's block must be the manifest's rendering, cell for cell."""
    if not os.path.isfile(os.path.join(root, parity.matrix)):
        yield Problem("parity-matrix", parity.matrix, 1, "the support matrix page does not exist")
        return
    have = _block(_read(root, parity.matrix))
    want = render(doc, parity.manifest)
    if have is None:
        yield Problem("parity-matrix", parity.matrix, 1, f"no {BEGIN} ... {END} block")
    elif have != want:
        diffs = _row_diffs(want, have) or ["the block is not the manifest's rendering"]
        for diff in diffs:
            yield Problem("parity-matrix", parity.matrix, 1, f"{diff}; run parity_manifest.py --write")


def grade(root: str, tracked: frozenset[str]) -> list[Problem]:
    """Every parity finding of a consumer, or none when it declares no [parity]."""
    parity = declared(root)
    if parity is None:
        return []
    if parity.manifest not in tracked:
        raise gate_scope.ScopeError(f"{CONFIG} [parity] names an untracked manifest: {parity.manifest}")
    doc = _toml(root, parity.manifest)
    problems = list(check_schema(doc, parity.manifest))
    if problems:
        return problems
    problems += check_cells(root, parity.manifest, doc, tracked)
    problems += check_matrix(root, parity, doc)
    return problems


def write(root: str) -> str:
    """Replace the page's block with the manifest's rendering; the page path."""
    parity = declared(root)
    if parity is None:
        raise gate_scope.ScopeError(f"{CONFIG} declares no [parity]")
    doc = _toml(root, parity.manifest)
    schema = list(check_schema(doc, parity.manifest))
    if schema:
        raise gate_scope.ScopeError("; ".join(p.detail for p in schema))
    text = _read(root, parity.matrix)
    have = _block(text)
    if have is None:
        raise gate_scope.ScopeError(f"{parity.matrix} has no {BEGIN} ... {END} block")
    with open(os.path.join(root, parity.matrix), "w", encoding="utf-8", newline="\n") as fh:
        fh.write(text.replace(have, render(doc, parity.manifest)))
    return parity.matrix


def main() -> int:
    ap = argparse.ArgumentParser(description="Grade a parity manifest, or render its support matrix.")
    ap.add_argument("--root", default=None, help="the consumer repository (default: this repo)")
    ap.add_argument("--write", action="store_true", help="rewrite the page's matrix block from the manifest")
    args = ap.parse_args()
    try:
        root = gate_scope.resolve_root(args.root, HUB)
        if args.write:
            print(f"parity: wrote {write(root)}")
            return 0
        problems = grade(root, frozenset(gate_scope.tracked(root, [])))
    except (gate_scope.ScopeError, OSError) as exc:
        sys.stderr.write(f"parity: {exc}\n")
        return 2
    for problem in problems:
        print(f"{problem.path}:{problem.line}: {problem.check}: {problem.detail}")
    print(f"parity: {len(problems)} finding(s) in {root}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
