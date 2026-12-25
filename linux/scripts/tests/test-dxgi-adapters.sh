#!/usr/bin/env bash
# The shared choice of a Windows graphics card and the hub's check of one index, both over a fake DXGI.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
"${PREFLIGHT_PYTHON:-python3}" -I "${root}/shared/python/tests/test_dxgi_adapters.py"
"${PREFLIGHT_PYTHON:-python3}" -I "${root}/windows/scripts/tests/test_dxgi_adapter.py"
