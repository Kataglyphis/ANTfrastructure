# shellcheck shell=bash
# Fixtures shared by the two runtime-wheels suites; sourced after test-harness.sh.

# The CI image exports ONNX_PACKAGE and PYTORCH_EXTRA, which the wrapper would forward as operator pins.
rw_hermetic_env() {
  unset ONNX_PACKAGE PYTORCH_EXTRA ENABLE_NVIDIA ENABLE_AMD TORCH_APP_MODE BUILD_TYPE \
    RUNTIME_WHEELS_SOURCE RUNTIME_WHEELS_EXPORT_ROOT RUNTIME_NO_CACHE WRAPPER_DOCKERFILE_PATH \
    PUSH_IMAGES PUSH_INTERMEDIATE_IMAGES ARTIFACT_CONTEXT_ROOT ARTIFACT_CONTEXT_MODE NERDCTL_BIN \
    DRY_RUN PIN INFIX LOCAL_DIGEST EXPORT_FAIL EXPORT_RC EXPORT_WHEELS PACKAGE_HOOK \
    PUBLISHED IMAGE_REPO IMAGE_REGISTRY_PREFIX
}

# <file> <function>... -> their sources, one after another. Returns 1 when one is gone.
rw_fns() {
  local file="$1" fn
  shift
  for fn in "$@"; do
    t_fn_src "${file}" "${fn}" || return 1
  done
}

# A nerdctl stub logging argv to $NLOG (EXPORT_FAIL, LOCAL_DIGEST); as containerd, create cannot resolve the <repo>@sha256 inspect finds.
rw_nerdctl_dir() {
  local dir
  dir="$(mktemp -d)"
  cat > "${dir}/nerdctl" <<'STUB'
#!/usr/bin/env bash
echo "$*" >> "${NLOG}"
case "$1" in
  create)
    case "$2" in
      *@sha256:*) echo "level=fatal msg=\"failed to resolve image: $2: not found\"" >&2; exit 1 ;;
    esac
    echo cid42 ;;
  export) [ -n "${EXPORT_FAIL:-}" ] && exit 1; tar -cf - -C "${ROOTFS}" opt usr ;;
  image)
    ref="${*: -1}"
    case "${ref}" in
      *@sha256:*) [ "${ref##*@}" != "${LOCAL_DIGEST:-}" ] || printf '%s\n' "${ref##*@}" ;;
      *) printf '%s\n' "${LOCAL_DIGEST:-}" ;;
    esac ;;
esac
STUB
  chmod +x "${dir}/nerdctl"
  printf '%s' "${dir}"
}

# A rootfs holding a wheelhouse AND an unrelated tree, for that nerdctl to export.
rw_rootfs() {
  local dir
  dir="$(mktemp -d)"
  mkdir -p "${dir}/opt/wheels" "${dir}/opt/wheels-free-threaded" "${dir}/usr/lib"
  touch "${dir}/opt/wheels/x.whl" "${dir}/opt/wheels-free-threaded/x-1-cp314-cp314t-linux_x86_64.whl" "${dir}/usr/lib/big.so"
  printf '%s' "${dir}"
}

# The optional-arg helper append_wrapper_build_args calls, as a stub definition.
# shellcheck disable=SC2034  # read by the suites that source this file
RW_OPTIONAL_ARG_STUB='append_optional_build_arg() { local -n _o=$1; [ -n "$3" ] && _o+=(--build-arg "$2=$3"); return 0; }'

# Logging, the registry recorder and the no-op build helpers both runtime-lane suites stub alike.
# shellcheck disable=SC2034  # read by the suites that source this file
RW_LANE_STUBS='log() { printf "%s\n" "$*"; }
warn() { printf "%s\n" "$*" >&2; }
is_dry_run() { [ "${DRY_RUN:-0}" = 1 ]; }
_bool_truthy() { case "${1:-0}" in 1|true|yes|on) return 0 ;; esac; return 1; }
registry_pin_ref() { printf "REGISTRY %s\n" "$2" >> "${BLOG}"; printf "%s" "${PUBLISHED:-}"; }
cross_android_tag() { printf "repo:cross-android%s-%s" "${INFIX:-}" "$1"; }
cross_build_host_infix() { printf "%s" "${INFIX:-}"; }
cross_variant() { :; }
runtime_stage_context_dir() { printf "%s/%s-%s" "${WORK}" "$1" "$2"; }
append_common_build_args() { :; }
append_runtime_accelerator_build_args() { :; }
runtime_assert_provenance_stamped() { :; }
runtime_remove_stage_context() { :; }'
