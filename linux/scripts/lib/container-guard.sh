#!/usr/bin/env bash
# Sourced: a consumer's lane script stops unless it runs in the CI image. docs/shared-script-libraries.md#container-guardsh
[ -n "${_CONTAINER_GUARD_LOADED:-}" ] && return 0
_CONTAINER_GUARD_LOADED=1
# shellcheck source=log-bootstrap.sh
source "$(dirname "${BASH_SOURCE[0]}")/log-bootstrap.sh"

require_container_run() {
  [[ "${KATAGLYPHIS_IN_CONTAINER:-}" == 1 ]] && return 0
  local _rcr_script
  _rcr_script="$(cd -- "$(dirname -- "$0")" && pwd)/${0##*/}"
  case "${_rcr_script}" in
    */scripts/linux/*) _rcr_script="scripts/linux/${_rcr_script##*/scripts/linux/}" ;;
    *) _rcr_script="scripts/linux/${0##*/}" ;;
  esac
  printf 'error: %s runs in the CI image only: bash scripts/linux/run-in-container.sh bash %s ...\n' \
    "${0##*/}" "${_rcr_script}" >&2
  exit 2
}
