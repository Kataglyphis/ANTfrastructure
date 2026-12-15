#!/usr/bin/env bash
# Register in containerd’s persistent rootless namespace; see docs/linux-host-setup.md#the-prerequisites-list-agentsmd-carried.
set -euo pipefail
IFS=$'\n\t'

_binfmt_usage() {
  cat <<'HELP'
Usage: setup-rootless-binfmt.sh [--arches CSV] [--force] [--install-service] [--verify]
Register QEMU in containerd's persistent rootless namespace, without sudo.
  --arches CSV        Target architectures; defaults to the non-host architectures.
  --force             Replace existing registrations.
  --install-service   Install the user service to restore registrations after reboot.
  --verify            Check registrations without changing them.
  --help              Show this help.
HELP
}

# Default arches exclude the host's own: binfmt_misc is consulted for native ELF too. See docs/linux-cross-builds.md#non-amd64-build-hosts
_binfmt_host_arch() {
  case "$(uname -m)" in
    x86_64|amd64)   printf '%s' amd64 ;;
    aarch64|arm64)  printf '%s' arm64 ;;
    riscv64)        printf '%s' riscv64 ;;
    *)              printf '%s' "" ;;
  esac
}

_binfmt_default_arches() {
  local native chain_target out="" sep=""
  native="$(_binfmt_host_arch)"
  for chain_target in amd64 arm64 riscv64; do
    [ "${chain_target}" = "${native}" ] && continue
    out="${out}${sep}${chain_target}"; sep=","
  done
  printf '%s' "${out}"
}
ARCHES="$(_binfmt_default_arches)"
QDIR="${BINFMT_QEMU_DIR:-${HOME}/.local/lib/binfmt}"
BINFMT_IMAGE="${BINFMT_IMAGE:-tonistiigi/binfmt}"
NERDCTL="${NERDCTL_BIN:-nerdctl}"
FORCE=0
INSTALL_SERVICE=0
VERIFY_ONLY=0
BINFMT_NS_WAIT_SECS="${BINFMT_NS_WAIT_SECS:-90}"

while [ $# -gt 0 ]; do
  case "$1" in
    --arches) ARCHES="$2"; shift 2 ;;
    --force) FORCE=1; shift ;;
    --install-service) INSTALL_SERVICE=1; shift ;;
    --verify) VERIFY_ONLY=1; shift ;;
    -h|--help)
      _binfmt_usage; exit 0 ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
done

# arch -> qemu binary name, ELF e_machine magic + mask (little-endian, offset 0)
qemu_bin_for()  { case "$1" in arm64) echo qemu-aarch64 ;; riscv64) echo qemu-riscv64 ;; amd64) echo qemu-x86_64 ;; arm) echo qemu-arm ;; *) return 1 ;; esac; }
elf_magic_for() {
  # \x7fELF, EI_CLASS=2 (64-bit), EI_DATA=1 (LE), e_type=2 (EXEC) at 0x10, e_machine at 0x12
  case "$1" in
    arm64)   printf '\\x7f\\x45\\x4c\\x46\\x02\\x01\\x01\\x00\\x00\\x00\\x00\\x00\\x00\\x00\\x00\\x00\\x02\\x00\\xb7\\x00' ;;
    riscv64) printf '\\x7f\\x45\\x4c\\x46\\x02\\x01\\x01\\x00\\x00\\x00\\x00\\x00\\x00\\x00\\x00\\x00\\x02\\x00\\xf3\\x00' ;;
    # x86-64 (e_machine 0x3e), needed when the build host is not amd64.
    amd64)   printf '\\x7f\\x45\\x4c\\x46\\x02\\x01\\x01\\x00\\x00\\x00\\x00\\x00\\x00\\x00\\x00\\x00\\x02\\x00\\x3e\\x00' ;;
    *) return 1 ;;
  esac
}
elf_mask() { printf '\\xff\\xff\\xff\\xff\\xff\\xff\\xff\\x00\\xff\\xff\\xff\\xff\\xff\\xff\\xff\\xff\\xfe\\xff\\xff\\xff'; }

command -v containerd-rootless-setuptool.sh >/dev/null 2>&1 || {
  echo "ERROR: containerd-rootless-setuptool.sh not found — this script targets rootless containerd/BuildKit." >&2
  exit 1
}

# `-x` also passes a truncated extract, so run the binary. See docs/failure-modes.md
_qemu_usable() {
  [ -x "$1" ] || return 1
  "$1" --version >/dev/null 2>&1
}

_binfmt_read_arches() {
  IFS=',' read -ra _arr <<< "${ARCHES}"
}

extract_emulators() {
  mkdir -p "${QDIR}"
  local need=0 a qb
  _binfmt_read_arches
  for a in "${_arr[@]}"; do
    qb="$(qemu_bin_for "${a}")" || { echo "unsupported arch: ${a}" >&2; exit 2; }
    _qemu_usable "${QDIR}/${qb}" || need=1
  done
  if [ "${need}" = 0 ] && [ "${FORCE}" = 0 ]; then
    echo "[extract] emulators already present in ${QDIR} (use --force to refresh)"
    return 0
  fi
  # A qemu-user binary runs on the host, so the image platform is the host's. See docs/linux-cross-builds.md#non-amd64-build-hosts
  local host_platform; host_platform="linux/$(_binfmt_host_arch)"
  echo "[extract] pulling + unpacking ${BINFMT_IMAGE} (${host_platform}) to ${QDIR}"
  # Global: the EXIT trap runs after this local scope ends, and set -u would kill it.
  _BINFMT_TMP="$(mktemp -d)"
  # Leak-on-error guard: host /tmp accumulates otherwise (EXIT-scoped trap).
  trap 'rm -rf "${_BINFMT_TMP:-}"' EXIT
  local tmp="${_BINFMT_TMP}"
  # Always pull: image save reads only the local store, and inspect cannot tell which platforms are present.
  "${NERDCTL}" pull --platform "${host_platform}" "${BINFMT_IMAGE}" || {
    # Offline with the content already local: let `image save` be the real gate.
    echo "[extract] WARN: pull of ${BINFMT_IMAGE} (${host_platform}) failed; trying the local store" >&2
  }
  "${NERDCTL}" image save --platform "${host_platform}" "${BINFMT_IMAGE}" -o "${tmp}/img.tar"
  mkdir -p "${tmp}/img"; tar -xf "${tmp}/img.tar" -C "${tmp}/img"
  local blob
  for blob in "${tmp}"/img/blobs/sha256/*; do
    # Not grep -q: its early exit SIGPIPEs tar, and pipefail turns the match into a skip.
    tar -tf "${blob}" 2>/dev/null | grep 'usr/bin/qemu-' >/dev/null || continue
    # extract every qemu-* plus the binfmt helper, flattening usr/bin/
    tar -xf "${blob}" -C "${QDIR}" --strip-components=2 --wildcards \
      'usr/bin/qemu-*' 'usr/bin/binfmt' 2>/dev/null || true
  done
  rm -rf "${tmp}"
  chmod +x "${QDIR}"/qemu-* "${QDIR}/binfmt" 2>/dev/null || true
  # Prove the extract produced RUNNING binaries, not just files.
  for a in "${_arr[@]}"; do
    qb="$(qemu_bin_for "${a}")"
    _qemu_usable "${QDIR}/${qb}" || {
      echo "[extract] ERROR: ${QDIR}/${qb} missing or not runnable after extraction" >&2
      return 1
    }
  done
  ls -la "${QDIR}"
}

# After= orders unit start, not the namespace unshare, so poll for it. See AGENTS.md § Build Workflow
wait_for_namespace() {
  local pidfile; pidfile="/run/user/$(id -u)/containerd-rootless/child_pid"
  local waited=0
  while [ ! -s "${pidfile}" ]; do
    if [ "${waited}" -ge "${BINFMT_NS_WAIT_SECS}" ]; then
      echo "[wait] namespace pid file never appeared: ${pidfile}" >&2
      echo "       is the rootless containerd running? (systemctl --user status containerd)" >&2
      return 1
    fi
    sleep 1
    waited=$((waited + 1))
  done
  # The file can exist a moment before the namespace is joinable.
  while ! containerd-rootless-setuptool.sh nsenter -- true 2>/dev/null; do
    if [ "${waited}" -ge "${BINFMT_NS_WAIT_SECS}" ]; then
      echo "[wait] namespace present but not joinable after ${waited}s" >&2
      return 1
    fi
    sleep 1
    waited=$((waited + 1))
  done
  [ "${waited}" -gt 0 ] && echo "[wait] rootlesskit namespace ready after ${waited}s"
  return 0
}

register() {
  local a qb magic mask
  _binfmt_read_arches
  # Build the in-namespace script.
  local script='set -e
# If the propagated host binfmt_misc is not writable by this namespace, overmount a fresh one.
if ! : 2>/dev/null > /proc/sys/fs/binfmt_misc/register; then
  mount -t binfmt_misc none /proc/sys/fs/binfmt_misc
fi
'
  for a in "${_arr[@]}"; do
    qb="$(qemu_bin_for "${a}")"
    magic="$(elf_magic_for "${a}")"
    mask="$(elf_mask)"
    script+="
[ -f /proc/sys/fs/binfmt_misc/${qb} ] && echo -1 > /proc/sys/fs/binfmt_misc/${qb} 2>/dev/null || true
printf ':%s:M::%s:%s:%s:POCF\n' '${qb}' '${magic}' '${mask}' '${QDIR}/${qb}' > /proc/sys/fs/binfmt_misc/register
echo \"registered ${qb} -> ${QDIR}/${qb}\"
"
  done
  containerd-rootless-setuptool.sh nsenter -- bash -c "${script}"
}

verify() {
  local a qb ok=1
  _binfmt_read_arches
  for a in "${_arr[@]}"; do
    qb="$(qemu_bin_for "${a}")"
    if containerd-rootless-setuptool.sh nsenter -- sh -c "grep -q '^enabled' /proc/sys/fs/binfmt_misc/${qb} 2>/dev/null"; then
      echo "[verify] ${qb}: enabled"
    else
      echo "[verify] ${qb}: NOT registered" >&2; ok=0
    fi
  done
  [ "${ok}" = 1 ] || return 1
}

# A user unit starts with systemd's PATH, which misses a $HOME/.local stack; see docs/linux-host-setup.md#b3c-install-rootless-into-homelocal-no-sudo.
_binfmt_service_path() {
  local tool found dir out=""
  for tool in containerd-rootless-setuptool.sh "${NERDCTL}"; do
    if ! found="$(command -v "${tool}")"; then
      echo "ERROR: ${tool} is not on PATH, so the service could not find it at boot either" >&2
      return 1
    fi
    dir="$(dirname "${found}")"
    case ":${out}:" in *":${dir}:"*) ;; *) out="${out:+${out}:}${dir}" ;; esac
  done
  printf '%s' "${out}:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
}

install_service() {
  local unit_dir="${HOME}/.config/systemd/user"
  local service_path; service_path="$(_binfmt_service_path)" || exit 1
  mkdir -p "${unit_dir}"
  local self; self="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
  cat > "${unit_dir}/rootless-binfmt.service" <<EOF
[Unit]
Description=Register QEMU binfmt emulators in the rootless containerd/BuildKit namespace
After=containerd.service buildkit.service
Wants=containerd.service
# PartOf is load-bearing: After=/Wants= order startup only, not restarts.
# Without it, oneshot+RemainAfterExit makes systemd consider this satisfied
# while the namespace registration dies on every containerd restart.
PartOf=containerd.service

[Service]
Type=oneshot
RemainAfterExit=yes
# Belt-and-braces for the boot race: wait_for_namespace() already polls, but if
# containerd is slower than BINFMT_NS_WAIT_SECS we retry rather than leaving the
# machine with no emulators (on-failure is the one Restart= mode oneshot allows).
Restart=on-failure
RestartSec=10
Environment="PATH=${service_path}"
ExecStart=/usr/bin/env bash ${self} --arches ${ARCHES}

[Install]
WantedBy=default.target
EOF
  systemctl --user daemon-reload
  systemctl --user enable --now rootless-binfmt.service
  echo "[service] installed + enabled rootless-binfmt.service (runs on login/boot)"
}

# ---------------------------------------------------------------------------
main() {
  if [ "${VERIFY_ONLY}" = 1 ]; then verify; exit $?; fi
  extract_emulators
  wait_for_namespace
  register
  verify
  echo "OK: rootless QEMU emulation registered for [${ARCHES}] with flags POCF."
  echo "    Test: ${NERDCTL} run --rm --platform linux/arm64 ubuntu:26.04 uname -m   # -> aarch64"
  if [ "${INSTALL_SERVICE}" = 1 ]; then install_service; fi
}
main
