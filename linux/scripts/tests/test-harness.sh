#!/usr/bin/env bash
# Assert helpers for linux/scripts tests: source it, use t_case and t_assert_*, end with t_summary.
[ -n "${_TEST_HARNESS_SH_LOADED:-}" ] && return 0
_TEST_HARNESS_SH_LOADED=1

_T_RUN=0
_T_FAILED=0
_T_CASE=""

_T_WAIVED=0
_T_WAIVED_CASE=""
t_case() { _T_CASE="$1"; _T_WAIVED_CASE=""; }
# t_export_pins <KEY...>: export each versions.env value, as the build hands it to a subject that reads it with :?.
t_export_pins() {
  local key value core
  core="$(dirname "${BASH_SOURCE[0]}")/../01-core"
  for key in "$@"; do
    value="$(sed -n "s/^${key}=//p" "${core}/versions.env" "${core}/tool-pins.env" | head -n 1)"
    export "${key}=${value}"
  done
}

# A mistyped t_* counts as a failure; the handler runs in a separate environment, so it records on disk.
_T_UNKNOWN_MARK="${TMPDIR:-/tmp}/.t-harness-unknown.$$"
rm -f "${_T_UNKNOWN_MARK}" 2>/dev/null || true

command_not_found_handle() {
  # Only t_* names: suites legitimately probe for absent binaries.
  case "$1" in
    t_*)
      printf '%s\n' "$1" >> "${_T_UNKNOWN_MARK}"
      printf '  \033[0;31mFAIL\033[0m [%s] unknown assertion: %s\n' "${_T_CASE:-?}" "$1" >&2
      ;;
  esac
  return 127
}

# An empty `git -C` path acts on the cwd, the real checkout: docs/linux-cross-failures.md#a-push-leaves-the-repo-bare-corebare-and-coreworktree-do-not-make-sense
export _T_GUARD_MARK="${TMPDIR:-/tmp}/.t-harness-guard.$$"
rm -f "${_T_GUARD_MARK}" 2>/dev/null || true
# A shim on PATH, not a function: suites resolve git with `command -v` and their children run git too.
_t_git_shim() {
  local real dir
  real="$(type -P git 2>/dev/null)" && [ -n "${HOME:-}" ] || return 0
  case "${real}" in */t-git-shim/*) return 0 ;; esac
  dir="${XDG_CACHE_HOME:-${HOME}/.cache}/kataglyphis/t-git-shim/$(printf '%s' "${real}" | cksum | cut -d' ' -f1)"
  if [ ! -x "${dir}/git" ]; then
    mkdir -p "${dir}" || return 0
    cat > "${dir}/git.$$" <<SHIM || return 0
#!/usr/bin/env bash
i=1
while [ "\${i}" -le "\$#" ]; do
  case "\${!i}" in
    -C) i=\$((i + 1))
        if [ -z "\${!i:-}" ]; then
          [ -z "\${_T_GUARD_MARK:-}" ] || printf '%s\\n' "git \$*" >> "\${_T_GUARD_MARK}"
          printf 'refused git -C "" (it would run in %s): git %s\\n' "\${PWD}" "\$*" >&2
          exit 2
        fi ;;
    -c | --git-dir | --work-tree | --namespace) i=\$((i + 1)) ;;
    -*) ;;
    *) break ;;
  esac
  i=\$((i + 1))
done
exec '${real}' "\$@"
SHIM
    chmod +x "${dir}/git.$$" && mv -f "${dir}/git.$$" "${dir}/git" || return 0
  fi
  PATH="${dir}:${PATH}"
}
_t_git_shim

# Trees t_mktemp made, in a file because callers run it inside $(...).
_T_TMP_REGISTRY="${TMPDIR:-/tmp}/.t-harness-tmp.$$"

# Built with json.dumps, so a fixture never hand-quotes its JSON.
t_records_json() {
  python3 -c 'import json, sys
key, f1, f2, *vals = sys.argv[1:]
sys.stdout.write(json.dumps({key: [{f1: vals[i], f2: vals[i + 1]} for i in range(0, len(vals), 2)]}))' "$@"
}

# t_mktemp [mktemp args]: mktemp, with the result removed at the suite's exit.
t_mktemp() {
  local path
  path="$(mktemp "$@")" || return $?
  printf '%s\n' "${path}" >> "${_T_TMP_REGISTRY}"
  printf '%s\n' "${path}"
}

# t_suite_init [repo]: prints the suite's repo root (default: the checkout it sits in), then a private temp dir.
t_suite_init() {
  local suite_dir
  suite_dir="$(cd "$(dirname "${BASH_SOURCE[1]}")" && pwd)"
  printf '%s\n' "${1:-$(cd "${suite_dir}/../../.." && pwd)}"
  t_mktemp -d
}

# t_count_lines <file> [missing-text]: the file's line count, or missing-text (empty by default) when it is absent.
t_count_lines() { if [ -f "$1" ]; then wc -l < "$1" | tr -d ' '; else printf '%s\n' "${2:-}"; fi; }

# Keep allocation-failure fixtures from touching paths outside their disposable roots.
t_failed_temp_allocation() {
  case "$1" in
    failed) return 71 ;;
    missing) printf '%s' "$2" ;;
  esac
}

# t_private_tmpdir: points TMPDIR at one t_mktemp tree, so the code under test and its children cannot leave anything behind.
t_private_tmpdir() {
  TMPDIR="$(t_mktemp -d)" || return $?
  export TMPDIR
}

# Only the suite's own shell: a subshell's exit or t_summary must not remove trees the suite still uses.
_t_tmp_cleanup() {
  local path
  [ "${BASHPID}" = "$$" ] || return 0
  [ -f "${_T_TMP_REGISTRY}" ] || return 0
  while IFS= read -r path; do
    [ -z "${path}" ] || rm -rf -- "${path}"
  done < "${_T_TMP_REGISTRY}"
  rm -f -- "${_T_TMP_REGISTRY}"
}
trap _t_tmp_cleanup EXIT

# Subjects run `git config --global --add safe.directory`, which must never reach the host's ~/.gitconfig.
if [ -z "${GIT_CONFIG_GLOBAL:-}" ]; then
  # The directories the host trusts stay trusted, or git refuses a checkout that a container mounts from Windows.
  _t_safe_dirs="$(git config --global --get-regexp '^safe\.directory$' 2>/dev/null | sed 's/^[^ ]* /\tdirectory = /' || true)"
  GIT_CONFIG_GLOBAL="$(t_mktemp)" && export GIT_CONFIG_GLOBAL
  # The maintenance a commit starts in the background still writes .git while the fixture is read or removed.
  printf '[maintenance]\n\tauto = false\n[safe]\n%s\n' "${_t_safe_dirs}" > "${GIT_CONFIG_GLOBAL}"
fi

_t_fail() {
  if [ -n "${_T_WAIVED_CASE}" ]; then
    _T_RUN=$((_T_RUN - 1))
    _T_WAIVED=$((_T_WAIVED + 1))
    return 0
  fi
  _T_FAILED=$((_T_FAILED + 1))
  printf '  \033[0;31mFAIL\033[0m [%s] %s\n' "${_T_CASE:-?}" "$1" >&2
}

_t_pass() { :; }

# Only a Git Bash host may skip; on Linux, where CI runs, a missing prerequisite is a failure.
_t_may_skip() {
  case "$(uname -s)" in MINGW* | MSYS* | CYGWIN*) return 0 ;; esac
  return 1
}

# _t_host_verdict <label> <what> <command...>: 0 present; 1 Git Bash lacks it (SKIP printed); 2 a host that must have it lacks it.
_t_host_verdict() {
  local label="$1" what="$2"
  shift 2
  "$@" >/dev/null 2>&1 && return 0
  _t_may_skip || return 2
  printf '  SKIP [%s] this host lacks %s\n' "${label}" "${what}"
  return 1
}

# t_skip_unless <what> <command...>: Git Bash may skip a suite it cannot host (exit 77, listed by run-tests.sh); elsewhere it fails.
t_skip_unless() {
  local rc=0
  _t_host_verdict "$(basename "$0")" "$@" || rc=$?
  [ "${rc}" -ne 1 ] || exit 77
  [ "${rc}" -eq 2 ] || return 0
  printf '  \033[0;31mFAIL\033[0m [%s] prerequisite missing: %s\n' "$(basename "$0")" "$1" >&2
  exit 1
}

# t_skip_unless_chrome: node with a global WebSocket and a Chrome, as the CDP checks need; T_CHROME is that Chrome's path.
t_skip_unless_chrome() {
  local c
  t_skip_unless "node with a global WebSocket (22 and later)" node -e 'process.exit(typeof WebSocket === "function" ? 0 : 1)'
  T_CHROME=""
  for c in "${CHROME_EXECUTABLE:-}" chrome google-chrome chromium chromium-browser; do
    [ -n "${c}" ] && command -v "${c}" >/dev/null 2>&1 && { T_CHROME="$(command -v "${c}")"; break; }
  done
  t_skip_unless "Chrome (CHROME_EXECUTABLE, chrome, google-chrome or chromium)" test -n "${T_CHROME}"
}

# t_needs <what> <command...>, right after t_case: Git Bash waives that case's failures (SKIP, counted in t_summary); elsewhere it fails.
t_needs() {
  local rc=0
  _t_host_verdict "${_T_CASE:-?}" "$@" || rc=$?
  [ "${rc}" -ne 1 ] || _T_WAIVED_CASE="${_T_CASE}"
  [ "${rc}" -eq 2 ] || return 0
  _T_RUN=$((_T_RUN + 1))
  _t_fail "prerequisite missing: $1"
}

# _t_probe_file <test...>: one throwaway file a/ in a fresh dir, the test run with it as $1 and $2 = its dir.
_t_probe_file() {
  local d rc=1
  d="$(mktemp -d)" || return 1
  if : > "${d}/a" && "$@" "${d}/a" "${d}"; then rc=0; fi
  rm -r -f -- "${d}"
  return "${rc}"
}

# Real PNG bytes make image staging tests exercise an installable asset.
t_write_png() {
  python3 -c 'import struct, sys, zlib
def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
width, height = int(sys.argv[2]), int(sys.argv[3])
header = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
rows = (b"\x00" + b"\xff\x00\x00\xff" * width) * height
open(sys.argv[1], "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))' "$1" "$2" "$3"
}

# t_posix_symlinks: true when ln -s makes a link; Git Bash copies the file instead.
t_posix_symlinks() { _t_probe_file _t_links; }
_t_links() { if ln -s a "$2/b" 2>/dev/null && [ -L "$2/b" ]; then return 0; fi; return 1; }

# t_posix_modes: true when chmod sets the bits it is given; Git Bash derives them from the file's name and content.
t_posix_modes() { _t_probe_file _t_modes; }
_t_modes() { if chmod 711 "$1" && [ "$(stat -c %a "$1" 2>/dev/null)" = 711 ]; then return 0; fi; return 1; }

# t_listen_tcp: a 127.0.0.1 listener that ends on its own after 20 s; sets T_PORT and T_LISTENER, which a case kills.
t_listen_tcp() {
  T_PORT="$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')"
  python3 -c 'import socket,sys,time; s=socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(("127.0.0.1",int(sys.argv[1]))); s.listen(4); time.sleep(20)' "${T_PORT}" &
  # shellcheck disable=SC2034 # the suite that calls t_listen_tcp kills T_LISTENER
  T_LISTENER=$!
  local _try
  for _try in 1 2 3 4 5 6 7 8 9 10; do bash -c ': >"/dev/tcp/127.0.0.1/$1"' _ "${T_PORT}" 2>/dev/null && break; sleep 0.2; done
}

# t_posix_python: true when python3 is a POSIX one; Windows' python sees drive-letter paths, not the shell's /tmp or /dev/fd.
t_posix_python() { python3 -c 'import os, sys; sys.exit(os.sep != "/")'; }

# t_windows_git_path_stub <dir>: share WSL path transport fixtures across Git ownership suites.
t_windows_git_path_stub() {
  mkdir -p "$1" || return 1
  cat > "$1/wslpath" <<'SH'
#!/usr/bin/env bash
case "$1" in
  -w) [ "$#" -eq 2 ] || exit 2
      printf '%s\n' "${TEST_WIN_ROOT:?}" ;;
  -u) [ "$#" -eq 2 ] && [ "$2" = "${TEST_WIN_CONFIG:?}" ] || exit 2
      printf '%s\n' "${TEST_WSL_CONFIG:?}" ;;
  *) exit 2 ;;
esac
SH
  chmod +x "$1/wslpath"
}

# t_is_elf <file>: true when the file starts with the ELF magic; Git Bash's own binaries are PE.
t_is_elf() { if [ "$(head -c 4 "$1" 2>/dev/null | tail -c 3)" = ELF ]; then return 0; fi; return 1; }

# t_cc_builds_elf: cc links an ELF; asked of its output, since the CI image's cc is a wrapper script.
t_cc_builds_elf() {
  local d rc=1
  d="$(mktemp -d)" || return 1
  printf 'int main(void) { return 0; }\n' > "${d}/p.c"
  if cc -o "${d}/p" "${d}/p.c" >/dev/null 2>&1 && t_is_elf "${d}/p"; then rc=0; fi
  rm -rf "${d}"
  return "${rc}"
}

# t_zip <archive> <member>...: a zip of empty members, the wheel fixture the wheel gates read by name and member list.
t_zip() {
  mkdir -p "$(dirname "$1")"
  python3 - "$@" <<'PY'
import sys
import zipfile

with zipfile.ZipFile(sys.argv[1], "w") as z:
    for member in sys.argv[2:]:
        z.writestr(member, b"")
PY
}

# t_fake_elf <path> <e_machine>: a 64-byte ELF header, all any gate here reads of a binary.
t_fake_elf() {
  python3 -c 'import sys
m = int(sys.argv[2])
h = bytearray(64)
h[0:4] = b"\x7fELF"; h[4] = 2; h[5] = 1
h[16:18] = (2).to_bytes(2, "little")
h[18:20] = m.to_bytes(2, "little")
open(sys.argv[1], "wb").write(bytes(h))' "$1" "$2"
}

# t_fake_curl_args <bin-dir>: writes fake-curl-args.sh, which a curl stub sources with "$@" to set url, out, up, head, fmt, cfg and argv.
t_fake_curl_args() {
  mkdir -p "$1"
  cat > "$1/fake-curl-args.sh" <<'ARGS'
argv="$*" out="" up="" head=0 url="" cfg="" fmt=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    -o) out="$2"; shift 2 ;;
    -T) up="$2"; shift 2 ;;
    -w) fmt="$2"; shift 2 ;;
    -I) head=1; shift ;;
    -K) [ "$2" = - ] && cfg="$(cat)"; shift 2 ;;
    --connect-timeout|--retry|--retry-delay|--max-time|--speed-limit|--speed-time|--aws-sigv4|--proto|--proto-redir) shift 2 ;;
    -*) shift ;;
    *) url="$1"; shift ;;
  esac
done
ARGS
}

# t_fake_curl <bin-dir>: a curl serving FAKE_CURL_ROOT/<host/path> (FAKE_CURL_KEY=basename: /<file name>), logging each call; FAKE_CURL_FAIL_PREFIX URLs refuse the connection.
t_fake_curl() {
  t_fake_curl_args "$1"
  cat > "$1/curl" <<'STUB'
#!/usr/bin/env bash
source "${BASH_SOURCE[0]%/*}/fake-curl-args.sh" "$@"
root="${FAKE_CURL_ROOT:?FAKE_CURL_ROOT is not set}"
printf '%s\n' "${url}" >> "${root}/requested"
printf '%s|%s|%s\n' "${url}" "${argv}" "${cfg}" >> "${root}/calls"
if [ -n "${FAKE_CURL_FAIL_PREFIX:-}" ] && [ "${url#"${FAKE_CURL_FAIL_PREFIX}"}" != "${url}" ]; then exit 7; fi
key="${url%%[?#]*}"
case "${FAKE_CURL_KEY:-path}" in basename) key="${key##*/}" ;; *) key="${key#*://}" ;; esac
file="${root}/${key}"
if [ -n "${up}" ]; then mkdir -p "$(dirname "${file}")" && cp "${up}" "${file}"; exit; fi
[ -f "${file}" ] || exit 22
[ "${head}" = 1 ] && exit 0
cp "${file}" "${out}"
STUB
  chmod +x "$1/curl"
}

# t_fake_sccache <dir> <stats-json> [fail-with-s3]: an sccache stand-in in <dir>/bin that logs starts, stops and compiles to <dir>/calls.
t_fake_sccache() {
  mkdir -p "$1/bin"
  printf '%s' "$2" > "$1/stats.json"
  : > "$1/calls"
  {
    printf '#!/bin/bash\nDIR=%q\nFAIL_MODE=%q\n' "$1" "${3:-ok}"
    cat <<'STUB'
case "$1" in
  --version) echo "sccache 0.18.0" ;;
  --start-server)
    echo "start${SCCACHE_SERVER_UDS:+ uds=${SCCACHE_SERVER_UDS}} key=${AWS_ACCESS_KEY_ID:-none} chain=${SCCACHE_MULTILEVEL_CHAIN:-none}" >> "${DIR}/calls"
    if [ "${FAIL_MODE}" = fail-with-s3 ] && [ -n "${AWS_ACCESS_KEY_ID:-}" ]; then
      echo "sccache: error: Server startup failed: AccessDenied" >&2; exit 2
    fi ;;
  --stop-server) echo stop >> "${DIR}/calls" ;;
  --show-stats) if [ "${2:-}" = --stats-format ]; then cat "${DIR}/stats.json"; else echo "Compile requests executed       1"; fi ;;
  *) echo "compile $*" >> "${DIR}/calls" ;;
esac
STUB
  } > "$1/bin/sccache"
  chmod +x "$1/bin/sccache"
}

# t_fn_src <file> <function>: one top-level function's source; 1 when gone, so callers add `|| exit 1`.
t_fn_src() {
  local _src
  _src="$(awk -v fn="$2" '$0 == fn "() {" {p=1} p {print} p && /^}$/ {exit}' "$1")"
  [ -n "${_src}" ] || { echo "FAIL: $2 not found in $1" >&2; return 1; }
  printf '%s\n' "${_src}"
}

# t_write_exec_stub <path>: an executable that exits 0; its directory must exist.
t_write_exec_stub() {
  printf '#!/bin/sh\n' > "${1:?t_write_exec_stub: path required}" || return 1
  chmod +x "$1"
}

# t_stubbed_script <library> <fn> [args...]: a `bash -c` body calling one library function; env prefixes stay on the caller's line.
t_stubbed_script() {
  local _lib="${1:?t_stubbed_script: library path required}"
  shift
  local _args="" _a
  for _a in "$@"; do _args+=" $(printf '%q' "${_a}")"; done
  printf 'set -uo pipefail\nsource %q\n%s\n' "${_lib}" "${_args}"
}

# t_capture_stubbed <out-var> <rc-var> <log-var> <log-dir> <library> <env...> -- <fn...>.
t_capture_stubbed() {
  local -n _tcs_output="$1" _tcs_status="$2" _tcs_log="$3"
  local _tcs_directory="$4" _tcs_library="$5"
  shift 5
  local -a _tcs_environment=()
  while [ "$#" -gt 0 ] && [ "$1" != -- ]; do
    _tcs_environment+=("$1")
    shift
  done
  [ "$#" -gt 0 ] || { printf 't_capture_stubbed: missing -- delimiter\n' >&2; return 1; }
  shift
  _tcs_log="$(mktemp "${_tcs_directory}/log.XXXXXX")" || return 1
  STUB_LOG="${_tcs_log}" t_capture_command _tcs_output _tcs_status env "${_tcs_environment[@]}" \
    bash -c "$(t_stubbed_script "${_tcs_library}" "$@")"
}

# t_rt_sandbox: a dir holding the runtime smoke minus its main() call (rt.sh), beside every sibling it sources.
t_rt_sandbox() {
  local _d; _d="$(mktemp -d)"
  cp "${_T_SCRIPTS}/06-packaging"/*.sh "${_T_SCRIPTS}/06-packaging"/*.py "${_d}/"
  sed '$d' "${_T_SCRIPTS}/06-packaging/smoke-runtime-image.sh" > "${_d}/rt.sh"
  printf '%s' "${_d}"
}

# t_rt_call <sandbox> <code>: the code's output after sourcing the sandboxed smoke quietly.
t_rt_call() { bash -c "source '$1/rt.sh' >/dev/null 2>&1"$'\n'"$2" 2>&1; }

# t_rt_recorded <sandbox> <probe text> <call...>: the call's output with _rt_run printing the recorded probe, then FAILURES=<n>.
t_rt_recorded() {
  local _sb="$1" _probe="$2"; shift 2
  PROBE="${_probe}" bash -c "source '${_sb}/rt.sh' >/dev/null 2>&1
_rt_run() { printf '%s\n' \"\${PROBE}\"; }
$*; echo \"FAILURES=\${FAILURES}\"" 2>&1
}

# t_stage_build_args <repo root> <arch>: "ARGS=<n>", then each build arg an orchestrator hands a stage, one per line.
t_stage_build_args() {
  bash -c 'REPO_ROOT="$1"; source "$1/linux/scripts/lib-orchestrator.sh" >/dev/null 2>&1
    declare -a a=(); append_common_build_args a "$2"; echo "ARGS=${#a[@]}"
    printf "%s\n" "${a[@]}"' _ "$1" "$2"
}

# t_gate_tree <module>...: a throwaway root for gates rooted at __file__; see docs/code-quality-tooling.md#the-mutation-gate-mutations
_T_SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
t_gate_tree() {
  local root m; root="$(mktemp -d)"
  for m in "$@"; do
    install -D -m 0644 "${_T_SCRIPTS}/${m}" "${root}/linux/scripts/${m}"
  done
  printf '%s' "${root}"
}

# t_git_commit <dir>: commit everything quietly, with a per-command identity independent of the runner's config.
t_git_commit() {
  : "${1:?t_git_commit needs a repo path}"
  git -C "$1" add -A >/dev/null 2>&1
  git -C "$1" -c user.email=t@t -c user.name=t commit -qm fixture >/dev/null 2>&1
}

# t_pr_checkout <path>: prints a git checkout whose origin/develop lacks its one commit, which adds the path.
t_pr_checkout() {
  local d
  d="$(t_mktemp -d)" || return 1
  git -C "${d}" init -q
  printf 'a\n' > "${d}/README.md"; t_git_commit "${d}"
  git -C "${d}" update-ref refs/remotes/origin/develop HEAD
  mkdir -p "$(dirname "${d}/$1")"; printf 'x\n' > "${d}/$1"; t_git_commit "${d}"
  printf '%s' "${d}"
}

# t_consumer_fixture <parent-dir> <plant-fn> <shape> [vendored]: prints a consumer git checkout; vendored adds a gitlink.

# <plant-fn> gets `<dir> <shape>`, then shape `vendored` for the nested one; see docs/code-quality-tooling.md#the-mutation-gate-mutations
T_VENDORED=third_party/ANTfrastructure
t_consumer_fixture() {
  local parent="$1" plant="$2" shape="$3" vendored="${4:-}" d
  d="$(mktemp -d "${parent}/consumer.XXXXXX")"
  git -C "${d}" init -q
  "${plant}" "${d}" "${shape}"
  if [ "${vendored}" = vendored ]; then
    mkdir -p "${d}/${T_VENDORED}"
    git -C "${d}/${T_VENDORED}" init -q
    "${plant}" "${d}/${T_VENDORED}" vendored
    t_git_commit "${d}/${T_VENDORED}"
  fi
  t_git_commit "${d}"
  printf '%s' "${d}"
}

# t_out <command...> — combined stdout+stderr, to assert on messages
t_out() { "$@" 2>&1; }
# t_rc <command...> — the exit code as text, for t_assert_eq
t_rc()  { "$@" >/dev/null 2>&1; echo $?; }
# t_wait_file <file> [tries] — waits 0.1 s a try (default 100) for a non-empty file; rc 1 if it never came
t_wait_file() { local _i; for _i in $(seq 1 "${2:-100}"); do [ -s "$1" ] && return 0; sleep 0.1; done; return 1; }
# t_pid_state <pid> — "alive" or "dead", for asserting that a test left no process behind
t_pid_state() { if kill -0 "${1:-0}" 2>/dev/null; then echo alive; else echo dead; fi; }

# Reap fixture children so a suite cannot leave a server or worker running.
t_stop_children() {
  local pid
  for pid in "$@"; do
    [ -n "$pid" ] || continue
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
  done
}

# t_kill_recorded_groups <file>...: SIGKILL the process group each non-empty file names; a dead group is a no-op.
t_kill_recorded_groups() {
  local f
  for f in "$@"; do [ ! -s "${f}" ] || kill -KILL -- "-$(cat "${f}")" 2>/dev/null || true; done
}
# t_kill_sessions <sid>...: SIGKILL every process group left in each session, never the caller's own; a runner that fails to reap cannot orphan a group.
t_kill_sessions() {
  local own sid groups group tries
  own="$(ps -o sid= -p "$$" | tr -d ' ')"
  for sid in "$@"; do
    [ -n "${sid}" ] && [ "${sid}" != "${own}" ] || continue
    # A group not yet killed can still fork a new one, so scan until the session is empty.
    tries=5
    while [ "${tries}" -gt 0 ]; do
      tries=$((tries - 1))
      groups="$(ps -eo sid=,pgid= | awk -v s="${sid}" '$1 == s {print $2}' | sort -u)"
      [ -n "${groups}" ] || break
      for group in ${groups}; do kill -KILL -- "-${group}" 2>/dev/null || true; done
      sleep 0.05
    done
  done
  return 0
}
# t_logged <file> <command...>: run it with its output in <file>, which a subshell (t_assert_rc's) cannot lose.
t_logged() { local file="$1"; shift; "$@" > "${file}" 2>&1; }

# t_json <file> <python expression over m, the parsed file>: that value, a tuple printed space-separated.
t_json() { "${PREFLIGHT_PYTHON:-python3}" -I -c "import json, sys; m = json.load(open(sys.argv[1])); v = ($2); print(*v) if isinstance(v, tuple) else print(v)" "$1" 2>&1; }

# t_assert_eq <expected> <actual> [message]
t_assert_eq() {
  _T_RUN=$((_T_RUN + 1))
  if [ "$1" = "$2" ]; then _t_pass; else
    _t_fail "${3:-values differ}: expected '$1', got '$2'"
  fi
}

# t_assert_contains <haystack> <needle> [message]
t_assert_contains() {
  _T_RUN=$((_T_RUN + 1))
  case "$1" in *"$2"*) _t_pass ;; *) _t_fail "${3:-missing substring}: '$2' not in '$1'" ;; esac
}

# t_assert_contains_any <haystack> <message> <needle>...: any one needle, for evidence whose wording depends on a race.
t_assert_contains_any() {
  local haystack="$1" message="$2"; shift 2
  _T_RUN=$((_T_RUN + 1))
  local needle
  for needle in "$@"; do
    case "${haystack}" in *"${needle}"*) _t_pass; return ;; esac
  done
  _t_fail "${message}: none of '$*' in '${haystack}'"
}

# A message passed to t_assert_ok/t_assert_fails makes `test` exit 2, which would otherwise pass vacuously.
_t_usage_error() {
  [ "$2" = "2" ] || return 1
  case "$1" in test|'[') return 0 ;; *) return 1 ;; esac
}

# _t_assert_run <name> <want: 0 or 1> <verdict> <command...>: the runner behind t_assert_ok and t_assert_fails.
_t_assert_run() {
  local name="$1" want="$2" verdict="$3"; shift 3
  local _rc=0
  _T_RUN=$((_T_RUN + 1))
  "$@" >/dev/null 2>&1 || _rc=$?
  if _t_usage_error "$1" "${_rc}"; then
    _t_fail "malformed test expression: $* -- ${name} takes a COMMAND and no message, so the message became an ARGUMENT and this verdict is about the wrong thing"
  elif { [ "${want}" = "0" ] && [ "${_rc}" -eq 0 ]; } \
    || { [ "${want}" != "0" ] && [ "${_rc}" -ne 0 ]; }; then
    _t_pass
  else
    _t_fail "expected ${verdict}: $*"
  fi
}

# t_assert_ok <command...>  — command must succeed
t_assert_ok()    { _t_assert_run t_assert_ok 0 success "$@"; }

# t_assert_fails <command...>  — command must fail
t_assert_fails() { _t_assert_run t_assert_fails 1 failure "$@"; }

# t_assert_rc <rc> <command...>: exactly that exit code, for a gate whose 1 (finding) and 2 (usage) differ; a miss prints its output.
t_assert_rc() {
  local want="$1" rc=0 out
  shift
  _T_RUN=$((_T_RUN + 1))
  out="$("$@" 2>&1)" || rc=$?
  if [ "${rc}" = "${want}" ]; then _t_pass; else _t_fail "expected rc ${want}, got ${rc}: $*
$(printf '%s
' "${out}" | tail -n 20)"; fi
}

# t_assert_container_only <script>...: on a host each stops at lib/container-guard.sh, before its work.
t_assert_container_only() {
  local _tco_script _tco_out _tco_rc
  for _tco_script in "$@"; do
    _T_RUN=$((_T_RUN + 1))
    # Without the call it is not started: it would do its work here.
    grep -qx 'require_container_run' "${_tco_script}" || { _t_fail "${_tco_script} does not call require_container_run"; continue; }
    _tco_rc=0
    _tco_out="$(env -u KATAGLYPHIS_IN_CONTAINER bash "${_tco_script}" 2>&1 < /dev/null)" || _tco_rc=$?
    case "${_tco_rc} ${_tco_out##*$'\n'}" in
      "2 error: ${_tco_script##*/} runs in the CI image only: "*) _t_pass ;;
      *) _t_fail "${_tco_script} passes the guard's line on a host (exit ${_tco_rc}): ${_tco_out}" ;;
    esac
  done
}

# t_assert_grep <file> <ERE>, t_assert_no_grep <file> <ERE>: the file holds a matching line, or none; a miss prints the file.
t_assert_grep()    { _t_assert_file_grep 0 "$@"; }
t_assert_no_grep() { _t_assert_file_grep 1 "$@"; }
_t_assert_file_grep() {
  local want="$1" file="$2" pattern="$3" rc=0
  _T_RUN=$((_T_RUN + 1))
  grep -qE -e "${pattern}" -- "${file}" 2>/dev/null || rc=$?
  if [ "${rc}" -gt 1 ]; then
    _t_fail "cannot read ${file} for /${pattern}/"
  elif [ "${rc}" = "${want}" ]; then
    _t_pass
  else
    _t_fail "$([ "${want}" = 0 ] && echo no || echo unexpected) /${pattern}/ in ${file}:
$(cat -- "${file}" 2>/dev/null)"
  fi
}

# t_node_cases LABEL "NAMES" SUITE ARGS...: SUITE's cases through node-cases.mjs; a case passes on its own "ok NAME" line only.
t_node_cases() {
  local label="$1" names="$2" out name
  shift 2
  out="$(node "$(dirname "${BASH_SOURCE[0]}")/node-cases.mjs" "$@" "${names}" 2>&1)"
  for name in ${names}; do
    t_case "${label}: ${name}"
    t_assert_contains $'\n'"${out}"$'\n' $'\n'"ok ${name}"$'\n'
  done
}

t_summary() {
  local _unknown=0
  # A suite's own EXIT trap replaces the harness's, so the summary cleans up too.
  _t_tmp_cleanup
  if [ -s "${_T_UNKNOWN_MARK:-/nonexistent}" ]; then
    _unknown="$(wc -l < "${_T_UNKNOWN_MARK}" | tr -d ' ')"
    _T_FAILED=$((_T_FAILED + _unknown))
    printf '  %s unknown command(s)/assertion(s) — a typo is NOT coverage\n' "${_unknown}" >&2
    rm -f "${_T_UNKNOWN_MARK}" 2>/dev/null || true
  fi
  if [ -s "${_T_GUARD_MARK:-/nonexistent}" ]; then
    _T_FAILED=$((_T_FAILED + $(wc -l < "${_T_GUARD_MARK}" | tr -d ' ')))
    printf '  git -C "" refused; a fixture path came back empty\n' >&2
    rm -f "${_T_GUARD_MARK}" 2>/dev/null || true
  fi
  if [ "${_T_FAILED}" -gt 0 ]; then
    printf '  %d/%d assertion(s) FAILED\n' "${_T_FAILED}" "${_T_RUN}" >&2
    exit 1
  fi
  # Zero assertions is a failure: a gutted suite must not read as green.
  if [ "${_T_RUN}" -eq 0 ]; then
    printf '  SUITE RAN ZERO ASSERTIONS — treating as failure\n' >&2
    exit 1
  fi
  [ "${_T_WAIVED}" -eq 0 ] || printf '  %d failed assertion(s) waived: their cases name what this host lacks\n' "${_T_WAIVED}"
  printf '  %d assertion(s) passed\n' "${_T_RUN}"
  exit 0
}

# t_shadow_path <name...>: a dir linking every tool the caller's PATH offers except those names, first entry winning.
t_shadow_path() {
  local shadow dir file name
  local -a dirs
  shadow="$(t_mktemp -d)" || return 1
  IFS=: read -r -a dirs <<< "${PATH}"
  for dir in "${dirs[@]}"; do
    [ -d "${dir}" ] || continue
    for file in "${dir}"/*; do
      name="${file##*/}"
      if _t_listed "${name}" "$@" || [ ! -x "${file}" ] || [ -e "${shadow}/${name}" ]; then continue; fi
      ln -s "${file}" "${shadow}/${name}"
    done
  done
  printf '%s\n' "${shadow}"
}

# _t_listed <word> <list...>: true when the word is one of the list's entries, under any IFS.
_t_listed() {
  local want="$1" have
  shift
  for have in "$@"; do
    if [ "${have}" = "${want}" ]; then return 0; fi
  done
  return 1
}

# t_sections _section_<name>... -- "$@": calls them in order, or only those `-k <name>` picks; a pick naming no section fails, so a stale recipe cannot pass on nothing.
t_sections() {
  local -a names=() picks=()
  local name
  while [ "$#" -gt 0 ] && [ "$1" != -- ]; do names+=("$1"); shift; done
  [ "$#" -eq 0 ] || shift
  while [ "$#" -gt 0 ]; do
    if [ "$1" != -k ] || [ "$#" -lt 2 ]; then
      _T_RUN=$((_T_RUN + 1)); _t_fail "t_sections: expected -k <section>, got: $*"
      return 1
    fi
    picks+=("$2")
    shift 2
  done
  for name in "${picks[@]}"; do
    if ! _t_listed "_section_${name}" "${names[@]}"; then
      _T_RUN=$((_T_RUN + 1)); _t_fail "t_sections: no section named ${name}"
      return 1
    fi
  done
  for name in "${names[@]}"; do
    if [ "${#picks[@]}" -eq 0 ] || _t_listed "${name#_section_}" "${picks[@]}"; then "${name}"; fi
  done
}

# t_gate_probe <module.py> <<'PY' … PY: stdout with the shipped gate bound to `g`; see docs/code-quality-tooling.md#code-to-docs-pointers-doc-links
t_gate_probe() {
  local _mod="$1"
  {
    printf 'import importlib.util, pathlib, tempfile\n'
    printf 'spec = importlib.util.spec_from_file_location("g", "%s")\n' "${_mod}"
    printf 'g = importlib.util.module_from_spec(spec); spec.loader.exec_module(g)\n'
    cat
  } | "${PREFLIGHT_PYTHON:-python3}" -
}

# Override one optional command lookup while retaining the host's other command behavior.
t_command_available_override() {
  local target="$1" available="$2"; shift 2
  if [ "$1" = -v ] && [ "${2:-}" = "${target}" ]; then
    [ "${available}" = 1 ] && return 0
    return 1
  fi
  builtin command "$@"
}

# Load production functions without executing an entry script's host or container actions.
t_source_functions() {
  local source_file="$1" function_name function_source
  shift
  for function_name in "$@"; do
    function_source="$(t_fn_src "${source_file}" "${function_name}")" || return $?
    eval "${function_source}" || return $?
  done
}

t_python_ci_fixture() {
  local fixture_root="$1" fixture_scripts="$2" relative
  shift 2
  export WS="${fixture_root}/ws"
  export TREE="${fixture_root}/tree"
  export CALLS="${fixture_root}/calls"
  export OUT="${fixture_root}/out"
  export BIN="${fixture_root}/bin"
  mkdir -p "${WS}" "${BIN}" "${TREE}/02-toolchain/python" || return 1
  for relative in 01-core/python_uv.sh 01-core/logging.sh "$@"; do
    mkdir -p "${TREE}/$(dirname "${relative}")" || return 1
    cp "${fixture_scripts}/${relative}" "${TREE}/${relative}" || return 1
  done
  cat > "${TREE}/02-toolchain/python/ci-common.sh" <<'CI_COMMON'
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/../../01-core" && pwd)/python_uv.sh"
detect_workspace() { export WORKSPACE_ROOT="${FIXTURE_WS}"; }
CI_COMMON
}

# Baseline source snapshots may lack the helpers a current worker needs.
t_emit_optional_functions() {
  local name
  for name in "$@"; do
    if declare -F "${name}" >/dev/null; then declare -f "${name}"; fi
  done
}

# Optional receipts retain exact fixture fields without conflating shell whitespace with data.
t_record_fixture_receipt() {
  local receipt="$1"
  shift
  [ -n "${receipt}" ] || return 0
  printf '%q ' "$@" >> "${receipt}"
  printf '\n' >> "${receipt}"
}

# Fixture workers receive the harness before their scenario argv, with streams and status left to the caller.
t_run_fixture_worker() {
  local worker="$1"
  shift
  bash "${worker}" "${BASH_SOURCE[0]}" "$@"
}

# t_run_clean <script> <env-array> [args...]: the script in a cleared environment with the array's VAR=value pairs; OUT and RC hold its output and status.
t_run_clean() {
  local script="$1"
  local -n _trc_pairs="$2"
  shift 2
  RC=0
  # shellcheck disable=SC2034 # RC and OUT are read by the caller
  OUT="$(env -i "${_trc_pairs[@]}" bash "${script}" "$@" 2>&1)" || RC=$?
}

# Captured failures stay observable as data for the caller's assertions.
t_capture_command() {
  local -n _tcc_output="$1" _tcc_status="$2"
  shift 2
  _tcc_status=0
  _tcc_output="$("$@" 2>&1)" || _tcc_status=$?
  return 0
}
