#!/usr/bin/env bash
# No committed uv export, and every lock a reader exports from agrees with its pyproject.toml: readers export --frozen, which would ship a lock a manifest bump left behind.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "${1:-${script_dir}/../..}" && pwd)"
# PREFLIGHT_PYTHON may be a command line.
read -r -a python <<< "${PREFLIGHT_PYTHON:-python3}"
"${python[@]}" "${script_dir}/uv_lock_single_source.py" check "${root}"
projects="$("${python[@]}" "${script_dir}/uv_lock_single_source.py" projects "${root}")"
[ -n "${projects}" ] || { echo 'No reader exports a uv lock; the guard found nothing to check' >&2; exit 1; }
# shellcheck source=linux/scripts/01-core/uv-lock-export.sh
source "${script_dir}/01-core/uv-lock-export.sh"
tmp="$(mktemp -d)"
trap 'rm -rf -- "${tmp}"' EXIT
while IFS= read -r project; do
  # --locked, not the readers' --frozen: it refuses a lock that no longer matches its manifest.
  uv_lock_export --locked "${root}/${project}" "${tmp}/requirements.txt"
  echo "Verified uv lock: ${project}/uv.lock"
done <<< "${projects}"
