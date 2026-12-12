#!/usr/bin/env bash
# Builds the riscv64 Flutter engine, Dart SDK and tool archives from one pinned Flutter main commit (CON70).
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=riscv64-engine-lib.sh
. "${HERE}/riscv64-engine-lib.sh"

RE_PARALLELISM_SH="${RE_PARALLELISM_SH:-/opt/scripts/core/parallelism.sh}"
RE_CORE_DIR="${RE_CORE_DIR:-/opt/scripts/core}"

main() {
  local commit="" work="" sdk="/opt/flutter" engine_dir="/opt/flutter-engine" profile="/etc/profile.d" jobs=""
  re_parse_options --commit:commit --work:work --sdk:sdk --engine-dir:engine_dir --profile-dir:profile --jobs:jobs -- "$@"
  re_valid_commit "${commit}" || re_die "--commit must be a full 40-hex commit"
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
  re_depot_tools "${root}" "${work}"
  re_gclient_sync "${root}" "${jobs}"
  # The resolver decides the compile cache; its exports must reach gn and ninja, so the helpers load in this shell.
  . "${RE_CORE_DIR}/common.sh"
  . "${RE_CORE_DIR}/compiler-cache.sh"
  local cached=0
  if re_compile_cache "${root}"; then cached=1; fi
  # Debug carries the tool's artifacts, the web SDK and the patched SDK; profile and release add their GTK embedder.
  re_build "${root}" linux_debug_riscv64 debug --no-lto "${jobs}" "${cached}"
  re_build "${root}" linux_profile_riscv64 profile --thin-lto "${jobs}" "${cached}"
  re_build "${root}" linux_release_riscv64 release --thin-lto "${jobs}" "${cached}"
  if [ "${cached}" = 1 ]; then
    dump_compiler_cache_stats
  fi
  re_publish "${root}" "${engine_dir}/flutter_infra_release/flutter/${commit}"
  re_install "${root}" "${sdk}" "${profile}" "${commit}"
  re_log "engine ${commit} staged: SDK ${sdk}, store ${engine_dir}"
}

main "$@"
