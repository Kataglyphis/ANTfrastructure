#!/usr/bin/env bash
# early-pull.sh's verdicts over a fake df, start-pull.sh over a fake docker, and how the action wires both; not covered: that the GB each cleanup frees still hold, which the speed probe measures.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/test-workspace-fixture.sh
source "${TESTS_DIR}/test-workspace-fixture.sh"
declare _work
t_fixture_workspace_init _work || exit 1
PROLOGUE="$(cd "${TESTS_DIR}/../../../.github/actions/prepare-linux-ci-host" && pwd)"
ACTION="${PROLOGUE}/action.yml"
mkdir -p "${_work}/bin" "${_work}/tmp"
# shellcheck disable=SC2016
printf '#!/bin/sh\nprintf " Avail\\n%%s\\n" "${FAKE_AVAIL}"\n' > "${_work}/bin/df"
# shellcheck disable=SC2016
printf '#!/bin/sh\necho "docker $*"\nexit "${FAKE_DOCKER_RC}"\n' > "${_work}/bin/docker"
chmod +x "${_work}/bin/df" "${_work}/bin/docker"
# _early <free> <pull-first> <mode> <min-free-gb>
_early() { PATH="${_work}/bin:${PATH}" FAKE_AVAIL="$1" bash "${PROLOGUE}/early-pull.sh" "$2" "$3" "$4" 2> "${_work}/err"; }

t_case "a runner that is sure to pass the check pulls beside the cleanup, and the log says why"
t_assert_eq "true" "$(_early 86G true true 110)"
t_assert_eq "true" "$(_early 80G true true 110)"
t_assert_contains "$(cat "${_work}/err")" "80G free, and the cleanup frees about 30G more"
t_assert_eq "true" "$(_early 101G true fast 110)"

t_case "a runner the check may refuse keeps the old order"
t_assert_eq "false" "$(_early 79G true true 110)"
t_assert_eq "false" "$(_early 19G true true 110)"
t_assert_eq "false" "$(_early 100G true fast 110)"
t_assert_contains "$(cat "${_work}/err")" "the check against 110G"

t_case "without the room for the packed and the unpacked image the pull waits, even with the check off"
t_assert_eq "false" "$(_early 49G true true 0)"
t_assert_eq "true" "$(_early 50G true true 0)"

t_case "no cleanup or pull-first false leaves nothing to overlap"
t_assert_eq "false" "$(_early 500G true false 110)"
t_assert_eq "false" "$(_early 500G false true 110)"

t_case "a bad floor or an unreadable disk fails instead of guessing"
t_assert_rc 1 _early 86G true true nine
t_assert_rc 1 _early "" true true 110

# _start <docker's exit code>: start-pull.sh, then its state path once the pull has ended.
_start() {
  : > "${_work}/output"
  PATH="${_work}/bin:${PATH}" RUNNER_TEMP="${_work}/tmp" FAKE_DOCKER_RC="$1" bash "${PROLOGUE}/start-pull.sh" some/image:tag 1 60 "${_work}/output" > "${_work}/start.log" || return
  local state n
  state="$(sed -n 's/^state=//p' "${_work}/output")"
  for n in $(seq 1 100); do [ ! -f "${state}.rc" ] || break; sleep 0.1; done
  printf '%s\n' "${state}"
}

t_case "the pull runs in the background and leaves its verdict where the output says"
_first="$(_start 0)"
t_assert_eq "0" "$(cat "${_first}.rc")"
t_assert_contains "$(cat "${_first}.log")" "docker pull some/image:tag"
t_assert_contains "$(cat "${_work}/start.log")" "$(cat "${_first}.pid")"

t_case "a second prologue in the job reads its own verdict, not the first one's"
_second="$(_start 7)"
t_assert_eq "1" "$(cat "${_second}.rc")"
t_assert_eq "0" "$(cat "${_first}.rc")"

# _step <name>: that step of the action.
_step() { tr -d '\r' < "${ACTION}" | awk -v name="    - name: $1" '$0 == name { f = 1; print; next } f && (/^    - name: / || /^    # /) { exit } f'; }
t_case "exactly one start runs: beside the cleanup on true, after the check otherwise"
t_assert_contains "$(_step 'Start the image pull beside the cleanup')" "if: steps.early.outputs.early == 'true'"
t_assert_contains "$(_step 'Start the image pull in the background')" "if: inputs.pull-first == 'true' && steps.early.outputs.early != 'true'"
t_assert_contains "$(_step 'Check the free disk against min-free-gb')" "if: steps.early.outputs.early != 'true'"
t_assert_contains "$(_step 'Wait for the image pull')" 'state: ${{ steps.pull-early.outputs.state || steps.pull-start.outputs.state }}'

t_case "the runner's own images are pruned before the early pull and never beside it"
t_assert_contains "$(_step 'Start the image pull beside the cleanup' | tr '\n' ' ' | tr -s ' ')" 'docker image prune --all --force > /dev/null bash "${GITHUB_ACTION_PATH}/start-pull.sh"'
t_assert_contains "$(_step 'Free disk space on host')" "docker-images: \${{ steps.early.outputs.early != 'true' }}"

t_case "the decision's failure stops the job: it is assigned before the echo"
t_assert_contains "$(_step 'Decide whether the pull may run beside the cleanup')" 'early="$(bash "${GITHUB_ACTION_PATH}/early-pull.sh" "${PULL_FIRST}" "${MODE}" "${MIN_FREE_GB}")"'
t_assert_contains "$(_step 'Decide whether the pull may run beside the cleanup')" 'MODE: ${{ steps.disk-cleanup.outputs.mode }}'

t_summary
