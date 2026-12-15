#!/usr/bin/env bash
# autopilot-autostart.sh against stub systemctl, loginctl, git and nerdctl; not covered: a real boot, real linger or systemd parsing the unit.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
AS="${TESTS_DIR}/../../host-config/autopilot-autostart.sh"
work="$(t_mktemp -d)"
stubs="${work}/stubs"
tools="${work}/tools"
mkdir -p "${stubs}" "${tools}"

cat > "${stubs}/systemctl" <<'EOF'
#!/usr/bin/env bash
printf 'systemctl %s\n' "$*" >> "${CALLS}"
case "$*" in
  *show-environment*) exit "${SC_MANAGER:-0}" ;;
  *is-active*) exit "${SC_ACTIVE:-3}" ;;
  *is-enabled*) echo enabled ;;
esac
exit 0
EOF
cat > "${stubs}/loginctl" <<'EOF'
#!/usr/bin/env bash
printf 'loginctl %s\n' "$*" >> "${CALLS}"
case "$1" in
  show-user) cat "${LINGER_FILE}" ;;
  enable-linger) [ "${LC_ENABLE_OK:-1}" = 1 ] || exit 1; echo yes > "${LINGER_FILE}" ;;
esac
EOF
cat > "${stubs}/git" <<'EOF'
#!/usr/bin/env bash
printf 'git %s\n' "$*" >> "${CALLS}"
[ "$1" = -C ] && shift 2
case "$1 ${2:-}" in
  "rev-parse --is-inside-work-tree") exit "${GIT_INSIDE:-0}" ;;
  "rev-parse --short") echo abc1234 ;;
  "status "*) printf '%s' "${GIT_DIRTY:-}"; exit "${GIT_STATUS_RC:-0}" ;;
  "fetch "*) exit "${GIT_FETCH_RC:-0}" ;;
  "worktree add") mkdir -p "$5/linux/scripts" && : > "$5/linux/scripts/chain-autopilot.sh" ;;
esac
exit 0
EOF
t_write_exec_stub "${tools}/nerdctl"
chmod +x "${stubs}"/*

# fresh: a new home with a runner checkout, linger on and an idle unit.
fresh() {
  export HOME="${work}/home.$1" XDG_CONFIG_HOME="${work}/home.$1/.config"
  export CALLS="${HOME}/calls" LINGER_FILE="${HOME}/linger"
  RUNNER="${HOME}/ap-runner" STATE="${HOME}/ap-runner/logs/autopilot"
  UNIT="${XDG_CONFIG_HOME}/systemd/user/chain-autopilot.service"
  mkdir -p "${RUNNER}/linux/scripts"
  : > "${RUNNER}/linux/scripts/chain-autopilot.sh"
  : > "${CALLS}"
  echo yes > "${LINGER_FILE}"
  unset SC_MANAGER SC_ACTIVE LC_ENABLE_OK GIT_INSIDE GIT_DIRTY GIT_STATUS_RC GIT_FETCH_RC
}
run_as() { PATH="${stubs}:${tools}:${PATH}" bash "${AS}" "$@" 2>&1; }
calls() { cat "${CALLS}"; }

t_case "install writes a unit that restarts only on failure, with a growing delay, and skips a stopped loop"
fresh unit
out="$(run_as --install --arches arm64)"; rc=$?
t_assert_eq 0 "${rc}" "${out}"
body="$(cat "${UNIT}" 2>/dev/null)"
t_assert_contains "${body}" "ExecStart=/usr/bin/env bash ${RUNNER}/linux/scripts/chain-autopilot.sh run --arches arm64 --state-dir ${STATE}"
t_assert_contains "${body}" "Restart=on-failure"
t_assert_contains "${body}" "RestartSec=5min"
t_assert_contains "${body}" "RestartMaxDelaySec=1h"
t_assert_contains "${body}" "ConditionPathExists=!${STATE}/stop"
t_assert_contains "${body}" "ExecStartPre=/usr/bin/env bash "
t_assert_contains "${body}" "--refresh --runner ${RUNNER} --state-dir ${STATE} --remote origin --branch develop"
t_assert_contains "${body}" "WantedBy=default.target"
t_assert_contains "${body}" "After=containerd.service buildkit.service rootless-binfmt.service"

t_case "install reloads, enables and starts without blocking"
t_assert_contains "$(calls)" "systemctl --user daemon-reload"
t_assert_contains "$(calls)" "systemctl --user enable chain-autopilot.service"
t_assert_contains "$(calls)" "systemctl --user start --no-block chain-autopilot.service"

t_case "without --arches the loop keeps its own rotation"
fresh defaults
run_as --install >/dev/null
t_assert_contains "$(cat "${UNIT}")" "chain-autopilot.sh run --state-dir ${STATE}"

t_case "the unit keeps the caller's PATH, escaped for systemd"
fresh path
PATH="/opt/a%b:/opt/q\"x:${PATH}" run_as --install >/dev/null
t_assert_contains "$(cat "${UNIT}")" 'Environment="PATH='"${stubs}:${tools}:"'/opt/a%%b:/opt/q\"x:'

t_case "a running unit is not restarted: that would kill its chain"
fresh active
export SC_ACTIVE=0
out="$(run_as --install)"
t_assert_fails grep -qE 'start|restart' <<<"$(calls | grep -v show-environment)"
t_assert_contains "${out}" "the new unit applies after chain-autopilot.sh stop"

t_case "install clears a stop request, so the enabled unit is not skipped"
fresh stop
mkdir -p "${STATE}" && : > "${STATE}/stop"
run_as --install >/dev/null
t_assert_eq absent "$([ -e "${STATE}/stop" ] && echo present || echo absent)"

t_case "linger off: install turns it on, and fails loudly with the fix when it cannot"
fresh linger
echo no > "${LINGER_FILE}"
t_assert_eq 0 "$(t_rc run_as --install)"
t_assert_contains "$(calls)" "loginctl enable-linger"
fresh nolinger
echo no > "${LINGER_FILE}"
export LC_ENABLE_OK=0
out="$(run_as --install)"; rc=$?
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "fix: sudo loginctl enable-linger"
t_assert_eq absent "$([ -e "${UNIT}" ] && echo present || echo absent)" "no unit without linger"

t_case "install refuses without a user manager, without nerdctl, and on a bad arch or path"
fresh refusals
export SC_MANAGER=1
t_assert_eq 1 "$(t_rc run_as --install)"
unset SC_MANAGER
t_assert_contains "$(PATH="${stubs}:/usr/bin:/bin" bash "${AS}" --install 2>&1)" "nerdctl is not on PATH"
t_assert_eq 2 "$(t_rc run_as --install --arches sparc)"
t_assert_eq 1 "$(t_rc run_as --install --runner relative/dir)"
t_assert_eq 1 "$(t_rc run_as --install --state-dir "/tmp/a b")"
t_assert_eq 1 "$(t_rc run_as --install --state-dir "/tmp/a%b")"
t_assert_eq absent "$([ -e "${UNIT}" ] && echo present || echo absent)" "no unit after a refusal"

t_case "a missing runner is added as a worktree of this checkout at the remote branch"
fresh newrunner
rm -rf "${RUNNER}"
t_assert_eq 0 "$(t_rc run_as --install)"
t_assert_contains "$(calls)" "fetch -q origin develop"
t_assert_contains "$(calls)" "worktree add -q --detach ${RUNNER} FETCH_HEAD"
fresh notgit
export GIT_INSIDE=1
t_assert_contains "$(run_as --install)" "is not a git checkout"

t_case "refresh: a clean runner is fetched, then detached at the fetched tip"
fresh refresh
out="$(run_as --refresh)"; rc=$?
t_assert_eq 0 "${rc}" "${out}"
t_assert_eq "status fetch checkout" "$(calls | sed -n 's/^git -C [^ ]* \(status\|fetch\|checkout\).*/\1/p' | paste -sd' ' -)"
t_assert_contains "$(calls)" "checkout -q --detach FETCH_HEAD"

t_case "refresh refuses a dirty runner, a failed fetch and a held lock, and moves nothing"
fresh dirty
export GIT_DIRTY=" M linux/scripts/chain-autopilot.sh"
t_assert_contains "$(run_as --refresh)" "has local changes"
t_assert_fails grep -q checkout "${CALLS}"
fresh nofetch
export GIT_FETCH_RC=128
t_assert_eq 1 "$(t_rc run_as --refresh)"
t_assert_fails grep -q checkout "${CALLS}"
fresh nostatus
export GIT_STATUS_RC=128
t_assert_eq 1 "$(t_rc run_as --refresh)"
t_assert_fails grep -q fetch "${CALLS}"
fresh locked
mkdir -p "${STATE}"
exec 8>> "${STATE}/lock"
flock -n 8
t_assert_contains "$(run_as --refresh)" "another autopilot holds"
exec 8>&-
t_assert_fails grep -q '^git' "${CALLS}"

t_case "uninstall disables and removes the unit and never stops a running loop"
fresh uninstall
run_as --install >/dev/null
: > "${CALLS}"
export SC_ACTIVE=0
out="$(run_as --uninstall)"
t_assert_eq absent "$([ -e "${UNIT}" ] && echo present || echo absent)"
t_assert_contains "$(calls)" "systemctl --user disable chain-autopilot.service"
t_assert_fails grep -qE 'systemctl --user (stop|kill)' "${CALLS}"
t_assert_contains "${out}" "still runs"

t_case "status names the stop request that keeps the unit from starting"
fresh status
mkdir -p "${STATE}" && : > "${STATE}/stop"
t_assert_contains "$(run_as)" "asked: the unit will not start"

t_summary
