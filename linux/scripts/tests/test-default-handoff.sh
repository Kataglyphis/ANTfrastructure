#!/usr/bin/env bash
# Synthetic OCI layouts exercise target-bound wiring, not built Media products or hardware.
set -euo pipefail
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: linux/scripts/source_ci/common.py
python3 "${TESTS_DIR}/default_handoff_tests.py" "$@"

# Default Media links every SDK ancestor, so its export parent is the SDK on each arch (mutant default-handoff-sdk-parent).
t_case "default Media's export parent is the SDK on amd64, arm64 and riscv64"
pairs="$(python3 - "${TESTS_DIR}/../local-proof" <<'PY'
import runpy
import sys
from pathlib import Path

local_proof = Path(sys.argv[1]).resolve()
sys.path.insert(0, str(local_proof))
export_profile = runpy.run_path(str(local_proof / 'gpu-oci-handoff.py'))['export_profile']
print(' '.join('/'.join(export_profile('default-media', arch)[:2]) for arch in ('amd64', 'arm64', 'riscv64')))
PY
)"
t_assert_eq "Media/SDK Media/SDK Media/SDK" "${pairs}" "default Media must take the SDK as its parent"
t_summary
