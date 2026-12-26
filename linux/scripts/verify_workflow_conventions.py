#!/usr/bin/env python3
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT
"""Ten fleet workflow conventions (the CHECKS below), asserted, with the three workflow_*_checks.py modules.

Usage: verify_workflow_conventions.py [<consumer root>]; see docs/gate-history.md#six-fleet-workflow-conventions-workflow-lint
Not covered: what a pinned SHA contains, actions fetched inside run: blocks, and container image digests.
"""
from __future__ import annotations

import json
import os
import re
import subprocess
import sys
from collections.abc import Callable, Iterable
from pathlib import Path
from typing import Never, TypeAlias

from workflow_gpu_checks import calls, check_gpu_packages
from workflow_ref_checks import hub_checkout_fault, hub_ref_fault, sha_pin_fault
from workflow_trigger_checks import check_concurrency, check_push_scope

HERE = Path(__file__).resolve().parent
HUB_ROOT = HERE.parent.parent
ALLOW = HERE / "workflow-conventions.allow"
CONSUMERS = HUB_ROOT / ".github" / "consumers.json"

CHECKS = ("runner-ban", "job-timeout", "permissions", "artifact-error", "sha-pin", "run-filter", "push-scope",
          "concurrency", "hub-ref", "gpu-packages")
# Pseudo-check for an unreadable file: never ramped, counted or excused, since nothing graded it.
PARSE = "parse"
# Armed with no knob: measured clean, a silent never-trigger, a held runner slot, or a hub ref that never moves again.
ALWAYS_ARMED = frozenset({"runner-ban", "run-filter", "push-scope", "concurrency", "hub-ref", "gpu-packages"})
# Checks that grade triggers and jobs, which a composite action has none of.
WORKFLOW_ONLY = frozenset({"job-timeout", "permissions", "run-filter", "push-scope", "concurrency"})
# Advisory without a census row: armed only by the repositories measured clean of it.
CENSUS_EXEMPT = frozenset({"sha-pin"})
ARM_ENV = "WORKFLOW_CONVENTIONS_GATE"
# Accepted spellings of "off", so disarming never tempts anyone to delete the call.
DISARM = frozenset({"", "0", "off", "no", "none", "false"})
CENSUS = "CENSUS"

UPLOAD_ACTION = "actions/upload-artifact"
LATEST_LABEL = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]*-latest$", re.IGNORECASE)
# `runs-on` plus the input and matrix-column names this fleet feeds it through.
RUNNER_KEYS = frozenset({"runs-on", "runs_on", "runner", "os"})
EXPRESSION = "${{"


class ParseError(Exception):
    """The file is not the block-YAML subset this gate can read."""


def fail(msg: str) -> None:
    # Flush stdout first so a CI log keeps advisories and failures in order.
    sys.stdout.flush()
    sys.stderr.write(f"FAIL: {msg}\n")
    sys.stderr.flush()


# A stdlib-only YAML subset; anything outside it (anchors, multi-line flow, unconsumed lines) raises, never guesses

_KEY = re.compile(r"^(?P<key>(?:\"[^\"]*\"|'[^']*'|[^:#\s][^:#]*?))\s*:(?:\s+(?P<val>.*?))?\s*$")
# `-` then whitespace or end of line: `-foo: bar` is a key named `-foo`.
_ITEM = re.compile(r"^-(?:(?P<gap>[ \t]+)(?P<rest>\S.*?))?[ \t]*$")
_BLOCK = re.compile(r"^[|>][+-]?[0-9]*$")
_FLOW_BREAK = ",:[]{}"
YamlNode: TypeAlias = "str | list[YamlNode] | dict[str, tuple[YamlNode, int]] | None"
YamlDocument: TypeAlias = dict[str, tuple[YamlNode, int]]
Finding: TypeAlias = tuple[str, str, str, int, str]
ExcuseKey: TypeAlias = tuple[str, str, str, str]
ExcuseRows: TypeAlias = list[tuple[ExcuseKey, str, int]]
Census: TypeAlias = dict[tuple[str, str], tuple[int, str, int]]


def _strip_comment(line: str) -> str:
    out, quote = [], ""
    for i, ch in enumerate(line):
        if quote:
            if ch == quote:
                quote = ""
        elif ch in "\"'":
            quote = ch
        elif ch == "#" and (i == 0 or line[i - 1].isspace()):
            break
        out.append(ch)
    return "".join(out).rstrip()


# Flow collections are read for real, or a label inside `[ubuntu-latest]` would go unseen


def _flow_ws(s: str, i: int) -> int:
    while i < len(s) and s[i] in " \t":
        i += 1
    return i


def _flow_scalar(s: str, i: int) -> tuple[str, int]:
    """One quoted or plain scalar inside a flow collection -> (text, next index)."""
    if i < len(s) and s[i] in "\"'":
        end = s.find(s[i], i + 1)
        if end < 0:
            raise ParseError("a quoted scalar inside a flow collection is unterminated")
        return s[i + 1:end], end + 1
    j = i
    while j < len(s) and s[j] not in _FLOW_BREAK:
        j += 1
    text = s[i:j].strip()
    if not text:
        raise ParseError("an empty entry in a flow collection")
    if text[0] in "&*" or text.startswith("<<"):
        raise ParseError("anchors, aliases and merge keys are not supported")
    return text, j


def _flow_close(s: str, i: int, close: str, what: str) -> tuple[bool, int]:
    """(finished, next index) after one entry: a `,`, the closer, or a refusal."""
    i = _flow_ws(s, i)
    if i >= len(s):
        raise ParseError(f"an unterminated flow {what}; one that spans lines is "
                         "outside this subset")
    if s[i] == close:
        return True, i + 1
    if s[i] != ",":
        raise ParseError(f"unexpected {s[i]!r} inside a flow {what}")
    i = _flow_ws(s, i + 1)
    if i < len(s) and s[i] == close:  # a trailing comma before the closer
        return True, i + 1
    return False, i


def _flow_seq(s: str, i: int, line: int) -> tuple[list[YamlNode], int]:
    out, i = [], _flow_ws(s, i + 1)
    if i < len(s) and s[i] == "]":
        return out, i + 1
    while True:
        node, i = _flow_node(s, i, line)
        out.append(node)
        done, i = _flow_close(s, i, "]", "sequence")
        if done:
            return out, i


def _flow_map(s: str, i: int, line: int) -> tuple[dict[str, tuple[YamlNode, int]], int]:
    out, i = {}, _flow_ws(s, i + 1)
    if i < len(s) and s[i] == "}":
        return out, i + 1
    while True:
        i = _flow_ws(s, i)
        if i < len(s) and s[i] in "[{":
            raise ParseError("a flow collection as a mapping KEY is not supported")
        key, i = _flow_scalar(s, i)
        i = _flow_ws(s, i)
        val = None
        if i < len(s) and s[i] == ":":
            val, i = _flow_node(s, i + 1, line)
        out[key] = (val, line)
        done, i = _flow_close(s, i, "}", "mapping")
        if done:
            return out, i


def _flow_node(s: str, i: int, line: int) -> tuple[YamlNode, int]:
    i = _flow_ws(s, i)
    if i >= len(s):
        raise ParseError("a flow collection ends in the middle of a value")
    if s[i] == "[":
        return _flow_seq(s, i, line)
    if s[i] == "{":
        return _flow_map(s, i, line)
    return _flow_scalar(s, i)


def _scalar(text: str, line: int = 0) -> YamlNode:
    text = text.strip()
    if len(text) >= 2 and text[0] == text[-1] and text[0] in "\"'":
        return text[1:-1]
    if text[:1] in ("[", "{"):
        node, i = _flow_node(text, 0, line)
        if text[i:].strip():
            raise ParseError(f"{text[i:].strip()[:24]!r} follows a flow collection")
        return node
    if text.startswith(("&", "*", "<<")):
        raise ParseError("anchors, aliases and merge keys are not supported")
    return text


def _lines(text: str) -> list[tuple[int, str, int]]:
    """(indent, content, line number) for every line that carries structure."""
    out = []
    for num, raw in enumerate(text.replace("\r\n", "\n").split("\n"), 1):
        if raw.lstrip().startswith("#"):
            continue
        line = _strip_comment(raw)
        if not line.strip():
            continue
        if line.strip() in ("---", "..."):
            raise ParseError("multi-document files are not supported")
        out.append((len(line) - len(line.lstrip(" ")), line.strip(), num))
    return out


class _Cursor:
    def __init__(self, rows: list[tuple[int, str, int]]) -> None:
        self.rows = rows
        self.i = 0

    def peek(self) -> tuple[int, str, int] | None:
        return self.rows[self.i] if self.i < len(self.rows) else None


def _skip_continuation(cur: _Cursor, indent: int) -> None:
    """Consume the deeper lines a scalar owns, or they would end the enclosing mapping early."""
    while True:
        row = cur.peek()
        if row is None or row[0] <= indent:
            return
        cur.i += 1


def _parse(cur: _Cursor, indent: int) -> YamlNode:
    """The node starting at the current row, at or beyond ``indent``."""
    row = cur.peek()
    if row is None or row[0] < indent:
        return None
    if _ITEM.match(row[1]):
        return _parse_seq(cur, row[0])
    return _parse_map(cur, row[0])


def _parse_seq(cur: _Cursor, indent: int) -> list:
    out = []
    while True:
        row = cur.peek()
        if row is None or row[0] != indent:
            return out
        m = _ITEM.match(row[1])
        if not m:
            return out
        cur.i += 1
        rest = m.group("rest")
        if rest is None:
            out.append(_parse(cur, indent + 1))
            continue
        # The mapping's keys align where the dash's padding put the first, whatever its width.
        at = indent + 1 + len(m.group("gap"))
        if _KEY.match(rest):
            cur.rows[cur.i - 1] = (at, rest, row[2])
            cur.i -= 1
            out.append(_parse_map(cur, at))
        else:
            out.append(_scalar(rest, row[2]))
            _skip_continuation(cur, indent)


def _child(cur: _Cursor, indent: int) -> YamlNode:
    """The node a valueless key owns, or None; a block sequence may sit flush at the key's column."""
    nxt = cur.peek()
    if nxt is None:
        return None
    if nxt[0] > indent:
        return _parse(cur, indent + 1)
    if nxt[0] == indent and _ITEM.match(nxt[1]):
        return _parse_seq(cur, indent)
    return None


def _parse_map(cur: _Cursor, indent: int) -> dict:
    out: dict = {}
    while True:
        row = cur.peek()
        if row is None or row[0] != indent or _ITEM.match(row[1]):
            return out
        m = _KEY.match(row[1])
        if not m:
            return out
        cur.i += 1
        key = _scalar(m.group("key"), row[2])
        if not isinstance(key, str):
            # `[a]: v` is unhashable; refuse rather than raise a TypeError.
            raise ParseError("a flow collection as a mapping KEY is not supported")
        val = m.group("val")
        if val is None or val == "":
            out[key] = (_child(cur, indent), row[2])
        elif _BLOCK.match(val):
            _skip_continuation(cur, indent)
            out[key] = ("", row[2])
        else:
            out[key] = (_scalar(val, row[2]), row[2])
            _skip_continuation(cur, indent)


def load_yaml(path: Path) -> YamlDocument:
    """The document as {key: (value, line)} maps; sequences hold bare values."""
    rows = _lines(path.read_text(encoding="utf-8"))
    if not rows:
        raise ParseError("the file carries no YAML at all -- it is empty, or "
                         "nothing but comments")
    cur = _Cursor(rows)
    node = _parse(cur, 0)
    if not isinstance(node, dict):
        raise ParseError("the top level is a %s, not the mapping a workflow or a "
                         "composite action is"
                         % ("sequence" if isinstance(node, list) else "scalar"))
    left = cur.peek()
    if left is not None:
        raise ParseError(f"line {left[2]} ({left[1][:40]!r}) is outside the document the walk read, so "
                         "the rest of the file was graded by nothing")
    return node


def value(node: YamlNode, key: str, default: YamlNode = None) -> YamlNode:
    """The value half of a {key: (value, line)} entry."""
    if isinstance(node, dict) and key in node:
        return node[key][0]
    return default


def line_of(node: YamlNode, key: str, default: int = 0) -> int:
    if isinstance(node, dict) and key in node:
        return node[key][1]
    return default


def _label_values(val: YamlNode) -> list[str]:
    """Literal strings in a runner value: a scalar, a sequence, or the `{group:, labels:}` mapping form."""
    if isinstance(val, str):
        return [val]
    if isinstance(val, list):
        out = []
        for item in val:
            out.extend(_label_values(item))
        return out
    if isinstance(val, dict):
        out = []
        for inner in val.values():
            out.extend(_label_values(inner[0] if isinstance(inner, tuple) else inner))
        return out
    return []


def _labels(node: YamlNode, out: list[tuple[str, int]]) -> None:
    """Every literal value a runner label can be spelled as, with its line."""
    if isinstance(node, dict):
        for key, (val, num) in node.items():
            if key in RUNNER_KEYS:
                out.extend((v, num) for v in _label_values(val))
            _labels(val, out)
    elif isinstance(node, list):
        for item in node:
            _labels(item, out)


def check_runner_ban(rel: str, doc: YamlDocument) -> list[Finding]:
    found = []
    _labels(doc, found)
    return [(rel, "runner-ban", label, num,
             (f"runner label '{label}' is a MOVING alias; pin the image (ubuntu-26.04, "
              "windows-2025)"))
            for label, num in found
            if EXPRESSION not in label and LATEST_LABEL.match(label)]


def _jobs(doc: YamlDocument) -> Iterable[tuple[str, tuple[YamlNode, int]]]:
    jobs = value(doc, "jobs")
    return jobs.items() if isinstance(jobs, dict) else []


def check_job_timeout(rel: str, doc: YamlDocument) -> list[Finding]:
    out = []
    for jid, (job, num) in _jobs(doc):
        if not isinstance(job, dict) or "uses" in job:
            # GitHub rejects timeout-minutes on a reusable-workflow call.
            continue
        if "timeout-minutes" not in job:
            out.append((rel, "job-timeout", jid, num,
                        (f"job '{jid}' has no timeout-minutes; a hung step runs to "
                         "the six-hour account default")))
    return out


def check_permissions(rel: str, doc: YamlDocument) -> list[Finding]:
    if "permissions" in doc:
        return []
    return [(rel, "permissions", jid, num,
             (f"no top-level `permissions:` and job '{jid}' declares none either, so "
              "GITHUB_TOKEN gets the repository default"))
            for jid, (job, num) in _jobs(doc)
            if not isinstance(job, dict) or "permissions" not in job]


def _steps(node: YamlNode, out: list[YamlDocument]) -> None:
    if isinstance(node, dict):
        for key, (val, _num) in node.items():
            if key == "steps" and isinstance(val, list):
                out.extend(s for s in val if isinstance(s, dict))
            else:
                _steps(val, out)
    elif isinstance(node, list):
        for item in node:
            _steps(item, out)


def check_artifact_error(rel: str, doc: YamlDocument) -> list[Finding]:
    steps = []
    _steps(doc, steps)
    out = []
    for step in steps:
        uses = value(step, "uses")
        if not isinstance(uses, str) or UPLOAD_ACTION not in uses:
            continue
        with_block = value(step, "with")
        setting = value(with_block, "if-no-files-found") if isinstance(with_block, dict) else None
        if setting == "error":
            continue
        # The allow file is pipe-delimited, and a step name may contain a pipe.
        raw_name = value(step, "name") or value(step, "id") or "(unnamed)"
        if not isinstance(raw_name, str):
            raise TypeError("an artifact upload step name must be a string")
        name = raw_name.replace("|", "/")
        out.append((rel, "artifact-error", name, line_of(step, "uses"),
                    "upload-artifact step {!r} sets if-no-files-found={}; a build "
                    "that produced nothing uploads nothing and stays green".format(name, setting or "<unset, defaults to warn>")))
    return out


def _uses(doc: YamlDocument) -> list[tuple[str, int]]:
    """Every action and reusable workflow the document calls, with its line."""
    steps: list[YamlDocument] = []
    _steps(doc, steps)
    refs = [(value(step, "uses"), line_of(step, "uses")) for step in steps]
    refs += [(value(job, "uses"), line_of(job, "uses", num)) for _jid, (job, num) in _jobs(doc)]
    return [(uses, num) for uses, num in refs if isinstance(uses, str)]


def check_sha_pin(rel: str, doc: YamlDocument) -> list[Finding]:
    return [(rel, "sha-pin", uses, num, why) for uses, num in _uses(doc) if (why := sha_pin_fault(uses))]


def check_hub_ref(rel: str, doc: YamlDocument) -> list[Finding]:
    found = [(uses, num, hub_ref_fault(uses)) for uses, num in _uses(doc)]
    found += [(call.uses, call.line, hub_checkout_fault(call.uses, call.given)) for call in calls(rel, doc)]
    return [(rel, "hub-ref", uses, num, why) for uses, num, why in found if why]


# GitHub's filter grammar: '?' and '+' repeat the character before them, '[...]' takes only a-z, A-Z and 0-9 ranges.
_FILTER_CLASS = re.compile(r"\[([A-Za-z0-9-]+)\]")
# The workflow names in the linted tree, which collect() fills before the checks run.
WORKFLOW_NAMES: list[str] = []


class FilterError(ValueError):
    """A workflow_run filter GitHub cannot parse; it then starts a phantom run that ends in startup_failure."""


def filter_regex(pattern: str) -> re.Pattern[str]:
    """GitHub's filter pattern as a regex over the whole name: *, **, ?, +, [a-z0-9] ranges and \\ escapes."""
    out, i = [], 0
    while i < len(pattern):
        ch = pattern[i]
        if ch == "\\" and i + 1 < len(pattern):
            out.append(re.escape(pattern[i + 1]))
            i += 2
        elif ch == "*":
            double = pattern.startswith("**", i)
            out.append(".*" if double else "[^/]*")
            i += 2 if double else 1
        elif ch in "?+":
            if not out or out[-1][-1:] in ("*", "?", "+"):
                raise FilterError(f"{ch!r} at {i} repeats nothing; escape it as '\\{ch}'")
            out[-1] = f"(?:{out[-1]}){ch}"
            i += 1
        elif ch == "[":
            found = _FILTER_CLASS.match(pattern, i)
            if not found:
                raise FilterError(f"'[' at {i} opens no a-z, A-Z or 0-9 range; escape it as '\\['")
            out.append(found.group(0))
            i = found.end()
        else:
            out.append(re.escape(ch))
            i += 1
    return re.compile("".join(out))


def check_run_filter(rel: str, doc: YamlDocument) -> list[Finding]:
    run = value(value(doc, "on"), "workflow_run")
    filters = value(run, "workflows") if isinstance(run, dict) else None
    if not isinstance(filters, list):
        return []
    out = []
    for pattern in filters:
        if not isinstance(pattern, str):
            continue
        num = line_of(run, "workflows")
        try:
            regex = filter_regex(pattern)
        except FilterError as exc:
            out.append((rel, "run-filter", pattern, num, (f"workflow_run filter {pattern!r} is no valid GitHub "
                        f"filter pattern ({exc}); every completed run then starts a phantom workflow")))
            continue
        if not any(regex.fullmatch(name) for name in WORKFLOW_NAMES):
            out.append((rel, "run-filter", pattern, num, (f"workflow_run filter {pattern!r} matches no workflow "
                        "name here; it is a GitHub filter pattern, so escape + ? * [ ] ! with a backslash")))
    return out


CHECKERS: dict[str, Callable[[str, YamlDocument], list[Finding]]] = {
    "runner-ban": check_runner_ban,
    "job-timeout": check_job_timeout,
    "permissions": check_permissions,
    "artifact-error": check_artifact_error,
    "sha-pin": check_sha_pin,
    "run-filter": check_run_filter,
    "push-scope": check_push_scope,
    "concurrency": check_concurrency,
    "hub-ref": check_hub_ref,
}


def _allow_fail(path: Path, num: int, msg: str) -> Never:
    raise SystemExit(f"FAIL: {path.name}:{num}: {msg}\n")


def _census_row(path: Path, parts: list, num: int, census: dict) -> None:
    """`CENSUS | <repo> | <check> | <count> | <reason>` -> into `census`."""
    if len(parts) < 5 or not parts[4]:
        _allow_fail(path, num, "expected 'CENSUS | <repo> | <check> | <count> | "
                               "<reason>'; a frozen count with no reason is not a baseline.")
    if parts[2] not in CHECKS:
        _allow_fail(path, num, "unknown check {!r} (known: {})".format(parts[2], ", ".join(CHECKS)))
    if not parts[3].isdigit():
        _allow_fail(path, num, f"census count {parts[3]!r} is not a number")
    key = (parts[1], parts[2])
    if key in census:
        _allow_fail(path, num, f"duplicate CENSUS row for {key[0]} [{key[1]}] (already at line {census[key][2]}). "
                               "Two baselines for one check means one of them is unread."
                    )
    census[key] = (int(parts[3]), " | ".join(parts[4:]), num)


def _excuse_row(path: Path, parts: list, num: int, rows: list, seen: dict) -> None:
    """`<repo> | <path> | <check> | <detail> | <reason>` -> onto `rows`."""
    if len(parts) < 5 or not parts[4]:
        _allow_fail(path, num, "expected '<repo> | <path> | <check> | <detail> | "
                               "<reason>'; a row with no reason is not an excuse.")
    if parts[2] not in CHECKS:
        _allow_fail(path, num, "unknown check {!r} (known: {})".format(parts[2], ", ".join(CHECKS)))
    key = tuple(parts[:4])
    if key in seen:
        _allow_fail(path, num, "duplicate row for {} (already at line {}). Two "
                               "reasons for one deviation means one of them is unread."
                    .format(" | ".join(key), seen[key]))
    seen[key] = num
    rows.append((key, " | ".join(parts[4:]), num))


def load_allow(path: Path) -> tuple[ExcuseRows, Census]:
    """-> (excuse rows in file order, {(repo, check): (count, reason, line)})."""
    rows, seen, census = [], {}, {}
    if not path.exists():
        raise SystemExit(f"FAIL: {path} is missing. Its CENSUS rows are the ratchet; "
                         "without them every ramped check would be advisory with "
                         "no ceiling.\n")
    for num, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        parts = [p.strip() for p in line.split("|")]
        if parts[0] == CENSUS:
            _census_row(path, parts, num, census)
        else:
            _excuse_row(path, parts, num, rows, seen)
    return rows, census


def declared_repos() -> tuple[set[str], str]:
    """(declared repositories, hub name); fails rather than return an empty set that disables the typo check."""
    try:
        raw = CONSUMERS.read_text(encoding="utf-8")
    except OSError as exc:
        raise SystemExit(f"FAIL: cannot read {CONSUMERS} ({exc}); the allow file's <repo> and "
                         "CENSUS columns are graded against it.\n")
    try:
        data = json.loads(raw)
    except ValueError as exc:
        raise SystemExit(f"FAIL: {CONSUMERS} is not valid JSON ({exc}).\n")
    consumers = data.get("consumers")
    if not isinstance(consumers, list) or not consumers:
        raise SystemExit(f"FAIL: {CONSUMERS} declares no `consumers` list.\n")
    names = set()
    for entry in consumers:
        name = entry.get("name") if isinstance(entry, dict) else None
        if not name:
            raise SystemExit(f"FAIL: {CONSUMERS} has a consumer entry with no `name`: {entry!r}\n")
        names.add(name)
    hub = data.get("hub", {}).get("repo")
    if not hub:
        raise SystemExit(f"FAIL: {CONSUMERS} declares no `hub.repo`.\n")
    names.add(hub)
    return names, hub


def repo_name(root: Path) -> str:
    """The linted repository's name from its origin remote (directories get renamed), else the directory name."""
    out = subprocess.run(["git", "-C", str(root), "remote", "get-url", "origin"],
                         capture_output=True, text=True, check=False)
    url = out.stdout.strip() if out.returncode == 0 else ""
    if url:
        return url.rstrip("/").rsplit("/", 1)[-1].removesuffix(".git")
    return root.name


def armed() -> frozenset[str]:
    raw = os.environ.get(ARM_ENV, "").strip()
    if raw.lower() in DISARM:
        return ALWAYS_ARMED
    if raw.lower() in ("1", "all"):
        return frozenset(CHECKS)
    named = {p.strip() for p in raw.split(",") if p.strip()}
    unknown = named - set(CHECKS)
    if unknown:
        disarm = "/".join(sorted(d for d in DISARM if d))
        raise SystemExit(f"FAIL: {ARM_ENV} names unknown check(s): {', '.join(sorted(unknown))} "
                         f"(known: {', '.join(CHECKS)}; or {disarm} to disarm the ramped ones)\n")
    return frozenset(named) | ALWAYS_ARMED


def yaml_files(root: Path) -> list[Path]:
    gh = root / ".github"
    found = sorted(gh.glob("workflows/*.yml")) + sorted(gh.glob("workflows/*.yaml"))
    return found + sorted(gh.glob("actions/**/action.yml")) + sorted(gh.glob("actions/**/action.yaml"))


def workflow_names(root: Path, files: list[Path]) -> list[str]:
    """What GitHub calls each workflow: its top-level name, else its path."""
    names = []
    for path in files:
        rel = path.relative_to(root).as_posix()
        if not rel.startswith(".github/workflows/"):
            continue
        try:
            name = value(load_yaml(path), "name")
        except ParseError:
            name = None
        names.append(name if isinstance(name, str) else rel)
    return names


def collect(root: Path, files: list[Path]) -> list[Finding]:
    findings, documents = [], {}
    WORKFLOW_NAMES[:] = workflow_names(root, files)
    for path in files:
        rel = path.relative_to(root).as_posix()
        try:
            doc = documents[rel] = load_yaml(path)
        except ParseError as exc:
            findings.append((rel, PARSE, "-", 0,
                             (f"cannot be read by this gate ({exc}), so NONE of the "
                              "ten conventions was graded over it")))
            continue
        # A composite action has no jobs, permissions or triggers, so only the step-shaped checks apply.
        is_action = rel.startswith(".github/actions/")
        for name, checker in CHECKERS.items():
            if is_action and name in WORKFLOW_ONLY:
                continue
            findings.extend(checker(rel, doc))
    return findings + check_gpu_packages(root, documents)


def grade_findings(
    findings: list[Finding], repo: str, excused: dict[ExcuseKey, str], live: frozenset[str]
) -> tuple[set[ExcuseKey], int, int]:
    """Each finding gets exactly one verdict. -> (excuses used, fatal, advisory)"""
    used, fatal, advisory = set(), 0, 0
    for rel, check, detail, num, why in sorted(findings):
        key = (repo, rel, check, detail)
        if key in excused:
            used.add(key)
            print(f"  EXCUSED {rel}:{num} [{check}] {excused[key]}")
        elif check in live or check == PARSE:
            fail(f"{rel}:{num} [{check}] {why}")
            fatal += 1
        else:
            print(f"  ADVISORY {rel}:{num} [{check}] {why}")
            advisory += 1
    return used, fatal, advisory


def grade_rows(
    rows: ExcuseRows, census: Census, repo: str, known: set[str], used: set[ExcuseKey]
) -> tuple[int, int]:
    """The bookkeeping half, which never ramps. -> (stale rows, typo'd rows)"""
    stale = typos = 0
    for key, _reason, num in rows:
        if key[0] == repo and key not in used:
            fail(f"{ALLOW.name}:{num}: STALE allow row -- {key[1]} no longer reports [{key[2]}] {key[3]}. "
                 "Delete the row.")
            stale += 1
    named = [(key[0], num) for key, _reason, num in rows]
    named += [(key[0], num) for key, (_c, _r, num) in census.items()]
    for name, num in sorted(named, key=lambda pair: pair[1]):
        if name not in known:
            fail(f"{ALLOW.name}:{num}: row names repository {name!r}, which .github/consumers.json "
                 "does not declare.")
            typos += 1
    return stale, typos


def grade_census(
    findings: list[Finding], repo: str, excused: set[ExcuseKey], census: Census,
    is_hub: bool, live: frozenset[str]
) -> int:
    """Failed census rows: ramping counts may only go down, and armed checks count zero."""
    counts = {}
    for rel, check, detail, _num, _why in findings:
        if check not in live and check not in CENSUS_EXEMPT and check != PARSE \
                and (repo, rel, check, detail) not in excused:
            counts[check] = counts.get(check, 0) + 1
    bad = 0
    for check in CHECKS:
        now = counts.get(check, 0)
        row = census.get((repo, check))
        if row is None:
            if now:
                bad += 1
                fail(f"{repo} reports {now} unexcused, still-ramping [{check}] finding(s) and "
                     f"{ALLOW.name} has no CENSUS row for it. Fix them, arm the check, or "
                     "freeze the count with a reason: "
                     f"'CENSUS | {repo} | {check} | {now} | <why>'.")
            continue
        was, _reason, num = row
        if now > was:
            bad += 1
            fail(f"{ALLOW.name}:{num}: [{check}] GREW from {was} to {now} in {repo}. The census may only go "
                 "down; fix the new finding(s) above.")
        elif now < was and is_hub:
            bad += 1
            action = "delete the row" if now == 0 else "lower the row"
            fail(f"{ALLOW.name}:{num}: [{check}] is down to {now} in {repo} from a frozen {was} -- "
                 f"{action} in the same commit so the baseline cannot rot.")
        elif now < was:
            print(f"   RATCHET [{check}] is down to {now} in {repo} from a frozen {was}; {ALLOW.name}:{num} "
                  "can be lowered next time the hub is edited.")
    return bad


def report(
    repo: str, findings: list[Finding], rows: ExcuseRows, census: Census,
    live: frozenset[str], known: set[str], hub: str
) -> int:
    excused = {key: reason for key, reason, _num in rows if key[0] == repo}
    foreign = sum(1 for key, _r, _n in rows if key[0] != repo)

    used, fatal, advisory = grade_findings(findings, repo, excused, live)
    stale, typos = grade_rows(rows, census, repo, known, used)
    grew = grade_census(findings, repo, set(excused), census, repo == hub, live)

    print(f"   {len(findings)} finding(s): {fatal} enforced, {advisory} advisory, {len(used)} excused; "
          f"{len(excused)} allow row(s) for this repo, {foreign} for other repositories")
    if advisory:
        print("   (advisory -- set {}={} to enforce; the census ratchet holds "
              "them at today's count meanwhile)".format(ARM_ENV, ",".join(sorted(set(CHECKS) - live))))
    if fatal or stale or typos or grew:
        sys.stderr.write(f"WORKFLOW CONVENTION GATE FAILED ({fatal} finding(s), {stale} stale "
                         f"row(s), {typos} unknown repo(s), {grew} census row(s))\n")
        return 1
    print(f"WORKFLOW CONVENTIONS OK ({repo})")
    return 0


def main() -> int:
    root = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else HUB_ROOT
    live = armed()
    known, hub = declared_repos()
    repo = repo_name(root)
    print(f"== workflow conventions under {root} ==")
    enforced = ",".join(sorted(live))
    advisory = ",".join(sorted(set(CHECKS) - live)) or "-"
    print(f"   repository {repo}; enforced {enforced}; advisory {advisory}")

    files = yaml_files(root)
    if not files:
        # A gate that checks nothing must not report green.
        fail(f"no workflow or action YAML under {root}/.github -- wrong root?")
        return 1
    if repo not in known:
        # Every allow row is keyed on this name, so an undeclared one disconnects the bookkeeping.
        fail(f"{repo!r}, resolved from this tree's `origin` remote, is not declared in "
             f".github/consumers.json. No {ALLOW.name} row can be keyed to it, so its "
             f"{len(files)} file(s) would be graded with the excuse table and the census "
             "ratchet both inert. Declare the repository, or fix the remote.")
        return 1
    rows, census = load_allow(ALLOW)
    return report(repo, collect(root, files), rows, census, live, known, hub)


if __name__ == "__main__":
    sys.exit(main())
