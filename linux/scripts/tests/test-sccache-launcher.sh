#!/usr/bin/env bash
# sccache-launcher.sh; see docs/build-cache-tiers.md#sccache-failure-classes-the-launcher-must-bypass
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
t_private_tmpdir
LAUNCH="${TESTS_DIR}/../01-core/sccache-launcher.sh"

_SLC_DIR="${TMPDIR:-/tmp}/scl-test.$$"
mkdir -p "${_SLC_DIR}"
trap 'rm -rf "${_SLC_DIR}"' EXIT

# Fake sccache (behavior per $SCC_MODE) + a recording fake compiler.
cat > "${_SLC_DIR}/sccache" <<'EOF'
#!/bin/sh
printf '%s\n' "${SCCACHE_ERROR_LOG-UNSET}" >> "${_SLC_DIR}/sccache.calls"
printf '%s\n' "${EM_COMPILER_WRAPPER-UNSET}" >> "${_SLC_DIR}/sccache.wrapper"
case "${SCC_MODE:-ok}" in
  logcheck) if [ -n "${SCCACHE_ERROR_LOG+set}" ] && ! ( : >> "${SCCACHE_ERROR_LOG}" ) 2>/dev/null; then
              echo "sccache: error: Server startup failed: Cannot open/write log file '${SCCACHE_ERROR_LOG}'" >&2
              exit 2
            fi
            echo "compiled ok" >&2; exit 0 ;;
  enoent) echo "sccache: encountered fatal error" >&2
          echo "sccache: caused by: No such file or directory (os error 2)" >&2
          exit 1 ;;
  server) echo "sccache: error: failed to execute compile" >&2
          echo "sccache: caused by: Failed to send data to or receive data from server" >&2
          echo "sccache: caused by: failed to fill whole buffer" >&2
          exit 1 ;;
  realerr) echo "cc1plus: error: 'foo' was not declared in this scope" >&2
           exit 1 ;;
  flaky)  if [ -f "${_SLC_DIR}/flaky.seen" ]; then
            echo "compiled ok" >&2; exit 0
          fi
          : > "${_SLC_DIR}/flaky.seen"
          echo "sccache: encountered fatal error" >&2
          echo "sccache: caused by: No such file or directory (os error 2)" >&2
          exit 1 ;;
  flakyreal) if [ -f "${_SLC_DIR}/flaky.seen" ]; then
            echo "cc1plus: error: 'foo' was not declared in this scope" >&2; exit 1
          fi
          : > "${_SLC_DIR}/flaky.seen"
          echo "sccache: encountered fatal error" >&2
          echo "sccache: caused by: No such file or directory (os error 2)" >&2
          exit 1 ;;
  *)      echo "compiled ok" >&2
          exit 0 ;;
esac
EOF
cat > "${_SLC_DIR}/compiler" <<'EOF'
#!/bin/sh
echo "COMPILER-RAN" >> "${_SLC_DIR}/compiler.calls"
[ ! -e "/proc/$$/fd/9" ] || echo held >> "${_SLC_DIR}/compiler.slot"
[ -z "${SLC_OBJECT:-}" ] || : > "${SLC_OBJECT}"
[ ! -f "${_SLC_DIR}/compiler.rc" ] || exit "$(cat "${_SLC_DIR}/compiler.rc")"
exit 0
EOF
chmod +x "${_SLC_DIR}/sccache" "${_SLC_DIR}/compiler"
export _SLC_DIR

_launcher_run() {
  local mode="$1"
  SCC_MODE="${mode}" PATH="${_SLC_DIR}:${PATH}" sh "${LAUNCH}" "${_SLC_DIR}/compiler" -c foo.c >/dev/null 2>&1
  printf '%d' "$?"
}

t_case "ENOENT class: sccache's own failure → launcher bypasses to the compiler"
rm -f "${_SLC_DIR}/compiler.calls"
_rc="$(_launcher_run enoent)"
t_assert_eq "0" "${_rc}" "bypass must exit 0 (compiler ran directly)"
t_assert_eq "1" "$(wc -l < "${_SLC_DIR}/compiler.calls" 2>/dev/null || echo 0)" "compiler must have been called once"

t_case "SERVER-DEATH class: same bypass (the 2026-08-30 TVM failure)"
rm -f "${_SLC_DIR}/compiler.calls"
_rc="$(_launcher_run server)"
t_assert_eq "0" "${_rc}" "server-death must also bypass (exit 0)"
t_assert_eq "1" "$(wc -l < "${_SLC_DIR}/compiler.calls" 2>/dev/null || echo 0)" "compiler must have been called once"

t_case "REAL compiler error: passes through, compiler NOT re-run"
rm -f "${_SLC_DIR}/compiler.calls"
_rc="$(_launcher_run realerr)"
t_assert_eq "1" "${_rc}" "real error must keep sccache's non-zero exit"
t_assert_eq "0" "$(cat "${_SLC_DIR}/compiler.calls" 2>/dev/null | wc -l)" "compiler must NOT be called"

t_case "clean compile: passes through with rc 0, no bypass"
rm -f "${_SLC_DIR}/compiler.calls"
_rc="$(_launcher_run ok)"
t_assert_eq "0" "${_rc}"

t_case "MUTATION: a launcher that only matches 'encountered fatal error' fails the server-death case"
rm -f "${_SLC_DIR}/compiler.calls"
# The OLD behaviour: grep -q 'sccache: encountered fatal error' only.
_old_bypass() {
  local err="$1"
  if grep -q 'sccache: encountered fatal error' "${err}" 2>/dev/null; then return 0; fi
  return 1
}
_errf="${_SLC_DIR}/server.err"
printf 'sccache: error: failed to execute compile\ncaused by: Failed to send data to or receive data from server\n' > "${_errf}"
_old_bypass "${_errf}" && _old_verdict="bypass" || _old_verdict="no-bypass"
t_assert_eq "no-bypass" "${_old_verdict}" "old classification would NOT bypass — the bug"

# The ENOENT class is intermittent, so the launcher retries exactly once before bypassing.
t_case "RETRY: a transient sccache failure is retried and the cache is kept"
rm -f "${_SLC_DIR}/flaky.seen" "${_SLC_DIR}/compiler.calls"
_rc="$(_launcher_run flaky)"
t_assert_eq "0" "${_rc}" "the retry succeeded, so the launcher must report success"
t_assert_ok test ! -f "${_SLC_DIR}/compiler.calls"

t_case "RETRY is bounded: a persistent failure still bypasses to the compiler"
rm -f "${_SLC_DIR}/flaky.seen" "${_SLC_DIR}/compiler.calls"
_rc="$(_launcher_run enoent)"
t_assert_eq "0" "${_rc}"
t_assert_contains "$(cat "${_SLC_DIR}/compiler.calls" 2>/dev/null)" "COMPILER-RAN" \
  "two sccache failures must still fall through, not loop"

t_case "RETRY surfacing a REAL compiler error passes it through, no bypass"
rm -f "${_SLC_DIR}/flaky.seen" "${_SLC_DIR}/compiler.calls"
_rc="$(_launcher_run flakyreal)"
t_assert_eq "1" "${_rc}" "the compiler's own status must survive the retry path"
t_assert_ok test ! -f "${_SLC_DIR}/compiler.calls"

# "tcp:4226" in a bypass line is the cross-container-server bug; see docs/build-cache-tiers.md#the-server-address-must-be-exported-where-the-compiles-run
_launcher_stderr() {
  SCC_MODE="$1" PATH="${_SLC_DIR}:${PATH}" sh "${LAUNCH}" "${_SLC_DIR}/compiler" -c foo.c \
    >/dev/null 2>"${_SLC_DIR}/stderr.txt"
  cat "${_SLC_DIR}/stderr.txt"
}

t_case "the bypass line names the UNIX socket the client addressed"
rm -f "${_SLC_DIR}/compiler.calls"
_msg="$(SCCACHE_SERVER_UDS=/tmp/sccache-test.sock _launcher_stderr enoent)"
t_assert_contains "${_msg}" "server=/tmp/sccache-test.sock" "the bypass must say which server it used"

t_case "with NO address set, the bypass line names the shared TCP default"
rm -f "${_SLC_DIR}/compiler.calls"
env -u SCCACHE_SERVER_UDS -u SCCACHE_SERVER_PORT SCC_MODE=enoent PATH="${_SLC_DIR}:${PATH}" \
  sh "${LAUNCH}" "${_SLC_DIR}/compiler" -c foo.c >/dev/null 2>"${_SLC_DIR}/stderr.txt"
_msg="$(cat "${_SLC_DIR}/stderr.txt")"
t_assert_contains "${_msg}" "server=tcp:4226" "an unset address must be VISIBLE in the log, not implicit"

t_case "the retry-success line names the server too (the counts stay comparable)"
rm -f "${_SLC_DIR}/flaky.seen" "${_SLC_DIR}/compiler.calls"
_msg="$(SCCACHE_SERVER_UDS=/tmp/sccache-test.sock _launcher_stderr flaky)"
t_assert_contains "${_msg}" "retry succeeded (cache kept) [server=/tmp/sccache-test.sock]"

t_case "the first bypass of a build is a GitHub warning; later ones only count, and the log keeps each one"
rm -f "${TMPDIR}/sccache-fallbacks.log" "${_SLC_DIR}/compiler.calls"
_first="$(_launcher_stderr enoent)"
t_assert_contains "${_first}" "::warning title=sccache bypassed::" "the first bypass must reach the job's annotations"
_launcher_stderr enoent >/dev/null
t_assert_fails grep -q '::warning' "${_SLC_DIR}/stderr.txt"
t_assert_eq "2" "$(t_count_lines "${TMPDIR}/sccache-fallbacks.log")" "every bypass is counted for the job-end report"

# A failing input or a query that writes no object loses nothing; only an object built directly does (see docs/build-cache-tiers.md#what-counts-as-a-bypass).
_obj_run() {  # $1 = compiler rc, $2 = write the -o object (1/0); prints stderr
  local _o="${_SLC_DIR}/out.o"
  rm -f "${_o}" "${_SLC_DIR}/compiler.calls"
  printf '%s' "$1" > "${_SLC_DIR}/compiler.rc"
  local _write=""
  [ "$2" != 1 ] || _write="${_o}"
  SLC_OBJECT="${_write}" SCC_MODE=enoent PATH="${_SLC_DIR}:${PATH}" sh "${LAUNCH}" "${_SLC_DIR}/compiler" -c foo.c -o "${_o}" \
    >/dev/null 2>"${_SLC_DIR}/stderr.txt"
  printf 'rc=%d\n' "$?"
  cat "${_SLC_DIR}/stderr.txt"
  rm -f "${_SLC_DIR}/compiler.rc"
}

t_case "a compile that fails without sccache too is a failing input, not a bypass (cmake and meson probes)"
rm -f "${TMPDIR}/sccache-fallbacks.log"
_msg="$(_obj_run 1 0)"
t_assert_contains "${_msg}" "rc=1" "the compiler's own failure comes back"
t_assert_fails test -e "${TMPDIR}/sccache-fallbacks.log"
t_assert_fails grep -q 'sccache-launcher' "${_SLC_DIR}/stderr.txt"

t_case "a green call that writes no object is a query, not a bypass (meson's -c --print-search-dirs)"
_msg="$(_obj_run 0 0)"
t_assert_contains "${_msg}" "rc=0"
t_assert_fails test -e "${TMPDIR}/sccache-fallbacks.log"

t_case "an object built without the cache is a bypass, logged with its path and sccache's reason"
_msg="$(_obj_run 0 1)"
t_assert_contains "${_msg}" "compiled ${_SLC_DIR}/out.o directly" "the stderr line names the object"
t_assert_eq "${_SLC_DIR}/out.o :: sccache: caused by: No such file or directory (os error 2)" \
  "$(cat "${TMPDIR}/sccache-fallbacks.log")" "the job-end report can name each uncached object"
rm -f "${TMPDIR}/sccache-fallbacks.log"

# Only a /bin/sh that drops such names (dash) tells a bash launcher from an sh one.
_sh_drops_hyphens() {
  if env 'A-B=1' /bin/sh -c env 2>/dev/null | grep -q '^A-B=1$'; then return 1; fi
  return 0
}

t_case "a variable whose name has a hyphen reaches sccache (CARGO_BIN_EXE_burn-demos, CON132)"
t_needs "a /bin/sh that drops hyphenated names (dash)" _sh_drops_hyphens
mkdir -p "${_SLC_DIR}/envbin"
printf '#!/usr/bin/env bash\nenv > "%s/sccache.env"\n' "${_SLC_DIR}" > "${_SLC_DIR}/envbin/sccache"
chmod +x "${_SLC_DIR}/envbin/sccache"
# Run through its shebang, as RUSTC_WRAPPER and the CMake launchers do.
env 'CARGO_BIN_EXE_burn-demos=/t/burn-demos' PATH="${_SLC_DIR}/envbin:${PATH}" \
  "${LAUNCH}" "${_SLC_DIR}/compiler" -c foo.c >/dev/null 2>&1
t_assert_contains "$(cat "${_SLC_DIR}/sccache.env" 2>/dev/null)" "CARGO_BIN_EXE_burn-demos=/t/burn-demos" \
  "an integration test of a hyphenated binary loses its path when the launcher drops the variable"

# The CARGO_* names of sccache's environment in a rustc call of cargo's, under <shell>.
_cargo_names_seen() {
  mkdir -p "${_SLC_DIR}/envbin"
  printf '#!/usr/bin/env bash\nenv > "%s/sccache.env"\n' "${_SLC_DIR}" > "${_SLC_DIR}/envbin/sccache"
  chmod +x "${_SLC_DIR}/envbin/sccache"
  KATAGLYPHIS_COMPILE_GOVERNOR=off env -i HOME="${HOME}" TMPDIR="${TMPDIR:-/tmp}" PATH="${_SLC_DIR}/envbin:${PATH}" \
    CARGO_C_VERSION=0.10.29 CARGO_AUDIT_LINUX_X86_64_SHA256=4f01 "${@:2}" \
    CARGO_PKG_VERSION=1.2.3 CARGO_PKG_RUST_VERSION=1.101 CARGO_TERM_COLOR=always \
    "$1" "${LAUNCH}" "${_SLC_DIR}/compiler" lib.rs >/dev/null 2>&1 9>&-
  sed -n 's/^\(CARGO_[A-Z0-9_]*\)=.*/\1/p' "${_SLC_DIR}/sccache.env" | LC_ALL=C sort | paste -sd' '
}
t_case "a tool pin of versions.env stays out of a Rust object's key, and cargo's own variables reach rustc"
for _shell in sh bash; do
  t_assert_eq "CARGO_PKG_NAME CARGO_PKG_RUST_VERSION CARGO_PKG_VERSION CARGO_TERM_COLOR" \
    "$(_cargo_names_seen "${_shell}" CARGO_PKG_NAME=demo)" "under ${_shell}"
done
t_assert_contains "$(_cargo_names_seen bash)" "CARGO_C_VERSION" "a C++ compile is hashed without them, so it pays for no search"

# <env...>: one launch under ${LAUNCH_SH} (dash by default) with a fresh record and no inherited fd 9; prints the rc. docs/build-cache-tiers.md#disabled-caching-and-the-error-log
LAUNCH_SH='sh'
_launch_env() {
  rm -f "${_SLC_DIR}/compiler.calls" "${_SLC_DIR}/compiler.slot" "${_SLC_DIR}/sccache.calls"
  KATAGLYPHIS_COMPILE_GOVERNOR=off env "$@" PATH="${_SLC_DIR}:${PATH}" \
    "${LAUNCH_SH}" "${LAUNCH}" "${_SLC_DIR}/compiler" -c foo.c >/dev/null 2>"${_SLC_DIR}/stderr.txt" 9>&-
  printf '%d' "$?"
}
_calls() { t_count_lines "${_SLC_DIR}/$1"; }
_seen_log() { tail -n 1 "${_SLC_DIR}/sccache.calls" 2>/dev/null; }

t_case "SCCACHE_DISABLE=1 runs the compiler alone: sccache is never started, nothing is retried (CON187)"
t_assert_eq "0" "$(_launch_env SCCACHE_DISABLE=1 SCC_MODE=enoent)"
t_assert_eq "" "$(_calls sccache.calls)" "no sccache call at all, so no server start and no retry"
t_assert_eq "1" "$(_calls compiler.calls)" "the compiler ran exactly once"
t_assert_eq "" "$(cat "${_SLC_DIR}/stderr.txt")" "a disabled cache says nothing about sccache"

t_case "SCCACHE_DISABLE=1 hands back the compiler's own failure, without a second run"
printf '3\n' > "${_SLC_DIR}/compiler.rc"
t_assert_eq "3" "$(_launch_env SCCACHE_DISABLE=1)"
rm -f "${_SLC_DIR}/compiler.rc"
t_assert_eq "1" "$(_calls compiler.calls)"

t_case "SCCACHE_DISABLE=1 still holds a compile slot: the governor guards memory, not the cache"
t_assert_eq "0" "$(_launch_env SCCACHE_DISABLE=1 KATAGLYPHIS_COMPILE_GOVERNOR=on KATAGLYPHIS_COMPILE_GOVERNOR_DIR="${_SLC_DIR}/slots")"
t_assert_eq "held" "$(cat "${_SLC_DIR}/compiler.slot" 2>/dev/null)" "the direct compile inherits the slot fd"

t_case "SCCACHE_DISABLE=0 keeps the cache"
t_assert_eq "0" "$(_launch_env SCCACHE_DISABLE=0 SCC_MODE=ok)"
t_assert_eq "1" "$(_calls sccache.calls)"
t_assert_eq "" "$(_calls compiler.calls)" "the compile went through sccache"

_uid_log="${_SLC_DIR}/tmp/sccache-$(id -u).log"
mkdir -p "${_SLC_DIR}/tmp" "${_SLC_DIR}/log-is-a-dir"

t_case "a log the server cannot open falls back to a per-user log, silently, and keeps the cache (CON187)"
t_assert_eq "0" "$(_launch_env TMPDIR="${_SLC_DIR}/tmp" SCCACHE_ERROR_LOG="${_SLC_DIR}/log-is-a-dir" SCC_MODE=logcheck)"
t_assert_eq "${_uid_log}" "$(_seen_log)" "sccache must get a log it can open"
t_assert_eq "1" "$(_calls sccache.calls)" "one compile, no retry"
t_assert_eq "" "$(_calls compiler.calls)" "no bypass, so the cache entry is kept"
t_assert_fails grep -q 'sccache-launcher:' "${_SLC_DIR}/stderr.txt"

t_case "a read-only log, the shipped root-owned one at uid 1001: falls back unless this uid may still write it (root)"
: > "${_SLC_DIR}/readonly.log"
chmod 0444 "${_SLC_DIR}/readonly.log"
_want="${_uid_log}"
if ( : >> "${_SLC_DIR}/readonly.log" ) 2>/dev/null; then _want="${_SLC_DIR}/readonly.log"; fi
t_assert_eq "0" "$(_launch_env TMPDIR="${_SLC_DIR}/tmp" SCCACHE_ERROR_LOG="${_SLC_DIR}/readonly.log" SCC_MODE=logcheck)"
t_assert_eq "${_want}" "$(_seen_log)"
t_assert_eq "" "$(_calls compiler.calls)"

t_case "a writable SCCACHE_ERROR_LOG is used as it is"
t_assert_eq "0" "$(_launch_env TMPDIR="${_SLC_DIR}/tmp" SCCACHE_ERROR_LOG="${_SLC_DIR}/kept.log" SCC_MODE=logcheck)"
t_assert_eq "${_SLC_DIR}/kept.log" "$(_seen_log)" "the image's /tmp/sccache.log stays where the build tooling reads it"

t_case "no SCCACHE_ERROR_LOG at all defaults to the per-user log"
t_assert_eq "0" "$(_launch_env -u SCCACHE_ERROR_LOG TMPDIR="${_SLC_DIR}/tmp" SCC_MODE=logcheck)"
t_assert_eq "${_uid_log}" "$(_seen_log)"

# Production runs it through the bash shebang (CMAKE_*_COMPILER_LAUNCHER), so both new paths also run under bash.
t_case "under bash, its production shell, SCCACHE_DISABLE=1 and the log fallback behave the same"
LAUNCH_SH=bash
t_assert_eq "0" "$(_launch_env SCCACHE_DISABLE=1 SCC_MODE=enoent)"
t_assert_eq "" "$(_calls sccache.calls)" "no sccache call under bash either"
t_assert_eq "1" "$(_calls compiler.calls)"
t_assert_eq "0" "$(_launch_env TMPDIR="${_SLC_DIR}/tmp" SCCACHE_ERROR_LOG="${_SLC_DIR}/log-is-a-dir" SCC_MODE=logcheck)"
t_assert_eq "${_uid_log}" "$(_seen_log)" "bash takes the per-user log too"
t_assert_eq "" "$(_calls compiler.calls)"
LAUNCH_SH='sh'

# <compiler name> <shell>: the EM_COMPILER_WRAPPER sccache saw when the launcher wrapped that compiler.
_wrapper_seen() {
  rm -f "${_SLC_DIR}/sccache.wrapper"
  cp "${_SLC_DIR}/compiler" "${_SLC_DIR}/$1"
  KATAGLYPHIS_COMPILE_GOVERNOR=off EM_COMPILER_WRAPPER=/opt/scripts/core/sccache-launcher.sh PATH="${_SLC_DIR}:${PATH}" \
    "$2" "${LAUNCH}" "${_SLC_DIR}/$1" -c foo.cc >/dev/null 2>&1 9>&-
  tail -n 1 "${_SLC_DIR}/sccache.wrapper"
}

t_case "in front of emcc or em++ the launcher clears EM_COMPILER_WRAPPER, so one object is cached once"
for _shell in sh bash; do
  for _em in em++ emcc em++.py; do
    t_assert_eq "" "$(_wrapper_seen "${_em}" "${_shell}")" "${_em} under ${_shell}: emcc's clang call does not reach sccache a second time"
  done
  t_assert_eq "/opt/scripts/core/sccache-launcher.sh" "$(_wrapper_seen clang++ "${_shell}")" "emcc's own clang call keeps the wrapper for the system libraries"
  t_assert_eq "/opt/scripts/core/sccache-launcher.sh" "$(_wrapper_seen em++-wrapper "${_shell}")" "only emcc's own entry points match"
done

t_case "no writable log anywhere: sccache runs without one instead of failing"
t_assert_eq "0" "$(_launch_env TMPDIR="${_SLC_DIR}/no-such-dir" SCCACHE_ERROR_LOG="${_SLC_DIR}/log-is-a-dir" SCC_MODE=logcheck)"
t_assert_eq "UNSET" "$(_seen_log)"
t_assert_eq "" "$(_calls compiler.calls)"

t_summary
