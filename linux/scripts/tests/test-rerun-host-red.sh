#!/usr/bin/env bash
# rerun-host-red.sh: suites red on a host, graded again; only a missing prerequisite hands a suite to CI.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"

_work="$(mktemp -d)"; trap 'rm -rf "${_work}"' EXIT
mkdir -p "${_work}/tests" "${_work}/bin"
cp "${TESTS_DIR}/rerun-host-red.sh" "${_work}/tests/"
# The stand-in runner records which suites it was asked for and replays one report.
printf 'echo "${RUN_TESTS_ONLY:-}" > "%s/only"\ncat "%s/report"\nexit "${FAKE_RC:-0}"\n' "${_work}" "${_work}" > "${_work}/tests/run-tests.sh"

# Stand-ins for the identity tools: no case depends on who runs this suite, and the switch shows without root.
printf '#!/bin/sh\n[ "$#" -lt 2 ] && { echo "${FAKE_UID}"; exit 0; }\n[ -n "${FAKE_IMAGE_UID:-}" ] && echo "${FAKE_IMAGE_UID}"\n' > "${_work}/bin/id"
printf '#!/bin/sh\ncase "$2" in %%u) echo "${FAKE_OWNER}" ;; *) echo 4242 ;; esac\n' > "${_work}/bin/stat"
printf '#!/bin/sh\nexit 0\n' > "${_work}/bin/chown"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" > "%s/setpriv"\n' "${_work}" > "${_work}/bin/setpriv"
chmod +x "${_work}/bin/"*
# <report> <rc>: the script over test-a.sh and test-b.sh as an ordinary user; prints its output then rc=<n>.
_rerun() {
  local out rc
  printf '%b' "$1" > "${_work}/report"
  out="$(PATH="${_work}/bin:${PATH}" FAKE_UID=1234 FAKE_OWNER=1234 FAKE_RC="$2" bash "${_work}/tests/rerun-host-red.sh" test-a.sh test-b.sh 2>&1)"; rc=$?
  printf '%s\nrc=%s\n' "${out}" "${rc}"
}
_lacks='== test-a.sh ==\n  \033[0;31mFAIL\033[0m [test-a.sh] prerequisite missing: squashfs-tools\n'
_red='== test-b.sh ==\n  \033[0;31mFAIL\033[0m [a case] values differ\n'

t_case "the named suites run, and a green run passes"
_out="$(_rerun '== test-a.sh ==\n  1 assertion(s) passed\n' 0)"
t_assert_contains "${_out}" "rc=0"
t_assert_contains "${_out}" "rerun-host-red: all 2 suite(s) pass in the image"
t_assert_eq "test-a.sh test-b.sh" "$(cat "${_work}/only")"

t_case "a suite that only lacks a prerequisite is named and left to CI"
_out="$(_rerun "${_lacks}"'\n1 suite(s) failed: test-a.sh\n' 1)"
t_assert_contains "${_out}" "rc=0"
t_assert_contains "${_out}" "a prerequisite is missing in the image; CI runs: test-a.sh"

t_case "a real failure stops, alone or beside a missing prerequisite"
t_assert_contains "$(_rerun "${_red}"'\n1 suite(s) failed: test-b.sh\n' 1)" "rc=1"
t_assert_contains "$(_rerun "${_lacks}${_red}"'\n2 suite(s) failed: test-a.sh test-b.sh\n' 1)" "rc=1" "one of two"
t_assert_contains "$(_rerun "${_lacks}"'  \033[0;31mFAIL\033[0m [a case] no\n1 suite(s) failed: test-a.sh\n' 1)" "rc=1" "both in one suite"
t_assert_contains "$(_rerun "${_lacks}"'  LEFTOVER: this suite left in TMPDIR: x\n1 suite(s) failed: test-a.sh\n' 1)" "rc=1" "a leftover"
t_assert_contains "$(_rerun '== test-a.sh ==\nboom\n1 suite(s) failed: test-a.sh\n' 1)" "rc=1" "a suite that died without a verdict"
t_assert_contains "$(_rerun 'No linux script test suites ran successfully\n' 1)" "rc=1" "no suite ran"

t_case "with no suite named it refuses"
t_assert_eq 2 "$(t_rc bash "${_work}/tests/rerun-host-red.sh")"

_as() {  # <uid> <owner uid>: the script's run under that identity, its temp home under ${_work}
  rm -f "${_work}/setpriv" "${_work}/only"
  PATH="${_work}/bin:${PATH}" TMPDIR="${_work}" FAKE_UID="$1" FAKE_OWNER="$2" \
    bash "${_work}/tests/rerun-host-red.sh" test-a.sh >/dev/null 2>&1
}

t_case "started as root on another user's checkout, it runs as that user"
: > "${_work}/report"
_as 0 1234
t_assert_contains "$(cat "${_work}/setpriv")" "--reuid=1234 --regid=4242 --clear-groups env HOME="
t_assert_contains "$(cat "${_work}/setpriv")" "rerun-host-red.sh test-a.sh"
t_assert_fails test -e "${_work}/only"

t_case "a rootless engine shows the checkout as root's, and the image's own user runs the suites"
FAKE_IMAGE_UID=1001 _as 0 0
t_assert_contains "$(cat "${_work}/setpriv")" "--reuid=1001 --regid=1001"
t_assert_contains "$(cat "${_work}/setpriv")" "GIT_CONFIG_KEY_0=safe.directory"
_as 0 0
t_assert_contains "$(cat "${_work}/setpriv")" "--reuid=1000 --regid=1000" "an image without that user still leaves root"

t_case "without root it stays who it is"
_as 1234 1234
t_assert_fails test -e "${_work}/setpriv"
t_assert_ok test -e "${_work}/only"

t_summary
