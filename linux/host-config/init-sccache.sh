#!/usr/bin/env bash
# Sets up a Linux host's sccache in one run: the pinned binary, SCCACHE_DIR, the S3 key, then the probe (docs/sccache-standard.md#set-up-a-linux-host).
# The secret is never an argument: set-sccache-s3-level.sh reads it from the terminal without echo.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROBE="${HERE}/../scripts/02-toolchain/probe-sccache.sh"
# The file the S3 level reads: KATAGLYPHIS_SCCACHE_S3_FILE, else the user's config.
KEY_FILE="${KATAGLYPHIS_SCCACHE_S3_FILE:-${XDG_CONFIG_HOME:-${HOME:-/root}/.config}/kataglyphis/sccache-s3.env}"
# shellcheck source=linux/scripts/01-core/logging.sh
source "${HERE}/../scripts/01-core/logging.sh"

usage() {
  cat >&2 <<'USAGE'
usage: init-sccache.sh [--endpoint URL --access-key-id ID] [--dry-run]
  --endpoint, --access-key-id   needed only while no key file is stored; the secret is asked for without echo
  --dry-run                     prints the plan and changes nothing
USAGE
}

endpoint="" key_id="" dry_run=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    --endpoint)      [ "$#" -ge 2 ] || { usage; exit 2; }; endpoint="$2"; shift ;;
    --access-key-id) [ "$#" -ge 2 ] || { usage; exit 2; }; key_id="$2"; shift ;;
    --dry-run)       dry_run=1 ;;
    -h|--help)       usage; exit 0 ;;
    *)               warn "unknown argument $1"; usage; exit 2 ;;
  esac
  shift
done

# Refused before anything changes: a first run needs the endpoint and the key ID.
if [ ! -f "${KEY_FILE}" ] && [ "${dry_run}" = 0 ] && { [ -z "${endpoint}" ] || [ -z "${key_id}" ]; }; then
  warn "no key file at ${KEY_FILE}: pass --endpoint URL and --access-key-id ID"
  usage
  exit 2
fi

# 1. The pinned binary; the installer reports "already at" when it is there.
if [ "${dry_run}" = 1 ]; then
  info "dry run: nothing changes"
  "${HERE}/install-sccache.sh" --dry-run || die "the pinned sccache check failed; see above"
else
  "${HERE}/install-sccache.sh" || die "the pinned sccache is not installed; see above"
  command -v sccache >/dev/null 2>&1 || die "sccache is not on PATH: put the installer's directory on PATH (~/.local/bin for a user install), then run again"
fi

# 2. SCCACHE_DIR: this run uses it, and the profile keeps it for later builds.
if [ -n "${SCCACHE_DIR:-}" ]; then
  cache_dir="${SCCACHE_DIR}"
else
  cache_dir="${HOME:-/root}/.cache/sccache"
  info "SCCACHE_DIR is unset: this run uses ${cache_dir}; add to your shell profile: export SCCACHE_DIR=\"${cache_dir}\""
fi
export SCCACHE_DIR="${cache_dir}"
if [ "${dry_run}" = 0 ]; then
  mkdir -p -- "${cache_dir}" || die "cannot create ${cache_dir}"
fi

# 3. The S3 key: stored once; a different key is set with set-sccache-s3-level.sh directly.
if [ -f "${KEY_FILE}" ]; then
  info "S3 key file present: ${KEY_FILE}"
  if [ -n "${endpoint}${key_id}" ]; then
    warn "a key file exists, so --endpoint and --access-key-id are not used; replace the key with set-sccache-s3-level.sh"
  fi
elif [ "${dry_run}" = 1 ]; then
  info "dry run: no key file yet; a run with --endpoint and --access-key-id would store one"
else
  info "storing the key for ${endpoint}; the secret is asked for without echo"
  "${HERE}/set-sccache-s3-level.sh" --endpoint "${endpoint}" --access-key-id "${key_id}" || die "the key was not stored; see above"
  # A server started before the key keeps the levels it started with.
  sccache --stop-server >/dev/null 2>&1 || true
  info "a running sccache server, if any, was stopped so the next build loads the S3 level"
fi

# 4. The probe must answer S3 level: ok; a dry run skips it.
if [ "${dry_run}" = 1 ]; then
  info "dry run: the probe would check that the S3 level answers"
  exit 0
fi
probe_rc=0
probe_out="$(PROBE_STRICT=1 bash "${PROBE}" 2>&1)" || probe_rc=$?
printf '%s\n' "${probe_out}"
case "${probe_out}" in
  *"S3 level: ok"*) ;;
  *) die "the probe does not report S3 level: ok; see its lines above (docs/sccache-standard.md#traps)" ;;
esac
[ "${probe_rc}" -eq 0 ] || die "the probe failed with status ${probe_rc}; see its lines above"
info "sccache is set up: binary, SCCACHE_DIR, key, and the S3 level answers"
