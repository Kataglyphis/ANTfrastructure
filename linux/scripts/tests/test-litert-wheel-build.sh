#!/usr/bin/env bash
# The LiteRT wheel needs pybind11_lib.h from patch 002 and must compile through the one compiler cache; see docs/upstream-patches-ml.md § 126
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
LITERT_DIR="${TESTS_DIR}/../03-media/build/litert"
PATCH="${TESTS_DIR}/../patches/litert/002-tensorflow-headers-pybind11-lib.patch"
source "${TESTS_DIR}/../01-core/cmake-cache-linker.sh"
source "${LITERT_DIR}/litert-wheel.sh"
eval "$(t_fn_src "${LITERT_DIR}/build-litert.sh" append_litert_cache_linker_args)"

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
LAUNCHER=/l/sccache-launcher.sh
PYBIND11_LIB_SHA256=94762f9cbddd0ee5d2e4a985c0759d1d5db5cae5f03f054cf89fc3084022b433
info() { :; }
warn() { :; }
err() { printf 'ERR: %s\n' "$*" >&2; exit 1; }
cross_build_is_active() { return 1; }
compiler_cache_launcher_env() { :; }
compiler_cache_launcher() { [ "${RESOLVER_FAILS:-0}" = 0 ] || return 1; printf '%s' "${LAUNCHER}"; }
unset CMAKE_C_COMPILER_LAUNCHER CMAKE_CXX_COMPILER_LAUNCHER
export USE_LLD=false

# The flags _litert_build_wheel hands the pip script, with the pip script itself stubbed out.
_wheel_flags() {
  _litert_wheel_prepare_env() { :; }
  _litert_wheel_native_args() { :; }
  _litert_wheel_run() { printf '%s\n' "${EXTRA_CMAKE_FLAGS}"; }
  _litert_build_wheel
}
_invoke_flags() { ( _wheel_flags ); }

t_case "the wheel configure pins CCACHE_BINARY, so pthreadpool and XNNPACK cannot pick a real ccache"
out="$( (_wheel_flags) 2>&1)"
t_assert_contains "${out}" "-DCCACHE_BINARY=${LAUNCHER}"
t_assert_contains "${out}" "-DCMAKE_CXX_COMPILER_LAUNCHER=${LAUNCHER}"

t_case "an unresolvable compiler cache fails the wheel instead of compiling uncached"
t_assert_eq 1 "$(RESOLVER_FAILS=1 t_rc _invoke_flags)"

# <launcher>: runs _litert_wheel_run against a pip script that leaves that launcher in its CMake cache.
_run_with_cache() {
  # shellcheck disable=SC2034  # read by the sourced wheel helpers
  local d="${WORK}/run-$1" cross_wheel_build=false
  # shellcheck disable=SC2034  # read by the sourced wheel helpers
  local TENSORFLOW_TARGET=native _fixed="${d}/pip.sh" LITERT_PREFIX="${d}/prefix" CMAKE_COMPILER_CACHE_PIN="${LAUNCHER}"
  mkdir -p "${d}/pkg" "${LITERT_PREFIX}/wheels"
  printf '#!/usr/bin/env bash\nmkdir -p gen/tflite_pip/python3/cmake_build\nprintf "CMAKE_C_COMPILER_LAUNCHER:STRING=%%s\\nCMAKE_CXX_COMPILER_LAUNCHER:STRING=%%s\\n" "%s" "%s" > gen/tflite_pip/python3/cmake_build/CMakeCache.txt\n' "$2" "$2" > "${_fixed}"
  pushd "${d}/pkg" > /dev/null || return 1
  _litert_wheel_run
}
_invoke_run() { ( _run_with_cache "$@" ); }

t_case "a wheel build that compiled through the pinned launcher passes"
t_assert_eq 0 "$(t_rc _invoke_run good "${LAUNCHER}")"

t_case "a wheel build whose subproject forced /usr/bin/ccache FAILS"
t_assert_eq 1 "$(t_rc _invoke_run bad /usr/bin/ccache)"
t_assert_contains "$(t_out _invoke_run bad2 /usr/bin/ccache)" "does not compile through the compiler cache"

t_case "wheel preparation applies patch 002 to the LiteRT root"
_prepare_calls() {
  # shellcheck disable=SC2034  # read by the sourced wheel helpers
  local LITERT_SRC="${WORK}/src" LITERT_VERSION=v2.5.0 HOST_PYTHON_BIN=/py pip_pkg_dir="" extra_cmake_flags="" _fixed=""
  mkdir -p "${LITERT_SRC}/tflite/tools/pip_package"
  bash() { printf '%s\n' "$*"; }
  _litert_link_tensorflow_lite() { echo link-tensorflow-lite; }
  litert_eigen_fetch_flags_str() { :; }
  _litert_wheel_prepare_env
}
calls="$( (_prepare_calls) 2>&1)"
t_assert_contains "${calls}" "patches/litert/002-tensorflow-headers-pybind11-lib.patch ${WORK}/src "

t_case "wheel preparation links tensorflow/lite itself, for the pip script"
t_assert_contains "${calls}" "link-tensorflow-lite"

t_case "LITERT_VERSION builds the C API without that link (LiteRT 9128db947a, v2.4.0)"
_litert_pin="$(sed -n 's/^LITERT_VERSION=v\{0,1\}//p' "${TESTS_DIR}/../01-core/versions.env")"
t_assert_eq "2.4.0" "$(printf '%s\n' 2.4.0 "$_litert_pin" | sort -V | head -n 1)" "LITERT_VERSION=$_litert_pin predates LiteRT 9128db947a: the C API configure needs TF_SOURCE_DIR and the link again"

t_case "patch 002 adds pybind11_lib.h at the hash LiteRT's Bazel shim pins"
fixture="${WORK}/tree/tflite/tools/cmake/modules"
mkdir -p "${fixture}"
{ seq 38 | sed 's/^/# filler /'; sed -n '/^@@/,$p' "${PATCH}" | sed 1d | grep -v '^+' | sed 's/^[ -]//'; } > "${fixture}/Findtensorflow_headers.cmake"
t_assert_eq 0 "$(t_rc bash "${TESTS_DIR}/../01-core/apply-patch.sh" "${PATCH}" "${WORK}/tree")"
t_assert_contains "$(cat "${fixture}/Findtensorflow_headers.cmake")" \
  "\"tensorflow/python/lib/core/pybind11_lib.h|tensorflow/python/lib/core/pybind11_lib.h|${PYBIND11_LIB_SHA256}\""

t_summary
