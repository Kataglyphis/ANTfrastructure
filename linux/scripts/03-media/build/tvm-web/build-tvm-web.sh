#!/usr/bin/env bash
# TVM for the browser: its JavaScript side, and the runtime parts a compiled model links in. See docs/web-ai-runtimes.md § TVM
set -euo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../../core/common.sh"
media_common_init "${SCRIPT_DIR}"
install_warn_trap
# shellcheck source=../web/emscripten-env.sh
source "${SCRIPT_DIR}/../web/emscripten-env.sh"

: "${TVM_REPO:=https://github.com/apache/tvm.git}"
: "${TVM_WEB_OUTPUT_DIR:=/usr/local/lib/tvm-web}"
: "${TVM_WEB_WORK_DIR:=/var/tmp/tvm-web}"
# TVM's own linker helper looks for the three below $TVM_HOME/web/dist/wasm.
TVM_WEB_PARTS=(wasm_runtime tvmjs_support webgpu_runtime)
TVM_WEB_UNUSED=(dependencies.audit dependencies.fix devDependencies.jest devDependencies.eslint devDependencies.@typescript-eslint/eslint-plugin
  devDependencies.@typescript-eslint/parser devDependencies.typedoc devDependencies.typedoc-plugin-missing-exports)

# TVM at the commit the native build uses, and Emscripten.
tvm_web_fetch() {
  web_fetch_source tvm "${TVM_REPO}" "${TVM_COMMIT}" "${TVM_WEB_WORK_DIR}/src" --recursive -- 3rdparty/tvm-ffi || return 1
  web_fetch_emsdk "${TVM_WEB_WORK_DIR}/emsdk"
}

# Upstream's Makefile and bundle, with every npm package checked against TVM's own lock file.
tvm_web_build() {
  local web="${TVM_WEB_WORK_DIR}/src/web"
  make -C "${web}" -j "$(media_jobs)" || return $?
  # npm refuses the lock file over jest's optional parts; the bundle needs none of these.
  npm --prefix "${web}" pkg delete "${TVM_WEB_UNUSED[@]}" || return $?
  retry 3 10 "tvmjs npm packages" npm --prefix "${web}" ci --ignore-scripts --no-audit --no-fund || return $?
  ( cd "${web}" && node node_modules/rollup/dist/bin/rollup -c )
}

tvm_web_install() {
  local src="${TVM_WEB_WORK_DIR}/src" part
  local -a files=("tvmjs.js:${src}/web/lib/index.js")
  for part in "${TVM_WEB_PARTS[@]}"; do files+=("web/dist/wasm/${part}.bc:${src}/web/dist/wasm/${part}.bc"); done
  web_install_files "${TVM_WEB_OUTPUT_DIR}" "${files[@]}" || return $?
  web_install_version "${TVM_REF#v}" "${src}/LICENSE" "${TVM_WEB_OUTPUT_DIR}" || return $?
  web_install_licences "${TVM_WEB_OUTPUT_DIR}" "${TVM_WEB_WORK_DIR}/emsdk" "tvm-NOTICE:${src}/NOTICE"
}

main() {
  web_build_wanted "TVM for the browser" "${TVM_WEB_OUTPUT_DIR}" "${TVM_WEB_WORK_DIR}" || return 0
  ort_emsdk_load_pins || err "the emsdk pins could not be read"
  tvm_web_fetch || err "fetching TVM or the pinned emsdk failed"
  web_emscripten_env "${TVM_WEB_WORK_DIR}/emsdk" || err "the Emscripten environment could not be set up"
  tvm_web_build || err "TVM for the browser did not build"
  tvm_web_install || err "TVM's browser files could not be installed"
  rm -rf "${TVM_WEB_WORK_DIR}"
  info "TVM ${TVM_REF} for the browser ready: ${TVM_WEB_OUTPUT_DIR}"
}

main "$@"
