# shellcheck shell=bash
# A chain's stage uploads leave the critical path: each runs beside the next stage's build. docs/stage-uploads.md#how-it-works
[ -n "${_LIB_STAGE_UPLOADS_SH_LOADED:-}" ] && return 0
_LIB_STAGE_UPLOADS_SH_LOADED=1
_LIB_STAGE_UPLOADS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/lib-runtime-push.sh
source "${_LIB_STAGE_UPLOADS_DIR}/lib-runtime-push.sh"

CROSS_STAGE_UPLOADS_ON=0
CROSS_CRANE_BIN=""

# Prints async or inline. An unknown value is rc 2, so a typo stops the chain at its start.
stage_uploads_mode() {
  local mode
  mode="$(runtime_switch_mode CROSS_ASYNC_PUSH 1 async inline "background stage uploads" "each stage waits for its upload")" || return 2
  # Attestations make the layout an index of several manifests, and the pin names one.
  if [ "${CROSS_LOCAL_CONTEXT_HANDOFF:-1}" != 1 ] || [ -n "${BUILD_ATTEST:-}" ]; then mode=inline; fi
  printf '%s' "${mode}"
}

stage_uploads_on() {
  if [ "${CROSS_STAGE_UPLOADS_ON:-0}" = 1 ]; then return 0; fi
  return 1
}

# Prints the release asset and its pinned checksum for this host.
_stage_uploads_crane_asset() {
  local arch pin
  [ "$(uname -s)" = Linux ] || return 1
  arch="$(uname -m)"
  case "${arch}" in x86_64|riscv64) ;; aarch64) arch=arm64 ;; *) return 1 ;; esac
  pin="CRANE_LINUX_${arch^^}_SHA256"
  printf 'go-containerregistry_Linux_%s.tar.gz %s\n' "${arch}" "${!pin:-}"
}

# Sets CROSS_CRANE_BIN to the pinned crane. nerdctl cannot push a layout without unpacking it into its store first.
stage_uploads_crane() {
  local core="${_LIB_STAGE_UPLOADS_DIR}/01-core" asset sha
  # shellcheck source=linux/scripts/01-core/load-versions-env.sh
  source "${core}/load-versions-env.sh" || return 1
  load_versions_env "${core}/tool-pins.env" || return 1
  read -r asset sha < <(_stage_uploads_crane_asset) || { warn "[stage-upload] no pinned crane for $(uname -s)/$(uname -m)"; return 1; }
  if [ -z "${CRANE_VERSION:-}" ] || [ -z "${sha}" ]; then warn "[stage-upload] tool-pins.env pins no crane for ${asset}"; return 1; fi
  CROSS_CRANE_BIN="${XDG_CACHE_HOME:-${HOME:-/root}/.cache}/kataglyphis/crane-${CRANE_VERSION}/crane"
  [ ! -x "${CROSS_CRANE_BIN}" ] || return 0
  # shellcheck source=linux/scripts/01-core/downloads.sh
  source "${core}/downloads.sh" || return 1
  download_verified_install "https://github.com/google/go-containerregistry/releases/download/${CRANE_VERSION}/${asset}" \
    "${sha}" "${CROSS_CRANE_BIN}" crane
}

# Call in the main shell before the first stage: a worker subshell's uploader would outlive the shell that waits for it.
stage_uploads_start() {
  local mode
  mode="$(stage_uploads_mode)" || return 2
  CROSS_STAGE_UPLOADS_ON=0
  if [ "${CROSS_NO_PUSH:-0}" = 1 ] || is_dry_run; then return 0; fi
  if [ "${mode}" = inline ]; then
    log "[stage-upload] inline: each stage waits for its upload"
    return 0
  fi
  if ! stage_uploads_crane; then
    warn "[stage-upload] the pinned crane is not available; CROSS_ASYNC_PUSH=0 uploads each stage inline"
    return 1
  fi
  CROSS_STAGE_UPLOADS_ON=1
  # The uploader is a fork of this shell, so the workdir must exist before it starts.
  cross_ensure_local_context_workdir || return 1
  mkdir -p "$(cross_handoff_uploads_dir)" || return 1
  push_queue_open stage_upload_push || return 1
  log "[stage-upload] background uploader pid ${RUNTIME_PUSHER_PID}: each stage uploads while the next one builds (CROSS_ASYNC_PUSH=0 uploads inline)"
}

# Fails the next stage early: a child of an image that never reached the registry cannot be resumed.
stage_uploads_check() {
  local failed
  failed="$(push_queue_failed)"
  [ -n "${failed}" ] || return 0
  warn "[stage-upload] refusing to build on: the upload FAILED for ${failed}"
  return 1
}

# <layout name> <tag>: queues the upload; the marker keeps the layout until it is through.
stage_upload_queue() {
  : > "$(cross_handoff_uploads_dir)/$1" || return 1
  push_queue_add "$1" "$2"
}

# <tag> <layout name>: one attempt after another, then proves the registry serves the digest the children were built on.
stage_upload_push() {
  local tag="$1" name="$2" dir want got log_file delay rc attempt=1 max="${PUSH_MAX_ATTEMPTS:-4}"
  dir="${CROSS_CONTEXT_WORKDIR}/${name}"
  want="$(oci_layout_digests "${dir}")"
  log_file="$(mktemp "${TMPDIR:-/tmp}/stage-upload.XXXXXX")" || return 1
  while :; do
    rc=0
    timeout 3h "${CROSS_CRANE_BIN}" push "${dir}" "${tag}" > "${log_file}" 2>&1 || rc=$?
    grep -avE 'existing blob|pushed blob' "${log_file}" || true
    [ "${rc}" -ne 0 ] || break
    if ! delay="$(push_retry_delay "${attempt}" "${max}" "${PUSH_RETRY_BASE_SECS:-15}" "${log_file}")"; then
      warn "[stage-upload] ${tag} failed after ${attempt} attempt(s), rc ${rc}"
      rm -f "${log_file}"
      return 1
    fi
    warn "[stage-upload] ${tag} attempt ${attempt}/${max} hit a transient registry/network error; retrying in ${delay}s"
    sleep "${delay}"
    attempt=$(( attempt + 1 ))
  done
  rm -f "${log_file}"
  got="$("${CROSS_CRANE_BIN}" digest "${tag}" 2>/dev/null || true)"
  if [ -z "${want}" ] || [ "${got}" != "${want}" ]; then
    warn "[stage-upload] ${tag}: the registry serves ${got:-nothing}, but its children were built on ${want:-no manifest}"
    return 1
  fi
  cross_handoff_uploaded "${name}"
}

# 0 when the runtime lane can package from this run's android layouts during their upload. docs/stage-uploads.md#the-runtime-stage
stage_uploads_runtime_reads_layouts() {
  local arch var pin
  stage_uploads_on || return 1
  # The family's upload job publishes only after this chain succeeded, its stage uploads included.
  [ "${CROSS_RUNTIME_DEFER_PUBLISH:-0}" = 1 ] || return 1
  [ "${RUNTIME_WHEELS_SOURCE:-auto}" != image ] || return 1
  for arch in $(arch_list_to_words "${TARGET_ARCHES}"); do
    # The package names an arch's flutter image by registry digest.
    if cross_stage_applies flutter "${arch}"; then return 1; fi
    var="$(runtime_android_pin_varname "${arch}")"
    pin="${!var:-}"
    [ -n "${pin}" ] && [ "$(oci_layout_digests "${CROSS_CONTEXT_WORKDIR}/android-${arch}")" = "${pin##*@}" ] || return 1
  done
  return 0
}

# [exit]: waits for every queued upload, then drops the layouts. Idempotent.
stage_uploads_finish() {
  local rc=0
  stage_uploads_on || return 0
  CROSS_STAGE_UPLOADS_ON=0
  runtime_push_queue_finish "${1:-}" || rc=1
  if [ "${rc}" -ne 0 ]; then
    warn "[stage-upload] a stage is not in the registry; its layers are still in BuildKit's cache, so re-run the chain from that stage"
  fi
  cross_cleanup_local_context_workdir
  return "${rc}"
}
