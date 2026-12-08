#!/usr/bin/env python3
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT
"""Pins the riscv64 engine DEPS snapshot: git by commit, CIPD by tag. Not covered: live fetch, provenance, hooks, tag re-pointing."""
import argparse
import ast
import os
import re
import sys
from typing import Any

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
ALLOW_REL = "linux/scripts/engine-deps.allow"
VERSIONS_REL = "linux/scripts/01-core/versions.env"
ROW_NAME = "riscv64-flutter-engine"
ROW_RULE = "commit+tag"
GIT_PIN = re.compile(r"@[0-9a-f]{40}$")
HEX40 = re.compile(r"[0-9a-f]{40}")
TAG = re.compile(r"[a-z][a-z_]*:\S+")
DIGEST_ID = re.compile(r"[A-Za-z0-9_-]{43,44}|[0-9a-f]{64}")
COMMIT_LINE = re.compile(r"^FLUTTER_RISCV64_MAIN_COMMIT=([0-9a-f]{40})$", re.MULTILINE)


class DepsError(Exception):
    pass


def _is_var(node: ast.expr) -> bool:
    return (isinstance(node, ast.Call) and isinstance(node.func, ast.Name)
            and node.func.id == "Var" and len(node.args) == 1 and not node.keywords)


def _var(node: ast.Call, env: dict[str, ast.expr], stack: tuple[str, ...]) -> Any:
    name = _eval(node.args[0], env, stack)
    if name not in env:
        raise DepsError(f"line {node.lineno}: Var({name!r}) is not in vars")
    if name in stack:
        raise DepsError(f"line {node.lineno}: Var({name!r}) loops")
    return _eval(env[name], env, stack + (name,))


def _join(node: ast.BinOp, env: dict[str, ast.expr], stack: tuple[str, ...]) -> str:
    left, right = _eval(node.left, env, stack), _eval(node.right, env, stack)
    if not (isinstance(left, str) and isinstance(right, str)):
        raise DepsError(f"line {node.lineno}: '+' joins two strings only")
    return left + right


def _eval_dict(node: ast.Dict, env: dict[str, ast.expr], stack: tuple[str, ...]) -> dict[Any, Any]:
    out: dict[Any, Any] = {}
    for key_node, value_node in zip(node.keys, node.values):
        if key_node is None:
            raise DepsError(f"line {node.lineno}: '**' is not allowed")
        key = _eval(key_node, env, stack)
        if not isinstance(key, str) or key in out:
            raise DepsError(f"line {key_node.lineno}: key {key!r} is not a unique string")
        out[key] = _eval(value_node, env, stack)
    return out


def _eval(node: ast.expr, env: dict[str, ast.expr], stack: tuple[str, ...]) -> Any:
    if isinstance(node, ast.Constant):
        return node.value
    if isinstance(node, ast.Dict):
        return _eval_dict(node, env, stack)
    if isinstance(node, ast.List):
        return [_eval(item, env, stack) for item in node.elts]
    if isinstance(node, ast.BinOp) and isinstance(node.op, ast.Add):
        return _join(node, env, stack)
    if _is_var(node):
        return _var(node, env, stack)
    raise DepsError(f"line {node.lineno}: {type(node).__name__} is not a literal, '+' or Var()")


def _top(tree: ast.Module, name: str) -> ast.expr | None:
    for stmt in tree.body:
        if isinstance(stmt, ast.Assign) and any(isinstance(t, ast.Name) and t.id == name for t in stmt.targets):
            return stmt.value
    return None


def _vars_env(tree: ast.Module) -> dict[str, ast.expr]:
    node = _top(tree, "vars")
    if node is None:
        return {}
    if not isinstance(node, ast.Dict):
        raise DepsError("vars is not a dict literal")
    env: dict[str, ast.expr] = {}
    for key_node, value_node in zip(node.keys, node.values):
        if key_node is None:
            raise DepsError(f"line {node.lineno}: '**' is not allowed")
        name = _eval(key_node, {}, ())
        if not isinstance(name, str) or name in env:
            raise DepsError(f"line {key_node.lineno}: vars key {name!r} is not a unique string")
        env[name] = value_node
    return env


def _load_deps(text: str) -> dict[str, Any]:
    tree = ast.parse(text)
    node = _top(tree, "deps")
    if not isinstance(node, ast.Dict):
        raise DepsError("no deps = {...} dict literal")
    return _eval_dict(node, _vars_env(tree), ())


def _tag_problem(version: Any) -> str:
    if not isinstance(version, str):
        return "not a string"
    if TAG.fullmatch(version):
        return ""
    if DIGEST_ID.fullmatch(version):
        return "a digest-shaped ID, not a tag"
    if ":" not in version:
        return "a bare version or ref (no key:), not a tag"
    return "not a key:value tag"


def _cipd_errors(path: str, spec: dict[str, Any]) -> list[str]:
    packages = spec.get("packages")
    if not isinstance(packages, list) or not packages:
        return [f"{path}: CIPD entry lists no packages"]
    out = []
    for pkg in packages:
        name = pkg.get("package", "?") if isinstance(pkg, dict) else "?"
        version = pkg.get("version") if isinstance(pkg, dict) else None
        why = _tag_problem(version)
        if why:
            out.append(f"{path}: CIPD {name} version {version!r} is {why}")
    return out


def _dep_kind(spec: Any) -> str:
    if isinstance(spec, str):
        return "git"
    if isinstance(spec, dict) and spec.get("dep_type") == "cipd":
        return "cipd"
    if isinstance(spec, dict) and spec.get("dep_type", "git") == "git" and isinstance(spec.get("url"), str):
        return "git"
    return "unknown"


def _entry(path: str, spec: Any) -> tuple[str, list[str]]:
    kind = _dep_kind(spec)
    if kind == "git":
        url = spec if isinstance(spec, str) else spec["url"]
        return kind, [] if GIT_PIN.search(url) else [f"{path}: git dependency is not pinned by a 40-hex commit"]
    if kind == "cipd":
        return kind, _cipd_errors(path, spec)
    return kind, [f"{path}: unknown dep_type or shape {spec!r:.60}"]


def _check_deps(text: str, errors: list[str]) -> tuple[int, int]:
    try:
        deps = _load_deps(text)
    except (SyntaxError, DepsError) as exc:
        errors.append(f"snapshot is not evaluable: {exc}")
        return 0, 0
    counts = {"git": 0, "cipd": 0}
    for path, spec in deps.items():
        kind, bad = _entry(path, spec)
        errors.extend(bad)
        if kind in counts and not bad:
            counts[kind] += 1
    if not any(counts.values()):
        errors.append("DEPS names no dependency; the gate would assert nothing")
    return counts["git"], counts["cipd"]


def _versions_commit(root: str) -> str:
    path = os.path.join(root, VERSIONS_REL)
    if not os.path.isfile(path):
        return ""
    with open(path, encoding="utf-8") as fh:
        match = COMMIT_LINE.search(fh.read())
    return match.group(1) if match else ""


def _row(root: str, errors: list[str]) -> list[str] | None:
    path = os.path.join(root, ALLOW_REL)
    if not os.path.isfile(path):
        errors.append(f"{ALLOW_REL} is missing: no exception row")
        return None
    with open(path, encoding="utf-8") as fh:
        rows = [ln.strip() for ln in fh if ln.strip() and not ln.lstrip().startswith("#")]
    if len(rows) != 1:
        errors.append(f"{ALLOW_REL}: expected one exception row, found {len(rows)}")
        return None
    fields = [f.strip() for f in rows[0].split("|")]
    if len(fields) != 5:
        errors.append(f"{ALLOW_REL}: a row is 'name | snapshot | commit | rule | reason' ({len(fields)} fields)")
        return None
    return fields


def _row_checks(root: str, fields: list[str], errors: list[str]) -> str | None:
    name, snapshot, commit, rule, reason = fields
    if name != ROW_NAME:
        errors.append(f"row name is {name!r}, not {ROW_NAME!r}")
    if rule != ROW_RULE:
        errors.append(f"row rule is {rule!r}, not {ROW_RULE!r}")
    if not reason:
        errors.append("row has no reason")
    if not HEX40.fullmatch(commit):
        errors.append(f"row commit {commit!r} is not a 40-hex commit")
    pinned = _versions_commit(root)
    if pinned != commit:
        errors.append(f"row commit {commit[:12]} drifted from {VERSIONS_REL} ({pinned[:12] or 'no commit'})")
    path = os.path.join(root, snapshot)
    if not os.path.isfile(path):
        errors.append(f"snapshot {snapshot} is missing")
        return None
    with open(path, encoding="utf-8") as fh:
        return fh.read()


def run(root: str) -> tuple[list[str], int, int, str]:
    errors: list[str] = []
    fields = _row(root, errors)
    if fields is None:
        return errors, 0, 0, ""
    text = _row_checks(root, fields, errors)
    if text is None:
        return errors, 0, 0, fields[2]
    git, cipd = _check_deps(text, errors)
    return errors, git, cipd, fields[2]


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", default=ROOT, help="the checkout to read (default: this one)")
    args = parser.parse_args(argv)
    errors, git, cipd, commit = run(os.path.abspath(args.root))
    if errors:
        for msg in errors:
            print(f"FAIL: {msg}", file=sys.stderr)
        print(f"FAIL: riscv64 engine DEPS: {len(errors)} problem(s)", file=sys.stderr)
        return 1
    print(f"OK: riscv64 engine DEPS at {commit[:12]}: {git} git dependencies pinned by commit, "
          f"{cipd} CIPD packages pinned by tag")
    return 0


if __name__ == "__main__":
    sys.exit(main())
