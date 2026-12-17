#!/usr/bin/env bash
# No page types a number a gate measures; tokens resolve, the docs build fills them, --update tokenizes. See docs/code-quality-tooling.md#doc-numbers-are-derived
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-scope: tree
ROOT="$(cd "${TESTS_DIR}/../../.." && pwd)"
PY="${PREFLIGHT_PYTHON:-python3}"
TOOL="docs/scripts/doc_numbers.py"

if [ "${1:-}" = "--update" ]; then
  exec "${PY}" "${ROOT}/${TOOL}" tokenize
fi

# _rig: a throwaway tree with the tool, three recipes, and a hook whose _FAST_SLUGS spans lines 3-4 and staged block 5-7.
_rig() {
  local d
  d="$(mktemp -d)"
  mkdir -p "${d}/docs/scripts/mutations.d" "${d}/linux/host-config/git-hooks"
  cp "${ROOT}/docs/scripts/"{doc_numbers,mutation_manifest,strict_json}.py "${d}/docs/scripts/"
  printf '%s\n' '[{"id":"fam.a","target":"a.sh","find":"x","replace":"y","test":"t1","why":"w"},' \
    '{"id":"fam.b","target":"a.sh","find":"x","replace":"y","test":"t2","why":"w"},' \
    '{"id":"other.c","target":"a.sh","find":"x","replace":"y","test":"t1","why":"w"}]' \
    > "${d}/docs/scripts/mutations.d/a.sh.json"
  printf '%s\n' '#!/usr/bin/env bash' '' '_FAST_SLUGS="one,two,\' 'three"' '_staged_sh="x"' 'if true; then :' 'fi' \
    > "${d}/linux/host-config/git-hooks/pre-commit"
  git -C "${d}" init -q
  printf '%s' "${d}"
}
# _page <tree> <rel> <text>: write a tracked page.
_page() { mkdir -p "$(dirname "$1/$2")"; printf '%s\n' "$3" > "$1/$2"; git -C "$1" add -A; }
_tool() { local d="$1"; shift; "${PY}" "${d}/${TOOL}" --root "${d}" "$@" 2>&1; }

t_case "the real tree types no measured number, and every token resolves"
t_assert_ok "${PY}" "${ROOT}/${TOOL}" check

t_case "the docs build fills every token through the tool"
t_assert_contains "$(cat "${ROOT}/docs/conf.py")" 'app.connect("source-read", fill)'
t_assert_contains "$(cat "${ROOT}/docs/conf.py")" 'source[0] = render(source[0], values)'

t_case "a token renders as the tree's own measurement"
d="$(_rig)"
trap 'rm -rf "${d}"' EXIT
_page "${d}" site/p.md '**{derived:mutation-total} entries** over **{derived:mutation-distinct} distinct test commands**, {derived:family:fam} (`fam.*`), the {derived:fast-slugs} fast slugs in `_FAST_SLUGS` (`{derived:fast-span}`), staged (`{derived:staged-shell-span}`).'
t_assert_eq '**3 entries** over **2 distinct test commands**, 2 (`fam.*`), the 3 fast slugs in `_FAST_SLUGS` (`:3-4`), staged (`:5-7`).' \
  "$(_tool "${d}" render site/p.md)"
t_assert_ok "${PY}" "${d}/${TOOL}" --root "${d}" check

t_case "a typed total, family, fast-slug count, span or census figure fails and names its kind"
for typed in '**3 entries** over **2 distinct test commands**' 'CI still run all 3 entries' '2 entries (`fam.*`)' 'the 3 fast slugs' \
  '`_FAST_SLUGS` (`:3-4`)' 'staged `.sh` files (`:5-7`,' '7 definitions qualify' '**0** rows remain'; do
  _page "${d}" site/p.md "Text ${typed} here."
  t_assert_fails "${PY}" "${d}/${TOOL}" --root "${d}" check
  t_assert_contains "$(_tool "${d}" check)" "types a"
done

t_case "a backslash keeps a token literal, and the check leaves it alone"
_page "${d}" site/p.md 'Write `\{derived:nonsense}` for it.'
t_assert_eq 'Write `{derived:nonsense}` for it.' "$(_tool "${d}" render site/p.md)"
t_assert_ok "${PY}" "${d}/${TOOL}" --root "${d}" check

t_case "a token naming no family, or no known number, fails"
_page "${d}" site/p.md 'There are {derived:family:gone} of them.'
t_assert_contains "$(_tool "${d}" check)" "names a family no recipe id carries"
_page "${d}" site/p.md 'There are {derived:nonsense} of them.'
t_assert_contains "$(_tool "${d}" check)" "unknown token {derived:nonsense}"

t_case "records keep the numbers that were true when they were written"
_page "${d}" site/p.md 'Plain.'
_page "${d}" CHANGELOG.md 'Added 2 entries (`fam.*`).'
_page "${d}" site/changelog-archive-2026-01-01.md 'Added 2 entries (`fam.*`).'
t_assert_ok "${PY}" "${d}/${TOOL}" --root "${d}" check

t_case "a page named on the command line is checked alone"
_page "${d}" site/q.md 'Added 2 entries (`fam.*`).'
t_assert_ok "${PY}" "${d}/${TOOL}" --root "${d}" check site/p.md
t_assert_fails "${PY}" "${d}/${TOOL}" --root "${d}" check site/q.md
git -C "${d}" rm -q -f site/q.md

t_case "--update turns a typed number into its token, and only the number"
_page "${d}" site/p.md 'Of 45 knobs, 9 entries (`fam.*`) pin it; the 12 fast slugs.'
_tool "${d}" tokenize >/dev/null
t_assert_eq 'Of 45 knobs, {derived:family:fam} entries (`fam.*`) pin it; the {derived:fast-slugs} fast slugs.' "$(cat "${d}/site/p.md")"

t_summary
