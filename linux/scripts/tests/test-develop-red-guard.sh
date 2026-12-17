#!/usr/bin/env bash
# develop_red_guard.py over replayed hub issues: who may push to a red develop; offline, nothing is asked of GitHub.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SCRIPT="$(cd "${TESTS_DIR}/.." && pwd)/develop_red_guard.py"
PY="${PREFLIGHT_PYTHON:-python3}"
PAGE='/repos/Kataglyphis/ANTfrastructure/issues?labels=develop-red&state=open&per_page=100&page=1'
URL=https://github.com/Kataglyphis/Fam.git

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT
unset KATAGLYPHIS_DEVELOP_RED_ACK

# _issue <number> <repo>: one open issue as the watch writes it.
_issue() {
  printf '{"number": %s, "title": "develop is red: %s · Lane", "state": "open", "body": "red\\n<!-- develop-red {\\"repo\\": \\"%s\\", \\"workflow_id\\": 7} -->"}' "$1" "$2" "$2"
}
# _replay <json answer>: the one page of open issues the guard reads.
_replay() { printf '{"%s": %s}\n' "${PAGE}" "$1" > "${_work}/replay.json"; }
_guard() { "${PY}" "${SCRIPT}" --replay "${_work}/replay.json" "$@" 2>&1; echo "rc=$?"; }

_replay "[$(_issue 831 Fam), $(_issue 900 Other), {\"number\": 5, \"title\": \"pr\", \"state\": \"open\", \"pull_request\": {}, \"body\": \"<!-- develop-red {\\\"repo\\\": \\\"Fam\\\"} -->\"}, {\"number\": 6, \"title\": \"hand\", \"state\": \"open\", \"body\": \"no mark\"}]"

t_case "a push to develop of a red repository is refused, and the refusal names the issue and the way out"
out="$(_guard --remote-url "${URL}" --ref refs/heads/develop)"
t_assert_contains "${out}" "rc=1"
t_assert_contains "${out}" "open #831: develop is red: Fam · Lane"
t_assert_contains "${out}" "KATAGLYPHIS_DEVELOP_RED_ACK=831 git push"

t_case "only the watch's issues for THIS repository count: another repo, a pull request and an unmarked issue do not"
t_assert_eq "0" "$(grep -c -e '#900' -e '#5:' -e '#6:' <<< "${out}")"

t_case "main is guarded like develop"
t_assert_contains "$(_guard --remote-url "${URL}" --ref refs/heads/main)" "rc=1"

t_case "an acknowledgement that names every open issue lets the push through, loudly"
out="$(KATAGLYPHIS_DEVELOP_RED_ACK='#831' _guard --remote-url "${URL}" --ref refs/heads/develop)"
t_assert_contains "${out}" "rc=0"
t_assert_contains "${out}" "acknowledged by KATAGLYPHIS_DEVELOP_RED_ACK for #831"

t_case "an acknowledgement that misses an open issue is still refused"
_replay "[$(_issue 831 Fam), $(_issue 832 Fam)]"
out="$(KATAGLYPHIS_DEVELOP_RED_ACK=831 _guard --remote-url "${URL}" --ref refs/heads/develop)"
t_assert_contains "${out}" "rc=1"
t_assert_contains "${out}" "KATAGLYPHIS_DEVELOP_RED_ACK=832 git push"
t_assert_contains "$(KATAGLYPHIS_DEVELOP_RED_ACK='831, 832' _guard --remote-url "${URL}" --ref refs/heads/develop)" "rc=0"
out="$(KATAGLYPHIS_DEVELOP_RED_ACK='831 832 all' _guard --remote-url "${URL}" --ref refs/heads/develop)"
t_assert_contains "${out}" "rc=1" "a word that is no issue number is a typo, not an acknowledgement"
t_assert_contains "${out}" "takes issue numbers like 831,815, got 'all'"

t_case "a feature branch is told develop is red, but goes on"
out="$(_guard --remote-url "${URL}" --ref refs/heads/feat)"
t_assert_contains "${out}" "rc=0"
t_assert_contains "${out}" "open #831"

t_case "a green repository passes, in the ssh URL form too"
_replay "[$(_issue 900 Other)]"
t_assert_contains "$(_guard --remote-url git@github.com:Kataglyphis/Fam.git --ref refs/heads/develop)" "no open develop-red issue for Fam"
t_assert_contains "$(_guard --remote-url git@github.com:Kataglyphis/Fam.git --ref refs/heads/develop)" "rc=0"

t_case "a remote outside the family is not asked about at all"
printf '{}\n' > "${_work}/replay.json"
out="$(_guard --remote-url /tmp/fixture.git --ref refs/heads/develop)"
t_assert_contains "${out}" "rc=0" "an empty replay fails any GET, so rc=0 proves none was made"
t_assert_contains "${out}" "nothing to ask"
t_assert_contains "$(_guard --remote-url https://github.com/someone/Fam.git --ref refs/heads/develop)" "nothing to ask"

t_case "when the hub cannot be asked, develop is refused and a feature branch goes on"
printf '{"%s": {"http_errors": [502, 502, 502, 502, 502], "answer": []}}\n' "${PAGE}" > "${_work}/replay.json"
out="$(_guard --remote-url "${URL}" --ref refs/heads/develop)"
t_assert_contains "${out}" "rc=1"
t_assert_contains "${out}" "could not be read"
printf '{"%s": {"http_errors": [502, 502, 502, 502, 502], "answer": []}}\n' "${PAGE}" > "${_work}/replay.json"
t_assert_contains "$(_guard --remote-url "${URL}" --ref refs/heads/feat)" "rc=0"

t_summary
