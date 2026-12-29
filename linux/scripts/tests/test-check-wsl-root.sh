#!/usr/bin/env bash
# check-wsl-root.sh over fake disk tools: it repairs only a root that recorded errors and is read-only. Not covered: the kernel's own read-only switch.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: linux/host-config/check-wsl-root.sh
SUBJECT="${TESTS_DIR}/../../host-config/check-wsl-root.sh"
_WORK="$(mktemp -d)"
trap 'rm -rf "${_WORK}"' EXIT
mkdir -p "${_WORK}/bin" "${_WORK}/proc" "${_WORK}/shm"
_fake() { { printf '#!/usr/bin/env bash\n'; cat; } > "${_WORK}/bin/$1"; chmod +x "${_WORK}/bin/$1"; }
_fake findmnt <<< 'echo /dev/sdq'
_fake tune2fs <<< '[ -z "${FAKE_ERRORS}" ] || echo "FS Error count:           ${FAKE_ERRORS}"'
_fake systemctl <<< 'exit 1'
_fake sync <<< 'exit 0'
# The switch to read-only shows up while the script waits.
_fake sleep <<< '[ "${FAKE_STUCK:-}" = yes ] || echo "/dev/sdq / ext4 ro,relatime 0 0" > "${WSL_ROOT_CHECK_PROC}/mounts"'
_fake e2fsck <<< 'echo "$*" >> "${FAKE_CALLS}"; exit "${FAKE_RC}"'

# <recorded errors> <e2fsck rc> [args...]: rc of the script; its output in out, e2fsck's arguments in calls.
_check() {
  local errors="$1" rc="$2"; shift 2
  : > "${_WORK}/calls"; : > "${_WORK}/proc/sysrq-trigger"
  echo "/dev/sdq / ext4 rw,relatime 0 0" > "${_WORK}/proc/mounts"
  PATH="${_WORK}/bin:${PATH}" FAKE_ERRORS="${errors}" FAKE_RC="${rc}" FAKE_CALLS="${_WORK}/calls" \
    WSL_ROOT_CHECK_PROC="${_WORK}/proc" WSL_ROOT_CHECK_SCRATCH="${_WORK}/shm" bash "${SUBJECT}" "$@" > "${_WORK}/out" 2>&1
  echo "$?"
}

t_case "a root without recorded errors is left alone, asked to repair or not"
t_assert_eq 0 "$(_check '' 0 --repair)" "a file system that never failed has no such line"
t_assert_eq 0 "$(_check 0 0 --repair)"
t_assert_eq "" "$(cat "${_WORK}/calls" "${_WORK}/proc/sysrq-trigger")"

t_case "without --repair recorded errors are only reported"
t_assert_eq 3 "$(_check 3 0)"
t_assert_contains "$(cat "${_WORK}/out")" "/dev/sdq: 3 error(s) recorded"
t_assert_eq "" "$(cat "${_WORK}/calls" "${_WORK}/proc/sysrq-trigger")"

t_case "--repair turns the root read-only and runs the safe repair"
t_assert_eq 0 "$(_check 3 1 --repair)" "1 means repaired"
t_assert_eq u "$(cat "${_WORK}/proc/sysrq-trigger")"
t_assert_eq "-f -p /dev/sdq" "$(cat "${_WORK}/calls")"
t_assert_eq 0 "$(_check 3 2 --repair)" "2 means repaired, restart needed"

t_case "damage the safe repair may not mend fails"
t_assert_eq 4 "$(_check 3 4 --repair)"

t_case "a root that stays writable is never checked"
t_assert_eq 4 "$(FAKE_STUCK=yes _check 3 0 --repair)"
t_assert_eq "" "$(cat "${_WORK}/calls")"

t_case "an unknown argument is refused"
t_assert_eq 2 "$(_check 3 0 --force)"

t_summary
