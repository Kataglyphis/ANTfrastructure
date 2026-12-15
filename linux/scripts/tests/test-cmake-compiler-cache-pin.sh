#!/usr/bin/env bash
# A real CMake configure of a subproject that FORCEs its launchers, as pthreadpool and XNNPACK do; not covered: a real compile through sccache.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/cmake-project-fixture.sh
source "${TESTS_DIR}/cmake-project-fixture.sh"
LIB="${TESTS_DIR}/../01-core/cmake-cache-linker.sh"

t_skip_unless "cmake" command -v cmake

_w="$(mktemp -d)"
trap 'rm -rf "${_w}"' EXIT
mkdir -p "${_w}/bin" "${_w}/nobin"
ln -s "$(command -v dirname)" "${_w}/nobin/dirname"
printf '#!/bin/sh\nexec "$@"\n' > "${_w}/bin/ccache"
chmod +x "${_w}/bin/ccache"
LAUNCHER=/opt/scripts/core/sccache-launcher.sh

# pthreadpool's CMakeLists.txt, lines 15-20 at the commit ONNX Runtime 1.31 pins.
_forcing_project() {
  local proj
  proj="$(_cmake_project 'add_subdirectory(sub)' "${_w}/p.XXXXXX")"
  mkdir -p "${proj}/sub"
  cat > "${proj}/sub/CMakeLists.txt" <<'EOF'
project(sub NONE)
FIND_PROGRAM(CCACHE_BINARY "ccache")
IF(CCACHE_BINARY)
  SET(CMAKE_CXX_COMPILER_LAUNCHER "${CCACHE_BINARY}" CACHE STRING "CXX compiler launcher" FORCE)
  SET(CMAKE_C_COMPILER_LAUNCHER "${CCACHE_BINARY}" CACHE STRING "C compiler launcher" FORCE)
ENDIF()
EOF
  printf '%s' "${proj}"
}

# _configure <project> <cmake args...>: the build dir after a configure with the stub ccache on PATH.
_configure() {
  local proj="$1"
  shift
  PATH="${_w}/bin:${PATH}" cmake -S "${proj}" -B "${proj}/b" "$@" >/dev/null 2>&1 || return 1
  printf '%s' "${proj}/b"
}

_cache_check() { bash -c 'source "$1"; "${@:2}"' _ "${LIB}" "$@"; }
_gate() { _cache_check cmake_assert_compiler_cache_pin "$@"; }

t_case "the pin keeps the launcher through a subproject that FORCEs ccache"
pin="$(bash -c 'source "$1"; a=(); append_cmake_compiler_cache_pin a "$2"; printf "%s\n" "${a[@]}"' _ "${LIB}" "${LAUNCHER}")"
t_assert_eq "-DCMAKE_C_COMPILER_LAUNCHER=${LAUNCHER}
-DCMAKE_CXX_COMPILER_LAUNCHER=${LAUNCHER}
-DCCACHE_BINARY=${LAUNCHER}" "${pin}"
mapfile -t pin_args <<<"${pin}"
b="$(_configure "$(_forcing_project)" "${pin_args[@]}")"
t_assert_rc 0 _gate "${b}" "${LAUNCHER}"

t_case "the launchers alone lose to the FORCE, and the gate says so"
b="$(_configure "$(_forcing_project)" "-DCMAKE_C_COMPILER_LAUNCHER=${LAUNCHER}" "-DCMAKE_CXX_COMPILER_LAUNCHER=${LAUNCHER}")"
t_assert_rc 1 _gate "${b}" "${LAUNCHER}"
t_assert_contains "$(_gate "${b}" "${LAUNCHER}" 2>&1)" "CMAKE_CXX_COMPILER_LAUNCHER=${_w}/bin/ccache, expected ${LAUNCHER}"

t_case "the environment alone loses too"
proj="$(_forcing_project)"
b="$(CMAKE_C_COMPILER_LAUNCHER="${LAUNCHER}" CMAKE_CXX_COMPILER_LAUNCHER="${LAUNCHER}" _configure "${proj}")"
t_assert_rc 1 _gate "${b}" "${LAUNCHER}"

t_case "the bare form is what build.py's --cmake_extra_defines takes"
t_assert_eq "CCACHE_BINARY=x" "$(bash -c 'source "$1"; a=(); append_cmake_compiler_cache_pin a x ""; printf "%s\n" "${a[@]}"' _ "${LIB}" | tail -n 1)"

t_case "no launcher pins nothing and gates nothing; a missing cache fails"
t_assert_eq "0" "$(bash -c 'source "$1"; a=(); append_cmake_compiler_cache_pin a ""; printf "%s" "${#a[@]}"' _ "${LIB}")"
t_assert_rc 0 _gate "${_w}/nowhere" ""
t_assert_rc 1 _gate "${_w}/nowhere" "${LAUNCHER}"

t_case "append_cmake_cache_linker_args pins a launcher the environment already set"
args="$(PATH="${_w}/bin:${PATH}" CMAKE_C_COMPILER_LAUNCHER="${LAUNCHER}" CMAKE_CXX_COMPILER_LAUNCHER="${LAUNCHER}" USE_LLD=false \
  bash -c 'source "$1"; a=(); append_cmake_cache_linker_args a; printf "%s\n" "${a[@]}"; printf "PIN=%s\n" "${CMAKE_COMPILER_CACHE_PIN}"' _ "${LIB}")"
t_assert_contains "${args}" "-DCCACHE_BINARY=${LAUNCHER}"
t_assert_contains "${args}" "PIN=${LAUNCHER}"

t_case "append_cmake_cache_linker_args takes the resolver's pick, even where no ccache binary exists (mutation)"
_linker() {
  env -u CMAKE_C_COMPILER_LAUNCHER -u CMAKE_CXX_COMPILER_LAUNCHER USE_LLD=false PATH="${_w}/nobin" "${BASH}" -c 'source "$1"; eval "$2"
    a=(); append_cmake_cache_linker_args a || { echo "RC=$?"; exit 0; }
    printf "%s\n" "${a[@]}"; printf "PIN=%s\n" "${CMAKE_COMPILER_CACHE_PIN:-}"' _ "${LIB}" "$1" 2>&1
}
_sc='compiler_cache_launcher_env() { echo ENV-SET >&2; }; compiler_cache_launcher() { printf %s /opt/scripts/core/sccache-launcher.sh; }'
args="$(_linker "${_sc}")"
t_assert_contains "${args}" "-DCCACHE_BINARY=${LAUNCHER}" "sccache is pinned although ccache is not on PATH"
t_assert_contains "${args}" "PIN=${LAUNCHER}"
t_assert_contains "${args}" "ENV-SET" "the server address is set in the compiling shell"

t_case "a dead sccache fails the configure, pins nothing, and its error reaches the log (mutation)"
args="$(_linker 'compiler_cache_launcher_env() { :; }; compiler_cache_launcher() { echo "ERROR: sccache is unusable" >&2; return 1; }')"
t_assert_contains "${args}" "ERROR: sccache is unusable"
t_assert_contains "${args}" "RC=1"
t_assert_eq "0" "$(printf '%s\n' "${args}" | grep -c -e LAUNCHER -e CCACHE_BINARY || true)" "no launcher is named, ccache least of all"

t_case "the USE_SCCACHE=0 opt-out pins nothing and configures uncached"
args="$(_linker 'compiler_cache_launcher_env() { :; }; compiler_cache_launcher() { return 0; }')"
t_assert_contains "${args}" "PIN="
t_assert_eq "0" "$(printf '%s\n' "${args}" | grep -c -e LAUNCHER -e CCACHE_BINARY || true)" "an empty pick pins nothing"

t_case "a caller without the resolver fails loudly instead of getting ccache by name (mutation)"
args="$(_linker '')"
t_assert_contains "${args}" "needs 01-core/common.sh, the one compiler-cache resolver"
t_assert_contains "${args}" "RC=1"

t_case "ONNX Runtime's native build stops when a subproject replaced its launcher"
ORT_LIB="${TESTS_DIR}/../03-media/build/onnxruntime/build/lib/common.sh"
_ort_run() {
  local dir="$1" recorded="$2"
  mkdir -p "${dir}/Release"
  printf 'CMAKE_C_COMPILER_LAUNCHER:STRING=%s\nCMAKE_CXX_COMPILER_LAUNCHER:STRING=%s\n' "${recorded}" "${recorded}" > "${dir}/Release/CMakeCache.txt"
  bash -c 'source "$1"; cross_build_is_active() { return 1; }; _ort_launcher="$3"
    assert_onnx_webgpu_static_plugin() { return 0; }; eval "$4"; run_onnx_native_build "$2" Release "ORT failed" true && printf "PASSED\n"' \
    _ "${LIB}" "${dir}" "${LAUNCHER}" "$(t_fn_src "${ORT_LIB}" run_onnx_native_build)" 2>&1
}
t_assert_contains "$(_ort_run "${_w}/ort-ok" "${LAUNCHER}")" "PASSED"
_rc=0; _out="$(_ort_run "${_w}/ort-forced" /usr/bin/ccache)" || _rc=$?
t_assert_eq "1" "${_rc}" "${_out}"
t_assert_contains "${_out}" "a subproject replaced the compiler cache"

t_case "LiteRT gates both of its configures on the pin"
LITERT="${TESTS_DIR}/../03-media/build/litert/build-litert.sh"
t_assert_contains "$(cat "${LITERT}")" 'cmake --preset "${preset}" "${cmake_args[@]}"
    cmake_assert_compiler_cache_pin "${LITERT_SRC}/litert/$(litert_build_subdir)" "${CMAKE_COMPILER_CACHE_PIN:-}"'
t_assert_contains "$(cat "${LITERT}")" 'cmake_assert_compiler_cache_pin "${c_api_build}" "${CMAKE_COMPILER_CACHE_PIN:-}"'

t_case "shared cache checks preserve first-value launcher and strict typed Boolean policies"
_entries="${_w}/entry policies"
mkdir -p "${_entries}"
printf 'A:STRING=first\nA:BOOL=second\nB:BOOL=ON\r\nLAUNCHER:STRING=/cache tool/runner=42\n' > "${_entries}/CMakeCache.txt"
t_assert_ok _cache_check cmake_assert_configured_entries "${_entries}" first A=first 'LAUNCHER=/cache tool/runner=42'
t_assert_ok _cache_check cmake_assert_configured_entries "${_entries}" bool A=second B=ON
printf 'A:BOOL=second\n' >> "${_entries}/CMakeCache.txt"
t_assert_fails _cache_check cmake_assert_configured_entries "${_entries}" bool A=second
t_assert_ok _cache_check cmake_assert_configured_entries "${_entries}" first A=first
t_assert_rc 2 _cache_check cmake_assert_configured_entries "${_entries}" unknown A=first
t_assert_rc 2 _cache_check cmake_assert_configured_entries "${_entries}" bool
t_case "the shared reader retains caller configuration used by shell tool wrappers"
_scope_log="${_w}/wrapper-scope"
t_assert_ok env LIB="${LIB}" ENTRIES="${_entries}" SCOPE_LOG="${_scope_log}" bash -c '
  source "$LIB"
  mode=caller-mode
  sed() { printf "%s\n" "$mode" >> "$SCOPE_LOG"; command sed "$@"; }
  cmake_assert_configured_entries "$ENTRIES" first A=first'
t_assert_eq caller-mode "$(cat "${_scope_log}")"
t_summary
