#!/usr/bin/env bash
# Mocked gate logic only: the ReFS staging, diskpart and the daemon are proven by the Windows self-test job.
set -euo pipefail
python3 "$(dirname "${BASH_SOURCE[0]}")/selftest_docker_root_tests.py" "$@"
