#!/usr/bin/env bash
# Keeps a finished package's ORT libraries and notices inside its root and names the wheel proof's mode; it compares no library itself.

_ort_package_inside() {
  local resolved
  resolved="$(realpath -e "$2")" || return 1
  case "$resolved/" in "$1/"*) return 0 ;; esac
  printf '%s\n' "$3" >&2
  return 1
}

# ort_core_name NAME: true for an ORT core's file name, with or without its version.
ort_core_name() {
  if [[ "$1" =~ ^libonnxruntime\.so(\.[0-9]+)*$ ]]; then return 0; fi
  return 1
}

_ort_package_check_library() {
  local root="$1" file="$2" name resolved
  _ort_package_inside "$root" "$file" 'ORT library escapes package' || return 1
  resolved="$(realpath -e "$file")" || return 1
  name="${file##*/}"
  case "$name" in
    libonnxruntime_providers_*)
      [ ! -L "$file" ] || { printf 'ORT provider is a symlink: %s\n' "$name" >&2; return 1; } ;;
    libonnxruntime.so*)
      ort_core_name "${resolved##*/}" || {
        printf 'ORT core aliases another component: %s\n' "$name" >&2; return 1;
      } ;;
  esac
  return 0
}

_ort_package_refuse_link() {
  [ "$1" = 1 ] || [ ! -L "$2" ] || { printf 'Linked GPU ORT library: %s\n' "$2" >&2; return 1; }
  return 0
}

_ort_package_check_required() {
  local lib="$1" allow_links="$2" name
  shift 2
  for name in "$@"; do
    [ -f "$lib/$name" ] || { printf 'Missing GPU ORT library: %s\n' "$name" >&2; return 1; }
    _ort_package_refuse_link "$allow_links" "$lib/$name" || return 1
  done
  return 0
}

# Usage: ort_package_collect_libraries [--reject-invalid] [--reject-links] ROOT LIB_DIR OUT_ARRAY REQUIRED...
ort_package_collect_libraries() {
  local skip_invalid=1 allow_links=1
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --reject-invalid) skip_invalid=0 ;;
      --reject-links) allow_links=0 ;;
      *) break ;;
    esac
    shift
  done
  local root lib="$2" file
  local -n _ort_package_out="$3"
  root="$(realpath -e "$1")" || return 1
  shift 3
  _ort_package_check_required "$lib" "$allow_links" "$@" || return 1
  for file in "$lib"/libonnxruntime*.so*; do
    # GenAI's (its GPU flavours too) and extensions' own libraries share the prefix but ship in no ORT wheel.
    case "${file##*/}" in libonnxruntime-genai.so* | libonnxruntime-genai-*.so* | libonnxruntime[-_]extensions.so*) continue ;; esac
    if [ ! -f "$file" ]; then
      [ "$skip_invalid" = 1 ] && continue
      printf 'Invalid ORT library: %s\n' "$file" >&2
      return 1
    fi
    _ort_package_refuse_link "$allow_links" "$file" || return 1
    _ort_package_check_library "$root" "$file" || return 1
    _ort_package_out+=(--library "$file")
  done
  return 0
}

# Usage: ort_package_verify_notices ROOT NOTICE_DIR PROOF_DIR
ort_package_verify_notices() {
  local root notice_dir="$2" proof_dir="$3" name notice
  root="$(realpath -e "$1")" || return 1
  for name in LICENSE ThirdPartyNotices.txt; do
    notice="$notice_dir/$name"
    [ -f "$notice" ] && [ ! -L "$notice" ] || { printf 'Missing or linked ORT notice: %s\n' "$notice" >&2; return 1; }
    _ort_package_inside "$root" "$notice" 'ORT notice escapes package' || return 1
    cmp "$notice" "$proof_dir/$name" || return 1
  done
  return 0
}

# Usage: ort_package_require_program ROOT FILE; path, mode and regular-file checks, not execution or byte identity.
ort_package_require_program() {
  if [ ! -f "$2" ] || [ -L "$2" ] || [ ! -x "$2" ]; then
    printf 'Missing, linked or nonexecutable packaged program: %s\n' "$2" >&2
    return 1
  fi
  _ort_package_inside "$1" "$2" 'Packaged program escapes package'
}

# ort_wheel_proof_args KIND: stage-ort-wheel-licenses.py's proof options; the AMD image strips its CPU core with its own strip, NVIDIA's prefix ships unstripped.
ort_wheel_proof_args() {
  case "$1" in
    migraphx) printf '%s\n' --strip strip ;;
    *) printf '%s\n' --require-unstripped --strip "${STRIP:-strip}" ;;
  esac
}

# <root> <lib dir> <notice dir or ''>: no wheel carries AMD's plugin, so the image's module and its texts are the proof, and an in-tree provider would load beside it.
_ort_package_plugin_proof() {
  local file
  ort_assert_plugin_module "$2/${ORT_AMDGPU_EP_MODULE}" || return 1
  for file in "$2"/libonnxruntime_providers_*; do
    if [ -e "$file" ] || [ -L "$file" ]; then
      printf 'An AMD package carries an in-tree ONNX Runtime provider: %s\n' "${file##*/}" >&2
      return 1
    fi
  done
  [ -n "$3" ] || return 0
  _ort_package_inside "$1" "$3" 'Plugin notices escape package' || return 1
  verify_plugin_ep_notices "$(ort_amdgpu_ep_root)" "$3"
}

# <kind> <proof dir> --library FILE...: stages the texts of the one chain wheel that holds every file.
_ort_package_wheel_texts() {
  local proven="$2" here
  local -a proof=()
  here="$(_ort_packaging_dir)" || return 1
  mapfile -t proof < <(ort_wheel_proof_args "$1")
  shift 2
  python3 "$here/stage-ort-wheel-licenses.py" "${proof[@]}" \
    --wheel-dir "${ORT_CHAIN_WHEEL_DIR:-/opt/onnxruntime-wheels}" --destination "$proven" "$@"
}

# Usage: ort_package_verify_gpu_tree [--reject-invalid] [--reject-links] [--plugin-notices DIR] cuda|migraphx ROOT LIB_DIR NOTICE_DIR CORE...; one unpacked package against one chain wheel, DIR only for AMD's plugin.
ort_package_verify_gpu_tree() {
  local plugin_notices='' kind root lib notices proven status=1
  local -a collect=() libraries=() modules=(libonnxruntime_providers_shared.so libonnxruntime_providers_cuda.so)
  while :; do
    case "${1:-}" in
      --reject-invalid | --reject-links) collect+=("$1"); shift ;;
      --plugin-notices) plugin_notices="${2:?notice directory required}"; shift 2 ;;
      *) break ;;
    esac
  done
  kind="$1" lib="$3" notices="$4"
  root="$(realpath -e "$2")" || return 1
  shift 4
  _ort_package_inside "$root" "$lib" 'ORT library directory escapes package' || return 1
  ort_assert_no_bundled_host_runtime "$root" "$kind" || return 1
  if [ "$kind" = migraphx ]; then
    modules=("$ORT_AMDGPU_EP_MODULE")
    _ort_package_plugin_proof "$root" "$lib" "$plugin_notices" || return 1
  fi
  ort_package_collect_libraries "${collect[@]}" "$root" "$lib" libraries "$@" "${modules[@]}" || return 1
  proven="$(mktemp -d)" || return 1
  if _ort_package_wheel_texts "$kind" "$proven" "${libraries[@]}" &&
    ort_package_verify_notices "$root" "$notices" "$proven/licenses/onnxruntime"; then
    status=0
  fi
  rm -rf -- "$proven" || return 1
  return "$status"
}
