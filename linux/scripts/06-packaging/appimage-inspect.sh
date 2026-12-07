#!/usr/bin/env bash
# Lists or extracts an AppImage's SquashFS payload without executing it: docs/consumer-image-contract.md#appimage-inspection-without-running-it

_aii_hex() { od -An -tx1 -j "$2" -N "$3" "$1" | tr -d ' \n'; }

# <file>: where the payload starts, the end of the ELF section header table, as the type 2 runtime computes it.
appimage_payload_offset() {
  local f="$1" shoff shentsize shnum off
  [ -f "${f}" ] || { echo "appimage-inspect: no file ${f}" >&2; return 1; }
  [ "$(_aii_hex "${f}" 0 4)" = 7f454c46 ] || { echo "appimage-inspect: ${f} is not an ELF file" >&2; return 1; }
  [ "$(_aii_hex "${f}" 4 2)" = 0201 ] || { echo "appimage-inspect: ${f} is not a little-endian ELF64 runtime" >&2; return 1; }
  shoff="$(od -An -tu8 -j 40 -N 8 "${f}" | tr -d ' ')"
  shentsize="$(od -An -tu2 -j 58 -N 2 "${f}" | tr -d ' ')"
  shnum="$(od -An -tu2 -j 60 -N 2 "${f}" | tr -d ' ')"
  off=$((shoff + shentsize * shnum))
  [ "$(_aii_hex "${f}" "${off}" 4)" = 68737173 ] || { echo "appimage-inspect: no SquashFS superblock at offset ${off} of ${f}" >&2; return 1; }
  printf '%s\n' "${off}"
}

# <dir depth> <target>: 0 when a relative target stays inside the root from a link that deep.
_aii_target_inside() {
  local depth="$1" part
  local -a parts=()
  IFS='/' read -r -a parts <<< "$2"
  for part in "${parts[@]}"; do
    case "${part}" in
      ''|.) ;;
      ..) depth=$((depth - 1)); [ "${depth}" -ge 0 ] || return 1 ;;
      *) depth=$((depth + 1)) ;;
    esac
  done
  return 0
}

# Reads `unsquashfs -lln` on stdin; prints one REFUSE line per unsafe entry and returns 1 if any.
appimage_listing_problems() {
  local re='^([-dlpsbc])[^ ]{9} +[^ ]+ +[0-9]+ +[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2} squashfs-root(/.*)?$'
  local line type path name target slashes bad=0
  while IFS= read -r line; do
    [ -n "${line}" ] || continue
    if [[ ! "${line}" =~ ${re} ]]; then
      printf 'REFUSE unparseable or device entry: %s\n' "${line}"; bad=1; continue
    fi
    type="${BASH_REMATCH[1]}"
    path="${BASH_REMATCH[2]#/}"
    name="${path}"
    target=""
    if [ "${type}" = l ]; then
      name="${path%% -> *}"
      target="${path#* -> }"
      if [ "${name}" = "${path}" ] || [[ "${target}" == *' -> '* ]]; then
        printf 'REFUSE ambiguous symlink entry: %s\n' "${path}"; bad=1; continue
      fi
    elif [[ "${path}" == *' -> '* ]]; then
      printf 'REFUSE non-link entry named like a link: %s\n' "${path}"; bad=1; continue
    fi
    case "/${name}/" in
      */../*|*/./*) printf 'REFUSE path with a dot component: %s\n' "${name}"; bad=1; continue ;;
    esac
    [ "${type}" = l ] || continue
    case "${target}" in
      /*) printf 'REFUSE absolute symlink: %s -> %s\n' "${name}" "${target}"; bad=1; continue ;;
    esac
    slashes="${name//[!\/]/}"
    _aii_target_inside "${#slashes}" "${target}" || { printf 'REFUSE symlink escaping the payload: %s -> %s\n' "${name}" "${target}"; bad=1; }
  done
  return "${bad}"
}

# <file>: the payload listing, read without running a byte of the candidate.
appimage_list() {
  local off
  off="$(appimage_payload_offset "$1")" || return 1
  unsquashfs -o "${off}" -lln "$1"
}

# <file> <new dest dir> [max MiB]: list and refuse first, then extract under a file-size limit.
appimage_extract() {
  local f="$1" dest="$2" cap="${3:-4096}" off listing rc=0
  [ ! -e "${dest}" ] || { echo "appimage-inspect: ${dest} exists; extraction needs a new directory" >&2; return 1; }
  off="$(appimage_payload_offset "${f}")" || return 1
  listing="$(unsquashfs -o "${off}" -lln "${f}")" || { echo "appimage-inspect: unsquashfs cannot list ${f}" >&2; return 1; }
  if ! printf '%s\n' "${listing}" | appimage_listing_problems >&2; then
    echo "appimage-inspect: ${f} refused; nothing extracted" >&2
    return 1
  fi
  ( ulimit -f $((cap * 1024)); unsquashfs -q -n -no-xattrs -o "${off}" -d "${dest}" "${f}" >/dev/null ) || rc=$?
  if [ "${rc}" -ne 0 ]; then
    echo "appimage-inspect: extraction of ${f} failed with status ${rc} (153: a file passed the ${cap} MiB cap)" >&2
    return "${rc}"
  fi
  echo "appimage-inspect: ${f} extracted to ${dest}"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  set -euo pipefail
  case "${1:-}" in
    offset) appimage_payload_offset "${2:?usage: appimage-inspect.sh offset <file>}" ;;
    list) appimage_list "${2:?usage: appimage-inspect.sh list <file>}" ;;
    extract) appimage_extract "${2:?usage: appimage-inspect.sh extract <file> <dest> [max MiB]}" "${3:?missing <dest>}" "${4:-4096}" ;;
    *) echo "usage: appimage-inspect.sh offset|list <file> | extract <file> <dest> [max MiB]" >&2; exit 2 ;;
  esac
fi
