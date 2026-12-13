#!/usr/bin/env bash
# sccache fails on a compiler it cannot identify, so check each compiles through sccache; PROBE_STRICT=1 exits 1.
set -uo pipefail

STRICT="${PROBE_STRICT:-0}"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

pass=0; fail=0; nocache=0

say()  { printf '[probe-sccache] %s\n' "$*"; }
ok()   { printf '  \033[0;32mOK\033[0m      %s\n' "$*"; }
bad()  { printf '  \033[0;31mFAIL\033[0m    %s\n' "$*"; }
meh()  { printf '  \033[0;33mNOCACHE\033[0m %s\n' "$*"; }

command -v sccache >/dev/null 2>&1 || { say "sccache not found — nothing to probe"; exit 0; }
say "sccache: $(sccache --version 2>/dev/null || echo unknown)"

_probe_core="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../01-core"
[ -f "${_probe_core}/compiler-cache-utils.sh" ] || _probe_core=/opt/scripts/core
# shellcheck source=linux/scripts/01-core/compiler-cache-utils.sh
source "${_probe_core}/compiler-cache-utils.sh" || exit 1

export SCCACHE_IDLE_TIMEOUT="${SCCACHE_IDLE_TIMEOUT:-0}"
# The server's log goes in the user's state directory: a fixed /tmp name lets another uid pre-create it. No such directory, no named log.
if [ -z "${SCCACHE_ERROR_LOG:-}" ]; then
  if [ -n "${XDG_STATE_HOME:-}" ] || [ -n "${HOME:-}" ]; then
    _probe_state="${XDG_STATE_HOME:-${HOME}/.local/state}/kataglyphis"
    if mkdir -p "${_probe_state}" 2>/dev/null && [ -w "${_probe_state}" ]; then
      export SCCACHE_ERROR_LOG="${_probe_state}/sccache-probe.log"
    fi
  fi
fi
# The S3 secret's file (a RUN's mount or the host's file) starts the server as the build does; without the helpers the probe stays direct.
_probe_start=direct
if [ -f "${_probe_core}/sccache-s3-level.sh" ] && [ -f "${_probe_core}/sccache-server-address.sh" ]; then
  # shellcheck source=linux/scripts/01-core/sccache-server-address.sh
  source "${_probe_core}/sccache-server-address.sh" || exit 1
  # shellcheck source=linux/scripts/01-core/sccache-s3-level.sh
  source "${_probe_core}/sccache-s3-level.sh" || exit 1
  if [ -e "$(_sccache_s3_secret_file)" ]; then
    sccache_configure_server_address || exit 1
    _probe_start=hook
  fi
fi
if ! compiler_cache_sccache_ready "${_probe_start}"; then
  say "sccache server does not answer — this alone would break every compile"
  exit 1
fi

cat > "${WORK}/probe.c" <<'EOF'
#include <stdio.h>
int probe_main(void) { return 0; }
EOF

# Hit rates, durations and subtotals can decrease while actual cache activity increases.
_writes() {
  sccache --show-stats 2>/dev/null \
    | awk -F'[[:space:]][[:space:]]+' '/^([Cc]ache writes?|Cache hits|Compile requests executed)[[:space:]][[:space:]]+[0-9]+[[:space:]]*$/ {gsub(/[^0-9]/,"",$2); s+=$2} END{print s+0}'
}

probe_one() {
  local cc="$1"; shift
  local extra=("$@")
  local before after out rc

  before="$(_writes)"
  out="$(sccache "${cc}" "${extra[@]}" -c "${WORK}/probe.c" -o "${WORK}/probe-$$.o" 2>&1)"
  rc=$?
  rm -f "${WORK}/probe-$$.o"

  if [ "${rc}" -ne 0 ]; then
    bad "${cc} ${extra[*]}"
    printf '          %s\n' "$(printf '%s' "${out}" | head -3 | tr '\n' ' ')"
    fail=$((fail + 1))
    return 1
  fi

  after="$(_writes)"
  if [ "${after}" -gt "${before}" ]; then
    ok "${cc} ${extra[*]}"
    pass=$((pass + 1))
  else
    # Compiles fine but sccache recorded nothing: the silent failure mode.
    meh "${cc} ${extra[*]} — compiled, but sccache recorded no cache activity"
    nocache=$((nocache + 1))
  fi
  return 0
}

# The RUN form's S3 verdict; PROBE_STRICT=1 fails unless it starts with ok.
_probe_s3_gate() {
  local verdict
  if [ "${_probe_start}" != hook ]; then
    say "S3 level: not configured, disk only (the standard has both levels: docs/sccache-standard.md)"
    return 0
  fi
  verdict="$(_sccache_s3_verdict)"
  say "S3 level: ${verdict}"
  if [ "${STRICT}" = "1" ] && [ "${verdict%% *}" != ok ]; then
    say "the S3 level did not serve these compiles and PROBE_STRICT=1 — do not launch a full rebuild on this"
    exit 1
  fi
  return 0
}

# Compilers to probe
declare -a CCS=()
if [ "$#" -gt 0 ]; then
  CCS=("$@")
else
  for c in gcc g++ clang clang++ \
           aarch64-linux-gnu-gcc aarch64-linux-gnu-g++ \
           riscv64-linux-gnu-gcc riscv64-linux-gnu-g++; do
    command -v "${c}" >/dev/null 2>&1 && CCS+=("${c}")
  done
  # Generated wrapper scripts, if this image has them staged.
  for w in /usr/local/bin/cross-gcc.sh /tmp/cross-wrappers/*gcc*; do
    [ -x "${w}" ] && CCS+=("${w}")
  done
fi

[ "${#CCS[@]}" -gt 0 ] || { say "no compilers found to probe"; _probe_s3_gate; exit 0; }

say "probing ${#CCS[@]} compiler(s)"
for cc in "${CCS[@]}"; do
  probe_one "${cc}"
done

# The -B shape hits mozilla/sccache#1102; this chain's -B dirs live under /opt, not /usr/local.
for bdir in /opt/gcc-*/bin /usr/local/llvm-target/bin /usr/local/gcc-*/bin; do
  if [ -d "${bdir}" ] && command -v gcc >/dev/null 2>&1; then
    say "probing the -B shape (mozilla/sccache#1102): ${bdir}"
    probe_one gcc "-B${bdir}"
  fi
done

# "Compile requests executed" also counts a miss: this names what sccache saw, not what it stored; the S3 verdict below is the storage proof.
say "result: ${pass} compiled through sccache, ${nocache} not seen by sccache, ${fail} failed"
sccache --show-stats 2>/dev/null | grep -E '^(Compile requests|Cache hits|Cache misses|Non-cacheable|Unsupported|Errors)' || true
_probe_s3_gate

if [ "${fail}" -gt 0 ] && [ "${STRICT}" = "1" ]; then
  say "FAILURES present and PROBE_STRICT=1 — do not launch a full rebuild on this"
  exit 1
fi
if [ "${nocache}" -gt 0 ] && [ "${STRICT}" = "1" ]; then
  say "compilers that cache NOTHING are a silent slowdown, not an error — review before launching"
fi
exit 0
