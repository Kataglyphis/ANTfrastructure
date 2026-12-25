#!/usr/bin/env bash
# In a GPU image, before the build: its ONNX Runtime is one chain wheel's, and AMD's plugin module and texts are there. See docs/linux-gpu-package-checks.md#check-the-image-first
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/06-packaging/ort-runtime-bundle.sh
source "${here}/ort-runtime-bundle.sh"
# shellcheck source=linux/scripts/06-packaging/ort-package-proof.sh
source "${here}/ort-package-proof.sh"

case "$#:${1:-}" in
  [12]:cuda) lib=/usr/local/lib/onnxruntime-gpu/lib names=(libonnxruntime.so.1 libonnxruntime_providers_shared.so libonnxruntime_providers_cuda.so) ;;
  [12]:migraphx) lib="$(dirname "$(ort_chain_core_file)")" names=("${ORT_PLUGIN_CORE}") ;;
  *) echo 'usage: check-gpu-image-runtime.sh cuda|migraphx [LIBRARY_DIR]' >&2; exit 2 ;;
esac
provider="$1" lib="${2:-${lib}}" libraries=()

die() { printf 'GPU image check failed: %s\n' "$1" >&2; exit 1; }

[[ -f "${lib}/../include/onnxruntime_cxx_api.h" ]] || die "no ONNX Runtime headers beside ${lib}"
for name in "${names[@]}"; do
  [[ -f "${lib}/${name}" ]] || die "no ${name} in ${lib}"
  libraries+=(--library "${lib}/${name}")
done
work="$(mktemp -d)"
trap 'rm -rf -- "${work}"' EXIT
if [[ "${provider}" == migraphx ]]; then
  module="$(ort_amdgpu_ep_dir)/${ORT_AMDGPU_EP_MODULE}"
  [[ -f "${module}" ]] || die "no MIGraphX plugin module at ${module}"
  stage_plugin_ep_notices "$(ort_amdgpu_ep_root)" "${work}/plugin" || die "the plugin's texts are incomplete"
fi
ort_package_wheel_texts "${provider}" "${work}" "${libraries[@]}" || die "${lib} is not one chain wheel's"
printf "PASS: this image's %s runtime is one chain wheel's\n" "${provider}"
