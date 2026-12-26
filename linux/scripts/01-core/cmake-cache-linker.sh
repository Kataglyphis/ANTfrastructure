#!/usr/bin/env bash
# append_cmake_cache_linker_args <array_ref>: LLD and compiler-cache launcher flags for CMake.

[ -n "${_CMAKE_CACHE_LINKER_LOADED:-}" ] && return 0
# shellcheck source=linux/scripts/01-core/compiler-cache-utils.sh
source "$(dirname "${BASH_SOURCE[0]}")/compiler-cache-utils.sh" || return 1
_CMAKE_CACHE_LINKER_LOADED=1

# <array_ref> <launcher> [prefix]: pthreadpool and XNNPACK FORCE the launchers to whatever CCACHE_BINARY finds, so it is pinned too. See docs/build-cache-tiers.md#a-subproject-that-forces-its-own-launcher
append_cmake_compiler_cache_pin() {
  local -n _accp_args=$1
  local launcher="$2" prefix="${3--D}" name
  [ -n "${launcher}" ] || return 0
  for name in CMAKE_C_COMPILER_LAUNCHER CMAKE_CXX_COMPILER_LAUNCHER CCACHE_BINARY; do
    _accp_args+=("${prefix}${name}=${launcher}")
  done
}

# Boolean caches must reject duplicate values while launcher checks retain first-value policy; neither proves compilation.
cmake_assert_configured_entries() {
  local _cce_cache="$1/CMakeCache.txt" _cce_mode="$2" _cce_pattern _cce_entry _cce_name _cce_want _cce_got _cce_rc=0
  case "${_cce_mode}" in first) _cce_pattern='[A-Z]*' ;; bool) _cce_pattern=BOOL ;; *) return 2 ;; esac
  shift 2
  [ "$#" -gt 0 ] || return 2
  if [ ! -f "${_cce_cache}" ]; then
    printf 'ERROR: [CMAKE] %s has no CMakeCache.txt; configured entries are unverified\n' "${_cce_cache%/*}" >&2
    return 1
  fi
  for _cce_entry in "$@"; do
    case "${_cce_entry}" in *=*) ;; *) return 2 ;; esac
    _cce_name="${_cce_entry%%=*}"; _cce_want="${_cce_entry#*=}"
    _cce_got="$(sed -n "s/^${_cce_name}:${_cce_pattern}=//p" "${_cce_cache}")" || return $?
    if [ "${_cce_mode}" = first ]; then _cce_got="${_cce_got%%$'\n'*}"; else _cce_got="${_cce_got//$'\r'/}"; fi
    if [ "${_cce_got}" != "${_cce_want}" ]; then
      printf 'ERROR: [CMAKE] %s: %s=%s, expected %s\n' "${_cce_cache}" "${_cce_name}" "${_cce_got:-<unset>}" "${_cce_want}" >&2
      _cce_rc=1
    fi
  done
  return "${_cce_rc}"
}

# <build-dir> <launcher>: fails when the configured build's launchers are not the one it was given.
cmake_assert_compiler_cache_pin() {
  local dir="$1" want="$2"
  [ -n "${want}" ] || return 0
  if ! cmake_assert_configured_entries "${dir}" first \
      "CMAKE_C_COMPILER_LAUNCHER=${want}" "CMAKE_CXX_COMPILER_LAUNCHER=${want}"; then
    printf 'ERROR: [CACHE] %s: a subproject replaced the compiler cache or the configure cache is unverified\n' "${dir}" >&2
    return 1
  fi
  printf '[CACHE] %s compiles through %s\n' "${dir}" "${want}" >&2
}

append_cmake_cache_linker_args() {
  local -n _accla_args=$1

  if command -v ld.lld >/dev/null 2>&1 && ! _flag_disabled "${USE_LLD:-true}"; then
    if [ -z "${CMAKE_EXE_LINKER_FLAGS:-}" ]; then
      _accla_args+=("-DCMAKE_EXE_LINKER_FLAGS=-fuse-ld=lld")
      _accla_args+=("-DCMAKE_SHARED_LINKER_FLAGS=-fuse-ld=lld")
      _accla_args+=("-DCMAKE_MODULE_LINKER_FLAGS=-fuse-ld=lld")
    fi
  fi

  _flag_disabled "${USE_CCACHE:-true}" && return 0
  local _accla_launcher="${CMAKE_CXX_COMPILER_LAUNCHER:-${CMAKE_C_COMPILER_LAUNCHER:-}}"
  if [ -z "${_accla_launcher}" ]; then
    _accla_require_resolver || return 1
    compiler_cache_launcher_env || return $?
    _accla_launcher="$(compiler_cache_launcher)" || return $?
  fi
  if [ -z "${_accla_launcher}" ]; then return 0; fi
  # shellcheck disable=SC2034  # read back by the caller's cmake_assert_compiler_cache_pin after its configure
  CMAKE_COMPILER_CACHE_PIN="${_accla_launcher}"
  append_cmake_compiler_cache_pin _accla_args "${_accla_launcher}"
  _accla_args+=("-DCMAKE_ASM_COMPILER_LAUNCHER=")
}

# A caller without the resolver must fail, or it would compile uncached with no warning.
_accla_require_resolver() {
  if declare -F compiler_cache_launcher >/dev/null && declare -F compiler_cache_launcher_env >/dev/null; then return 0; fi
  printf 'ERROR: append_cmake_cache_linker_args needs 01-core/common.sh, the one compiler-cache resolver\n' >&2
  return 1
}

# <build> <array_ref> [cmake args...]: configures with the linker, launcher and cross arguments added, the extra ones last, then checks the launcher.
cmake_configure_cached() {
  local build="$1" launcher
  local -n _ccc_args="$2"
  append_cmake_cache_linker_args "$2" || return $?
  launcher="${CMAKE_COMPILER_CACHE_PIN:-}"
  if cross_build_is_active; then append_cmake_cross_args "$2" || return $?; fi
  shift 2
  cmake "${_ccc_args[@]}" "$@" || return $?
  cmake_assert_compiler_cache_pin "${build}" "${launcher}"
}

# <src> <build> <log> [cmake args...]: configure and build, both outputs go to <log>.
cmake_configure_build() {
  local src="$1" build="$2" log="$3"
  shift 3
  if ! cmake -S "${src}" -B "${build}" "$@" > "${log}" 2>&1; then return 1; fi
  cmake --build "${build}" >> "${log}" 2>&1
}
