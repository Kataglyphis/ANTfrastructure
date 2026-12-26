#!/usr/bin/env bash
# lib/container-guard.sh: only the marker run-in-ci-image.sh sets lets a lane script run.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
LIB="$(cd "${TESTS_DIR}/.." && pwd)/lib/container-guard.sh"

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT

# _probe <path>: a lane script at that path under the fixture that sources the guard.
_probe() {
  mkdir -p "$(dirname "${_work}/$1")"
  {
    printf '#!/usr/bin/env bash\nset -euo pipefail\n'
    printf 'source %q\n' "${LIB}" "${LIB}"
    printf '%s\n' require_container_run 'echo "guard passed"'
  } > "${_work}/$1"
}

# _run <path> [VAR=VALUE...]: the probe's output and exit code without an inherited marker.
_run() {
  local script="$1"
  shift
  out="$(cd "${_work}" && env -u KATAGLYPHIS_IN_CONTAINER "$@" bash "${_work}/${script}" 2>&1)"
  rc=$?
}

_probe scripts/linux/probe.sh
_probe scripts/linux/ci/deep/probe.sh
_probe elsewhere/probe.sh

t_case "a host run stops with exit 2 and one line naming the wrapper"
_run scripts/linux/probe.sh
t_assert_eq 2 "${rc}"
t_assert_eq "error: probe.sh runs in the CI image only: bash scripts/linux/run-in-container.sh bash scripts/linux/probe.sh ..." "${out}"

t_case "a script in a subfolder is named by its own path"
_run scripts/linux/ci/deep/probe.sh
t_assert_contains "${out}" "bash scripts/linux/ci/deep/probe.sh ..."

t_case "a script outside scripts/linux is named there by its basename"
_run elsewhere/probe.sh
t_assert_contains "${out}" "bash scripts/linux/probe.sh ..."

t_case "a marker other than 1 does not pass"
_run scripts/linux/probe.sh KATAGLYPHIS_IN_CONTAINER=0
t_assert_eq 2 "${rc}"

t_case "the marker 1 passes, and sourcing twice is harmless"
_run scripts/linux/probe.sh KATAGLYPHIS_IN_CONTAINER=1
t_assert_eq 0 "${rc}"
t_assert_eq "guard passed" "${out}"

# _graded <path>: a harness run's verdict on that lane script, under the marker the CI image sets.
_graded() {
  KATAGLYPHIS_IN_CONTAINER=1 bash -c 'source "$1"; t_case lane; t_assert_container_only "$2"; t_summary' \
    _ "${TESTS_DIR}/test-harness.sh" "${_work}/$1" 2>&1
}

t_case "t_assert_container_only accepts a guarded lane script, also under the marker"
printf 'echo "library loaded"\nsource %q\nrequire_container_run\ntouch %q\n' "${LIB}" "${_work}/worked" > "${_work}/guarded.sh"
t_assert_contains "$(_graded guarded.sh)" "1 assertion(s) passed"

t_case "t_assert_container_only fails a script without the call and does not start it"
printf 'touch %q\n' "${_work}/worked" > "${_work}/unguarded.sh"
t_assert_contains "$(_graded unguarded.sh)" "unguarded.sh does not call require_container_run"
t_assert_fails test -e "${_work}/worked"

t_case "t_assert_container_only fails a script that ends with the same exit code before the guard"
printf 'echo "usage: early.sh"; exit 2\nrequire_container_run\n' > "${_work}/early.sh"
t_assert_contains "$(_graded early.sh)" "passes the guard's line on a host (exit 2): usage: early.sh"

t_case "the hub's image runner sets the marker the guard reads"
t_assert_ok grep -qF 'KATAGLYPHIS_IN_CONTAINER=1' "${TESTS_DIR}/../run-in-ci-image.sh"

t_summary
