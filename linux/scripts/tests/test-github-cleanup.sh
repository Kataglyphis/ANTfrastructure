#!/usr/bin/env bash
# The GitHub cleanup against a made-up repository; no request leaves the host.
set -euo pipefail
# test-deps: linux/scripts/github_cleanup.py linux/scripts/develop_red.py
python3 "$(dirname "${BASH_SOURCE[0]}")/github_cleanup_tests.py" "$@"
