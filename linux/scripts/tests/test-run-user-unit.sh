#!/usr/bin/env bash
# run-user-unit.sh must hand the caller's PATH and argv to systemd-run intact; real unit lifecycles are outside this fixture.
set -uo pipefail
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SCRIPT="${TESTS_DIR}/../run-user-unit.sh"

WORK="$(t_mktemp -d)"
mkdir -p "${WORK}/bin" "${WORK}/tools"
printf '#!/bin/sh\nfor a in "$@"; do printf "%%s\\n" "$a"; done > "%s/argv"\n' "${WORK}" > "${WORK}/bin/systemd-run"
printf '#!/bin/sh\nexit 0\n' > "${WORK}/bin/systemctl"
chmod +x "${WORK}/bin/systemd-run" "${WORK}/bin/systemctl"
CALLER_PATH="${WORK}/bin:${WORK}/tools:${PATH}"

run() { PATH="${CALLER_PATH}" bash "${SCRIPT}" "$@"; }

t_case "the unit inherits the caller's PATH, bound and working directory"
run --unit ut-1 --max 60 --dir "${WORK}" -- bash -c 'echo "$UNIT_MARK"'
ARGV="$(cat "${WORK}/argv")"
t_assert_contains "${ARGV}" "PATH=${CALLER_PATH}" "PATH is forwarded, so ~/.local/bin tools resolve inside the unit"
t_assert_contains "${ARGV}" "--unit=ut-1" "the unit is named"
t_assert_contains "${ARGV}" "RuntimeMaxSec=60" "the unit is bounded"
run --unit ut-3 --max 14h -- true
t_assert_contains "$(cat "${WORK}/argv")" "RuntimeMaxSec=14h" "a systemd time span is accepted"
t_assert_contains "${ARGV}" "--working-directory=${WORK}" "the working directory is explicit"
t_assert_contains "${ARGV}" "--expand-environment=no" "systemd does not expand the command's dollar signs"
t_assert_contains "${ARGV}" 'echo "$UNIT_MARK"' "the command reaches systemd-run verbatim"

t_case "--wait collects the unit and --env adds variables"
run --unit ut-2 --max 5 --wait --env A=b -- true
ARGV="$(cat "${WORK}/argv")"
t_assert_contains "${ARGV}" "--wait" "--wait blocks"
t_assert_contains "${ARGV}" "--collect" "a waited unit is collected"
t_assert_contains "${ARGV}" "A=b" "extra environment is passed"

t_case "malformed calls refuse with status 2 before starting anything"
: > "${WORK}/argv"
t_assert_rc 2 run --max 5 -- true
t_assert_rc 2 run --unit x --max 0 -- true
t_assert_rc 2 run --unit x --max 5x -- true
t_assert_rc 2 run --unit x --max 5
t_assert_rc 2 run --unit x --max 5 --env notakeyvalue -- true
t_assert_rc 2 run --unit x --max 5 --dir "${WORK}/missing" -- true
t_assert_eq "0" "$(t_count_lines "${WORK}/argv")" "no refused call reached systemd-run"

t_summary
