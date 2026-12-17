#!/usr/bin/env bash
# The append-only merge driver on throwaway repos: appends on both sides merge, any other edit stays a conflict.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: .gitattributes
{ read -r ROOT; read -r W; } < <(t_suite_init)
export PYTHONDONTWRITEBYTECODE=1 GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid

R="${W}/repo"
for f in .gitattributes docs/scripts/merge_append_only.py docs/scripts/strict_json.py \
  linux/host-config/merge-append-only.sh linux/scripts/01-core/python-probe.sh; do
  install -D -m 0644 "${ROOT}/${f}" "${R}/${f}"
done
git init -q -b main "${R}"
git -C "${R}" config core.autocrlf false
bash "${R}/linux/host-config/merge-append-only.sh" --install "${R}" >/dev/null

# One space of indent and a raw escape, as the real manifest has fragment: any re-serialization changes them.
_entry() { printf ' {\n  "id": "%s",\n  "find": "a\\\\\\"b \\u00e9",\n  "test": "%s"\n }' "$1" "$2"; }
_manifest() {
  local first=1 id
  printf '[\n'
  while [ $# -gt 0 ]; do
    [ "${first}" = 1 ] || printf ',\n'
    first=0; id="$1"; shift
    _entry "${id}" "$1"; shift
  done
  printf '\n]\n'
}
_log() { printf '# Changelog\n\n> archive note\n\n%s## 2026-01-01 — Old\n\n- old\n' "$1"; }

_put() { mkdir -p "$(dirname "${R}/$1")"; printf '%s' "$2" > "${R}/$1"; }
_leave() { git -C "${R}" merge --abort >/dev/null 2>&1; git -C "${R}" checkout -q -f "$@"; }
_branch() { _leave -b "$1" main; }
# Each tip is tagged, so a case can put back a branch an earlier merge moved.
_commit() {
  git -C "${R}" add -A
  git -C "${R}" commit -qm "$1" --no-verify
  git -C "${R}" tag "tip-$1"
}
_reset() { _leave "$1"; git -C "${R}" reset -q --hard "tip-$1"; }
# <name> <changelog section> [id test]...: one commit writing both files.
_state() {
  local name="$1" section="$2"
  shift 2
  _put docs/scripts/mutations.d/t.sh.json "$(_manifest base.one 'bash t1' base.two 'bash t1' "$@")"$'\n'
  _put CHANGELOG.md "$(_log "${section}")"$'\n'
  _commit "${name}"
}

_state base ''
BASE_JSON="$(cat "${R}/docs/scripts/mutations.d/t.sh.json")"
_branch a
_state a $'## 2026-01-03 — A\n\n- a\n\n' a.new 'bash ta'
_branch b
_state b $'## 2026-01-02 — B\n\n- b\n\n' b.new 'bash t1'

t_case "two branches appending to both files merge without a conflict, ours first"
_reset a
t_assert_ok git -C "${R}" merge -q --no-verify --no-edit b
_ids="$(python3 -c 'import json,sys; print(" ".join(e["id"] for e in json.load(open(sys.argv[1]))))' "${R}/docs/scripts/mutations.d/t.sh.json")"
t_assert_eq "base.one base.two a.new b.new" "${_ids}" "both appended entries, ours first"
t_assert_eq "${BASE_JSON%$'\n]'}" "$(head -c "$(( ${#BASE_JSON} - 2 ))" "${R}/docs/scripts/mutations.d/t.sh.json")" "base text kept byte for byte"
t_assert_eq 2 "$(grep -c -e '^## 2026-01-0[23]' "${R}/CHANGELOG.md")" "both new sections"
t_assert_eq "## 2026-01-03 — A" "$(grep -m1 -e '^## ' "${R}/CHANGELOG.md")" "ours' section comes first"
t_assert_eq 0 "$(grep -c -e '^<<<<<<<' "${R}/CHANGELOG.md" "${R}/docs/scripts/mutations.d/t.sh.json" | awk -F: '{s+=$2} END {print s}')" "no conflict markers"

t_case "an edit elsewhere beside the appends is merged as git would, and both appends kept"
_branch l
_put docs/scripts/mutations.d/t.sh.json "$(_manifest base.one 'bash t1' base.two 'bash t1' l.new 'bash tl' | sed '0,/"bash t1"/s//"bash t1x"/')"$'\n'
_put CHANGELOG.md "$(_log $'## 2026-01-05 — L\n\n- l\n\n' | sed 's/^- old$/- old, fixed/')"$'\n'
_commit l
_reset b
t_assert_ok git -C "${R}" merge -q --no-verify --no-edit l
t_assert_grep "${R}/docs/scripts/mutations.d/t.sh.json" '"bash t1x"'
t_assert_grep "${R}/docs/scripts/mutations.d/t.sh.json" '"l.new"'
t_assert_grep "${R}/CHANGELOG.md" '^- old, fixed$'
t_assert_eq "## 2026-01-02 — B" "$(grep -m1 -e '^## ' "${R}/CHANGELOG.md")" "ours' section first"

t_case "both sides appending and editing the same old line is a conflict"
_branch m
_put CHANGELOG.md "$(_log $'## M\n\n' | sed 's/^- old$/- old m/')"$'\n'
_commit m
_branch n
_put CHANGELOG.md "$(_log $'## N\n\n' | sed 's/^- old$/- old n/')"$'\n'
_commit n
_reset m
t_assert_fails git -C "${R}" merge -q --no-verify --no-edit n
t_assert_grep "${R}/CHANGELOG.md" '^<<<<<<<'

t_case "an edit to existing text next to an append is a conflict, not a union"
_branch d
_put docs/scripts/mutations.d/t.sh.json "$(_manifest base.one 'bash t1' base.two 'bash EDITED' d.new 'bash td')"$'\n'
_commit d
_reset a
t_assert_fails git -C "${R}" merge -q --no-verify --no-edit d
t_assert_grep "${R}/docs/scripts/mutations.d/t.sh.json" '^<<<<<<<'

t_case "the same id appended on both sides is refused"
_branch e
_put docs/scripts/mutations.d/t.sh.json "$(_manifest base.one 'bash t1' base.two 'bash t1' a.new 'bash te')"$'\n'
_commit e
_reset a
t_assert_fails git -C "${R}" merge -q --no-verify --no-edit e
t_assert_grep "${R}/docs/scripts/mutations.d/t.sh.json" '^<<<<<<<'

# A key line above the last entry's "test" is a whole-line append the text check cannot tell from an entry.
_add_key() {
  python3 - "${R}/docs/scripts/mutations.d/t.sh.json" "$1" <<'PY'
import sys

p, key = sys.argv[1:]
with open(p, encoding="utf-8", newline="") as f:
    s = f.read()
with open(p, "w", encoding="utf-8", newline="") as f:
    f.write(s.replace('\n  "test": "bash t1"\n }\n]', f'\n  "{key}": 1,\n  "test": "bash t1"\n }}\n]'))
PY
}

t_case "keys added to the last entry are line appends, not entries, and are refused"
_branch f
_add_key f
_commit f
_branch g
_add_key g
_commit g
_reset f
t_assert_fails git -C "${R}" merge -q --no-verify --no-edit g
t_assert_grep "${R}/docs/scripts/mutations.d/t.sh.json" '^<<<<<<<'

t_case "a changelog edit inside an existing line is a conflict"
_branch h
_put CHANGELOG.md "$(_log 'X')"$'\n'
_commit h
_branch i
_put CHANGELOG.md "$(_log 'Y')"$'\n'
_commit i
_reset h
t_assert_fails git -C "${R}" merge -q --no-verify --no-edit i
t_assert_grep "${R}/CHANGELOG.md" '^<<<<<<<'

t_case "a line split in the middle is an edit, not an append"
_branch j
sed -i 's/^> archive note$/> archive Xa\nnote/' "${R}/CHANGELOG.md"
_commit j
_branch k
sed -i 's/^> archive note$/> archive Yb\nnote/' "${R}/CHANGELOG.md"
_commit k
_reset j
t_assert_fails git -C "${R}" merge -q --no-verify --no-edit k
t_assert_grep "${R}/CHANGELOG.md" '^<<<<<<<'

t_case "a host without a working Python gets git's own conflict"
_reset a
t_assert_fails env PREFLIGHT_PYTHON=/nonexistent/python git -C "${R}" merge -q --no-verify --no-edit b
t_assert_grep "${R}/docs/scripts/mutations.d/t.sh.json" '^<<<<<<<'

t_case "a checkout without the driver script gets git's own conflict, not ours unmarked"
_reset a
git -C "${R}" rm -q linux/host-config/merge-append-only.sh
git -C "${R}" commit -qm "no driver" --no-verify
t_assert_fails git -C "${R}" merge -q --no-verify --no-edit b
t_assert_grep "${R}/docs/scripts/mutations.d/t.sh.json" '^<<<<<<<'

t_summary
