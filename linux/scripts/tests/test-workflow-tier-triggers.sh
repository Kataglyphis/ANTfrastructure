#!/usr/bin/env bash
# The push-scope and concurrency workflow conventions; not covered: whether a branch filter or a group is the right one.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/workflow-conventions-fixture.sh"
CONV="${TESTS_DIR}/../verify_workflow_conventions.py"
_PY="${PREFLIGHT_PYTHON:-python3}"
unset WORKFLOW_CONVENTIONS_GATE

GROUP='concurrency:
  group: ci-${{ github.ref }}-${{ github.workflow }}
  cancel-in-progress: true'
JOB='  build:
    runs-on: ubuntu-26.04
    timeout-minutes: 5
    steps:
      - run: echo hi'

# _tree <on: block> [top-level block] [jobs body]
_tree() {
  wc_tree OxidANT "$(printf 'name: ci\n%s\npermissions:\n  contents: read\n%s\njobs:\n%s' "$1" "${2:-}" "${3:-${JOB}}")"
}

# _findings <check> <tree>: that check's findings as `<line> <detail>`.
_findings() { wc_findings "$1" "$2" | cut -f1,2 | tr '\t' ' '; }

t_case "an unfiltered push is a push-scope finding in every spelling"
for on in 'on: push' 'on: [push, pull_request]'; do
  t_assert_eq "2 push" "$(_findings push-scope "$(_tree "${on}" "${GROUP}")")" "${on}"
done
for on in $'on:\n  push:' $'on:\n  push:\n    paths: [src/**]'; do
  t_assert_eq "3 push" "$(_findings push-scope "$(_tree "${on}" "${GROUP}")")" "${on}"
done

t_case "a push restricted to branches or tags, or no push at all, passes push-scope"
for on in $'on:\n  push:\n    branches: [main, develop]' $'on:\n  push:\n    branches-ignore: [wip/**]' \
    $'on:\n  push:\n    tags: [v*]' $'on:\n  push:\n    tags-ignore: [nightly*]' $'on:\n  pull_request:\n  workflow_dispatch:'; do
  t_assert_eq "" "$(_findings push-scope "$(_tree "${on}" "${GROUP}")")" "${on}"
done

PUSH=$'on:\n  push:\n    branches: [main, develop]'
PR=$'on:\n  pull_request:\n    branches: [main, develop]'

t_case "a push or pull_request workflow with no concurrency block is a finding"
t_assert_eq "2 -" "$(_findings concurrency "$(_tree "${PUSH}")")" "push without a group"
t_assert_eq "2 -" "$(_findings concurrency "$(_tree "${PR}")")" "pull_request without a group"
t_assert_eq "2 -" "$(_findings concurrency "$(_tree 'on: [pull_request, workflow_call]')")" "a flow sequence"

t_case "a top-level group, or one on every job, passes concurrency"
t_assert_eq "" "$(_findings concurrency "$(_tree "${PUSH}" "${GROUP}")")" "top-level group"
EVERY="${JOB}"$'\n    concurrency: build-${{ github.ref }}'
t_assert_eq "" "$(_findings concurrency "$(_tree "${PR}" '' "${EVERY}")")" "every job carries a group"

t_case "one job without its own group is still a finding"
ONE="${EVERY}"$'\n  test:\n    runs-on: ubuntu-26.04\n    timeout-minutes: 5\n    steps:\n      - run: echo hi'
t_assert_eq "2 -" "$(_findings concurrency "$(_tree "${PR}" '' "${ONE}")")" "the test job queues unbounded"

t_case "workflow_call-, schedule- and dispatch-only workflows are exempt from concurrency"
for on in 'on: workflow_call' $'on:\n  schedule:\n    - cron: "7 1 * * *"' 'on: workflow_dispatch' \
    $'on:\n  workflow_call:\n  workflow_dispatch:'; do
  t_assert_eq "" "$(_findings concurrency "$(_tree "${on}")")" "${on}"
done

PINS='  pins:
    uses: Kataglyphis/ANTfrastructure/.github/workflows/submodule-pins.yml@develop'
KEEPS=$'concurrency:\n  group: pins\n  cancel-in-progress: ${{ github.ref != format(\'refs/heads/{0}\', github.event.repository.default_branch) }}'

# _pins <on: block> [top-level block] [more job lines]: the concurrency findings of a submodule-pins caller.
_pins() { _findings concurrency "$(_tree "$1" "${2:-}" "${PINS}${3:-}")"; }

t_case "a submodule-pins caller that cancels its run on develop is a finding, at the top or on the job"
t_assert_eq "9 cancel-in-progress" "$(_pins "${PUSH}" "${GROUP}")" "top-level"
t_assert_eq "13 cancel-in-progress" \
  "$(_pins "${PUSH}" '' $'\n    concurrency:\n      group: pins\n      cancel-in-progress: true')" "on the job"

t_case "a caller that keeps develop's run, never cancels, or runs on pull requests alone passes"
t_assert_eq "" "$(_pins "${PUSH}" "${KEEPS}")" "the family's form"
t_assert_eq "" "$(_pins "${PUSH}" "${GROUP/true/false}")" "false"
t_assert_eq "" "$(_pins "${PR}" "${GROUP}")" "no run on develop to cancel"

t_case "a composite action has no triggers, so neither check grades it"
d="$(_tree "${PUSH}" "${GROUP}")"
mkdir -p "${d}/.github/actions/probe"
printf 'name: probe\non: push\nruns:\n  using: composite\n  steps:\n    - run: echo hi\n      shell: bash\n' \
  > "${d}/.github/actions/probe/action.yml"
t_assert_eq "" "$(_findings push-scope "${d}")$(_findings concurrency "${d}")"

t_case "both checks FAIL with no knob, and disarming the ramp does not disarm them"
d="$(_tree 'on: push')"
t_assert_eq "1" "$(t_rc env WORKFLOW_CONVENTIONS_GATE=0 "${_PY}" "${CONV}" "${d}")"
_out="$(t_out env WORKFLOW_CONVENTIONS_GATE=0 "${_PY}" "${CONV}" "${d}")"
t_assert_contains "${_out}" "FAIL: .github/workflows/ci.yml:2 [push-scope]"
t_assert_contains "${_out}" "FAIL: .github/workflows/ci.yml:2 [concurrency]"
t_assert_contains "$(t_out "${_PY}" "${CONV}" "$(_tree "${PUSH}" "${GROUP}" "${PINS}")")" \
  "FAIL: .github/workflows/ci.yml:9 [concurrency]" "the pins finding fails the gate too"
clean="$(_tree "${PUSH}" "${GROUP}")"
t_assert_eq "0" "$(t_rc "${_PY}" "${CONV}" "${clean}")" "a tier-1 workflow is green, or the red above proves only breakage"

t_summary
