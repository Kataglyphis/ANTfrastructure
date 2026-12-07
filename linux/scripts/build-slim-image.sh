#!/usr/bin/env bash
# Builds, gates and publishes :latest-slim from the published :latest index: docs/slim-image.md#how-it-is-built
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=linux/scripts/01-core/artifact-common.sh
source "${REPO_ROOT}/linux/scripts/01-core/artifact-common.sh"
# shellcheck source=linux/scripts/01-core/chain-lifecycle.sh
source "${REPO_ROOT}/linux/scripts/01-core/chain-lifecycle.sh"

SLIM_SOURCE="${IMAGE_REGISTRY_PREFIX}:latest"
SLIM_PUSH=0
SLIM_ARCHES=""
SLIM_ARCH_LIST=()

usage() {
  cat <<'EOF'
Usage: build-slim-image.sh [options]

Builds linux/Dockerfile.slim for each arch from that arch's child of the published
:latest index, pinned by digest, runs its slim-smoke gate, and tags :latest-slim-<arch>.

Options:
  --arches LIST     Comma-separated arches (default: CROSS_DEFAULT_ARCHES)
  --source REF      The index to derive from (default: IMAGE_REGISTRY_PREFIX:latest)
  --push            Push every arch, then the :latest-slim index
  --dry-run         Print the plan only
  -h, --help        Show this help text
EOF
}


# The child digest of <arch> in a pinned index; empty when the index lacks the arch.
slim_child_ref() {
  local index_pin="$1" arch="$2"
  "${NERDCTL_BIN}" manifest inspect "${index_pin}" | python3 -c '
import json, sys
arch = sys.argv[1]
for m in json.load(sys.stdin).get("manifests", []):
    if (m.get("platform") or {}).get("os") == "linux" and m["platform"].get("architecture") == arch:
        print(m["digest"]); break' "${arch}"
}

slim_build_arch() {
  local index_pin="$1" arch="$2" child parent
  local -a args=()
  child="$(slim_child_ref "${index_pin}" "${arch}")"
  [ -n "${child}" ] || { warn "[slim] ${index_pin} has no linux/${arch} child"; return 1; }
  parent="${index_pin%@*}@${child}"
  append_common_build_args args "${arch}"
  args+=(--platform "linux/${arch}" -f linux/Dockerfile.slim --build-arg "SOURCE_IMAGE=${parent}")
  log "[slim] ${arch}: from ${parent}"
  run_nerdctl_build "${NERDCTL_BIN}" "${args[@]}" --target slim-smoke . || return 1
  ancestry_label_args args "${parent}" wrapper "${CROSS_RUN_ID}"
  run_nerdctl_build "${NERDCTL_BIN}" "${args[@]}" --target slim -t "$(slim_image_tag "${arch}")" . || return 1
}

# A run never drops an arch the published index carries (AGENTS.md § Push and publish rules).
slim_refuse_shrink() {
  local published missing
  # No index yet is the first publish, so an empty answer is legitimate.
  published="$("${NERDCTL_BIN}" manifest inspect "$(slim_image_tag)" 2>/dev/null | python3 -c '
import json, sys
print("\n".join(sorted({m["platform"]["architecture"] for m in json.load(sys.stdin).get("manifests", []) if m.get("platform")})))' || true)"
  missing="$(LC_ALL=C comm -23 <(printf '%s\n' "${published}" | LC_ALL=C sort) <(printf '%s\n' "${SLIM_ARCH_LIST[@]}" | LC_ALL=C sort))"
  missing="${missing//$'\n'/ }"
  [ -z "${missing// /}" ] || { warn "[slim] $(slim_image_tag) carries ${missing}, which this run does not build"; return 1; }
}

slim_publish() {
  local arch
  local -a refs=()
  slim_refuse_shrink || return 1
  for arch in "${SLIM_ARCH_LIST[@]}"; do
    runtime_push_tag "$(slim_image_tag "${arch}")" || return 1
    refs+=("$(slim_image_tag "${arch}")")
  done
  "${NERDCTL_BIN}" manifest rm "$(slim_image_tag)" >/dev/null 2>&1 || true
  run "${NERDCTL_BIN}" manifest create "$(slim_image_tag)" "${refs[@]}" || return 1
  retry "${PUSH_MAX_ATTEMPTS:-4}" "${PUSH_RETRY_BASE_SECS:-15}" "manifest push $(slim_image_tag)" \
    run "${NERDCTL_BIN}" manifest push --purge "$(slim_image_tag)"
}

slim_parse_args() {
  while [ $# -gt 0 ]; do
    case "$1" in
      --arches) SLIM_ARCHES="${2:?--arches needs a value}"; shift 2 ;;
      --source) SLIM_SOURCE="${2:?--source needs a value}"; shift 2 ;;
      --push) SLIM_PUSH=1; shift ;;
      --dry-run) export DRY_RUN=1; shift ;;
      -h|--help) usage; exit 0 ;;
      *) usage >&2; err "unknown option: $1" ;;
    esac
  done
  SLIM_ARCHES="$(normalize_target_arches "${SLIM_ARCHES:-${CROSS_DEFAULT_ARCHES}}")"
  IFS=',' read -r -a SLIM_ARCH_LIST <<< "${SLIM_ARCHES}"
}

main() {
  local index_pin arch
  slim_parse_args "$@"
  [ -z "$(cross_variant)" ] || err "the slim image derives from :latest only; unset CROSS_VARIANT"
  cross_run_id_ensure
  if is_dry_run; then
    log "[DRY RUN] would build $(slim_image_tag) for ${SLIM_ARCHES} from ${SLIM_SOURCE}, push=${SLIM_PUSH}"
    return 0
  fi
  cd "${REPO_ROOT}"
  index_pin="$(registry_pin_ref "${NERDCTL_BIN}" "${SLIM_SOURCE}")" || err "cannot pin ${SLIM_SOURCE}"
  for arch in "${SLIM_ARCH_LIST[@]}"; do
    slim_build_arch "${index_pin}" "${arch}" || err "[slim] ${arch} failed its build or its slim-smoke gate"
  done
  [ "${SLIM_PUSH}" -eq 0 ] || slim_publish || err "[slim] publishing $(slim_image_tag) failed"
  log "[slim] done: $(slim_image_tag) for ${SLIM_ARCHES}"
}

main "$@"
