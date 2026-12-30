#!/usr/bin/env bash
# run-in-ci-image.sh's --memory/--cpus caps and their RUN_IN_CI_IMAGE_* defaults, over a fake engine and two real runs. See docs/shared-script-libraries.md#run-in-ci-imagesh--run-a-command-in-the-ci-image
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-tier: integration
source "${TESTS_DIR}/run-in-ci-image-fixture.sh"
RUNNER="${TESTS_DIR}/../run-in-ci-image.sh"

w="$(mktemp -d)"
_real_name="ci-limits-$$"
# A timed-out engine client can leave its container running, so the trap removes it by name.
trap '[ -z "${_engine:-}" ] || "${_engine}" rm -f "${_real_name}-64m" "${_real_name}-1g" >/dev/null 2>&1; rm -rf "${w}"' EXIT
ci_fake_engine "${w}"

# _run [NAME=VALUE...] [runner options...]: one runner call over the fake engine, its stderr in ${w}/err.
_run() {
  local envs=()
  while [[ "${1:-}" == RUN_IN_CI_IMAGE_*=* ]]; do envs+=("$1"); shift; done
  rm -f "${w}/run.args"
  env -u RUN_IN_CI_IMAGE_MEMORY -u RUN_IN_CI_IMAGE_CPUS "${envs[@]}" bash "${RUNNER}" "${w}/repo" \
    --engine "${w}/bin/nerdctl" --image example/ci:latest "$@" -- true 2>"${w}/err"
}

t_case "both caps reach the run, with the swap limit at the memory limit"
_run --memory 6g --cpus 4
t_assert_grep "${w}/run.args" '--memory 6g --memory-swap 6g --cpus 4'
t_assert_grep "${w}/err" 'memory 6g, 4 cpus$'

t_case "the environment sets the caps a call does not name"
_run RUN_IN_CI_IMAGE_MEMORY=3g RUN_IN_CI_IMAGE_CPUS=2.5
t_assert_grep "${w}/run.args" '--memory 3g --memory-swap 3g --cpus 2.5'

t_case "an option overrides the environment"
_run RUN_IN_CI_IMAGE_MEMORY=3g --memory 8g
t_assert_grep "${w}/run.args" '--memory 8g --memory-swap 8g'
t_assert_no_grep "${w}/run.args" '--memory 3g'

t_case "a Windows drive under its floor starts no container"
# A fake df and a kernel that says microsoft stand in for a WSL host.
mkdir -p "${w}/wsl" "${w}/drive"
printf '#!/bin/sh\nprintf "Avail\\n%%s\\n" "${FAKE_AVAIL}G"\n' > "${w}/wsl/df"
printf '#!/bin/sh\ncase "$*" in *osrelease*) exit 0 ;; esac\nexec /usr/bin/grep "$@"\n' > "${w}/wsl/grep"
chmod +x "${w}/wsl/df" "${w}/wsl/grep"
_low() { local avail="$1"; shift; PATH="${w}/wsl:${PATH}" CROSS_HOST_DRIVE="${w}/drive" FAKE_AVAIL="${avail}" _run "$@"; }
_low 49
t_assert_eq 3 "$?"
t_assert_eq no "$(test -e "${w}/run.args" && echo yes || echo no)"
t_assert_grep "${w}/err" 'this container run not started: the Windows drive below WSL has 49G free, under its 50G floor'
_low 50
t_assert_eq 0 "$?"
_low 5 RUN_IN_CI_IMAGE_MIN_HOST_FREE_GB=0
t_assert_eq 0 "$?" "0 turns the check off"
_low 5 RUN_IN_CI_IMAGE_MIN_HOST_FREE_GB=many
t_assert_eq 2 "$?"

t_case "without a cap the run carries none"
_run
t_assert_no_grep "${w}/run.args" '--memory'
t_assert_no_grep "${w}/run.args" '--cpus'

t_case "a malformed cap is refused before any engine call"
_run --memory lots
t_assert_eq 2 "$?" "--memory lots exits 2"
t_assert_eq 1 "$(t_rc test -e "${w}/run.args")" "no run after a refused --memory"
_run --cpus 0
t_assert_eq 2 "$?" "--cpus 0 exits 2"

t_case "the container's exit status is the runner's, the 137 of a kill at the cap too"
FAKE_RUN_RC=137 _run --memory 64m
t_assert_eq 137 "$?" "a run the engine ends with 137 exits 137"

t_case "a real engine kills a run over its memory cap, and the runner returns its 137"
_engine="$(command -v nerdctl || command -v docker || true)"
_image="$(bash "${TESTS_DIR}/../ci-image-ref.sh" 2>/dev/null || true)"
_skip=""
if [ -z "${_engine}" ]; then
  _skip="no container engine"
elif [ "$("${_engine}" info --format '{{.MemoryLimit}} {{.SwapLimit}}' 2>/dev/null | head -n 1)" != 'true true' ]; then
  # Without swap accounting --memory-swap is ignored and the write swaps instead of being killed.
  _skip="no engine that reports both the memory and the swap limit"
elif [ -z "${_image}" ] || ! "${_engine}" image inspect "${_image}" >/dev/null 2>&1; then
  # The runner needs the image's bash; a test step does not pull a multi-GB image.
  _skip="no local copy of the CI image ${_image}"
fi
# _real <size>: python3 writes 256 MB under that cap; the timeout turns a runner that never returns into 124.
_real() {
  env -u RUN_IN_CI_IMAGE_MEMORY -u RUN_IN_CI_IMAGE_CPUS RUN_IN_CI_IMAGE_MAX_AGE_DAYS=0 timeout 300 bash "${RUNNER}" "${w}/repo" \
    --engine "${_engine}" --image "${_image}" --memory "$1" --name "${_real_name}-$1" \
    -- python3 -c 'data = b"x" * (256 << 20); print("wrote", len(data))' >"${w}/real.out" 2>"${w}/err"
}
if [ -z "${_skip}" ]; then
  _real 64m
  t_assert_eq 137 "$?" "256 MB under --memory 64m: the engine kills the container and the runner returns 137"
  t_assert_no_grep "${w}/real.out" '^wrote'
  _real 1g
  t_assert_eq 0 "$?" "the same write under --memory 1g passes, so the 137 came from the cap"
  t_assert_grep "${w}/real.out" '^wrote 268435456$'
else
  printf '  SKIP [%s] %s\n' "${_T_CASE}" "${_skip}"
fi

t_summary
