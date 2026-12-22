#!/usr/bin/env bash
# Empty PATH fences unqualified tools; actual package operations and arbitrary absolute commands are outside coverage.
set -eu
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
t_skip_unless "a POSIX host, whose absolute paths the apt fixture embeds" test "$(uname -s)" = Linux
exec python3 "${TESTS_DIR}/apt-update-selection-tests.py" "$@"
