#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

# shellcheck source=linux/scripts/lib-orchestrator.sh
source "${REPO_ROOT}/linux/scripts/lib-orchestrator.sh"
# shellcheck source=linux/scripts/01-core/chain-lifecycle.sh
source "${REPO_ROOT}/linux/scripts/01-core/chain-lifecycle.sh"
runtime_flow_preamble

IMAGE_NAME="${IMAGE_NAME:-}"
: "${RUNTIME_IMAGE_SMOKE:=1}"
# The add-ons each promotion of :latest rebuilds; one turns on with its first published run: docs/addon-images.md#how-it-is-built
: "${CROSS_SLIM_IMAGE:=0}" "${CROSS_GATES_IMAGE:=0}" "${CROSS_ESP_IMAGE:=0}" "${CROSS_ANDROID_IMAGE:=1}"
PUSH_MANIFEST=0
BUILD_IMAGES=1
CREATE_MANIFEST=1
GATES_ONLY=0
# --force overrides the per-arch wrapper generation-coherence gate below.
FORCE_MANIFEST=0

usage() {
  cat <<'EOF'
Usage: build-runtime-manifest.sh --image IMAGE [options]

Builds the documented cross publish flow end-to-end:
EOF
  runtime_usage_build_steps ''
  cat <<'EOF'
4. one multi-architecture manifest

Options:
  --image IMAGE                Final manifest image ref to build (required)
  --push-images                Push per-architecture wrapper images only
  --push-all                   Push ALL images (wrapper + base/package intermediates)
  --push-manifest              Push the final manifest after creating it
  --skip-manifest              Build images only; do not create a manifest locally
  --manifest-only              Create/push the manifest only; skip all image builds
  --gates-only                 Run the wrapper and runtime gates on the per-arch images already in the
                               registry: no build, no push, no manifest (a gate fix costs minutes)
  --repair                     Alias for --manifest-only (repair manifest from existing per-arch images)
  --force                      Assemble the manifest even if the per-arch wrapper tags
                                span multiple generations (skip the XC3 coherence gate)
  --push                       Short for --push-images --push-manifest (intermediates stay local)
EOF
  runtime_usage_shared_sections <<'EOF'
  -h, --help                   Show this help text

Environment overrides:
  IMAGE_NAME                   Final manifest image ref, equivalent to --image
EOF
}

# Collection fills the gate's local run_ids and missing count without capturing logs.
_manifest_collect_wrapper_runs() {
  local arch tag rid
  for arch in $(arch_list_to_words "${TARGET_ARCHES}"); do
    tag="$(runtime_wrapper_tag "${arch}")" || return 1
    rid="$(ancestry_recorded_run_id "${tag}" 2>/dev/null || true)"
    run_ids+=("${rid}")
    [ -z "${rid}" ] && missing=$((missing + 1))
  done

  return 0
}

_manifest_warn_generation_mismatch() {
  [ "${coherent}" -eq 0 ] && warn "[manifest] per-arch wrapper tags span multiple generations (run-ids: ${run_ids[*]}) — assembling ${IMAGE_NAME} would MIX releases."
  [ "${android_stale}" -eq 1 ] && [ "${BUILD_IMAGES}" -eq 0 ] && warn "[manifest] a wrapper tag predates the current android artifact (see the [ancestry] lines above)."
  [ "${missing}" -gt 0 ] && [ "${BUILD_IMAGES}" -eq 0 ] && warn "[manifest] ${missing}/${#run_ids[@]} wrapper tag(s) have no readable generation stamp, so a mixed release CANNOT be ruled out — refusing rather than assuming."
  return 0
}

_manifest_wrapper_gate() {
  local -a run_ids=()
  local coherent=1 missing=0

  _manifest_collect_wrapper_runs || return 0

  if declare -F ancestry_run_ids_coherent >/dev/null 2>&1; then
    ancestry_run_ids_coherent "${run_ids[@]}" || coherent=0
  fi
  [ "${missing}" -gt 0 ] && warn "[manifest] ${missing}/${#run_ids[@]} wrapper tag(s) carry no run-id provenance — generation unverifiable."

  # Advisory on a normal build; hard gate under --repair/--manifest-only.
  local android_stale=0
  if declare -F runtime_ancestry_assert_wrappers >/dev/null 2>&1; then
    runtime_ancestry_assert_wrappers "${TARGET_ARCHES}" || android_stale=1
  fi

  local refuse=0
  [ "${coherent}" -eq 0 ] && refuse=1
  [ "${android_stale}" -eq 1 ] && [ "${BUILD_IMAGES}" -eq 0 ] && refuse=1
  # ancestry_run_ids_coherent drops empty ids, so unverifiable provenance must REFUSE on the repair path.
  [ "${missing}" -gt 0 ] && [ "${BUILD_IMAGES}" -eq 0 ] && refuse=1

  if [ "${refuse}" -eq 0 ]; then
    log "[manifest] per-arch wrapper generation check: OK"
    return 0
  fi

  _manifest_warn_generation_mismatch

  if [ "${FORCE_MANIFEST}" -eq 1 ]; then
    warn "[manifest] --force set: assembling ${IMAGE_NAME} despite the generation mismatch above."
    return 0
  fi
  warn "[manifest] refusing to assemble ${IMAGE_NAME}. Re-run the runtime lane so every arch shares one generation, or pass --force (RUNTIME_MANIFEST_COHERENCE=0 disables this check)."
  return 1
}

# Refuse to shrink a published index: a coherent single-arch run would replace a 3-arch :latest.
_manifest_completeness_gate() {
  local published_arches published_err rc=0 index="${RUNTIME_INDEX_ARCHES:-${TARGET_ARCHES}}"
  published_err="$(mktemp)" || return 1
  published_arches="$(runtime_published_arches "${IMAGE_NAME}" 2>"${published_err}")" || rc=$?
  if [ "${rc}" -eq 3 ]; then
    rm -f "${published_err}"
    return 0
  fi
  if [ "${rc}" -ne 0 ]; then
    warn "[manifest] could NOT read ${IMAGE_NAME} from the registry, so this gate cannot tell whether a push would drop an arch:"
    warn "[manifest] $(tail -1 "${published_err}" 2>/dev/null)"
    warn "[manifest] refusing rather than shrinking blind (RUNTIME_MANIFEST_COMPLETENESS=0 disables)."
    rm -f "${published_err}"
    return 1
  fi
  rm -f "${published_err}"
  # Compare sets, not counts: swapping {riscv64} for {amd64} keeps the count and drops an arch.
  local want_arches dropped
  want_arches="$(arch_list_to_words "${index}" | tr ' ' '\n' | grep -v '^$' | LC_ALL=C sort -u)"
  dropped="$(LC_ALL=C comm -23 <(printf '%s\n' "${published_arches}") <(printf '%s\n' "${want_arches}") | tr '\n' ' ')"
  [ -n "${dropped// /}" ] || return 0

  warn "[manifest] ${IMAGE_NAME} is PUBLISHED with [$(printf '%s' "${published_arches}" | tr '\n' ' ')] but this run writes [${index}]."
  warn "[manifest] pushing it would DROP: ${dropped}"
  if [ "${FORCE_MANIFEST}" -eq 1 ]; then
    warn "[manifest] --force set: shrinking ${IMAGE_NAME} anyway."
    return 0
  fi
  warn "[manifest] refusing. Re-run the runtime lane for every arch, or pass --force (RUNTIME_MANIFEST_COMPLETENESS=0 disables)."
  return 1
}

# No skip switch. docs/build-cache-tiers.md#the-shipped-image-carries-no-build-host-setting
_manifest_image_env_gate() {
  local arch tag env_lines failed=""
  for arch in $(arch_list_to_words "${RUNTIME_INDEX_ARCHES:-${TARGET_ARCHES}}"); do
    tag="$(runtime_wrapper_tag "${arch}")" || { warn "[manifest] image-env gate: no wrapper tag for ${arch}"; return 1; }
    # Pull only when MISSING, as the content gate does: a pull re-points an existing tag.
    if ! image_exists "${NERDCTL_BIN:-nerdctl}" "${tag}"; then
      run "${NERDCTL_BIN:-nerdctl}" pull -q --platform "linux/${arch}" "${tag}" || true
    fi
    env_lines="$(mktemp)" || return 1
    if ! "${NERDCTL_BIN:-nerdctl}" image inspect --platform "linux/${arch}" \
           --format '{{range .Config.Env}}{{println .}}{{end}}' "${tag}" > "${env_lines}" 2>/dev/null \
       || ! python3 "${REPO_ROOT}/linux/scripts/verify_image_env.py" --env-file "${env_lines}" --label "${tag}"; then
      failed="${failed:+${failed} }${arch}"
    fi
    rm -f "${env_lines}"
  done
  [ -z "${failed}" ] && return 0
  warn "[manifest] image-env gate: the ENV of [${failed}] carries a build-host setting, or could not be read (see above)."
  return 1
}

# <array>: one ref per child; a reused child goes in by the digest its gates read, never by its mutable tag.
_manifest_index_refs() {
  local -n _mir_out="$1"
  local arch ref
  for arch in $(arch_list_to_words "${RUNTIME_INDEX_ARCHES:-${TARGET_ARCHES}}"); do
    if [ -z "${RUNTIME_REUSED_REFS:-}" ] || ! ref="$(runtime_reused_ref "${arch}")"; then
      ref="$(runtime_wrapper_tag "${arch}")"
    fi
    _mir_out+=("${ref}")
  done
}

create_manifest() {
  local refs=()
  _manifest_index_refs refs

  if is_dry_run; then
    log "[DRY RUN] would create manifest ${IMAGE_NAME} from refs: ${refs[*]}"
    return 0
  fi

  # Before every switchable gate below, and on --manifest-only too: none of them waives this one.
  _manifest_image_env_gate || err "manifest image-env gate refused ${IMAGE_NAME}: a wrapper's ENV carries a build-host setting (see above)"
  # No switch: the coherence gate's run-id check below covers only the children this run built.
  if [ -n "${RUNTIME_REUSED_REFS:-}" ]; then
    runtime_reuse_recheck || err "manifest reuse gate refused ${IMAGE_NAME}: a reused child moved or no longer matches this run's build key (see above)"
  fi

  # Refuse a mixed/stale-generation index unless --force.
  if [ "${RUNTIME_MANIFEST_COHERENCE:-1}" = "1" ]; then
    _manifest_wrapper_gate || err "manifest coherence gate refused ${IMAGE_NAME} (see above; --force overrides, RUNTIME_MANIFEST_COHERENCE=0 disables)"
  fi
  if [ "${RUNTIME_MANIFEST_COMPLETENESS:-1}" = "1" ]; then
    _manifest_completeness_gate || err "manifest completeness gate refused ${IMAGE_NAME} (see above)"
  fi

  local manifest_ref="${IMAGE_NAME}"
  if [ "${PUSH_MANIFEST}" -eq 1 ]; then
    manifest_ref="${IMAGE_NAME%:*}:candidate-${CROSS_RUN_ID}"
  fi
  if "${NERDCTL_BIN:-nerdctl}" manifest inspect "${manifest_ref}" >/dev/null 2>&1; then
    "${NERDCTL_BIN:-nerdctl}" manifest rm "${manifest_ref}" >/dev/null 2>&1 || true
  fi
  run "${NERDCTL_BIN:-nerdctl}" manifest create "${manifest_ref}" "${refs[@]}"

  if [ "${PUSH_MANIFEST}" -eq 1 ]; then
    # Same transient registry/network class runtime_push_tag guards against.
    retry "${PUSH_MAX_ATTEMPTS:-4}" "${PUSH_RETRY_BASE_SECS:-15}" "manifest push ${manifest_ref}" \
      run "${NERDCTL_BIN:-nerdctl}" manifest push --purge "${manifest_ref}"
    runtime_step_phase acceptance _manifest_accept_and_promote "${manifest_ref}"
  fi
}

# <addon> <1 to build> [builder args]
_manifest_addon_image() {
  local addon="$1" wanted="$2"
  shift 2
  [ "${wanted}" = 1 ] || return 0
  bash "${REPO_ROOT}/linux/scripts/build-addon-image.sh" --addon "${addon}" "$@" --push || { warn "the add-on ${addon} was not built (rc $?)"; return 1; }
}

# An add-on is as old as the :latest it derives from, so each promotion rebuilds them: docs/addon-images.md#how-it-is-built
_manifest_addon_images() {
  local rc=0
  [ "${IMAGE_NAME}" = "${IMAGE_REGISTRY_PREFIX}:latest" ] || return 0
  # First, since the consumers' Android lanes run in it; a failed add-on holds no other back.
  _manifest_addon_image android "${CROSS_ANDROID_IMAGE}" || rc="${CHAIN_ADDONS_FAILED_RC}"
  if _manifest_addon_image slim "${CROSS_SLIM_IMAGE}" --arches "${RUNTIME_INDEX_ARCHES:-${TARGET_ARCHES}}"; then
    # Only then: it derives from slim.
    _manifest_addon_image gates "${CROSS_GATES_IMAGE}" || rc="${CHAIN_ADDONS_FAILED_RC}"
  else
    rc="${CHAIN_ADDONS_FAILED_RC}"
  fi
  _manifest_addon_image esp "${CROSS_ESP_IMAGE}" || rc="${CHAIN_ADDONS_FAILED_RC}"
  return "${rc}"
}

# Test a frozen candidate before changing the consumer-facing tag.
_manifest_accept_and_promote() {
  local candidate receipt work addons=0
  candidate="$(python3 "${REPO_ROOT}/linux/scripts/image-acceptance.py" resolve "$1")" || return 1
  work="${REPO_ROOT}/logs/image-acceptance/${CROSS_RUN_ID}"
  receipt="${work}/receipt.json"
  python3 "${REPO_ROOT}/linux/scripts/image-acceptance.py" check --image "${candidate}" \
    --workspace "${work}/consumers" --receipt "${receipt}" --engine "${NERDCTL_BIN:-nerdctl}" || return 1
  python3 "${REPO_ROOT}/linux/scripts/image-acceptance.py" promote --receipt "${receipt}" --target "${IMAGE_NAME}" || return 1
  # Before the dispatch, since the consumers' Android lanes run in :latest-android.
  _manifest_addon_images || addons=$?
  # The tag has moved: the consumers' lanes find out now that the image changed, not at their next request.
  bash "${REPO_ROOT}/linux/scripts/dispatch-consumer-lanes.sh" --tag "${IMAGE_NAME##*:}" \
    || warn "some consumer lanes were not dispatched; the lines above say how to run them by hand"
  [ "${addons}" -eq 0 ] || warn "${IMAGE_NAME} is promoted, but an add-on image was not built (rc ${addons}); see above"
  return "${addons}"
}

_manifest_extra_arg() {
  case "$1" in
    --image) IMAGE_NAME="$2"; _OARG_SHIFT=2 ;;
    --push-manifest) PUSH_MANIFEST=1; _OARG_SHIFT=1 ;;
    --skip-manifest) CREATE_MANIFEST=0; _OARG_SHIFT=1 ;;
    --manifest-only|--repair) BUILD_IMAGES=0; _OARG_SHIFT=1 ;;
    --gates-only) GATES_ONLY=1; BUILD_IMAGES=0; CREATE_MANIFEST=0; _OARG_SHIFT=1 ;;
    --force) FORCE_MANIFEST=1; _OARG_SHIFT=1 ;;
    *) orchestrator_consume_runtime_push_arg manifest "$1" ;;
  esac
}

# Nested exec needs binfmt_misc F=fix-binary, which buildkit's emulator lacks. See docs/linux-cross-builds.md § Host prerequisite
ensure_foreign_binfmt() {
  local arches="$1"
  [ "${RUNTIME_REGISTER_BINFMT:-1}" = "1" ] || { log "RUNTIME_REGISTER_BINFMT=0 — skipping QEMU binfmt registration"; return 0; }
  local native foreign="" a
  native="$(arch_normalize "$(uname -m)")"
  for a in $(arch_list_to_words "${arches}"); do
    [ "$(arch_normalize "${a}")" = "${native}" ] && continue
    foreign="${foreign:+${foreign},}$(arch_normalize "${a}")"
  done
  [ -n "${foreign}" ] || return 0   # all targets are native; nothing to emulate
  local reg="${REPO_ROOT}/linux/scripts/setup-rootless-binfmt.sh"
  if [ ! -x "${reg}" ] && [ ! -f "${reg}" ]; then
    warn "setup-rootless-binfmt.sh not found — foreign-arch (${foreign}) smokes may fail with 'exec format error'"
    return 0
  fi
  log "Registering QEMU binfmt (no sudo) for foreign arches: ${foreign}"
  if ! run bash "${reg}" --arches "${foreign}"; then
    warn "no-sudo QEMU binfmt registration failed for [${foreign}] — foreign-arch smokes may report 'exec format error'."
    warn "  On a rootless host: ensure containerd-rootless-setuptool.sh is on PATH. On a rootful/CI host qemu is usually pre-registered."
  fi
  verify_foreign_binfmt "${foreign}"
  _BINFMT_ENSURED=1
}

# Registration fails silently and surfaces hours later in BuildKit, so prove the emulator here.
_binfmt_qemu_name() {
  case "$1" in
    arm64|aarch64)  printf 'qemu-aarch64' ;;
    riscv64)        printf 'qemu-riscv64' ;;
    amd64|x86_64)   printf 'qemu-x86_64' ;;
    *)              printf 'qemu-%s' "$1" ;;
  esac
}

verify_foreign_binfmt() {
  local probe_owner="${REPO_ROOT}/linux/host-config/install-nerdctl-full.sh"
  if ! grep -qx '# ANT_BINFMT_PROBE_SOURCE_API=1' "$probe_owner" 2>/dev/null; then
    printf 'ERROR: binfmt probe owner lacks source API 1: %s\n' "$probe_owner" >&2
    exit 1
  fi
  # shellcheck source=linux/host-config/install-nerdctl-full.sh
  source "$probe_owner" --source-binfmt-probe || exit "$?"
  declare -F binfmt_handler_enabled >/dev/null || {
    printf 'ERROR: binfmt probe owner does not provide binfmt_handler_enabled\n' >&2
    exit 1
  }
  local arches="$1" a handler missing="" tool
  tool="$(command -v containerd-rootless-setuptool.sh 2>/dev/null || true)"
  for a in $(arch_list_to_words "${arches}"); do
    handler="$(_binfmt_qemu_name "${a}")"
    if binfmt_handler_enabled "${handler}" "${tool}"; then continue; fi
    missing="${missing:+${missing}, }${a} (${handler})"
  done
  [ -z "${missing}" ] || err "no QEMU binfmt handler for: ${missing} -- foreign-arch wrappers are built ON the target platform, so this fails as an empty BuildKit step error hours from now. Fix first: bash linux/scripts/setup-rootless-binfmt.sh  (RUNTIME_REGISTER_BINFMT=0 skips registration entirely)"
  log "QEMU binfmt verified for: ${arches}"
}

# Pull only when missing: a pull re-points the tag at the published image, the stale one under --no-push.
_manifest_pull_if_missing() {
  image_exists "${NERDCTL_BIN:-nerdctl}" "$1" && return 0
  run "${NERDCTL_BIN:-nerdctl}" pull -q "$1" || true
}

# <label> <script> <arch>: one gate run on that arch's wrapper, unless the worker has settled it.
_manifest_gate_arch() {
  local tag step rc=0
  case "$(runtime_gates_verdict "$2" "$3")" in
    ok) log "$1: $3 passed, its output is above"; return 0 ;;
    red) log "$1: $3 FAILED, its output is above"; return 1 ;;
  esac
  tag="$(runtime_wrapper_tag "$3")"
  step="$(basename "$2" .sh)"
  log "$1: ${tag} ($3)"
  runtime_step_mark "$3" "${step}" on
  _manifest_pull_if_missing "${tag}"
  run bash "$2" "${tag}" "$3" || rc=$?
  runtime_step_mark "$3" "${step}" off
  return "${rc}"
}

# <label> <script>: that gate for every arch; RUNTIME_GATE_JOBS=1 runs them in turn and stops at the first failure.
_manifest_each_arch() {
  local label="$1" script="$2" jobs arch
  local -a arches=()
  mapfile -t arches < <(arch_list_to_words "${RUNTIME_INDEX_ARCHES:-${TARGET_ARCHES}}" | sed '/^$/d')
  jobs="$(runtime_gates_jobs "${#arches[@]}")" || return 2
  if [ "${jobs}" -gt 1 ]; then
    _manifest_gates_parallel "${label}" "${script}" "${jobs}" "${arches[@]}"
    return
  fi
  for arch in "${arches[@]}"; do
    _manifest_gate_arch "${label}" "${script}" "${arch}" || return 1
  done
}

# <label> <script> <jobs> <arch...>: each arch's output is printed whole, in arch order, once all have ended.
_manifest_gates_parallel() {
  local label="$1" script="$2" jobs="$3" dir arch rc failed=""
  local -a pids=()
  shift 3
  dir="$(mktemp -d "${TMPDIR:-/tmp}/runtime-gates.XXXXXX")" || return 1
  log "[runtime-gates] ${label}: $# arch(es), ${jobs} at a time (RUNTIME_GATE_JOBS=1 runs them in turn)"
  for arch in "$@"; do
    runtime_gates_slot "${jobs}" "${pids[@]}"
    # A background job ignores SIGINT; a gate keeps it, as it had in turn.
    ( trap - INT QUIT; rc=0; _manifest_gate_arch "${label}" "${script}" "${arch}" > "${dir}/${arch}.log" 2>&1 || rc=$?; printf '%s\n' "${rc}" > "${dir}/${arch}.rc" ) &
    pids+=("$!")
  done
  # Never a bare wait: the background pusher is a child of this shell too.
  wait "${pids[@]}" 2>/dev/null || true
  for arch in "$@"; do
    rc="$(cat "${dir}/${arch}.rc" 2>/dev/null || printf 'none')"
    log "[runtime-gates] ${label} ${arch}: rc=${rc}"
    cat "${dir}/${arch}.log" 2>/dev/null || true
    [ "${rc}" = 0 ] || failed="${failed:+${failed} }${arch}"
  done
  rm -rf "${dir}"
  [ -z "${failed}" ] && return 0
  warn "[runtime-gates] ${label} FAILED for: ${failed}"
  return 1
}

# <arch>: the gate worker's job, in the order of the two phases below.
_manifest_gate_built_arch() {
  runtime_gates_run _manifest_gate_arch "Wrapper content gate" "${REPO_ROOT}/linux/scripts/verify-shipped-wrapper.sh" "$1" || return 1
  runtime_gates_run _manifest_gate_arch "Runtime-image smoke" "${REPO_ROOT}/linux/scripts/06-packaging/smoke-runtime-image.sh" "$1" || return 1
  runtime_gates_run _manifest_gate_arch "Web engine smoke" "${REPO_ROOT}/linux/scripts/06-packaging/smoke-web-engines.sh" "$1"
}

# Before the first build, so a bad switch or arch list stops the lane at its start too.
_manifest_gates_start() {
  runtime_gates_check "${TARGET_ARCHES}" || return 2
  # 99: no cap of its own.
  runtime_gates_start _manifest_gate_built_arch "$(runtime_gates_jobs 99)"
}

_manifest_build_arch() {
  runtime_wheels_arch_chain "$1" || return $?
  runtime_gates_enqueue "$1"
}

# After the last build: the reused children join the worker, or they would be gated only after the last arch.
_manifest_gates_finish() {
  local arch
  runtime_gates_alone
  runtime_step_phase reuse-pull runtime_reuse_pull || return 1
  while read -r arch _; do
    [ -z "${arch}" ] || runtime_gates_enqueue "${arch}"
  done <<< "${RUNTIME_REUSED_REFS:-}"
  runtime_step_phase early-gates runtime_gates_finish
}

# Build-only half of main(), skipped by --manifest-only/--repair.
_manifest_build_and_smoke() {
  # Foreign wrappers build under QEMU, so emulators must exist before the build loop; reused children boot in the smoke.
  runtime_step_phase binfmt ensure_foreign_binfmt "${RUNTIME_INDEX_ARCHES:-${TARGET_ARCHES}}"
  # After binfmt, which its foreign apt plans run under; before any arch spends hours.
  runtime_step_phase input-preflight runtime_input_preflight || return $?

  _manifest_gates_start || return $?
  runtime_push_queue_start || return $?
  run_parallel_arch_loop _manifest_build_arch "$(arch_loop_flag_prefix runtime-arch-loop-flags)" "${MAX_PARALLEL_ARCHS}" $(arch_list_to_words "${TARGET_ARCHES}")
  _manifest_gates_finish || return 1

  # Smoke before the index goes live so a broken image never ships as :latest; queued pushes stream meanwhile.
  if [ "${RUNTIME_IMAGE_SMOKE}" = "1" ]; then
    [ "${_BINFMT_ENSURED:-0}" = "1" ] || runtime_step_phase binfmt ensure_foreign_binfmt "${RUNTIME_INDEX_ARCHES:-${TARGET_ARCHES}}"
    # The content gate goes first: a stale wrapper boots green too. docs/cross-build-verification.md#verify-the-shipped-bytes-never-the-push
    _manifest_each_arch "Wrapper content gate" "${REPO_ROOT}/linux/scripts/verify-shipped-wrapper.sh" || return 1
    _manifest_each_arch "Runtime-image smoke" "${REPO_ROOT}/linux/scripts/06-packaging/smoke-runtime-image.sh" || return 1
    _manifest_each_arch "Web engine smoke" "${REPO_ROOT}/linux/scripts/06-packaging/smoke-web-engines.sh" || return 1
  fi
  # The index lists every arch, so it waits for the last upload.
  runtime_step_phase push-wait runtime_push_queue_finish
}

# The gates alone, on the images already pushed; _manifest_build_and_smoke runs the same gates after a build.
_manifest_gates_only() {
  ensure_foreign_binfmt "${TARGET_ARCHES}"
  _manifest_each_arch "Wrapper content gate" "${REPO_ROOT}/linux/scripts/verify-shipped-wrapper.sh" || return 1
  if [ "${RUNTIME_IMAGE_SMOKE}" = "1" ]; then
    _manifest_each_arch "Runtime-image smoke" "${REPO_ROOT}/linux/scripts/06-packaging/smoke-runtime-image.sh" || return 1
    _manifest_each_arch "Web engine smoke" "${REPO_ROOT}/linux/scripts/06-packaging/smoke-web-engines.sh" || return 1
  fi
}

# Prints drop or keep; an unknown RUNTIME_DROP_PUSHED_IMAGES is rc 2, so a typo stops the lane at its start.
_manifest_drop_mode() {
  runtime_switch_mode RUNTIME_DROP_PUSHED_IMAGES 1 drop keep "drop after the push" "keep them local"
}

# After the last local reader (the gates, then the index's image-env gate). docs/build-cache-tiers.md#pushed-runtime-images-leave-the-host
_manifest_drop_pushed_images() {
  local mode arch wrapper tag kept=0 dropped=0
  mode="$(_manifest_drop_mode)" || return 2
  [ "${BUILD_IMAGES}" -eq 1 ] || return 0
  # A --no-push run's local images are its only copy.
  if [ "${mode}" = keep ] || [ "${CROSS_NO_PUSH:-0}" = "1" ] || ! runtime_pushes_wrapper_images || is_dry_run; then
    log "[runtime-drop] keeping the local runtime images (RUNTIME_DROP_PUSHED_IMAGES=${RUNTIME_DROP_PUSHED_IMAGES:-1}, PUSH_IMAGES=${PUSH_IMAGES:-0}, CROSS_NO_PUSH=${CROSS_NO_PUSH:-0})"
    return 0
  fi
  for arch in $(arch_list_to_words "${TARGET_ARCHES}"); do
    wrapper="$(runtime_wrapper_tag "${arch}")" || return 1
    for tag in "${wrapper}" "${wrapper}-tmp-reduced-platform" "$(runtime_package_tag "${arch}")"; do
      image_exists "${NERDCTL_BIN:-nerdctl}" "${tag}" || continue
      # Advisory: a refused rmi (in use) costs disk, never the published index.
      if remove_local_image_if_exists "${NERDCTL_BIN:-nerdctl}" "${tag}"; then
        dropped=$(( dropped + 1 ))
      else
        kept=$(( kept + 1 ))
        warn "[runtime-drop] ${tag} would not remove; it stays local"
      fi
    done
  done
  log "[runtime-drop] removed ${dropped} pushed runtime image(s) from the local store, ${kept} refused (RUNTIME_DROP_PUSHED_IMAGES=0 keeps them)"
}

_manifest_check_freshness() {
  # Advisory, since it runs after the push; MANIFEST_FRESHNESS_STRICT=1 makes it fatal.
  if [ "${MANIFEST_FRESHNESS_GATE:-1}" = "1" ] \
     && [ -x "${REPO_ROOT}/linux/scripts/verify-manifest-freshness.sh" ]; then
    local arch var reused=""
    while read -r arch _; do
      [ -n "${arch}" ] || continue
      var="$(runtime_build_key_varname "${arch}")"
      reused="${reused:+${reused},}${arch}:${!var:-}"
    done <<< "${RUNTIME_REUSED_REFS:-}"
    # --tag: the default :latest is never touched by a host-infixed run.
    if EXPECT_RUN_ID="${CROSS_RUN_ID:-}" EXPECT_REUSED="${reused}" \
       bash "${REPO_ROOT}/linux/scripts/verify-manifest-freshness.sh" --tag "${IMAGE_NAME##*:}"; then
      log "[manifest] freshness verified: every child matches its per-arch tag and shares this run's id"
    elif [ "${MANIFEST_FRESHNESS_STRICT:-0}" = "1" ]; then
      err "[manifest] freshness check FAILED and MANIFEST_FRESHNESS_STRICT=1"
    else
      warn "[manifest] freshness check FAILED — the published index does not match this run (advisory; set MANIFEST_FRESHNESS_STRICT=1 to make this fatal)"
    fi
  fi
  return 0
}

# Stamps this run's build keys, then, on a publishing build, keeps each published arch outside the targets that still matches.
_manifest_plan_reuse() {
  local -a arches=()
  runtime_reuse_mode >/dev/null || exit 2
  RUNTIME_INDEX_ARCHES="${TARGET_ARCHES}"
  # A dry run builds nothing to stamp and must not reach the registry.
  is_dry_run && return 0
  mapfile -t arches < <(arch_list_to_words "${TARGET_ARCHES}" | sed '/^$/d')
  runtime_build_keys_export "${arches[@]}"
  [ "${BUILD_IMAGES}" -eq 1 ] && [ "${CREATE_MANIFEST}" -eq 1 ] || return 0
  runtime_reuse_plan "${IMAGE_NAME}" "${TARGET_ARCHES}"
  if [ -n "${RUNTIME_REUSED_REFS}" ]; then
    log "[runtime-reuse] the index lists [${RUNTIME_INDEX_ARCHES}]; every gate reads every child (RUNTIME_REUSE_CHILDREN=0 rebuilds instead)"
  fi
  return 0
}

# --gates-only ends the run here: the gates on the pushed images, then exit (no build, push or manifest).
_manifest_exit_after_gates_if_requested() {
  [ "${GATES_ONLY}" -eq 1 ] || return 0
  _manifest_gates_only || exit 1
  log "[gates-only] every gate passed on the existing per-arch images; nothing built, pushed or indexed"
  exit 0
}

main() {
  run_runtime_arg_loop usage _manifest_extra_arg "$@"

  if [ -z "${IMAGE_NAME}" ]; then
    err "--image is required"
  fi

  runtime_prepare_flow "${IMAGE_NAME}"

  # One run-id for every wrapper so the coherence gate passes on a same-run push.
  : "${CROSS_RUN_ID:=runtime-$(date -u +%Y%m%d-%H%M%S)-$$}"
  export CROSS_RUN_ID

  # Resolve provenance ONCE (exported — each arch builds in a subshell).
  : "${CROSS_BUILD_DATE:=$(date -u +%Y-%m-%dT%H:%M:%SZ)}"
  : "${CROSS_VCS_REF:=$(git -C "${REPO_ROOT:-.}" rev-parse HEAD 2>/dev/null || true)}"
  export CROSS_BUILD_DATE CROSS_VCS_REF
  # The app too: every arch of one index builds the same OrchestrANT commit.
  runtime_resolve_app_ref
  _manifest_drop_mode >/dev/null || exit 2

  _manifest_exit_after_gates_if_requested

  # Nothing pushed means manifest create has no descriptors and dies "no such manifest".
  if [ "${CROSS_NO_PUSH:-0}" = "1" ] && [ "${CREATE_MANIFEST}" -eq 1 ]; then
    log "CROSS_NO_PUSH=1 — skipping multi-arch manifest creation (no pushed per-arch refs to index)"
    CREATE_MANIFEST=0
  fi
  runtime_step_phase reuse-plan _manifest_plan_reuse

  # Everything after this publishes an index over wrappers that already exist.
  if [ "${BUILD_IMAGES}" -eq 1 ]; then
    log "Building ${ARTIFACT_BUILD_MODE} runtime package flow for architectures: ${TARGET_ARCHES}"
    _manifest_build_and_smoke
  else
    log "Creating manifest only for architectures: ${TARGET_ARCHES}"
  fi

  # Publish the multi-arch manifest only after every per-arch image passed its smoke.
  if [ "${CREATE_MANIFEST}" -eq 1 ]; then
    runtime_step_phase manifest create_manifest
    runtime_step_phase freshness _manifest_check_freshness
  fi
  runtime_step_phase drop-pushed _manifest_drop_pushed_images
}

main "$@"
