#!/usr/bin/env bash
# preflight.sh refuses once, naming PATH, when a uv-backed gate is selected and uv is missing; other tool gaps are outside this fixture.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
HUB="$(cd "${TESTS_DIR}/../../.." && pwd)"

# Every tool the caller's PATH offers except uv and uvx, first entry winning, as a user unit without ~/.local/bin sees it.
SHADOW="$(t_mktemp -d)"
IFS=: read -r -a _dirs <<< "${PATH}"
for _d in "${_dirs[@]}"; do
  [ -d "${_d}" ] || continue
  for _f in "${_d}"/*; do
    _n="${_f##*/}"
    case "${_n}" in uv|uvx) continue ;; esac
    [ -x "${_f}" ] && [ ! -e "${SHADOW}/${_n}" ] && ln -s "${_f}" "${SHADOW}/${_n}"
  done
done

pf() { (cd "${HUB}" && env PATH="${SHADOW}" PREFLIGHT_JOBS=1 "$@" bash linux/scripts/preflight.sh 2>&1); }

t_case "a uv-backed gate without uv on PATH refuses once, naming the cause"
OUT="$(pf PREFLIGHT_ONLY=python-lint)"; RC=$?
t_assert_eq "1" "${RC}" "the run refuses"
t_assert_contains "${OUT}" "uv is not on PATH, and the python-lint gate needs it" "the cause is named"
t_assert_contains "${OUT}" "run-user-unit.sh" "the remedy is named"
t_assert_contains "${OUT}" "PATH=${SHADOW}" "the PATH that lacked uv is printed"

t_case "gates that need no uv still run without it"
OUT="$(pf PREFLIGHT_ONLY=readme-length)"
t_assert_fails grep -q -e "uv is not on PATH" <<<"${OUT}"
t_assert_contains "${OUT}" "README length" "the selected gate ran"

t_summary
