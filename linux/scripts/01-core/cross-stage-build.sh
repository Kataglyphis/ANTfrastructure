#!/usr/bin/env bash
# Cross-lane stage builds; needs build-helpers.sh, stage-defs.sh, digest-pinning.sh, logging.sh (ancestry.sh optional).
[ -n "${_CROSS_STAGE_BUILD_SH_LOADED:-}" ] && return 0
_CROSS_STAGE_BUILD_SH_LOADED=1

_CROSS_STAGE_BUILD_SH_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Exported so `run env` children inherit the build platform; sourced hard so it is never empty.
# shellcheck disable=SC1091
source "${_CROSS_STAGE_BUILD_SH_DIR}/platform.sh"
CROSS_BUILD_PLATFORM="$(cross_build_platform)"
export CROSS_BUILD_PLATFORM
# shellcheck disable=SC1091
[ -f "${_CROSS_STAGE_BUILD_SH_DIR}/disk-guard.sh" ] \
  && source "${_CROSS_STAGE_BUILD_SH_DIR}/disk-guard.sh"
# shellcheck disable=SC1091
source "${_CROSS_STAGE_BUILD_SH_DIR}/sccache-s3-level.sh"
# shellcheck source=linux/scripts/01-core/context-management.sh
source "${_CROSS_STAGE_BUILD_SH_DIR}/context-management.sh"
# shellcheck source=linux/scripts/01-core/cross-handoff-lifetime.sh
source "${_CROSS_STAGE_BUILD_SH_DIR}/cross-handoff-lifetime.sh"

# Log path for <label>, empty when LOG_DIR is unset (the caller then builds unlogged).
cross_stage_log_redirect() {
  local label="$1"
  if [ -n "${LOG_DIR:-}" ]; then
    mkdir -p "${LOG_DIR}"
    local f="${LOG_DIR}/${label}.log"
    # Truncate once per run so old failures never interleave with current output.
    local marker="${f}.run" rid="${CROSS_RUN_ID:-$$}"
    if [ "$(cat "${marker}" 2>/dev/null || true)" != "${rid}" ]; then
      : > "${f}"
      printf '%s' "${rid}" > "${marker}" 2>/dev/null || true
    fi
    printf '%s' "${f}"
  fi
}

# No log means transient; anchor every status: docs/readme-and-docs-gates.md#the-retry-classifier-anchored-statuses-and-transient-registry-failures
_cross_stage_push_error_is_transient() {
  local log_file="${1:-}"
  [ -n "${log_file}" ] && [ -r "${log_file}" ] || return 0
  tail -n 300 "${log_file}" 2>/dev/null | grep -qiE \
    'use of closed network connection|failed to do request|failed to copy|error reading from server|unexpected EOF|i/o timeout|TLS handshake timeout|connection reset by peer|connection refused|ingest ref .* is locked: unavailable|temporarily unavailable|(500|502|503|504) (Internal Server Error|Bad Gateway|Service Unavailable|Gateway Time-?out)|too many requests|toomanyrequests|(status|code):? ?429([^0-9]|$)|could not resolve host|temporary failure in name resolution|name or service not known|network is unreachable'
}

# push_retry_delay <attempt> <max> <base> <log>: the linear backoff, or 1 when no retry may follow (both push paths).
push_retry_delay() {
  local attempt="$1" max="$2" base="$3" log_file="${4:-}"
  [ "${attempt}" -lt "${max}" ] || return 1
  if declare -F _cross_stage_push_error_is_transient >/dev/null 2>&1 \
     && ! _cross_stage_push_error_is_transient "${log_file}"; then
    return 1
  fi
  printf '%s' "$(( attempt * base ))"
}

# Salvage writes GBs for stages that rebuild anyway: skip below SALVAGE_MIN_FREE_GB (0 = always salvage).
_cross_salvage_disk_ok() {
  local cache_dir="${1:-}" free_gb
  local min_gb="${SALVAGE_MIN_FREE_GB:-${CROSS_DISK_GUARD_GB:-40}}"
  declare -F _disk_guard_free_gb >/dev/null 2>&1 || return 0
  _disk_guard_positive_integer "${min_gb}" || return 0
  free_gb="$(_disk_guard_free_gb "${cache_dir}")"
  [ -n "${free_gb}" ] || return 0
  [ "${free_gb}" -ge "${min_gb}" ] && return 0
  warn "build failed with only ${free_gb}G free (< ${min_gb}G) — SKIPPING the local cache-export salvage; those stages are rebuilt anyway (SALVAGE_MIN_FREE_GB=0 to always salvage)"
  return 1
}

# Local handoff: FROM resolves against the registry, so each child gets its parent as an oci-layout build context.
CROSS_CONTEXT_ROOT="${CROSS_CONTEXT_ROOT:-${XDG_CACHE_HOME:-${HOME:-/root}/.cache}/opencode/cross-stage-contexts}"

# The chain's uploader (lib-stage-uploads.sh), which the single-stage builders never start.
_cross_stage_uploads_on() {
  if declare -F stage_uploads_on >/dev/null && stage_uploads_on; then return 0; fi
  return 1
}

cross_local_handoff_enabled() {
  [ "${CROSS_NO_PUSH:-0}" = "1" ] || _cross_stage_uploads_on || return 1
  [ "${CROSS_LOCAL_CONTEXT_HANDOFF:-1}" = "1" ] || return 1
  declare -F export_image_to_oci_layout >/dev/null 2>&1
}

_cross_sweep_orphaned_contexts() {
  : "${CROSS_CONTEXT_KEEP_HOURS:=24}"
  _context_sweep_orphaned "${CROSS_CONTEXT_ROOT}" 'cross-flow.*' "${CROSS_CONTEXT_KEEP_HOURS}" \
    "${CROSS_CONTEXT_WORKDIR:-}" "cross stage-context"
}

cross_ensure_local_context_workdir() {
  cross_local_handoff_enabled || return 0
  if [ -n "${CROSS_CONTEXT_WORKDIR:-}" ]; then
    mkdir -p "${CROSS_CONTEXT_WORKDIR}"
    return 0
  fi
  mkdir -p "${CROSS_CONTEXT_ROOT}" 2>/dev/null || true
  _cross_sweep_orphaned_contexts
  CROSS_CONTEXT_WORKDIR="$(mktemp -d "${CROSS_CONTEXT_ROOT}/cross-flow.XXXXXX")"
}

cross_cleanup_local_context_workdir() {
  _context_cleanup_workdir CROSS_CONTEXT_WORKDIR
}

cross_stage_context_dir() {
  local stage="$1" arch="${2:-}"
  cross_ensure_local_context_workdir || return 1
  [ -n "${CROSS_CONTEXT_WORKDIR:-}" ] || return 1
  printf '%s' "${CROSS_CONTEXT_WORKDIR}/${stage}${arch:+-${arch}}"
}

# Local builds and digest-pinned bases need no --pull.
_cross_build_pull_flag() {
  local push_flag="$1"; shift
  if [ "${push_flag}" -eq 0 ]; then
    printf '%s' "--pull=false"
  elif _has_digest_pinned_base "$@"; then
    printf '%s' "--pull=false"
  else
    printf '%s' "--pull=true"
  fi
}

_cross_build_append_push_output() {
  : "${CROSS_LAYER_COMPRESSION:=zstd}"
  local -n _cross_build_append_push_output_result="$1"
  local tag="$2" push_flag="$3"
  [ "${push_flag}" -eq 1 ] || return 0
    # The parent stamp lets a later partial run detect a stale ancestor (ancestry.sh).
    local _ancestry_ann=""
    if declare -F ancestry_output_annotations >/dev/null 2>&1; then
      _ancestry_ann="$(ancestry_output_annotations \
        "${_CROSS_STAGE_PARENT_PIN:-}" "${_CROSS_STAGE_PARENT_STAGE:-}")"
    fi
    # A stage that uploads beside the next one leaves as a layout; the registry gets it from there.
    local _dest="type=image,name=${tag},push=true"
    [ -z "${_CROSS_STAGE_LAYOUT:-}" ] || _dest="type=oci,dest=${_CROSS_STAGE_LAYOUT},tar=false"
    # zstd for new layers: push time is the chain's ceiling on a slow uplink.
    _cross_build_append_push_output_result+=(
      --output "${_dest},compression=${CROSS_LAYER_COMPRESSION:-zstd}${_ancestry_ann}"
    )
    # Opt-in: the SBOM scanner adds time to every stage.
    if [ -n "${BUILD_ATTEST:-}" ]; then
      _cross_build_append_push_output_result+=(
        --provenance=mode=max
        --sbom=true
      )
    fi
}

# Local cache first (ghcr 400s on big mode=max blobs), inline registry cache when pushing: docs/build-cache-tiers.md#1-the-tiers
_cross_build_append_cache_args() {
  local -n _cross_build_append_cache_args_result="$1"
  local tag="$2" push_flag="$3" _cache_dir="$4" _cache_slug="$5"
  if [ -z "${NO_CACHE:-}" ]; then
    mkdir -p "${_cache_dir}/${_cache_slug}" 2>/dev/null || true
    # Without a manifest, --cache-from logs a clean miss as "could not read".
    if [ -s "${_cache_dir}/${_cache_slug}/index.json" ]; then
      _cross_build_append_cache_args_result+=( --cache-from "type=local,src=${_cache_dir}/${_cache_slug}" )
    fi
    # The disk guard sets this when pruning cannot free enough: stop writing, keep reading.
    if [ -z "${CROSS_NO_LOCAL_CACHE_EXPORT:-}" ]; then
      _cross_build_append_cache_args_result+=(
        --cache-to "type=local,dest=${_cache_dir}/${_cache_slug},mode=max"
      )
    fi
    # Inline cache lives in the image config, so no separate blob to 400; NO_CACHE_EXPORT skips only this.
    if [ "${push_flag}" -eq 1 ] && [ -z "${NO_CACHE_EXPORT:-}" ]; then
      _cross_build_append_cache_args_result+=(
        --cache-from "type=registry,ref=${tag}"
        --cache-to "type=inline"
      )
    fi
  fi
}

# The host's S3 level as one BuildKit secret, so neither the key nor the endpoint re-keys a RUN: docs/build-cache-tiers.md#the-shared-s3-level
_cross_build_append_sccache_s3_secret() {
  local -n _s3_cmd="$1"
  local file endpoint hp problem wait_s start
  file="$(sccache_s3_host_key_file)"
  case "${KATAGLYPHIS_SCCACHE_S3:-on}" in 0|off|false|no) return 0 ;; esac
  # No host file means CI and every other host: disk only, as it always was.
  [ -f "${file}" ] || return 0
  if ! problem="$(host_secret_file_problem "${file}" SCCACHE_BUCKET SCCACHE_ENDPOINT AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY)"; then
    die "sccache S3: ${file} ${problem}; re-run linux/host-config/set-sccache-s3-level.sh to rewrite it. KATAGLYPHIS_SCCACHE_S3=off builds on disk alone."
  fi
  endpoint="$(sed -n 's/^SCCACHE_ENDPOINT=//p' "${file}" | tail -n 1)"
  hp="$(sccache_s3_host_port "${endpoint}")"
  wait_s="${KATAGLYPHIS_SCCACHE_S3_HOST_WAIT:-120}"
  case "${wait_s}" in ''|*[!0-9]*) die "KATAGLYPHIS_SCCACHE_S3_HOST_WAIT must be whole seconds, not '${wait_s}'" ;; esac
  # A level can be briefly down (a WireGuard re-handshake), so wait for it rather than fail on one missed connect.
  start="$(date +%s)"
  until sccache_s3_endpoint_reachable "${endpoint}"; do
    if [ $(( $(date +%s) - start )) -ge "${wait_s}" ]; then
      die "sccache S3: ${hp} takes no TCP connection from this host after ${wait_s} s (KATAGLYPHIS_SCCACHE_S3_HOST_WAIT). KATAGLYPHIS_SCCACHE_S3=off builds on disk alone."
    fi
    sleep 5
  done
  info "sccache levels: disk -> s3 ${hp} (BuildKit secret sccache_s3 from ${file})"
  _s3_cmd+=(--secret "id=sccache_s3,src=${file}")
}

# A local cache export only lands on a successful solve, so re-drive each named --target to save finished subtrees.
_cross_build_salvage_exports() {
  local dockerfile="$1" _cache_dir="$2" _cache_slug="$3"
  local -n _extra="$4"
  local -n _common="$5"
  if [ -z "${NO_CACHE:-}" ] && [ -z "${CROSS_NO_LOCAL_CACHE_EXPORT:-}" ] \
     && [ "${SALVAGE_CACHE_EXPORT:-1}" != "0" ] && ! is_dry_run \
     && _cross_salvage_disk_ok "${_cache_dir}"; then
    local -a _salvage_targets=()
    mapfile -t _salvage_targets < <(grep -iE \
      '^FROM[[:space:]].+[[:space:]]AS[[:space:]]+[A-Za-z0-9_.-]+[[:space:]]*$' \
      "${dockerfile}" 2>/dev/null | awk '{print $NF}')
    if [ "${#_salvage_targets[@]}" -gt 0 ]; then
      warn "build failed; salvaging local cache exports for ${#_salvage_targets[@]} named stages of ${dockerfile##*/} (SALVAGE_CACHE_EXPORT=0 disables)"
      # A target holding the broken vertex re-runs it (timeout), and later ones sit downstream (stop after 2).
      local _tgt _salvage_fails=0 _salvage_ok=0
      for _tgt in "${_salvage_targets[@]}"; do
        [ "${_salvage_fails}" -ge 2 ] && break
        if timeout "${SALVAGE_TARGET_TIMEOUT:-600}" \
             "${NERDCTL_BIN:-nerdctl}" build --pull=false --platform "${CROSS_BUILD_PLATFORM}" \
             --target "${_tgt}" -f "${dockerfile}" \
             --cache-from "type=local,src=${_cache_dir}/${_cache_slug}" \
             --cache-to "type=local,dest=${_cache_dir}/${_cache_slug},mode=max" \
             "${_extra[@]}" "${_common[@]}" . >/dev/null 2>&1; then
          _salvage_ok=$((_salvage_ok + 1)); _salvage_fails=0
        else
          _salvage_fails=$((_salvage_fails + 1))
        fi
      done
      warn "salvage-cache-export: ${_salvage_ok}/${#_salvage_targets[@]} named stages exported to the local cache for ${tag}"
    fi
  fi
}

# <cmd> <fails> <log>: after two registry-cache import flakes drop that tier from the retries; the local cache remains.
_cross_build_drop_registry_cache_after_flake() {
  local -n _cbrc_cmd="$1"
  local -n _cbrc_fails="$2"
  local log_file="$3"
  local _i=0 _arg
  local -a _kept=()

  [ -n "${log_file}" ] || return 0
  tail -n 40 "${log_file}" 2>/dev/null | grep -qE 'DeadlineExceeded|httpReadSeeker' || return 0

  _cbrc_fails=$(( _cbrc_fails + 1 ))
  [ "${_cbrc_fails}" -ge 2 ] || return 0

  while [ "${_i}" -lt "${#_cbrc_cmd[@]}" ]; do
    _arg="${_cbrc_cmd[${_i}]}"
    case "${_arg}:${_cbrc_cmd[$(( _i + 1 ))]:-}" in
      --cache-from:type=registry*|--cache-to:type=inline*)
        _i=$(( _i + 2 )); continue ;;
    esac
    _kept+=("${_arg}")
    _i=$(( _i + 1 ))
  done
  if [ "${#_kept[@]}" -lt "${#_cbrc_cmd[@]}" ]; then
    warn "registry cache import failed ${_cbrc_fails}x (DeadlineExceeded/httpReadSeeker) — dropping type=registry cache-from + inline cache-to from the remaining retries (local cache stays active)"
    _cbrc_cmd=("${_kept[@]}")
  fi
}

_cross_stage_build_impl() {
  local push_flag="$1" label="$2" tag="$3" dockerfile="$4"
  shift 4
  local -a extra=("$@")
  local -a common_args=()
  append_common_build_args common_args

  local log_file
  log_file="$(cross_stage_log_redirect "${label}")"

  local pull_flag
  pull_flag="$(_cross_build_pull_flag "${push_flag}" "${extra[@]}")"

  local -a build_cmd=(
    "${NERDCTL_BIN:-nerdctl}" build
    "${pull_flag}"
    --platform "${CROSS_BUILD_PLATFORM}"
    -t "${tag}"
    -f "${dockerfile}"
  )
  if [ -n "${NO_CACHE:-}" ]; then
    append_fresh_run_args build_cmd "${dockerfile}" || return 1
  fi

  _cross_build_append_push_output build_cmd "${tag}" "${push_flag}"

  local _cache_dir _cache_slug
  _cache_dir="${BUILDKIT_CACHE_DIR:-${HOME:-/root}/.cache/kata-buildcache}"
  _cache_slug="$(printf '%s' "${tag}" | tr '/:@' '___')"
  _cross_build_append_cache_args build_cmd "${tag}" "${push_flag}" \
    "${_cache_dir}" "${_cache_slug}"

  append_buildkit_host_arg build_cmd
  _cross_build_append_sccache_s3_secret build_cmd
  build_cmd+=("${extra[@]}" "${common_args[@]}" .)

  if is_dry_run; then
    printf '[DRY RUN] '
    printf '%q ' "${build_cmd[@]}"
    printf '\n'
    return 0
  fi

  # A registry hiccup must not discard a finished build: retry the command, the layers cache-hit.
  local _max_attempts=1
  [ "${push_flag}" -eq 1 ] && _max_attempts="${PUSH_MAX_ATTEMPTS:-4}"
  local _attempt=1 _rc=0 _delay _regcache_fails=0
  while :; do
    if [ -n "${log_file}" ]; then
      # BuildKit's output stays in the stage log; the chain log gets the status and the tail of a failure.
      run "${build_cmd[@]}" >> "${log_file}" 2>&1
      _rc=$?
      log "[build] ${label}: rc=${_rc} (output in ${log_file})"
      [ "${_rc}" -eq 0 ] || tail -n 30 "${log_file}" | sed 's/^/  | /'
    else
      run "${build_cmd[@]}"
      _rc=$?
    fi
    [ "${_rc}" -eq 0 ] && return 0
    if ! _delay="$(push_retry_delay "${_attempt}" "${_max_attempts}" "${PUSH_RETRY_BASE_SECS:-15}" "${log_file}")"; then
      _cross_build_salvage_exports "${dockerfile}" "${_cache_dir}" "${_cache_slug}" \
        extra common_args
      return "${_rc}"
    fi
    _cross_build_drop_registry_cache_after_flake build_cmd _regcache_fails "${log_file}"
    warn "Push attempt ${_attempt}/${_max_attempts} for ${tag} hit a transient registry/network error; retrying in ${_delay}s (built layers are cached, only the push repeats)"
    sleep "${_delay}"
    _attempt="$(( _attempt + 1 ))"
  done
}

cross_stage_build_and_push() {
  _cross_stage_build_impl 1 "$@"
}

cross_stage_build_local() {
  _cross_stage_build_impl 0 "$@"
}

# This run's captured pin, else the parent tag's registry digest; empty for base; needs the pin vars in scope.
cross_stage_resolve_parent_pin() {
  local stage="$1" arch="${2:-}"
  local parent parent_tag parent_pin_varname captured

  parent="$(cross_stage_parent "${stage}" "${arch}")"
  [ -z "${parent}" ] && return 0  # base has no parent

  parent_tag="$(cross_stage_tag "${parent}" "${arch}")"
  [ -z "${parent_tag}" ] && { warn "No tag for parent stage '${parent}' of '${stage}'"; return 1; }

  parent_pin_varname="$(cross_stage_pin_varname "${parent}")"
  [ -z "${parent_pin_varname}" ] && { warn "No pin varname for parent stage '${parent}'"; return 1; }

  if cross_stage_is_per_arch "${parent}"; then
    local -n pin_map="${parent_pin_varname}"
    captured="${pin_map[$arch]:-}"
  else
    captured="${!parent_pin_varname:-}"
  fi

  if is_dry_run; then
    printf '%s' "${captured:-${parent_tag}@sha256:dry-run-placeholder}"
    return 0
  fi

  resolve_pin "${captured}" "${parent_tag}"
}

# Prefer a pin captured in this run; otherwise the registry digest of the tag.
resolve_pin() {
  local captured="$1" tag="$2"
  if [ -n "${captured}" ]; then
    printf '%s' "${captured}"
    return 0
  fi
  local result
  result="$(retry 3 10 "registry digest for ${tag}" registry_pin_ref "${NERDCTL_BIN:-nerdctl}" "${tag}")" || {
    warn "Failed to resolve registry digest for ${tag}. Is the image pushed?"
    return 1
  }
  if [ -z "${result}" ]; then
    warn "Registry pin ref returned empty for ${tag}. Is the image pushed?"
    return 1
  fi
  printf '%s' "${result}"
}

# Sets BASE_IMAGE and _CROSS_STAGE_PARENT_PIN; call directly, a $( ) subshell would drop both.
_cross_stage_run_resolve_parent() {
  local -n _csrrp_out="$1"
  local stage="$2" arch="$3" push_flag="$4" parent="$5"
  _CROSS_STAGE_PARENT_PIN=""
  # Parent stage NAME travels with the pin so the annotation is self-describing.
  _CROSS_STAGE_PARENT_STAGE="${parent}"

  if [ -z "${parent}" ]; then
    return 0
  fi

  # CROSS_<STAGE>_BASE_IMAGE: the GPU lane's opt-in FROM, since media's :sdk parent has no nvcc.
  local _override_var _override
  _override_var="CROSS_$(printf '%s' "${stage}" | tr '[:lower:]-' '[:upper:]_')_BASE_IMAGE"
  _override="${!_override_var:-}"
  if [ -n "${_override}" ]; then
    log "${stage}: BASE_IMAGE overridden via ${_override_var} -> ${_override} (parent '${parent}' pin NOT resolved)"
    _csrrp_out+=(--build-arg "BASE_IMAGE=${_override}")
    _CROSS_STAGE_PARENT_PIN="${_override}"
    # FROM resolves against the registry, so a local-only override needs CROSS_<STAGE>_BASE_CONTEXT on --no-push.
    local _ctx_var _ctx
    _ctx_var="CROSS_$(printf '%s' "${stage}" | tr '[:lower:]-' '[:upper:]_')_BASE_CONTEXT"
    _ctx="${!_ctx_var:-}"
    if [ -n "${_ctx}" ]; then
      if [ -f "${_ctx}/index.json" ]; then
        _csrrp_out+=(--build-context "${_override}=oci-layout://${_ctx}")
        log "${stage}: local OCI handoff for the override: ${_override} <- ${_ctx}"
      else
        err "${_ctx_var}=${_ctx} is not an OCI layout (no index.json). Export one with: nerdctl image save ${_override} | tar -x -C ${_ctx}"
      fi
    elif [ "${push_flag}" -ne 1 ]; then
      warn "${stage}: ${_override_var} is set on a --no-push run and ${_ctx_var} is NOT. BuildKit's OCI worker resolves FROM against the registry, so this build needs ${_override} to be PUSHED, or set ${_ctx_var}=<dir> after: mkdir -p <dir> && nerdctl image save ${_override} | tar -x -C <dir>"
    fi
    return 0
  fi

  if [ "${push_flag}" -eq 1 ]; then
    local parent_pin
    parent_pin="$(cross_stage_resolve_parent_pin "${stage}" "${arch}")" || {
      err "Failed to resolve parent pin for stage '${stage}' (parent: ${parent}). Ensure the parent image is pushed to the registry."
    }
    [ -n "${parent_pin}" ] && _csrrp_out+=(--build-arg "BASE_IMAGE=${parent_pin}")
    _CROSS_STAGE_PARENT_PIN="${parent_pin}"
  else
    local parent_tag
    parent_tag="$(cross_stage_tag "${parent}" "${arch}")"
    [ -z "${parent_tag}" ] && { err "No tag for parent stage: ${parent}"; }
    _csrrp_out+=(--build-arg "BASE_IMAGE=${parent_tag}")
    # A parent built this run is served as a named context; without one the registry fallback stands.
    if cross_local_handoff_enabled; then
      # A shared parent's layout carries no arch, only a per-arch parent's does.
      local parent_ctx parent_ctx_arch=""
      cross_stage_is_per_arch "${parent}" && parent_ctx_arch="${arch}"
      parent_ctx="$(cross_stage_context_dir "${parent}" "${parent_ctx_arch}" 2>/dev/null || true)"
      if [ -n "${parent_ctx}" ] && [ -f "${parent_ctx}/index.json" ]; then
        _csrrp_out+=(--build-context "${parent_tag}=oci-layout://${parent_ctx}")
        log "[stage ${stage}-${arch}] local OCI handoff: ${parent_tag} <- ${parent_ctx}"
      fi
    fi
  fi
}

_cross_stage_run_dispatch() {
  local label="$1" tag="$2" dockerfile="$3" push_flag="$4"
  shift 4
  if [ "${push_flag}" -eq 1 ]; then
    cross_stage_build_and_push "${label}" "${tag}" "${dockerfile}" "$@"
  else
    cross_stage_build_local "${label}" "${tag}" "${dockerfile}" "$@"
  fi
}

_cross_stage_mark_built() {
  local stage="$1" arch="$2" built_flag_varname="${1^^}_BUILT_THIS_RUN"
  if declare -p "${built_flag_varname}" &>/dev/null; then
    local -n _csmb_built_flag="${built_flag_varname}"
    _csmb_built_flag["${arch}"]=1
  fi
  if [ -n "${PARALLEL_LOOP_FLAGDIR:-}" ] && [ -d "${PARALLEL_LOOP_FLAGDIR}" ]; then
    if [ "$#" -gt 2 ]; then
      printf '%s' "$3" > "${PARALLEL_LOOP_FLAGDIR}/pin.${stage}.${arch}"
    fi
    : > "${PARALLEL_LOOP_FLAGDIR}/built.${stage}.${arch}"
  fi
}

# <stage> <arch> <label> <tag> [pin]: records the pin, by default the digest the registry serves.
_cross_stage_run_capture_pin() {
  local stage="$1" arch="$2" label="$3" tag="$4" pinned_digest="${5:-}"

  local pin_varname
  pin_varname="$(cross_stage_pin_varname "${stage}")"
  [ -z "${pin_varname}" ] && { err "No pin varname for stage: ${stage}"; }

  if [ -z "${pinned_digest}" ]; then
    pinned_digest="$(retry 5 10 "registry digest for ${tag}" registry_pin_ref "${NERDCTL_BIN:-nerdctl}" "${tag}")"
  fi
  [ -z "${pinned_digest}" ] && { err "Failed to capture digest pin for ${tag}"; }

  if cross_stage_is_per_arch "${stage}"; then
    if ! declare -p "${pin_varname}" &>/dev/null; then
      log "[stage ${label}] pinned ${pinned_digest} (pin variable ${pin_varname} not in scope, skipping storage)"
    else
      local -n pin_map="${pin_varname}"
      pin_map["${arch}"]="${pinned_digest}"
      log "[stage ${label}] pinned ${pinned_digest}"
      _cross_stage_mark_built "${stage}" "${arch}" "${pinned_digest}"
    fi
  else
    if declare -p "${pin_varname}" &>/dev/null; then
      printf -v "${pin_varname}" '%s' "${pinned_digest}"
      log "[stage ${label}] pinned ${!pin_varname}"
    else
      log "[stage ${label}] pinned ${pinned_digest} (pin variable ${pin_varname} not in scope, skipping storage)"
    fi
  fi
}

_cross_stage_record_local() {
  local stage="$1" arch="$2" label="$3" tag="$4"
  # Without the flag the runtime handoff pulls the stale published parent over this run's image.
  if ! is_dry_run && cross_stage_is_per_arch "${stage}"; then
    _cross_stage_mark_built "${stage}" "${arch}"
  fi
  # The parent half of the --no-push handoff; rc propagated because errexit is off here.
  if ! is_dry_run && cross_local_handoff_enabled; then
    cross_handoff_release_parent "${stage}" "${arch}"
    if ! cross_handoff_has_consumer "${stage}" "${arch}"; then
      log "[stage ${label}] no later stage of this run reads its layout; not exporting it"
      return 0
    fi
    local ctx_dir
    ctx_dir="$(cross_stage_context_dir "${stage}" "${arch}")" || return 1
    cross_handoff_space_ok "${label}" "${tag}" 0 "its OCI layout" || return 1
    # android's layout is also the runtime lane's ARTIFACT_CONTEXT_ROOT, so it is written once.
    log "[stage ${label}] exporting OCI layout for local handoff → ${ctx_dir}"
    export_image_to_oci_layout "${NERDCTL_BIN:-nerdctl}" "${tag}" "${ctx_dir}" || return 1
  fi
  return 0
}

# <args array> <stage> <arch> <label> <parent> <pin>: serves an unpushed parent from its layout; sets _CROSS_STAGE_LAYOUT for this stage's own.
_cross_stage_uploads_prepare() {
  local -n _csup_args="$1"
  local stage="$2" arch="$3" label="$4" parent="$5" pin="$6" dir
  _CROSS_STAGE_LAYOUT=""
  _cross_stage_uploads_on || return 0
  stage_uploads_check || return 1
  if [ -n "${parent}" ] && [ -n "${pin}" ]; then
    dir="${CROSS_CONTEXT_WORKDIR}/$(cross_handoff_name "${parent}" "${arch}")"
    # Only the very image the pin names; keyed by digest, so a miss fails in the registry and never reads a stale tag.
    if [ "$(oci_layout_digests "${dir}")" = "${pin##*@}" ]; then
      _csup_args+=(--build-context "${pin}=oci-layout://${dir}")
      log "[stage ${label}] parent ${pin} from this run's layout ${dir}"
    fi
  fi
  cross_handoff_upload_fits "${stage}" "${arch}" "${label}" || return 0
  _CROSS_STAGE_LAYOUT="${CROSS_CONTEXT_WORKDIR}/$(cross_handoff_name "${stage}" "${arch}")"
  rm -rf -- "${_CROSS_STAGE_LAYOUT}"
  mkdir -p "${_CROSS_STAGE_LAYOUT}"
}

# <label> <tag>: the same content keeps its digest, or every child stage builds again: docs/stage-uploads.md#the-same-content-keeps-its-digest
_cross_stage_keep_digest() {
  local label="$1" name="${2##*:}" said
  if ! said="$(python3 -B "${_CROSS_STAGE_BUILD_SH_DIR}/../lib/keep-stage-digest.py" "${_CROSS_STAGE_LAYOUT}" "${CROSS_CONTEXT_ROOT}-digests/${name}" 2>&1)"; then
    warn "[stage ${label}] ${said}; it keeps its new digest"
    return 0
  fi
  log "[stage ${label}] ${said}"
}

# <stage> <arch> <label> <tag>: pins the layout's own digest and queues its upload.
_cross_stage_uploads_record() {
  local stage="$1" arch="$2" label="$3" tag="$4" digest name
  if [ -n "${_CROSS_STAGE_LAYOUT:-}" ]; then
    _cross_stage_keep_digest "${label}" "${tag}"
    digest="$(oci_layout_digests "${_CROSS_STAGE_LAYOUT}")"
    if ! [[ "${digest}" =~ ^sha256:[0-9a-f]{64}$ ]]; then
      warn "[stage ${label}] its layout ${_CROSS_STAGE_LAYOUT} names ${digest:-no manifest}, not one; nothing to pin"
      return 1
    fi
    name="$(cross_handoff_name "${stage}" "${arch}")"
    _cross_stage_run_capture_pin "${stage}" "${arch}" "${label}" "${tag}" "${tag%:*}@${digest}" || return 1
    stage_upload_queue "${name}" "${tag}" || return 1
  else
    _cross_stage_run_capture_pin "${stage}" "${arch}" "${label}" "${tag}" || return 1
  fi
  cross_handoff_release_parent "${stage}" "${arch}"
}

# <stage> <arch> <label> <tag>: pins what the registry serves, or the layout whose upload is queued.
_cross_stage_record_pushed() {
  if _cross_stage_uploads_on; then
    _cross_stage_uploads_record "$@"
    return
  fi
  _cross_stage_run_capture_pin "$@"
}

# <args array> <stage> <arch> <label> <parent> <pin> <push>: the disk check of a local build, or the parent's layout for a pushing one.
_cross_stage_handoff_prepare() {
  local stage="$2" arch="$3" label="$4"
  if [ "$7" -eq 0 ]; then
    cross_handoff_entry_check "${stage}" "${arch}" "${label}" || return 1
    return 0
  fi
  _cross_stage_uploads_prepare "${@:1:6}"
}

# cross_stage_run <stage> [arch] [push=1]: push=0 builds against the mutable parent tag and captures no pin.
cross_stage_run() {
  local stage="$1" arch="${2:-}" push_flag="${3:-1}"
  [ "${CROSS_NO_PUSH:-0}" = "1" ] && push_flag=0
  local label tag dockerfile parent parent_pin
  local -a build_args=()

  label="${stage}"
  cross_stage_is_per_arch "${stage}" && label="${stage}-${arch}"

  dockerfile="$(cross_stage_dockerfile "${stage}")" || {
    err "Stage '${stage}' is not known. Valid stages: ${CROSS_STAGE_ORDER[*]}"
  }
  [ -z "${dockerfile}" ] && {
    err "Stage '${stage}' has no Dockerfile (it delegates to another script — use a different entry point)"
  }
  cross_stage_applies "${stage}" "${arch}" || err "Stage '${stage}' does not run on '${arch}' (its arches: ${CROSS_STAGE_ARCHES[${stage}]:-all})"
  tag="$(cross_stage_tag "${stage}" "${arch}")"
  [ -z "${tag}" ] && { err "No tag for stage: ${stage} ${arch:+arch=${arch}}"; }

  parent="$(cross_stage_parent "${stage}" "${arch}")"

  # Call directly, never via $(...): it mutates the build_args nameref.
  _cross_stage_run_resolve_parent build_args "${stage}" "${arch}" "${push_flag}" "${parent}"
  parent_pin="${_CROSS_STAGE_PARENT_PIN}"

  cross_stage_build_args build_args "${stage}" "${arch}"
  append_script_closure_context build_args "${dockerfile}" || return

  # Explicit `|| return 1`: run_parallel_arch_loop's `if !` disables set -e for this call tree.
  _cross_stage_handoff_prepare build_args "${stage}" "${arch}" "${label}" "${parent}" "${parent_pin}" "${push_flag}" || return 1
  if [ "${push_flag}" -eq 1 ]; then
    log "[stage ${label}] building ${tag}${parent_pin:+ FROM ${parent_pin}}"
    _cross_stage_run_dispatch "${label}" "${tag}" "${dockerfile}" 1 "${build_args[@]}" || return 1
  else
    log "[stage ${label}] building ${tag} locally"
    _cross_stage_run_dispatch "${label}" "${tag}" "${dockerfile}" 0 "${build_args[@]}" || return 1
  fi

  if [ "${push_flag}" -eq 0 ]; then
    _cross_stage_record_local "${stage}" "${arch}" "${label}" "${tag}"
    return $?
  fi
  if is_dry_run; then
    log "[stage ${label}] [DRY RUN] would pin ${tag}"
    return 0
  fi

  _cross_stage_record_pushed "${stage}" "${arch}" "${label}" "${tag}"
}

# Reads worker pins and built flags back into the parent's arrays; both kinds, since --no-push writes only built.*.
parallel_loop_harvest() {
  local flagdir="$1" f name stage arch pin_varname built_varname pin_value
  local -A _hv_seen=()
  for f in "${flagdir}"/pin.*.* "${flagdir}"/built.*.*; do
    [ -f "${f}" ] || continue
    name="${f##*/}"
    name="${name#pin.}"
    name="${name#built.}"
    [ -z "${_hv_seen[${name}]:-}" ] || continue
    _hv_seen["${name}"]=1
    stage="${name%%.*}"
    arch="${name##*.}"

    pin_varname="$(cross_stage_pin_varname "${stage}" 2>/dev/null || true)"
    if [ -n "${pin_varname}" ] && [ -f "${flagdir}/pin.${name}" ] \
       && declare -p "${pin_varname}" &>/dev/null; then
      local -n _hv_pin_map="${pin_varname}"
      pin_value="$(cat "${flagdir}/pin.${name}")" || {
        warn "Cannot read parallel worker pin: ${flagdir}/pin.${name}"
        return 1
      }
      [ -n "${pin_value}" ] || { warn "Empty parallel worker pin: ${flagdir}/pin.${name}"; return 1; }
      _hv_pin_map["${arch}"]="${pin_value}"
      log "[stage ${stage}-${arch}] pin harvested from parallel worker"
    fi

    built_varname="${stage^^}_BUILT_THIS_RUN"
    if [ -f "${flagdir}/built.${name}" ] && declare -p "${built_varname}" &>/dev/null; then
      local -n _hv_built="${built_varname}"
      _hv_built["${arch}"]=1
    fi
  done
}

# --no-push: export each arch's android pin from the layout this run wrote; with none the lane fails, never reads the registry.
cross_no_push_android_pins() {
  local arch dir digests var repo
  [ "${CROSS_NO_PUSH:-0}" = "1" ] || return 0
  if [ -z "${ARTIFACT_CONTEXT_ROOT:-}" ]; then
    warn "[stage runtime] --no-push without this run's android layout (CROSS_LOCAL_CONTEXT_HANDOFF=0?); the runtime lane never falls back to the published android"
    return 1
  fi
  for arch in $(arch_list_to_words "${TARGET_ARCHES}"); do
    dir="$(runtime_artifact_context_dir "${arch}")" || return 1
    digests="$(oci_layout_digests "${dir}")"
    if [ -z "${digests}" ] || [ "${digests}" != "${digests%%$'\n'*}" ]; then
      warn "[stage runtime] ${arch}: the android layout ${dir} names ${digests:-no manifest}, not one; refusing the published android in its place"
      return 1
    fi
    repo="$(cross_android_tag "${arch}")" || return 1
    var="$(runtime_android_pin_varname "${arch}")"
    export "${var}=${repo%:*}@${digests}"
    log "[stage runtime] ${arch}: android ${!var} from this run's layout ${dir}"
  done
}

# <pin map> <varname fn>: exports this run's digest of each target arch under the name the runtime lane reads.
_cross_stage_export_runtime_pins() {
  local varname_fn="$2" arch
  declare -p "$1" &>/dev/null || return 0
  local -n _cserp_map="$1"
  for arch in $(arch_list_to_words "${TARGET_ARCHES}"); do
    [ -n "${_cserp_map[$arch]:-}" ] || continue
    export "$("${varname_fn}" "${arch}")=${_cserp_map[$arch]}"
  done
}

# The one place the orchestrator's state becomes build-runtime-manifest.sh's arguments.
cross_stage_assemble_runtime_helper_args() {
  local -n _arha_out=${1}
  _arha_out=(
    --image "${FINAL_IMAGE}"
    --target-arches "${TARGET_ARCHES}"
    --artifact-image-prefix "$(cross_android_tag_prefix)"
    --artifact-build-mode cross
  )
  # Exported, not flags: the child inherits this run's digests and skips the mutable tags.
  _cross_stage_export_runtime_pins ANDROID_PIN runtime_android_pin_varname
  _cross_stage_export_runtime_pins FLUTTER_PIN runtime_flutter_pin_varname
  # `nerdctl manifest create` resolves members from the registry, which --no-push never fills; CROSS_RUNTIME_SKIP_MANIFEST=1 pushes the children and leaves the index alone (a new arch joins the published set in a later merge).
  if [ "${CROSS_NO_PUSH:-0}" = "1" ]; then
    _arha_out+=(--skip-manifest)
  elif [ "${CROSS_RUNTIME_DEFER_PUBLISH:-0}" = "1" ]; then
    # The stages are pushed and pinned; the gated wrappers wait for family-run.sh's upload.
    _arha_out+=(--skip-manifest)
  else
    _arha_out+=(--push)
    [ "${CROSS_RUNTIME_SKIP_MANIFEST:-0}" != "1" ] || _arha_out+=(--skip-manifest)
  fi
  if _bool_truthy "${USE_FAST_UBUNTU_MIRROR:-false}"; then
    _arha_out+=(--fast-ubuntu-mirror --fast-ubuntu-mirror-url "${FAST_UBUNTU_MIRROR_URL}")
    if [ -n "${FAST_UBUNTU_PORTS_MIRROR_URL:-}" ]; then
      _arha_out+=(--fast-ubuntu-ports-mirror-url "${FAST_UBUNTU_PORTS_MIRROR_URL}")
    fi
  fi
}
