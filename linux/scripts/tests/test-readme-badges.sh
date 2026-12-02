#!/usr/bin/env bash
# verify_readme_badges.py over fixture repos, and its run-lint-gates.sh half; -k <section> picks cases. See docs/code-quality-tooling.md#readme-badges-readme-badges
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SCRIPTS="$(cd "${TESTS_DIR}/.." && pwd)"
GATE="${SCRIPTS}/verify_readme_badges.py"
PY="${PREFLIGHT_PYTHON:-python3}"
_work="$(t_mktemp -d)"

# _repo <workflow>...: a git root whose workflows run on push, with an empty allow file and a README of no badge.
_repo() {
  local d name; d="$(mktemp -d "${_work}/repo.XXXXXX")"
  mkdir -p "${d}/.github/workflows"
  for name in "$@"; do printf 'name: %s\non:\n  push:\njobs: {}\n' "${name}" > "${d}/.github/workflows/${name}"; done
  printf '# Fixture\n' > "${d}/README.md"
  : > "${d}/readme-badges.allow"
  git -C "${d}" init -q
  printf '%s' "${d}"
}

# _badge <repo> <file>: a badge line for that workflow file.
_badge() {
  printf '[![%s](https://github.com/o/r/actions/workflows/%s/badge.svg)](https://github.com/o/r/actions/workflows/%s)\n' \
    "$2" "$2" "$2" >> "$1/README.md"
}

# _shield <repo> <file>: a shields.io status badge for that workflow file, with a query and a short label.
_shield() {
  printf '[![CI](https://img.shields.io/github/actions/workflow/status/o/r/%s?branch=main&label=ci)](https://github.com/o/r/actions/workflows/%s)\n' \
    "$2" "$2" >> "$1/README.md"
}

# _on <repo> <file> <on-lines>: that workflow with the given top-level trigger text.
_on() { printf 'name: x\n%s\njobs: {}\n' "$3" > "$1/.github/workflows/$2"; }

_grade() { "${PY}" "${GATE}" --root "$@"; }

_section_rule() {
  local d
  t_case "every workflow badged, in either extension, passes"
  d="$(_repo ci.yml docs.yaml)"
  _badge "${d}" ci.yml
  _badge "${d}" docs.yaml
  t_assert_rc 0 _grade "${d}"
  t_assert_contains "$(_grade "${d}")" "README.md badges every workflow"

  t_case "a shields.io status badge counts, with or without a query"
  d="$(_repo ci.yml docs.yml)"
  _shield "${d}" ci.yml
  printf '![docs](https://img.shields.io/github/actions/workflow/status/o/r/docs.yml)\n' >> "${d}/README.md"
  t_assert_rc 0 _grade "${d}"

  t_case "a shields.io badge of a workflow file that does not exist fails"
  _shield "${d}" gone.yml
  t_assert_rc 1 _grade "${d}"
  t_assert_contains "$(_grade "${d}" 2>&1)" "README.md badges gone.yml, which is not in .github/workflows"

  t_case "a badge of GitHub's dynamic workflows names no file, in either form"
  d="$(_repo ci.yml)"
  _badge "${d}" ci.yml
  printf '![cq](https://github.com/o/r/actions/workflows/github-code-scanning/codeql/badge.svg)\n' >> "${d}/README.md"
  printf '![dg](https://img.shields.io/github/actions/workflow/status/o/r/dependency-graph/auto-submission?label=x)\n' \
    >> "${d}/README.md"
  t_assert_rc 0 _grade "${d}"

  t_case "a workflow without a badge fails, named"
  d="$(_repo ci.yml docs.yml)"
  _badge "${d}" ci.yml
  t_assert_rc 1 _grade "${d}"
  t_assert_contains "$(_grade "${d}" 2>&1)" "docs.yml has no badge in README.md"

  t_case "a link to the workflow page without badge.svg is no badge"
  printf '[docs](https://github.com/o/r/actions/workflows/docs.yml)\n' >> "${d}/README.md"
  t_assert_rc 1 _grade "${d}"

  t_case "a badge of a workflow file that does not exist fails"
  d="$(_repo ci.yml)"
  _badge "${d}" ci.yml
  _badge "${d}" gone.yml
  t_assert_rc 1 _grade "${d}"
  t_assert_contains "$(_grade "${d}" 2>&1)" "README.md badges gone.yml, which is not in .github/workflows"

  t_case "no README.md is not a pass"
  rm "${d}/README.md"
  t_assert_rc 1 _grade "${d}"
  t_assert_rc 2 _grade "${_work}"
}

_section_call() {
  local d form
  t_case "a workflow_call-only workflow needs no badge, in the mapping, list and scalar forms"
  for form in $'on:\n  workflow_call:\n    inputs: {}' 'on: [workflow_call]' 'on: workflow_call' $'"on":\n  - workflow_call'; do
    d="$(_repo)"
    _on "${d}" reusable.yml "${form}"
    t_assert_rc 0 _grade "${d}"
  done

  t_case "workflow_call beside another trigger needs its badge, in every form"
  for form in $'on:\n  workflow_call:\n  workflow_dispatch:' 'on: [workflow_call, push]' 'on: push'; do
    d="$(_repo)"
    _on "${d}" reusable.yml "${form}"
    t_assert_rc 1 _grade "${d}"
  done

  t_case "an unreadable workflow needs its badge, and says why"
  d="$(_repo)"
  printf 'on: &a\n  workflow_call:\n' > "${d}/.github/workflows/odd.yml"
  t_assert_rc 1 _grade "${d}"
  t_assert_contains "$(_grade "${d}" 2>&1)" "its \`on:\` could not be read"
}

_section_allow() {
  local d
  t_case "without readme-badges.allow the gate is off and passes with one line"
  d="$(_repo ci.yml)"
  rm "${d}/readme-badges.allow"
  t_assert_rc 0 _grade "${d}"
  t_assert_contains "$(_grade "${d}")" "readme-badges: OFF for ${d} until readme-badges.allow exists"

  t_case "a listed workflow needs no badge, with comments around it"
  printf '# exempt\nci.yml  # manual only\n\n' > "${d}/readme-badges.allow"
  t_assert_rc 0 _grade "${d}"

  t_case "a listed workflow that is badged now fails"
  _badge "${d}" ci.yml
  t_assert_rc 1 _grade "${d}"
  t_assert_contains "$(_grade "${d}" 2>&1)" "readme-badges.allow lists ci.yml, which README.md badges now"

  t_case "a listed workflow whose file is gone fails"
  d="$(_repo)"
  printf 'gone.yml\n' > "${d}/readme-badges.allow"
  t_assert_rc 1 _grade "${d}"
  t_assert_contains "$(_grade "${d}" 2>&1)" "readme-badges.allow lists gone.yml, which is not in .github/workflows"

  t_case "a listed workflow_call-only workflow, or a repeated row, fails"
  d="$(_repo)"
  _on "${d}" reusable.yml 'on: workflow_call'
  printf 'reusable.yml\n' > "${d}/readme-badges.allow"
  t_assert_contains "$(_grade "${d}" 2>&1)" "only \`on: workflow_call\` exempts already"
  d="$(_repo ci.yml)"
  printf 'ci.yml\nci.yml\n' > "${d}/readme-badges.allow"
  t_assert_rc 1 _grade "${d}"
  t_assert_contains "$(_grade "${d}" 2>&1)" "readme-badges.allow:2: ci.yml is listed twice"
}

_section_wiring() {
  local d
  t_case "run-lint-gates.sh grades the consumer's badges with the same gate"
  # shellcheck source=../run-lint-gates.sh
  source "${SCRIPTS}/run-lint-gates.sh"
  d="$(_repo ci.yml)"
  _lint_gates_parse_args "${d}"
  t_assert_eq 1 "$(t_rc _lint_gates_readme_badges)" "a workflow without a badge fails the aggregator"
  _badge "${d}" ci.yml
  t_assert_eq 0 "$(t_rc _lint_gates_readme_badges)" "a badged one passes"
  t_assert_contains "$(cat "${SCRIPTS}/run-lint-gates.sh")" 'run_gate "README badges" _lint_gates_readme_badges'
}

t_sections _section_rule _section_call _section_allow _section_wiring -- "$@"
t_summary
