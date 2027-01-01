# shellcheck shell=bash
# Per-arch runtime image builds; sourced by artifact-common.sh, whose helpers it relies on.

# Operator switch: set, the package and wrapper builds re-run every RUN (append_fresh_run_args_when).
: "${RUNTIME_NO_CACHE:=}"

# Immutable android digest (RUNTIME_ANDROID_PIN_<arch>): the package's ARTIFACT_IMAGE and its recorded parent.
runtime_android_pin() {
  local arch="$1" var pin
  var="$(runtime_android_pin_varname "${arch}")"
  pin="${!var:-}"
  # A local android layout is this run's: the published image never stands in. docs/linux-cross-builds.md#the-wrappers-wheelhouse-two-deliveries
  if runtime_use_local_artifact_context; then
    runtime_android_pin_in_layout "${arch}" "${pin}" || return 1
    printf '%s' "${pin}"
    return 0
  fi
  if [ -n "${pin}" ]; then
    printf '%s' "${pin}"
    return 0
  fi
  # A resumed run has no pin: resolve the tag so provenance survives (best effort; needs a configured repo).
  local _rap_tag=""
  if declare -F registry_pin_ref >/dev/null 2>&1 \
     && declare -F cross_android_tag >/dev/null 2>&1 \
     && [ -n "${IMAGE_REPO:-${IMAGE_REGISTRY_PREFIX:-}}" ]; then
    _rap_tag="$(cross_android_tag "${arch}" 2>/dev/null || true)"
    [ -z "${_rap_tag}" ] || pin="$(registry_pin_ref "${NERDCTL_BIN:-nerdctl}" "${_rap_tag}" 2>/dev/null || true)"
  fi
  printf '%s' "${pin}"
}

# <arch>: its flutter image by digest (RUNTIME_FLUTTER_PIN_<arch>, else what the tag names now); empty where no such stage runs.
runtime_flutter_pin() {
  local arch="$1" var
  cross_stage_applies flutter "${arch}" || return 0
  var="$(runtime_flutter_pin_varname "${arch}")"
  resolve_pin "${!var:-}" "$(cross_flutter_tag "${arch}")"
}

# <arch> <pin>: rc 1 unless <pin> is a digest that the android layout the package reads holds.
runtime_android_pin_in_layout() {
  local arch="$1" pin="$2" var dir digests
  var="$(runtime_android_pin_varname "${arch}")"
  case "${pin}" in
    *@sha256:*) ;;
    *)
      printf '[ERROR] %s is %s: under ARTIFACT_CONTEXT_ROOT the runtime lane needs the digest of the android image this run built\n' \
        "${var}" "${pin:-unset}" >&2
      return 1
      ;;
  esac
  [ "${ARTIFACT_CONTEXT_MODE:-oci}" = oci ] || return 0
  dir="$(runtime_artifact_context_dir "${arch}")" || return 1
  digests="$(oci_layout_digests "${dir}")"
  if ! printf '%s\n' "${digests}" | grep -qxF "${pin##*@}"; then
    printf '[ERROR] %s=%s, but the android layout %s holds %s; the package and the wheels would come from different images\n' \
      "${var}" "${pin}" "${dir}" "${digests:-no manifest}" >&2
    return 1
  fi
}

# <arch> <pin>: the android tag, once it holds <pin>'s digest, so the wheel extraction never pulls another image.
runtime_android_store_ref() {
  local arch="$1" pin="$2" tag have=""
  # inspect finds <repo>@sha256 by digest, but create resolves only a stored name. docs/linux-cross-failures.md#a-no-push-wrapper-build-resolves-its-android-pin-in-the-registry
  tag="$(cross_android_tag "${arch}" 2>/dev/null || true)"
  if [ -n "${tag}" ]; then
    have="$("${NERDCTL_BIN:-nerdctl}" image inspect --mode=native --format '{{.Image.Target.Digest}}' "${tag}" 2>/dev/null || true)"
  fi
  if [ -n "${have}" ] && [ "${pin}" = "${pin%@*}@${have}" ]; then
    printf '%s' "${tag}"
    return 0
  fi
  printf '[ERROR] no local image holds %s for %s: %s holds %s; the wheels must come from the android image the package reads\n' \
    "${pin}" "${arch}" "${tag:-no android tag}" "${have:-nothing}" >&2
  return 1
}

# Exporter spec carrying the ancestry annotations; degrades to type=image,name=<tag>, so it can always replace -t.
runtime_image_output_arg() {
  local tag="$1" parent_pin="${2:-}" parent_stage="${3:-}" run_id="${4:-}"
  local ann=""
  if declare -F ancestry_output_annotations >/dev/null 2>&1; then
    ann+="$(ancestry_output_annotations "${parent_pin}" "${parent_stage}")"
  fi
  if declare -F ancestry_run_id_annotation >/dev/null 2>&1; then
    ann+="$(ancestry_run_id_annotation "${run_id}")"
  fi
  printf 'type=image,name=%s%s' "${tag}" "${ann}"
}

# How the runtime stage passes context and provenance: docs/cross-build-verification.md
append_runtime_image_output() {
  local -n _ario_out=$1
  local tag="$2"
  # Arg 3 (will_push) is unused: labels are free on the -t path, so provenance is stamped either way.
  local parent_pin="${4:-}" parent_stage="${5:-}"

  _ario_out+=(-t "${tag}")
  # nerdctl's default packs with gzip on one core, and the push packs again: docs/cross-build-verification.md#runtime-image-push-retries
  [ "${CROSS_LAYER_COMPRESSION:-zstd}" != zstd ] || _ario_out+=(--output "type=docker,compression=zstd,oci-mediatypes=true")

  # Provenance as labels: they ride the image config through -t and the push, which annotations cannot.
  if declare -F ancestry_label_args >/dev/null 2>&1; then
    ancestry_label_args _ario_out "${parent_pin}" "${parent_stage}" "${CROSS_RUN_ID:-}"
  fi
}

_runtime_finish_stage() {
  local kind="$1"
  local arch="$2"
  local tag="$3"
  local parent_kind="${4:-}"

  if runtime_use_local_stage_context_outputs; then
    local context_dir
    context_dir="$(runtime_stage_context_dir "${kind}" "${arch}")"
    # Return the failure: errexit is off under run_parallel_arch_loop, and the next line deletes the only copy.
    export_image_to_oci_layout "${NERDCTL_BIN:-nerdctl}" "${tag}" "${context_dir}" || return 1
    remove_local_image_if_exists "${NERDCTL_BIN:-nerdctl}" "${tag}"
  else
    if runtime_pushes_intermediate_images; then
      runtime_push_tag "${tag}" || return 1
    fi
    if [ "${kind}" != "wrapper" ] || ! runtime_pushes_wrapper_images; then
      runtime_refresh_stage_context "${kind}" "${arch}" "${tag}"
    fi
  fi

  if [ -n "${parent_kind}" ]; then
    runtime_remove_stage_context "${parent_kind}" "${arch}"
  fi
}

runtime_build_base_image() {
  local arch="$1"
  local tag context_dir
  local -a build_args=()

  tag="$(runtime_base_tag "${arch}")"
  append_common_build_args build_args "${arch}"
  append_runtime_base_parent_build_arg build_args

  if is_dry_run; then
    log "[DRY RUN] would build base image ${tag} (platform linux/${arch})"
    return 0
  fi

  # errexit is off here (see runtime_build_chain), so failures must be returned.
  run_nerdctl_build "${NERDCTL_BIN:-nerdctl}" \
    --pull=true \
    --platform "linux/${arch}" \
    -t "${tag}" \
    -f "${BASE_DOCKERFILE_PATH}" \
    "${build_args[@]}" \
    . || return 1

  if runtime_use_local_stage_context_outputs; then
    context_dir="$(runtime_stage_context_dir base "${arch}")"
    _export_container_rootfs "${NERDCTL_BIN:-nerdctl}" "${tag}" "${context_dir}" || return 1
    remove_local_image_if_exists "${NERDCTL_BIN:-nerdctl}" "${tag}"
    return 0
  fi

  if runtime_pushes_intermediate_images; then
    runtime_push_tag "${tag}" || return 1
  fi

  runtime_refresh_stage_context base "${arch}" "${tag}"
}

# Arches whose package keeps the host payload; amd64 alone runs the x86_64-host Android SDK. docs/artifact-copy-completeness.md#the-host-payload-stays-with-the-host-that-runs-it
runtime_host_payload_arches() {
  local list="${HOST_PAYLOAD_ARCHES:-amd64}" re='^(,(amd64|arm64|riscv64))+,$'
  if [ "${list}" = none ] || [[ ",${list}," =~ ${re} ]]; then
    printf '%s' "${list}"
    return 0
  fi
  printf '[ERROR] HOST_PAYLOAD_ARCHES=%s: expected a comma list of amd64, arm64 and riscv64, or none\n' "${list}" >&2
  return 2
}

# <arch> -> on|off, Dockerfile.package's HOST_PAYLOAD for that arch's package image.
runtime_host_payload() {
  local arch="$1" list plat
  list="$(runtime_host_payload_arches)" || return 2
  # Only an amd64 build host installs the SDK (android_build_host_supported), so no other artifact has one to keep.
  plat="$(runtime_artifact_platform "${arch}")" || return 1
  [ "${plat}" = linux/amd64 ] || { printf '%s' off; return 0; }
  case ",${list}," in
    *",${arch},"*) printf '%s' on ;;
    *) printf '%s' off ;;
  esac
}

# Per-stage build args, appended after append_common_build_args
append_package_build_args() {
  local -n _apba_out=$1
  local arch="$2" parent_image="$3" artifact_image="$4" package_base_stage="$5"
  # A local, so a failure stops here instead of an empty ARTIFACT_PLATFORM letting BuildKit pick the wrong image.
  local _apba_plat _apba_payload _apba_flutter
  _apba_plat="$(runtime_artifact_platform "${arch}")" || return 1
  [ -n "${_apba_plat}" ] || { err "ARTIFACT_PLATFORM resolved empty for ${arch}"; return 1; }
  _apba_payload="$(runtime_host_payload "${arch}")" || return 1
  _apba_out+=(
    --build-arg "BASE_IMAGE=${parent_image}"
    --build-arg "ARTIFACT_IMAGE=${artifact_image}"
    --build-arg "PACKAGE_BASE_STAGE=${package_base_stage}"
    --build-arg "ARTIFACT_PLATFORM=${_apba_plat}"
    --build-arg "BUILD_MODE=${ARTIFACT_BUILD_MODE}"
    --build-arg "TARGET_ARCH=${arch}"
    --build-arg "HOST_PAYLOAD=${_apba_payload}"
  )
  # Always the published one: a --no-push run writes no flutter layout. docs/linux-cross-builds.md#the-handoff-layouts-lifetime
  _apba_flutter="$(runtime_flutter_pin "${arch}")" || return 1
  if [ -n "${_apba_flutter}" ]; then
    log "[runtime] ${arch}: Flutter SDK and engine from ${_apba_flutter}"
    _apba_out+=(--build-arg "FLUTTER_ENGINE_FROM=${_apba_flutter}")
  fi
}

append_wrapper_build_args() {
  local -n _awba_out=$1
  local arch="$2" parent_image="$3"
  # OCI created/revision labels; VCS_REF stays "" outside a git checkout.
  local _prov_date _prov_ref
  # Prefer the run-level values so every child of one index agrees.
  _prov_date="${CROSS_BUILD_DATE:-$(date -u +%Y-%m-%dT%H:%M:%SZ)}"
  _prov_ref="${CROSS_VCS_REF:-$(git -C "${REPO_ROOT:-.}" rev-parse HEAD 2>/dev/null || true)}"
  _awba_out+=(
    --build-arg "BASE_IMAGE=${parent_image}"
    --build-arg "BUILD_MODE=native"
    --build-arg "TARGET_ARCH=${arch}"
    --build-arg "TORCH_APP_MODE=${TORCH_APP_MODE:-all}"
    --build-arg "BUILD_TYPE=${BUILD_TYPE:-Release}"
    --build-arg "BUILD_MEM_DIVISOR=$(cross_build_mem_divisor)"
    --build-arg "BUILD_DATE=${_prov_date}"
    --build-arg "VCS_REF=${_prov_ref}"
  )
  # The export root exists only in export mode and never falls back. docs/linux-cross-builds.md#the-wrappers-wheelhouse-two-deliveries
  if [ -n "${RUNTIME_WHEELS_EXPORT_ROOT:-}" ]; then
    runtime_wheels_wrapper_args _awba_out "${arch}" || return 1
  else
    _append_wheels_image_args _awba_out "${arch}" || return 1
  fi
  # Overrides pass only when set; a GPU wrapper defaults to its GPU pair, since the CPU defaults fail its gates.
  local _onnx_pkg="${ONNX_PACKAGE:-}" _torch_extra="${PYTORCH_EXTRA:-}" _pair=''
  if [ -z "${_onnx_pkg}" ] || [ -z "${_torch_extra}" ]; then
    _pair="$(runtime_gpu_backend_pair)" || return 1
  fi
  if [ -n "${_pair}" ]; then
    : "${_onnx_pkg:=${_pair% *}}" "${_torch_extra:=${_pair#* }}"
  fi
  append_optional_build_arg _awba_out ONNX_PACKAGE "${_onnx_pkg}"
  append_optional_build_arg _awba_out PYTORCH_EXTRA "${_torch_extra}"
}

# Image the wheels-source stage reads for <arch>, for both deliveries; empty means the WHEELS_IMAGE default.
runtime_wheels_image_ref() {
  local arch="$1" _wheels_image
  # The digest-pinned android ref, the same pin the manifest provenance records.
  _wheels_image="$(runtime_android_pin "${arch}")" || return 1
  # With a host infix or a variant, the default names another chain's android; name ours so a miss fails loudly.
  if [ -z "${_wheels_image}" ] && { [ -n "$(cross_build_host_infix)" ] || [ -n "$(cross_variant 2>/dev/null)" ]; }; then
    _wheels_image="$(cross_android_tag "${arch}" 2>/dev/null || true)"
  fi
  printf '%s' "${_wheels_image}"
}

# RUNTIME_WHEELS_SOURCE=image: the torch RUN bind-mounts /opt/wheels out of the android image.
_append_wheels_image_args() {
  local -n _awia_out=$1
  local arch="$2" _wheels_image _wheels_store _wheels_ctx
  _wheels_image="$(runtime_wheels_image_ref "${arch}")" || return 1
  [ -n "${_wheels_image}" ] || return 0
  # A stage name remains a named context when a digest-pinned image reference would reach the registry resolver.
  if runtime_use_local_artifact_context; then
    _wheels_store="$(runtime_android_store_ref "${arch}" "${_wheels_image}")" || return 1
    _wheels_ctx="$(runtime_wheels_context_dir "${arch}" "${_wheels_store}")" || return 1
    _awia_out+=(--build-arg WHEELS_IMAGE=runtime_wheels --build-context "runtime_wheels=${_wheels_ctx}")
  else
    _awia_out+=(--build-arg "WHEELS_IMAGE=${_wheels_image}")
  fi
  return 0
}

# "<ONNX_PACKAGE> <PYTORCH_EXTRA>" for a GPU wrapper (rocm takes the CPU ORT: its MIGraphX EP is the plugin), empty for CPU; the rocm torch is the chain's own build.
runtime_gpu_backend_pair() {
  if [ "${ENABLE_NVIDIA:-false}" = "true" ]; then
    if [ -z "${PYTORCH_CUDA_INDEX:-}" ]; then
      printf '%s\n' 'ERROR: PYTORCH_CUDA_INDEX is unset; versions.env names the CUDA torch line the nvidia wrapper installs' >&2
      return 1
    fi
    printf '%s' "onnxruntime-gpu pytorch-${PYTORCH_CUDA_INDEX}"
  elif [ "${ENABLE_AMD:-false}" = "true" ]; then
    printf '%s' 'onnxruntime pytorch-rocm10'
  fi
}

# Resolve APP_REF to a commit once per run. docs/linux-cross-builds.md#the-app-the-wrapper-builds
runtime_resolve_app_ref() {
  local _rar_ref="${APP_REF:-}" _rar_out _rar_sha
  local _rar_url='https://github.com/Kataglyphis/OrchestrANT.git'
  if [ -z "${_rar_ref}" ]; then
    err "APP_REF is empty: versions.env names the OrchestrANT ref the wrapper builds"
  fi
  if [[ "${_rar_ref}" =~ ^[0-9a-f]{40}$ ]]; then
    log "APP_REF ${_rar_ref} is a commit; building it as given"
    return 0
  fi
  if ! _rar_out="$(GIT_TERMINAL_PROMPT=0 git ls-remote "${_rar_url}" \
      "refs/heads/${_rar_ref}" "refs/tags/${_rar_ref}" "refs/tags/${_rar_ref}^{}" 2>&1)"; then
    if is_dry_run; then
      warn "[DRY RUN] cannot reach ${_rar_url}; APP_REF stays ${_rar_ref}"
      return 0
    fi
    err "cannot resolve APP_REF=${_rar_ref} at ${_rar_url}: ${_rar_out}"
  fi
  # A branch wins over a same-named tag; an annotated tag gives the commit it peels to.
  _rar_sha="$(printf '%s\n' "${_rar_out}" | awk -v r="${_rar_ref}" '
    $2 == "refs/heads/" r      { head = $1 }
    $2 == "refs/tags/" r "^{}" { peeled = $1 }
    $2 == "refs/tags/" r       { tag = $1 }
    END { print (head != "" ? head : (peeled != "" ? peeled : tag)) }')"
  if [ -z "${_rar_sha}" ]; then
    err "APP_REF=${_rar_ref} names no branch or tag of ${_rar_url}"
  fi
  log "APP_REF ${_rar_ref} -> ${_rar_sha}"
  APP_REF="${_rar_sha}"
  export APP_REF
}

# Package and smoke must resolve the same local context or immutable android parent.
_runtime_package_artifact_context() {
  local arch="$1" android_pin="$2" mode context
  local -n _runtime_artifact_result="$3" _runtime_artifact_args="$4"
  if runtime_use_local_artifact_context; then
    mode="${ARTIFACT_CONTEXT_MODE:-oci}"
    context="$(runtime_artifact_context_ref "${arch}" "${mode}")"
    _runtime_artifact_result=runtime_artifact
    _runtime_artifact_args+=(--build-context "runtime_artifact=${context}")
  else
    _runtime_artifact_result="$(runtime_artifact_image_ref "${arch}")"
    [ -z "${android_pin}" ] || _runtime_artifact_result="${android_pin}"
  fi
}

runtime_build_package_image() {
  : "${PACKAGE_DOCKERFILE_TARGET:=package}"
  local arch="$1"
  local tag parent_image parent_context_dir
  local artifact_image
  local -a build_args=()

  tag="$(runtime_package_tag "${arch}")"
  append_common_build_args build_args "${arch}"
  append_runtime_accelerator_build_args build_args "${arch}"

  # Prefer the immutable android digest; without a threaded pin the mutable tag is used.
  local _android_pin
  _android_pin="$(runtime_android_pin "${arch}")" || return 1

  _runtime_package_artifact_context "${arch}" "${_android_pin}" artifact_image build_args

  _runtime_resolve_parent_context base "${arch}" parent_image parent_context_dir build_args

  if is_dry_run; then
    log "[DRY RUN] would build package image ${tag} (platform linux/${arch})"
    return 0
  fi

  append_package_build_args build_args "${arch}" "${parent_image}" "${artifact_image}" package-image || return 1

  local _rb_pull="--pull=true"
  runtime_pushes_intermediate_images || _rb_pull="--pull=false"
  # Record the android parent-digest only when the package is pushed; the local path keeps a plain -t.
  local _pkg_push=0
  runtime_pushes_intermediate_images && _pkg_push=1
  local -a _pkg_out=()
  append_runtime_image_output _pkg_out "${tag}" "${_pkg_push}" "${_android_pin}" android
  # RUNTIME_NO_CACHE=1 re-runs every RUN of the package build; a COPY layer stays content-addressed.
  local -a _pkg_fresh=()
  append_fresh_run_args_when "${RUNTIME_NO_CACHE:-}" _pkg_fresh "${PACKAGE_DOCKERFILE_PATH}" || return 1
  run_nerdctl_build "${NERDCTL_BIN:-nerdctl}" \
    "${_rb_pull}" \
    "${_pkg_fresh[@]}" \
    --platform "linux/${arch}" \
    --target "${PACKAGE_DOCKERFILE_TARGET}" \
    "${_pkg_out[@]}" \
    -f "${PACKAGE_DOCKERFILE_PATH}" \
    "${build_args[@]}" \
    . || return 1

  _runtime_finish_stage package "${arch}" "${tag}" base
}

# Runs the smoke target on the package image the wrapper builds on. WRAPPER_SMOKE_GATE=0 skips.
_runtime_run_package_smoke() {
  local arch="$1"

  is_dry_run && { log "[DRY RUN] would run wrapper-smoke gate for ${arch}"; return 0; }

  if [ "${WRAPPER_SMOKE_GATE:-1}" = "0" ]; then
    log "[smoke] wrapper-smoke gate skipped (WRAPPER_SMOKE_GATE=0)"
    return 0
  fi

  local package_image parent_context_dir
  local -a build_args=()
  append_common_build_args build_args "${arch}"
  _runtime_resolve_parent_context package "${arch}" package_image parent_context_dir build_args || return 1
  build_args+=(--build-arg "SMOKE_BASE=${package_image}" --build-arg "TARGET_ARCH=${arch}")

  log "[smoke] running wrapper-smoke gate for ${arch} (target wrapper-smoke)"

  # An unnamed image output keeps nothing; nerdctl's default loads the whole image into containerd.
  run_nerdctl_build "${NERDCTL_BIN:-nerdctl}" \
    --pull=false \
    --platform "linux/${arch}" \
    --target wrapper-smoke \
    --output type=image \
    -f "${PACKAGE_DOCKERFILE_PATH}" \
    "${build_args[@]}" \
    . || return 1

  log "[smoke] wrapper-smoke gate PASSED for ${arch}"
}

_runtime_build_wrapper() {
  local arch="$1"
  local -n _wrapper_tag_out=$2
  local -n _wrapper_parent_image_out=$3
  local -n _wrapper_build_args_out=$4

  _wrapper_tag_out="$(runtime_wrapper_tag "${arch}")"
  append_common_build_args _wrapper_build_args_out "${arch}"
  append_runtime_accelerator_build_args _wrapper_build_args_out "${arch}"

  local parent_context_dir
  _runtime_resolve_parent_context package "${arch}" _wrapper_parent_image_out parent_context_dir _wrapper_build_args_out

  if is_dry_run; then
    log "[DRY RUN] would build wrapper image ${_wrapper_tag_out} (platform linux/${arch})"
    return 0
  fi

  append_wrapper_build_args _wrapper_build_args_out "${arch}" "${_wrapper_parent_image_out}" || return 1
  # Dockerfile.torch's HailoRT RUN mounts sccache_s3; without it a pruned cache mount recompiles under QEMU.
  if declare -F _cross_build_append_sccache_s3_secret >/dev/null 2>&1; then
    _cross_build_append_sccache_s3_secret _wrapper_build_args_out
  fi

  local _rb_pull="--pull=true"
  runtime_pushes_intermediate_images || _rb_pull="--pull=false"
  # The wrapper goes live, so record the run-id and its nearest registry-resident ancestor, android.
  local _wrap_push=0
  runtime_pushes_wrapper_images && _wrap_push=1
  local -a _wrap_out=()
  local _wrap_android
  _wrap_android="$(runtime_android_pin "${arch}")" || return 1
  append_runtime_image_output _wrap_out "${_wrapper_tag_out}" "${_wrap_push}" "${_wrap_android}" android
  ! declare -F runtime_build_key_label_args >/dev/null || runtime_build_key_label_args _wrap_out "${arch}"
  # RUNTIME_NO_CACHE=1 applies here too, so a fresh run is fresh end to end.
  local -a _wrap_fresh=()
  append_fresh_run_args_when "${RUNTIME_NO_CACHE:-}" _wrap_fresh "${WRAPPER_DOCKERFILE_PATH:-linux/Dockerfile.torch}" || return 1
  run_nerdctl_build "${NERDCTL_BIN:-nerdctl}" \
    "${_rb_pull}" \
    "${_wrap_fresh[@]}" \
    --platform "linux/${arch}" \
    "${_wrap_out[@]}" \
    -f "${WRAPPER_DOCKERFILE_PATH:-linux/Dockerfile.torch}" \
    "${_wrapper_build_args_out[@]}" \
    . || return 1

  runtime_assert_provenance_stamped "${_wrapper_tag_out}" || return 1
}

# Reads the stamp back: fails only on a missing or foreign run-id, warns if unreadable; ANCESTRY_STAMP_ENFORCE=0 overrides.
runtime_assert_provenance_stamped() {
  : "${ANCESTRY_STAMP_ENFORCE:=1}"
  local tag="$1" rc=0 value="" why=""

  is_dry_run && return 0
  [ -n "${CROSS_RUN_ID:-}" ] || return 0          # nothing was asked for
  declare -F ancestry_recorded_label >/dev/null 2>&1 || return 0

  # scope=local: before the push, the default reader's registry-copy guard rejects every fresh wrapper.
  value="$(ancestry_recorded_label "${tag}" "${ANCESTRY_RUN_ID_KEY}" local)" || rc=$?
  case "${rc}" in
    0)
      [ "${value}" = "${CROSS_RUN_ID}" ] && return 0
      # A tag from an earlier run: the build never re-tagged, which a presence check cannot see.
      why="carries run-id '${value}', not the '${CROSS_RUN_ID}' this build stamped (stale local tag — the build never re-tagged)"
      ;;
    2) why="was built WITHOUT the run-id label this build stamped (CROSS_RUN_ID=${CROSS_RUN_ID})" ;;
    *)
      warn "[ancestry] could not read ${tag} back to confirm its provenance stamp — proceeding (inspect unavailable, not a missing stamp)"
      return 0
      ;;
  esac

  if [ "${ANCESTRY_STAMP_ENFORCE}" = "0" ]; then
    warn "[ancestry] ${tag} ${why} (ANCESTRY_STAMP_ENFORCE=0, continuing)"
    return 0
  fi
  warn "[ancestry] ${tag} ${why}"
  warn "[ancestry]   the provenance mechanism is silently inert again — refusing to hand on an unverifiable image"
  warn "[ancestry]   (set ANCESTRY_STAMP_ENFORCE=0 to override)"
  return 1
}

# _runtime_wrapper_then_ship <arch> <ship-fn> [extra...]: build, wait for the smoke verdict, then ship (ship-fn dry|ship tag arch ...).
_runtime_wrapper_then_ship() {
  local arch="$1" ship="$2"
  shift 2
  local tag parent_image
  local -a build_args=()

  # errexit is off here, so a failed build cannot reach the ship step; this timer stops before the gate wait.
  _runtime_timed wrapper-build "${arch}" _runtime_build_wrapper "${arch}" tag parent_image build_args || { _runtime_smoke_wait "${arch}" || true; return 1; }

  if is_dry_run; then
    "${ship}" dry "${tag}" "${arch}" "$@"
    return
  fi
  # Nothing ships past a red wrapper-smoke gate.
  _runtime_smoke_wait "${arch}" || return 1
  # Only now: the gate reads the package's layout as well.
  runtime_remove_stage_context package "${arch}"
  "${ship}" ship "${tag}" "${arch}" "$@"
}

# The image variant: the wrapper goes to the registry as it is.
_runtime_ship_image() {
  local mode="$1" tag="$2" arch="$3"
  if [ "${mode}" = dry ]; then
    log "[DRY RUN] would push wrapper image ${tag}"
    return 0
  fi
  if runtime_pushes_wrapper_images; then
    _runtime_push_wrapper_tag "${tag}" "${arch}" || return 1
  fi
}

# The rootfs variant: export the rootfs beside the artifacts first, then push as the image variant does.
_runtime_ship_rootfs() {
  local mode="$1" tag="$2" arch="$3" rootfs_dir="$4" artifact_dir
  if [ "${mode}" = dry ]; then
    log "[DRY RUN] would export rootfs from ${tag} to ${rootfs_dir} and push"
    return 0
  fi
  artifact_dir="$(dirname "${rootfs_dir}")"
  export_rootfs_from_image "${NERDCTL_BIN:-nerdctl}" "${tag}" "${artifact_dir}" || return 1
  if runtime_pushes_wrapper_images; then
    _runtime_push_wrapper_tag "${tag}" "${arch}" || return 1
  fi
}

runtime_build_wrapper_image() {
  _runtime_wrapper_then_ship "$1" _runtime_ship_image
}

runtime_build_wrapper_rootfs() {
  _runtime_wrapper_then_ship "$1" _runtime_ship_rootfs "$2"
}

# The orchestrators' background pusher when loaded (lib-runtime-push.sh), else the inline push.
_runtime_push_wrapper_tag() {
  if declare -F runtime_push_wrapper >/dev/null 2>&1; then
    runtime_push_wrapper "$1" "$2"
    return
  fi
  runtime_push_tag "$1"
}

runtime_build_chain() {
  local arch="$1"
  local rootfs_dir="${2:-}"
  local -a wrapper=(runtime_build_wrapper_image "${arch}")
  [ -z "${rootfs_dir}" ] || wrapper=(runtime_build_wrapper_rootfs "${arch}" "${rootfs_dir}")
  # This arch's BuildKit output goes to its own log; the chain log keeps the status lines.
  # shellcheck disable=SC2034 # build-helpers.sh reads this per-arch path in run_nerdctl_build.
  RUN_NERDCTL_LOG="$(cross_stage_log_redirect "runtime-${arch}")"
  export RUN_NERDCTL_LOG

  # One && chain, since run_parallel_arch_loop's `if !` disables errexit for the whole tree.
  if _runtime_build_parents "${arch}" &&
    _runtime_smoke_start "${arch}" &&
    _runtime_timed wrapper "${arch}" "${wrapper[@]}"; then
    return 0
  fi
  # A failed step leaves its parent's tree behind, and the next arch's lane needs that space.
  runtime_remove_stage_context base "${arch}"
  runtime_remove_stage_context package "${arch}"
  return 1
}

_RUNTIME_SMOKE_PID=""

# Smoke and wrapper both build FROM package and read nothing of each other. docs/linux-cross-builds.md#the-wrapper-smoke-gate-runs-beside-the-wrapper-build
_runtime_smoke_start() {
  local arch="$1"
  _RUNTIME_SMOKE_PID=""
  if [ "${RUNTIME_SMOKE_OVERLAP:-1}" = "0" ] || is_dry_run; then
    _runtime_timed smoke "${arch}" _runtime_run_package_smoke "${arch}"
    return
  fi
  log "[runtime-smoke] arch=${arch}: the wrapper-smoke gate runs beside the wrapper build (RUNTIME_SMOKE_OVERLAP=0 runs it first)"
  ( trap - INT QUIT
    _runtime_timed smoke "${arch}" _runtime_run_package_smoke "${arch}" 2>&1 | sed -u "s/^/[smoke ${arch}] /"
    exit "${PIPESTATUS[0]}" ) &
  _RUNTIME_SMOKE_PID=$!
}

# The background gate's verdict, before anything of the arch ships; a no-op once taken.
_runtime_smoke_wait() {
  local arch="$1" rc=0 t0
  [ -n "${_RUNTIME_SMOKE_PID:-}" ] || return 0
  t0="$(date +%s)"
  wait "${_RUNTIME_SMOKE_PID}" || rc=$?
  _RUNTIME_SMOKE_PID=""
  log "[runtime-timing] arch=${arch} step=smoke-wait secs=$(( $(date +%s) - t0 )) rc=${rc}"
  return "${rc}"
}

# Heartbeats show progress; SIGKILL on interrupt closes a timer exec race (CON157).
_runtime_heartbeat() {
  local step="$1" arch="$2" t0="$3" next="${RUNTIME_HEARTBEAT_FIRST_SECS:-900}" secs left
  trap 'kill -KILL "${!:-}" 2>/dev/null || true; wait "${!:-}" 2>/dev/null || true; exit 0' TERM INT
  # Short naps: a lane that is stopped by its pid alone never reaches the line that ends this.
  while kill -0 "$$" 2>/dev/null; do
    secs=$(( $(date +%s) - t0 ))
    if [ "${secs}" -ge "${next}" ]; then
      log "[heartbeat ${arch} ${step}] elapsed $(( secs / 60 )) min"
      next=$(( secs + ${RUNTIME_HEARTBEAT_EVERY_SECS:-600} ))
    fi
    left=$(( next - secs ))
    [ "${left}" -le 10 ] || left=10
    sleep "${left}" & wait "$!" || exit 0
  done
}

# <step> <arch> <cmd...>: logs the step's wall time. docs/cross-build-verification.md#measuring-the-torch-runs-wait-before-uv-venv
_runtime_timed() {
  local step="$1" arch="$2" t0 rc=0 hb=""
  shift 2
  t0="$(date +%s)"
  if ! is_dry_run; then
    parallel_require_child_stop || return $?
    _runtime_heartbeat "${step}" "${arch}" "${t0}" &
    hb=$!
  fi
  runtime_step_run "${arch}" "${step}" "$@" || rc=$?
  if [ -n "${hb}" ]; then
    parallel_stop_child_advisory "${hb}"
  fi
  log "[runtime-timing] arch=${arch} step=${step} secs=$(( $(date +%s) - t0 )) rc=${rc}"
  return "${rc}"
}

runtime_write_artifact_metadata() {
  local arch="$1"
  local output_dir="$2"

  mkdir -p "${output_dir}"
  cat > "${output_dir}/artifact.env" <<EOF
TARGET_ARCH=${arch}
SOURCE_IMAGE=$(runtime_wrapper_tag "${arch}")
PACKAGE_IMAGE=$(runtime_package_tag "${arch}")
BASE_IMAGE=$(runtime_base_tag "${arch}")
ARTIFACT_IMAGE=$(runtime_artifact_image_ref "${arch}")
EOF
}

runtime_usage_description() {
  local key="$1" description
  case "$key" in
    '--image-repo REPO') description='Image repository (default: ghcr.io/kataglyphis/kataglyphis_beschleuniger)' ;;
    '--target-arches LIST') description='Comma-separated target list (default: amd64,arm64,riscv64)' ;;
    '--architectures LIST') description='Alias for --target-arches' ;;
    --parallel-archs) description='Build per-architecture images in parallel' ;;
    '--max-parallel-archs N') description='Max concurrent arch builds (default: nproc, 4 if unknown)' ;;
    NERDCTL_BIN) description='nerdctl executable to use' ;;
    TARGET_ARCHES) description='Comma-separated architecture list' ;;
    TARGET_ARCH) description='Alias for TARGET_ARCHES' ;;
    ARCHITECTURES) description='Alias for TARGET_ARCHES' ;;
    USE_FAST_UBUNTU_MIRROR) description='Set to true to replace archive/security/ports Ubuntu mirrors' ;;
    FAST_UBUNTU_MIRROR_URL) description='Mirror URL used when the fast mirror is enabled' ;;
    FAST_UBUNTU_PORTS_MIRROR_URL) description='Optional ports mirror URL used when the fast mirror is enabled' ;;
    *) printf 'Unknown shared help row: %s\n' "$key" >&2; return 1 ;;
  esac
  printf '%s' "$description"
}

# The public help layouts differ, so callers supply the original description column.
runtime_usage_row() {
  local key="$1" column="$2" description padding
  description="$(runtime_usage_description "$key" "${3:-runtime}")" || return 1
  if [ "${3:-runtime}" = sdk ]; then
    case "$key" in
      '--max-parallel-archs N') description='Max concurrent arch builds (default: nproc)' ;;
      TARGET_ARCHES) description='Comma-separated target list' ;;
    esac
  elif [ "${3:-runtime}" = chain ] && [ "$key" = '--target-arches LIST' ]; then
    description='Comma-separated arch list (default: amd64,arm64,riscv64)'
  fi
  padding=$((column - 2 - ${#key}))
  [ "$padding" -gt 0 ] || padding=1
  printf '  %s%*s%s\n' "$key" "$padding" '' "$description"
}

runtime_usage_chain_arches() {
  runtime_usage_row '--target-arches LIST' 27 chain
  runtime_usage_row '--architectures LIST' 27 chain
}

# A shared description keeps both entrypoints aligned with the build flow.
runtime_usage_build_steps() {
  cat <<'EOF'
1. clean per-architecture base images
2. package images that layer target-built payload from cross-android-${arch}
EOF
  printf '3. final wrapper images (includes torch venv + app + runtime scripts)%s\n' "$1"
}

runtime_usage_shared_sections() {
  runtime_shared_usage_options
  cat
  runtime_shared_usage_env_overrides
}

# Options both runtime orchestrators document; they live here because this library handles them.
runtime_shared_usage_options() {
  cat <<'EOF'
  --image-prefix TAG            Prefix for built wrapper image tags
  --dry-run                    Print build commands without executing them
EOF
  runtime_usage_row --parallel-archs 32 runtime
  runtime_usage_row '--max-parallel-archs N' 32 runtime
  runtime_usage_row '--target-arches LIST' 32 runtime
  runtime_usage_row '--architectures LIST' 32 runtime
  cat <<'EOF'
  --artifact-image-prefix TAG   Cross tag prefix, or exact artifact image ref in native mode
  --artifact-build-mode MODE    Artifact source mode: cross or native (default: cross)
  --base-dockerfile PATH        Base Dockerfile (default: linux/Dockerfile.base)
  --package-dockerfile PATH     Package Dockerfile (default: linux/Dockerfile.package)
  --torch-dockerfile PATH       Alias for --wrapper-dockerfile (deprecated)
  --wrapper-dockerfile PATH     Final wrapper Dockerfile (default: linux/Dockerfile.torch)
  --torch-app-mode MODE         TORCH_APP_MODE for linux/Dockerfile.torch
  --fast-ubuntu-mirror          Replace Ubuntu archive/security/ports mirrors during Docker builds
  --fast-ubuntu-mirror-url URL  Archive mirror URL to use with --fast-ubuntu-mirror
  --fast-ubuntu-ports-mirror-url URL
                                 Optional mirror URL for ubuntu-ports entries
EOF
}

runtime_shared_usage_env_overrides() {
  cat <<'EOF'
Environment overrides:
EOF
  runtime_usage_row NERDCTL_BIN 31 runtime
  cat <<'EOF'
  BUILDKIT_HOST                Optional BuildKit socket/address passed to nerdctl build
EOF
  runtime_usage_row TARGET_ARCHES 31 runtime
  runtime_usage_row TARGET_ARCH 31 runtime
  runtime_usage_row ARCHITECTURES 31 runtime
  cat <<'EOF'
  RUNTIME_USE_LOCAL_CONTEXT_CHAIN
                                true/false/auto (default: auto)
  RUNTIME_CONTEXT_ROOT         Temporary directory root for local stage handoff
  BASE_DOCKERFILE_PATH         Base Dockerfile path
  BASE_PARENT_IMAGE            Optional parent image passed as BASE_IMAGE to the
                                selected base Dockerfile (for example a GPU base)
  PACKAGE_DOCKERFILE_PATH      Package Dockerfile path
  WRAPPER_DOCKERFILE_PATH      Final wrapper (torch) Dockerfile path
  TORCH_APP_MODE               TORCH_APP_MODE passed to linux/Dockerfile.torch
  ENABLE_NVIDIA                Optional accelerator flag passed to package/torch/wrapper builds
  ENABLE_AMD                   Optional accelerator flag passed to package/torch/wrapper builds
  ONNX_PACKAGE                 Optional torch ONNX package override
  PYTORCH_EXTRA                Optional torch PyTorch extra override
EOF
  runtime_usage_row USE_FAST_UBUNTU_MIRROR 31 runtime
  runtime_usage_row FAST_UBUNTU_MIRROR_URL 31 runtime
  runtime_usage_row FAST_UBUNTU_PORTS_MIRROR_URL 31 runtime
  cat <<'EOF'
  WRAPPER_SMOKE_GATE          1 (default) = run the wrapper-smoke gate after
                                package build; 0 = skip
  RUNTIME_WHEELS_SOURCE        Where the wrapper's /opt/wheels comes from: auto
                                (default, = image), image (the android image, as
                                before 2026-09-24) or export (a directory copied
                                out before each package build)
  HOST_PAYLOAD_ARCHES          Arches whose package keeps the x86_64-host Android
                                SDK and Rust toolchain: amd64 (default), a comma
                                list, or none
EOF
}
