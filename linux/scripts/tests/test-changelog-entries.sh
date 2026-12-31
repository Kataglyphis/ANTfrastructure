#!/usr/bin/env bash
# Throwaway changelogs in the hub's and the apps' layout; the site, the release and the link gate have their own suites.
set -euo pipefail
# test-deps: docs/scripts/changelog_entries.py
python3 "$(dirname "${BASH_SOURCE[0]}")/changelog_entries_tests.py" "$@"
