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

t_case "the hub's image runner sets the marker the guard reads"
t_assert_ok grep -qF 'KATAGLYPHIS_IN_CONTAINER=1' "${TESTS_DIR}/../run-in-ci-image.sh"

t_summary
