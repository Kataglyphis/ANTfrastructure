#!/usr/bin/env bash
# Reports or repairs the ext4 errors a WSL distro's root recorded; Repair-WslDisk.ps1 -Maintain runs it as root. See docs/wsl-disk-repair.md § The one command
set -euo pipefail

usage() { echo "usage: check-wsl-root.sh [--repair]   (exit 0 clean, 3 errors recorded, 4 not repaired)" >&2; exit 2; }

REPAIR=0
case "${1:-}" in
  '') ;;
  --repair) REPAIR=1 ;;
  *) usage ;;
esac

# The suite plays these two files.
PROC="${WSL_ROOT_CHECK_PROC-/proc}"
SCRATCH="${WSL_ROOT_CHECK_SCRATCH-/dev/shm}"

root_errors() { tune2fs -l "$1" | sed -n 's/^FS Error count: *//p'; }
root_read_only() { grep -qE '^[^ ]+ / ext4 ro[, ]' "${PROC}/mounts"; }

device="$(findmnt -n -o SOURCE /)"
errors="$(root_errors "${device}")"
if [ "${errors:-0}" = 0 ]; then echo "root filesystem ${device}: no errors recorded"; exit 0; fi
echo "root filesystem ${device}: ${errors} error(s) recorded"
[ "${REPAIR}" = 1 ] || exit 3

systemctl stop docker.socket docker containerd 2>/dev/null || true
# The tools must not come from the disk under repair.
cp "$(command -v e2fsck)" "${SCRATCH}/e2fsck"
sync
echo u > "${PROC}/sysrq-trigger"
for _ in $(seq 30); do
  if root_read_only; then break; fi
  sleep 1
done
if ! root_read_only; then echo "the root did not turn read-only; nothing was repaired" >&2; exit 4; fi

rc=0
# -p mends only what is safe and stops at anything else.
"${SCRATCH}/e2fsck" -f -p "${device}" || rc=$?
echo "e2fsck exit code ${rc}"
# 1 and 2 mean repaired; the caller restarts WSL either way.
if [ "${rc}" -gt 2 ]; then exit 4; fi
