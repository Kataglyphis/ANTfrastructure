#!/usr/bin/env bash
# setup-pinned-python: what its read step hands on, what it refuses, and no workflow of the hub with a version of its own.
set -u
source "$(dirname "${BASH_SOURCE[0]}")/test-harness.sh"
# test-scope: tree
{ read -r ROOT; read -r _work; } < <(t_suite_init)
ACTION="${ROOT}/.github/actions/setup-pinned-python"
VERSIONS="${ROOT}/linux/scripts/01-core/versions.env"
t_skip_unless "the read step's shell" command -v pwsh

t_case "no workflow or other action of the hub picks its own Python"
t_assert_eq ".github/actions/setup-pinned-python/action.yml" "$(cd "${ROOT}" && grep -rl 'uses: actions/setup-python@' .github)" \
  "a version typed in a workflow stays behind when the family moves"

t_case "setup-python installs what the read step wrote"
t_assert_eq 1 "$(grep -c '^        python-version: \${{ steps.pins.outputs.version }}$' "${ACTION}/action.yml")"
t_assert_eq 1 "$(grep -c '^        architecture: \${{ inputs.architecture }}$' "${ACTION}/action.yml")" \
  "an arm64 job that asks for an x64 Python would get the runner's"

# _read <versions-env input>: the action's own read step, run from a workspace as the runner runs it.
_read() {
  local cmd
  cmd="$(sed -n '/^      run: |$/{n;s/^        //p;}' "${ACTION}/action.yml")"
  [ -n "${cmd}" ] || { echo "no read step"; return 3; }
  : > "${_work}/out"
  (cd "${_work}" && GITHUB_ACTION_PATH="${ACTION}" VERSIONS_ENV="$1" GITHUB_OUTPUT="${_work}/out" \
    pwsh -NoProfile -NonInteractive -Command "${cmd}") 2>&1
}
_outputs() { tr -d '\r' < "${_work}/out" | tr '\n' '|'; }

t_case "no input: the pins of the hub the action came with"
t_assert_rc 0 _read ""
_pin="$(sed -n 's/^PYTHON_VERSION=//p' "${VERSIONS}")"
t_assert_eq "version=${_pin%.*}|uv-version=$(sed -n 's/^UV_VERSION=//p' "${VERSIONS}")|" "$(_outputs)"

t_case "a path is read from the workspace, as a consumer names its submodule's file"
mkdir -p "${_work}/sub"
printf 'PYTHON_VERSION=3.99.1\nUV_VERSION=9.8.7\n' > "${_work}/sub/versions.env"
t_assert_rc 0 _read sub/versions.env
t_assert_eq "version=3.99|uv-version=9.8.7|" "$(_outputs)" "a job must follow the pin it is tested with"

t_case "a missing file or pin fails the step, says why and hands nothing on"
t_assert_rc 1 _read sub/gone.env
t_assert_contains "$(_read sub/gone.env)" "no file sub/gone.env"
for _left in PYTHON_VERSION=3.99.1 UV_VERSION=9.8.7; do
  printf '%s\n' "${_left}" > "${_work}/sub/partial.env"
  t_assert_rc 1 _read sub/partial.env
  t_assert_eq "" "$(_outputs)" "an empty version installs whatever the runner has"
done

t_summary
