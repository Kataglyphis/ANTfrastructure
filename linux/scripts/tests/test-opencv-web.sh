#!/usr/bin/env bash
# Stubs stand in for Emscripten, CMake and OpenCV.js: this proves the build's flags, environment, failures and check, never a real wasm module.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
WEB="${TESTS_DIR}/../03-media/build/opencv-web"
SUBJECT="${WEB}/build-opencv-web.sh"
CHECK="${WEB}/opencv-web-check.js"
MEDIA="${TESTS_DIR}/../../Dockerfile.media"
t_source_functions "${SUBJECT}" opencv_web_fetch opencv_web_clear_native_env opencv_web_env opencv_web_build opencv_web_notices main || exit 1
WORK="$(mktemp -d)" || exit 1
trap 'rm -rf "${WORK}"' EXIT
export CALLS="${WORK}/calls"
OUT="${WORK}/out"

# The one step a case makes fail.
BROKEN=
_breaks() { case "${BROKEN}" in "$1") return 0 ;; esac; return 1; }
uname() { printf '%s\n' "${MACHINE:-x86_64}"; }
ort_emsdk_load_pins() { export ORT_EMSDK_COMMIT=emsdk-pin; }
clone_or_update_repo() { printf 'clone %s %s\n' "$1" "$3" >> "${CALLS}"; mkdir -p "$2"; printf 'licence' > "$2/LICENSE"; printf ':\n' > "$2/emsdk_env.sh"; }
ort_emsdk_install() { printf 'emsdk %s\n' "${1##*/}" >> "${CALLS}"; }
compiler_cache_launcher_env() { :; }
compiler_cache_launcher() { _breaks launcher && return 1; printf '/cache/launcher'; }
python3() { printf 'configure %s | CC=%s LDFLAGS=%s SYSROOT=%s wrapper=%s launcher=%s\n' "${*:2}" "${CC-}" "${LDFLAGS-}" "${CMAKE_SYSROOT-}" "$(printenv EM_COMPILER_WRAPPER)" "$(printenv CMAKE_CXX_COMPILER_LAUNCHER)" >> "${CALLS}"; mkdir -p "$2/bin"; }
media_jobs() { printf 3; }
cmake() {
  if [ "$1" = --install ]; then
    printf 'notices %s\n' "$*" >> "${CALLS}"; mkdir -p "$6/share/licenses/opencv5"
    if ! _breaks "no notice"; then printf 'zlib' > "$6/share/licenses/opencv5/zlib-LICENSE"; fi
    if _breaks notices; then return 1; fi
    return 0
  fi
  printf 'build %s\n' "$*" >> "${CALLS}"; printf js > "$2/bin/opencv.js"; printf wasm > "$2/bin/opencv_js.wasm"; if _breaks "build ${2##*/}"; then return 7; fi
}
node() { printf 'check %s\n' "${2##*/}" >> "${CALLS}"; if _breaks "check ${2##*/}"; then return 1; fi; }
retry() { shift 3; "$@"; }
info() { echo "$1"; }
err() { info "ERROR $1"; exit 1; }

# <text> <command>...: the command exits 1 and says the text.
_refuses() { local text="$1" out rc=0; shift; out="$("$@" 2>&1)" || rc=$?; t_assert_eq 1 "${rc}" "$*"; t_assert_contains "${out}" "${text}"; }

# <VAR=value>...: main in a fresh output folder, its calls in CALLS.
_run() {
  : > "${CALLS}"
  rm -rf "${OUT}" "${OUT}.work"
  ( for setting in "$@"; do export "${setting?}"; done
    export OPENCV_REPO=cv EMSDK_REPO=em OPENCV_VERSION=5.1.0 SCRIPT_DIR=/scripts OPENCV_WEB_OUTPUT_DIR="${OUT}" OPENCV_WEB_WORK_DIR="${OUT}.work"
    set -e; main ) 2>&1
}

t_case "both builds are SIMD builds with a separate wasm file, and only one has threads"
_run > "${WORK}/log"; t_assert_eq 0 "$?" "$(cat "${WORK}/log")"
t_assert_eq "2" "$(grep -c -e '^configure .*--build_wasm --simd .*--disable_single_file' "${CALLS}")"
t_assert_eq "threads" "$(sed -n 's|^configure .*/\([a-z]*\) --build_wasm --simd --threads .*|\1|p' "${CALLS}")"
t_assert_eq "simd threads" "$(sed -n 's/^check //p' "${CALLS}" | xargs)" "each build is run before it ships"
t_assert_eq "LICENSE VERSION licenses/zlib-LICENSE simd/opencv.js simd/opencv_js.wasm threads/opencv.js threads/opencv_js.wasm" \
  "$(cd "${OUT}" && find . -type f | sed 's|^\./||' | LC_ALL=C sort | xargs)"
t_assert_fails test -e "${OUT}.work"

t_case "the version and the texts of the libraries inside ship beside the builds"
t_assert_eq "5.1.0 zlib" "$(cat "${OUT}/VERSION") $(cat "${OUT}/licenses/zlib-LICENSE")"
t_assert_grep "${CALLS}" '^notices --install .*/simd --component licenses --prefix '
_refuses "ERROR OpenCV's licence texts could not be installed" _run BROKEN=notices
_refuses "ERROR OpenCV's licence texts could not be installed" _run "BROKEN=no notice"

t_case "Emscripten comes at ONNX Runtime Web's pin, and OpenCV at its own"
t_assert_eq "clone cv 5.1.0,clone em emsdk-pin,emsdk emsdk," "$(grep -e '^clone' -e '^emsdk' "${CALLS}" | tr '\n' ',')"
_run OPENCV_COMMIT=abc > /dev/null
t_assert_grep "${CALLS}" '^clone cv abc$'

t_case "no native or foreign toolchain setting reaches Emscripten, and the hub's cache wraps it"
_run CC=aarch64-linux-gnu-gcc LDFLAGS=-fuse-ld=lld CMAKE_SYSROOT=/sysroot > /dev/null
t_assert_eq "2" "$(grep -c -e '| CC= LDFLAGS= SYSROOT= wrapper=/cache/launcher launcher=/cache/launcher$' "${CALLS}")"
t_assert_eq "2" "$(grep -c -e '--cmake_option=-DENABLE_CCACHE=OFF' "${CALLS}")" "OpenCV must not pick a cache of its own"

t_case "a build that fails, a module that does not compute and a missing cache each fail the step"
_refuses "ERROR the SIMD build of OpenCV.js failed" _run "BROKEN=build simd"
_refuses "ERROR the threaded build of OpenCV.js failed" _run "BROKEN=check threads"
_refuses "ERROR the Emscripten environment could not be set up" _run BROKEN=launcher

t_case "a host the pinned Emscripten does not cover leaves an empty folder for the COPY"
_out="$(_run MACHINE=aarch64)"; t_assert_eq 0 "$?"
t_assert_contains "${_out}" "No OpenCV.js here"
t_assert_eq "" "$(cat "${CALLS}")$(find "${OUT}" -type f)"

t_case "the stage hangs off base, so it runs beside the other builds, and the final stage copies its folder"
t_assert_grep "${MEDIA}" '^FROM base AS opencv-web$'
t_assert_grep "${MEDIA}" '^COPY --link --from=opencv-web /usr/local/lib/opencv-web /usr/local/lib/opencv-web$'

unset -f node python3 cmake uname
t_needs "node" command -v node
# <gray> <offset>: an opencv.js stand-in with the right model answer plus the offset.
_fake_module() {
  mkdir -p "${WORK}/fake"
  cat > "${WORK}/fake/opencv.js" <<JS
class Mat { constructor(r, c, t) { this.data = new Uint8Array(r * c * (t === 'c3' ? 3 : 4)); } }
let input;
module.exports = async () => ({
  Mat, Scalar: class {}, Size: class {}, CV_8UC3: 'c3', CV_8UC4: 'c4', COLOR_RGBA2GRAY: 1,
  cvtColor: (from, to) => { to.data = [$1]; }, FS_createDataFile: () => {}, blobFromImage: (image) => { input = image.data; },
  readNetFromONNX: () => ({ setInput: () => {}, forward: () => ({ data32F: Float32Array.from({ length: 16 },
    (_, i) => input[3 * i] + 2 * input[3 * i + 1] + 3 * input[3 * i + 2] + $2) }) }),
});
JS
  node "${CHECK}" "${WORK}/fake" 2>&1
}

t_case "the check passes a module that computes, and names a wrong image or model answer"
t_assert_ok _fake_module 76 0
_refuses "cvtColor made 75 of pure red, not 76" _fake_module 75 0
_refuses "dnn answered 9," _fake_module 76 1
_refuses "Cannot find module" node "${CHECK}" "${WORK}/no-such"

t_summary
