#!/usr/bin/env bash
# Stubbed launcher fixtures cover stdout and address routing, not real cache servers or compilation.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-scope: tree
source "${TESTS_DIR}/../01-core/compiler-cache-utils.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

# Only the function, helpers stubbed; [dir] stands in for _COMMON_SH_DIR, which extraction leaves unset under set -u.
_load_launcher() {
  _COMMON_SH_DIR="${1:-${WORK}/empty}"
  mkdir -p "${_COMMON_SH_DIR}"
  # shellcheck disable=SC1090
  source "${TESTS_DIR}/../01-core/logging.sh"
  # The real image fallback lives in the shared helper, outside the extracted resolver.
  # shellcheck source=../01-core/compiler-cache-utils.sh
  source <(sed "s#/opt/scripts/core#${_COMMON_SH_DIR}#g" "${TESTS_DIR}/../01-core/compiler-cache-utils.sh")
  eval "$(t_fn_src "${TESTS_DIR}/../01-core/common.sh" compiler_cache_launcher)"
}

# <status> <server message> [err file] [launcher dir]: the resolver's stdout, with a ccache on PATH that must never be picked.
_launcher_stdout() (
  local status="$1" sccache_message="$2"
  _load_launcher "${4:-}"
  ensure_sccache_env() { info "$sccache_message"; return "$status"; }
  command() { if [ "${2:-}" = ccache ]; then return 0; fi; builtin command "$@"; }
  compiler_cache_launcher 2>"${3:-/dev/null}"
)

t_case "the extracted helper keeps the image fallback inside the fixture"
_load_launcher
t_assert_fails grep -qF /opt/scripts/core <<< "$(declare -f compiler_cache_guarded_launcher)"
t_assert_contains "$(declare -f compiler_cache_guarded_launcher)" "${WORK}/empty/sccache-launcher.sh"

# ── the leak that actually happened ──────────────────────────────────────────
t_case "sccache branch: stdout carries ONLY the launcher name"
_out="$(_launcher_stdout 0 'Using sccache with SCCACHE_DIR=/var/cache/sccache (cap 30G)' '' 2>/dev/null)"
t_assert_eq "${_out}" "sccache"

t_case "a dead sccache: empty stdout, an ERROR on stderr and rc 1, never ccache (mutation)"
_rc=0; _out2="$(USE_SCCACHE=1 _launcher_stdout 1 'sccache server did not answer' "${WORK}/dead.err")" || _rc=$?
t_assert_eq "" "${_out2}" "a ccache on PATH is never the answer"
t_assert_eq 1 "${_rc}"
t_assert_contains "$(cat "${WORK}/dead.err")" "ERROR: sccache is unusable in this stage and no other compiler cache is allowed"

t_case "the USE_SCCACHE opt-out: empty stdout, rc 0, a warning, and no server is asked (mutation)"
for _off in 0 false off; do
  _rc=0; _out2="$( _load_launcher; ensure_sccache_env() { echo ASKED; return 0; }; USE_SCCACHE="${_off}" compiler_cache_launcher 2>"${WORK}/off.err" )" || _rc=$?
  t_assert_eq "" "${_out2}" "USE_SCCACHE=${_off} prints no launcher and never starts a server"
  t_assert_eq 0 "${_rc}"
  t_assert_contains "$(cat "${WORK}/off.err")" "builds uncached, by choice"
done

# ── the preference the whole migration rests on ──────────────────────────────
t_case "guarded launcher WINS over bare sccache when it is reachable"
_gl_dir="${WORK}/guarded"
mkdir -p "${_gl_dir}"
printf '#!/bin/sh\nexec sccache "$@"\n' > "${_gl_dir}/sccache-launcher.sh"
chmod +x "${_gl_dir}/sccache-launcher.sh"
_out3="$(_launcher_stdout 0 'Using sccache' '' "${_gl_dir}" 2>/dev/null)"
t_assert_eq "${_out3}" "${_gl_dir}/sccache-launcher.sh"
rm -rf "${_gl_dir}"

# ── the property that matters, stated directly ───────────────────────────────
t_case "output is a single bare token — never a log line, never multi-word"
case "${_out}" in
  *' '*|*'['*|*$'\n'*) t_assert_eq "polluted: ${_out}" "single bare token" ;;
  *)                   t_assert_eq "ok" "ok" ;;
esac

t_case "output never contains a log prefix"
case "${_out}${_out2}" in
  *INFO*|*WARN*|*ERROR*) t_assert_eq "log prefix leaked" "no log prefix" ;;
  *)                     t_assert_eq "ok" "ok" ;;
esac

# ── mutation check: the detector must fire on an unredirected helper ─────────
t_case "MUTATION: an unredirected helper is detected as pollution"
_leaky="$(
  source "${TESTS_DIR}/../01-core/logging.sh"
  ensure_sccache_env() { info "Using sccache with SCCACHE_DIR=/x (cap 30G)"; return 0; }
  # deliberately WITHOUT the >&2 redirect — the shape of the shipped bug
  leaky() { if ensure_sccache_env; then printf '%s' sccache; fi; }
  leaky 2>/dev/null
)"
case "${_leaky}" in
  *INFO*) t_assert_eq "detected" "detected" ;;
  *)      t_assert_eq "mutation NOT detected (${_leaky})" "detected" ;;
esac


# ── the address must reach the compiling shell (YB): a $( ) subshell cannot export to its parent ──
_load_env_fn() {
  # shellcheck disable=SC1090
  source "${TESTS_DIR}/../01-core/logging.sh"
  eval "$(sed -n '/^compiler_cache_launcher_env() {/,/^}/p' "${TESTS_DIR}/../01-core/common.sh")"
}

t_case "the env owner exports the address into the CALLER's shell"
_env_out="$(
  _load_env_fn
  ensure_sccache_env() { export SCCACHE_SERVER_UDS=/tmp/probe.sock; info "Using sccache"; return 0; }
  compiler_cache_launcher_env
  printf '%s' "${SCCACHE_SERVER_UDS:-UNSET}"
)"
t_assert_eq "${_env_out}" "/tmp/probe.sock" "a \$( ) resolver cannot do this; that is the whole defect"

t_case "MUTATION: the same call inside \$( ) leaves the caller UNSET"
_env_lost="$(
  export SCCACHE_SERVER_UDS=/tmp/inherited-cache.sock SCCACHE_SERVER_PORT=12345
  unset SCCACHE_SERVER_UDS SCCACHE_SERVER_PORT
  _load_env_fn
  ensure_sccache_env() { export SCCACHE_SERVER_UDS=/tmp/probe.sock; return 0; }
  _inner="$(compiler_cache_launcher_env; printf '%s' "${SCCACHE_SERVER_UDS:-UNSET}")"
  printf '%s|%s|%s' "${_inner}" "${SCCACHE_SERVER_UDS:-UNSET}" "${SCCACHE_SERVER_PORT:-UNSET}"
)"
t_assert_eq "${_env_lost}" "/tmp/probe.sock|UNSET|UNSET" "the address is set and then discarded with the subshell"

t_case "the env owner is TOTAL: no usable sccache must not kill the caller"
_env_rc="$(
  set -e
  _load_env_fn
  ensure_sccache_env() { warn "sccache not found"; return 1; }
  compiler_cache_launcher_env
  printf 'survived'
)"
t_assert_eq "${_env_rc}" "survived" "it runs under the caller's set -e, before the launcher is resolved"

t_case "USE_SCCACHE=0 never probes for a server"
_probe_mark="${WORK}/probed"
rm -f "${_probe_mark}"
(
  _load_env_fn
  ensure_sccache_env() { : > "${_probe_mark}"; return 0; }
  USE_SCCACHE=0 compiler_cache_launcher_env
) >/dev/null 2>&1
t_assert_eq "$([ -e "${_probe_mark}" ] && echo probed || echo quiet)" "quiet" \
  "the switch is honoured before anything starts a server"
rm -f "${_probe_mark}"

# SCCACHE_DISABLE=1: the launcher execs the compiler alone, so no resolver path may start a server.
_dis_calls="${WORK}/disabled.calls"
_readiness_probe() (
  sccache() { printf '%s\n' "$*" >> "${_dis_calls}"; return 0; }
  sccache_start_server() { printf 'hook\n' >> "${_dis_calls}"; return 0; }
  compiler_cache_sccache_ready hook
)
_setup_probe() (
  sccache() { printf '%s\n' "$*" >> "${_dis_calls}"; return 0; }
  sccache_start_server() { printf 'hook\n' >> "${_dis_calls}"; return 0; }
  sccache_export_server_address() { return 0; }
  _resolve_compiler_cache_launcher() { printf '%s' "${WORK}/launcher.sh"; }
  _cc_info() { :; }
  export USE_SCCACHE=1 SCCACHE_CACHE_SIZE=10G SCCACHE_DIR="${WORK}/cache"
  setup_sccache
)
eval "$(t_fn_src "${TESTS_DIR}/../01-core/compiler-cache.sh" _sccache_available)"
eval "$(t_fn_src "${TESTS_DIR}/../01-core/compiler-cache.sh" setup_sccache)"

t_case "SCCACHE_DISABLE=1: the readiness probe starts no server"
rm -f "${_dis_calls}"
( export SCCACHE_DISABLE=1; _readiness_probe ) >/dev/null 2>&1
t_assert_eq "$(cat "${_dis_calls}" 2>/dev/null)" "" "no --start-server and no --show-stats"

t_case "SCCACHE_DISABLE=1: setup_sccache starts no server"
rm -f "${_dis_calls}"
( export SCCACHE_DISABLE=1; _setup_probe ) >/dev/null 2>&1
t_assert_eq "$(cat "${_dis_calls}" 2>/dev/null)" "" "the launcher stays wired; nothing is started"

t_case "SCCACHE_DISABLE unset: the readiness probe still starts the server"
rm -f "${_dis_calls}"
( unset SCCACHE_DISABLE; _readiness_probe ) >/dev/null 2>&1
t_assert_eq "$(cat "${_dis_calls}" 2>/dev/null)" $'hook\n--show-stats' "the enabled path is unchanged"

t_case "SCCACHE_DISABLE unset: setup_sccache still starts the server"
rm -f "${_dis_calls}"
( unset SCCACHE_DISABLE; _setup_probe ) >/dev/null 2>&1
t_assert_eq "$(cat "${_dis_calls}" 2>/dev/null)" "hook" "the enabled path is unchanged"

t_case "the env owner writes nothing to stdout"
_env_quiet="$(
  _load_env_fn
  ensure_sccache_env() { info "Using sccache with SCCACHE_DIR=/x (cap 30G)"; return 0; }
  compiler_cache_launcher_env 2>/dev/null
)"
t_assert_eq "${_env_quiet}" "" "callers capture the launcher next; a leak here is the 2026-08-26 CC= disaster again"

# Strict callers retain failures; legacy callers retain their optional-core fallback.
_cache_env_guarded() {
  local call
  call="$(printf '%s' "$1" | tr -d ' \t')"
  case "$call" in
    'compiler_cache_launcher_env||return$?'|'compiler_cache_launcher_env||exit$?') return 0 ;;
    *) return 1 ;;
  esac
}

# ── drift pins: the owner has to be AT the sites, and the guard has to be mounted
t_case "every launcher resolution in the closure follows the env owner and fails its caller when sccache is unusable (mutation)"
_SCRIPTS="$(cd "${TESTS_DIR}/.." && pwd)"
_unpaired="" _soft=""
while IFS=: read -r _f _n _line; do
  case "${_f}" in */tests/*|'') continue ;; esac
  case "$(printf '%s' "${_line}" | tr -d ' ')" in
    *'"||return'*|*'"||exit'*|*'"||re_die'*) ;;
    *) _soft="${_soft} ${_f#"${_SCRIPTS}/"}:${_n}" ;;
  esac
  case "${_f}" in */01-core/common.sh|*/01-core/compiler-cache.sh) continue ;; esac
  _cache_env_guarded "$(sed -n "$((_n - 1))p" "${_f}")" || _unpaired="${_unpaired} ${_f}:${_n}"
done < <(grep -rn --include='*.sh' -F '$(compiler_cache_launcher' "${_SCRIPTS}" 2>/dev/null)
t_assert_eq "${_unpaired}" "" "a site that resolves the launcher without establishing the address addresses TCP 4226"
t_assert_eq "" "${_soft}" "a '|| true' or '|| x=\"\"' resolution compiles on uncached, the silent fallback sccache-only forbids"

t_case "the toolchain stages mount the guarded launcher beside common.sh"
_DF="${TESTS_DIR}/../../Dockerfile.toolchain"
t_assert_eq \
  "$(grep -c 'source=linux/scripts/01-core/common.sh' "${_DF}")" \
  "$(grep -c 'source=linux/scripts/01-core/sccache-launcher.sh' "${_DF}")" \
  "without it these stages run BARE sccache, where an sccache fault ABORTS the build"

_cache_env_unguarded() {
  local root matches status=0 file line call
  root="$(cd "$1" && pwd)" || return
  matches="$(grep -rn 'compiler_cache_launcher_env' "${root}" --include='*.sh')" || status=$?
  [ "${status}" -le 1 ] || return "${status}"
  while IFS=: read -r file line call; do
    case "${file}" in */tests/*|*/01-core/common.sh|'') continue ;; esac
    case "${call}" in *'declare -F compiler_cache_launcher_env'*) continue ;; esac
    _cache_env_guarded "${call}" || printf '%s:%s:%s\n' "${file}" "${line}" "${call}"
  done <<< "${matches}"
}

t_case "every production environment call is required: sccache is mandatory, so nothing swallows its failure"
declare _unguarded _unguarded_status
t_capture_command _unguarded _unguarded_status _cache_env_unguarded "${_SCRIPTS}"
t_assert_eq 0 "${_unguarded_status}"
t_assert_eq "" "${_unguarded}" "an optional (|| true) call would let a stage without sccache compile on"

t_case "a canonicalized scan root keeps bare production calls observable through tests/.."
mkdir -p "${WORK}/closure/tests" "${WORK}/closure/lib"
printf 'compiler_cache_launcher_env || return $?\ncompiler_cache_launcher_env || exit $?\n' > "${WORK}/closure/lib/guarded.sh"
t_capture_command _unguarded _unguarded_status _cache_env_unguarded "${WORK}/closure/tests/.."
t_assert_eq 0 "${_unguarded_status}"
t_assert_eq '' "${_unguarded}"
printf 'compiler_cache_launcher_env\ncompiler_cache_launcher_env 2>/dev/null || true\n' > "${WORK}/closure/lib/bare.sh"
t_capture_command _unguarded _unguarded_status _cache_env_unguarded "${WORK}/closure/tests/.."
t_assert_eq 0 "${_unguarded_status}"
t_assert_contains "${_unguarded}" 'lib/bare.sh:1:compiler_cache_launcher_env'
t_assert_contains "${_unguarded}" 'lib/bare.sh:2:compiler_cache_launcher_env 2>/dev/null || true'

t_assert_fails _cache_env_unguarded "${WORK}/missing-root"

# ── media half (F3): an out-variable, not $( ). See docs/cross-build-verification.md#the-media-compile-cache-launcher
_MEDIA_COMMON="${TESTS_DIR}/../03-media/core/common.sh"
_MW="${WORK}/media"
mkdir -p "${_MW}"

# One call with the collaborators faked. $1 is shell run before the call.
_media_launcher() {
  # platform.sh, not a stub: a second copy of is_truthy's table is what the dupes gate flags.
  bash -c "set -u
    source '${TESTS_DIR}/../01-core/platform.sh'
    source '${_MEDIA_COMMON}'
    ${1}
    _got=\"\${_STALE:-}\"
    media_compiler_launcher _got || { printf 'rc=%s<%s>' \"\$?\" \"\${_got}\"; exit 0; }
    printf '[%s]' \"\${_got}\"" 2>&1
}

t_case "a resolvable launcher is returned, and the address is established first"
_out="$(_media_launcher "
  compiler_cache_launcher_env() { echo env-called >> '${_MW}/order'; }
  compiler_cache_launcher()     { echo resolve-called >> '${_MW}/order'; printf sccache; }")"
t_assert_eq "[sccache]" "${_out}" "the out-variable carries the bare launcher token and nothing else"
t_assert_eq "env-called
resolve-called" "$(cat "${_MW}/order")" "resolving before the address is set is the TCP 4226 bug"

t_case "the address reaches the CALLER's shell — the reason this is not a \$( ) helper"
_out="$(_media_launcher '
  compiler_cache_launcher_env() { export SCCACHE_SERVER_UDS=/tmp/probe.sock; }
  compiler_cache_launcher()     { printf sccache; }
  _addr_after() { printf "|addr=%s" "${SCCACHE_SERVER_UDS:-UNSET}"; }
  trap _addr_after EXIT')"
t_assert_contains "${_out}" "addr=/tmp/probe.sock" \
  "a \$( ) resolver exports into a subshell and the compiles then run without the server address"

t_case "a failing resolver stops the stage (mutation); the opt-out's empty pick is empty and rc 0"
for _pick in 'return 1:rc=1<>' 'return 0:[]'; do
  t_assert_eq "${_pick#*:}" "$(_media_launcher "compiler_cache_launcher_env() { :; }; compiler_cache_launcher() { ${_pick%%:*}; }")"
done

t_case "without 01-core it fails loudly; a ccache on PATH is never the answer (mutation)"
printf '#!/bin/sh\nexit 0\n' > "${_MW}/ccache"; chmod +x "${_MW}/ccache"
_out="$(_media_launcher "PATH='${_MW}':\${PATH}")"
t_assert_contains "${_out}" "needs 01-core/common.sh, the one compiler-cache resolver"
t_assert_contains "${_out}" "rc=1<>"
t_case "a failed call leaves no stale caller value in the out-variable (mutation)"
t_assert_contains "$(_STALE=stale-ccache _media_launcher "PATH='${_MW}':\${PATH}")" "rc=1<>" "a stale value would become the compiler prefix"

t_case "the two media scripts call the owner and keep no copy of the guard"
for _f in "${TESTS_DIR}/../03-media/build/ffmpeg/build-ffmpeg.sh" \
          "${TESTS_DIR}/../03-media/build/pyav/build-pyav.sh"; do
  t_assert_ok grep -q 'media_compiler_launcher' "${_f}"
  t_assert_fails grep -q 'command -v compiler_cache_launcher' "${_f}"
  t_assert_fails grep -q '$(media_compiler_launcher' "${_f}"
done

t_summary
