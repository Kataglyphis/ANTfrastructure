#!/usr/bin/env bash
# select-disk-cleanup.sh's mode verdicts over a fake df, and the order of the action's disk steps; not covered: whether the floor still fits the image, which the speed probe measures. The refusal is check-disk-floor.sh's: test-check-disk-floor.sh.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/test-workspace-fixture.sh
source "${TESTS_DIR}/test-workspace-fixture.sh"
declare _work
t_fixture_workspace_init _work || exit 1
SELECT="${TESTS_DIR}/../../../.github/actions/prepare-linux-ci-host/select-disk-cleanup.sh"
mkdir -p "${_work}/bin"
# shellcheck disable=SC2016
printf '#!/bin/sh\nprintf " Avail\\n%%s\\n" "${FAKE_AVAIL}"\n' > "${_work}/bin/df"
chmod +x "${_work}/bin/df"
_select() { PATH="${_work}/bin:${PATH}" FAKE_AVAIL="$1" bash "${SELECT}" "$2" "$3" 2>"${_work}/err"; }

t_case "fast stays fast at or above the floor"
t_assert_eq "fast" "$(_select 122G fast 100)"
t_assert_eq "fast" "$(_select 100G fast 100)"

t_case "fast becomes the full cleanup below the floor"
t_assert_eq "true" "$(_select 72G fast 100)"
t_assert_eq "true" "$(_select 99G fast 100)"

t_case "an explicit mode is the caller's, whatever the free space"
t_assert_eq "false" "$(_select 50G false 100)"
t_assert_eq "true" "$(_select 500G true 100)"

# Changed 2026-12-09: the refusal moved out of the selection, so below 110 GB it picks a mode and never refuses.
t_case "the selection never refuses: below the old floor it still picks the mode"
_select 19G fast 100 >/dev/null
t_assert_eq "0" "$?"
t_assert_no_grep "${_work}/err" 'runner-disk-refusal'
t_assert_eq "true" "$(_select 19G fast 100)"
t_assert_eq "false" "$(_select 19G false 100)"

t_case "a bad floor or an unreadable disk fails instead of guessing, and is no refusal"
_select 122G fast nine >/dev/null
t_assert_eq "1" "$?"
_select "" fast 100 >/dev/null
t_assert_eq "1" "$?"
t_assert_no_grep "${_work}/err" 'runner-disk-refusal'

t_case "the action runs each cleanup on the selected mode, not its input"
ACTION="${TESTS_DIR}/../../../.github/actions/prepare-linux-ci-host/action.yml"
t_assert_contains "$(cat "${ACTION}")" "if: steps.disk-cleanup.outputs.mode == 'true'"
t_assert_contains "$(cat "${ACTION}")" "if: steps.disk-cleanup.outputs.mode == 'fast'"

t_case "the self-test's failing proof never runs on develop, where the watch would read it as red"
_selftest="${TESTS_DIR}/../../../.github/workflows/disk-refusal-selftest.yml"
t_assert_eq "2" "$(grep -c -F -e "inputs.prove && github.ref != 'refs/heads/develop'" "${_selftest}")"

t_case "the cleanup runs, then the free-disk check, then the pull, unless early-pull.sh starts the pull first"
_steps="$(grep -E -e '^    - name: ' "${ACTION}" | sed -e 's/^    - name: //' | tr '\n' '|')"
t_assert_eq "Check the prologue inputs|Resolve the container image|Select the disk cleanup|Raise docker's parallel layer downloads|Log in to the container registry (before the pull)|Decide whether the pull may run beside the cleanup|Start the image pull beside the cleanup|Mark the cleanup start|Free disk space on host|Free disk space on host (fast)|Mark the cleanup end|Check the free disk against min-free-gb|Start the image pull in the background|Checkout|Log in to the container registry|Pull the container image|Wait for the image pull|Report the free disk after the pull|" "${_steps}"

t_case "the check runs in every cleanup mode, refuses through its own step, and is not wrapped to swallow the status"
_check_block="$(awk '/^    - name: Check the free disk against min-free-gb$/ { f = 1 } f && /^    - name: / && !/Check the free disk/ { exit } f' "${ACTION}")"
t_assert_eq "      if: steps.early.outputs.early != 'true'" "$(grep -F -e 'if:' <<< "${_check_block}" | tr -d '\r')" "only an early pull, whose verdict counted the same floor, skips it"
t_assert_eq 'bash "${GITHUB_ACTION_PATH}/check-disk-floor.sh" "${MIN_FREE_GB}"' "$(sed -n 's/^      run: //p' <<< "${_check_block}")"

t_case "the selection's status is kept: its mode is assigned before the echo"
t_assert_contains "$(cat "${ACTION}")" 'mode="$(bash "${GITHUB_ACTION_PATH}/select-disk-cleanup.sh" "${FREE_DISK_SPACE}" "${FAST_FLOOR_GB}")"'
t_assert_no_grep "${ACTION}" 'echo "mode=[$]\('

t_case "the full cleanup takes docker-images when no pull runs beside it, and the fast cleanup keeps its settings"
_full_block="$(awk '/^    - name: Free disk space on host$/ { f = 1 } f && /^    - name: / && !/Free disk space on host$/ { exit } f' "${ACTION}")"
t_assert_contains "${_full_block}" "docker-images: \${{ steps.early.outputs.early != 'true' }}"
_fast_block="$(awk '/^    - name: Free disk space on host \(fast\)$/ { f = 1 } f && /^    - name: / && !/\(fast\)$/ { exit } f' "${ACTION}")"
t_assert_contains "${_fast_block}" "docker-images: false"

t_case "the fast floor defaults to 100 GB: at 90 the x86-64-v3 image left build jobs out of disk"
t_assert_eq "    default: '100'" "$(awk '/^  fast-floor-gb:/ { f = 1; next } f && /^    default:/ { print; exit }' "${ACTION}" | tr -d '\r')"

t_case "the refusal floor (min-free-gb) defaults to 110 GB"
t_assert_eq "    default: '110'" "$(awk '/^  min-free-gb:/ { f = 1; next } f && /^    default:/ { print; exit }' "${ACTION}" | tr -d '\r')"

t_case "the free disk is reported after both pull steps, by a step that cannot fail the job"
_steps="$(grep -n -E -e '- name: ' "${ACTION}" | tail -3)"
t_assert_contains "$(sed -n 1p <<< "${_steps}")" "Pull the container image"
t_assert_contains "$(sed -n 2p <<< "${_steps}")" "Wait for the image pull"
t_assert_contains "$(sed -n 3p <<< "${_steps}")" "Report the free disk after the pull"
t_assert_contains "$(cat "${ACTION}")" '        echo "free disk after the image pull (df -BG /): $(df -BG / | tail -n 1)" || true'

t_summary
