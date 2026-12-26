# shellcheck shell=bash
# A restarted run goes on from the package image it had finished; artifact-common.sh sources it before runtime-build-fns.sh.

# <arch>: rc 0 when the local package image is this run's own, built from the android image this run names.
_runtime_package_finished() {
  local arch="$1" tag pin
  [ -n "${CROSS_RUN_ID:-}" ] && ! is_dry_run && [ "${RUNTIME_NO_CACHE:-0}" != 1 ] || return 1
  tag="$(runtime_package_tag "${arch}")" && pin="$(runtime_android_pin "${arch}")" && [ -n "${pin}" ] || return 1
  [ "$(ancestry_recorded_label "${tag}" "${ANCESTRY_RUN_ID_KEY}" local)" = "${CROSS_RUN_ID}" ] || return 1
  [ "$(ancestry_recorded_label "${tag}" "${ANCESTRY_PARENT_DIGEST_KEY}" local)" = "${pin}" ] || return 1
  return 0
}

# <arch>: base and package, or the hand-over of the package image this run had finished.
_runtime_build_parents() {
  local arch="$1"
  if _runtime_package_finished "${arch}"; then
    log "[runtime] ${arch}: the package image of run ${CROSS_RUN_ID} is finished, so base and package are not built again"
    _runtime_timed package "${arch}" _runtime_finish_stage package "${arch}" "$(runtime_package_tag "${arch}")" base
    return
  fi
  _runtime_timed base "${arch}" runtime_build_base_image "${arch}" || return 1
  _runtime_timed package "${arch}" runtime_build_package_image "${arch}"
}
