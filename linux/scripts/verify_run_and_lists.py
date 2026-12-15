#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""Fail on a `set -e` Linux RUN whose failing `&&` member is swallowed because a later command decides the exit status.

Not judged: heredoc and exec-form RUNs, RUNs without `set -e`, `$( )` bodies, `pred && VAR=x`; see
docs/gate-history.md#run-and-list-errexit-run-and-lists
"""
from __future__ import annotations

import re
import shlex
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from verify_dockerfile_context_paths import dockerfiles, logical_lines, read

PUNCT = ";&|()"
OPS = ("&&", "||", ";;", ";", "&", "|", "(", ")")
TEST_HEAD = ("[", "[[", "test", "!")
FOLD_TAIL = ("$", "=", "<", ">", "@")
ERREXIT = re.compile(r"(?:^|[;\s])set\s+-[A-Za-z]*e")
RUN = re.compile(r"^\s*RUN\s+(.*)$", re.IGNORECASE)
ASSIGN = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=")
FLAG = re.compile(r"^--\S+\s*")

Node = tuple | list


class ParseError(ValueError):
    """A RUN body this parser cannot read, reported as a finding so it is never skipped silently."""


def split_ops(run: str) -> list[str]:
    """A run of punctuation as operators, longest first: `);;` is `)` then `;;`."""
    out, i = [], 0
    while i < len(run):
        op = next(o for o in OPS if run.startswith(o, i))
        out.append(op)
        i += len(op)
    return out


def raw_tokens(script: str) -> list[str]:
    """Shell words and operators; quoted text stays one word."""
    lex = shlex.shlex(script, posix=True, punctuation_chars=PUNCT)
    lex.whitespace_split = True
    out: list[str] = []
    for tok in lex:
        out.extend(split_ops(tok) if tok and set(tok) <= set(PUNCT) else [tok])
    return out


def fold_parens(toks: list[str], i: int) -> tuple[str, int]:
    """The balanced `( ... )` starting at `i` as one word, so `$(a && b)` is not judged as a list."""
    depth, parts = 0, []
    while i < len(toks):
        depth += {"(": 1, ")": -1}.get(toks[i], 0)
        parts.append(toks[i])
        i += 1
        if depth == 0:
            break
    return " ".join(parts), i


def tokens(script: str) -> list[str]:
    """raw_tokens with `$( )`, `=( )`, `<( )` and fd redirections like `2>&1` folded into words."""
    toks, out, i = raw_tokens(script), [], 0
    while i < len(toks):
        tok = toks[i]
        if out and out[-1].endswith(FOLD_TAIL) and tok == "(":
            word, i = fold_parens(toks, i)
            out[-1] += word
            continue
        if tok == "&" and out and out[-1].endswith((">", "<")) and i + 1 < len(toks):
            out[-1] += "&" + toks[i + 1]
            i += 2
            continue
        out.append(tok)
        i += 1
    return out


class Parser:
    """A recursive-descent reader of the POSIX shell grammar a Dockerfile RUN uses."""

    def __init__(self, toks: list[str]) -> None:
        self.toks, self.i = toks, 0

    def peek(self, ahead: int = 0) -> str | None:
        j = self.i + ahead
        return self.toks[j] if j < len(self.toks) else None

    def take(self) -> str | None:
        tok = self.peek()
        self.i += 1
        return tok

    def expect(self, want: str) -> None:
        got = self.take()
        if got != want:
            raise ParseError(f"expected '{want}', got '{got}'")

    def parse_list(self, stops: frozenset[str]) -> list:
        items = []
        while True:
            while self.peek() in (";", "&"):
                self.i += 1
            tok = self.peek()
            if tok is None or tok in stops:
                return items
            items.append(self.parse_andor(stops))

    def parse_andor(self, stops: frozenset[str]) -> list:
        parts = []
        while True:
            pipe = [self.parse_command(stops)]
            while self.peek() == "|":
                self.i += 1
                pipe.append(self.parse_command(stops))
            op = self.peek() if self.peek() in ("&&", "||") else None
            parts.append((pipe, op))
            if op is None:
                return parts
            self.i += 1

    def parse_command(self, stops: frozenset[str]) -> Node:
        tok = self.peek()
        if tok == "!":
            self.i += 1
            return ("not", self.parse_command(stops))
        handler = COMPOUND.get(tok or "")
        if handler:
            self.i += 1
            return handler(self)
        return self.parse_simple(stops)

    def parse_simple(self, stops: frozenset[str]) -> Node:
        words: list[str] = []
        while (tok := self.peek()) is not None and tok not in OPS:
            words.append(tok)
            self.i += 1
        if len(words) == 1 and self.peek() == "(" and self.peek(1) == ")":
            self.i += 2
            return ("func", [[([self.parse_command(stops)], None)]])
        if not words:
            raise ParseError(f"no command before '{self.peek()}'")
        return ("simple", words)

    def parse_if(self) -> Node:
        arms = []
        while True:
            self.parse_list(frozenset({"then"}))
            self.expect("then")
            arms.append(self.parse_list(frozenset({"elif", "else", "fi"})))
            closer = self.take()
            if closer not in ("elif", "else", "fi"):
                raise ParseError(f"'if' closed by '{closer}'")
            if closer == "else":
                arms.append(self.parse_list(frozenset({"fi"})))
                self.expect("fi")
            if closer != "elif":
                return ("if", arms)

    def parse_loop(self) -> Node:
        self.parse_list(frozenset({"do"}))
        self.expect("do")
        body = self.parse_list(frozenset({"done"}))
        self.expect("done")
        return ("loop", body)

    def parse_for(self) -> Node:
        while self.peek() not in ("do", None):
            self.i += 1
        self.expect("do")
        body = self.parse_list(frozenset({"done"}))
        self.expect("done")
        return ("loop", body)

    def parse_case(self) -> Node:
        self.take()
        self.expect("in")
        arms = []
        while self.peek() not in ("esac", None):
            while self.peek() not in (")", None):
                self.i += 1
            self.expect(")")
            arms.append(self.parse_list(frozenset({";;", "esac"})))
            if self.peek() == ";;":
                self.i += 1
        self.expect("esac")
        return ("if", arms)

    def parse_brace(self) -> Node:
        body = self.parse_list(frozenset({"}"}))
        self.expect("}")
        return ("group", body)

    def parse_subshell(self) -> Node:
        body = self.parse_list(frozenset({")"}))
        self.expect(")")
        return ("group", body)


COMPOUND = {"if": Parser.parse_if, "while": Parser.parse_loop, "until": Parser.parse_loop,
            "for": Parser.parse_for, "case": Parser.parse_case, "{": Parser.parse_brace,
            "(": Parser.parse_subshell}


def is_test(pipe: list) -> bool:
    """A test or negation, whose false arm skipping the rest is the intent, not a lost failure."""
    head = pipe[0]
    return head[0] == "not" or (head[0] == "simple" and head[1][0] in TEST_HEAD)


def assigns_only(parts: list) -> bool:
    """`pred && VAR=x`: the list only chooses a value, so its false arm is the intent."""
    pipe = parts[-1][0]
    head = pipe[0]
    return len(pipe) == 1 and head[0] == "simple" and all(ASSIGN.match(w) for w in head[1])


def show(pipe: list) -> str:
    """The pipeline as a short quote for the report."""
    head = pipe[0]
    text = " ".join(head[1]) if head[0] == "simple" else f"<{head[0]} block>"
    return text if len(text) <= 90 else text[:87] + "..."


def check_list(items: list, after: bool, errexit: bool) -> list[str]:
    """Findings in a list; `after`: a command still runs when this list fails."""
    out: list[str] = []
    for k, andor in enumerate(items):
        more = k < len(items) - 1
        if more and not errexit and not is_test(andor[-1][0]):
            out.append(show(andor[-1][0]))
        out += check_andor(andor, after or more, errexit)
    return out


def check_andor(parts: list, after: bool, errexit: bool) -> list[str]:
    """An `&&` member other than the last runs with errexit off; a later `||` handles its failure."""
    out: list[str] = []
    lenient = assigns_only(parts)
    ops = [op for _pipe, op in parts]
    for j, (pipe, op) in enumerate(parts):
        if "||" in ops[j:]:
            continue
        if op == "&&" and after and not (lenient or is_test(pipe)):
            out.append(show(pipe))
        inner_after, inner_errexit = (False, False) if op == "&&" else (after, errexit)
        for cmd in pipe:
            out += check_command(cmd, inner_after, inner_errexit)
    return out


def check_command(cmd: Node, after: bool, errexit: bool) -> list[str]:
    """Recurse into a compound; a loop body always has a later iteration after it."""
    kind = cmd[0]
    if kind == "if":
        return [f for arm in cmd[1] for f in check_list(arm, after, errexit)]
    if kind == "loop":
        return check_list(cmd[1], True, errexit)
    if kind == "group":
        return check_list(cmd[1], after, errexit)
    if kind == "func":
        return check_list(cmd[1], False, errexit)
    return []


def run_body(instruction: str) -> str | None:
    """The shell text of a `set -e` shell-form RUN, or None for any other instruction."""
    found = RUN.match(instruction)
    if not found:
        return None
    body = found.group(1)
    while FLAG.match(body):
        body = FLAG.sub("", body, count=1)
    if body.startswith("[") or "<<" in body or not ERREXIT.search(body):
        return None
    return body


def findings(text: str) -> list[tuple[int, str]]:
    """(line, quoted member) for every swallowed `&&` member in one Dockerfile's text."""
    out: list[tuple[int, str]] = []
    for number, instruction in logical_lines(text):
        body = run_body(instruction)
        if body is None:
            continue
        try:
            items = Parser(tokens(body)).parse_list(frozenset())
        except (ParseError, ValueError) as exc:
            out.append((number, f"unparseable RUN ({exc}); simplify it"))
            continue
        out += [(number, member) for member in check_list(items, False, True)]
    return out


def main() -> int:
    subjects = [(path, rel) for path, rel in dockerfiles() if rel.startswith("linux/")]
    if not subjects:
        print("no Linux Dockerfiles found", file=sys.stderr)
        return 1
    bad = 0
    for path, rel in subjects:
        for number, member in findings(read(path)):
            bad += 1
            print(f"\033[0;31m[FAIL]\033[0m {rel}:L{number}: a failure of `{member}` is swallowed")
    if bad:
        print(f"\n{bad} swallowed failure(s). Under `set -e` a non-final `&&` member's failure only ends its "
              "list, and the next command decides the exit; separate the commands with `;`.")
        return 1
    print(f"{len(subjects)} Linux Dockerfile(s): every `set -e` RUN fails on a failed command.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
