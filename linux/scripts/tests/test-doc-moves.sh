#!/usr/bin/env bash
# Fixture paths use ${D} so the doc-links gate does not read them as code pointers; see docs/writing-docs.md#how-the-gate-checks-it-doc-moves
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
t_private_tmpdir
REPO_ROOT="$(cd "${TESTS_DIR}/../../.." && pwd)"
PY="${PREFLIGHT_PYTHON:-python3}"
D='docs/'
TODAY=2027-01-01
# b.md moved into a.md: the stub keeps the one anchor consumers link and a date inside the window.
STUB_OK='<!-- moved-to: a.md; until: 2027-02-01 -->\n# Moved\n\nSee [Alpha](a.md).\n\n| Old section | New home |\n| --- | --- |\n| <a id="sec"></a>Sec | [One](a.md#one) |\n'

# _fixture: a hub-shaped tree, both gates beside their list, which records b.md and b.md#sec; c.md is unlisted.
_fixture() {
  local d s; d="$(mktemp -d)"
  mkdir -p "${d}/${D}sub" "${d}/tools/gate" "${d}/.github"
  # The gates find the hub as two levels above themselves, and import these beside them.
  for s in docs/scripts/verify_doc_moves.py docs/scripts/verify_doc_links.py docs/scripts/consumer_doc_links.py \
           linux/scripts/gate_scope.py linux/scripts/quality_allow.py; do
    cp "${REPO_ROOT}/${s}" "${d}/tools/gate/"
  done
  printf '{"consumers": []}\n' > "${d}/.github/consumers.json"
  printf '%sb.md | Ant\n%sb.md#sec | Bee\n' "${D}" "${D}" > "${d}/tools/gate/consumer-doc-links.txt"
  printf '# Alpha\n\n## One\n\ntext\n' > "${d}/${D}a.md"
  printf '# Beta\n\n## Sec\n\n## Other\n\ntext\n' > "${d}/${D}b.md"
  printf '# Gamma\n\ntext\n' > "${d}/${D}c.md"
  printf '# Delta\n\ntext\n' > "${d}/${D}sub/e.md"
  printf '# Index\n\n- [a](a.md)\n- [b](b.md)\n- [c](c.md)\n- [e](sub/e.md)\n' > "${d}/${D}INDEX.md"
  printf '.. toctree::\n\n   a\n   b\n   c\n   sub/e\n' > "${d}/${D}index.rst"
  printf '%s' "${d}"
}
# _page <tree> <rel> <printf text>
_page() { printf "$3" > "$1/${D}$2"; }
# _unlist <tree> <page stem>: the page leaves both indexes, as a deletion does.
_unlist() {
  sed -i "/($2\.md)/d" "$1/${D}INDEX.md"
  sed -i "/^   $2\$/d" "$1/${D}index.rst"
}
_moves()   { "${PY}" "$1/tools/gate/verify_doc_moves.py" --today "${2:-${TODAY}}" 2>&1; }
_moves_rc() { "${PY}" "$1/tools/gate/verify_doc_moves.py" --today "${2:-${TODAY}}" >/dev/null 2>&1; echo $?; }
_links()   { "${PY}" "$1/tools/gate/verify_doc_links.py" 2>&1; }
_links_rc() { "${PY}" "$1/tools/gate/verify_doc_links.py" >/dev/null 2>&1; echo $?; }

t_case "an untouched tree passes both gates and reads the list"
fx="$(_fixture)"
t_assert_eq "0" "$(_links_rc "${fx}")"
t_assert_eq "0" "$(_moves_rc "${fx}")"
t_assert_contains "$(_moves "${fx}")" "5 pages, 0 stub(s), 2 consumer-linked target(s) read"
rm -rf "${fx}"

t_case "a listed page deleted without a stub fails doc-links, which points at the stub rule"
fx="$(_fixture)"
rm "${fx}/${D}b.md"; _unlist "${fx}" b
t_assert_eq "1" "$(_links_rc "${fx}")"
t_assert_contains "$(_links "${fx}")" "[consumer] ${D}b.md: no such page (linked by Ant)  (leave a stub at the old path"
t_assert_contains "$(_links "${fx}")" "[consumer] ${D}b.md#sec: no such page (linked by Bee)"
rm -rf "${fx}"

t_case "an unlisted page may go without a stub"
fx="$(_fixture)"
rm "${fx}/${D}c.md"; _unlist "${fx}" c
t_assert_eq "0" "$(_links_rc "${fx}")"
t_assert_eq "0" "$(_moves_rc "${fx}")"
rm -rf "${fx}"

t_case "a stub that keeps only the listed anchors passes both gates; unlisted anchors may go"
fx="$(_fixture)"
_page "${fx}" b.md "${STUB_OK}"
t_assert_eq "0" "$(_links_rc "${fx}")"
t_assert_eq "0" "$(_moves_rc "${fx}")"
t_assert_contains "$(_moves "${fx}")" "1 stub(s)"
rm -rf "${fx}"

t_case "a stub that drops a listed anchor fails doc-links"
fx="$(_fixture)"
_page "${fx}" b.md '<!-- moved-to: a.md; until: 2027-02-01 -->\n# Moved\n\nSee [Alpha](a.md).\n\n<a id="other"></a>\n'
t_assert_eq "1" "$(_links_rc "${fx}")"
t_assert_contains "$(_links "${fx}")" "[consumer] ${D}b.md#sec: no such heading (linked by Bee)"
rm -rf "${fx}"

t_case "an expired stub fails, naming the consumers the list still records; its last day passes"
fx="$(_fixture)"
_page "${fx}" b.md "${STUB_OK}"
t_assert_contains "$(_moves "${fx}" 2027-02-02)" "[expired] ${D}b.md: until 2027-02-01 has passed and Ant, Bee still link it"
t_assert_eq "0" "$(_moves_rc "${fx}" 2027-02-01)"
rm -rf "${fx}"

t_case "an expired stub nobody links is simply deleted"
fx="$(_fixture)"
_page "${fx}" c.md '<!-- moved-to: a.md; until: 2026-12-31 -->\n# Moved\n\n[Alpha](a.md)\n'
t_assert_eq "1" "$(_moves_rc "${fx}")"
t_assert_contains "$(_moves "${fx}")" "[expired] ${D}c.md: until 2026-12-31 has passed; delete it and its rows"
rm -rf "${fx}"

t_case "a date more than 90 days ahead fails; exactly 90 passes"
fx="$(_fixture)"
_page "${fx}" c.md '<!-- moved-to: a.md; until: 2027-04-02 -->\n# Moved\n\n[Alpha](a.md)\n'
t_assert_contains "$(_moves "${fx}")" "[expired] ${D}c.md: until 2027-04-02 is more than 90 days ahead"
_page "${fx}" c.md '<!-- moved-to: a.md; until: 2027-04-01 -->\n# Moved\n\n[Alpha](a.md)\n'
t_assert_eq "0" "$(_moves_rc "${fx}")"
rm -rf "${fx}"

t_case "a stub whose target is missing, a stub, or unlinked fails; a parent-relative target resolves"
fx="$(_fixture)"
_page "${fx}" c.md '<!-- moved-to: gone.md; until: 2027-02-01 -->\n# Moved\n\n[x](gone.md)\n'
t_assert_contains "$(_moves "${fx}")" "[target]  ${D}c.md -> gone.md  (no such page)"
_page "${fx}" c.md "${STUB_OK}"
_page "${fx}" sub/e.md '<!-- moved-to: ../c.md; until: 2027-02-01 -->\n# Moved\n\n[Gamma](../c.md)\n'
t_assert_contains "$(_moves "${fx}")" "[target]  ${D}sub/e.md -> ../c.md  (a stub; point at the live page)"
_page "${fx}" sub/e.md '<!-- moved-to: ../a.md; until: 2027-02-01 -->\n# Moved\n\nSee the alpha page.\n'
t_assert_contains "$(_moves "${fx}")" "[target]  ${D}sub/e.md: the page never links ../a.md"
_page "${fx}" sub/e.md '<!-- moved-to: ../a.md; until: 2027-02-01 -->\n# Moved\n\n[Alpha](../a.md#one)\n'
t_assert_eq "0" "$(_moves_rc "${fx}")"
rm -rf "${fx}"

t_case "a malformed marker or an impossible date fails"
fx="$(_fixture)"
_page "${fx}" c.md '<!-- moved-to: a.md -->\n# Moved\n\n[Alpha](a.md)\n'
t_assert_contains "$(_moves "${fx}")" "[marker]  ${D}c.md: first line is not"
_page "${fx}" c.md '<!-- moved-to: a.md; until: 2027-02-30 -->\n# Moved\n\n[Alpha](a.md)\n'
t_assert_contains "$(_moves "${fx}")" "[marker]  ${D}c.md: until 2027-02-30 is no date"
rm -rf "${fx}"

t_case "a marker below the first line makes no stub"
fx="$(_fixture)"
_page "${fx}" c.md '# Gamma\n\n<!-- moved-to: gone.md; until: 2020-01-01 -->\n'
t_assert_eq "0" "$(_moves_rc "${fx}")"
rm -rf "${fx}"

t_case "a malformed --today is a usage error"
fx="$(_fixture)"
t_assert_rc 2 "${PY}" "${fx}/tools/gate/verify_doc_moves.py" --today 2027-13-01
rm -rf "${fx}"

t_summary
