#!/usr/bin/env bash
# The wrapper-smoke gate runs beside the wrapper build, nothing ships before its verdict, and a stage's directory goes once its last reader is done.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"

_work="$(t_mktemp -d)" || exit 1

# The real lane from base to ship over an engine that appends "<step>: <stage directories on disk>" to ${E}; RED names a step that fails.
cat > "${_work}/lane.sh" <<'LANE'
set -uo pipefail
source "${SCRIPTS}/lib-orchestrator.sh" || exit 9
source "${SCRIPTS}/tests/meet.sh"
# The full table forks twice per pin, seconds a call.
_VERSION_BUILD_ARG_VARS=(GCC_VERSION)
ctx="${RUNTIME_CONTEXT_WORKDIR}"
[ -z "${BESIDE}" ] || mkdir "${ctx}/base-${BESIDE}" "${ctx}/package-${BESIDE}"
_saw() {
  local dirs
  dirs="$(cd "${ctx}" 2>/dev/null && shopt -s nullglob && echo *)"
  printf '%s: %s\n' "$1" "${dirs:-nothing}" >> "${E}"
}
run_nerdctl_build() {
  local step=" $* "
  case "${step}" in
    # The gate outlasts the wrapper build: it ends once the lane waits for its verdict, or gives up alone.
    *" wrapper-smoke "*) echo "smoke says hi"; step="smoke"; _saw "smoke-$(meet_peers "${MEET}" gate 2 "${PATIENCE_SECS}")" ;;
    *) step="${step##* -f }"; step="${step%% *}"; _saw "${step}" ;;
  esac
  [ "${step}" != "${RED}" ]
}
_export_container_rootfs() { mkdir -p "$3"; }
export_image_to_oci_layout() { mkdir -p "$3"; }
remove_local_image_if_exists() { :; }
export_rootfs_from_image() { _saw export; }
# The local package image records PKG_RUN and PKG_PARENT; without them there is none.
ancestry_recorded_label() {
  [ -v PKG_RUN ] && [ "$1" = repo:latest-package-arm64 ] || return 1
  case "$2" in "${ANCESTRY_RUN_ID_KEY}") echo "${PKG_RUN}" ;; "${ANCESTRY_PARENT_DIGEST_KEY}") echo "${PKG_PARENT}" ;; esac
}
runtime_assert_provenance_stamped() { :; }
runtime_push_tag() { _saw "push ${1##*:}"; }
eval "$(declare -f _runtime_smoke_wait | sed '1s/^/_lane/')"
_runtime_smoke_wait() { : > "${MEET}/meet.verdict"; _lane_runtime_smoke_wait "$@"; }

rc=0
runtime_build_chain arm64 "${ROOTFS}" || rc=$?
_saw "returned ${rc}"
# A gate the lane left behind ends here, after that line.
: > "${MEET}/meet.verdict"
[ -z "${_RUNTIME_SMOKE_PID:-}" ] || wait "${_RUNTIME_SMOKE_PID}"
LANE

# _lane [VAR=value...]: one arm64 lane that pushes its wrapper; OUT is its output, EVENTS what the engine and the ship step saw.
OUT="" EVENTS=""
_lane() {
  local run
  run="$(mktemp -d "${_work}/run.XXXXXX")" || return 1
  mkdir "${run}/ctx" "${run}/meet"
  OUT="$(env -i PATH="${PATH}" SCRIPTS="${TESTS_DIR}/.." E="${run}/events" MEET="${run}/meet" RUNTIME_CONTEXT_WORKDIR="${run}/ctx" \
    IMAGE_REPO=repo RUNTIME_IMAGE_PREFIX=repo:latest ARTIFACT_IMAGE_PREFIX=repo:cross-android ARTIFACT_BUILD_MODE=cross \
    RUNTIME_ANDROID_PIN_arm64=repo@sha256:a BASE_DOCKERFILE_PATH=base PACKAGE_DOCKERFILE_PATH=package WRAPPER_DOCKERFILE_PATH=wrapper \
    PUSH_IMAGES=1 RED="" BESIDE="" ROOTFS="" PATIENCE_SECS=20 "$@" bash "${_work}/lane.sh" 2>&1)"
  EVENTS="$(cat "${run}/events")"
}

t_case "by default the gate runs beside the wrapper build; its verdict comes before the push, and the package's layout stays until then"
_lane
t_assert_eq "base: nothing
package: base-arm64
wrapper: package-arm64
smoke-met: package-arm64
push latest-arm64: nothing
returned 0: nothing" "${EVENTS}"
t_assert_contains "${OUT}" "[smoke arm64] smoke says hi"
t_assert_contains "${OUT}" "[runtime-timing] arch=arm64 step=smoke-wait"
# Without the overlap each lane below would wait in vain for its gate.
case "${EVENTS}" in *smoke-alone*) t_summary; exit 1 ;; esac

t_case "a rerun under the same run id goes on from its finished package image"
_lane CROSS_RUN_ID=r1 PKG_RUN=r1 PKG_PARENT=repo@sha256:a
t_assert_eq "wrapper: package-arm64
smoke-met: package-arm64
push latest-arm64: nothing
returned 0: nothing" "${EVENTS}"
t_assert_contains "${OUT}" "the package image of run r1 is finished"
_all="base package wrapper"
for _case in "another run:CROSS_RUN_ID=r2 PKG_RUN=r1 PKG_PARENT=repo@sha256:a" "another android image:CROSS_RUN_ID=r1 PKG_RUN=r1 PKG_PARENT=repo@sha256:b" \
             "no package image:CROSS_RUN_ID=r1" "no run id:PKG_RUN=r1 PKG_PARENT=repo@sha256:a"; do
  read -ra _vars <<< "${_case#*:}"
  _lane "${_vars[@]}"
  t_assert_eq "${_all}" "$(sed -nE 's/^(base|package|wrapper): .*/\1/p' <<< "${EVENTS}" | paste -sd ' ' -)" "${_case%%:*}: everything is built"
done
_lane RUNTIME_NO_CACHE=1 CROSS_RUN_ID=r1 PKG_RUN=r1 PKG_PARENT=repo@sha256:a
t_assert_contains "${EVENTS}" "base: nothing" "a run without the cache builds its base again"

t_case "in turn (RUNTIME_SMOKE_OVERLAP=0) the wrapper starts after the gate ends"
_lane RUNTIME_SMOKE_OVERLAP=0 PATIENCE_SECS=1
t_assert_eq "base: nothing
package: base-arm64
smoke-alone: package-arm64
wrapper: package-arm64
push latest-arm64: nothing
returned 0: nothing" "${EVENTS}"

t_case "without the gate each directory goes just as early"
_lane WRAPPER_SMOKE_GATE=0
t_assert_eq "base: nothing
package: base-arm64
wrapper: package-arm64
push latest-arm64: nothing
returned 0: nothing" "${EVENTS}"

t_case "a red gate fails the arch: nothing is pushed, and its layout does not stay for the next arch's lane"
_lane RED=smoke
t_assert_eq "base: nothing
package: base-arm64
wrapper: package-arm64
smoke-met: package-arm64
returned 1: nothing" "${EVENTS}"
_lane RED=smoke RUNTIME_SMOKE_OVERLAP=0 PATIENCE_SECS=1
t_assert_eq "base: nothing
package: base-arm64
smoke-alone: package-arm64
returned 1: nothing" "${EVENTS}" "in turn the wrapper is not built either"

t_case "a failed wrapper build collects the gate, layout intact, before the arch fails"
_lane RED=wrapper
t_assert_eq "base: nothing
package: base-arm64
wrapper: package-arm64
smoke-met: package-arm64
returned 1: nothing" "${EVENTS}"

t_case "a failed package build leaves no base directory"
_lane RED=package
t_assert_eq "base: nothing
package: base-arm64
returned 1: nothing" "${EVENTS}"

t_case "a failed arch keeps the directories of an arch that builds beside it (--parallel-archs)"
_lane RED=smoke BESIDE=amd64
t_assert_eq "returned 1: base-amd64 package-amd64" "$(printf '%s\n' "${EVENTS}" | tail -n 1)"

t_case "the rootfs path exports only after a green gate"
_lane ROOTFS="${_work}/rootfs/rootfs"
t_assert_eq "wrapper: package-arm64
smoke-met: package-arm64
export: nothing
push latest-arm64: nothing
returned 0: nothing" "$(printf '%s\n' "${EVENTS}" | sed 1,2d)"
_lane ROOTFS="${_work}/rootfs/rootfs" RED=smoke
t_assert_eq "wrapper: package-arm64
smoke-met: package-arm64
returned 1: nothing" "$(printf '%s\n' "${EVENTS}" | sed 1,2d)"

t_case "with --push-all the gate starts once its package is pushed, and no directory is written"
_lane PUSH_INTERMEDIATE_IMAGES=1
t_assert_eq "base: nothing
push latest-base-arm64: nothing
package: nothing
push latest-package-arm64: nothing
wrapper: nothing
smoke-met: nothing
push latest-arm64: nothing
returned 0: nothing" "${EVENTS}"

t_case "a dry run keeps the gate in turn and starts no engine"
_lane DRY_RUN=1
t_assert_eq "returned 0: nothing" "${EVENTS}"
t_assert_eq "0" "$(printf '%s\n' "${OUT}" | grep -c 'runs beside the wrapper build' || true)"

t_summary
