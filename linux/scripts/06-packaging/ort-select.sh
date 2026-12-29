#!/usr/bin/env bash
# Picks one chain ONNX Runtime: `source ort-select.sh cpu|cuda|migraphx`, or `ort-select.sh <provider> COMMAND...`. See docs/linux-gpu-package-checks.md#choose-the-onnx-runtime

_ort_select() {
  local prefix=/usr/local/lib lib provider="" file
  case "${1:-}" in
    cpu) lib="${prefix}/onnxruntime-cpu/lib" ;;
    cuda) lib="${prefix}/onnxruntime-gpu/lib" provider="${prefix}/onnxruntime-gpu/lib/libonnxruntime_providers_cuda.so" ;;
    # The rocm image has no GPU core: AMD's plugin loads into the CPU build.
    migraphx) lib="${prefix}/onnxruntime-cpu/lib" provider="${ORT_AMDGPU_EP_ROOT:-${prefix}/onnxruntime-ep-amdgpu}/lib/libmigraphx-ep.so" ;;
    *) echo 'usage: ort-select.sh cpu|cuda|migraphx [COMMAND...]' >&2; return 2 ;;
  esac
  for file in "${lib}/libonnxruntime.so" "${provider:-${lib}/libonnxruntime.so}"; do
    [ -e "${file}" ] || { printf "ort-select: '%s' needs %s, which this image does not ship\n" "$1" "${file}" >&2; return 1; }
  done
  export ORT_LIB_LOCATION="${lib}" ORT_DYLIB_PATH="${lib}/libonnxruntime.so" ORT_PROVIDER_LIBRARY="${provider}"
  # First, because the image's own LD_LIBRARY_PATH beats a program's RUNPATH.
  export LD_LIBRARY_PATH="${lib}${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}"
}

if [ "${BASH_SOURCE[0]}" != "$0" ]; then
  _ort_select "$@"
else
  _ort_select "$@" || exit
  shift
  [ "$#" -gt 0 ] || { echo 'ort-select: name a command, or source this file' >&2; exit 2; }
  exec "$@"
fi
