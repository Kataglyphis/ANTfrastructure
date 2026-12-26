#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/lib/common.sh"

parse_common_args "$@"
detect_jobs

install_onnx_web_lock() {
  local label="$1"
  # npm install would re-resolve ranges and bypass the lockfile's integrity hashes.
  npm ci || { warn "npm ci failed in ${label} — retrying once"; sleep 5; npm ci; } \
    || err "npm ci failed twice in ${label} (lockfile-exact install is mandatory)"
}

require_onnx_web_js() {
  local directory="$1" message="$2"
  if ! ls "${directory}"/*.js >/dev/null 2>&1 && ! ls "${directory}"/*.mjs >/dev/null 2>&1; then
    err "${message}"
  fi
}

if ! is_amd64_arch; then
	info "Skipping JS/web build on non-amd64 architecture (arch=$(detect_target_arch))"
	exit 0
fi

cd "${ORT_SRC_DIR}"

info ">>> Building onnxruntime-web JS packages"
mkdir -p "${ORT_SRC_DIR}/js/web/dist"
cp -v "${WASM_OUTPUT_DIR}"/* "${ORT_SRC_DIR}/js/web/dist/" || true

# build.ts bundles both variants, so a missing one must stop here and not deep inside esbuild.
for variant in asyncify jspi; do
  for extension in mjs wasm; do
    [ -f "${ORT_SRC_DIR}/js/web/dist/ort-wasm-simd-threaded.${variant}.${extension}" ] \
      || err "ort-wasm-simd-threaded.${variant}.${extension} is missing: the web bundles need every WASM variant"
  done
done

cd "${ORT_SRC_DIR}/js"
install_onnx_web_lock js/

cd "${ORT_SRC_DIR}/js/common"
install_onnx_web_lock js/common/

cd "${ORT_SRC_DIR}/js/web"
install_onnx_web_lock js/web/
npm run build || err "npm run build failed in js/web/"

require_onnx_web_js "${ORT_SRC_DIR}/js/web/dist" "No .js or .mjs files found in js/web/dist/ after build"

# Either extension may be absent, so the destination verdict judges the copy.
for extension in js mjs; do
  cp -v "${ORT_SRC_DIR}/js/web/dist"/*."${extension}" "${WASM_OUTPUT_DIR}/" 2>/dev/null || true
done
require_onnx_web_js "${WASM_OUTPUT_DIR}" "JS artifacts copy failed: no .js/.mjs in ${WASM_OUTPUT_DIR} despite dist/ containing them"

rm -rf "${ORT_SRC_DIR}/js/node_modules" \
	"${ORT_SRC_DIR}/js/common/node_modules" \
	"${ORT_SRC_DIR}/js/web/node_modules" \
	/root/.npm \
	/root/.cache/npm || true

info "JS build finished. Artifacts in ${WASM_OUTPUT_DIR}"
ls -F "${WASM_OUTPUT_DIR}" || true
