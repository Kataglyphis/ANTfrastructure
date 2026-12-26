#!/usr/bin/env bash
# ci-image-ref.sh - print the family CI container image reference.

# For callers that use no action; see docs/shared-script-libraries.md#ci-image-refsh--the-family-ci-image-reference

# No consumer root on purpose: it only ever reads this repo's versions.env.

# A missing key fails hard: an empty ref makes docker run treat the next argument as the image.
set -euo pipefail

# Overridable for the self-test only; the default is this repo's own copy.
: "${CI_IMAGE_REF_VERSIONS_ENV:=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/01-core/versions.env}"

# Parsed, never sourced: load_versions_env lets a stray env var win and redirect every caller.
ci_image_ref_read_key() {
  local key="${1:?key required}" file="${2:?versions.env path required}" value
  value="$(sed -n "s/^${key}=//p" "${file}" | tail -n 1)"
  value="${value%\"}"; value="${value#\"}"
  value="${value%\'}"; value="${value#\'}"
  if [ -z "${value}" ]; then
    printf 'ci-image-ref.sh: %s is not set in %s\n' "${key}" "${file}" >&2
    printf '                 That file is the fleet-wide owner of the CI image tags; a\n' >&2
    printf '                 missing key means the ANTfrastructure pin predates the convention.\n' >&2
    return 1
  fi
  printf '%s' "${value}"
}

ci_image_ref_require_file() {
  if [ ! -f "$1" ]; then
    printf 'ci-image-ref.sh: %s not found: %s\n' "$(basename "$1")" "$1" >&2
    printf '                 git submodule update --init --recursive third_party/ANTfrastructure\n' >&2
    return 1
  fi
}

# ci_image_repository [versions.env]: the package without a tag, for a caller that adds its own tag or digest.
ci_image_repository() {
  local file="${1:-${CI_IMAGE_REF_VERSIONS_ENV}}" prefix
  ci_image_ref_require_file "${file}" || return 1
  prefix="$(ci_image_ref_read_key IMAGE_REGISTRY_PREFIX "${file}")" || return 1
  printf '%s\n' "${prefix}"
}

# ci_image_ref [linux|windows] [versions.env]
ci_image_ref() {
  local platform="${1:-linux}" file="${2:-${CI_IMAGE_REF_VERSIONS_ENV}}" tag_key prefix tag
  case "${platform}" in
    linux)   tag_key=CI_IMAGE_LINUX_TAG ;;
    windows) tag_key=CI_IMAGE_WINDOWS_TAG ;;
    windows-arm64) tag_key=CI_IMAGE_WINDOWS_ARM64_TAG ;;
    *)
      printf 'ci-image-ref.sh: unknown platform "%s" (expected linux, windows or windows-arm64)\n' "${platform}" >&2
      return 1
      ;;
  esac
  prefix="$(ci_image_repository "${file}")" || return 1
  tag="$(ci_image_ref_read_key "${tag_key}" "${file}")" || return 1
  printf '%s:%s\n' "${prefix}" "${tag}"
}

# ci_image_addon_names [versions.env]: one add-on per line, from addon-images.txt beside versions.env.
ci_image_addon_names() {
  local list names
  list="$(dirname "${1:-${CI_IMAGE_REF_VERSIONS_ENV}}")/addon-images.txt"
  ci_image_ref_require_file "${list}" || return 1
  names="$(sed -e 's/#.*//' -e 's/[[:space:]]//g' "${list}" | grep -v '^$' || true)"
  if [ -z "${names}" ]; then
    printf 'ci-image-ref.sh: %s names no add-on\n' "${list}" >&2
    return 1
  fi
  printf '%s\n' "${names}"
}

# ci_image_addon_ref <add-on> [versions.env]: the add-on's :latest-<add-on> index, as addon_image_tag composes it.
ci_image_addon_ref() {
  local addon="${1:-}" file="${2:-${CI_IMAGE_REF_VERSIONS_ENV}}" names prefix
  names="$(ci_image_addon_names "${file}")" || return 1
  if ! grep -qxF -e "${addon}" <<< "${names}"; then
    printf 'ci-image-ref.sh: unknown add-on "%s" (expected one of: %s)\n' "${addon}" "$(tr '\n' ' ' <<< "${names}" | sed 's/ $//')" >&2
    return 1
  fi
  prefix="$(ci_image_repository "${file}")" || return 1
  printf '%s:latest-%s\n' "${prefix}" "${addon}"
}

_ci_image_ref_main() {
  local platform=linux
  case "${1:-}" in
    --linux|"") ;;
    --windows) platform=windows ;;
    --windows-arm64) platform=windows-arm64 ;;
    --addon)
      if [ -z "${2:-}" ]; then
        printf 'ci-image-ref.sh: --addon needs a name\n' >&2
        return 2
      fi
      ci_image_addon_ref "$2"
      return
      ;;
    --list-addons)
      ci_image_addon_names
      return
      ;;
    --repository)
      ci_image_repository
      return
      ;;
    -h|--help)
      printf 'Usage: ci-image-ref.sh [--linux|--windows|--windows-arm64|--addon NAME|--list-addons|--repository]\n' >&2
      return 0
      ;;
    *)
      printf 'ci-image-ref.sh: unknown argument "%s" (expected --linux, --windows, --windows-arm64, --addon, --list-addons or --repository)\n' "$1" >&2
      return 2
      ;;
  esac
  ci_image_ref "${platform}"
}

# Sourceable as a library (ci_image_ref), executable as the one-line printer.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  _ci_image_ref_main "$@"
fi
