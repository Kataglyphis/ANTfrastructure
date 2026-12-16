#!/usr/bin/env bash
# The installer enables an installed-but-disabled rootless unit and verify-host-config.sh fails on one; systemctl is stubbed, no real unit is touched.
set -u
source "$(dirname "${BASH_SOURCE[0]}")/test-harness.sh"
HOST_CONFIG="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../host-config" && pwd)"
INSTALLER="${HOST_CONFIG}/install-nerdctl-full.sh"
VERIFIER="${HOST_CONFIG}/verify-host-config.sh"

t_skip_unless "POSIX symlinks for the shadow PATH" t_posix_symlinks
SHADOW="$(t_shadow_path systemctl iptables pgrep buildctl nerdctl)"
STUBS="$(t_mktemp -d)"
cat > "${STUBS}/systemctl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${STUB_LOG}"
[ "$1" = --user ] && shift
case "$1" in
  is-enabled) if [ -e "${STUB_STATE}/enabled-$2" ]; then echo enabled; else echo disabled; exit 1; fi ;;
  is-active) [ "$2" = --quiet ] && shift; [ -e "${STUB_STATE}/active-$2" ] ;;
  enable)
    [ ! -e "${STUB_STATE}/enable-fails" ] || exit 1
    shift; [ "$1" = --now ] && shift
    for u in "$@"; do touch "${STUB_STATE}/enabled-${u}" "${STUB_STATE}/active-${u}"; done ;;
  *) exit 0 ;;
esac
EOF
printf '#!/bin/sh\nexit 1\n' > "${STUBS}/pgrep"
printf '#!/bin/sh\nexit 1\n' > "${STUBS}/buildctl"
chmod +x "${STUBS}"/*

# new_host <units...>: a fresh HOME holding those rootless units on a $HOME/.local prefix that already runs 9.9.9.
new_host() {
  H="$(t_mktemp -d)"; STATE="$(t_mktemp -d)"; LOG="${H}/systemctl.log"; : > "${LOG}"
  mkdir -p "${H}/.config/systemd/user" "${H}/.local/bin"
  printf '#!/bin/sh\necho "nerdctl version 9.9.9"\n' > "${H}/.local/bin/nerdctl"
  chmod +x "${H}/.local/bin/nerdctl"
  local u
  for u in "$@"; do
    printf '[Service]\nExecStart=%s/.local/bin/containerd-rootless.sh\n' "${H}" > "${H}/.config/systemd/user/${u}"
  done
}
state() { local u; for u in "$@"; do touch "${STATE}/${u}"; done; }
host_env() {
  env HOME="${H}" PATH="${H}/.local/bin:${STUBS}:${SHADOW}" STUB_LOG="${LOG}" STUB_STATE="${STATE}" \
    CROSS_CHAIN_PIDFILE="${H}/no-chain.pid" NERDCTL_VERSION=9.9.9 "$@"
}
install_run() { OUT="$(host_env "$@" bash "${INSTALLER}" 2>&1)"; RC=$?; }
verify_run() { OUT="$(host_env bash "${VERIFIER}" 2>&1)"; RC=$?; }

t_case "the installer enables and starts an installed but disabled buildkit.service"
new_host containerd.service buildkit.service; state enabled-containerd.service
install_run NERDCTL_INSTALL_CONFIRM=1
t_assert_eq 0 "${RC}" "the same-version run succeeds: ${OUT}"
t_assert_grep "${LOG}" '^--user enable --now buildkit.service$'
t_assert_no_grep "${LOG}" '^--user enable .*containerd'
t_assert_ok test -e "${STATE}/enabled-buildkit.service"

t_case "a dry run names the disabled unit and the fix, and enables nothing"
new_host containerd.service buildkit.service
install_run
t_assert_eq 0 "${RC}" "the dry run succeeds"
t_assert_contains "${OUT}" "containerd.service buildkit.service not enabled" "both disabled units are named"
t_assert_contains "${OUT}" "systemctl --user enable --now containerd.service buildkit.service" "the fix is named"
t_assert_no_grep "${LOG}" '^--user enable'

t_case "enabled units are left alone"
new_host containerd.service buildkit.service; state enabled-containerd.service enabled-buildkit.service
install_run NERDCTL_INSTALL_CONFIRM=1
t_assert_eq 0 "${RC}" "the run succeeds"
t_assert_no_grep "${LOG}" '^--user enable'

t_case "a unit that is not installed is not enabled"
new_host containerd.service
install_run NERDCTL_INSTALL_CONFIRM=1
t_assert_eq 0 "${RC}" "the run succeeds"
t_assert_grep "${LOG}" '^--user enable --now containerd.service$'

t_case "a failed enable stops the installer with the command to run"
new_host containerd.service buildkit.service; state enabled-containerd.service
state enable-fails
install_run NERDCTL_INSTALL_CONFIRM=1
t_assert_eq 1 "${RC}" "the run fails"
t_assert_contains "${OUT}" "could not enable buildkit.service; run: systemctl --user enable --now buildkit.service" "the fix is named"

stub_iptables() { printf '#!/bin/sh\nexit 0\n' > "${H}/.local/bin/iptables"; chmod +x "${H}/.local/bin/iptables"; }

t_case "the host check fails on an installed but disabled buildkit.service, naming the fix"
new_host containerd.service buildkit.service; stub_iptables
state enabled-containerd.service active-containerd.service active-buildkit.service
verify_run
t_assert_eq 1 "${RC}" "the check fails without --strict"
t_assert_contains "${OUT}" "FAIL: buildkit.service is installed but not enabled" "the unit is named"
t_assert_contains "${OUT}" "fix: systemctl --user enable --now buildkit.service" "the fix is named"
t_assert_fails grep -q -e "FAIL: containerd" <<<"${OUT}"

t_case "the host check fails on an enabled but inactive buildkit.service"
new_host containerd.service buildkit.service; stub_iptables
state enabled-containerd.service active-containerd.service enabled-buildkit.service
verify_run
t_assert_eq 1 "${RC}" "the check fails"
t_assert_contains "${OUT}" "FAIL: buildkit.service is not active" "the inactive unit is named"

t_case "the host check fails when a rootless host has no iptables"
new_host containerd.service buildkit.service
state enabled-containerd.service active-containerd.service enabled-buildkit.service active-buildkit.service
verify_run
t_assert_eq 1 "${RC}" "the check fails"
t_assert_contains "${OUT}" "fix: sudo apt install iptables" "the fix is named"

t_case "a healthy rootless host passes the unit and iptables checks"
new_host containerd.service buildkit.service; stub_iptables
state enabled-containerd.service active-containerd.service enabled-buildkit.service active-buildkit.service
verify_run
t_assert_eq 0 "${RC}" "the check passes: ${OUT}"
t_assert_fails grep -q -e "FAIL:" <<<"${OUT}"

t_case "a host without rootless units (a CI runner) is not failed"
new_host
verify_run
t_assert_eq 0 "${RC}" "the check passes"
t_assert_fails grep -q -e "FAIL:" <<<"${OUT}"

t_summary
