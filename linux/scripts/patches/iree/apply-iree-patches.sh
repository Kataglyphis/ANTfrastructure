#!/usr/bin/env bash
# apply-iree-patches.sh runtime|compiler <iree source>: the browser fixes. Only a compiler tree has the torch-mlir submodule. See docs/upstream-patches-ml.md § 86 to 89 and 172 to 177
set -euo pipefail

what="${1:?runtime or compiler}"
src="${2:?the IREE source}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
apply="${APPLY_PATCH:-/opt/scripts/core/apply-patch.sh}"

case "${what}" in runtime|compiler) ;; *) echo "ERROR: ${what} is neither runtime nor compiler" >&2; exit 2 ;; esac
bash "${apply}" "${here}/001-webgpu-dispatch-constants.patch" "${src}"
bash "${apply}" "${here}/002-webgpu-erf.patch" "${src}"
bash "${apply}" "${here}/003-wasm32-threads.patch" "${src}"
bash "${apply}" "${here}/004-webgpu-memory-files.patch" "${src}"
if [ "${what}" = compiler ]; then
  bash "${apply}" "${here}/005-torch-mlir-gridsample-bounds.patch" "${src}/third_party/torch-mlir"
fi
