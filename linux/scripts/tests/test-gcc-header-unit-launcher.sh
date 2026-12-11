#!/usr/bin/env bash
# The launcher's flags, keys and mapper patching, and a real g++ header-unit build.
set -euo pipefail
python3 "$(dirname "${BASH_SOURCE[0]}")/gcc_header_unit_launcher_tests.py" "$@"
