#!/usr/bin/env bash
# image-disk.sh over fake disk tools: it formats only the one blank disk of the asked size, and containerd waits for the mount.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: linux/host-config/image-disk.sh
{ read -r REPO_ROOT; read -r _WORK; } < <(t_suite_init)
SUBJECT="${REPO_ROOT}/linux/host-config/image-disk.sh"
BIN="${_WORK}/bin"
mkdir -p "${BIN}"
SIZE=21474836480

# The fakes keep their state in one-word files: "yes" or anything else.
_fake() { { printf '#!/usr/bin/env bash\nis() { [ "$(cat "${FAKE_STATE}/$1" 2>/dev/null)" = yes ]; }\n'; cat; } > "${BIN}/$1"; chmod +x "${BIN}/$1"; }
_fake id <<< 'echo "${FAKE_UID:-0}"'
_fake getent <<< '[ "$2" = builder ] && echo "builder:x:1000:1000::${FAKE_STATE}/home:/bin/bash"'
_fake pgrep <<< 'is containerd-runs'
_fake chown <<< 'exit 0'
_fake chmod <<< 'exit 0'
_fake sleep <<< 'exit 0'
_fake mountpoint <<< 'is mounted'
_fake systemctl <<< 'echo "systemctl $*" >> "${FAKE_STATE}/calls"; [ "$1" != is-enabled ] || ! is disabled'
_fake mount <<< 'echo "mount $*" >> "${FAKE_STATE}/calls"; echo yes > "${FAKE_STATE}/mounted"'
_fake mkfs.ext4 <<< 'echo "mkfs $*" >> "${FAKE_STATE}/calls"; echo yes > "${FAKE_STATE}/label"'
_fake blkid <<< 'case "$1" in -L) is label && echo /dev/sdx ;; -p) cat "${FAKE_STATE}/signature" 2>/dev/null ;; -s) cat "${FAKE_STATE}/store-label" 2>/dev/null ;; esac'
_fake findmnt <<< 'echo /dev/sdx'
_fake df <<< 'echo "344G 180G 164G"'
_fake resize2fs <<< 'echo "resize2fs $*" >> "${FAKE_STATE}/calls"; ! is resize-fails'
_fake lsblk <<'FAKE'
case "$*" in
  *MOUNTPOINTS*) cat "${FAKE_STATE}/in-use" 2>/dev/null; exit 0 ;;
  *NAME,SIZE*) cat "${FAKE_STATE}/disks" ;;
  *) awk '{ print $2 }' "${FAKE_STATE}/disks" ;;
esac
FAKE
# Windows attaches the vhdx: the disks of the file "to-attach" appear.
_fake wsl.exe <<'FAKE'
echo "wsl $*" >> "${FAKE_STATE}/calls"
[ -s "${FAKE_STATE}/to-attach" ] || { printf 'W\0S\0L\0_E_DISK\r\n'; exit 1; }
cat "${FAKE_STATE}/to-attach" >> "${FAKE_STATE}/disks"
if is labelled-vhdx; then echo yes > "${FAKE_STATE}/label"; fi
FAKE
# The real install without owner and mode, which a fixture user and a Windows host cannot set.
REAL_INSTALL="$(command -v install)"
export REAL_INSTALL
_fake install <<'FAKE'
args=()
while [ $# -gt 0 ]; do case "$1" in -o|-m) shift 2 ;; *) args+=("$1"); shift ;; esac; done
exec "${REAL_INSTALL}" "${args[@]}"
FAKE

_new() {
  FAKE_STATE="$(mktemp -d "${_WORK}/state.XXXX")"
  export FAKE_STATE
  mkdir -p "${FAKE_STATE}/home"
  printf 'sda 1073741824000\n' > "${FAKE_STATE}/disks"
  printf 'sdx %s\n' "${SIZE}" > "${FAKE_STATE}/to-attach"
  : > "${FAKE_STATE}/calls"
}
_set() { echo "$2" > "${FAKE_STATE}/$1"; }
_run() { PATH="${BIN}:${PATH}" IMAGE_DISK_ROOT="${FAKE_STATE}/root" IMAGE_DISK_WSL="${BIN}/wsl.exe" IMAGE_DISK_WAIT=3 bash "${SUBJECT}" "$@" 2>&1; }
_install() { _run install --vhdx 'C:\disks\images.vhdx' --size-gb 20 --owner builder; }
_calls() { cat "${FAKE_STATE}/calls"; }
_count() { grep -c -e "$1" "${FAKE_STATE}/calls" || true; }

t_case "a new disk is attached, formatted once, mounted without discard and hooked up"
_new
out="$(_install)"; rc=$?
t_assert_eq 0 "${rc}" "${out}"
t_assert_contains "$(_calls)" 'wsl --mount C:\disks\images.vhdx --vhd --bare'
t_assert_eq 1 "$(_count '^mkfs .*-L ant-images .*/dev/sdx$')"
t_assert_contains "$(_calls)" "mount -o noatime,nodiscard LABEL=ant-images ${FAKE_STATE}/home/.local/share/containerd"
t_assert_contains "$(_calls)" "systemctl enable image-disk.service"
t_assert_contains "$(cat "${FAKE_STATE}/home/.config/systemd/user/containerd.service.d/image-disk.conf")" "image-disk wait"
t_assert_contains "$(cat "${FAKE_STATE}/root/etc/systemd/system/image-disk.service")" "image-disk attach"

t_case "a second install, and an attach after a restart of WSL, format nothing"
out="$(_install)"; rc=$?
t_assert_eq 0 "${rc}" "${out}"
_set mounted no; _set label no; _set labelled-vhdx yes
out="$(_run attach)"; rc=$?
t_assert_eq 0 "${rc}" "${out}"
t_assert_eq 1 "$(_count '^mkfs')"
t_assert_eq 2 "$(_count '^mount ')"

t_case "a disk with data, a mounted disk and two disks of the size are never formatted"
_new; _set signature 'TYPE="ext4"'
t_assert_contains "$(_install)" "already holds data"
t_assert_eq 0 "$(_count '^mkfs')"
_new; _set in-use /mnt/other
t_assert_contains "$(_install)" "is mounted; nothing was formatted"
t_assert_eq 0 "$(_count '^mkfs')"
_new; printf 'sdy %s\n' "${SIZE}" >> "${FAKE_STATE}/to-attach"
t_assert_contains "$(_install)" "expected one disk of ${SIZE} bytes"
t_assert_eq 0 "$(_count '^mkfs')"

t_case "install refuses a running containerd, a normal user and a path that is not a vhdx"
_new; _set containerd-runs yes
t_assert_contains "$(_install)" "containerd runs"
_new
t_assert_contains "$(FAKE_UID=1000 _install)" "run install as root"
t_assert_contains "$(_run install --vhdx /srv/x --size-gb 20 --owner builder)" "Windows path"
t_assert_contains "$(_run install --vhdx)" "Windows path"
t_assert_eq "" "$(_calls)"

t_case "a disk Windows does not attach is an error that shows Windows' answer, and nothing is hooked up"
_new; : > "${FAKE_STATE}/to-attach"
out="$(_install)"; rc=$?
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "WSL_E_DISK"
t_assert_eq 0 "$(_count 'enable')"

t_case "wait blocks containerd until the disk is mounted, and lets it start once the unit is disabled"
_new; out="$(_install)"
t_assert_ok _run wait
_set mounted no
out="$(_run wait)"; rc=$?
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "not mounted"
_set disabled yes
t_assert_ok _run wait

t_case "grow fills the enlarged disk in place, and only the mounted image disk"
_new; out="$(_install)"; _set store-label ant-images
out="$(_run grow)"; rc=$?
t_assert_eq 0 "${rc}" "${out}"
t_assert_eq 1 "$(_count '^resize2fs /dev/sdx$')"
t_assert_eq 1 "$(_count '^mkfs')"
t_assert_contains "${out}" "344G"
t_assert_contains "$(FAKE_UID=1000 _run grow)" "run grow as root"
_set store-label other
t_assert_contains "$(_run grow)" "/dev/sdx at ${FAKE_STATE}/home/.local/share/containerd is not the image disk"
_set store-label ant-images; _set mounted no
t_assert_contains "$(_run grow)" "not mounted"
t_assert_eq 1 "$(_count '^resize2fs')"
_set mounted yes; _set resize-fails yes
out="$(_run grow)"; rc=$?
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "resize2fs failed on /dev/sdx"

t_summary
