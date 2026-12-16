#!/usr/bin/env bash
# Reads the Dockerfiles: a host run can pass while an image lacks a module its script imports.
set -euo pipefail
# test-deps: linux/scripts/*.py shared/upstream/llguidance/check-cargo-lock.py
python3 "$(dirname "${BASH_SOURCE[0]}")/image_script_imports_tests.py" "$@"
