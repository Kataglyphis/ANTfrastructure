#!/usr/bin/env bash
# The shared notice core and tree stager on synthetic trees; each consumer's suite proves its own inventory.
set -u
tests_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${tests_dir}/test-harness.sh"
t_case 'the notice core and the tree stager pass their unit tests'
t_assert_ok python3 -I "${tests_dir}/test_third_party_notices.py"
t_summary
