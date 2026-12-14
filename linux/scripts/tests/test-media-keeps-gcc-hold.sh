#!/usr/bin/env bash
# Dockerfile.media's apt reset drops inherited pins but keeps cross-apt.sh's gcc hold, which the installed foreign libgcc needs.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
MEDIA="${TESTS_DIR}/../../Dockerfile.media"
CROSS_APT="${TESTS_DIR}/../01-core/cross-apt.sh"

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT

t_case "the hold file the reset keeps is the one cross-apt.sh writes"
_hold="$(grep -o '000-cross-gcc-multiarch\.pref' "${CROSS_APT}" | head -n 1)"
t_assert_eq "000-cross-gcc-multiarch.pref" "${_hold}"

t_case "the reset drops every other preference and keeps the gcc hold (mutation)"
_line="$(grep -e '/etc/apt/preferences.d' "${MEDIA}" | grep -v '^ *#')"
t_assert_eq "1" "$(printf '%s\n' "${_line}" | grep -c .)" "one line resets the preferences"
mkdir -p "${_work}/etc/apt/preferences.d"
: > "${_work}/etc/apt/preferences.d/${_hold}"
: > "${_work}/etc/apt/preferences.d/rocm-pin"
: > "${_work}/etc/apt/preferences.d/apt-llvm-org-pin"
_cmd="${_line//\/etc\/apt/${_work}/etc/apt}"
_cmd="${_cmd%\\}"; _cmd="${_cmd%; }"
bash -c "${_cmd}"
t_assert_eq "${_hold}" "$(ls "${_work}/etc/apt/preferences.d")" "only the hold survives"

t_summary
