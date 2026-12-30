#!/usr/bin/env bash
# Stubs stand in for Emscripten, CMake and IREE: this proves the browser build's flags, environment, files and failures, never a real wasm module.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: linux/scripts/03-media/build/iree-web/* linux/scripts/tests/iree-web-cases.mjs
WEB="${TESTS_DIR}/../03-media/build/iree-web"
PY="${PREFLIGHT_PYTHON:-python3}"
MEDIA="${TESTS_DIR}/../../Dockerfile.media"
t_source_functions "${WEB}/build-iree-web.sh" iree_web_fetch iree_web_host_tools iree_web_build iree_web_install_shared main || exit 1
t_source_functions "${WEB}/../web/emscripten-env.sh" web_fetch_emsdk web_clear_native_env web_emscripten_env web_build_wanted web_build_install web_install_version || exit 1
t_private_tmpdir
WORK="$(t_mktemp -d)"
# shellcheck source=web-build-fixture.sh
source "${TESTS_DIR}/web-build-fixture.sh"
clone_or_update_repo() {
  printf 'clone %s %s\n' "$1" "$3" >> "${CALLS}"
  _breaks "clone $1" && return 1
  mkdir -p "$2/build_tools/scripts/git" "$2/third_party/flatcc" "$2/upstream/emscripten/system/lib/libc/musl" "$2/runtime/src/iree/hal/drivers/webgpu"
  printf 'third_party/flatcc\nthird_party/benchmark\n' > "$2/build_tools/scripts/git/runtime_submodules.txt"
  printf 'licence of %s' "$1" | tee "$2/LICENSE" "$2/third_party/flatcc/LICENSE" "$2/upstream/emscripten/LICENSE" > "$2/upstream/emscripten/system/lib/libc/musl/COPYRIGHT"
  printf 'calls' > "$2/runtime/src/iree/hal/drivers/webgpu/webgpu_imports.mjs"
  printf ':\n' > "$2/emsdk_env.sh"
}
git() { printf 'git %s\n' "${*:3}" >> "${CALLS}"; if _breaks submodules; then return 1; fi; }
python3() { printf 'library %s\n' "${3##*/}" >> "${CALLS}"; printf 'js' > "$4"; if _breaks library; then return 1; fi; }
emcc() { printf 'emcc %s\n' "$*" >> "${CALLS}"; printf 'object' > "${!#}"; chmod 640 "${!#}"; _breaks kernel && return 1; return 0; }
emcmake() { printf 'configure %s | CC=%s LDFLAGS=%s wrapper=%s launcher=%s\n' "${*:2}" "${CC-}" "${LDFLAGS-}" "$(printenv EM_COMPILER_WRAPPER)" "$(printenv CMAKE_CXX_COMPILER_LAUNCHER)" >> "${CALLS}"; }
cmake() {
  printf 'cmake %s | CC=%s\n' "$*" "${CC-}" >> "${CALLS}"
  [ "$1" = --build ] || return 0
  mkdir -p "$2"; printf 'js' > "$2/iree-web.js"; printf 'wasm' > "$2/iree-web.wasm"
  if _breaks "build ${2##*/}"; then return 7; fi
}

mkdir -p "${WORK}/patches"
printf 'printf "patches %%s %%s\\n" "$1" "${2##*/}" >> "${CALLS}"\n[ "${BROKEN}" != patches ]\n' > "${WORK}/patches/apply-iree-patches.sh"

# <VAR=value>...: main in a fresh output folder, its calls in CALLS.
_run() {
  : > "${CALLS}"
  rm -rf "${OUT}" "${OUT}.work"
  ( export BROKEN; for setting in "$@"; do export "${setting?}"; done
    export IREE_REPO=iree EMSDK_REPO=em IREE_VERSION=v3.15.0 SCRIPT_DIR="${WEB}" IREE_WEB_OUTPUT_DIR="${OUT}" IREE_WEB_WORK_DIR="${OUT}.work" IREE_PATCHES_DIR="${WORK}/patches"
    set -e; main ) 2>&1
}

t_case "both builds come from one patched source, and only one has threads"
_ships LICENSE VERSION iree-web.mjs kernel-tls.o licenses/emscripten-LICENSE licenses/flatcc-LICENSE licenses/musl-COPYRIGHT simd/iree-web.js simd/iree-web.wasm threads/iree-web.js threads/iree-web.wasm webgpu_imports.mjs
t_assert_eq "simd OFF,threads ON," "$(sed -n 's|^configure .* -B [^ ]*/\([a-z]*\) .*-DIREE_ENABLE_THREADING=\([A-Z]*\) .*|\1 \2|p' "${CALLS}" | tr '\n' ',')"
t_assert_eq "simd threads" "$(sed -n 's/^check //p' "${CALLS}" | xargs)" "each build is opened before it ships"
t_assert_eq "3.15.0" "$(cat "${OUT}/VERSION")"

t_case "every shipped file is readable for every user, though the compiler cache writes objects that are not"
t_needs "POSIX modes" t_posix_modes
t_assert_eq "" "$(find "${OUT}/kernel-tls.o" "${OUT}" -type f ! -perm -004 2>&1)"

t_case "IREE comes at its pin with only the runtime's submodules, patched before anything is configured"
t_assert_eq "clone iree v3.15.0,git submodule update --init --depth 1 -- third_party/flatcc third_party/benchmark,patches runtime src,clone em emsdk-pin,emsdk emsdk," "$(head -5 "${CALLS}" | tr '\n' ',')"

t_case "the host tools are native, without the image's cross settings, and Emscripten sees none either"
_run CC=aarch64-linux-gnu-gcc LDFLAGS=-fuse-ld=lld > /dev/null
t_assert_grep "${CALLS}" '^cmake .*/host .*-DCMAKE_C_COMPILER=/usr/bin/gcc .*-DCMAKE_C_COMPILER_LAUNCHER=/cache/launcher .*-DIREE_BUILD_COMPILER=OFF .*[|] CC=$'
t_assert_eq 2 "$(grep -c -e '^configure .*-DIREE_HOST_BIN_DIR=[^ ]*/host/tools | CC= LDFLAGS= wrapper=/cache/launcher launcher=/cache/launcher$' "${CALLS}")"

t_case "each step that fails names itself"
_refuses "ERROR the emsdk pins could not be read" _run BROKEN=pins
for step in "clone iree" "clone em" submodules patches; do
  _refuses "ERROR fetching IREE, its patches or the pinned emsdk failed" _run "BROKEN=${step}"
done
_refuses "ERROR IREE's host tools did not build" _run "BROKEN=build host"
_refuses "ERROR IREE's host tools did not build" _run BROKEN=launcher
for step in library kernel; do _refuses "ERROR IREE's shared browser files could not be installed" _run "BROKEN=${step}"; done
_refuses "ERROR the single-thread build of IREE for the browser failed" _run "BROKEN=build simd"
_refuses "ERROR the threaded build of IREE for the browser failed" _run "BROKEN=check threads"

t_case "a host the pinned Emscripten does not cover leaves an empty folder for the COPY"
_out="$(_run MACHINE=aarch64)"; t_assert_eq 0 "$?"
t_assert_contains "${_out}" "No IREE for the browser here"
t_assert_eq "" "$(cat "${CALLS}")$(find "${OUT}" -type f)"

t_case "the stage hangs off base, so it runs beside the other builds, and the final stage copies its folder"
t_assert_grep "${MEDIA}" '^FROM base AS iree-web$'
t_assert_grep "${MEDIA}" '^COPY --link --from=iree-web /usr/local/lib/iree-web /usr/local/lib/iree-web$'

unset -f python3 node
t_case "every function the two headers import gets a line that calls its host, and a header without one is refused"
_src="${WORK}/src/runtime/src/iree"
mkdir -p "${_src}/hal/drivers/webgpu" "${_src}/async/platform/js"
printf '__attribute__((import_module("iree_webgpu"), import_name("device_queue")))\nextern uint32_t iree_wgpu_device_queue(\n    uint32_t device);\n' > "${_src}/hal/drivers/webgpu/webgpu_imports.h"
printf '__attribute__((import_module("iree_proactor"), import_name("wake"))) extern void iree_js_wake(void);\n' > "${_src}/async/platform/js/imports.h"
t_assert_ok "${PY}" -I "${WEB}/js-library.py" "${WORK}/src" "${WORK}/library.js"
t_assert_eq "addToLibrary({|  iree_wgpu_device_queue: (...a) => Module['iree'].webgpu.device_queue(...a),|  iree_js_wake: (...a) => Module['iree'].proactor.wake(...a),|});|" "$(tr -d '\r' < "${WORK}/library.js" | tr '\n' '|')"
printf 'extern void iree_js_wake(void);\n' > "${_src}/async/platform/js/imports.h"
_refuses "async/platform/js/imports.h declares no import" "${PY}" -I "${WEB}/js-library.py" "${WORK}/src" "${WORK}/library.js"

t_needs "node" command -v node
# <answer>: an iree-web.mjs stand-in whose openIree ends so, and the check over it.
_fake_runtime() {
  mkdir -p "${WORK}/fake"
  printf 'export const openIree = async ({ threads, module }) => { %s };\n' "$1" > "${WORK}/fake/iree-web.mjs"
  node "${WEB}/iree-web-check.mjs" "${WORK}/fake" threads 2>&1
}
t_case "the interface hands a module, its input and every typed result over, and frees what it took"
_out="$(node "${TESTS_DIR}/iree-web-cases.mjs" "${WEB}/iree-web.mjs" "${WORK}/interface" 2>&1)"; t_assert_eq "0 cpu threads failure gpu timers" "$? $(tail -1 <<< "${_out}")" "${_out}"

t_case "the check passes a runtime that refuses 64 zero bytes, and one that takes them or cannot start is red"
t_assert_contains "$(_fake_runtime 'throw new Error(`INVALID_ARGUMENT ${threads} ${module.length}`);')" "iree-web-check: threads opens the CPU"
t_assert_contains "$(_fake_runtime 'return {};')" "threads: 64 zero bytes as a module gave: none"
t_assert_fails _fake_runtime 'throw new Error("IREE: no thread to work on");'

t_summary
