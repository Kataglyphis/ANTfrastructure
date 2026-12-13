#!/usr/bin/env bash
# Reads the Dockerfiles: a host run can pass while an image lacks a module its script imports.
set -euo pipefail
python3 "$(dirname "${BASH_SOURCE[0]}")/image_script_imports_tests.py" "$@"
