#!/usr/bin/env bash
# Keeps the container images of a WSL distro on their own vhdx (install, attach, wait, grow, status): docs/wsl-image-disk.md#set-it-up
set -euo pipefail

LABEL="ant-images"
ROOT="${IMAGE_DISK_ROOT:-}"
CONFIG="${ROOT}/etc/default/image-disk"
PROGRAM="${ROOT}/usr/local/sbin/image-disk"
UNIT="${ROOT}/etc/systemd/system/image-disk.service"
WAIT="${IMAGE_DISK_WAIT:-60}"

log() { printf '[image-disk] %s\n' "$*"; }
err() { printf '[image-disk] ERROR: %s\n' "$*" >&2; exit 1; }

_load_config() {
  [ -f "${CONFIG}" ] || err "${CONFIG} is missing; run install first"
  # shellcheck source=/dev/null
  source "${CONFIG}"
  : "${VHDX:?no VHDX in ${CONFIG}}" "${STORE:?no STORE in ${CONFIG}}" "${OWNER:?no OWNER in ${CONFIG}}"
}

_labelled() { blkid -L "${LABEL}" 2>/dev/null || true; }

# A systemd unit has no session of its own, so it borrows the interop socket of WSL's init.
_wsl_exe() {
  local socket
  if [ -z "${WSL_INTEROP:-}" ]; then
    for socket in "${ROOT}"/run/WSL/*_interop; do
      if [ -S "${socket}" ]; then export WSL_INTEROP="${socket}"; break; fi
    done
  fi
  "${IMAGE_DISK_WSL:-/mnt/c/Windows/System32/wsl.exe}" "$@" 2>&1 | tr -d '\0\r'
}

# Prints the one disk of exactly $1 bytes that holds nothing; anything else is an error, because it gets formatted.
_blank_disk() {
  local found dev
  found="$(lsblk -bdnro NAME,SIZE | awk -v size="$1" '$2 == size { print $1 }')"
  [ "$(printf '%s' "${found}" | grep -c . || true)" = 1 ] || err "expected one disk of $1 bytes, found: ${found:-none}"
  dev="/dev/${found}"
  [ -z "$(blkid -p "${dev}" 2>/dev/null || true)" ] || err "${dev} already holds data; nothing was formatted"
  [ -z "$(lsblk -nro MOUNTPOINTS "${dev}" | tr -d '[:space:]')" ] || err "${dev} is mounted; nothing was formatted"
  printf '%s\n' "${dev}"
}

# Asks Windows for the vhdx, then waits until the check in "$@" passes.
_attach_until() {
  local answer i
  if "$@"; then return 0; fi
  answer="$(_wsl_exe --mount "${VHDX}" --vhd --bare || true)"
  for ((i = 0; i < WAIT; i++)); do
    if "$@"; then return 0; fi
    sleep 1
  done
  err "Windows did not attach ${VHDX}: ${answer:-no answer}"
}

_has_label() { grep -q . < <(_labelled); }
_has_disk_of() { grep -qx "$1" < <(lsblk -bdnro SIZE); }

_format_new() {
  local dev
  dev="$(_blank_disk "$1")"
  mkfs.ext4 -q -L "${LABEL}" -m 0 -E nodiscard "${dev}"
  log "formatted ${dev}"
}

_mount_store() {
  if mountpoint -q "${STORE}"; then log "mounted at ${STORE}"; return 0; fi
  install -d -o "${OWNER}" -m 700 "${STORE}"
  # Discard would punch holes into the vhdx, and each hole adds pieces to its NTFS list.
  mount -o noatime,nodiscard "LABEL=${LABEL}" "${STORE}" || err "could not mount ${LABEL} at ${STORE}"
  chown "${OWNER}:" "${STORE}"
  chmod 700 "${STORE}"
  log "mounted at ${STORE}"
}

_write_units() {
  local units="$1/.config/systemd/user" dropin
  dropin="${units}/containerd.service.d/image-disk.conf"
  install -d "$(dirname "${CONFIG}")" "$(dirname "${UNIT}")" "$(dirname "${PROGRAM}")"
  printf 'VHDX=%q\nSTORE=%q\nOWNER=%q\n' "${VHDX}" "${STORE}" "${OWNER}" > "${CONFIG}"
  # A copy outside the checkout, so root never runs a file its owner's builds can change.
  install -m 755 "${BASH_SOURCE[0]}" "${PROGRAM}"
  cat > "${UNIT}" <<'UNIT_FILE'
[Unit]
Description=Attach the container image disk (docs/wsl-image-disk.md)

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/sbin/image-disk attach
TimeoutStartSec=180

[Install]
WantedBy=multi-user.target
UNIT_FILE
  install -d -o "${OWNER}" "$(dirname "${dropin}")"
  cat > "${dropin}" <<'DROPIN_FILE'
[Service]
TimeoutStartSec=300
ExecStartPre=/usr/local/sbin/image-disk wait
DROPIN_FILE
  chown "${OWNER}:" "${dropin}"
}

# Sets VHDX, OWNER and SIZE_GB from the flags of install.
_read_install_flags() {
  VHDX="" SIZE_GB="" OWNER="${SUDO_USER:-}"
  while [ $# -gt 0 ]; do
    case "$1" in
      --vhdx) VHDX="${2:-}" ;;
      --size-gb) SIZE_GB="${2:-}" ;;
      --owner) OWNER="${2:-}" ;;
      *) err "unknown argument $1; the flags are --vhdx, --size-gb and --owner" ;;
    esac
    shift; if [ $# -gt 0 ]; then shift; fi
  done
  [[ "${VHDX}" =~ ^[A-Za-z]:\\.+\.vhdx$ ]] || err "--vhdx needs the Windows path of the disk file"
  [[ "${SIZE_GB}" =~ ^[1-9][0-9]*$ ]] || err "--size-gb needs the size the disk was created with"
  if [ -z "${OWNER}" ] || [ "${OWNER}" = root ]; then err "--owner needs the user who runs containerd"; fi
}

cmd_install() {
  local home bytes
  [ "$(id -u)" = 0 ] || err "run install as root"
  _read_install_flags "$@"
  bytes="$((SIZE_GB * 1073741824))"
  home="$(getent passwd "${OWNER}" | cut -d: -f6)"
  [ -n "${home}" ] || err "no user ${OWNER}"
  STORE="${home}/.local/share/containerd"
  if pgrep -u "${OWNER}" -x containerd >/dev/null; then err "containerd runs; stop buildkit and containerd first"; fi
  if ! _has_label; then
    _attach_until _has_disk_of "${bytes}"
    # A disk that was formatted before shows its label a moment after it is attached.
    if ! _has_label; then _format_new "${bytes}"; fi
  fi
  _mount_store
  _write_units "${home}"
  systemctl daemon-reload
  systemctl enable image-disk.service
  log "installed; start containerd and buildkit again"
}

cmd_attach() { _load_config; _attach_until _has_label; _mount_store; }

# containerd must not start on the bare directory, or its images land on the main disk unseen.
cmd_wait() {
  local i
  _load_config
  if ! systemctl is-enabled --quiet image-disk.service; then return 0; fi
  for ((i = 0; i < WAIT * 4; i++)); do
    if mountpoint -q "${STORE}"; then return 0; fi
    sleep 1
  done
  err "the image disk is not mounted at ${STORE}; see: systemctl status image-disk"
}

# Fills the room a larger vhdx offers; ext4 does that while it is mounted, and it changes nothing on a full-size disk.
cmd_grow() {
  local dev
  [ "$(id -u)" = 0 ] || err "run grow as root"
  _load_config
  mountpoint -q "${STORE}" || err "not mounted at ${STORE}; nothing was changed"
  dev="$(findmnt -nro SOURCE --mountpoint "${STORE}")"
  [ "$(blkid -s LABEL -o value "${dev}")" = "${LABEL}" ] || err "${dev:-no disk} at ${STORE} is not the image disk; nothing was changed"
  resize2fs "${dev}" || err "resize2fs failed on ${dev}; its images are still there"
  cmd_status
}

cmd_status() {
  _load_config
  mountpoint -q "${STORE}" || err "not mounted at ${STORE}"
  df -h --output=size,used,avail,target "${STORE}"
}

case "${1:-}" in
  install) cmd_install "${@:2}" ;;
  attach) cmd_attach ;;
  wait) cmd_wait ;;
  grow) cmd_grow ;;
  status) cmd_status ;;
  *) err "usage: image-disk.sh install --vhdx PATH --size-gb N --owner USER | attach | wait | grow | status" ;;
esac
