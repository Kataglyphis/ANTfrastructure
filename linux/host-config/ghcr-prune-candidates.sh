#!/usr/bin/env bash
# Deletes candidate-only versions older than 30 days that no live file names; the scheduled ghcr-cleanup.yml runs it: docs/linux-host-setup.md#b8-ghcr-registry-hygiene
set -euo pipefail

_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
stale="$(mktemp)"
trap 'rm -f "${stale}"' EXIT
python3 "${_dir}/ghcr-candidate-tags.py" --unreferenced-tags-file "${stale}"
if [ -s "${stale}" ]; then
  bash "${_dir}/ghcr-delete-tags.sh" --from-file "${stale}"
else
  echo '[ghcr-candidates] no stale candidate tags'
fi
