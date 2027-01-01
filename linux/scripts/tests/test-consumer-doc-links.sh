#!/usr/bin/env bash
# The scan reads git-tracked files only, so every fixture consumer commits its links; see docs/consumer-inventory.md#hub-pages-consumers-link
set -u
source "$(dirname "${BASH_SOURCE[0]}")/doc-gate-fixture.sh"
P='ANTfrastructure/'

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT

# _hub: a hub-shaped tree with the tool, the doc-links gate, one page with one heading, and two declared consumers.
_hub() {
  local d; d="$(mktemp -d "${_work}/hub.XXXXXX")"
  mkdir -p "${d}/docs/scripts" "${d}/linux/scripts" "${d}/.github"
  cp "${REPO_ROOT}/docs/scripts/consumer_doc_links.py" "${REPO_ROOT}/docs/scripts/verify_doc_links.py" \
    "${REPO_ROOT}/docs/scripts/changelog_entries.py" "${d}/docs/scripts/"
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

# _pr_repo <recorded row>: sets pr to a hub clone recording <row>, with a bare origin, a fake gh and its call log.
_pr_repo() {
  pr="$(mktemp -d "${_work}/pr.XXXXXX")"
  git init -q --bare "${pr}/origin.git"
  git init -q -b develop "${pr}/hub"
  mkdir -p "${pr}/hub/docs/scripts" "${pr}/bin"
  printf '%s\n' "$1" > "${pr}/hub/${LIST}"
  t_git_commit "${pr}/hub"
  git -C "${pr}/hub" remote add origin "${pr}/origin.git"
  git -C "${pr}/hub" push -q origin develop
  cat > "${pr}/bin/gh" <<'GH'
#!/bin/sh
printf '%s\n' "$*" >> "${GH_LOG}"
[ "$1 $2" != "${GH_REFUSE:-}" ] || { echo "HTTP 403: Resource not accessible by personal access token" >&2; exit 1; }
case "$1 $2" in
  "api --include")
    echo "HTTP/2.0 200 OK"
    [ "${GH_SCOPES}" = fine-grained ] || printf 'X-Oauth-Scopes: %s\n' "${GH_SCOPES}"
    printf '\n{"login":"Kataglyphis"}\n' ;;
  "pr list") printf '%s\n' "${GH_OPEN_PR:-}" ;;
  "pr create") echo https://example.invalid/pull/9 ;;
esac
GH
  chmod +x "${pr}/bin/gh"
  : > "${pr}/gh.log"
}
# _pr <fresh row> [open pr]: runs the PR tool in the clone with <fresh row> as the regenerated list.
_pr() {
  printf '%s\n' "$1" > "${pr}/fresh.txt"
  (cd "${pr}/hub" && PATH="${pr}/bin:${PATH}" GH_LOG="${pr}/gh.log" GH_OPEN_PR="${2:-}" GH_TOKEN="${PR_TOKEN-t}" \
    GH_SCOPES="${PR_SCOPES-repo, write:packages}" GH_REFUSE="${PR_REFUSE-}" \
    "${PY}" "${REPO_ROOT}/linux/scripts/consumer_doc_links_pr.py" --fresh "${pr}/fresh.txt" --repo o/r --run-url RUN 2>&1)
}
_branch_list() { git -C "${pr}/origin.git" show "bot/consumer-doc-links:${LIST}" 2>/dev/null; }
LIST=docs/scripts/consumer-doc-links.txt

# _pr_ok <recorded row or -> <fresh row> [open pr]: a fresh clone unless "-", then one run that must exit 0.
_pr_ok() {
  [ "$1" = - ] || _pr_repo "$1"
  out="$(_pr "$2" "${3:-}")"
  t_assert_eq "0" "$?" "${out}"
}
_gh_log() { cat "${pr}/gh.log"; }

t_case "a stale list opens a pull request from the fixed branch against develop"
_pr_ok "${D}guide.md | Alpha" "${D}guide.md | Alpha, Beta"
t_assert_contains "$(_branch_list)" "${D}guide.md | Alpha, Beta"
t_assert_contains "$(_gh_log)" "pr create --repo o/r --base develop --head bot/consumer-doc-links"
t_assert_eq "${D}guide.md | Alpha" "$(git -C "${pr}/origin.git" show "develop:${LIST}")" "develop changes only through the pull request"

t_case "a rerun force-pushes the fixed branch and updates the open pull request"
_pr_ok - "${D}guide.md | Beta" 7
t_assert_eq "${D}guide.md | Beta" "$(_branch_list)"
t_assert_contains "$(_gh_log)" "pr edit 7 --repo o/r"
t_assert_eq "1" "$(grep -c 'pr create' "${pr}/gh.log")" "one pull request, never a second"

t_case "a current list closes the open pull request and pushes nothing"
_pr_ok "${D}guide.md | Alpha" "${D}guide.md | Alpha" 7
t_assert_contains "$(_gh_log)" "pr close 7 --repo o/r --delete-branch"
t_assert_eq "" "$(_branch_list)"

t_case "a current list with no pull request open changes nothing"
_pr_ok "${D}guide.md | Alpha" "${D}guide.md | Alpha"
t_assert_contains "${out}" "is current"
t_assert_eq "2" "$(wc -l < "${pr}/gh.log" | tr -d ' ')" "only the scope check and the lookup run"

# _pr_refused <env assignment> <expected message>: one run on a stale list that must exit 1 naming <message>, pushing nothing.
_pr_refused() {
  _pr_repo "${D}guide.md | Alpha"
  out="$(export "${1?}"; _pr "${D}guide.md | Beta")"
  t_assert_eq "1" "$?" "${out}"
  t_assert_contains "${out}" "$2"
}

t_case "without the owner's token the tool fails before it pushes"
PR_TOKEN='' _pr_refused PR_SCOPES=repo "GHCR_TOKEN is not set"
t_assert_eq "" "$(_branch_list)"

t_case "a classic token without the repo or public_repo scope fails naming GHCR_TOKEN before it pushes"
_pr_refused 'PR_SCOPES=read:packages, write:packages' "GHCR_TOKEN lacks the public_repo or repo scope"
t_assert_contains "${out}" "it has: read:packages, write:packages"
t_assert_eq "" "$(_branch_list)"
t_assert_eq "0" "$(grep -c '^pr ' "${pr}/gh.log")" "no pull request call before the scopes pass"

t_case "a token that cannot read its own user fails naming GHCR_TOKEN"
_pr_refused 'PR_REFUSE=api --include' "GHCR_TOKEN cannot read its own user"
t_assert_eq "" "$(_branch_list)"

t_case "a refused pull request call fails naming GHCR_TOKEN and pull-requests: write"
_pr_refused 'PR_REFUSE=pr create' "check that GHCR_TOKEN has pull-requests: write on the hub"
t_assert_contains "${out}" "Resource not accessible"

t_case "a classic token with public_repo alone may open the pull request on the public hub"
_pr_repo "${D}guide.md | Alpha"
out="$(PR_SCOPES='public_repo, write:packages' _pr "${D}guide.md | Beta")"
t_assert_eq "0" "$?" "${out}"
t_assert_contains "$(_gh_log)" "pr create --repo o/r"

t_case "a fine-grained token refused the push fails naming GHCR_TOKEN and contents: write"
_pr_repo "${D}guide.md | Alpha"
git -C "${pr}/hub" remote set-url origin "${pr}/no-such-origin.git"
out="$(PR_SCOPES=fine-grained _pr "${D}guide.md | Beta")"
t_assert_eq "1" "$?" "${out}"
t_assert_contains "${out}" "check that GHCR_TOKEN has contents: write on the hub"

t_summary
