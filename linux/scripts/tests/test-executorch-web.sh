#!/usr/bin/env bash
# Stubs stand in for Emscripten, CMake, PyTorch and ExecuTorch: this proves the build's pins, flags, files and failures, never a real wasm module.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: linux/scripts/03-media/build/executorch-web/*
WEB="${TESTS_DIR}/../03-media/build/executorch-web"
MEDIA="${TESTS_DIR}/../../Dockerfile.media"
t_source_functions "${WEB}/build-executorch-web.sh" executorch_web_torch_sources executorch_web_fetch executorch_web_pin_bindings executorch_web_build executorch_web_build_cpu executorch_web_install_shared main || exit 1
# shellcheck disable=SC2034  # read by the lifted executorch_web_fetch
EXECUTORCH_WEB_MODULES=(third-party/flatcc backends/xnnpack/third-party/XNNPACK)
# shellcheck source=web-build-fixture.sh
source "${TESTS_DIR}/web-build-fixture.sh"
PORT_LINE='target_link_options(x PUBLIC "--use-port=emdawnwebgpu")'
clone_or_update_repo() {
  printf 'into %s\n' "${2##*/}" >> "${CALLS}"
  _stub_clone "$@" LICENSE third-party/{flatbuffers/LICENSE,pocketfft/LICENSE.md} kernels/optimized/third-party/eigen/COPYING.MPL2 \
    backends/xnnpack/third-party/{XNNPACK,cpuinfo,pthreadpool,FP16,FXdiv}/LICENSE backends/webgpu/CMakeLists.txt || return 1
  printf '%s\n%s\n' "${PORT_LINE}" "$(if ! _breaks "port moved"; then printf '%s' "${PORT_LINE}"; fi)" > "$2/backends/webgpu/CMakeLists.txt"
}
git() {
  if [ "$1" = init ]; then mkdir -p "$3/aten/src/ATen" "$3/torch/headeronly" "$3/c10" "$3/torchgen"; printf 'text' > "$3/LICENSE"; printf '#define A @AT_MKL@\n' > "$3/aten/src/ATen/Config.h.in"; return 0; fi
  printf 'git %s\n' "${*:3}" >> "${CALLS}"
  case "$*" in *"${BROKEN:-no such call}"*) return 1 ;; esac
}
host_python_bin() { printf 'host-python'; }
uv() { printf 'uv %s\n' "$*" >> "${CALLS}"; if _breaks "$1"; then return 1; fi; }
python3() { _stub_emdawn "$6"; }
emcmake() {
  printf 'configure %s | CC=%s wrapper=%s torch=%s\n' "${*:2}" "${CC-}" "$(printenv EM_COMPILER_WRAPPER)" "$(cat "${PYTHONPATH}/torch/include/ATen/Config.h" "${PYTHONPATH}/torchgen/packaged/ATen/Config.h" 2>&1 | xargs)" >> "${CALLS}"
}
cmake() { printf 'build %s\n' "$*" >> "${CALLS}"; _stub_build "$2" executorch-web.js executorch-web.wasm; }

_engine EXECUTORCH EXECUTORCH_REPO=et PYTORCH_REPO=pt EXECUTORCH_COMMIT=et-pin EXECUTORCH_TORCH_COMMIT=pt-pin EXECUTORCH_VERSION=v1.7.0 \
  EMDAWNWEBGPU_VERSION=v1 EMDAWNWEBGPU_SHA256=dawn-sum PY_PYYAML_VERSION=6 PY_TYPING_EXTENSIONS_VERSION=4

t_case "five builds and every licence text ship, each build after it computed"
_ships LICENSE VERSION licenses/{FP16,FXdiv,XNNPACK,cpuinfo,dawn,eigen,emscripten,flatbuffers}-LICENSE licenses/musl-COPYRIGHT licenses/{pocketfft,pthreadpool,pytorch}-LICENSE \
  {simd-relaxed,simd,threads-relaxed,threads,webgpu}/executorch-web.{js,wasm}
t_assert_eq "simd threads simd-relaxed threads-relaxed webgpu" "$(sed -n 's/^check //p' "${CALLS}" | xargs)"
t_assert_eq "1.7.0" "$(cat "${OUT}/VERSION")"

t_case "threads, relaxed SIMD and the GPU are each in the builds named after them, and each keeps the kernels for the CPU"
_options() { sed -n "s|^configure .* -B [^ ]*/\\([a-z-]*\\) .*$1.*|\\1|p" "${CALLS}" | xargs; }
t_assert_eq "threads threads-relaxed" "$(_options '-DEXECUTORCH_WEB_THREADS=ON')"
t_assert_eq "simd-relaxed threads-relaxed" "$(_options '-DXNNPACK_ENABLE_WASMRELAXEDSIMD=ON')"
t_assert_eq "simd threads webgpu" "$(_options '-DXNNPACK_ENABLE_WASMRELAXEDSIMD=OFF')"
t_assert_eq "webgpu" "$(_options '-DEXECUTORCH_BUILD_WEBGPU=ON -DEXECUTORCH_BUILD_WASM_WEBGPU=ON')"
t_assert_eq "simd threads simd-relaxed threads-relaxed webgpu" "$(_options '-DEXECUTORCH_BUILD_XNNPACK=ON')"

t_case "each source comes at its pin, ExecuTorch in a folder of its own name with only the submodules it links"
t_assert_grep "${CALLS}" '^clone et et-pin$'
t_assert_grep "${CALLS}" '^into executorch$'
t_assert_grep "${CALLS}" '^git submodule update --init --depth 1 -- third-party/flatcc backends/xnnpack/third-party/XNNPACK$'
t_assert_grep "${CALLS}" '^git fetch -q --depth 1 --filter=blob:none pt pt-pin$'
t_assert_grep "${CALLS}" '^fetch emdawnwebgpu_pkg-v1.zip dawn-sum$'
t_assert_grep "${CALLS}" '^uv pip install .* pyyaml==6 typing_extensions==4$'

t_case "the stand-in torch has the headers and the operator lists, with every library switched off"
t_needs "symbolic links" t_posix_symlinks
t_assert_eq 5 "$(grep -c -e '^configure .* torch=#define A 0 #define A 0$' "${CALLS}")"

t_case "the hub's cache wraps the build, never a ccache that ExecuTorch finds, and no foreign setting reaches it"
_run CC=aarch64-linux-gnu-gcc > /dev/null
t_assert_eq 5 "$(grep -c -e '^configure .*-DCCACHE_PROGRAM=OFF .*| CC= wrapper=/cache/launcher ' "${CALLS}")"

t_case "both links name the checked WebGPU bindings, and a source that names them elsewhere is refused"
EXECUTORCH_WEB_WORK_DIR="${WORK}/bindings"
clone_or_update_repo et "${EXECUTORCH_WEB_WORK_DIR}/executorch" pin
executorch_web_pin_bindings
t_assert_eq 2 "$(grep -c -e "--use-port=${WORK}/bindings/emdawn/emdawnwebgpu_pkg/emdawnwebgpu.port.py\"" "${EXECUTORCH_WEB_WORK_DIR}/executorch/backends/webgpu/CMakeLists.txt")"
_refuses "ERROR ExecuTorch's WebGPU bindings could not be pinned" _run "BROKEN=port moved"

t_case "each step that fails names itself"
_refuses "ERROR the emsdk pins could not be read" _run BROKEN=pins
for step in "clone et" "clone emsdk" "submodule update" "fetch -q" checkout venv pip "fetch emdawnwebgpu_pkg-v1.zip"; do
  _refuses "ERROR fetching ExecuTorch, PyTorch's headers or the pinned emsdk failed" _run "BROKEN=${step}"
done
_refuses "ERROR the single-thread build of ExecuTorch for the browser failed" _run "BROKEN=build simd"
_refuses "ERROR the threaded build of ExecuTorch for the browser failed" _run "BROKEN=check threads"
_refuses "ERROR the WebGPU build of ExecuTorch for the browser failed" _run "BROKEN=build webgpu"

t_case "a host the pinned Emscripten does not cover leaves an empty folder for the COPY"
_out="$(_run MACHINE=aarch64)"; t_assert_eq 0 "$?"
t_assert_contains "${_out}" "No ExecuTorch for the browser here"
t_assert_eq "" "$(cat "${CALLS}")$(find "${OUT}" -type f)"

t_case "the stage hangs off base, so it runs beside the other builds, and the final stage copies its folder"
t_assert_grep "${MEDIA}" '^FROM base AS executorch-web$'
t_assert_grep "${MEDIA}" '^COPY --link --from=executorch-web /usr/local/lib/executorch-web /usr/local/lib/executorch-web$'

t_case "a threaded page starts the threads it asked for, not one per core"
t_assert_contains "$(cat "${WEB}/CMakeLists.txt")" "-sPTHREAD_POOL_SIZE=Module['threads']"
unset -f node
t_needs "node" command -v node
_cores() { node -e 'const Module = JSON.parse(process.argv[2]); let library; const addToLibrary = (l) => { library = l; }; eval(require("fs").readFileSync(process.argv[1], "utf8")); console.log(library.emscripten_num_logical_cores());' "${WEB}/cores.js" "$1"; }
t_assert_eq "3 1" "$(_cores '{"threads":3}') $(_cores '{}')"

# <expression> [members]: an executorch-web.js whose model answers so, and the check over it.
_fake_runtime() {
  mkdir -p "${WORK}/fake"
  printf 'export default async () => ({ %s Tensor: { fromArray: (shape, x) => x }, Module: { load: () => ({ forward: async (x) => [{ data: %s }] }) } });\n' "${2:-}" "$1" > "${WORK}/fake/executorch-web.js"
  node "${WEB}/executorch-web-check.mjs" "${WORK}/fake" 2>&1
}
t_case "the check passes a runtime that computes, and one that answers wrong or nothing is red"
_right='Float32Array.from({ length: 16 }, (_, i) => x[i] + 2 * x[16 + i] + 3 * x[32 + i])'
t_assert_contains "$(_fake_runtime "${_right}")" "executorch-web-check: fake computes"
t_assert_contains "$(_fake_runtime 'x.slice(0, 16)')" "the probe model answered 0,1,2,3"
t_assert_fails _fake_runtime 'new Float32Array(0)'

t_case "a threaded build whose kernels stay on one thread is red, though it computes"
t_assert_contains "$(_fake_runtime "${_right}" "PThread: { runningWorkers: [1] },")" "executorch-web-check: fake computes"
t_assert_contains "$(_fake_runtime "${_right}" "PThread: { runningWorkers: [] },")" "0 threads help the first, not 1"
t_assert_contains "$(cat "${WEB}/CMakeLists.txt")" "-sEXPORTED_RUNTIME_METHODS=PThread"
t_assert_contains "$(cat "${WEB}/CMakeLists.txt")" "src/portable-api.c src/memory.c src/pthreads.c src/fastpath.c)"

t_summary
