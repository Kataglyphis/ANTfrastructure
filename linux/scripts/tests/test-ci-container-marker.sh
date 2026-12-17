#!/usr/bin/env bash
# The marker under the action's real docker run lines and a stub docker; GitHub's expression engine and a real container are not run. See docs/python-ci.md#what-the-test-leg-runs
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/workflow-lane-fixture.sh
source "${TESTS_DIR}/workflow-lane-fixture.sh"
workflow_lane_fixture_init .github/workflows/python-ci-linux.yml build build python3 || exit 1
ACTION="${ROOT}/.github/actions/run-in-linux-container/action.yml"

_work="$(t_mktemp -d)"
trap 'rm -rf -- "${_work}"' EXIT
mkdir -p "${_work}/bin"
# One argument per line, so an assertion can read the order docker sees.
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$@" > "${DOCKER_ARGV}"\n' > "${_work}/bin/docker"
chmod +x "${_work}/bin/docker"
export DOCKER_ARGV="${_work}/argv"

# <action file> <log-file> <extra-args>: the composite step's run block with its inputs filled in, run against the stub.
_run_action() {
  local body="${_work}/step.sh"
  awk '/^      run: \|$/ {on = 1; next} on && /^        / {print substr($0, 9); next} on && NF {exit} on {print ""}' "$1" \
    | sed -e "s|\${{ inputs.log-file }}|$2|g" -e "s|\${{ inputs.extra-args }}|$3|g" \
      -e "s|\${{ github.workspace }}|${_work}/ws|g" -e 's|\${{ inputs.workdir }}|/workspace|g' \
      -e 's|\${{ steps.image.outputs.ref }}|fixture-image:tag|g' -e 's|\${{ inputs.script }}|bash -lc true|g' > "${body}"
  if grep -q '\${{' "${body}"; then echo "an input this suite does not fill: $(grep '\${{' "${body}")"; return 3; fi
  : > "${DOCKER_ARGV}"
  (cd "${_work}" && PATH="${_work}/bin:${PATH}" bash -o pipefail -e "${body}") >/dev/null 2>&1
}

# <arg>: the line of that docker argument, 0 when it is missing.
_at() { grep -n -x -F -e "$1" "${DOCKER_ARGV}" | head -n 1 | cut -d: -f1 | grep . || echo 0; }

t_case "without a log file the container gets KATAGLYPHIS_IN_CONTAINER=1, as a docker option before the image"
t_assert_ok _run_action "${ACTION}" "" ""
t_assert_eq 1 "$(($(_at KATAGLYPHIS_IN_CONTAINER=1) > 0 && $(_at KATAGLYPHIS_IN_CONTAINER=1) < $(_at fixture-image:tag)))" \
  "the consumers' guarded scripts refuse to run without it: $(tr '\n' ' ' < "${DOCKER_ARGV}")"
t_assert_eq "-e KATAGLYPHIS_IN_CONTAINER=1" "$(grep -x -B 1 -F -e KATAGLYPHIS_IN_CONTAINER=1 "${DOCKER_ARGV}" | tr '\n' ' ' | sed 's/ $//')"

t_case "with a log file, the other branch, the container gets it too"
t_assert_ok _run_action "${ACTION}" "logs/out.log" ""
t_assert_eq 1 "$(($(_at KATAGLYPHIS_IN_CONTAINER=1) > 0 && $(_at KATAGLYPHIS_IN_CONTAINER=1) < $(_at fixture-image:tag)))" \
  "$(tr '\n' ' ' < "${DOCKER_ARGV}")"
t_assert_ok test -f "${_work}/logs/out.log"

t_case "a caller's own -e in extra-args comes later, so docker keeps the caller's value"
t_assert_ok _run_action "${ACTION}" "" "-e KATAGLYPHIS_IN_CONTAINER=0"
t_assert_eq 1 "$(($(_at KATAGLYPHIS_IN_CONTAINER=1) < $(_at KATAGLYPHIS_IN_CONTAINER=0)))" "$(tr '\n' ' ' < "${DOCKER_ARGV}")"

t_case "an action without the marker is caught"
sed '/KATAGLYPHIS_IN_CONTAINER=1/d' "${ACTION}" > "${_work}/unmarked.yml"
t_assert_ok _run_action "${_work}/unmarked.yml" "" ""
t_assert_eq 0 "$(_at KATAGLYPHIS_IN_CONTAINER=1)" "the stub must see what the action passes, nothing more"

# <lane>: each consumer entry script's steps, as "<script> <uses>" lines; a run: step names no action.
_entry_steps() {
  awk '/^      - name:/ {uses = "run:"} /^        uses: / {uses = $2}
    match($0, /bash scripts\/linux\/ci_[a-z_]+\.sh/) {print substr($0, RSTART + 19, RLENGTH - 19), uses}' "$1" | sort
}

t_case "python-ci-linux.yml runs all four consumer entry scripts through that action, none on the bare runner"
t_assert_eq "ci_build_docs.sh Kataglyphis/ANTfrastructure/.github/actions/run-in-linux-container@develop
ci_packaging.sh Kataglyphis/ANTfrastructure/.github/actions/run-in-linux-container@develop
ci_static_analysis.sh Kataglyphis/ANTfrastructure/.github/actions/run-in-linux-container@develop
ci_tests.sh Kataglyphis/ANTfrastructure/.github/actions/run-in-linux-container@develop" "$(_entry_steps "${LANE}")"

t_case "a step that runs an entry script on the bare runner is caught"
awk '/^      - name: Run Python tests$/ {print "      - name: Host tests"; print "        run: bash scripts/linux/ci_tests.sh x"} {print}' \
  "${LANE}" > "${_work}/bare-lane.yml"
t_assert_contains "$(_entry_steps "${_work}/bare-lane.yml")" "ci_tests.sh run:"

t_summary
