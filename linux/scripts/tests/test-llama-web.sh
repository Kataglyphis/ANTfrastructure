#!/usr/bin/env bash
# Stubs stand in for Emscripten, CMake and wllama: this proves the build's pins, flags, files and failures, never a real wasm module.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
WEB="${TESTS_DIR}/../03-media/build/llama-web"
MEDIA="${TESTS_DIR}/../../Dockerfile.media"
t_source_functions "${WEB}/build-llama-web.sh" llama_web_fetch llama_web_compile llama_web_wasm_opt llama_web_build llama_web_install main || exit 1
# shellcheck source=web-build-fixture.sh
source "${TESTS_DIR}/web-build-fixture.sh"
clone_or_update_repo() { _stub_clone "$@" LICENCE llama.cpp/LICENSE; }
tar() { mkdir -p "$4/esm"; printf 'script' > "$4/esm/index.js"; printf 'types' > "$4/esm/index.d.cts"; }
python3() { _stub_emdawn "$6"; }
emcmake() { printf 'configure %s | CC=%s wrapper=%s\n' "${*:2}" "${CC-}" "$(printenv EM_COMPILER_WRAPPER)" >> "${CALLS}"; }
# Binaryen alone is configured without emcmake; a module says which wasm-opt it went through.
cmake() {
  local opt="${LLAMA_WEB_WORK_DIR}/emsdk/upstream/bin/wasm-opt"
  if [ "$1" = -S ]; then printf 'configure %s\n' "${*:5}" >> "${CALLS}"; return 0; fi
  if [ "$4" = wasm-opt ]; then mkdir -p "$2/bin" "${opt%/*}"; printf 'patched' > "$2/bin/wasm-opt"; if _breaks wasm-opt; then return 1; fi; return 0; fi
  _stub_build "$2" wllama.wasm || return $?
  printf '%s, %s wasm-opt' "${2##*/}" "$(cat "${opt}" 2>/dev/null || printf 'stock')" > "$2/wllama.wasm"
}
node() { printf 'pack %s\n' "${1##*/}" >> "${CALLS}"; printf 'packed %s' "$(cat "$2")" > "$3"; if _breaks "pack ${3##*/}"; then return 1; fi; }
bash() { printf 'patch %s %s\n' "${2##*/}" "${3##*/}" >> "${CALLS}"; if _breaks "patch ${2##*/}"; then return 1; fi; }
_media_find_core_dir() { printf '/core'; }

_engine LLAMA WLLAMA_REPO=wllama WLLAMA_COMMIT=wllama-pin WLLAMA_VERSION=4.1.0 WLLAMA_NPM_SHA256=npm-sum WLLAMA_NPM_BASE=https://npm EMDAWNWEBGPU_VERSION=v1 EMDAWNWEBGPU_SHA256=dawn-sum \
  BINARYEN_REPO=https://git/binaryen.git ORT_EMSDK_BINARYEN_COMMIT=binaryen-pin BINARYEN_GCC16_PATCH=/patches/gcc16.patch

t_case "both modules, their script and every licence text ship"
_ships LICENSE VERSION licenses/dawn-LICENSE licenses/emscripten-LICENSE licenses/llama.cpp-LICENSE licenses/musl-COPYRIGHT wllama-compat.wasm wllama.d.ts wllama.js wllama.wasm
t_assert_eq "4.1.0 script" "$(cat "${OUT}/VERSION") $(cat "${OUT}/wllama.js")"

t_case "the first module goes through Emscripten's own wasm-opt, Safari's through the one with wllama's patch"
t_assert_eq "packed build, stock wasm-opt" "$(cat "${OUT}/wllama.wasm")"
t_assert_eq "packed build-compat, patched wasm-opt" "$(cat "${OUT}/wllama-compat.wasm")"
t_assert_eq "clone binaryen binaryen-pin,patch gcc16.patch binaryen,patch binaryen-asyncify-try.patch binaryen," "$(grep -e '^clone binaryen' -e '^patch' "${CALLS}" | tr '\n' ',')"

t_case "everything that is fetched comes at its pin, with llama.cpp from the commit wllama names"
t_assert_eq "clone wllama wllama-pin,git submodule update --init --depth 1 -- llama.cpp,fetch wllama-4.1.0.tgz npm-sum,fetch emdawnwebgpu_pkg-v1.zip dawn-sum,clone emsdk emsdk-pin,emsdk emsdk," "$(head -6 "${CALLS}" | tr '\n' ',')"

t_case "the GPU is in both, waits through JSPI in one and Asyncify in the other, and takes Dawn's bindings from the checked archive; the hub's cache wraps the build"
_run CC=aarch64-linux-gnu-gcc > /dev/null
_flags='^configure .*-DGGML_CCACHE=OFF -DGGML_WEBGPU=ON -DEMDAWNWEBGPU_DIR=[^ ]*/emdawn/emdawnwebgpu_pkg'
t_assert_grep "${CALLS}" "${_flags} -DGGML_WEBGPU_JSPI=ON \\| CC= wrapper=/cache/launcher\$"
t_assert_grep "${CALLS}" "${_flags} -DGGML_WEBGPU_JSPI=OFF -DWLLAMA_COMPAT=ON \\| CC= wrapper=/cache/launcher\$"

t_case "each step that fails names itself"
_refuses "ERROR the emsdk pins could not be read" _run BROKEN=pins
for step in "clone wllama" "clone emsdk" submodules "fetch wllama-4.1.0.tgz" "fetch emdawnwebgpu_pkg-v1.zip"; do
  _refuses "ERROR fetching wllama, llama.cpp or the pinned emsdk failed" _run "BROKEN=${step}"
done
_refuses "ERROR the Emscripten environment could not be set up" _run BROKEN=launcher
for step in "build build" "pack packed.wasm" "clone binaryen" "patch gcc16.patch" "patch binaryen-asyncify-try.patch" wasm-opt "build build-compat" "pack packed-compat.wasm"; do _refuses "ERROR llama.cpp for the browser did not build" _run "BROKEN=${step}"; done

t_case "a host the pinned Emscripten does not cover leaves an empty folder for the COPY"
_out="$(_run MACHINE=aarch64)"; t_assert_eq 0 "$?"
t_assert_contains "${_out}" "No llama.cpp for the browser here"
t_assert_eq "" "$(cat "${CALLS}")$(find "${OUT}" -type f)"

t_case "the stage hangs off base, so it runs beside the other builds, and the final stage copies its folder"
t_assert_grep "${MEDIA}" '^FROM base AS llama-web$'
t_assert_grep "${MEDIA}" 'source=linux/scripts/patches/binaryen/001-gcc16-directory-iterator-stub.patch,target=/opt/scripts/patches/binaryen/001-gcc16-directory-iterator-stub.patch,readonly'
t_assert_grep "${MEDIA}" '^COPY --link --from=llama-web /usr/local/lib/llama-web /usr/local/lib/llama-web$'

unset -f node
t_needs "node" command -v node
t_case "the browser check takes the right answer only, from the right module, on the threads and the device it asked for"
_verdict() { node -e 'const { verdict } = require(process.argv[1]); const [reply, wanted] = JSON.parse(process.argv[2]); console.log(verdict({ modules: ["a.wasm"], ...reply }, { module: "a.wasm", ...wanted }));' "${TESTS_DIR}/../llama-web-check.js" "$1"; }
t_assert_contains "$(_verdict '[{"text":"defgh","threads":true,"gpu":[0,0],"modules":["b.wasm"]},{"plain":false,"gpu":false}]')" "the page loaded b.wasm, not a.wasm"
t_assert_contains "$(_verdict '[{"text":"defgh","threads":true,"gpu":[0,0],"modules":["a.wasm","b.wasm"]},{"plain":false,"gpu":false}]')" "the page loaded a.wasm,b.wasm, not a.wasm"
t_assert_eq null "$(_verdict '[{"text":"defgh","threads":true,"gpu":[0,0]},{"plain":false,"gpu":false}]')"
t_assert_eq null "$(_verdict '[{"text":"defgh","threads":true,"gpu":[3,3]},{"plain":false,"gpu":true}]')"
t_assert_contains "$(_verdict '[{"text":"xxxxx","threads":true,"gpu":[0,0]},{"plain":false,"gpu":false}]')" 'was answered with "xxxxx"'
t_assert_contains "$(_verdict '[{"text":"defgh","threads":true,"gpu":[0,0]},{"plain":true,"gpu":false}]')" "threads are on on a plain page"
t_assert_contains "$(_verdict '[{"text":"defgh","threads":true,"gpu":[2,3]},{"plain":false,"gpu":true}]')" "2 of 3 layers ran on the GPU"
t_assert_contains "$(_verdict '[{"text":"defgh","threads":true,"gpu":[0,0]},{"plain":false,"gpu":true}]')" "0 of 0 layers ran on the GPU"
t_assert_contains "$(_verdict '[{"error":"boom"},{"plain":false,"gpu":false}]')" "boom"

t_summary
