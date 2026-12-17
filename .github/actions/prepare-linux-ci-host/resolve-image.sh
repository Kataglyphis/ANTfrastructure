#!/usr/bin/env bash
# The image a Linux container action runs: <image>, or with <addon> set that add-on's index; see docs/addon-images.md#a-ci-lane-in-an-add-on
set -euo pipefail

image="${1:?usage: resolve-image.sh <image> <addon> <output file>}"
addon="${2-}"
output="${3:?usage: resolve-image.sh <image> <addon> <output file>}"
ref_sh="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)/linux/scripts/ci-image-ref.sh"

if [ -n "${addon}" ]; then
  # Both set is ambiguous: one of them would be silently ignored.
  if [ "${image}" != "$(bash "${ref_sh}")" ]; then
    echo "::error::pass image or addon, not both (image: ${image}, addon: ${addon})"
    exit 1
  fi
  if ! image="$(bash "${ref_sh}" --addon "${addon}" 2>&1)"; then
    echo "::error::${image}"
    exit 1
  fi
fi
echo "container image: ${image}"
echo "ref=${image}" >> "${output}"
