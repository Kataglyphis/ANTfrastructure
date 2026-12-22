#!/usr/bin/env bash
# repo_settings.py over replayed API answers whose drift is known in advance; offline, nothing is written.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SCRIPT="$(cd "${TESTS_DIR}/.." && pwd)/repo_settings.py"
PY="${PREFLIGHT_PYTHON:-python3}"

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT

# One clean family repository Fam, as the API would describe it.
cat > "${_work}/fam.py" <<'PY'
import json

base = "/repos/Kataglyphis/Fam"
on = {"status": "enabled"}
rules = [{"type": "deletion"}, {"type": "non_fast_forward"}]
standard = {
    "enforcement": "active",
    "bypass_actors": [],
    "conditions": {"ref_name": {"include": ["~DEFAULT_BRANCH", "refs/heads/main"], "exclude": []}},
    "rules": rules,
}
a = {
    "/users/Kataglyphis/repos?type=owner&per_page=100": [
        {"name": "Fam", "fork": False, "archived": False, "default_branch": "develop"}],
    base: {"security_and_analysis": {"secret_scanning": on, "secret_scanning_push_protection": on}},
    base + "/private-vulnerability-reporting": {"enabled": True},
    base + "/vulnerability-alerts": {},
    base + "/actions/permissions/workflow": {
        "default_workflow_permissions": "read", "can_approve_pull_request_reviews": False},
    base + "/code-scanning/default-setup": {"state": "not-configured"},
    base + "/contents/.github/workflows/codeql.yml": {"name": "codeql.yml"},
    base + "/rulesets": [{"id": 7, "name": "standard", "target": "branch"}],
    base + "/rulesets/7": standard,
}
gone = {"http_errors": [404], "answer": None}


def write(path):
    with open(path, "w", encoding="utf-8") as handle:
        json.dump(a, handle)
PY

# _replay <python>: Fam edited by the given statements; prints the replay file's path.
_replay() {
  "${PY}" -c "import sys; sys.path.insert(0, sys.argv[1]); from fam import *; $1; write(sys.argv[2])" \
    "${_work}" "${_work}/replay.json" || return 1
  printf '%s' "${_work}/replay.json"
}

# _run <edit> [args...]: sets out and rc.
_run() {
  local edit="$1"
  shift
  out="$("${PY}" "${SCRIPT}" --replay "$(_replay "${edit}")" "$@" 2>&1)"
  rc=$?
}

# _hits <needle>: how many lines of the last output hold it.
_hits() { grep -cF -- "$1" <<<"${out}"; }

t_case "a repository with every shared setting differs in nothing"
_run "pass"
t_assert_eq 0 "${rc}" "output was: ${out}"
t_assert_eq "checked: 1 repositories; 0 settings differ" "${out}"

t_case "closed private reporting is reported without a write, and set with --apply"
_edit='a[base + "/private-vulnerability-reporting"] = {"enabled": False}'
_run "${_edit}"
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "Fam: private vulnerability reporting is off"
t_assert_eq 0 "$(_hits "dry-run: ")" "a check writes nothing"
_run "${_edit}" --apply
t_assert_eq 0 "${rc}" "an applied drift is not a failure; output was: ${out}"
t_assert_contains "${out}" "dry-run: PUT /repos/Kataglyphis/Fam/private-vulnerability-reporting null"

t_case "Dependabot alerts answer 404 when off"
_run 'a[base + "/vulnerability-alerts"] = gone' --apply
t_assert_contains "${out}" "Fam: Dependabot alerts are off"
t_assert_contains "${out}" "dry-run: PUT /repos/Kataglyphis/Fam/vulnerability-alerts null"

t_case "only the scanner that is off is switched on"
_run 'a[base]["security_and_analysis"]["secret_scanning_push_protection"] = {"status": "disabled"}' --apply
t_assert_contains "${out}" "Fam: off: secret_scanning_push_protection"
t_assert_contains "${out}" '{"security_and_analysis": {"secret_scanning_push_protection": {"status": "enabled"}}}'
t_assert_eq 0 "$(_hits '"secret_scanning": ')" "an enabled scanner is left alone"

t_case "a write token, or one that may approve pull requests, becomes read-only"
for _edit in 'a[base + "/actions/permissions/workflow"]["default_workflow_permissions"] = "write"' \
  'a[base + "/actions/permissions/workflow"]["can_approve_pull_request_reviews"] = True'; do
  _run "${_edit}" --apply
  t_assert_contains "${out}" "Fam: the default workflow token is not read-only"
  t_assert_contains "${out}" '{"can_approve_pull_request_reviews": false, "default_workflow_permissions": "read"}'
done

t_case "CodeQL default setup beside codeql.yml is switched off"
_edit='a[base + "/code-scanning/default-setup"] = {"state": "configured"}'
_run "${_edit}" --apply
t_assert_contains "${out}" "Fam: CodeQL default setup is on beside codeql.yml"
t_assert_contains "${out}" 'PATCH /repos/Kataglyphis/Fam/code-scanning/default-setup {"state": "not-configured"}'

t_case "without codeql.yml the default setup is the only scan, and stays"
_run "${_edit}; a[base + '/contents/.github/workflows/codeql.yml'] = gone" --apply
t_assert_eq "checked: 1 repositories; 0 settings differ" "${out}"

t_case "a repository without the ruleset gets it for both branches"
_run 'a[base + "/rulesets"] = []' --apply
t_assert_contains "${out}" "Fam: no 'standard' ruleset"
t_assert_contains "${out}" "dry-run: POST /repos/Kataglyphis/Fam/rulesets "
t_assert_contains "${out}" '"include": ["~DEFAULT_BRANCH", "refs/heads/main"]'
t_assert_contains "${out}" '"rules": [{"type": "deletion"}, {"type": "non_fast_forward"}]'

t_case "an unprotected main is added, and what the ruleset already holds stays"
_run 'standard["conditions"]["ref_name"]["include"] = ["~DEFAULT_BRANCH"]; rules.append({"type": "copilot_code_review"}); standard["bypass_actors"] = [{"actor_id": 5}]' --apply
t_assert_contains "${out}" "dry-run: PUT /repos/Kataglyphis/Fam/rulesets/7 "
t_assert_contains "${out}" '"include": ["~DEFAULT_BRANCH", "refs/heads/main"]'
t_assert_contains "${out}" '{"type": "copilot_code_review"}'
t_assert_contains "${out}" '"bypass_actors": [{"actor_id": 5}]'

t_case "a disabled or incomplete ruleset is not protection"
for _edit in 'standard["enforcement"] = "disabled"' 'del rules[0]'; do
  _run "${_edit}"
  t_assert_eq 1 "${rc}" "undetected: ${_edit}; output was: ${out}"
done

t_case "a ruleset over every branch needs no ref of its own"
_run 'standard["conditions"]["ref_name"]["include"] = ["~ALL"]'
t_assert_eq 0 "${rc}" "output was: ${out}"

t_case "a refused read fails the run and the other checks still run"
_run 'a[base + "/private-vulnerability-reporting"] = {"http_errors": [403]}; a[base + "/rulesets"] = []'
t_assert_eq 2 "${rc}" "output was: ${out}"
t_assert_contains "${out}" "FAILED: Fam: reporting: HTTP Error 403"
t_assert_contains "${out}" "Fam: no 'standard' ruleset"

t_case "--repo checks the named repository without listing the family"
_run 'del a["/users/Kataglyphis/repos?type=owner&per_page=100"]' --repo Fam
t_assert_eq 0 "${rc}" "output was: ${out}"

t_case "an empty family is a failure, not a clean run"
_run 'a["/users/Kataglyphis/repos?type=owner&per_page=100"] = []'
t_assert_eq 2 "${rc}" "a token that sees nothing must not read as a green family"

t_case "without a token there is nothing to read"
out="$(env -u GH_TOKEN -u GITHUB_TOKEN "${PY}" "${SCRIPT}" 2>&1)"
rc=$?
t_assert_eq 2 "${rc}"
t_assert_contains "${out}" "set GH_TOKEN"

t_summary
