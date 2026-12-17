#!/usr/bin/env python3
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT
"""Every preflight slug needs a proof (a suite naming its script, or a mutation), tabled in docs/code-quality-gates.md.
Unproven slugs are frozen in gate-proofs.allow; see docs/code-quality-tooling.md#gate-proof-registry-gate-registry"""
import argparse
import json
import os
import re
import shlex
import sys
from typing import TypedDict, cast

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from quality_allow import check_keys, load_keys
from verify_code_size import scan, shell_functions

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
PREFLIGHT = os.path.join(HERE, "preflight.sh")
ALLOW = os.path.join(HERE, "gate-proofs.allow")
TESTS_DIR = os.path.join(HERE, "tests")
MUTATIONS = os.path.join(ROOT, "docs", "scripts", "mutations.json")
FRAGMENTS = os.path.join(ROOT, "docs", "scripts", "mutations.d")
HOOK_DIR = os.path.join(ROOT, "linux", "host-config", "git-hooks")
REGISTRY = os.path.join(ROOT, "docs", "code-quality-gates.md")
BY_CONSTRUCTION = ("script-tests", "mutations")
UNPROVEN = "UNPROVEN (frozen)"
EMPTY = "—"
ID_FREEZE = "mutation-id:"
FAMILY = "mutation-family:"

RUN_CHECK = re.compile(r'^\s*run_check\s+([a-z0-9-]+)\s+"([^"]*)"\s*(.*)$')
KNOWN = re.compile(r"KNOWN_SLUGS=\((.*?)\)", re.DOTALL)
FAST = re.compile(r'_FAST_SLUGS="([^"]*)"', re.DOTALL)
GUARD = re.compile(r'^if \[ -n "\$\{(_[A-Za-z0-9_]+)\}" \]; then$')
CHANGED = "--changed"
ALLOW_LIT = re.compile(r"[A-Za-z0-9_./-]+\.allow\b")
IMPORT = re.compile(r"^from\s+([A-Za-z_][A-Za-z0-9_]*)\s+import\b", re.MULTILINE)
# Consumer-run gates call Python through these variables (plain python3 is a Windows Store stub), not the literal.
PY_VAR = r"\$\{(?:PREFLIGHT_PYTHON|_PY|_LINT_PY|_LINT_GATES_PY|PY)(?::-[^}]*)?\}"
SHELLS_OUT = re.compile(r"(?:python3?|bash|sh|" + PY_VAR + r")\s+([A-Za-z0-9_./-]+\.(?:py|sh))\b")
# A gate's subject outside Python and shell: a PowerShell module it imports, a .json it reads by default (${1:-path}).
LOADS = re.compile(r"(?:Import-Module\s+|:-)['\"]?(?:\./)?([A-Za-z0-9_./-]+\.(?:psm1|json))\b")
WORD = re.compile(r"(?<![\w/.-])([A-Za-z_][A-Za-z0-9_]*)(?![\w/.-])")
NEEDLE = r"(?<![\w.-])%s\b"
# The committed page is this stub; the docs build fills the token, so a new recipe changes no committed table.
STUB = "# Code quality gate registry\n\n{derived:gate-registry}\n"
COLUMNS = ("slug", "preflight name", "script", "allow files", "tests",
           "mutations", "hook tier", "proof")

type RunCheck = tuple[str, str, list[str], str]
type ShellSite = tuple[str, int, int]
type Extent = tuple[int, int]


class MutationEntry(TypedDict):
    id: str
    target: str
    test: str


GateRow = TypedDict("GateRow", {
    "slug": str,
    "preflight name": str,
    "script": str,
    "allow files": list[str],
    "tests": list[str],
    "mutations": list[str],
    "hook tier": str,
    "own files": list[str],
    "proof": str,
})


def _read(path: str) -> str:
    with open(path, encoding="utf-8") as fh:
        return fh.read()


def known_slugs(text: str) -> list[str]:
    m = KNOWN.search(text)
    return m.group(1).replace("\\", " ").split() if m else []


def run_checks(text: str) -> list[RunCheck]:
    """[(slug, name, tokens, command_text)] per run_check call, dropping a slug's `MISSING` fallback line."""
    lines = text.split("\n")
    found: list[RunCheck] = []
    i = 0
    while i < len(lines):
        m = RUN_CHECK.match(lines[i])
        i += 1
        if not m:
            continue
        cmd = m.group(3)
        while True:
            try:
                tokens = shlex.split(cmd)
                break
            except ValueError:
                if i >= len(lines):
                    raise SystemExit(f"preflight.sh: unterminated run_check command for {m.group(1)}")
                cmd += "\n" + lines[i]
                i += 1
        found.append((m.group(1), m.group(2), tokens, cmd))
    per_slug: dict[str, list[RunCheck]] = {}
    for entry in found:
        per_slug.setdefault(entry[0], []).append(entry)
    out: list[RunCheck] = []
    for slug, entries in per_slug.items():
        real = [e for e in entries if "MISSING" not in e[3]] if len(entries) > 1 else entries
        if len(real) != 1:
            raise SystemExit(f"preflight.sh: {len(real)} run_check lines for {slug}, cannot pick one")
        out.append(real[0])
    return out


def shell_defs() -> dict[str, list[ShellSite]]:
    """name -> [(rel, start_line, line_count)] for every shell function in the tree."""
    defs: dict[str, list[ShellSite]] = {}
    for path, rel in scan(".sh"):
        for _rel, name, start, body in shell_functions(path, rel):
            defs.setdefault(name, []).append((rel, start, len(body)))
    return defs


def resolve_script(tokens: list[str], cmd: str, defs: dict[str, list[ShellSite]],
                   preflight_rel: str) -> tuple[str | None, Extent | None, str | None]:
    """(rel, extent or None, needle) from the first repo .py/.sh token, else the last shell function named."""
    for tok in tokens:
        if tok.endswith((".py", ".sh")) and os.path.isfile(os.path.join(ROOT, tok)):
            return tok, None, os.path.basename(tok)
    for word in reversed(WORD.findall(cmd)):
        if word not in defs:
            continue
        sites = defs[word]
        pick = [s for s in sites if s[0] == preflight_rel] or \
               [s for s in sites if s[0] in cmd] or sorted(sites)
        rel, start, count = pick[0]
        return rel, (start, count), word
    return None, None, None


def _rel(path: str) -> str:
    """Posix-spelled repo-relative path, since mutations.json targets never carry backslashes."""
    return os.path.relpath(path, ROOT).replace(os.sep, "/")


def script_text(rel: str, extent: Extent | None) -> str:
    text = _read(os.path.join(ROOT, rel))
    if extent is None:
        return text
    start, count = extent
    return "\n".join(text.split("\n")[start - 1:start - 1 + count])


def allow_files(rel: str, text: str) -> list[str]:
    script_dir = os.path.dirname(os.path.join(ROOT, rel))
    out = set()
    for lit in ALLOW_LIT.findall(text):
        base = os.path.basename(lit)
        for cand in ([os.path.join(ROOT, lit)] if "/" in lit else []) + [
                os.path.join(script_dir, base), os.path.join(ROOT, "docs", "scripts", base)]:
            if os.path.isfile(cand):
                out.add(_rel(cand))
                break
    return sorted(out)


def imported_modules(rel: str, text: str) -> list[str]:
    """The sibling modules a Python gate imports, and theirs in turn: a helper's helper is still the gate's code."""
    if not rel.endswith(".py"):
        return []
    script_dir = os.path.dirname(rel)
    out: list[str] = []
    todo = [text]
    while todo:
        for mod in IMPORT.findall(todo.pop()):
            # Posix spelling: compared to mutation recipe targets.
            cand = (script_dir + "/" + mod + ".py") if script_dir else mod + ".py"
            if cand != rel and cand not in out and os.path.isfile(os.path.join(ROOT, cand)):
                out.append(cand)
                todo.append(_read(os.path.join(ROOT, cand)))
    return out


def mentions(needle: str, text: str) -> bool:
    return re.search(NEEDLE % re.escape(needle), text) is not None


def mutation_entries() -> list[MutationEntry]:
    if os.path.isdir(FRAGMENTS):
        # A fixture tree without fragments has no such module, so the import waits for the directory.
        sys.path.insert(0, os.path.dirname(FRAGMENTS))
        from mutation_manifest import load

        return cast("list[MutationEntry]", load(FRAGMENTS))
    return json.loads(_read(MUTATIONS)) if os.path.isfile(MUTATIONS) else []


def id_slug(entry: MutationEntry) -> str:
    return entry["id"].split(".", 1)[0]


def shelled_out(rel: str, text: str) -> list[str]:
    """Helpers a .sh gate runs as programs, since a shell gate imports nothing."""
    if not rel.endswith(".sh"):
        return []
    out = set()
    for cand in SHELLS_OUT.findall(text):
        cand = os.path.normpath(cand).replace(os.sep, "/")
        if cand != rel and os.path.isfile(os.path.join(ROOT, cand)):
            out.add(cand)
    return sorted(out)


def loaded(rel: str, text: str) -> list[str]:
    """Repo files a gate loads as its subject rather than running them."""
    out = set()
    for cand in LOADS.findall(text):
        cand = os.path.normpath(cand).replace(os.sep, "/")
        if cand != rel and os.path.isfile(os.path.join(ROOT, cand)):
            out.add(cand)
    return sorted(out)


def own_files(rel: str, text: str) -> list[str]:
    helpers = shelled_out(rel, text)
    # A Python helper a shell gate runs is the gate, so the modules that helper imports are too.
    nested = [m for h in helpers if h.endswith(".py") for m in imported_modules(h, _read(os.path.join(ROOT, h)))]
    files = [rel] + imported_modules(rel, text) + helpers + loaded(rel, text)
    return files + [m for m in dict.fromkeys(nested) if m not in files]


def names_suite(entry: MutationEntry, tests: list[str]) -> bool:
    return any(t in entry["test"] for t in tests)


def calls_the_gate(entry: MutationEntry, script: str, files: list[str],
                   tests: list[str]) -> bool:
    """Does the mutation pin a call site: a non-owned target naming the gate's script, tested by its suite?"""
    if entry["target"] in files or not names_suite(entry, tests):
        return False
    path = os.path.join(ROOT, entry["target"])
    return os.path.isfile(path) and mentions(script, _read(path))


def mutation_ids(entries: list[MutationEntry], slug: str, script: str,
                 files: list[str], tests: list[str]) -> list[str]:
    """Ids credited to `slug`: its prefix, targeting the gate's own files or a call site."""
    return [e["id"] for e in entries if id_slug(e) == slug
            and (e["target"] in files or calls_the_gate(e, script, files, tests))]


def _id_verdict(e: MutationEntry, known: set[str], owners: dict[str, set[str]],
                files: set[str], credited: dict[str, set[str]]) -> str | None:
    """Why a mutation id credits no gate, or None when it does or its prefix is a family."""
    slug, target = id_slug(e), e["target"]
    names = ", ".join(sorted(s for s, fs in owners.items() if target in fs))
    holds = f"owned by {names}" if names else "owned by no gate"
    if slug in known:
        if target in owners[slug] or e["id"] in credited.get(slug, ()):
            return None
        return f"{slug} does not own {target} -- {holds}"
    if target in files:
        return f"prefix names no preflight slug, and {target} is {holds}"
    return None


def id_verdicts(table: list[GateRow]) -> tuple[dict[str, str], dict[str, int]]:
    """({frozen key: why it credits no gate}, {family key: id count}) over every mutation id."""
    known = set(known_slugs(_read(PREFLIGHT)))
    owners = {row["slug"]: set(row["own files"]) for row in table}
    credited = {row["slug"]: set(row["mutations"]) for row in table}
    files = {f for fs in owners.values() for f in fs}
    off: dict[str, str] = {}
    families: dict[str, int] = {}
    for e in mutation_entries():
        why = _id_verdict(e, known, owners, files, credited)
        if why:
            off[ID_FREEZE + e["id"]] = why
        elif id_slug(e) not in known:
            key = FAMILY + id_slug(e)
            families[key] = families.get(key, 0) + 1
    return off, families


def suites() -> dict[str, str]:
    """rel -> text for every tests/test-*.sh (the harness is not a suite)."""
    out: dict[str, str] = {}
    if not os.path.isdir(TESTS_DIR):
        return out
    for fn in sorted(os.listdir(TESTS_DIR)):
        if fn.startswith("test-") and fn.endswith(".sh") and fn != "test-harness.sh":
            path = os.path.join(TESTS_DIR, fn)
            out[_rel(path)] = _read(path)
    return out


def hook_texts() -> list[str]:
    """Every versioned git hook as text; the tier column speaks for all of them."""
    if not os.path.isdir(HOOK_DIR):
        return []
    paths = [os.path.join(HOOK_DIR, fn) for fn in sorted(os.listdir(HOOK_DIR))]
    return [_read(p) for p in paths if os.path.isfile(p)]


def hook_slugs(texts: list[str]) -> set[str]:
    out = set()
    for text in texts:
        m = FAST.search(text)
        if m:
            out |= {s.strip() for s in m.group(1).replace("\\\n", "").split(",") if s.strip()}
    return out


def hook_blocks(text: str) -> list[tuple[str, str]]:
    """[(guard variable, body)] for every `if [ -n "${_staged…}" ]` block of the hook."""
    lines, out, i = text.split("\n"), [], 0
    while i < len(lines):
        m = GUARD.match(lines[i])
        i += 1
        if not m:
            continue
        start = i
        while i < len(lines) and lines[i] != "fi":
            i += 1
        out.append((m.group(1), "\n".join(lines[start:i])))
    return out


def hook_scope(needle: str, text: str) -> str | None:
    """How one hook runs the gate: "scoped" (staged files or --changed), "relevant", "whole", or None."""
    for var, body in hook_blocks(text):
        if mentions(needle, body):
            return "scoped" if CHANGED in body or mentions(var, body) else "relevant"
    return "whole" if mentions(needle, text) else None


def hook_tier(slug: str, needle: str, fast: set[str], texts: list[str]) -> str:
    """The hook tier column: _FAST_SLUGS first, else the widest scope any hook gives the gate."""
    if slug in fast:
        return "hook+CI"
    scopes = {hook_scope(needle, text) for text in texts}
    for scope, tier in (("whole", "hook (whole tree)+CI"),
                        ("relevant", "hook (whole tree, when relevant)+CI"),
                        ("scoped", "hook (scoped)+CI")):
        if scope in scopes:
            return tier
    return "CI"


def rows() -> list[GateRow]:
    text = _read(PREFLIGHT)
    preflight_rel = _rel(PREFLIGHT)
    order = known_slugs(text)
    checks = {c[0]: c for c in run_checks(text)}
    if set(order) != set(checks):
        raise SystemExit(f"preflight.sh: KNOWN_SLUGS and run_check disagree: {sorted(set(order) ^ set(checks))}")
    defs = shell_defs()
    tests = suites()
    entries = mutation_entries()
    hooks = hook_texts()
    fast = hook_slugs(hooks)
    out: list[GateRow] = []
    for slug in order:
        _s, name, tokens, cmd = checks[slug]
        rel, extent, needle = resolve_script(tokens, cmd, defs, preflight_rel)
        if rel is None or needle is None:
            raise SystemExit(f"preflight.sh: no script resolves for slug {slug}: {cmd}")
        body = script_text(rel, extent)
        files = own_files(rel, body)
        suite_names = [t for t, txt in tests.items() if mentions(needle, txt)]
        row: GateRow = {
            "slug": slug, "preflight name": name, "script": rel,
            "allow files": allow_files(rel, body),
            "tests": suite_names,
            "mutations": mutation_ids(entries, slug, rel, files, suite_names),
            "hook tier": hook_tier(slug, needle, fast, hooks),
            "own files": files,
            "proof": "",
        }
        row["proof"] = proof_of(row)
        out.append(row)
    return out


def proof_of(row: GateRow) -> str:
    if row["slug"] in BY_CONSTRUCTION:
        return "by construction"
    kinds = [k for k, present in (("test", row["tests"]),
                                  ("mutation", row["mutations"])) if present]
    return "+".join(kinds) if kinds else UNPROVEN


def render(table: list[GateRow]) -> str:
    def cell(v: str | list[str]) -> str:
        if isinstance(v, list):
            v = ", ".join(v)
        return (v or EMPTY).replace("|", "\\|")
    lines = [("Every `linux/scripts/preflight.sh` slug with its script, allow files, test "
              "suites, mutations and hook tier, derived from the tree when the docs are built."), "",
             ("Proof rules, in short. Tests: the suite names the needle -- a basename, or "
              "for an inline gate the function on its `run_check` line. Mutations: every id "
              "is `<prefix>.<kebab>`, and the prefix decides. A prefix naming a preflight "
              "slug credits that gate, and its target must be that gate's script, an "
              "imported module beside it, or a subject it loads (`Import-Module`, a "
              "default `.json`). A prefix naming no slug must not target a "
              "registered gate's file at all -- it is a descriptive family over ordinary "
              "build scripts, and the family has to be declared in `gate-proofs.allow`. "
              "Anything else fails until it is renamed, declared or frozen. "
              "Hook tier: the widest scope any versioned hook gives the gate. "
              "`hook+CI` sits in `_FAST_SLUGS` and runs "
              "whole-tree on every commit, `hook (whole tree)+CI` is named at a hook's top "
              "level and runs unconditionally, `hook (whole tree, when relevant)+CI` is run "
              "whole-tree by a block that fires only when the commit touches its inputs, "
              "`hook (scoped)+CI` is run by a hook block "
              "over the staged files alone, `CI` is none of those. Rationale: "
              "docs/code-quality-tooling.md#gate-proof-registry-gate-registry"), "",
             "| " + " | ".join(COLUMNS) + " |",
             "|" + " --- |" * len(COLUMNS)]
    for row in table:
        lines.append("| " + " | ".join(cell(row[c]) for c in COLUMNS) + " |")
    return "\n".join(lines) + "\n"


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--write", action="store_true", help="write docs/code-quality-gates.md, the stub the docs build fills")
    ap.add_argument("--print", action="store_true", help="print the registry table the docs build puts in the page")
    args = ap.parse_args()
    table = rows()
    if args.print:
        sys.stdout.write(render(table))
        return 0
    reg_rel = _rel(REGISTRY)
    print("=== gate registry gate ===")
    if args.write:
        with open(REGISTRY, "w", encoding="utf-8", newline="\n") as fh:
            fh.write(STUB)
        print(f"  wrote {reg_rel} ({len(table)} slugs)")
    unproven = {r["slug"] for r in table if r["proof"] == UNPROVEN}
    frozen = load_keys(ALLOW)
    frozen_ids = {k for k in frozen if k.startswith(ID_FREEZE)}
    frozen_families = {k for k in frozen if k.startswith(FAMILY)}
    off_convention, families = id_verdicts(table)
    print(
        f"  {len(table)} slugs; {len(table) - len(unproven)} proven; {len(unproven)} "
        f"unproven, {len(frozen - frozen_ids - frozen_families)} frozen in {os.path.basename(ALLOW)}"
    )
    if off_convention or frozen_ids:
        print(f"  {len(off_convention)} mutation id(s) off-convention, {len(frozen_ids)} frozen")
    print(
        f"  {sum(families.values())} mutation id(s) in {len(families)} descriptive famil(ies), "
        f"{len(frozen_families)} declared"
    )
    sys.stdout.flush()
    scripts = {r["slug"]: r["script"] for r in table}
    rc = check_keys(unproven, frozen - frozen_ids - frozen_families,
                    "NEW unproven slug(s) -- write a tests/test-*.sh naming the script, or a "
                    "mutations.json entry targeting it:",
                    "STALE entr(ies) -- the slug is proven now, delete the line "
                    "(the list only ratchets down):",
                    lambda k: "{}  ({})".format(k, scripts.get(k, "?")))
    rc = check_keys(off_convention, frozen_ids,
                    "mutations.json id(s) pinning a file under a prefix that cannot own it "
                    "-- rename to <owning-slug>.<kebab> so the registry can credit them:",
                    "STALE mutation-id freeze(s) -- the id is renamed or gone, delete the line:",
                    lambda k: f"{k}  ({off_convention[k]})") or rc
    rc = check_keys(families, frozen_families,
                    "mutations.json id(s) whose prefix is neither a preflight slug nor a declared "
                    "descriptive family -- rename to <owning-slug>.<kebab>, or declare the family:",
                    "STALE mutation-family declaration(s) -- no id carries the prefix any more, "
                    "delete the line:",
                    lambda k: f"{k}  ({families[k]} id(s))") or rc
    current = _read(REGISTRY) if os.path.isfile(REGISTRY) else ""
    if current != STUB:
        rc = 1
        sys.stderr.write(f"FAIL: {reg_rel} is stale -- run: python3 linux/scripts/verify_gate_registry.py --write\n")
    if rc == 0:
        print(f"OK: every slug is proven or frozen, and {reg_rel} is current")
    return rc


if __name__ == "__main__":
    sys.exit(main())
