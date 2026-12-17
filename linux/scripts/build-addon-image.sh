#!/usr/bin/env bash
# Builds, gates and publishes a feature add-on from the published :latest index: docs/addon-images.md#how-it-is-built
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=linux/scripts/01-core/artifact-common.sh
source "${REPO_ROOT}/linux/scripts/01-core/artifact-common.sh"
# shellcheck source=linux/scripts/01-core/chain-lifecycle.sh
source "${REPO_ROOT}/linux/scripts/01-core/chain-lifecycle.sh"

ADDON_NAME="slim"
ADDON_SOURCE=""
ADDON_PUSH=0
ADDON_ARCHES=""
ADDON_ARCH_LIST=()

usage() {
  cat <<'USAGE'
Usage: build-addon-image.sh [options]

Builds the add-on's Dockerfile (linux/Dockerfile.<addon>, android: linux/Dockerfile.android-addon) for each arch from that arch's child of the published
:latest index (gates: :latest-slim), pinned by digest, runs its <addon>-smoke gate, and tags :latest-<addon>-<arch>.

Options:
  --addon NAME      slim (default), or another add-on in linux/scripts/01-core/addon-images.txt
  --arches LIST     Comma-separated arches (default: CROSS_DEFAULT_ARCHES; amd64,arm64 for gates and esp, amd64 for android)
  --source REF      The index to derive from (default: IMAGE_REGISTRY_PREFIX:latest; :latest-slim for gates)
  --push            Push every arch, then the :latest-<addon> index
  --dry-run         Print the plan and the pinned index and children; build nothing
  -h, --help        Show this help text
USAGE
}

# esp-rs, actionlint and gitleaks publish Linux builds for amd64 and arm64 only; the Android SDK and NDK run on linux-x86_64 only.
addon_default_arches() {
  case "${ADDON_NAME}" in
    esp|gates) printf 'amd64,arm64' ;;
    android) printf 'amd64' ;;
    *) printf '%s' "${CROSS_DEFAULT_ARCHES}" ;;
  esac
}

# The gates profile is slim plus the gate tools, so it derives from the published slim index.
addon_default_source() {
  case "${ADDON_NAME}" in
    gates) addon_image_tag slim ;;
    *) printf '%s:latest' "${IMAGE_REGISTRY_PREFIX}" ;;
  esac
}

# linux/Dockerfile.android is the chain's Android stage (cross-android-<arch>), so the add-on is named apart.
addon_dockerfile() {
  case "${ADDON_NAME}" in
    android) printf 'linux/Dockerfile.android-addon' ;;
    *) printf 'linux/Dockerfile.%s' "${ADDON_NAME}" ;;
  esac
}

# The child digest of <arch> in a pinned index; empty when the index lacks the arch.
addon_child_ref() {
  local index_pin="$1" arch="$2"
  "${NERDCTL_BIN}" manifest inspect "${index_pin}" | python3 -c '
import json, sys
arch = sys.argv[1]
for m in json.load(sys.stdin).get("manifests", []):
    if (m.get("platform") or {}).get("os") == "linux" and m["platform"].get("architecture") == arch:
        print(m["digest"]); break' "${arch}"
}

# <index pin> <arch>: prints the arch's child, pinned; rc 1 when the index lacks it.
addon_parent_ref() {
  local child
  child="$(addon_child_ref "$1" "$2")"
  [ -n "${child}" ] || { warn "[${ADDON_NAME}] $1 has no linux/$2 child"; return 1; }
  printf '%s@%s' "${1%@*}" "${child}"
}

addon_build_arch() {
  local index_pin="$1" arch="$2" parent artifact
  local -a args=()
  parent="$(addon_parent_ref "${index_pin}" "${arch}")" || return 1
  append_common_build_args args "${arch}"
  args+=(--platform "linux/${arch}" -f "$(addon_dockerfile)" --build-arg "SOURCE_IMAGE=${parent}")
  # Its installers' libraries come from this checkout, not :latest's /opt/scripts: docs/addon-images.md#an-add-on-runs-this-checkouts-scripts
  append_script_closure_context args "$(addon_dockerfile)" || return 1
  if [ "${ADDON_NAME}" = android ]; then
    # The chain's artifact carries the SDK and the prebuilt libraries; :latest no longer does. Pinned like the source.
    artifact="$(registry_pin_ref "${NERDCTL_BIN}" "$(cross_android_tag "${arch}")")" \
      || { warn "[android] cannot pin $(cross_android_tag "${arch}"): the chain's android stage must have pushed it"; return 1; }
    args+=(--build-arg "ARTIFACT_IMAGE=${artifact}")
  fi
  log "[${ADDON_NAME}] ${arch}: from ${parent}"
  run_nerdctl_build "${NERDCTL_BIN}" "${args[@]}" --target "${ADDON_NAME}-smoke" . || return 1
  ancestry_label_args args "${parent}" wrapper "${CROSS_RUN_ID}"
  run_nerdctl_build "${NERDCTL_BIN}" "${args[@]}" --target "${ADDON_NAME}" -t "$(addon_image_tag "${ADDON_NAME}" "${arch}")" . || return 1
  # The smoke proves each tool's pin; this proves the gates run with nothing else, offline.
  [ "${ADDON_NAME}" != gates ] || run bash "${REPO_ROOT}/linux/scripts/check-gates-image.sh" --platform "linux/${arch}" "$(addon_image_tag gates "${arch}")"
}

# A run never drops an arch the published index carries (AGENTS.md § Push and publish rules).
addon_refuse_shrink() {
  local published missing
  # No index yet is the first publish, so an empty answer is legitimate.
  published="$("${NERDCTL_BIN}" manifest inspect "$(addon_image_tag "${ADDON_NAME}")" 2>/dev/null | python3 -c '
import json, sys
print("\n".join(sorted({m["platform"]["architecture"] for m in json.load(sys.stdin).get("manifests", []) if m.get("platform")})))' || true)"
  missing="$(LC_ALL=C comm -23 <(printf '%s\n' "${published}" | LC_ALL=C sort) <(printf '%s\n' "${ADDON_ARCH_LIST[@]}" | LC_ALL=C sort))"
  missing="${missing//$'\n'/ }"
  [ -z "${missing// /}" ] || { warn "[${ADDON_NAME}] $(addon_image_tag "${ADDON_NAME}") carries ${missing}, which this run does not build"; return 1; }
}

addon_publish() {
  local arch
  local -a refs=()
  addon_refuse_shrink || return 1
  for arch in "${ADDON_ARCH_LIST[@]}"; do
    runtime_push_tag "$(addon_image_tag "${ADDON_NAME}" "${arch}")" || return 1
    refs+=("$(addon_image_tag "${ADDON_NAME}" "${arch}")")
  done
  "${NERDCTL_BIN}" manifest rm "$(addon_image_tag "${ADDON_NAME}")" >/dev/null 2>&1 || true
  run "${NERDCTL_BIN}" manifest create "$(addon_image_tag "${ADDON_NAME}")" "${refs[@]}" || return 1
  retry "${PUSH_MAX_ATTEMPTS:-4}" "${PUSH_RETRY_BASE_SECS:-15}" "manifest push $(addon_image_tag "${ADDON_NAME}")" \
    run "${NERDCTL_BIN}" manifest push --purge "$(addon_image_tag "${ADDON_NAME}")"
}

# esp-rs, actionlint and gitleaks build for amd64 and arm64; another arch would fail inside the install step. The Android stack is amd64 alone.
addon_check_arches() {
  local arch
  for arch in "${ADDON_ARCH_LIST[@]}"; do
    case "${ADDON_NAME}:${arch}" in
      esp:amd64|esp:arm64|gates:amd64|gates:arm64|android:amd64) ;;
      esp:*) err "[esp] esp-rs publishes no Linux build for ${arch}" ;;
      gates:*) err "[gates] actionlint and gitleaks publish no Linux build for ${arch}" ;;
      android:*) err "[android] the Android SDK and NDK run on linux-x86_64 only, not ${arch}" ;;
    esac
  done
}

# 01-core/addon-images.txt is the one list, which verify_ci_image_refs.py and the CI actions' `addon:` input read too.
addon_check_name() {
  local known
  known="$(bash "${REPO_ROOT}/linux/scripts/ci-image-ref.sh" --list-addons)" || err "cannot read the add-on list"
  grep -qxF -e "${ADDON_NAME}" <<< "${known}" \
    || err "unknown add-on: ${ADDON_NAME} ($(tr '\n' ' ' <<< "${known}" | sed 's/ $//'))"
}

addon_parse_args() {
  while [ $# -gt 0 ]; do
    case "$1" in
      --addon) ADDON_NAME="${2:?--addon needs a value}"; shift 2 ;;
      --arches) ADDON_ARCHES="${2:?--arches needs a value}"; shift 2 ;;
      --source) ADDON_SOURCE="${2:?--source needs a value}"; shift 2 ;;
      --push) ADDON_PUSH=1; shift ;;
      --dry-run) export DRY_RUN=1; shift ;;
      -h|--help) usage; exit 0 ;;
      *) usage >&2; err "unknown option: $1" ;;
    esac
  done
  addon_check_name
  ADDON_SOURCE="${ADDON_SOURCE:-$(addon_default_source)}"
  ADDON_ARCHES="$(normalize_target_arches "${ADDON_ARCHES:-$(addon_default_arches)}")"
  IFS=',' read -r -a ADDON_ARCH_LIST <<< "${ADDON_ARCHES}"
  addon_check_arches
}

addon_main() {
  local index_pin arch parent
  addon_parse_args "$@"
  [ -z "$(cross_variant)" ] || err "[${ADDON_NAME}] derives from :latest only; unset CROSS_VARIANT"
  cross_run_id_ensure
  cd "${REPO_ROOT}"
  index_pin="$(registry_pin_ref "${NERDCTL_BIN}" "${ADDON_SOURCE}")" || err "cannot pin ${ADDON_SOURCE}"
  if is_dry_run; then
    log "[DRY RUN] would build $(addon_image_tag "${ADDON_NAME}") for ${ADDON_ARCHES} from ${index_pin}, push=${ADDON_PUSH}"
    for arch in "${ADDON_ARCH_LIST[@]}"; do
      parent="$(addon_parent_ref "${index_pin}" "${arch}")" || err "[${ADDON_NAME}] cannot plan ${arch}"
      log "[DRY RUN] ${arch}: from ${parent}"
    done
    return 0
  fi
  for arch in "${ADDON_ARCH_LIST[@]}"; do
    addon_build_arch "${index_pin}" "${arch}" || err "[${ADDON_NAME}] ${arch} failed its build or its ${ADDON_NAME}-smoke gate"
  done
  [ "${ADDON_PUSH}" -eq 0 ] || addon_publish || err "[${ADDON_NAME}] publishing $(addon_image_tag "${ADDON_NAME}") failed"
  log "[${ADDON_NAME}] done: $(addon_image_tag "${ADDON_NAME}") for ${ADDON_ARCHES}"
}

addon_main "$@"
