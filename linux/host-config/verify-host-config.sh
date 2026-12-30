#!/usr/bin/env bash
# Live vs canonical host config; warn-only unless --strict, since CI runners and fresh hosts lack the live files. --reclaim checks only the daily reclaim.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIVE_TOML="${HOME}/.config/buildkit/buildkitd.toml"
LIVE_DROPIN="${HOME}/.config/systemd/user/buildkit.service.d/override.conf"
STRICT=0; [ "${1:-}" = "--strict" ] && STRICT=1
UNITS="${HOME}/.config/systemd/user"
DRIFT=0

# shellcheck source=prefix-common.sh
source "${HERE}/prefix-common.sh"

note() { echo "NOTE: $*"; DRIFT=1; }

# Names each part of the daily reclaim this host lacks: docs/automatic-reclaim.md#on-a-new-host
check_reclaim() {
  local unit="${UNITS}/reclaim-build-space.service" timer script result linger settings="${HOME}/.claude/settings.json"
  if [ ! -f "${unit}" ]; then
    note "no daily disk reclaim on this host — bash ${HERE}/apply-host-config.sh --reclaim-only"
  else
    script="$(sed -n 's/^ExecStart=.* bash \([^ ]*\) --agent$/\1/p' "${unit}")"
    if [ -z "${script}" ] || ! grep -q -e ' --agent)' "${script}" 2>/dev/null; then
      note "the daily disk reclaim runs an older command or a missing script — bash ${HERE}/apply-host-config.sh --reclaim-only"
    fi
    result="$(systemctl --user show -p Result --value reclaim-build-space.service 2>/dev/null)"
    case "${result}" in ''|success) ;; *) note "the last daily disk reclaim ended with ${result} — journalctl --user -u reclaim-build-space.service" ;; esac
  fi
  for timer in reclaim-build-space.timer reclaim-rust-trees.timer; do
    [ "$(systemctl --user is-enabled "${timer}" 2>/dev/null)" != enabled ] || continue
    note "${timer} is not enabled — systemctl --user enable --now ${timer}"
  done
  linger="$(loginctl show-user "$(id -un)" -p Linger --value 2>/dev/null)"
  # WSL has no sign-out; its session lives as long as the distribution.
  case "${linger} $(uname -r)" in
    no*[Mm]icrosoft*) ;;
    no*) note "the timers stop when you sign out — sudo loginctl enable-linger $(id -un)" ;;
  esac
  if [ -f "${settings}" ] && ! grep -q -F -e 'reclaim-build-space.sh --agent' "${settings}"; then
    note "agents have no permission for the reclaim here; the owner pastes it from docs/automatic-reclaim.md#on-a-new-host"
  fi
}
if [ "${1:-}" = --reclaim ]; then check_reclaim; exit 0; fi

_render_dir="$(mktemp -d)"
trap 'rm -rf "${_render_dir}"' EXIT

check() { # check <repo-file> <live-file>
  local src="${HERE}/$1" dst="$2"
  render_host_config "${src}" "${_render_dir}/$1"; src="${_render_dir}/$1"
  if [ ! -f "${dst}" ]; then
    echo "NOTE: ${dst} absent (fresh host / CI runner?) — apply-host-config.sh installs it."
    DRIFT=1
    return
  fi
  if diff -q "${dst}" "${src}" >/dev/null 2>&1; then
    echo "in sync: ${dst}"
  else
    echo "DRIFT: ${dst} differs from linux/host-config/$1 —"
    diff -u "${src}" "${dst}" | sed 's/^/  /' | head -30
    echo "  (live wins silently today; reconcile via apply-host-config.sh or update the repo copy)"
    DRIFT=1
  fi
}

check "buildkitd.toml" "${LIVE_TOML}"
check "buildkit.service-override.conf" "${LIVE_DROPIN}"
check "reclaim-build-space.service" "${HOME}/.config/systemd/user/reclaim-build-space.service"
check "reclaim-build-space.timer" "${HOME}/.config/systemd/user/reclaim-build-space.timer"
check "reclaim-rust-trees.service" "${HOME}/.config/systemd/user/reclaim-rust-trees.service"
check "reclaim-rust-trees.timer" "${HOME}/.config/systemd/user/reclaim-rust-trees.timer"
check_reclaim

# A unit file proves a rootless stack, so these fail without --strict; CI runners have none.
FAIL=0
fail() { echo "FAIL: $*" >&2; FAIL=1; }
for _u in containerd.service buildkit.service; do
  [ -f "${UNITS}/${_u}" ] || continue
  if [ "$(systemctl --user is-enabled "${_u}" 2>/dev/null)" != enabled ]; then
    fail "${_u} is installed but not enabled, so after a restart the chain finds no buildkit host — fix: systemctl --user enable --now ${_u}"
  fi
  systemctl --user is-active --quiet "${_u}" || fail "${_u} is not active — fix: systemctl --user enable --now ${_u}"
done
# Rootless container networking execs the host's iptables; docs/linux-host-setup.md#b3c-install-rootless-into-homelocal-no-sudo
if [ -f "${UNITS}/containerd.service" ] && ! command -v iptables >/dev/null 2>&1; then
  fail "iptables is not on PATH, so a container start fails with \"failed to locate iptables\" — fix: sudo apt install iptables"
fi

if [ "${FAIL}" = "1" ] || { [ "${DRIFT}" = "1" ] && [ "${STRICT}" = "1" ]; }; then
  exit 1
fi
exit 0
