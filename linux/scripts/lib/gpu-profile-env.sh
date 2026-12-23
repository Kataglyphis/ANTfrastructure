#!/usr/bin/env bash
# What a GPU check of finished packages needs: an environment without host overrides, and each package format opened the same way.

# shellcheck source=./log-bootstrap.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/log-bootstrap.sh"

# <name...> -- <env arguments and command...>: the command without those variables.
_gpu_env_without() {
  local -a unset_args=()
  while [[ "$1" != -- ]]; do
    [[ -z "$1" ]] || unset_args+=(-u "$1")
    shift
  done
  shift
  env "${unset_args[@]}" "$@"
}

gpu_without_migraphx_overrides() { _gpu_env_without "${!ORT_MIGRAPHX_@}" "${!MIGRAPHX_@}" -- "$@"; }

# gpu_package_env [ENV_OPTION...] [NAME=VALUE...] COMMAND...: a packaged program must find its own runtime, model and plugins, so no host setting reaches it.
gpu_package_env() {
  _gpu_env_without "${!KATAGLYPHIS_@}" "${!ORT_@}" "${!MIGRAPHX_@}" "${!GST_@}" \
    LD_PRELOAD LD_AUDIT LD_DEBUG LD_DEBUG_OUTPUT ONNX_ROOT PYTHONHOME PYTHONPATH -- "$@"
}

# gpu_package_only WHAT FILE...: the one file a glob found, because a check of any other count would grade a package picked by chance.
gpu_package_only() {
  if [[ $# -ne 2 || ! -f "$2" ]]; then
    printf 'Expected exactly one %s\n' "$1" >&2
    return 1
  fi
  printf '%s\n' "$2"
}

# gpu_package_format FILE: prints tar, deb or appimage, by the name of a file that exists.
gpu_package_format() {
  local format
  case "${1,,}" in
    *.tar.gz | *.tgz) format=tar ;;
    *.deb) format=deb ;;
    *.appimage) format=appimage ;;
    *) printf '%s: neither a .deb, a .tar.gz nor an .AppImage\n' "$1" >&2; return 1 ;;
  esac
  [[ -f "$1" ]] || { printf '%s: no such package\n' "$1" >&2; return 1; }
  printf '%s\n' "$format"
}

# gpu_package_image FILE WORK: sets GPU_PACKAGE_IMAGE, an AppImage that starts, and GPU_PACKAGE_ENV, the settings its launcher needs; a download without the executable bit stays as it is.
gpu_package_image() {
  GPU_PACKAGE_IMAGE="$1"
  if [[ ! -x "$1" ]]; then
    GPU_PACKAGE_IMAGE="$2/candidate.AppImage"
    cp -- "$1" "$GPU_PACKAGE_IMAGE" || return 1
    chmod u+x -- "$GPU_PACKAGE_IMAGE" || return 1
  fi
  GPU_PACKAGE_IMAGE="$(realpath -e -- "$GPU_PACKAGE_IMAGE")" || return 1
  # Without FUSE the image unpacks itself into TMPDIR at every start.
  mkdir -p -- "$2/appimage-tmp" || return 1
  # shellcheck disable=SC2034 # library output; the caller passes it to gpu_package_env
  GPU_PACKAGE_ENV=(APPIMAGE_EXTRACT_AND_RUN=1 "TMPDIR=$2/appimage-tmp")
}

# gpu_package_open tar|deb|appimage FILE WORK: unpacks into WORK/FORMAT and sets GPU_PACKAGE_ROOT; GPU_PACKAGE_IMAGE and GPU_PACKAGE_ENV are gpu_package_image's, or empty.
gpu_package_open() {
  local format="$1" file="$2" work="$3"
  case "$format" in tar | deb | appimage) ;; *) printf 'Unknown package format: %s\n' "$format" >&2; return 2 ;; esac
  # shellcheck disable=SC2034 # library output, as in gpu_package_image
  GPU_PACKAGE_ROOT="$work/$format" GPU_PACKAGE_IMAGE='' GPU_PACKAGE_ENV=()
  mkdir -- "$GPU_PACKAGE_ROOT" || return 1
  case "$format" in
    tar) tar -xzf "$file" -C "$GPU_PACKAGE_ROOT" ;;
    deb) dpkg-deb -x "$file" "$GPU_PACKAGE_ROOT" ;;
    appimage)
      gpu_package_image "$file" "$work" || return 1
      (cd "$GPU_PACKAGE_ROOT" && env -u LD_PRELOAD -u LD_AUDIT -u APPIMAGE_EXTRACT_AND_RUN "$GPU_PACKAGE_IMAGE" --appimage-extract >/dev/null) || return 1
      GPU_PACKAGE_ROOT+=/squashfs-root ;;
  esac
}
