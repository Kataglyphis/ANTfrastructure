#!/usr/bin/env bash
# check-disk-floor.sh's refusal after the cleanup, over a fake df; not covered: GitHub's annotation rendering and the re-run, which disk-refusal-selftest.yml proves on a real run.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/test-workspace-fixture.sh
source "${TESTS_DIR}/test-workspace-fixture.sh"
declare _work
t_fixture_workspace_init _work || exit 1
CHECK="${TESTS_DIR}/../../../.github/actions/prepare-linux-ci-host/check-disk-floor.sh"
mkdir -p "${_work}/bin"
# shellcheck disable=SC2016
printf '#!/bin/sh\nprintf " Avail\\n%%s\\n" "${FAKE_AVAIL}"\n' > "${_work}/bin/df"
chmod +x "${_work}/bin/df"
_check() { PATH="${_work}/bin:${PATH}" FAKE_AVAIL="$1" bash "${CHECK}" "$2" 2>"${_work}/err"; }

t_case "below min-free-gb after the cleanup, the check refuses with the retry's exact title, exit 3, naming the free space and the floor"
_check 19G 110 >/dev/null
t_assert_eq "3" "$?"
t_assert_contains "$(cat "${_work}/err")" "::error title=runner-disk-refusal::19G free on this runner after the cleanup, floor 110G"

t_case "at or above min-free-gb the check passes and says how much is free"
_check 110G 110 >/dev/null
t_assert_eq "0" "$?"
t_assert_contains "$(_check 122G 110)" "122G free after the cleanup, floor 110G"
_check 122G 110 >/dev/null
t_assert_eq "0" "$?"
t_assert_no_grep "${_work}/err" 'runner-disk-refusal'

t_case "min-free-gb 0 turns the refusal off, for a small image"
_check 1G 0 >/dev/null
t_assert_eq "0" "$?"

t_case "a bad floor or an unreadable disk fails instead of guessing, and is no refusal"
_check 122G nine >/dev/null
t_assert_eq "1" "$?"
_check "" 110 >/dev/null
t_assert_eq "1" "$?"
t_assert_no_grep "${_work}/err" 'runner-disk-refusal'

t_summary
