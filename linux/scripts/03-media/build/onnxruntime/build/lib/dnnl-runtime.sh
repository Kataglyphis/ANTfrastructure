#!/usr/bin/env bash
# The libdnnl.so.3 the DNNL EP links lives only in ORT's build tree, so it ships beside the provider (CON191).

# onnx_dnnl_prefix <build_dir> <config>: oneDNN's install prefix inside ORT's build tree, the provider's build-time RUNPATH.
onnx_dnnl_prefix() { printf '%s\n' "$1/$2/dnnl/install"; }

# onnx_dnnl_library <prefix>: the libdnnl.so.3 that prefix holds, or a refusal naming it.
onnx_dnnl_library() {
  local dir
  for dir in "$1/lib" "$1/lib64"; do
    if [ -f "${dir}/libdnnl.so.3" ]; then printf '%s\n' "${dir}/libdnnl.so.3"; return 0; fi
  done
  printf 'ERROR: the DNNL EP was built, but %s holds no libdnnl.so.3\n' "$1" >&2
  return 1
}

# onnx_dnnl_texts <prefix>: the directory holding oneDNN's LICENSE beside THIRD-PARTY-PROGRAMS, or a refusal.
onnx_dnnl_texts() {
  local found
  found="$(find "$1" -type f -name THIRD-PARTY-PROGRAMS -print -quit 2>/dev/null || true)"
  if [ -n "${found}" ] && [ -s "${found}" ] && [ -s "${found%/*}/LICENSE" ]; then printf '%s\n' "${found%/*}"; return 0; fi
  printf 'ERROR: %s holds no oneDNN LICENSE beside THIRD-PARTY-PROGRAMS\n' "$1" >&2
  return 1
}

# _onnx_dnnl_copy <prefix> <lib dir> <licenses dir>: libdnnl.so.3 into the first, oneDNN's two texts into the second.
_onnx_dnnl_copy() {
  local lib texts
  lib="$(onnx_dnnl_library "$1")" || return 1
  texts="$(onnx_dnnl_texts "$1")" || return 1
  cp -L "${lib}" "$2/libdnnl.so.3" || return $?
  mkdir -p "$3" || return $?
  install -m 0644 "${texts}/LICENSE" "${texts}/THIRD-PARTY-PROGRAMS" "$3/" || return $?
}

# stage_onnx_dnnl_runtime <build_dir> <config> <output_dir>: an output tree with the DNNL EP gets libdnnl.so.3 and licenses/oneDNN.
stage_onnx_dnnl_runtime() {
  [ -e "$3/lib/libonnxruntime_providers_dnnl.so" ] || return 0
  _onnx_dnnl_copy "$(onnx_dnnl_prefix "$1" "$2")" "$3/lib" "$3/licenses/oneDNN"
}

# _onnx_wheel_lacks_dnnl <python> <wheel>: true when the wheel holds the DNNL EP but not the libdnnl.so.3 it links.
_onnx_wheel_lacks_dnnl() {
  "$1" -I -c 'import sys, zipfile
names = set(zipfile.ZipFile(sys.argv[1]).namelist())
sys.exit(0 if "onnxruntime/capi/libonnxruntime_providers_dnnl.so" in names and "onnxruntime/capi/libdnnl.so.3" not in names else 1)' "$2"
}

# _onnx_dnnl_repack_wheel <prefix> <wheel> <python>: one wheel unpacked, given libdnnl.so.3 and the texts, and packed under its own name.
_onnx_dnnl_repack_wheel() {
  local work tree rc=0
  work="$(mktemp -d)" || return $?
  mkdir -p "${work}/tree" "${work}/out" && wheel_archive_run unpack "$2" "${work}/tree" "$3" || rc=$?
  tree="$(find "${work}/tree" -mindepth 1 -maxdepth 1 -type d -print -quit 2>/dev/null || true)"
  [ "${rc}" -ne 0 ] || [ -d "${tree}/onnxruntime/capi" ] || rc=1
  [ "${rc}" -ne 0 ] || _onnx_dnnl_copy "$1" "${tree}/onnxruntime/capi" "${tree}/onnxruntime/licenses/oneDNN" || rc=$?
  [ "${rc}" -ne 0 ] || wheel_archive_run pack "${tree}" "${work}/out" "$3" || rc=$?
  # Only a single repacked wheel may replace the original.
  [ "${rc}" -ne 0 ] || [ "$(find "${work}/out" -name '*.whl' | wc -l)" -eq 1 ] || rc=1
  [ "${rc}" -ne 0 ] || mv -f "${work}/out/"*.whl "$2" || rc=$?
  rm -rf "${work}"
  return "${rc}"
}

# add_onnx_dnnl_runtime_to_wheels <dist_dir> <build_dir> <config> <python>: each DNNL wheel gains libdnnl.so.3 in capi/ and oneDNN's texts.
add_onnx_dnnl_runtime_to_wheels() {
  local prefix wheel
  prefix="$(onnx_dnnl_prefix "$2" "$3")"
  declare -F wheel_archive_run >/dev/null || { printf 'ERROR: add_onnx_dnnl_runtime_to_wheels needs 01-core wheel_archive_run\n' >&2; return 1; }
  for wheel in "$1"/*.whl; do
    [ -f "${wheel}" ] || continue
    _onnx_wheel_lacks_dnnl "$4" "${wheel}" || continue
    _onnx_dnnl_repack_wheel "${prefix}" "${wheel}" "$4" || { printf 'ERROR: could not add libdnnl.so.3 to %s\n' "${wheel}" >&2; return 1; }
    info "ONNX Runtime: $(basename "${wheel}") now carries libdnnl.so.3 and oneDNN's texts"
  done
}
