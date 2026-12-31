#!/usr/bin/env bash
# The Linux container actions' `addon:` input: resolve-image.sh's answers, and both actions running only what it resolved.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
ACTIONS="${TESTS_DIR}/../../../.github/actions"
RESOLVE="${ACTIONS}/prepare-linux-ci-host/resolve-image.sh"
REF="${TESTS_DIR}/../ci-image-ref.sh"

_work="$(t_mktemp -d)"
trap 'rm -rf -- "${_work}"' EXIT
_default="$(bash "${REF}")"
_esp="$(bash "${REF}" --addon esp)"

# <image> <addon>: the resolver's stdout and stderr; its output file lands in ${_work}/out.
_resolve() { : > "${_work}/out"; bash "${RESOLVE}" "$1" "$2" "${_work}/out" 2>&1; }

t_case "no add-on: the image input passes through untouched"
t_assert_contains "$(_resolve registry.example/single:arch-amd64 "")" "container image: registry.example/single:arch-amd64"
t_assert_eq "ref=registry.example/single:arch-amd64" "$(cat "${_work}/out")"

t_case "an add-on with the image left at its default resolves to the add-on's index"
t_assert_eq 0 "$(t_rc _resolve "${_default}" esp)"
_resolve "${_default}" esp > /dev/null
t_assert_eq "ref=${_esp}" "$(cat "${_work}/out")" "the lane must pull :latest-esp, not the family tag"

t_case "an unknown add-on FAILS the step, names the list and writes no ref"
t_assert_eq 1 "$(t_rc _resolve "${_default}" espp)" "a typo must not fall back to the family image"
_out="$(_resolve "${_default}" espp)"
t_assert_contains "${_out}" "::error::ci-image-ref.sh: unknown add-on \"espp\""
t_assert_contains "${_out}" "esp"
t_assert_eq "" "$(cat "${_work}/out")" "a half-written output would hand the next step an empty image"
t_assert_eq 1 "$(t_rc _resolve "${_default}" esp-arm64)" "a per-arch child is not an add-on"

t_case "an add-on beside a non-default image FAILS: one of them would be ignored"
t_assert_eq 1 "$(t_rc _resolve registry.example/other:tag esp)"
t_assert_contains "$(_resolve registry.example/other:tag esp)" "pass image or addon, not both"
t_assert_eq "" "$(cat "${_work}/out")"

# <action>: the resolve step's run line, as the runner would execute it from the action's directory.
_run_resolve_step() {
  local action="$1" cmd
  cmd="$(sed -n '/id: image$/,/^    - name:/s/^      run: //p' "${ACTIONS}/${action}/action.yml")"
  [ -n "${cmd}" ] || { echo "no resolve step in ${action}"; return 3; }
  : > "${_work}/out"
  GITHUB_ACTION_PATH="${ACTIONS}/${action}" IMAGE="${_default}" ADDON="$2" GITHUB_OUTPUT="${_work}/out" \
    bash -c "${cmd}" > /dev/null 2>&1
}

for _action in prepare-linux-ci-host run-in-linux-container; do
  _yml="${ACTIONS}/${_action}/action.yml"

  t_case "${_action}: the addon input exists, empty by default"
  t_assert_eq "default: ''" "$(sed -n '/^  addon:$/,/^  [a-z]/s/^    \(default: .*\)$/\1/p' "${_yml}")" \
    "a non-empty default would move every lane off the family tag"

  t_case "${_action}: its resolve step finds the resolver and resolves the add-on"
  t_assert_ok _run_resolve_step "${_action}" esp
  t_assert_eq "ref=${_esp}" "$(cat "${_work}/out")"

  t_case "${_action}: nothing but the resolve step reads the image input"
  t_assert_eq 1 "$(grep -c 'inputs\.image' "${_yml}")" \
    "a step still reading inputs.image would pull or run the family tag while the lane asked for an add-on"
  t_assert_ok grep -q 'steps\.image\.outputs\.ref' "${_yml}"
done

t_case "prepare-linux-ci-host: every pull step pulls the resolved image"
t_assert_eq 4 "$(grep -c 'IMAGE: \${{ steps.image.outputs.ref }}' "${ACTIONS}/prepare-linux-ci-host/action.yml")" \
  "both background pulls, the sequential pull and the wait each name the image"

t_case "run-in-linux-container: both docker run branches run the resolved image"
t_assert_eq 2 "$(grep -c '"\${{ steps.image.outputs.ref }}" \\$' "${ACTIONS}/run-in-linux-container/action.yml")"

t_summary
