#!/usr/bin/env bash
# logging.sh - shared logging helpers
[ -n "${_LOGGING_SH_LOADED:-}" ] && return 0
_LOGGING_SH_LOADED=1
# LOG_COLOR=auto|always|never, NO_COLOR wins; err and die exit 1.

_log_color_mode() {
  printf '%s' "${LOG_COLOR:-auto}"
}

_log_use_color() {
  if [ -n "${NO_COLOR:-}" ]; then
    return 1
  fi

  case "$(_log_color_mode)" in
    always) return 0 ;;
    never)  return 1 ;;
    auto|*)
      [ -t 1 ] || return 1
      [ "${TERM:-}" != "dumb" ] || return 1
      return 0
      ;;
  esac
}

_log_prefix() {
  local label="$1" color=''
  case "$label" in
    INFO) color=';34' ;;
    WARN) color=';33' ;;
    ERROR) color=';31' ;;
    *) label=LOG ;;
  esac
  if [ "$2" = color ]; then
    printf '\033[1%sm[%s]\033[0m' "$color" "$label"
  else
    printf '[%s]' "$label"
  fi
}

_log_prefix_plain() { _log_prefix "$1" plain; }
_log_prefix_color() { _log_prefix "$1" color; }

_log_emit() {
  local level="$1"; shift
  local stream_fd="$1"; shift

  local prefix
  if _log_use_color; then
    prefix="$(_log_prefix_color "${level}")"
  else
    prefix="$(_log_prefix_plain "${level}")"
  fi

  # shellcheck disable=SC2059
  if [ "${stream_fd}" = "2" ]; then
    printf '%s %s\n' "${prefix}" "$*" >&2
  else
    printf '%s %s\n' "${prefix}" "$*"
  fi
}

info() { _log_emit INFO 1 "$@"; }
warn() { _log_emit WARN 2 "$@"; }
err()  { _log_emit ERROR 2 "$@"; exit 1; }

# Backwards compatible aliases
log() { info "$@"; }
die() { err "$@"; }

# fail() only prints: verify scripts must define a counting fail() or source 06-packaging/smoke-common.sh.
pass() {
  if _log_use_color; then
    printf '  \033[1;32mPASS\033[0m %s\n' "$*"
  else
    printf '  PASS %s\n' "$*"
  fi
}

fail() {
  if _log_use_color; then
    printf '  \033[1;31mFAIL\033[0m %s\n' "$*" >&2
  else
    printf '  FAIL %s\n' "$*" >&2
  fi
}

skip() {
  printf '  SKIP %s\n' "$*"
}

# The trap string carries its action (no dynamic scope). docs/linux-cross-failures.md#loggingsh-line-nnn-action-unbound-variable-instead-of-the-real-error
_LOG_TRAP_ACTION="err"

on_err() {
  local line="${1:-?}"
  local cmd="${2:-?}"
  local action="${3:-${_LOG_TRAP_ACTION:-err}}"
  "${action}" "Command failed (line ${line}): ${cmd}"
}

_install_trap() {
  local action="${1:-err}"
  _LOG_TRAP_ACTION="${action}"

  local quoted_action
  printf -v quoted_action '%q' "${action}"

  # quoted_action expands now; LINENO/BASH_COMMAND must expand at fire time or every failure reports this line.
  # shellcheck disable=SC2064  # expand-now is intentional: see above
  trap "on_err \"\${LINENO}\" \"\${BASH_COMMAND}\" ${quoted_action}" ERR
}
install_err_trap()  { _install_trap err; }
install_warn_trap() { _install_trap warn; }

# Sudo guard: sets both SUDO_WRAP and SUDO, since ensure_sudo_or_die and require_sudo callers read different ones.
# shellcheck disable=SC2034  # SUDO_WRAP and SUDO are consumed by external callers
_ensure_sudo_wrapper() {
  local die_msg="${1:-This command requires sudo or root. Install sudo or run as root.}"
  if [ "${EUID:-$(id -u)}" -ne 0 ]; then
    if command -v sudo >/dev/null 2>&1; then
      SUDO_WRAP="sudo"
      SUDO="sudo"
    else
      die "${die_msg}"
    fi
  else
    SUDO_WRAP=""
    SUDO=""
  fi
}

ensure_sudo_or_die() {
  _ensure_sudo_wrapper "This command requires sudo or root. Install sudo or run as root."
}

retry() {
  local max_attempts="${1:-3}"
  local sleep_sec="${2:-5}"
  local description="${3:-operation}"
  shift 3 || true
  local attempt=0

  while true; do
    attempt=$((attempt + 1))
    if "$@"; then
      return 0
    fi
    if [ "${attempt}" -ge "${max_attempts}" ]; then
      printf '[ERROR] %s failed after %d attempts\n' "${description}" "${attempt}" >&2
      return 1
    fi
    printf '[WARN] %s attempt %d/%d failed; retrying in %ds...\n' "${description}" "${attempt}" "${max_attempts}" "${sleep_sec}" >&2
    sleep "${sleep_sec}"
  done
}

# A rejected option must print the caller's usage before terminating its script.
reject_unknown_option() {
  warn "Unknown option: $1"
  "${2:-usage}" >&2
  exit "${3:-1}"
}

# Help must terminate even when the caller suppresses errexit.
show_usage_and_exit() {
  "${1:?usage command required}" "${@:2}"
  exit 0
}
