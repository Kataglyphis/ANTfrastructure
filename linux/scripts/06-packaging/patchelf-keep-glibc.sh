#!/usr/bin/env bash
# CPack must retain glibc and any explicitly byte-matched runtime or helper payloads.
set -euo pipefail
# shellcheck source=glibc-sonames.sh
source "$(dirname -- "${BASH_SOURCE[0]}")/glibc-sonames.sh"
glibc_names=()
glibc_sonames glibc_names || exit 1
keep_ort=0
keep_names=()
while :; do
  case "${1:-}" in
    --keep-ort) keep_ort=1; shift ;;
    --keep-name)
      [[ $# -ge 2 && "$2" =~ ^[a-zA-Z0-9_.+\ -]+$ && "$2" != . && "$2" != .. ]] || { echo 'Invalid preserved executable basename' >&2; exit 2; }
      keep_names+=("$2"); shift 2 ;;
    *) break ;;
  esac
done
target=""
[[ $# -eq 0 ]] || target="${!#}"
for name in "${keep_names[@]}"; do
  [[ "${target##*/}" != "${name}" ]] || exit 0
done
for arg in "$@"; do
  file="$(basename -- "${arg}")"
  for name in "${glibc_names[@]}"; do
    # shellcheck disable=SC2254  # the glob is the point: ld-linux*.so*
    case "${file}" in ${name}) exit 0 ;; esac
  done
  case "${file}" in
    libonnxruntime*.so*|libmigraphx-ep.so) if [[ "${keep_ort}" == 1 ]]; then exit 0; fi ;;
  esac
done
exec "${KATAGLYPHIS_PATCHELF:-patchelf}" "$@"
