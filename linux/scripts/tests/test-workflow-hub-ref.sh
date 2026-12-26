#!/usr/bin/env bash
# The hub-ref workflow convention: a hub action or reusable workflow is called at develop or by a path into the submodule.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/workflow-conventions-fixture.sh"
CONV="${TESTS_DIR}/../verify_workflow_conventions.py"
_PY="${PREFLIGHT_PYTHON:-python3}"
SHA40=3d3c42e5aac5ba805825da76410c181273ba90b1
HUB=Kataglyphis/ANTfrastructure/.github
unset WORKFLOW_CONVENTIONS_GATE

_step() {
  printf 'name: ci\non: workflow_dispatch\npermissions:\n  contents: read\njobs:\n  build:\n'
  printf '    runs-on: ubuntu-24.04\n    timeout-minutes: 5\n    steps:\n      - uses: %s\n' "$1"
}

_checkout() {
  _step "${2:-actions/checkout@${SHA40}}"
  printf '        with:\n          repository: %s\n' "$1"
  [ -z "${3:-}" ] || printf '          ref: %s\n' "$3"
}

_call() {
  printf 'name: ci\non: workflow_dispatch\npermissions:\n  contents: read\njobs:\n  call:\n    uses: %s\n' "$1"
}

_conv() { "${_PY}" "${CONV}" "$1"; }

t_case "a hub action at any other ref FAILS with no knob"
for ref in "${SHA40}" main v1.0.0 refs/heads/develop develop-old; do
  tree="$(wc_tree OxidANT "$(_step "${HUB}/actions/stage-gpu-artifact@${ref}")")"
  t_assert_eq "1" "$(t_rc _conv "${tree}")" "@${ref} is not develop"
  t_assert_contains "$(t_out _conv "${tree}")" \
    "FAIL: .github/workflows/ci.yml:10 [hub-ref] \`uses: ${HUB}/actions/stage-gpu-artifact@${ref}\` does not call the hub at develop"
done

t_case "GitHub reads the owner and the repository without case, so another spelling is no way around"
for ref in kataglyphis/antfrastructure/.github/actions/x@main KATAGLYPHIS/ANTfrastructure/.github/actions/x; do
  t_assert_eq "1" "$(t_rc _conv "$(wc_tree OxidANT "$(_step "${ref}")")")" "${ref} is a hub ref"
done

t_case "a reusable workflow of the hub is held to the same ref"
tree="$(wc_tree OxidANT "$(_call "${HUB}/workflows/lint-gates.yml@main")")"
t_assert_eq "1" "$(t_rc _conv "${tree}")"
t_assert_contains "$(t_out _conv "${tree}")" "ci.yml:7 [hub-ref]"

t_case "develop and a path into the submodule pass"
for ref in "${HUB}/actions/stage-gpu-artifact@develop" ./third_party/ANTfrastructure/.github/actions/stage-gpu-artifact; do
  t_assert_eq "0" "$(t_rc _conv "$(wc_tree OmniAccelerANT "$(_step "${ref}")")")" "${ref} is allowed"
done
t_assert_eq "0" "$(t_rc _conv "$(wc_tree OmniAccelerANT "$(_call "${HUB}/workflows/lint-gates.yml@develop")")")"

t_case "a composite action is graded too"
composite="$(wc_tree ANTfrastructure "$(_step ./.github/actions/probe)")"
mkdir -p "${composite}/.github/actions/probe"
printf 'name: probe\nruns:\n  using: composite\n  steps:\n    - uses: %s\n' "${HUB}/actions/run-in-linux-container@main" \
  > "${composite}/.github/actions/probe/action.yml"
t_assert_eq "1" "$(t_rc _conv "${composite}")"
t_assert_contains "$(t_out _conv "${composite}")" ".github/actions/probe/action.yml:5 [hub-ref]"

t_case "a composite action in a deeper folder is graded too"
mkdir -p "${composite}/.github/actions/group/deep"
printf 'name: probe\nruns:\n  using: composite\n  steps: []\n' > "${composite}/.github/actions/probe/action.yml"
printf 'name: deep\nruns:\n  using: composite\n  steps:\n    - uses: %s\n' "${HUB}/actions/run-in-linux-container@main" \
  > "${composite}/.github/actions/group/deep/action.yml"
t_assert_contains "$(t_out _conv "${composite}")" ".github/actions/group/deep/action.yml:5 [hub-ref]"

t_case "a checkout of the hub at main, at a commit or without a ref FAILS as well"
for ref in main "${SHA40}" v1.0.0 ''; do
  tree="$(wc_tree OxidANT "$(_checkout kataglyphis/ANTfrastructure '' "${ref}")")"
  t_assert_eq "1" "$(t_rc _conv "${tree}")" "a checkout at '${ref}'"
  t_assert_contains "$(t_out _conv "${tree}")" "[hub-ref] a checkout of the hub at ${ref:-its default branch} misses every later fix"
done

t_case "a checkout at develop, at what an expression says, or of another repository passes"
for ref in develop refs/heads/develop '${{ github.sha }}'; do
  t_assert_eq "" "$(wc_findings hub-ref "$(wc_tree OxidANT "$(_checkout Kataglyphis/ANTfrastructure '' "${ref}")")")" "a checkout at ${ref}"
done
t_assert_eq "" "$(wc_findings hub-ref "$(wc_tree OxidANT "$(_checkout Kataglyphis/ANTfrastructure-notes '' main)")")" "another repository"
t_assert_eq "" "$(wc_findings hub-ref "$(wc_tree OxidANT "$(_checkout Kataglyphis/ANTfrastructure "peter-evans/repository-dispatch@${SHA40}")")")" \
  "another action reads something else in repository"

t_case "one ref gets one verdict: sha-pin leaves the hub's to hub-ref, and hub-ref leaves the rest to sha-pin"
printf 'name: probe\nruns:\n  using: composite\n  steps:\n    - uses: %s\n' "${HUB}/actions/run-in-linux-container@main" \
  > "${composite}/.github/actions/probe/action.yml"
t_assert_eq "" "$(wc_findings sha-pin "${composite}")" "the hub ref is not graded twice"
other="$(wc_tree OxidANT "$(_step "Kataglyphis/ANTfrastructure-notes/.github/actions/x@main")")"
t_assert_eq "" "$(wc_findings hub-ref "${other}")" "another repository with the same beginning is not the hub"
t_assert_contains "$(wc_findings sha-pin "${other}")" "is not pinned to a 40-hex commit SHA"

t_summary
