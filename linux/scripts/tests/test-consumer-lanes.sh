#!/usr/bin/env bash
# verify_consumer_lanes.py over fixture repos and a fixture hub, and its run-lint-gates.sh half; -k <section> picks cases. See docs/code-quality-tooling.md#consumer-lanes-consumer-lanes
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: .github/workflows/*.yml
SCRIPTS="$(cd "${TESTS_DIR}/.." && pwd)"
GATE="${SCRIPTS}/verify_consumer_lanes.py"
PY="${PREFLIGHT_PYTHON:-python3}"
_work="$(t_mktemp -d)"
PUSH_PR=$'on:\n  push:\n    branches: [main, develop]\n  pull_request:'

# _repo: a git root that calls the two lanes every repository needs, on push and pull_request.
_repo() {
  local d; d="$(mktemp -d "${_work}/repo.XXXXXX")"
  git -C "${d}" init -q
  _lane "${d}" lint-gates
  _lane "${d}" code-quality-report
  printf '%s' "${d}"
}

# _add <repo> <file> [text]: a tracked file.
_add() {
  local file="$1/$2"
  mkdir -p "${file%/*}"
  printf '%s\n' "${3:-x}" > "${file}"
  git -C "$1" add -f -- "$2"
}

# _lane <repo> <lane> [on-text] [workflow file] [job if]: a workflow whose job calls that hub lane.
_lane() {
  local file="${4:-$2.yml}" cond=""
  [ -z "${5:-}" ] || cond=$'\n    if: '"$5"
  _add "$1" ".github/workflows/${file}" \
    "name: x
${3:-${PUSH_PR}}
jobs:
  call:${cond}
    uses: Kataglyphis/ANTfrastructure/.github/workflows/$2.yml@develop"
}

_grade() { "${PY}" "${GATE}" --root "$@"; }

_section_rule() {
  local d
  t_case "lint-gates and code-quality-report alone pass a tree that needs nothing else"
  d="$(_repo)"
  t_assert_rc 0 _grade "${d}"
  t_assert_contains "$(_grade "${d}")" "calls every quality lane it needs"

  t_case "lint-gates and code-quality-report are always required, named"
  git -C "${d}" rm -q --cached .github/workflows/lint-gates.yml
  t_assert_rc 1 _grade "${d}"
  t_assert_contains "$(_grade "${d}" 2>&1)" "lint-gates: required (every repository)"
  d="$(_repo)"
  git -C "${d}" rm -q --cached .github/workflows/code-quality-report.yml
  t_assert_contains "$(_grade "${d}" 2>&1)" "code-quality-report: required (every repository)"

  t_case "a tracked .gitmodules needs submodule-pins"
  d="$(_repo)"
  _add "${d}" .gitmodules
  t_assert_rc 1 _grade "${d}"
  t_assert_contains "$(_grade "${d}" 2>&1)" "submodule-pins: required (.gitmodules is tracked)"
  _lane "${d}" submodule-pins
  t_assert_rc 0 _grade "${d}"

  t_case "each lockfile security-audit.sh scans needs security-audit; another lock does not"
  for lock in uv.lock sub/Cargo.lock pubspec.lock web/package-lock.json; do
    d="$(_repo)"
    _add "${d}" "${lock}"
    t_assert_rc 1 _grade "${d}"
    t_assert_contains "$(_grade "${d}" 2>&1)" "security-audit: required ($(basename "${lock}") is tracked)"
    _lane "${d}" security-audit
    t_assert_rc 0 _grade "${d}"
  done
  d="$(_repo)"
  _add "${d}" poetry.lock
  _add "${d}" third_party/dep/uv.lock
  t_assert_rc 0 _grade "${d}"

  t_case "tracked Python needs python-static; an untracked file does not"
  d="$(_repo)"
  printf 'x\n' > "${d}/loose.py"
  t_assert_rc 0 _grade "${d}"
  _add "${d}" tools/a.py
  t_assert_rc 1 _grade "${d}"
  t_assert_contains "$(_grade "${d}" 2>&1)" "python-static: required (*.py is tracked)"
  _lane "${d}" python-static
  t_assert_rc 0 _grade "${d}"

  t_case "a tracked .ps1 or .psm1 needs powershell-quality, and the caller names its folder"
  for ps in scripts/a.ps1 scripts/m.psm1; do
    d="$(_repo)"
    _add "${d}" "${ps}"
    t_assert_rc 1 _grade "${d}"
    t_assert_contains "$(_grade "${d}" 2>&1)" "powershell-quality: required (${ps} is tracked)"
    t_assert_contains "$(_grade "${d}" 2>&1)" "lint-path: scripts"
    _lane "${d}" powershell-quality
    t_assert_rc 0 _grade "${d}"
  done

  t_case "a tracked recipe list needs mutation-gates, and the caller names each manifest"
  d="$(_repo)"
  _add "${d}" scripts/tests/a-mutations.json '[]'
  _add "${d}" docs/scripts/mutations.json '[]'
  t_assert_rc 1 _grade "${d}"
  t_assert_contains "$(_grade "${d}" 2>&1)" "mutation-gates: required (docs/scripts/mutations.json is tracked)"
  t_assert_contains "$(_grade "${d}" 2>&1)" "manifest: scripts/tests/a-mutations.json"
  _lane "${d}" mutation-gates
  t_assert_rc 0 _grade "${d}"

}

_section_call() {
  local d
  t_case "the snippet checks the hub out when the repo has no hub submodule, and not when it has one"
  d="$(_repo)"
  _add "${d}" a.py
  t_assert_contains "$(_grade "${d}" 2>&1)" "hub-checkout: true"
  _add "${d}" .gitmodules $'[submodule "hub"]\n\tpath = third_party/ANTfrastructure'
  _lane "${d}" submodule-pins
  t_assert_eq 0 "$(_grade "${d}" 2>&1 | grep -c hub-checkout)" "no hub-checkout beside a hub submodule"

  t_case "a call to another hub workflow, or a disabled job, is no lane"
  d="$(_repo)"
  _add "${d}" a.py
  _lane "${d}" python-ci-linux
  _lane "${d}" python-static "${PUSH_PR}" off.yml false
  t_assert_rc 1 _grade "${d}"

  t_case "a workflow the parser cannot read fails when it calls a lane"
  d="$(_repo)"
  _add "${d}" .github/workflows/odd.yml $'on: &a\n  push:\njobs:\n  x:\n    uses: Kataglyphis/ANTfrastructure/.github/workflows/lint-gates.yml@develop'
  t_assert_rc 1 _grade "${d}"
  t_assert_contains "$(_grade "${d}" 2>&1)" "odd.yml: cannot read a workflow that calls a lane"
}

_section_bundle() {
  local d input
  # _bundle <repo> <with line>...: the lint-gates caller with those inputs.
  _bundle() {
    local repo="$1"; shift
    _add "${repo}" .github/workflows/lint-gates.yml "${PUSH_PR}
jobs:
  lint:
    uses: Kataglyphis/ANTfrastructure/.github/workflows/lint-gates.yml@develop
    with:
$(printf '      %s\n' "submodules: 'true'" "$@")"
  }
  t_case "a lint-gates caller that sets a lane's input runs that lane"
  d="$(_repo)"
  _add "${d}" .gitmodules
  _add "${d}" uv.lock
  _add "${d}" tools/a.py
  _add "${d}" scripts/a.ps1
  _bundle "${d}" "python-static: strict" "security-audit: true" "powershell-path: scripts" "submodule-pins: true"
  t_assert_rc 0 _grade "${d}"
  _bundle "${d}" "python-static: report-only" "security-audit: true" "powershell-path: scripts" "submodule-pins: true"
  t_assert_rc 0 _grade "${d}"

  t_case "an input left out, off or set by an expression runs no lane, and the finding names the input"
  for input in "python-static: 'off'" "python-static: \${{ inputs.x }}" "security-audit: true"; do
    _bundle "${d}" "${input}" "powershell-path: scripts" "submodule-pins: true"
    t_assert_contains "$(_grade "${d}" 2>&1)" "python-static: required (*.py is tracked)" "${input}"
  done
  t_assert_contains "$(_grade "${d}" 2>&1)" "set \`python-static\` on the lint-gates caller"
  _bundle "${d}" "python-static: strict" "security-audit: false" "powershell-path: ''" "submodule-pins: false"
  for input in security-audit submodule-pins; do t_assert_contains "$(_grade "${d}" 2>&1)" "${input}: required"; done
  t_assert_contains "$(_grade "${d}" 2>&1)" "powershell-quality: required"

  t_case "the inputs of another lane's caller switch nothing on"
  d="$(_repo)"
  _add "${d}" a.py
  _add "${d}" .github/workflows/code-quality-report.yml "${PUSH_PR}
jobs:
  report:
    uses: Kataglyphis/ANTfrastructure/.github/workflows/code-quality-report.yml@develop
    with:
      python-static: strict"
  t_assert_rc 1 _grade "${d}"
}

_section_trigger() {
  local d form
  t_case "push and pull_request pass in the mapping, list and scalar-free forms"
  for form in "${PUSH_PR}" 'on: [push, pull_request, workflow_dispatch]' $'"on":\n  - push\n  - pull_request'; do
    d="$(_repo)"
    _add "${d}" a.py
    _lane "${d}" python-static "${form}"
    t_assert_rc 0 _grade "${d}"
  done

  t_case "a lane on workflow_dispatch only is a gap, named with its events"
  d="$(_repo)"
  _add "${d}" a.py
  _lane "${d}" python-static 'on: workflow_dispatch'
  t_assert_rc 1 _grade "${d}"
  t_assert_contains "$(_grade "${d}" 2>&1)" "python-static: called, but not on push and pull_request (python-static.yml runs on workflow_dispatch)"

  t_case "push without pull_request, and pull_request without push, are gaps"
  for form in 'on: push' 'on: [pull_request, schedule]'; do
    d="$(_repo)"
    _lane "${d}" lint-gates "${form}"
    t_assert_rc 1 _grade "${d}"
  done

  t_case "a local reusable workflow inherits its callers' events, through two levels"
  d="$(_repo)"
  _add "${d}" a.py
  _lane "${d}" python-static 'on: workflow_call' inner.yml
  _add "${d}" .github/workflows/mid.yml $'on: workflow_call\njobs:\n  m:\n    uses: ./.github/workflows/inner.yml'
  t_assert_rc 1 _grade "${d}"
  _add "${d}" .github/workflows/top.yml $'on: [push, pull_request]\njobs:\n  t:\n    uses: ./.github/workflows/mid.yml'
  t_assert_rc 0 _grade "${d}"

  t_case "a tier-2 lane called from a scheduled nightly.yml is wired; a tier-1 lane is not"
  d="$(_repo)"
  _add "${d}" docs/scripts/mutations.json '[]'
  _lane "${d}" mutation-gates 'on: [workflow_call, workflow_dispatch]'
  t_assert_rc 1 _grade "${d}"
  t_assert_contains "$(_grade "${d}" 2>&1)" "call it from a scheduled nightly.yml"
  _add "${d}" .github/workflows/nightly.yml $'on:\n  schedule:\n    - cron: "7 1 * * *"\njobs:\n  m:\n    uses: ./.github/workflows/mutation-gates.yml'
  t_assert_rc 0 _grade "${d}"
  _add "${d}" a.py
  _lane "${d}" python-static 'on: workflow_call'
  _add "${d}" .github/workflows/nightly.yml $'on:\n  schedule:\n    - cron: "7 1 * * *"\njobs:\n  m:\n    uses: ./.github/workflows/mutation-gates.yml\n  p:\n    uses: ./.github/workflows/python-static.yml'
  t_assert_rc 1 _grade "${d}"
  t_assert_contains "$(_grade "${d}" 2>&1)" "python-static: called, but not on push and pull_request"

  t_case "a nightly.yml without a schedule, or another scheduled file, does not wire a tier-2 lane"
  d="$(_repo)"
  _add "${d}" docs/scripts/mutations.json '[]'
  _lane "${d}" mutation-gates 'on: workflow_call'
  _add "${d}" .github/workflows/nightly.yml $'on: workflow_dispatch\njobs:\n  m:\n    uses: ./.github/workflows/mutation-gates.yml'
  t_assert_rc 1 _grade "${d}"
  _add "${d}" .github/workflows/weekly.yml $'on:\n  schedule:\n    - cron: "7 1 * * 0"\njobs:\n  m:\n    uses: ./.github/workflows/mutation-gates.yml'
  t_assert_rc 1 _grade "${d}"
}

# _refused <repo> <allow text> <needle>: that allow file fails the gate, saying the needle.
_refused() {
  printf '%s\n' "$2" > "$1/consumer-lanes.allow"
  t_assert_rc 1 _grade "$1"
  t_assert_contains "$(_grade "$1" 2>&1)" "$3"
}

_section_allow() {
  local py lone
  py="$(_repo)"
  _add "${py}" a.py
  lone="$(_repo)"
  t_case "without the allow file the gate is on; a reasoned row exempts its lane"
  t_assert_rc 1 _grade "${py}"
  printf '# why\npython-static | Ruff runs in this repo'"'"'s own lane\n' > "${py}/consumer-lanes.allow"
  t_assert_rc 0 _grade "${py}"

  t_case "each malformed row fails, named"
  _refused "${py}" $'python-static | a\npython-static | b' "consumer-lanes.allow:2: python-static is listed twice"
  _refused "${py}" python-static "python-static needs a reason"
  _refused "${py}" 'rust-lane | x' "'rust-lane' is no lane"

  t_case "two-way: a row for a lane the tree does not require, or one called now, fails"
  _refused "${lone}" 'mutation-gates | none yet' "consumer-lanes.allow lists mutation-gates, which this tree does not require"
  _lane "${py}" python-static
  _refused "${py}" 'python-static | gone' "consumer-lanes.allow lists python-static, which a workflow calls on push and pull_request now"
}

_section_hub() {
  local d
  t_case "in the hub a lane's own workflow on push and pull_request calls it"
  d="$(_repo)"
  _add "${d}" linux/scripts/verify_consumer_lanes.py
  _add "${d}" a.py
  _add "${d}" .github/workflows/python-static.yml $'on:\n  workflow_call:\n  workflow_dispatch:\njobs: {}'
  t_assert_rc 1 _grade "${d}"
  t_assert_contains "$(_grade "${d}" 2>&1)" "python-static: called, but not on push and pull_request (python-static.yml runs on workflow_call, workflow_dispatch)"
  _add "${d}" .github/workflows/python-static.yml $'on:\n  workflow_call:\n  push:\n  pull_request:\njobs: {}'
  t_assert_rc 0 _grade "${d}"

  t_case "in the hub a local call from a push workflow counts; in a consumer it does not"
  d="$(_repo)"
  _add "${d}" a.py
  _add "${d}" .github/workflows/python-static.yml $'on: workflow_call\njobs: {}'
  _add "${d}" .github/workflows/ci.yml $'on: [push, pull_request]\njobs:\n  s:\n    uses: ./.github/workflows/python-static.yml'
  t_assert_rc 1 _grade "${d}"
  _add "${d}" linux/scripts/verify_consumer_lanes.py
  t_assert_rc 0 _grade "${d}"

  t_case "the hub's own recipe lists need no mutation lane; one elsewhere does"
  d="$(_repo)"
  _add "${d}" linux/scripts/verify_consumer_lanes.py
  _lane "${d}" python-static
  _add "${d}" docs/scripts/mutations.json '[]'
  _add "${d}" linux/scripts/tests/x-mutations.json '[]'
  t_assert_rc 0 _grade "${d}"
  _add "${d}" scripts/other-mutations.json '[]'
  t_assert_rc 1 _grade "${d}"

  # A mutation copy is no git checkout; there the preflight slug grades the real hub instead.
  d="$(cd "${SCRIPTS}/../.." && pwd)"
  if [ "$(git -C "${d}" rev-parse --show-toplevel 2>/dev/null)" = "${d}" ]; then
    t_case "the real hub passes"
    t_assert_rc 0 _grade "${d}"
  fi
}

_section_wiring() {
  local d
  t_case "run-lint-gates.sh grades the consumer's lanes with the same gate"
  # shellcheck source=../run-lint-gates.sh
  source "${SCRIPTS}/run-lint-gates.sh"
  d="$(_repo)"
  _add "${d}" a.py
  _lint_gates_parse_args "${d}"
  t_assert_eq 1 "$(t_rc _lint_gates_consumer_lanes)" "a missing lane fails the aggregator"
  _lane "${d}" python-static
  t_assert_eq 0 "$(t_rc _lint_gates_consumer_lanes)" "a called one passes"
  t_assert_contains "$(cat "${SCRIPTS}/run-lint-gates.sh")" 'run_gate "consumer lanes" _lint_gates_consumer_lanes'
}

t_sections _section_rule _section_call _section_bundle _section_trigger _section_allow _section_hub _section_wiring -- "$@"
t_summary
