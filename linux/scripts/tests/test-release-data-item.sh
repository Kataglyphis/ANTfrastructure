#!/usr/bin/env bash
# Run data-item tests only against disposable fixtures, mocked subprocesses and a fail-closed gh shim.

# test-deps: shared/python/release_data_item.py shared/python/release_data_item_common.py shared/python/attach_release_assets.py shared/python/tests/*.py linux/scripts/verify_package_license.py linux/scripts/verify_workflow_conventions.py linux/scripts/workflow_*_checks.py .github/workflows/release-data-item.yml
set -euo pipefail

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "${TESTS_DIR}/../../.." && pwd)"
cd "${ROOT}"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
mkdir -p "${work}/bin" "${work}/gh-config"
cat >"${work}/bin/gh" <<'SHIM'
#!/usr/bin/env bash
printf 'unexpected unmocked gh command: %s\n' "$*" >&2
exit 97
SHIM
chmod +x "${work}/bin/gh"
export PATH="${work}/bin:${PATH}"
export GH_CONFIG_DIR="${work}/gh-config"
if [[ -n "${PREFLIGHT_PYTHON:-}" ]]; then
  read -r -a python <<<"${PREFLIGHT_PYTHON}"
else
  python=(python3)
fi
"${python[@]}" -I shared/python/release_data_item.py --help >/dev/null
"${python[@]}" -m unittest discover -s shared/python/tests -p 'test_release_data_item*.py' -v
