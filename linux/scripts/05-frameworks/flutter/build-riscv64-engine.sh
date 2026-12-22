#!/usr/bin/env bash
# Builds the riscv64 Flutter engine from one pinned Flutter main commit and stores it beside what Google hosts for that commit (CON70).
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=riscv64-engine-lib.sh
. "${HERE}/riscv64-engine-lib.sh"

RE_PARALLELISM_SH="${RE_PARALLELISM_SH:-/opt/scripts/core/parallelism.sh}"
RE_CORE_DIR="${RE_CORE_DIR:-/opt/scripts/core}"

main() {
  local commit="" work="" sdk="/opt/flutter" storage="/opt/flutter-engine" lock="${HERE}/riscv64-engine.lock" jobs="" version engine
  re_parse_options --commit:commit --work:work --sdk:sdk --storage:storage --lock:lock --jobs:jobs -- "$@"
  re_valid_commit "${commit}" || re_die "--commit must be a full 40-hex commit"
  [ "$(re_lock_value "${lock}" commit)" = "${commit}" ] || re_die "${lock} is not for ${commit}; print a new one with relock-riscv64-engine.sh"
  version="$(re_lock_value "${lock}" version)"
  [ -n "${work}" ] || re_die "--work is required"
  mkdir -p "${work}"
  work="$(cd "${work}" && pwd)"
  if [ -z "${jobs}" ]; then
    [ -r "${RE_PARALLELISM_SH}" ] || re_die "no parallelism helper at ${RE_PARALLELISM_SH}"
    # shellcheck source=/dev/null
    . "${RE_PARALLELISM_SH}"
    jobs="$(compute_cpp_heavy_jobs 2>/dev/null)" || jobs=""
    if [ -z "${jobs}" ]; then
      re_log "host memory unknown; using every core"
      jobs="$(nproc)"
    fi
  fi
  local root="${work}/flutter"
  re_checkout "${commit}" "${root}"
  engine="$(re_engine_hash "${root}")"
  # Before the long build, so a stale lock costs seconds.
  . "${RE_CORE_DIR}/downloads.sh"
  re_publish_hosted "${root}" "${lock}" "${storage}"
  re_depot_tools "${root}" "${work}"
  re_gclient_sync "${root}" "${jobs}"
  # The resolver decides the compile cache; its exports must reach gn and ninja, so the helpers load in this shell.
  . "${RE_CORE_DIR}/common.sh"
  . "${RE_CORE_DIR}/compiler-cache.sh"
  local cached=0
  if re_compile_cache "${root}"; then cached=1; fi
  # Debug carries the tool's artifacts and the patched SDK; profile and release add their GTK embedder.
  re_build "${root}" linux_debug_riscv64 debug --no-lto "${jobs}" "${cached}"
  re_build "${root}" linux_profile_riscv64 profile --thin-lto "${jobs}" "${cached}"
  re_build "${root}" linux_release_riscv64 release --thin-lto "${jobs}" "${cached}"
  if [ "${cached}" = 1 ]; then
    dump_compiler_cache_stats
  fi
  re_publish "${root}" "${storage}/flutter_infra_release/flutter/${engine}"
  re_install "${root}" "${sdk}" "${version}"
  re_log "Flutter ${version} (${commit}) staged: SDK ${sdk}, engine ${engine} in ${storage}"
}

main "$@"
