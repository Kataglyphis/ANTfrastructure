#!/usr/bin/env bash
# Stubbed compiler-cache fixtures cover launcher and address routing, not real cache servers or compilation.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/../01-core/compiler-cache-utils.sh"

CCSH="${1:-${TESTS_DIR}/../01-core/compiler-cache.sh}"
CACHE_UTILS="${2:-${TESTS_DIR}/../01-core/compiler-cache-utils.sh}"
CACHE_FIXTURE_WORK="$(mktemp -d)"
trap 'rm -rf "${CACHE_FIXTURE_WORK}"' EXIT
# A host with the S3 key would otherwise give the fixture's old fake sccache a level to degrade, and a state file in TMPDIR.
export SCCACHE_S3_SECRET_FILE="${CACHE_FIXTURE_WORK}/no-s3-secret" KATAGLYPHIS_SCCACHE_S3_FILE="${CACHE_FIXTURE_WORK}/no-s3-host-key"

# _mk_fakes <sccache: ok|dead|absent> <ccache: present|absent>: stub binaries first on PATH.
_mk_fakes() {
  _fake_bin="${CACHE_FIXTURE_WORK}/bin"
  rm -rf "${_fake_bin}"; mkdir -p "${_fake_bin}"
  case "${1:-ok}" in
    absent)
      command() {
        if [ "$#" -eq 2 ] && [ "$1" = -v ] && [ "$2" = sccache ]; then return 1; fi
        builtin command "$@"
      }
      sccache() { printf invoked >> "${CACHE_FIXTURE_WORK}/unavailable-invoked"; return 127; }
      ;;
    dead)   printf '#!/bin/sh\ncase "$1" in --version) echo "sccache 0.17.0";; --start-server) exit 0;; --show-stats) exit 1;; esac\n' > "${_fake_bin}/sccache" ;;
    ok)     printf '#!/bin/sh\ncase "$1" in --version) echo "sccache 0.17.0";; --start-server) exit 0;; --show-stats) echo "Compile requests 1" >&2; exit 0;; esac\n' > "${_fake_bin}/sccache" ;;
  esac
  if [ "${2:-present}" = "present" ]; then
    printf '#!/bin/sh\nexit 0\n' > "${_fake_bin}/ccache"
    chmod +x "${_fake_bin}/ccache"
  fi
  [ "${1:-ok}" = "absent" ] || chmod +x "${_fake_bin}/sccache"
  export PATH="${_fake_bin}:${PATH}"
  printf '%s' "${_fake_bin}"
}

_cache_fixture() (
  local health="$1" resolver="$2" environment="$3" setup="$4" output="$5" address="${6:-preserve}"
  _mk_fakes "$health" present >/dev/null
  case "$environment" in
    cc) export USE_CCACHE=true USE_SCCACHE=true CCACHE_DIR=/tmp/cc CCACHE_MAXSIZE=1G ;;
    rust) export USE_SCCACHE=true SCCACHE_DIR=/tmp/sc SCCACHE_CACHE_SIZE=1G ;;
    both) export USE_CCACHE=true USE_SCCACHE=true ;;
    off) export USE_CCACHE=true USE_SCCACHE=false ;;
  esac
  case "$resolver" in
    bootstrap) unset -f compiler_cache_launcher 2>/dev/null || true ;;
    inherit|sabotage) ;;
    fail) compiler_cache_launcher() { printf 'ERROR: sccache is unusable\n' >&2; return 1; } ;;
    *) compiler_cache_launcher() { printf '%s' "$resolver"; } ;;
  esac
  if [ "$address" != preserve ]; then
    unset SCCACHE_SERVER_UDS SCCACHE_SERVER_PORT
    if [ "$address" = port ]; then export SCCACHE_SERVER_PORT=24226; fi
  fi
  # shellcheck disable=SC1090
  source "${CCSH}"
  _cc_info() { printf "[CACHE] %s\n" "$*" >&2; }
  if [ "$resolver" = sabotage ]; then
    _resolve_compiler_cache_launcher() {
      command -v sccache >/dev/null 2>&1 || { printf '%s' ccache; return 0; }
      if sccache --show-stats >/dev/null 2>&1; then printf '%s' sccache; else printf '%s' ccache; fi
    }
  fi
  if [ "$address" = subshell ]; then
    local inner
    inner="$(sccache_export_server_address; printf '%s' "${SCCACHE_SERVER_UDS:-UNSET}")"
    printf '%s|%s' "$inner" "${SCCACHE_SERVER_UDS:-UNSET}"
    return
  fi
  "$setup" || printf 'rc=%s|' "$?"
  local missing=EMPTY
  if [ "$address" != preserve ]; then missing=UNSET; fi
  printf '%s' "${!output-$missing}"
  if [ "$address" = port ]; then printf '|%s' "$SCCACHE_SERVER_PORT"; fi
)

# Framework path: 01-core is loaded, so compiler_cache_launcher exists.
t_case "setup_ccache (framework path) honors the resolver's guarded-launcher verdict"
_out1="$( _cache_fixture ok /opt/scripts/core/sccache-launcher.sh cc setup_ccache CMAKE_C_COMPILER_LAUNCHER 2>/dev/null )"
t_assert_eq "${_out1}" "/opt/scripts/core/sccache-launcher.sh"

t_case "setup_ccache (framework path) fails on a dead-server verdict and wires no launcher (mutation)"
_out2="$( _cache_fixture ok fail cc setup_ccache CMAKE_C_COMPILER_LAUNCHER 2>/dev/null )"
t_assert_eq "rc=1|EMPTY" "${_out2}"

# Bootstrap path (android preamble): the guarded launcher beside compiler-cache.sh beats bare sccache.
t_case "setup_ccache (bootstrap path) resolves the guarded launcher when sccache answers"
_out3="$( _cache_fixture ok bootstrap cc setup_ccache CMAKE_C_COMPILER_LAUNCHER 2>/dev/null )"
t_assert_eq "${_out3}" "$(cd "$(dirname "${CCSH}")" && pwd)/sccache-launcher.sh"

t_case "setup_ccache (bootstrap path) fails when the server is dead, though ccache is on PATH (mutation)"
_out4="$( _cache_fixture dead inherit cc setup_ccache CMAKE_C_COMPILER_LAUNCHER 2>"${CACHE_FIXTURE_WORK}/dead.err" )"
t_assert_eq "rc=1|EMPTY" "${_out4}"
t_assert_contains "$(cat "${CACHE_FIXTURE_WORK}/dead.err")" "no other compiler cache is allowed"

t_case "setup_ccache (bootstrap path) fails when sccache is absent"
_out5="$( _cache_fixture absent inherit cc setup_ccache CMAKE_C_COMPILER_LAUNCHER 2>/dev/null )"
t_assert_eq "rc=1|EMPTY" "${_out5}"

t_case "USE_SCCACHE=false (bootstrap path) is the opt-out: no launcher, rc 0"
_out5="$( _cache_fixture absent inherit off setup_ccache CMAKE_C_COMPILER_LAUNCHER 2>/dev/null )"
t_assert_eq "EMPTY" "${_out5}"

t_case "an unavailable cache tool beside core utilities must not hide those utilities"
_grouped="${CACHE_FIXTURE_WORK}/grouped"
mkdir -p "${_grouped}" || exit 1
for _tool in bash cat dirname mkdir chmod head rm id; do
  _tool_path="$(command -v "${_tool}")" || exit 1
  ln -s "${_tool_path}" "${_grouped}/${_tool}" || exit 1
done
printf '#!/usr/bin/env bash\nprintf invoked >> %q\nexit 127\n' "${CACHE_FIXTURE_WORK}/unavailable-invoked" > "${_grouped}/sccache"
chmod +x "${_grouped}/sccache"
t_assert_ok env PATH="${_grouped}" bash -c 'command -v sccache >/dev/null'
_grouped_probe="$(
  PATH="${_grouped}"
  _mk_fakes absent present >/dev/null
  for _tool in dirname chmod mkdir head; do
    command -v "${_tool}" >/dev/null || { printf 'missing:%s' "${_tool}"; exit 0; }
  done
  if command -v sccache >/dev/null; then printf sccache-visible; else printf helpers-ready; fi
)"
t_assert_eq helpers-ready "${_grouped_probe}"
_grouped_output="$(PATH="${_grouped}" _cache_fixture absent inherit cc setup_ccache CMAKE_C_COMPILER_LAUNCHER 2>/dev/null)"
t_assert_eq "rc=1|EMPTY" "${_grouped_output}"
t_assert_fails test -e "${CACHE_FIXTURE_WORK}/unavailable-invoked"

t_case "setup_sccache fails on a failed verdict instead of exporting a wrapper (mutation)"
_out6="$( unset RUSTC_WRAPPER; _cache_fixture ok fail rust setup_sccache RUSTC_WRAPPER 2>/dev/null )"
t_assert_eq "rc=1|EMPTY" "${_out6}"

t_case "setup_sccache (bootstrap) resolves the guarded launcher for RUSTC_WRAPPER"
_out7="$( _cache_fixture ok bootstrap rust setup_sccache RUSTC_WRAPPER 2>/dev/null )"
t_assert_eq "${_out7}" "$(cd "$(dirname "${CCSH}")" && pwd)/sccache-launcher.sh"

# Mutation check: the bootstrap guarded-launcher preference is load-bearing.
t_case "MUTATION: bootstrap path must NOT fall to bare sccache when the launcher is present"
_out8="$( _cache_fixture ok sabotage cc setup_ccache CMAKE_C_COMPILER_LAUNCHER 2>/dev/null )"
t_assert_eq "${_out8}" "sccache"

# Dockerfile.package repeats the cache dirs, as the rootfs export drops the parent config. See docs/build-cache-tiers.md#the-shipped-images-cache-dirs
PKG_DF="${TESTS_DIR}/../../Dockerfile.package"
BASE_DF="${TESTS_DIR}/../../Dockerfile.base"

_df_env() {
  local _df="$1" _v _out=""
  shift
  for _v in "$@"; do
    _out="${_out}${_out:+ }$(sed -n "s|^[[:space:]]*${_v}=\([^[:space:]]*\).*|\1|p" "${_df}" | head -1)"
  done
  printf '%s' "${_out}"
}

_pkg_env_dirs() { _df_env "${PKG_DF}" "$@"; }

# <var>...: the library's defaults for these, sourced with each one unset.
_lib_defaults() {
  local -a _unset=()
  local _v
  for _v in "$@"; do _unset+=(-u "${_v}"); done
  # shellcheck disable=SC2016 # expanded by the inner bash
  env "${_unset[@]}" bash -c 'source "$1" >/dev/null 2>&1; shift; for v in "$@"; do printf "%s\n" "${!v}"; done' _ "${CCSH}" "$@" | paste -sd' ' -
}

t_case "Dockerfile.package's cache ENV equals compiler-cache.sh's defaults"
t_assert_eq "$(_pkg_env_dirs CCACHE_DIR SCCACHE_DIR)" "$(_lib_defaults CCACHE_DIR SCCACHE_DIR)"

# The caps and server knobs cross the same rootfs handoff, so they repeat Dockerfile.base's four.
_cache_knobs=(CCACHE_MAXSIZE SCCACHE_CACHE_SIZE SCCACHE_IDLE_TIMEOUT SCCACHE_ERROR_LOG)
t_case "Dockerfile.package's cache caps equal Dockerfile.base's"
_base_knobs="$(_df_env "${BASE_DF}" "${_cache_knobs[@]}")"
t_assert_eq "$(wc -w <<< "${_base_knobs}" | tr -d ' ')" "4"
t_assert_eq "$(_pkg_env_dirs "${_cache_knobs[@]}")" "${_base_knobs}"

# The library owns the cap; base, its config file and base-image.sh repeat it. See docs/build-cache-tiers.md#the-compiler-cache-cap
t_case "Dockerfile.base's caps, its config.toml size and base-image.sh's fallback equal compiler-cache.sh's defaults"
_lib_caps="$(_lib_defaults CCACHE_MAXSIZE SCCACHE_CACHE_SIZE)"
t_assert_eq "$(_df_env "${BASE_DF}" CCACHE_MAXSIZE SCCACHE_CACHE_SIZE)" "${_lib_caps}"
_lib_gib="${_lib_caps##* }"
t_assert_ok grep -qE '^[0-9]+G$' <<<"${_lib_gib}"
t_assert_eq "$(sed -n "s|.*'size = \([0-9]*\)'.*|\1|p" "${BASE_DF}")" "$(( ${_lib_gib%G} * 1073741824 ))" \
  "the baked config.toml cap applies whenever SCCACHE_CONF is read alone"
t_assert_eq "$(sed -n 's|^BASE_IMAGE_CCACHE_MAXSIZE="${CCACHE_MAXSIZE:-\([^}]*\)}"$|\1|p' "${CCSH%/*}/base-image.sh")" "${_lib_caps%% *}"

t_case "MUTATION: the shipped cache dirs must not sit in the consumer's /workspace"
t_assert_eq "$(_pkg_env_dirs CCACHE_DIR SCCACHE_DIR | grep -c -e '/workspace' || true)" "0"

# A root build's log at the shipped path stops uid 1001's server (CON187). See docs/build-cache-tiers.md#disabled-caching-and-the-error-log
TORCH_DF="${TESTS_DIR}/../../Dockerfile.torch"
t_case "the runtime image hands uid 1001 no root-owned SCCACHE_ERROR_LOG"
_handover="$(sed -n '/^LABEL kataglyphis.step=runtime-user$/,/^LABEL /p' "${TORCH_DF}")"
t_assert_contains "${_handover}" "rm -f $(_pkg_env_dirs SCCACHE_ERROR_LOG);" "the step before USER removes the log the ENV names"
_after_rm="$(sed -n '/^LABEL kataglyphis.step=runtime-user$/,$p' "${TORCH_DF}" | sed '1,/rm -f .*sccache/d')"
t_assert_eq "0" "$(grep -ci 'sccache' <<<"${_after_rm}" || true)" \
  "no later line may run sccache or its launcher, or a new root-owned log ships again"
t_assert_eq "USER kataglyphis" "$(grep '^USER ' <<<"${_after_rm}")" "one switch after it, straight to the runtime user"

# YB: ninja hands the caller's environment to every client. See docs/build-cache-tiers.md#the-server-address-must-be-exported-where-the-compiles-run
_expected_uds="/tmp/sccache-$(id -u).sock"

t_case "setup_ccache exports the server address to its CALLER"
_uds1="$( _cache_fixture ok /opt/scripts/core/sccache-launcher.sh cc setup_ccache SCCACHE_SERVER_UDS uds 2>/dev/null )"
t_assert_eq "${_uds1}" "${_expected_uds}"

t_case "setup_sccache exports the server address to its CALLER"
_uds2="$( _cache_fixture ok /opt/scripts/core/sccache-launcher.sh both setup_sccache SCCACHE_SERVER_UDS uds 2>/dev/null )"
t_assert_eq "${_uds2}" "${_expected_uds}"

t_case "MUTATION: setting the address inside \$( ) loses it — the 2026-08-30 regression"
_uds3="$( _cache_fixture ok inherit none : SCCACHE_SERVER_UDS subshell 2>/dev/null )"
t_assert_eq "${_uds3}" "${_expected_uds}|UNSET"

t_case "an address the caller already chose is never overridden"
_uds4="$( _cache_fixture ok /opt/scripts/core/sccache-launcher.sh cc setup_ccache SCCACHE_SERVER_UDS port 2>/dev/null )"
t_assert_eq "${_uds4}" "UNSET|24226"


# ── the address must be readable in the log (YB): the launcher prints it only on failure ──
_cache_setup_report() (
  # Temporary call assignments reveal outer bindings when unset, so set only the child exports.
  export SCCACHE_SERVER_UDS="${2:?controlled socket required}" SCCACHE_SERVER_PORT=24226
  if [ "${1:?address mode required}" = automatic ]; then
    unset SCCACHE_SERVER_UDS SCCACHE_SERVER_PORT
  fi
  # shellcheck disable=SC1090
  source "${TESTS_DIR}/../01-core/logging.sh"
  sccache() { case "$1" in --version) echo "sccache 0.17.0" ;; *) return 0 ;; esac; }
  export SCCACHE_DIR=/tmp SCCACHE_CACHE_SIZE=10G
  # shellcheck source=linux/scripts/01-core/sccache-server-address.sh
  source "${TESTS_DIR}/../01-core/sccache-server-address.sh"
  eval "$(sed -n '/^ensure_sccache_env() {/,/^}/p' "${TESTS_DIR}/../01-core/common.sh")"
  ensure_sccache_env 2>&1
)
t_case "ensure_sccache_env's setup line NAMES the address it just exported"
_addr_out="$(_cache_setup_report automatic "${CACHE_FIXTURE_WORK}/inherited.sock")"
t_assert_contains "${_addr_out}" "[server=/tmp/sccache-" "one grep per stage IS the YB verdict"
case "${_addr_out}" in
  *"[server=tcp:4226]"*) t_assert_eq "uds" "tcp:4226 — the regression's own address" ;;
  *)                     t_assert_eq "uds" "uds" ;;
esac

t_case "a diagnostic preserves the caller's explicit socket address"
_custom_uds="${CACHE_FIXTURE_WORK}/chosen.sock"
_chosen_out="$(_cache_setup_report preserve "${_custom_uds}")"
t_assert_contains "${_chosen_out}" "[server=${_custom_uds}]"

t_case "setup_sccache prints the same field, spelled the same way"
# Two setters, one grep: a second spelling means half the stages go unread.
t_assert_contains "$(cat "${CCSH}")" '[server=${SCCACHE_SERVER_UDS:-tcp:${SCCACHE_SERVER_PORT:-4226}}]' \
  "the media-side setter must carry the identical field"

t_case "the stats dump reads sccache's REAL two-line shape, not the first match"
# sccache prints "Compile requests" and "Compile requests executed"; an unanchored sed reads both.
_SC_BIN="$(mktemp -d)"
cat > "${_SC_BIN}/sccache" <<'STATS'
#!/usr/bin/env bash
if [ "${2:-}" = --stats-format ]; then printf '{"stats":{"cache_read_errors":%s,"cache_write_errors":0}}' "${SC_READ_ERR:-0}"; exit 0; fi
cat <<'OUT'
Compile requests                    559
Compile requests executed           521
Cache hits                          318
Cache hits (C/C++)                  318
Cache misses                        203
Cache read errors                     0
Cache write errors                   63
Errors                                0
Cache location                  Local disk: "/var/cache/sccache"
Cache size                          1.2 GiB
Max cache size                      2 GiB
OUT
STATS
chmod +x "${_SC_BIN}/sccache"
_dump() {  # $1 = hits to report; prints stderr only
  sed "s/^Cache hits  \+318/Cache hits                          $1/" -i "${_SC_BIN}/sccache" 2>/dev/null || true
  PATH="${_SC_BIN}:${PATH}" bash -c 'source "$1"; eval "$2"; _cc_warn() { echo "WARN $*"; }; _cc_error() { echo "ERROR $*"; }; dump_compiler_cache_stats; echo "DUMP-RC=$?"' \
    _ "${CACHE_UTILS}" "$(t_fn_src "${CCSH}" dump_compiler_cache_stats)" 2>&1
}
_out="$(_dump 318)"
t_assert_eq "" "$(printf '%s\n' "${_out}" | grep -i 'integer expected')" \
  "the counter must be a number, not 'executed<TAB>559'"
t_assert_eq "" "$(printf '%s\n' "${_out}" | grep '^WARN')" "a warm cache warns about nothing"
t_assert_contains "${_out}" "Compile requests" "and the human-readable dump still reaches stderr"
t_assert_contains "${_out}" "Cache write errors                   63" "a miss that never lands in the cache shows as a write error"
t_assert_contains "${_out}" 'Cache location                  Local disk: "/var/cache/sccache"' "and where the cache lives, with its cap"
_out="$(_dump 0)"
t_assert_contains "${_out}" "WARN sccache: 559 compile requests, 0 cache hits" \
  "a DEAD cache still warns, with the requests count read off the right line"

t_case "the job-end dump prints the cache's size beside its cap, and counts the bypasses once"
_bypass_dir="$(mktemp -d)"
printf 'a\nb\n' > "${_bypass_dir}/sccache-fallbacks.log"
_out="$(export TMPDIR="${_bypass_dir}"; _dump 318)"
t_assert_contains "${_out}" "1.2 GiB" "the size the cap is read against"
t_assert_contains "${_out}" "sccache-launcher: 2 compile(s) ran without the cache since the last report" "the bypasses are counted"
t_assert_fails test -e "${_bypass_dir}/sccache-fallbacks.log"

t_case "an object built without the cache fails the report and is named; a clean report passes"
printf '/b/x.o :: sccache: caused by: failed to fill whole buffer\n' > "${_bypass_dir}/sccache-fallbacks.log"
_out="$(export TMPDIR="${_bypass_dir}"; _dump 318)"
t_assert_contains "${_out}" "uncached: /b/x.o :: sccache: caused by: failed to fill whole buffer" "each uncached object is named"
t_assert_contains "${_out}" "ERROR sccache: 1 object(s) built without the cache" "and the report says so as an error"
t_assert_contains "${_out}" "DUMP-RC=1" "a lost cache entry fails the report"
_out="$(export TMPDIR="${_bypass_dir}"; _dump 318)"
t_assert_contains "${_out}" "DUMP-RC=0" "the next report, with nothing lost, passes"

t_case "a cache read error fails the report: a stored entry was lost"
_out="$(export TMPDIR="${_bypass_dir}" SC_READ_ERR=3; _dump 318)"
t_assert_contains "${_out}" "ERROR sccache: 3 cache read error(s)"
t_assert_contains "${_out}" "DUMP-RC=1"
rm -rf "${_bypass_dir}"
rm -rf "${_SC_BIN}"

t_case "the media stage's exit report fails a green step that lost cache entries, and keeps a red step's status"
_media_exit() {  # $1 = the step's status, $2 = the report's status
  bash -c 'eval "$1"; _r="$3"; dump_compiler_cache_stats() { return "${_r}"; }; trap _media_exit_cache_report EXIT; exit "$2"' \
    _ "$(t_fn_src "${TESTS_DIR}/../03-media/core/common.sh" _media_exit_cache_report)" "$1" "$2"
  printf '%d' "$?"
}
t_assert_eq "1" "$(_media_exit 0 1)" "a green step with an uncached object exits 1"
t_assert_eq "0" "$(_media_exit 0 0)" "a clean report keeps the green status"
t_assert_eq "4" "$(_media_exit 4 1)" "a red step keeps its own status"

_address_case() {
  local version="$1" preset="${2:-}"
  (
    unset SCCACHE_SERVER_UDS SCCACHE_SERVER_PORT
    sccache() { printf 'sccache %s\n' "${version}"; }
    # shellcheck source=linux/scripts/01-core/sccache-server-address.sh
    source "${TESTS_DIR}/../01-core/sccache-server-address.sh"
    if [ -n "${preset}" ]; then export SCCACHE_SERVER_PORT="${preset}"; fi
    sccache_configure_server_address
    bash -c 'printf "%s|%s" "${SCCACHE_SERVER_UDS:-}" "${SCCACHE_SERVER_PORT:-}"'
  )
}

t_case "the shared address selector exports UDS for modern and TCP for legacy sccache"
for version in 0.14.0 1.0.0; do
  t_assert_contains "$(_address_case "${version}")" /tmp/sccache-
done
_legacy="$(_address_case 0.13.0)"
t_assert_contains "${_legacy}" '|'
t_assert_eq "tcp" "$(case "${_legacy}" in '|'[0-9]*) printf tcp ;; *) printf invalid ;; esac)"
t_assert_eq '|9876' "$(_address_case 1.0.0 9876)" "an explicit address must survive unchanged"

t_summary
