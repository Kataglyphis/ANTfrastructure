#!/usr/bin/env bash
# RUNTIME_WHEELS_SOURCE with stubbed nerdctl; runs no BuildKit, so the host A/B proves the mounts: docs/cross-build-verification.md#measuring-the-torch-runs-wait-before-uv-venv
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: linux/Dockerfile*
source "${TESTS_DIR}/runtime-flow-fixtures.sh"
source "${TESTS_DIR}/runtime-wheels-fixtures.sh"
rw_hermetic_env
SCRIPTS="${TESTS_DIR}/.."
LIB="${SCRIPTS}/lib-runtime-wheels.sh"
CTX="${SCRIPTS}/01-core/context-management.sh"
TORCH="${SCRIPTS}/../Dockerfile.torch"
STV="${SCRIPTS}/06-packaging/setup-torch-venv.sh"

# The real wrapper path: argument assembly, the chain, and the context helpers it calls.
_FNS="$(runtime_test_timer_sources "${SCRIPTS}" append_wrapper_build_args runtime_wheels_image_ref _append_wheels_image_args \
  runtime_android_pin runtime_android_pin_in_layout runtime_android_store_ref \
  runtime_gpu_backend_pair _runtime_timed runtime_build_chain _runtime_build_wrapper runtime_build_wrapper_image _runtime_wrapper_then_ship _runtime_ship_image _runtime_ship_rootfs \
  _runtime_push_wrapper_tag _runtime_smoke_start _runtime_smoke_wait)" || exit 1
# These cases pin the steps' order; test-runtime-smoke-overlap.sh owns the overlapped smoke.
export RUNTIME_SMOKE_OVERLAP=0
_FNS+=$'\n'"$(rw_fns "${CTX}" runtime_pushes_wrapper_images runtime_pushes_intermediate_images \
  runtime_use_local_artifact_context runtime_artifact_context_dir runtime_artifact_context_ref \
  _with_throwaway_container _export_cid_wheels runtime_wheels_context_dir oci_layout_digests)" || exit 1
_FNS+=$'\n'"$(rw_fns "${SCRIPTS}/01-core/tag-naming.sh" runtime_artifact_platform runtime_android_pin_varname)" || exit 1
_FNS+=$'\n'"$(rw_fns "${SCRIPTS}/01-core/runtime-package-reuse.sh" _runtime_package_finished _runtime_build_parents)" || exit 1
_FNS+=$'\n'"$(rw_fns "${SCRIPTS}/01-core/build-helpers.sh" append_fresh_run_args append_fresh_run_args_when)" || exit 1

# Recorders below the wrapper build; EXPORT_WHEELS=0 exports an empty /opt/wheels, EXPORT_RC fails the export.
_STUBS="${RW_LANE_STUBS}"$'\n''trap_push() { printf "TRAP %s\n" "$1" >> "${BLOG}"; }
cross_build_platform() { printf "%s" "${CROSS_BUILD_PLATFORM-linux/amd64}"; }
runtime_artifact_image_ref() { printf "repo:cross-android-other-%s" "$1"; }
runtime_wrapper_tag() { printf "repo:latest-%s" "$1"; }
cross_build_mem_divisor() { printf "%s" "${DIV:-1}"; }
_runtime_resolve_parent_context() { printf -v "$3" "%s" "repo:latest-package-$2"; }
append_runtime_image_output() { local -n _o=$1; _o+=(-t "$2"); }
runtime_push_tag() { printf "PUSH %s\n" "$1" >> "${BLOG}"; }
runtime_build_base_image() { printf "STEP base\n" >> "${BLOG}"; }
runtime_build_package_image() { printf "STEP package\n" >> "${BLOG}"; [ -z "${PACKAGE_HOOK:-}" ] || eval "${PACKAGE_HOOK}"; }
_runtime_run_package_smoke() { printf "STEP smoke\n" >> "${BLOG}"; }
run_nerdctl_build() {
  shift
  local a prev="" dest="" kind=wrapper ctx=""
  for a in "$@"; do
    case "${prev}" in
      --output) dest="${a#type=local,dest=}" ;;
      --target) [ "${a}" = wheels-export ] && kind=export ;;
      --build-context) case "${a}" in runtime_wheels=*) ctx="${a#runtime_wheels=}" ;; esac ;;
    esac
    prev="${a}"
  done
  { printf "BUILD-BEGIN %s\n" "${kind}"; printf "%s\n" "$@"; printf "BUILD-END\n"; } >> "${BLOG}"
  if [ "${kind}" = export ]; then
    mkdir -p "${dest}/opt/wheels"
    if [ "${EXPORT_WHEELS:-2}" != 0 ]; then
      printf a > "${dest}/opt/wheels/torch-2.9.0-cp314-cp314-linux_aarch64.whl"
      printf bb > "${dest}/opt/wheels/onnxruntime-1.30.0-cp314-cp314-linux_aarch64.whl"
      mkdir -p "${dest}/opt/wheels-free-threaded"
      printf ccc > "${dest}/opt/wheels-free-threaded/onnxruntime-1.30.0-cp314-cp314t-linux_aarch64.whl"
    fi
    return "${EXPORT_RC:-0}"
  fi
  if [ -n "${ctx}" ] && compgen -G "${ctx}/opt/wheels/*.whl" >/dev/null; then
    printf "WRAPPER-SAW-WHEELS\n" >> "${BLOG}"
  fi
  return 0
}'$'\n'"${RW_OPTIONAL_ARG_STUB}"

_BIN="$(rw_nerdctl_dir)"
_LOGS="$(mktemp -d)"
export WORK="${_LOGS}/work" BLOG="${_LOGS}/builds.log" NLOG="${_LOGS}/nerdctl.log" ROOTFS
ROOTFS="$(rw_rootfs)"
export RUNTIME_CONTEXT_ROOT="${WORK}/ctxroot" CROSS_BUILD_DATE=D0 CROSS_VCS_REF=R0

_fresh() { rm -rf "${WORK}"; mkdir -p "${WORK}"; : > "${BLOG}"; : > "${NLOG}"; }

# One runtime-lane process: the stubs, the real 01-core functions, the real lib, then $1; PIN is the pin the chain threads.
_run() {
  RUNTIME_ANDROID_PIN_arm64="${PIN:-}" PATH="${_BIN}:${PATH}" \
    bash -c "set -uo pipefail"$'\n'"${_STUBS}"$'\n'"${_FNS}"$'\n'"source $(printf '%q' "${LIB}")"$'\n'"$1" 2>&1
}
_LANE='runtime_wheels_setup || { echo "SETUP-RC=$?"; exit 0; }
runtime_wheels_arch_chain arm64 || echo "CHAIN-RC=$?"
echo "ROOT=${RUNTIME_WHEELS_EXPORT_ROOT}"
[ -z "${RUNTIME_WHEELS_EXPORT_ROOT}" ] || ls -A "${RUNTIME_WHEELS_EXPORT_ROOT}" | sed "s/^/LEFT /"'

_nth() {  # <kind> — that build's argv, one per line
  awk -v k="BUILD-BEGIN $1" '$0 == k {on=1; next} /^BUILD-END$/ {on=0} on {print}' "${BLOG}"
}
_events() { grep -E '^(BUILD-BEGIN|STEP|WRAPPER-SAW|PUSH|TRAP|REGISTRY)' "${BLOG}" | tr '\n' ',' || true; }
_wheels_tail() { _nth wrapper | awk 'p {print} $0 == "VCS_REF=R0" {p=1}' | tr '\n' ' '; }
_head() { _nth wrapper | awk '$0 == "VCS_REF=R0" {exit} {print}'; }
_steps() { printf '%s\n' "$1" | sed -n 's/^\[runtime-timing\] arch=arm64 step=\([a-z-]*\) secs=[0-9]* rc=0$/\1/p' | tr '\n' ' '; }

t_case "the knob: auto and image are today's mount, export is the fast path, a typo stops the lane"
for _v in "" auto image; do
  t_assert_eq "image rc=0" "$(RUNTIME_WHEELS_SOURCE="${_v}" _run 'runtime_wheels_source_mode; echo " rc=$?"')" "RUNTIME_WHEELS_SOURCE='${_v}'"
done
t_assert_eq "export rc=0" "$(RUNTIME_WHEELS_SOURCE='export' _run 'runtime_wheels_source_mode; echo " rc=$?"')"
_out="$(RUNTIME_WHEELS_SOURCE=imgae _run 'runtime_wheels_source_mode; echo " rc=$?"')"
t_assert_contains "${_out}" "rc=2" "an unknown value is a usage error, never a silent image"
t_assert_contains "${_out}" "RUNTIME_WHEELS_SOURCE=imgae: expected auto, image or export"
_fresh
_out="$(RUNTIME_WHEELS_SOURCE=imgae _run "${_LANE}")"
t_assert_contains "${_out}" "SETUP-RC=2" "the lanes' setup refuses it before any build"
t_assert_eq "" "$(_events)" "and nothing was built"

t_case "image mode (the native path): no root, no export, and the wrapper vector of today"
for _v in image auto; do
  _fresh
  _out="$(RUNTIME_WHEELS_SOURCE="${_v}" RUNTIME_WHEELS_EXPORT_ROOT=/leaked PIN=repo@sha256:abc _run "${_LANE}")"
  t_assert_contains "${_out}" "ROOT=" "RUNTIME_WHEELS_SOURCE=${_v}: no export root"
  t_assert_eq "" "$(printf '%s\n' "${_out}" | grep -F 'ROOT=/leaked' || true)" "an inherited root cannot switch the wrapper to export"
  t_assert_eq "STEP base,STEP package,STEP smoke,BUILD-BEGIN wrapper," "$(_events)" "exactly base, package, smoke, wrapper, as before"
  t_assert_eq "base package smoke wrapper-build wrapper " "$(_steps "${_out}")" "each of them prints its [runtime-timing] line, in order"
  t_assert_eq "--build-arg WHEELS_IMAGE=repo@sha256:abc . " "$(_wheels_tail)" "the torch RUN mounts the pinned android image"
  t_assert_eq "" "$(ls -A "${RUNTIME_CONTEXT_ROOT}" 2>/dev/null)" "nothing is staged"
done
_IMAGE_HEAD="$(_head)"
t_assert_contains "${_IMAGE_HEAD}" "BUILD_MEM_DIVISOR=1" "one wrapper build at a time keeps the whole RAM"
_fresh
DIV=6 RUNTIME_WHEELS_SOURCE=image _run "${_LANE}" >/dev/null
t_assert_contains "$(_head)" "BUILD_MEM_DIVISOR=6" "concurrent wrapper builds divide the RAM hailort's compile sizes its jobs by"
t_assert_eq 1 "$(sed -n '/^ARG BUILD_MEM_DIVISOR=1$/,/bash \/opt\/scripts\/03-media\/build\/hailo\/build-hailort.sh/p' "${TORCH}" | grep -c -F 'BUILD_MEM_DIVISOR="${BUILD_MEM_DIVISOR}" \')" "Dockerfile.torch declares it before hailort and hands it to the build"
_fresh
RUNTIME_WHEELS_SOURCE=image _run "${_LANE}" >/dev/null
t_assert_eq ". " "$(_wheels_tail)" "no pin, infix or variant: no WHEELS_IMAGE, Dockerfile.torch's default"
_D1="sha256:$(printf '1%.0s' $(seq 64))"
_D2="sha256:$(printf '2%.0s' $(seq 64))"
_layout() { mkdir -p "${WORK}/aa-arm64"; : > "${WORK}/aa-arm64/oci-layout"; printf '%s' "$1" > "${WORK}/aa-arm64/index.json"; }
_ONE='{"schemaVersion":2,"manifests":[{"mediaType":"x","digest":"'"${_D1}"'","size":1}]}'
for _v in image export; do
  _fresh; _layout "${_ONE}"
  _out="$(RUNTIME_WHEELS_SOURCE="${_v}" ARTIFACT_CONTEXT_ROOT="${WORK}/aa" PUBLISHED="repo@${_D2}" IMAGE_REPO=repo _run "${_LANE}")"
  t_assert_contains "${_out}" "RUNTIME_ANDROID_PIN_arm64 is unset: under ARTIFACT_CONTEXT_ROOT the runtime lane needs the digest" \
    "${_v}: no pin under ARTIFACT_CONTEXT_ROOT is an error, never Dockerfile.torch's default"
  t_assert_contains "${_out}" "CHAIN-RC=1" "${_v}: and the arch fails"
  t_assert_eq "" "$(grep -E '^REGISTRY|^BUILD-BEGIN wrapper' "${BLOG}" || true)" "${_v}: no registry lookup and no wrapper build"
  t_assert_eq "" "$(grep -E '^create ' "${NLOG}" || true)" "${_v}: and no containerd extraction"
done
_fresh; _layout "${_ONE}"
RUNTIME_WHEELS_SOURCE=image ARTIFACT_CONTEXT_ROOT="${WORK}/aa" INFIX=-hostarm64 PIN="repo@${_D1}" LOCAL_DIGEST="${_D1}" _run "${_LANE}" >/dev/null
t_assert_eq "--build-arg WHEELS_IMAGE=runtime_wheels --build-context runtime_wheels=${WORK}/wheels-arm64 . " \
  "$(_wheels_tail)" "a no-push native host keeps its containerd extraction"
t_assert_contains "$(cat "${NLOG}")" "create repo:cross-android-hostarm64-arm64 /bin/true" "extraction keeps the actual native Android reference"
t_assert_contains "$(cat "${NLOG}")" "export cid42" "through nerdctl export, as before"

t_case "export mode: the wheelhouse is staged from the SAME image before the package build"
_fresh
_out="$(RUNTIME_WHEELS_SOURCE='export' PIN=repo@sha256:abc _run "${_LANE}")"
_root="$(printf '%s\n' "${_out}" | sed -n 's/^ROOT=//p')"
case "${_root}" in "${RUNTIME_CONTEXT_ROOT}/runtime-flow.wheels."*) _ok=yes ;; *) _ok="no: ${_root}" ;; esac
t_assert_eq yes "${_ok}" "the root is minted under RUNTIME_CONTEXT_ROOT, named for the orphan sweep"
t_assert_eq "TRAP runtime_wheels_cleanup,BUILD-BEGIN export,STEP base,STEP package,STEP smoke,BUILD-BEGIN wrapper,WRAPPER-SAW-WHEELS," \
  "$(_events)" "export first, then the unchanged chain, and the wrapper finds the wheels"
_exp="$(_nth export | tr '\n' ' ')"
t_assert_eq "--pull=false --platform linux/arm64 --target wheels-export --output type=local,dest=${_root}/arm64 -f linux/Dockerfile.torch --build-arg BASE_IMAGE=scratch --build-arg WHEELS_IMAGE=repo@sha256:abc . " \
  "${_exp}" "the export reads the pin image mode mounts, with the wrapper's pull and platform, and outputs no image"
t_assert_eq "--build-arg WHEELS_IMAGE=runtime_wheels --build-context runtime_wheels=${_root}/arm64 . " "$(_wheels_tail)" \
  "the wrapper mounts the staged directory and never the image"
t_assert_eq "${_IMAGE_HEAD}" "$(_head)" "every other wrapper argument is image mode's, byte for byte"
t_assert_contains "${_out}" "[wheels] arm64: files=2 bytes=3 sha256=" "the export logs what it staged"
t_assert_eq "wheels-export base package smoke wrapper-build wrapper " "$(_steps "${_out}")" \
  "every step prints its [runtime-timing] line, the export first: the A/B reads all five"
t_assert_eq "" "$(printf '%s\n' "${_out}" | grep '^LEFT ' || true)" "the arch's directory and seal are gone after the wrapper"
_out="$(RUNTIME_WHEELS_SOURCE='export' _run 'runtime_wheels_setup; r="${RUNTIME_WHEELS_EXPORT_ROOT}"; runtime_wheels_cleanup; [ -d "${r}" ] && echo KEPT || echo GONE')"
t_assert_contains "${_out}" "GONE" "the EXIT handler removes the root"
_fresh
RUNTIME_WHEELS_SOURCE='export' _run "${_LANE}" >/dev/null
t_assert_eq "" "$(_nth export | grep -F 'WHEELS_IMAGE=' || true)" "no pin, infix or variant: the export reads Dockerfile.torch's default, as image mode does"

_aa_lane() {  # <mode> <pin>: this run's one-manifest android layout under ARTIFACT_CONTEXT_ROOT
  _fresh; _layout "${_ONE}"
  RUNTIME_WHEELS_SOURCE="$1" ARTIFACT_CONTEXT_ROOT="${WORK}/aa" PIN="$2" _run "${_LANE}"
}

t_case "export under ARTIFACT_CONTEXT_ROOT: the android layout, only when it holds the pinned digest"
_out="$(INFIX=-hostarm64 PUBLISHED="repo@${_D2}" IMAGE_REPO=repo _aa_lane export "repo@${_D1}")"
t_assert_eq "" "$(grep '^REGISTRY' "${BLOG}" || true)" "the registry's android is never asked for"
t_assert_contains "$(_nth export | tr '\n' ' ')" "--build-arg WHEELS_IMAGE=runtime_artifact --build-context runtime_artifact=oci-layout://${WORK}/aa-arm64 . " \
  "the export takes the layout the package build reads"
t_assert_contains "$(_nth export | tr '\n' ' ')" "--platform linux/amd64 --target wheels-export" "the local cross export reads the Android host platform"
t_assert_contains "$(_nth wrapper | tr '\n' ' ')" "--platform linux/arm64" "the wrapper still builds the target platform"
t_assert_eq "" "$(grep -E '^(create|export) ' "${NLOG}" || true)" "and never streams the rootfs through nerdctl export"
t_assert_contains "$(_events)" "WRAPPER-SAW-WHEELS" "the wrapper still gets the staged directory"
_out="$(INFIX=-hostarm64 _aa_lane export "repo@${_D2}")"
t_assert_contains "${_out}" "RUNTIME_ANDROID_PIN_arm64=repo@${_D2}, but the android layout ${WORK}/aa-arm64 holds ${_D1}" "a pin the layout does not hold is refused, naming both"
t_assert_contains "${_out}" "CHAIN-RC=1" "and the arch fails"
t_assert_eq "TRAP runtime_wheels_cleanup," "$(_events)" "before any build"
_fresh; _layout '{"manifests":[{"digest":"'"${_D1}"'"},{"digest":"'"${_D2}"'"}]}'
_out="$(RUNTIME_WHEELS_SOURCE='export' ARTIFACT_CONTEXT_ROOT="${WORK}/aa" INFIX=-hostarm64 PIN="repo@${_D1}" _run "${_LANE}")"
t_assert_contains "${_out}" "holds no single manifest" "a layout naming two manifests proves nothing"
_fresh; _layout '{}'
_out="$(RUNTIME_WHEELS_SOURCE='export' ARTIFACT_CONTEXT_ROOT="${WORK}/aa" ARTIFACT_CONTEXT_MODE=dir INFIX=-hostarm64 PIN="repo@${_D1}" _run "${_LANE}")"
t_assert_contains "${_out}" "needs ARTIFACT_CONTEXT_MODE=oci" "a rootfs-directory artifact cannot be proved and is refused"

t_case "--no-push with the android tag published (0bdd398): both deliveries read this run's android, never the registry's"
# The chain threads the layout's digest; the registry would answer with another one, which the lane never asks for.
_out="$(PUBLISHED="repo@${_D2}" IMAGE_REPO=repo LOCAL_DIGEST="${_D1}" _aa_lane image "repo@${_D1}")"
t_assert_eq "" "$(printf '%s\n' "${_out}" | grep -F 'CHAIN-RC' || true)" "no-push image mode: nerdctl create repo@sha256 failed 'not found' though the tag held that digest"
t_assert_eq "--build-arg WHEELS_IMAGE=runtime_wheels --build-context runtime_wheels=${WORK}/wheels-arm64 . " "$(_wheels_tail)" \
  "image mode: the torch RUN mounts this run's wheelhouse"
t_assert_contains "$(cat "${NLOG}")" "create repo:cross-android-arm64 /bin/true" "extracted through the android tag holding ${_D1}"
t_assert_eq "" "$(grep -E '^create .*@sha256:' "${NLOG}" || true)" "no nerdctl create names a digest, which containerd would pull"
t_assert_eq "" "$(grep -E "^REGISTRY" "${BLOG}" || true)" "and the registry is never asked"
_out="$(LOCAL_DIGEST="${_D2}" _aa_lane image "repo@${_D1}")"
t_assert_contains "${_out}" "no local image holds repo@${_D1} for arm64: repo:cross-android-arm64 holds ${_D2}" \
  "a tag holding another android fails loudly, naming both digests"
t_assert_contains "${_out}" "CHAIN-RC=1" "and the arch fails"
t_assert_eq "" "$(grep -E '^create ' "${NLOG}" || true)" "nothing is extracted, and nothing is pulled"
_fresh
RUNTIME_WHEELS_SOURCE=image PUBLISHED="repo@${_D2}" IMAGE_REPO=repo _run "${_LANE}" >/dev/null
t_assert_eq "--build-arg WHEELS_IMAGE=repo@${_D2} . " "$(_wheels_tail)" "a pushing run without a pin still resolves the published digest, unchanged"
t_assert_contains "$(cat "${BLOG}")" "REGISTRY repo:cross-android-arm64" "through the registry"

t_case "a failed or empty export stops the arch before any image is built"
_fresh
_out="$(RUNTIME_WHEELS_SOURCE='export' PIN=repo@sha256:abc EXPORT_RC=1 _run "${_LANE}")"
t_assert_contains "${_out}" "CHAIN-RC=1" "the export build's failure is the arch's failure, even with wheels on disk"
t_assert_eq "TRAP runtime_wheels_cleanup,BUILD-BEGIN export," "$(_events)" "no base, package or wrapper after it"
t_assert_eq "" "$(printf '%s\n' "${_out}" | grep '^LEFT ' || true)" "and the partial export is removed"
_fresh
_out="$(RUNTIME_WHEELS_SOURCE='export' PIN=repo@sha256:abc EXPORT_WHEELS=0 _run "${_LANE}")"
t_assert_contains "${_out}" "no wheel in ${RUNTIME_CONTEXT_ROOT}/runtime-flow.wheels." "an export without a wheel is an error naming the directory"
t_assert_contains "${_out}" "/arm64/opt/wheels, exported from repo@sha256:abc" "and the image"
t_assert_eq "TRAP runtime_wheels_cleanup,BUILD-BEGIN export," "$(_events)" "and nothing is built after it"

t_case "the wrapper re-checks the seal: a changed, added or unsealed wheelhouse fails, with no fallback"
for _hook in 'printf x >> "${RUNTIME_WHEELS_EXPORT_ROOT}/arm64/opt/wheels/torch-2.9.0-cp314-cp314-linux_aarch64.whl"' \
             ': > "${RUNTIME_WHEELS_EXPORT_ROOT}/arm64/opt/wheels/stray-0-py3-none-any.whl"' \
             'printf x >> "${RUNTIME_WHEELS_EXPORT_ROOT}/arm64/opt/wheels-free-threaded/onnxruntime-1.30.0-cp314-cp314t-linux_aarch64.whl"' \
             'rm -f "${RUNTIME_WHEELS_EXPORT_ROOT}/arm64.sha256"' \
             'rm -rf "${RUNTIME_WHEELS_EXPORT_ROOT}/arm64"'; do
  _fresh
  _out="$(RUNTIME_WHEELS_SOURCE='export' PIN=repo@sha256:abc PACKAGE_HOOK="${_hook}" _run "${_LANE}")"
  t_assert_contains "${_out}" "is missing or changed since its export" "${_hook%% *}"
  t_assert_eq "TRAP runtime_wheels_cleanup,BUILD-BEGIN export,STEP base,STEP package,STEP smoke," "$(_events)" \
    "no wrapper is built, neither from the directory nor from the image"
done

t_case "--push-all (no local context chain): setup, export and wrapper in ONE shell still agree"
_fresh
_out="$(RUNTIME_WHEELS_SOURCE='export' PIN=repo@sha256:abc PUSH_IMAGES=1 PUSH_INTERMEDIATE_IMAGES=1 _run "${_LANE}")"
_root="$(printf '%s\n' "${_out}" | sed -n 's/^ROOT=//p')"
t_assert_contains "$(_nth export | head -1)" "--pull=true" "the export pulls exactly when the wrapper does"
t_assert_eq "--build-arg WHEELS_IMAGE=runtime_wheels --build-context runtime_wheels=${_root}/arm64 . " "$(_wheels_tail)" \
  "the wrapper names the directory the export wrote, never /wheels-<arch>"
t_assert_contains "$(_events)" "WRAPPER-SAW-WHEELS,PUSH repo:latest-arm64," "and it was there when the wrapper built"

t_case "a dry run stages nothing and builds nothing"
_fresh
_out="$(RUNTIME_WHEELS_SOURCE='export' PIN=repo@sha256:abc DRY_RUN=1 _run "${_LANE}")"
t_assert_contains "${_out}" "[DRY RUN] would export /opt/wheels of repo@sha256:abc for arm64"
t_assert_eq "STEP base,STEP package,STEP smoke," "$(_events)" "no export and no wrapper build"
t_assert_eq "" "$(ls -A "${RUNTIME_CONTEXT_ROOT}" 2>/dev/null)" "and no root"

t_case "_runtime_timed keeps each step's rc, and the chain still stops at the first failure"
t_assert_contains "$(_run '_runtime_timed probe arm64 bash -c "exit 7"; echo "rc=$?"')" "rc=7"
_fresh
_out="$(_run 'runtime_build_package_image() { printf "STEP package\n" >> "${BLOG}"; return 1; }
runtime_build_chain arm64; echo "rc=$?"')"
t_assert_contains "${_out}" "[runtime-timing] arch=arm64 step=package secs=" "each step is timed"
t_assert_contains "${_out}" "rc=1" "a failed package fails the chain"
t_assert_eq "STEP base,STEP package," "$(_events)" "and no smoke or wrapper runs after it"

t_case "the Dockerfile half: one wheels-source, and the export stage copies from it"
_df="$(cat "${TORCH}")"
t_assert_eq 1 "$(grep -c '^FROM ${WHEELS_IMAGE} AS wheels-source$' "${TORCH}")" "the image both modes read is one FROM"
t_assert_eq "COPY --link --from=wheels-source /opt/wheels /opt/wheels" \
  "$(grep -A1 '^FROM scratch AS wheels-export$' "${TORCH}" | sed -n 2p)" "wheels-export copies exactly that stage's /opt/wheels"
t_assert_eq "COPY --link --from=wheels-source /opt/wheels-free-threaded /opt/wheels-free-threaded" \
  "$(grep -A2 '^FROM scratch AS wheels-export$' "${TORCH}" | sed -n 3p)" "and its cp314t twins, which the wrapper ships"
t_assert_eq 2 "$(grep -c -x -F 'COPY --link --from=wheels-source /opt/wheels-free-threaded /opt/wheels-free-threaded' "${TORCH}")" "exported, and copied into the image"
t_assert_eq "FROM torch AS final" "$(grep '^FROM ' "${TORCH}" | tail -1)" "wheels-export is not the wrapper's default target"
t_assert_contains "$(grep -A2 -F 'from=wheels-source,source=/opt/wheels,target=/opt/wheels,rw' "${TORCH}" | sed -n 3p)" \
  'echo "[torch-run] start epoch=$(date -u +%s) arch=${TARGETARCH}"' "the torch RUN's first statement stamps its start"

t_case "the lanes: both runtime orchestrators set up and loop through the lib, the chain checks the knob first"
runtime_test_preparation_step "${SCRIPTS}" 'runtime_post_parse_setup TARGET_ARCHES' '  runtime_wheels_setup || exit $?'
for _o in build-runtime-manifest.sh build-runtime-artifacts.sh; do
  t_assert_eq "" "$(grep -n 'runtime_build_chain' "${SCRIPTS}/${_o}" || true)" "${_o} never calls runtime_build_chain around the lib"
done
t_assert_contains "$(cat "${SCRIPTS}/build-runtime-manifest.sh")" "run_parallel_arch_loop _manifest_build_arch "
t_assert_contains "$(t_fn_src "${SCRIPTS}/build-runtime-manifest.sh" _manifest_build_arch)" 'runtime_wheels_arch_chain "$1" || return $?'
t_assert_contains "$(t_fn_src "${SCRIPTS}/build-cross-chain.sh" _chain_validate_stages)" "runtime_wheels_source_mode >/dev/null || exit 2" \
  "a typo stops the chain at its start, not at the runtime lane hours later"
t_assert_contains "$(cat "${SCRIPTS}/lib-orchestrator.sh")" 'source "${_LIB_ORCHESTRATOR_DIR}/lib-runtime-wheels.sh"'
t_assert_eq "" "$(grep -ln 'lib-runtime-wheels\|source=linux/scripts,\|linux/scripts/ ' "${SCRIPTS}"/../Dockerfile* 2>/dev/null || true)" \
  "no image closure holds the lib, so editing it re-keys no stage"

t_case "setup-torch-venv.sh: the in-RUN wheelhouse line is never fatal and matches the host's"
_STV_FN="$(t_fn_src "${STV}" _stv_wheelhouse_line)" || exit 1
_WH="$(mktemp -d)"
printf a > "${_WH}/torch-2.9.0-cp314-cp314-linux_aarch64.whl"; printf bb > "${_WH}/onnxruntime-1.30.0-cp314-cp314-linux_aarch64.whl"
_strict() { bash -c "set -Eeuo pipefail; trap 'echo ERR-TRAP' ERR"$'\n'"$1"$'\n'"source $(printf '%q' "${SCRIPTS}/01-core/wheelhouse-manifest.sh")"$'\n'"${_STV_FN}"$'\n'"_stv_wheelhouse_line $(printf '%q' "$2"); echo \"rc=\$?\"" 2>&1; }
_out="$(_strict ':' "${_WH}/absent")"
t_assert_eq $'[torch-venv] wheelhouse files=0 bytes=0 sha256=none\nrc=0' "${_out}" "a missing wheelhouse prints zeros"
_out="$(_strict 'find() { command find "$@"; return 3; }' "${_WH}")"
t_assert_contains "${_out}" "rc=0" "a failing find cannot kill the torch RUN"
t_assert_eq "" "$(printf '%s\n' "${_out}" | grep ERR-TRAP || true)" "nor trip its ERR trap"
_in="$(_strict ':' "${_WH}" | sed -n 's/^\[torch-venv\] wheelhouse //p')"
_host="$(_run "runtime_wheels_digest_line $(printf '%q' "${_WH}")")"
t_assert_eq "${_host}" "${_in}" "the in-RUN line and the host's [wheels] line agree on the same bytes"
t_assert_contains "${_in}" "files=2 bytes=3 sha256=" "and count what is there"
_MAIN="$(t_fn_src "${STV}" main)" || exit 1
t_assert_contains "${_MAIN}" $'  _stv_mark start\n  _stv_wheelhouse_line\n  setup_torch_venv\n' "the wheelhouse is described before anything prunes it"
for _step in setup_torch_venv seed_opencv5_bindings setup_torch_deps setup_torch_app install_dartdoc_guide_parser install_image_python_tools stage_chain_ort_wheels bytecompile_venv cleanup_wheelhouse; do
  t_assert_contains "${_MAIN}" $'  '"${_step}"$'\n  _stv_mark '"${_step}" "${_step} is timed"
done
rm -rf "${_WH}"

t_case "the venv gets auditwheel, patchelf and brotli on every arch and Playwright where it has a wheel, all at their pins"
_IPT="$(t_fn_src "${STV}" cross_skip && t_fn_src "${STV}" _stv_pin && t_fn_src "${STV}" install_image_python_tools)" || exit 1
# <machine>: the uv commands install_image_python_tools runs on that machine, against the hub's own pin files.
_ipt() {
  BUILD_MODE=native FAKE_M="$1" STV_CORE_DIR="${SCRIPTS}/01-core" bash -c 'set -euo pipefail; eval "$1"; VENV=/opt/venv
    uname() { printf "%s\n" "${FAKE_M}"; }; uv() { printf "UV %s\n" "$*"; }; mkdir() { :; }
    install_image_python_tools' _ "${_IPT}" 2>&1 | grep '^UV '
}
_pin() { sed -n "s/^$1=//p" "${SCRIPTS}/01-core/$2"; }
_aw="auditwheel==$(_pin PY_AUDITWHEEL_VERSION versions.env) patchelf==$(_pin PY_PATCHELF_VERSION versions.env)"
_br="UV pip install --python /opt/venv/bin/python --no-build-isolation brotli==$(_pin PY_BROTLI_VERSION versions.env)"
for _m in x86_64 aarch64; do
  t_assert_eq "UV pip install --python /opt/venv/bin/python ${_aw} playwright==$(_pin PY_PLAYWRIGHT_VERSION tool-pins.env)"$'\n'"${_br}" "$(_ipt "${_m}")" "${_m}"
done
t_assert_eq "UV pip install --python /opt/venv/bin/python ${_aw}"$'\n'"${_br}" "$(_ipt riscv64)" "riscv64: no Playwright wheel"

rm -rf "${_LOGS}" "${_BIN}" "${ROOTFS}"
t_summary
