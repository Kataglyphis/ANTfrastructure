#!/usr/bin/env bash
# apply-iree-patches.sh runtime|compiler|dawn <source>: the browser fixes. Only a compiler tree has the torch-mlir submodule, and Dawn is its own checkout. See docs/upstream-patches-ml.md § 86 to 89 and 172 to 178
set -euo pipefail

what="${1:?runtime, compiler or dawn}"
src="${2:?the source of IREE or Dawn}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
apply="${APPLY_PATCH:-/opt/scripts/core/apply-patch.sh}"

case "${what}" in runtime|compiler|dawn) ;; *) echo "ERROR: ${what} is none of runtime, compiler and dawn" >&2; exit 2 ;; esac
if [ "${what}" = dawn ]; then exec bash "${apply}" "${here}/006-dawn-gcc-constexpr.patch" "${src}"; fi
bash "${apply}" "${here}/001-webgpu-dispatch-constants.patch" "${src}"
bash "${apply}" "${here}/002-webgpu-erf.patch" "${src}"
bash "${apply}" "${here}/003-wasm32-threads.patch" "${src}"
bash "${apply}" "${here}/004-webgpu-memory-files.patch" "${src}"
if [ "${what}" = compiler ]; then
  bash "${apply}" "${here}/005-torch-mlir-gridsample-bounds.patch" "${src}/third_party/torch-mlir"
fi
