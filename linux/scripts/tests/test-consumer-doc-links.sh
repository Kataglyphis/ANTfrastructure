#!/usr/bin/env bash
# The scan reads git-tracked files only, so every fixture consumer commits its links; see docs/consumer-inventory.md#hub-pages-consumers-link
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
t_private_tmpdir
REPO_ROOT="$(cd "${TESTS_DIR}/../../.." && pwd)"
PY="${PREFLIGHT_PYTHON:-python3}"
P='ANTfrastructure/'
D='docs/'

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT

# _hub: a hub-shaped tree with the tool, the doc-links gate, one page with one heading, and two declared consumers.
_hub() {
  local d; d="$(mktemp -d "${_work}/hub.XXXXXX")"
  mkdir -p "${d}/docs/scripts" "${d}/linux/scripts" "${d}/.github"
  cp "${REPO_ROOT}/docs/scripts/consumer_doc_links.py" "${REPO_ROOT}/docs/scripts/verify_doc_links.py" "${d}/docs/scripts/"
  cp "${REPO_ROOT}/linux/scripts/quality_allow.py" "${REPO_ROOT}/linux/scripts/gate_scope.py" "${d}/linux/scripts/"
  printf '# Guide\n\n## Sizing the VM\n\ntext\n' > "${d}/${D}guide.md"
  printf '# Index\n\n- [guide](guide.md)\n' > "${d}/docs/INDEX.md"
  printf '.. toctree::\n\n   guide\n' > "${d}/docs/index.rst"
  printf '{"consumers": [{"name": "Hub", "self": true}, {"name": "Alpha"}, {"name": "Beta"}]}\n' > "${d}/.github/consumers.json"
  printf '%s' "${d}"
}
# _consumer <root> <name> <text>: a committed consumer checkout whose README holds <text>.
_consumer() {
  mkdir -p "$1/$2"
  printf '%s\n' "$3" > "$1/$2/README.md"
  git -C "$1/$2" init -q
  t_git_commit "$1/$2"
}
_tool() { local h="$1"; shift; "${PY}" "${h}/docs/scripts/consumer_doc_links.py" "$@" 2>&1; }
_rc()   { local h="$1"; shift; "${PY}" "${h}/docs/scripts/consumer_doc_links.py" "$@" >/dev/null 2>&1; echo $?; }
_list() { printf '%s\n' "${@:2}" > "$1/docs/scripts/consumer-doc-links.txt"; }
# _setup <row> <consumer> <text>: sets h to a hub recording <row> and root to a tree holding one consumer.
_setup() {
  h="$(_hub)"; _list "${h}" "$1"
  root="$(mktemp -d "${_work}/root.XXXXXX")"
  _consumer "${root}" "$2" "$3"
}
_recorded() { cat "${h}/docs/scripts/consumer-doc-links.txt"; }

t_case "recorded pages and headings that exist pass"
h="$(_hub)"; _list "${h}" "${D}guide.md | Alpha" "${D}guide.md#sizing-the-vm | Alpha, Beta"
t_assert_eq "0" "$(_rc "${h}")"
t_assert_contains "$(_tool "${h}")" "2 target(s) exist"

t_case "a renamed page that a consumer links fails and names the consumer"
mv "${h}/${D}guide.md" "${h}/${D}renamed.md"
t_assert_eq "1" "$(_rc "${h}")"
t_assert_contains "$(_tool "${h}")" "${D}guide.md: no such page (linked by Alpha)"

t_case "a removed heading that a consumer links fails"
h="$(_hub)"; _list "${h}" "${D}guide.md#sizing-the-vm | Beta"
printf '# Guide\n\n## Something else\n' > "${h}/${D}guide.md"
t_assert_eq "1" "$(_rc "${h}")"
t_assert_contains "$(_tool "${h}")" "${D}guide.md#sizing-the-vm: no such heading (linked by Beta)"

t_case "the doc-links gate carries the check"
h="$(_hub)"; _list "${h}" "${D}gone.md | Alpha"
out="$("${PY}" "${h}/docs/scripts/verify_doc_links.py" 2>&1)"; rc=$?
t_assert_eq "1" "${rc}"
t_assert_contains "${out}" "[consumer] ${D}gone.md: no such page (linked by Alpha)"

t_case "a consumer link the list lacks fails the scan; --write records it"
_setup "${D}guide.md | Alpha" Alpha "[g](third_party/${P}${D}guide.md)"
_consumer "${root}" Beta "[s](https://github.com/Kataglyphis/${P}blob/develop/${D}guide.md#sizing-the-vm)"
t_assert_eq "1" "$(_rc "${h}" --local-root "${root}")"
t_assert_contains "$(_tool "${h}" --local-root "${root}")" "Beta links ${D}guide.md#sizing-the-vm, which consumer-doc-links.txt does not record"
t_assert_eq "0" "$(_rc "${h}" --local-root "${root}" --write)"
t_assert_contains "$(_recorded)" "${D}guide.md#sizing-the-vm | Beta"
t_assert_eq "0" "$(_rc "${h}" --local-root "${root}")"

t_case "a link that is already broken is reported as the consumer's defect and never recorded"
_setup "${D}guide.md | Alpha" Alpha "[g](third_party/${P}${D}guide.md) [x](third_party/${P}${D}never.md)"
t_assert_eq "1" "$(_rc "${h}" --local-root "${root}" --write)"
t_assert_contains "$(_tool "${h}" --local-root "${root}" --write)" "Alpha links ${D}never.md, which the hub does not have: fix it in Alpha"
t_assert_no_grep "${h}/docs/scripts/consumer-doc-links.txt" "never\.md"

t_case "--write keeps the rows of consumers it did not scan"
_setup "${D}guide.md#sizing-the-vm | Beta" Alpha "[g](third_party/${P}${D}guide.md)"
t_assert_eq "0" "$(_rc "${h}" --local-root "${root}" --write)"
t_assert_contains "$(_recorded)" "${D}guide.md#sizing-the-vm | Beta"
t_assert_contains "$(_recorded)" "${D}guide.md | Alpha"

t_case "a malformed row fails loudly"
h="$(_hub)"; _list "${h}" "${D}guide.md"
t_assert_eq "1" "$(_rc "${h}")"

t_summary
