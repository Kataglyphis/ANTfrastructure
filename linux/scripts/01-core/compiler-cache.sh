#!/usr/bin/env bash
# Compiler-cache and lld wiring for the 03-media chain only: docs/build-cache-tiers.md#5-scc1--the-ccachesccache-hybrid

[ -n "${_COMPILER_CACHE_LOADED:-}" ] && return 0
_CC_SH_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/01-core/compiler-cache-utils.sh
source "${_CC_SH_DIR}/compiler-cache-utils.sh" || return 1
_COMPILER_CACHE_LOADED=1
# Absent where compiler-cache.sh is mounted alone; the server then starts on disk only.
# shellcheck disable=SC1091
[ ! -f "${_CC_SH_DIR}/sccache-s3-level.sh" ] || source "${_CC_SH_DIR}/sccache-s3-level.sh"

: "${USE_CCACHE:=true}"
: "${USE_SCCACHE:=true}"
: "${USE_LLD:=true}"
# Owns the cache paths Dockerfile.package's ENV is pinned to: docs/build-cache-tiers.md#the-shipped-images-cache-dirs
: "${CCACHE_DIR:=/var/cache/ccache}"
: "${CCACHE_MAXSIZE:=10G}"
: "${SCCACHE_DIR:=/var/cache/sccache}"
: "${SCCACHE_CACHE_SIZE:=10G}"

_cc_info() {
  printf '[CACHE] %s\n' "$*"
}

_cc_warn() {
  printf '[CACHE] WARNING: %s\n' "$*" >&2
}

_lld_available() {
  command -v ld.lld >/dev/null 2>&1 || command -v lld >/dev/null 2>&1
}

_ccache_available() {
  command -v ccache >/dev/null 2>&1
}

_sccache_available() {
  command -v sccache >/dev/null 2>&1
}

# Run in the compiling shell, never in $( ): docs/build-cache-tiers.md#the-server-address-must-be-exported-where-the-compiles-run
sccache_export_server_address() {
  if ! declare -F sccache_configure_server_address >/dev/null; then
    # shellcheck source=linux/scripts/01-core/sccache-server-address.sh
    source "${_CC_SH_DIR}/sccache-server-address.sh" || return 1
  fi
  sccache_configure_server_address
}

# Standalone callers share readiness and launcher selection without sourcing common.sh's environment defaults.
_resolve_compiler_cache_launcher() {
  if command -v compiler_cache_launcher >/dev/null 2>&1; then
    printf '%s' "$(compiler_cache_launcher 2>/dev/null || true)"
    return 0
  fi
  if command -v sccache >/dev/null 2>&1; then
    sccache_export_server_address || return 1
    if compiler_cache_sccache_ready hook; then
      compiler_cache_guarded_launcher "${_CC_SH_DIR:-}"
      return 0
    fi
  fi
  printf '%s' ccache
  return 0
}

setup_ccache() {
  if _flag_disabled "${USE_CCACHE}"; then
    _cc_info "ccache disabled via USE_CCACHE=${USE_CCACHE}"
    return 0
  fi

  if ! _ccache_available; then
    _cc_warn "ccache not found in PATH, skipping"
    return 0
  fi

  export CCACHE_DIR
  export CCACHE_MAXSIZE
  export CCACHE_COMPRESS="1"
  export CCACHE_COMPRESSLEVEL="6"
  export CCACHE_SLOPPINESS="pch_defines,time_macros,include_file_mtime,include_file_ctime"

  mkdir -p "${CCACHE_DIR}" 2>/dev/null || true

  # sccache only when its server answers: a dead server fails compiles instead of missing.
  export SCCACHE_IDLE_TIMEOUT="${SCCACHE_IDLE_TIMEOUT:-0}"
  # Off for the same reason as in common.sh's ensure_sccache_env.
  export SCCACHE_DIRECT="${SCCACHE_DIRECT:-false}"
  # Quiet by default; SCCACHE_LOG=sccache=debug brings back the client/server trace.
  export SCCACHE_LOG="${SCCACHE_LOG:-}"
  export SCCACHE_ERROR_LOG="${SCCACHE_ERROR_LOG:-/tmp/sccache.log}"
  _cc_launcher="ccache"
  if ! _flag_disabled "${USE_SCCACHE}"; then
    if _sccache_available; then
      sccache_export_server_address || return 1
    fi
    _cc_launcher="$(_resolve_compiler_cache_launcher)"
    case "${_cc_launcher}" in
      *sccache*) : ;;
      *) _cc_launcher="ccache"
         _cc_warn "sccache unusable (absent or server not answering) -- using ccache for C/C++"
         ;;
    esac
  fi
  export CMAKE_C_COMPILER_LAUNCHER="${_cc_launcher}"
  export CMAKE_CXX_COMPILER_LAUNCHER="${_cc_launcher}"

  # Not CC="ccache gcc": CMake would take ccache for the compiler and double-wrap.

  _cc_info "compiler cache enabled: launcher=${_cc_launcher}, CCACHE_DIR=${CCACHE_DIR}, MAXSIZE=${CCACHE_MAXSIZE}"
  _cc_info "CMAKE_C_COMPILER_LAUNCHER=${CMAKE_C_COMPILER_LAUNCHER}"

  # Without -M ccache keeps its compiled-in default, not CCACHE_MAXSIZE.
  ccache -M "${CCACHE_MAXSIZE}" 2>/dev/null || true

  compiler_cache_stats_for_launcher "${_cc_launcher}" \
    '^(Compile requests|Cache hits|Cache misses|Cache (read |write )?errors|Cache timeouts|Forced recaches|Non-cacheable|Unsupported|Errors|Cache location|Max cache size)'
}

setup_sccache() {
  if _flag_disabled "${USE_SCCACHE}"; then
    _cc_info "sccache disabled via USE_SCCACHE=${USE_SCCACHE}"
    return 0
  fi

  if ! _sccache_available; then
    _cc_warn "sccache not found in PATH, skipping"
    return 0
  fi

  export SCCACHE_DIR
  export SCCACHE_CACHE_SIZE

  mkdir -p "${SCCACHE_DIR}" 2>/dev/null || true
  sccache_export_server_address || return 1

  # This RUSTC_WRAPPER wins over build-gstreamer-monorepo.sh's; Rust has no ccache fallback, so non-sccache verdicts keep sccache.
  _sc_launcher="sccache"
  _sc_resolved="$(_resolve_compiler_cache_launcher)"
  case "${_sc_resolved}" in
    *sccache*) _sc_launcher="${_sc_resolved}" ;;
    *) : ;;
  esac
  export RUSTC_WRAPPER="${_sc_launcher}"

  if [ -z "${CMAKE_C_COMPILER_LAUNCHER:-}" ]; then
    export CMAKE_C_COMPILER_LAUNCHER="${_sc_launcher}"
    export CMAKE_CXX_COMPILER_LAUNCHER="${_sc_launcher}"
  fi

  _cc_info "sccache enabled: SCCACHE_DIR=${SCCACHE_DIR}, CACHE_SIZE=${SCCACHE_CACHE_SIZE} [server=${SCCACHE_SERVER_UDS:-tcp:${SCCACHE_SERVER_PORT:-4226}}]"
  _cc_info "RUSTC_WRAPPER=${RUSTC_WRAPPER}"

  # SCCACHE_DISABLE=1 bypasses the server, so none starts here either.
  if [ "${SCCACHE_DISABLE:-0}" != 1 ]; then
    sccache_start_server || sccache --start-server 2>/dev/null || true
  fi
}

setup_lld_linker() {
  if _flag_disabled "${USE_LLD}"; then
    # Earlier callers may already have added -fuse-ld=lld, which Meson/CMake would inherit.
    local _sl_var _sl_cleaned
    for _sl_var in LDFLAGS CMAKE_EXE_LINKER_FLAGS CMAKE_SHARED_LINKER_FLAGS CMAKE_MODULE_LINKER_FLAGS RUSTFLAGS; do
      if [ -n "${!_sl_var:-}" ]; then
        _sl_cleaned="${!_sl_var}"
        # The compound token goes whole first, or a dangling "-C link-arg=" reaches rustc as "".
        _sl_cleaned="${_sl_cleaned//-C link-arg=-fuse-ld=lld/}"
        _sl_cleaned="${_sl_cleaned//-fuse-ld=lld/}"
        # Defensive: drop any leftover empty "-C link-arg=" tokens.
        _sl_cleaned="$(printf '%s' "${_sl_cleaned}" | sed -E 's/(^|[[:space:]])-C[[:space:]]+link-arg=($|[[:space:]])/ /g')"
        _sl_cleaned="$(printf '%s' "${_sl_cleaned}" | sed 's/[[:space:]]\{2,\}/ /g; s/^[[:space:]]*//; s/[[:space:]]*$//')"
        export "${_sl_var}=${_sl_cleaned}"
      fi
    done
    _cc_info "lld linker disabled via USE_LLD=false"
    return 0
  fi

  if ! _lld_available; then
    _cc_warn "lld not found in PATH, using default linker"
    return 0
  fi

  local lld_flag="-fuse-ld=lld"

  if [ -n "${LDFLAGS:-}" ]; then
    export LDFLAGS="${LDFLAGS} ${lld_flag}"
  else
    export LDFLAGS="${lld_flag}"
  fi

  export CMAKE_EXE_LINKER_FLAGS="${CMAKE_EXE_LINKER_FLAGS:-} ${lld_flag}"
  export CMAKE_SHARED_LINKER_FLAGS="${CMAKE_SHARED_LINKER_FLAGS:-} ${lld_flag}"
  export CMAKE_MODULE_LINKER_FLAGS="${CMAKE_MODULE_LINKER_FLAGS:-} ${lld_flag}"

  local rust_lld_flag="-C link-arg=${lld_flag}"
  if [ -n "${RUSTFLAGS:-}" ]; then
    export RUSTFLAGS="${RUSTFLAGS} ${rust_lld_flag}"
  else
    export RUSTFLAGS="${rust_lld_flag}"
  fi

  _cc_info "lld linker enabled: LDFLAGS contains ${lld_flag}"
}

# _sccache_cap_bound REQ HITS SIZE MAX: a cache within 10 % of its cap that served under half the requests thrashes.
_sccache_cap_bound() {
  local _r="$1" _h="$2" _s="$3" _m="$4" _v
  for _v in "${_r}" "${_h}" "${_s}" "${_m}"; do
    case "${_v}" in ''|*[!0-9]*) return 1 ;; esac
  done
  [ "${_m}" -gt 0 ] || return 1
  [ $(( _s * 10 )) -ge $(( _m * 9 )) ] || return 1
  [ $(( _h * 2 )) -lt "${_r}" ] || return 1
  return 0
}

# Call after each media build step; stderr survives the 2 MiB step-log clip, and zero hits warns of a dead cache.
dump_compiler_cache_stats() {
  if command -v sccache >/dev/null 2>&1; then
    local _req _hits
    # Anchored: "Compile requests executed" and "Cache hits (C/C++)" share the prefixes.
    _req="$(sccache --show-stats 2>/dev/null | awk '/^Compile requests[[:space:]]+[0-9]+[[:space:]]*$/ { print $NF; exit }')"
    _hits="$(sccache --show-stats 2>/dev/null | awk '/^Cache hits[[:space:]]+[0-9]+[[:space:]]*$/ { print $NF; exit }')"
    case "${_req}" in ''|*[!0-9]*) _req=0 ;; esac
    case "${_hits}" in ''|*[!0-9]*) _hits=0 ;; esac
    # Exact bytes: the text report rounds both sizes to whole GiB.
    local _json _size _max
    _json="$(sccache --show-stats --stats-format json 2>/dev/null || true)"
    _size="$(printf '%s' "${_json}" | sed -n 's/.*"cache_size":\([0-9][0-9]*\).*/\1/p')"
    _max="$(printf '%s' "${_json}" | sed -n 's/.*"max_cache_size":\([0-9][0-9]*\).*/\1/p')"
    compiler_cache_stats_for_launcher sccache '^(Compile requests|Cache hits|Cache misses|Cache (read |write )?errors|Cache timeouts|Forced recaches|Non-cacheable|Unsupported|Errors|Cache location|Cache size|Max cache size)' >&2
    if _sccache_cap_bound "${_req}" "${_hits}" "${_size}" "${_max}"; then
      _cc_warn "sccache: cache full ($(( _size / 1048576 )) of $(( _max / 1048576 )) MiB) with ${_hits} hits in ${_req} compile requests — the cap is below this build's working set, so LRU evicts each entry before the next run reads it; size SCCACHE_CACHE_SIZE from an uncapped cold run (docs/build-cache-tiers.md#a-full-cache-that-misses-is-a-cap-below-the-working-set)"
    elif [ "${_req}" -gt 0 ] && [ "${_hits}" -eq 0 ]; then
      _cc_warn "sccache: ${_req} compile requests, 0 cache hits — cache may be dead"
    fi
  elif command -v ccache >/dev/null 2>&1; then
    compiler_cache_stats_for_launcher ccache '' >&2
  fi
  # The launcher writes one line per bypassed compile here; this report counts and clears them.
  local _bypass_log="${TMPDIR:-/tmp}/sccache-fallbacks.log" _bypassed
  if [ -s "${_bypass_log}" ]; then
    _bypassed="$(awk 'END { print NR }' "${_bypass_log}")"
    printf 'sccache-launcher: %s compile(s) ran without the cache since the last report\n' "${_bypassed}" >&2
    rm -f "${_bypass_log}"
  fi
}
