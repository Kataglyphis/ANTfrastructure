#!/usr/bin/env bash
# Quoted doc numbers are measured, never re-typed; --update rewrites them; see docs/code-quality-tooling.md#doc-numbers-are-derived
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-scope: tree
ROOT="$(cd "${TESTS_DIR}/../../.." && pwd)"

_mode=check
[ "${1:-}" = "--update" ] && _mode=update

_out="$(python3 - "${_mode}" "${ROOT}" <<'PY'
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.join(sys.argv[2], "docs", "scripts"))
from merge_append_only import TOTALS
from mutation_manifest import load as load_manifest

MANIFEST = "docs/scripts/mutations.d"
HOOK = "linux/host-config/git-hooks/pre-commit"
OWNER = "docs/code-quality-tooling.md"
MUTATION_OWNER = "docs/mutation-gate.md"
CENSUS_OWNER = "docs/size-and-complexity-gates.md"
FAST_OWNER = "docs/gate-operations.md"
MIRRORS = ("AGENTS.md", "docs/cross-build-verification.md")
# The gate table moved from AGENTS.md to the owner page, so these two must state the count.
FAST_PAGES = (FAST_OWNER, "docs/cross-build-verification.md")
FAMILY = re.compile(r"(\d+)([^()\n\d]{0,60}?)\(`([a-z0-9][a-z0-9-]*)\.\*`\)")
BARE = re.compile(r"all \d+ entries|still run all \d+")
FAST = re.compile(r"the (\d+) (?:fast|cheap whole-tree) slugs")
SPAN = re.compile(r"`_FAST_SLUGS` \(`:(\d+)-(\d+)`\)")
CENSUS_GATE = "linux/scripts/verify_dead_functions.py"
CENSUS_LINE = re.compile(r"(\d+) definition\(s\) their own file never names again; "
                         r"(\d+) of those .*?; (\d+) share their name.*?, (\d+) of them "
                         r"unlinked")
CENSUS_KEYS = ("considered", "isolated", "masked", "unlinked")
CENSUS = (("considered", re.compile(r"(\d+) definitions qualify")),
          ("isolated", re.compile(r"\*\*(\d+)\*\* rows remain")),
          ("masked", re.compile(r"reports \*\*(\d+)\*\* rows today")),
          ("unlinked", re.compile(r"the arm reaches \*\*(\d+)\*\* of them today")),
          ("isolated", re.compile(r"the reachability\s+tier reports (\d+)")))


def read(root, rel):
    with open(os.path.join(root, rel), encoding="utf-8") as fh:
        return fh.read()


def write(root, rel, text):
    with open(os.path.join(root, rel), "w", encoding="utf-8", newline="\n") as fh:
        fh.write(text)


def fast_slugs(root):
    lines = read(root, HOOK).splitlines()
    first = next(i for i, ln in enumerate(lines, 1) if ln.startswith("_FAST_SLUGS="))
    last = first
    while lines[last - 1].rstrip().endswith("\\"):
        last += 1
    body = "".join(ln.rstrip().rstrip("\\") for ln in lines[first - 1:last])
    body = body.split("=", 1)[1].strip().strip('"')
    return len([s for s in body.split(",") if s]), first, last


def census(root):
    """The three --census headline counts, read back through the gate's own CLI."""
    out = subprocess.run([sys.executable, os.path.join(root, CENSUS_GATE), "--census"],
                         capture_output=True, text=True, check=False).stdout
    hit = CENSUS_LINE.search(out)
    if not hit:
        raise SystemExit(f"census: {CENSUS_GATE} --census printed no header line")
    return dict(zip(CENSUS_KEYS, (int(g) for g in hit.groups())))


def truth(root):
    entries = load_manifest(os.path.join(root, MANIFEST))
    fam = {}
    for entry in entries:
        key = entry["id"].split(".")[0]
        fam[key] = fam.get(key, 0) + 1
    count, first, last = fast_slugs(root)
    return {"total": len(entries), "distinct": len({e["test"] for e in entries}),
            "fam": fam, "fast": count, "span": (first, last), "census": census(root)}


def check_totals(root, t, out):
    hits = TOTALS.findall(read(root, MUTATION_OWNER))
    if len(hits) != 1:
        out.append(f"totals: {MUTATION_OWNER} must carry the authority line exactly once, found {len(hits)}")
        return
    got = (int(hits[0][0]), int(hits[0][1]))
    if got != (t["total"], t["distinct"]):
        out.append(f"totals: {MUTATION_OWNER} says {got}, the manifest has ({t['total']}, {t['distinct']})")


def check_family(root, t, out):
    for rel in (MUTATION_OWNER,) + MIRRORS:
        for num, _mid, prefix in FAMILY.findall(read(root, rel)):
            have = t["fam"].get(prefix)
            if have is None:
                out.append(f"family: {rel} quotes prefix {prefix}, which no id carries")
            elif int(num) != have:
                out.append(f"family: {rel} says {num} entries for {prefix}.*, manifest has {have}")


def check_bare(root, _t, out):
    for rel in MIRRORS:
        for hit in BARE.findall(read(root, rel)):
            out.append(f"bare-total: {rel} re-quotes the manifest total ({hit!r}); {MUTATION_OWNER} owns it")


def check_fast(root, t, out):
    for rel in (FAST_OWNER,) + MIRRORS:
        hits = FAST.findall(read(root, rel))
        if not hits and rel in FAST_PAGES:
            out.append(f"fast-slugs: {rel} no longer states the hook's fast-slug count")
        for num in hits:
            if int(num) != t["fast"]:
                out.append(f"fast-slugs: {rel} says {num}, the hook lists {t['fast']}")


def check_span(root, t, out):
    seen = 0
    for rel in (FAST_OWNER,) + MIRRORS:
        for first, last in SPAN.findall(read(root, rel)):
            seen += 1
            if (int(first), int(last)) != t["span"]:
                out.append(f"fast-span: {rel} says :{first}-{last}, _FAST_SLUGS spans :{t['span'][0]}-{t['span'][1]}")
    if not seen:
        out.append("fast-span: no page quotes the _FAST_SLUGS line span any more")


def check_census(root, t, out):
    page = read(root, CENSUS_OWNER)
    for key, rx in CENSUS:
        hits = rx.findall(page)
        if len(hits) != 1:
            out.append(f"census: {CENSUS_OWNER} must quote the {key} count exactly once, found {len(hits)}")
        elif int(hits[0]) != t["census"][key]:
            out.append(f"census: {CENSUS_OWNER} says {hits[0]} for {key}, --census reports {t['census'][key]}")


CHECKS = (check_totals, check_family, check_bare, check_fast, check_span, check_census)


def rewrite(root, t):
    done = []
    for rel in (MUTATION_OWNER, FAST_OWNER, CENSUS_OWNER) + MIRRORS:
        before = read(root, rel)
        after = TOTALS.sub(lambda _m: f"**{t['total']} entries** over **{t['distinct']} distinct test commands**",
                           before)
        after = FAMILY.sub(lambda m: f"{t['fam'].get(m.group(3), int(m.group(1)))}{m.group(2)}(`{m.group(3)}.*`)",
                           after)
        after = FAST.sub(lambda m: m.group(0).replace(m.group(1), str(t["fast"]), 1), after)
        after = SPAN.sub(f"`_FAST_SLUGS` (`:{t['span'][0]}-{t['span'][1]}`)", after)
        for key, rx in CENSUS:
            after = rx.sub(lambda m, k=key: m.group(0).replace(
                m.group(1), str(t["census"][k]), 1), after)
        if after != before:
            write(root, rel, after)
            done.append(f"updated: {rel}")
    return done


def main():
    mode, root = sys.argv[1], sys.argv[2]
    t = truth(root)
    if mode == "update":
        lines = rewrite(root, t)
    else:
        lines = []
        for check in CHECKS:
            check(root, t, lines)
    print(f"derived: total={t['total']} distinct={t['distinct']} fast={t['fast']} "
          f"span={t['span'][0]}-{t['span'][1]} census="
          f"{'/'.join(str(t['census'][k]) for k in CENSUS_KEYS)}")
    print("\n".join(lines))


main()
PY
)" || _out="fatal: the derivation itself failed"

if [ "${_mode}" = update ]; then
  printf '%s\n' "${_out}"
  exit 0
fi

_kind() { printf '%s\n' "${_out}" | grep -e "^$1:" || true; }

t_case "the derivation ran and measured a non-empty manifest"
t_assert_eq "" "$(_kind fatal)"
t_assert_contains "${_out}" "derived: total="
t_assert_fails bash -c 'printf "%s" "$1" | grep -q -e "total=0 "' _ "${_out}"

t_case "the manifest totals in the owning page are the manifest's own"
t_assert_eq "" "$(_kind totals)" "stale manifest totals"

t_case "every per-family count matches the ids carrying that prefix"
t_assert_eq "" "$(_kind family)" "stale per-family mutation count"

t_case "only the owning page quotes a whole-manifest total"
t_assert_eq "" "$(_kind bare-total)" "a second page re-quotes the manifest total"

t_case "a count binds to the marker it precedes, not to a number further left"
# --update rewrites the match, so a gap spanning digits would overwrite an unrelated number.
_fam="$(python3 - "${TESTS_DIR}/test-doc-numbers.sh" <<'FAM'
import io, re, sys
src = io.open(sys.argv[1], encoding="utf-8").read()
pat = re.search(r'FAMILY = re\.compile\(r"(.*)"\)', src).group(1)
print(re.compile(pat).findall("45 knobs re-homed and 9 entries (`env-knobs.*`) pin it"))
FAM
)"
t_assert_contains "${_fam}" "'9'" "the adjacent count is the one that binds"
t_assert_eq 0 "$(printf '%s' "${_fam}" | grep -c "'45'")" "the distant number is left alone"

t_case "the hook's fast-slug count is quoted correctly"
t_assert_eq "" "$(_kind fast-slugs)" "stale fast-slug count"

t_case "the quoted _FAST_SLUGS line span is where the list really is"
t_assert_eq "" "$(_kind fast-span)" "stale _FAST_SLUGS line span"

t_case "the dead-function census figures on the page are the census's own"
t_assert_eq "" "$(_kind census)" "re-typed census prose is how it went wrong by 11 functions"

t_summary
