#!/usr/bin/env bash
# Synthetic OCI layouts exercise the NVIDIA source wiring without building either architecture.
set -euo pipefail
# test-deps: linux/scripts/01-core/context-management.sh linux/scripts/01-core/tag-naming.sh linux/scripts/local-proof/*.py
python3 "$(dirname "${BASH_SOURCE[0]}")/nvidia_handoff_tests.py" "$@"
