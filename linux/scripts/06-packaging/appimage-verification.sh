#!/usr/bin/env bash
# Common checks keep extraction native and constrain paths to the payload.
appimage_require_args() {
  if [ "$1" -ne "$2" ]; then
    printf 'Usage: %s %s\n' "$3" "$4" >&2
    return 2
  fi
}

appimage_init() {
  image="$(realpath -e -- "$1")" || return
  target="$(arch_normalize "$2")" || return
  host="$(arch_normalize "$(uname -m)")" || return
}

appimage_validate_path() {
  local path="$1" label="$2" part
  local -a parts
  case "$path" in
    ''|/*|*/|*//*|*\\*|*'*'*|*'?'*|*'['*|*']'*|*':'*|*[[:cntrl:]]*) printf 'Invalid %s: %s\n' "$label" "$path" >&2; return 2 ;;
  esac
  IFS=/ read -r -a parts <<< "$path"
  for part in "${parts[@]}"; do
    case "$part" in .|..) printf 'Invalid %s: %s\n' "$label" "$path" >&2; return 2 ;; esac
  done
}

appimage_require_native() {
  case "$target" in amd64|arm64) ;; *) printf 'Unsupported AppImage architecture: %s\n' "$1" >&2; return 2 ;; esac
  if [ "$target" != "$host" ]; then
    printf 'AppImage verification requires a native %s host, got %s\n' "$target" "$host" >&2
    return 1
  fi
}

appimage_create_work() {
  [ -x "$image" ] || { printf 'AppImage is not executable: %s\n' "$image" >&2; return 1; }
  work="$(mktemp -d)" || return
  trap 'rm -rf -- "$work"' EXIT
}

# appimage_unpack [ENTRY]: the whole payload, or one entry of it, lands in $work/squashfs-root; the image's own runtime writes it.
appimage_unpack() {
  appimage_create_work || return $?
  (cd "$work" && "$image" --appimage-extract "$@") > /dev/null || return $?
  if [[ ! -d "$work/squashfs-root" || -L "$work/squashfs-root" ]]; then
    printf 'AppImage extraction root is missing or linked\n' >&2
    return 1
  fi
}

appimage_verify_file() {
  local verifier="$1" entry expected allow_empty=0
  local -a empty_args=()
  shift
  if [ "${1:-}" = --allow-empty-source ]; then
    allow_empty=1
    shift
  fi
  appimage_require_args "$#" 4 "$0" 'APPIMAGE ARCH ENTRY SOURCE' || return $?
  appimage_init "$1" "$2" || return $?
  entry="$3"
  expected="$(realpath -e -- "$4")" || return $?
  appimage_validate_path "$entry" 'AppImage entry' || return $?
  appimage_require_native "$2" || return $?
  if [ "$allow_empty" -eq 1 ]; then empty_args=(--allow-empty "$entry"); fi
  appimage_unpack "$entry" || return $?
  python3 "$verifier" "$work/squashfs-root" --require "${entry}=${expected}" "${empty_args[@]}" || return $?
  rm -rf -- "$work" || return $?
  trap - EXIT
}
