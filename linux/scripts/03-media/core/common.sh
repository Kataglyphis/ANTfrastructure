#!/usr/bin/env bash
# Media build bootstrap. Usage: source this file, then media_common_init "${SCRIPT_DIR}".

set -euo pipefail

media_regular_files_present() {
  local _mrf_path _mrf_status
  for _mrf_path in "$@"; do
    [ -f "${_mrf_path}" ]
    _mrf_status=$?
    case "${_mrf_status}" in 0) ;; *) return "${_mrf_status}" ;; esac
  done
  return 0
}

# Caller-bound commands retain parse-time aliases and positional arguments without helper locals.
media_pin_target_libstdcxx_if_available() {
  if "$1" "${@:3}" >/dev/null 2>&1; then
    "$2" "${@:3}" || true
  fi
  return 0
}

media_missing_dev_symlink() {
  local destination="$1" source_file="$2"
  case "${source_file}" in
    /*) ;;
    *) source_file="${destination%/*}/${source_file}" ;;
  esac
  if [ ! -e "${destination}" ] && [ -e "${source_file}" ]; then return 0; fi
  return 1
}

# The container's /opt/scripts/core first, else an upward walk for the repo's 01-core.
_media_find_core_dir() {
  local d; d="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"

  if [ -f "/opt/scripts/core/modules.sh" ]; then
    printf '%s' "/opt/scripts/core"
    return 0
  fi

  while [ "${d}" != "/" ]; do
    if [ -d "${d}/linux/scripts/01-core" ]; then
      printf '%s' "${d}/linux/scripts/01-core"
      return 0
    fi
    if [ -d "${d}/01-core" ]; then
      printf '%s' "${d}/01-core"
      return 0
    fi
    d="$(cd "${d}/.." && pwd)"
  done
  return 1
}

# Resolve paths in the caller so sourced files keep their dynamic bindings.
_media_candidate_exists() {
  [ -f "${_mfef_candidate}" ]
  return $?
}

_media_first_existing_file() {
  local -n _mfef_slot="$1"
  local _mfef_arg_count="$2"
  shift 2
  local -a _mfef_caller_args=("${@:1:_mfef_arg_count}")
  shift "${_mfef_arg_count}"
  local _mfef_candidate
  for _mfef_candidate in "$@"; do
    _mfef_slot="${_mfef_candidate}"
    if _media_candidate_exists "${_mfef_caller_args[@]}"; then
      return 0
    fi
  done
  return 1
}

# See docs/cross-build-verification.md
media_load_arch_flags() {
  local arch="amd64" candidate flags_file=""

  if command -v cross_build_is_active >/dev/null 2>&1 && cross_build_is_active && \
     command -v cross_target_arch >/dev/null 2>&1; then
    arch="$(cross_target_arch 2>/dev/null || echo amd64)"
  fi

  # Container layout first, then this file's own dir.
  if ! _media_first_existing_file candidate "$#" "$@" \
      "/opt/scripts/03-media/core/arch-flags-${arch}.env" \
      "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/arch-flags-${arch}.env"; then
    return 0
  fi
  flags_file="${candidate}"

  # No flag file for this arch → keep the all-unset defaults (do not skip).
  [ -n "${flags_file}" ] || return 0

  # shellcheck disable=SC1090
  source "${flags_file}"
}

_media_load_modules() {
  local module
  for module in "$@"; do
    source_module "${module}" || true
  done
}

_media_setup_rust_cache() {
  if [ "${ENABLE_SCCACHE_RUST:-0}" = "1" ] && declare -F setup_sccache >/dev/null 2>&1; then
    setup_sccache || return 1
    { sccache --show-stats 2>/dev/null | grep -E '^(Compile requests|Cache hits|Cache misses|Cache (read |write )?errors|Cache timeouts|Forced recaches|Non-cacheable|Unsupported|Errors|Cache location|Max cache size)' || true; } >&2
  fi
}

# The single entry point replacing the old media_build_preamble_init().
_media_assert_critical_fns() {
  local _fn _missing=""
  for _fn in log cross_build_is_active mem_capped_jobs; do
    declare -F "${_fn}" >/dev/null 2>&1 || _missing="${_missing} ${_fn}"
  done
  if [ -n "${_missing}" ]; then
    echo "ERROR: media_common_init: critical module(s) did not load -- missing:${_missing}" >&2
    return 1
  fi
  return 0
}

media_common_init() {
  local script_dir; script_dir="${1:-$(cd "$(dirname "${BASH_SOURCE[1]}")" && pwd)}"
  local core_dir
  local -a _media_arch_flags_args=()
  core_dir="$(_media_find_core_dir "${script_dir}")" || {
    echo "ERROR: could not locate 01-core module framework from ${script_dir}" >&2
    return 1
  }

  # Without SCRIPTS_ROOT, modules.sh mistakes 03-media/ for the scripts root because 03-media/core/ exists.
  case "${core_dir}" in
    */01-core)
      SCRIPTS_ROOT="$(cd "${core_dir}/.." && pwd)" || return 1
      export SCRIPTS_ROOT ;;
  esac

  # shellcheck disable=SC1090
  source "${core_dir}/modules.sh"
  source_modules_framework "${script_dir}"

  _media_load_modules common.sh cross-env.sh logging.sh build-helpers.sh guard-helpers.sh parallelism.sh
  _media_assert_critical_fns || return 1

  _media_load_modules cross-meson.sh cross-apt.sh downloads.sh
  source_module compiler-cache.sh || return 1
  setup_ccache || return 1
  setup_lld_linker
  _media_load_modules qnn-sdk.sh
  _media_setup_rust_cache || return 1
  _media_load_modules compiler-resolution.sh python-host.sh cmake-cache-linker.sh abseil-headers.sh

  media_load_arch_flags "${_media_arch_flags_args[@]}"

  # Stats at exit: setup_ccache's own snapshot prints before the first object.
  if command -v dump_compiler_cache_stats >/dev/null 2>&1; then
    trap '_media_exit_cache_report' EXIT
  fi
}

# A green build that lost cache entries exits 1; a failed build keeps its own status.
_media_exit_cache_report() {
  local _rc=$?
  dump_compiler_cache_stats && return 0
  [ "${_rc}" -ne 0 ] || exit 1
}

# Meson needs both compiler variables even when SDK setup exported only one.
media_prepare_cross_compilers() {
  if [ "${BUILD_MODE:-native}" = cross ] && { [ -z "${CC:-}" ] || [ -z "${CXX:-}" ]; }; then
    if command -v resolve_cross_cc_cxx_for_arch >/dev/null 2>&1; then
      resolve_cross_cc_cxx_for_arch || true
    fi
  fi
  return 0
}

media_load_vulkan_toolchain() {
  if [ -f /opt/scripts/toolchain/vulkan.sh ]; then
    # shellcheck disable=SC1091
    source /opt/scripts/toolchain/vulkan.sh
  fi
}

# install-deps.sh bootstrap. Usage: source this file, then media_install_deps_init "${SCRIPT_DIR}".
media_install_deps_init() {
  local script_dir; script_dir="${1:-$(cd "$(dirname "${BASH_SOURCE[1]}")" && pwd)}"
  local _dep_env
  local -a _media_arch_flags_args=()
  if _media_first_existing_file _dep_env "$#" "$@" \
      "/opt/scripts/core/install-deps-preamble.sh" \
      "${script_dir}/../../../01-core/install-deps-preamble.sh"; then
    # shellcheck disable=SC1090
    source "${_dep_env}" || { echo "FATAL: cannot load ${_dep_env}" >&2; exit 1; }
  fi
  _media_load_deps_pins "${script_dir}"

  media_load_arch_flags "${_media_arch_flags_args[@]}"
}

# The deps scripts' pins: the RUN's versions.env beside its loader, under the stage's ARG/ENV values.
_media_load_deps_pins() {
  local core_dir
  core_dir="$(_media_find_core_dir "$1")" || return 0
  if [ ! -f "${core_dir}/versions.env" ] || [ ! -f "${core_dir}/load-versions-env.sh" ]; then
    return 0
  fi
  # shellcheck disable=SC1091
  source "${core_dir}/load-versions-env.sh" || return 1
  load_versions_env "${core_dir}/versions.env"
}

# Keep selection separate from the GI lookup so both target probes retain their original order.
media_gstreamer_foreign_target() {
  local -n _mgft_match="$1"
  _mgft_match=0
  if cross_build_is_active && command -v cross_target_arch >/dev/null 2>&1; then
    case "$(cross_target_arch)" in
      arm64|riscv64) _mgft_match=1 ;;
    esac
  fi
  return 0
}

# media_jobs [cap_mb]: job count under a per-job memory cap (default 2000 MB).
media_jobs() {
  if declare -F compute_jobs_with_mem_cap >/dev/null 2>&1; then
    compute_jobs_with_mem_cap "" "${1:-2000}"
  else
    nproc
  fi
}

# Takes an out-var name, not $( ): it must export the sccache address into the caller's shell.
media_compiler_launcher() {
  local -n _mcl_launcher="$1"
  _mcl_launcher=""
  if ! declare -F compiler_cache_launcher >/dev/null 2>&1; then
    printf 'ERROR: media_compiler_launcher needs 01-core/common.sh, the one compiler-cache resolver\n' >&2
    return 1
  fi
  compiler_cache_launcher_env || return $?
  _mcl_launcher="$(compiler_cache_launcher)" || return $?
}

# Older SDKs may omit the strip callback; completed installs remain usable.
media_strip_prefixes_if_available() {
  declare -F strip_media_prefixes >/dev/null 2>&1 && strip_media_prefixes "$@" || true
}
