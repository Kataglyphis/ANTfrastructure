#!/usr/bin/env bash
# Stubs stand in for Emscripten, make, npm and TVM: this proves the build's pins, files and failures, never a real wasm module.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
WEB="${TESTS_DIR}/../03-media/build/tvm-web"
MEDIA="${TESTS_DIR}/../../Dockerfile.media"
t_source_functions "${WEB}/build-tvm-web.sh" tvm_web_fetch tvm_web_build tvm_web_install main || exit 1
# shellcheck disable=SC2034  # read by the lifted tvm_web_install and tvm_web_build
TVM_WEB_PARTS=(wasm_runtime tvmjs_support webgpu_runtime) TVM_WEB_UNUSED=(devDependencies.jest)
# shellcheck source=web-build-fixture.sh
source "${TESTS_DIR}/web-build-fixture.sh"
clone_or_update_repo() { _stub_clone "$@" LICENSE NOTICE web/Makefile; }
make() {
  printf 'make | CC=%s wrapper=%s\n' "${CC-}" "$(printenv EM_COMPILER_WRAPPER)" >> "${CALLS}"
  local part; mkdir -p "$2/dist/wasm"; for part in wasm_runtime tvmjs_support webgpu_runtime; do printf '%s' "${part}" > "$2/dist/wasm/${part}.bc"; done
  if _breaks make; then return 2; fi
}
npm() { printf 'npm %s\n' "${*:3}" >> "${CALLS}"; case "${BROKEN}" in "npm $3") return 1 ;; esac; }
node() { printf 'node %s\n' "$*" >> "${CALLS}"; mkdir -p lib; printf 'bundle' > lib/index.js; if _breaks bundle; then return 1; fi; }

_engine TVM TVM_REPO=tvm TVM_COMMIT=tvm-pin TVM_REF=v0.27.0

t_case "the script, the parts a compiled model links and every licence text ship"
_ships LICENSE VERSION licenses/emscripten-LICENSE licenses/musl-COPYRIGHT licenses/tvm-NOTICE tvmjs.js web/dist/wasm/tvmjs_support.bc web/dist/wasm/wasm_runtime.bc web/dist/wasm/webgpu_runtime.bc
t_assert_eq "0.27.0 bundle" "$(cat "${OUT}/VERSION") $(cat "${OUT}/tvmjs.js")"

t_case "TVM comes at the native build's commit, and npm installs only what its lock file names, running no package's script"
t_assert_eq "clone tvm tvm-pin,git submodule update --init --depth 1 --recursive -- 3rdparty/tvm-ffi,clone emsdk emsdk-pin,emsdk emsdk,make | CC= wrapper=/cache/launcher,npm pkg delete devDependencies.jest,npm ci --ignore-scripts --no-audit --no-fund,node node_modules/rollup/dist/bin/rollup -c," \
  "$(tr '\n' ',' < "${CALLS}")"

t_case "no native or foreign toolchain setting reaches Emscripten"
_run CC=aarch64-linux-gnu-gcc > /dev/null
t_assert_grep "${CALLS}" '^make \| CC= wrapper=/cache/launcher$'

t_case "each step that fails names itself"
_refuses "ERROR the emsdk pins could not be read" _run BROKEN=pins
for step in "clone tvm" "clone emsdk" submodules; do _refuses "ERROR fetching TVM or the pinned emsdk failed" _run "BROKEN=${step}"; done
_refuses "ERROR the Emscripten environment could not be set up" _run BROKEN=launcher
for step in make "npm pkg" "npm ci" bundle; do _refuses "ERROR TVM for the browser did not build" _run "BROKEN=${step}"; done

t_case "a host the pinned Emscripten does not cover leaves an empty folder for the COPY"
_out="$(_run MACHINE=aarch64)"; t_assert_eq 0 "$?"
t_assert_contains "${_out}" "No TVM for the browser here"
t_assert_eq "" "$(cat "${CALLS}")$(find "${OUT}" -type f)"

t_case "the stage hangs off base, so it runs beside the other builds, and the final stage copies its folder"
t_assert_grep "${MEDIA}" '^FROM base AS tvm-web$'
t_assert_grep "${MEDIA}" '^COPY --link --from=tvm-web /usr/local/lib/tvm-web /usr/local/lib/tvm-web$'

t_summary
