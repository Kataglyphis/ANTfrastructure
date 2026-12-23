#!/usr/bin/env bash
# The unpacked packages' proof (ort_assert_no_bundled_host_runtime, ort_wheel_proof_args) for a finished AppImage on its own architecture.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${script_dir}/../01-core/platform.sh"
source "${script_dir}/appimage-verification.sh"
source "${script_dir}/ort-runtime-bundle.sh"
source "${script_dir}/ort-package-proof.sh"
declare image target work
# A bundle may stage only the bare soname its ORT binding dlopens; the versioned one stays the default.
nvidia_core=libonnxruntime.so.1
plugin_notice_dir=''
while :; do
  case "${1:-}" in
    --nvidia-core)
      case "${2:-}" in libonnxruntime.so | libonnxruntime.so.1) nvidia_core="$2" ;; *) echo 'Invalid --nvidia-core name' >&2; exit 2 ;; esac ;;
    --plugin-notices) appimage_validate_path "${2:-}" 'plugin notice path'; plugin_notice_dir="$2" ;;
    *) break ;;
  esac
  shift 2
done
appimage_require_args "$#" 5 "$0" '[--nvidia-core libonnxruntime.so|libonnxruntime.so.1] [--plugin-notices DIR] APPIMAGE ARCH LIB_DIR NOTICE_DIR nvidia|amd'
appimage_init "$1" "$2"
lib_dir="$3"
notice_dir="$4"
variant="$5"
for path in "$lib_dir" "$notice_dir"; do
  appimage_validate_path "$path" 'package path'
done
appimage_require_native "$2"
case "$variant" in
  nvidia) kind=cuda core="$nvidia_core" ;;
  amd) [ "$target" = amd64 ] || { echo 'AMD GPU AppImages require Linux x64' >&2; exit 2; }; kind=migraphx core=libonnxruntime.so.1 ;;
  *) printf 'Invalid GPU variant: %s\n' "$variant" >&2; exit 2 ;;
esac
appimage_create_work
(
  cd "$work"
  "$image" --appimage-extract > /dev/null
  root="$(realpath -e squashfs-root)"
  ort_package_verify_gpu_tree ${plugin_notice_dir:+--plugin-notices "${root}/${plugin_notice_dir}"} \
    "$kind" "$root" "${root}/${lib_dir}" "${root}/${notice_dir}" "$core"
  printf 'PASS: finished AppImage ORT payload and notices match one GPU wheel (%s)\n' "$kind"
)
