#!/usr/bin/env bash
# sccache's own failures never kill the build; bash, since dash drops hyphenated env names. docs/build-cache-tiers.md#sccache-failure-classes-the-launcher-must-bypass

# Host-wide compile slots on fd 9, shared by every build through the sccache cache mount: docs/build-parallelism-memory-tuning.md#the-compile-governor
_governor_acquire() {
  : "${KATAGLYPHIS_COMPILE_GOVERNOR:=on}" "${KATAGLYPHIS_COMPILE_GOVERNOR_ADMIT_MB:=3072}" "${KATAGLYPHIS_COMPILE_GOVERNOR_MAX_WAIT:=1800}" "${KATAGLYPHIS_COMPILE_GOVERNOR_POLL:=0.2}"
  [ "${KATAGLYPHIS_COMPILE_GOVERNOR}" != off ] || return 0
  command -v flock >/dev/null 2>&1 || return 0
  _gov_dir="${KATAGLYPHIS_COMPILE_GOVERNOR_DIR:-${SCCACHE_DIR:-/var/cache/sccache}/.compile-slots}"
  mkdir -p "${_gov_dir}" 2>/dev/null || return 0
  [ -w "${_gov_dir}" ] || return 0
  _gov_slots="${KATAGLYPHIS_COMPILE_GOVERNOR_SLOTS:-$(nproc 2>/dev/null || echo 1)}"
  _gov_start="$(date +%s)"
  while :; do
    _gov_i=0
    while [ "${_gov_i}" -lt "${_gov_slots}" ]; do
      _gov_slot="${_gov_dir}/slot.${_gov_i}"
      [ -e "${_gov_slot}" ] || ( umask 0; : >>"${_gov_slot}" ) 2>/dev/null
      # Read-only, since flock needs no write access across build uids; `command` keeps a failed open from ending dash, and no 2> here, which would stay on the shell.
      if [ -r "${_gov_slot}" ] && command exec 9<"${_gov_slot}" && flock -n 9; then
        # Slot 0 always admits, so a lone build never waits on memory others hold.
        [ "${_gov_i}" -eq 0 ] && return 0
        _gov_avail="$(awk '/^MemAvailable:/ {printf "%d", $2 / 1024; exit}' "${KATAGLYPHIS_COMPILE_GOVERNOR_MEMINFO:-/proc/meminfo}" 2>/dev/null)"
        [ "${_gov_avail:-0}" -ge "${KATAGLYPHIS_COMPILE_GOVERNOR_ADMIT_MB}" ] 2>/dev/null && return 0
      fi
      exec 9>&-
      _gov_i=$((_gov_i + 1))
    done
    if [ $(( $(date +%s) - _gov_start )) -ge "${KATAGLYPHIS_COMPILE_GOVERNOR_MAX_WAIT}" ]; then
      printf 'sccache-launcher: no compile slot in %s after %s s; compiling ungoverned.\n' "${_gov_dir}" "${KATAGLYPHIS_COMPILE_GOVERNOR_MAX_WAIT}" >&2
      return 0
    fi
    sleep "${KATAGLYPHIS_COMPILE_GOVERNOR_POLL}"
  done
}
# A launcher under a launcher would wait for the slot its own parent holds.
if [ -z "${KATAGLYPHIS_COMPILE_GOVERNOR_ADMITTED:-}" ]; then
  _governor_acquire
  export KATAGLYPHIS_COMPILE_GOVERNOR_ADMITTED=1
fi

# Disabled caching starts no server and retries nothing; the slot stays held. docs/build-cache-tiers.md#disabled-caching-and-the-error-log
if [ "${SCCACHE_DISABLE:-0}" = 1 ]; then
  exec "$@"
fi

# Opens it as sccache's server does; `command` keeps a refused open from ending dash.
_log_writable() {
  command : 2>/dev/null >>"$1"
}

# A log the server cannot open stops it from starting, so take a per-user one, else none.
_error_log_resolve() {
  _log_writable "${SCCACHE_ERROR_LOG:-}" && return 0
  _log_user="${TMPDIR:-/tmp}/sccache-$(id -u).log"
  if _log_writable "${_log_user}"; then
    export SCCACHE_ERROR_LOG="${_log_user}"
    return 0
  fi
  unset SCCACHE_ERROR_LOG
}
_error_log_resolve

# sccache hashes every CARGO_* variable into a Rust object's key, so a new cargo-c in versions.env cost them all; cargo's own are CARGO_PKG_*.
if [ -n "${CARGO_PKG_NAME:-}" ]; then
  for _pin in $(env | sed -nE 's/^(CARGO_[A-Z0-9_]+_(VERSION|SHA256))=.*/\1/p'); do
    case "${_pin}" in CARGO_PKG_*) ;; *) unset "${_pin}" ;; esac
  done
fi

# sccache caches an emcc compile itself, so emcc's own clang call must not reach it again: docs/build-cache-tiers.md#emcc-and-em-behind-the-launcher
case "${1##*/}" in
  emcc | em++ | emcc.py | em++.py) export EM_COMPILER_WRAPPER= ;;
esac

_err="$(mktemp /tmp/sccache-launcher.XXXXXX 2>/dev/null)" || _err=""

if [ -z "${_err}" ]; then
  # Without a temp file a failure cannot be classified, so behave like plain sccache; a server it autostarts must not keep the slot.
  exec sccache "$@" 9>&-
fi

# fd 9 stays with this process: a sccache server the client autostarts would otherwise hold the slot for good.
sccache "$@" 2>"${_err}" 9>&-
_rc=$?

if [ "${_rc}" -eq 0 ]; then
  cat "${_err}" >&2
  rm -f "${_err}"
  exit 0
fi

# Prints the object a successful compile wrote, or fails: a query such as meson's `-c --print-search-dirs` writes none.
_object_built() {
  _ob_out=""
  while [ "$#" -gt 0 ]; do
    case "$1" in
      -o) [ "$#" -lt 2 ] || _ob_out="$2"; shift ;;
      -o?*) _ob_out="${1#-o}" ;;
    esac
    shift
  done
  [ -n "${_ob_out}" ] || { printf '%s' '(no -o)'; return 0; }
  [ -e "${_ob_out}" ] || return 1
  printf '%s' "${_ob_out}"
}

_sccache_own_failure() {
  grep -qE 'sccache: (encountered fatal error|error:|caused by:)' "$1" 2>/dev/null
}

if _sccache_own_failure "${_err}"; then
  # Intermittent class: retry once before losing the cache entry. See docs link.
  sccache "$@" 2>"${_err}" 9>&-
  _rc2=$?
  if [ "${_rc2}" -eq 0 ]; then
    printf 'sccache-launcher: sccache failed once, retry succeeded (cache kept) [server=%s].\n' \
      "${SCCACHE_SERVER_UDS:-tcp:${SCCACHE_SERVER_PORT:-4226}}" >&2
    cat "${_err}" >&2
    rm -f "${_err}"
    exit 0
  fi
  if _sccache_own_failure "${_err}"; then
    "$@"
    _rc3=$?
    # Only an object built without sccache is a lost cache entry: docs/build-cache-tiers.md#what-counts-as-a-bypass
    if [ "${_rc3}" -eq 0 ] && _bypass_out="$(_object_built "$@")"; then
      _bypass_log="${TMPDIR:-/tmp}/sccache-fallbacks.log"
      if [ ! -s "${_bypass_log}" ]; then
        printf '::warning title=sccache bypassed::a compile ran without the cache: sccache failed twice on its own account [server=%s]\n' \
          "${SCCACHE_SERVER_UDS:-tcp:${SCCACHE_SERVER_PORT:-4226}}" >&2
      fi
      _bypass_why="$(grep -E 'sccache: (encountered fatal error|error:|caused by:)' "${_err}" | tail -n 1 | tr -d '\r')"
      command printf '%s :: %s\n' "${_bypass_out}" "${_bypass_why}" 2>/dev/null >>"${_bypass_log}"
      printf 'sccache-launcher: sccache failed twice on its own account [server=%s]; compiled %s directly.\n' \
        "${SCCACHE_SERVER_UDS:-tcp:${SCCACHE_SERVER_PORT:-4226}}" "${_bypass_out}" >&2
      sed 's/^/sccache-launcher:   /' "${_err}" >&2
    fi
    rm -f "${_err}"
    exit "${_rc3}"
  fi
  # The retry surfaced a REAL compiler error: hand it back, do not re-run.
  cat "${_err}" >&2
  rm -f "${_err}"
  exit "${_rc2}"
fi

# A real compile error: hand back the compiler's diagnostics and status.
cat "${_err}" >&2
rm -f "${_err}"
exit "${_rc}"
