#!/usr/bin/env bash
# doc-gate-fixture.sh — the doc-gate suites' start: harness, private TMPDIR, gate trees, the hub root, the Python and the ${D} fixture prefix.
[ -n "${_DOC_GATE_FIXTURE_LOADED:-}" ] && return 0
_DOC_GATE_FIXTURE_LOADED=1
source "$(dirname "${BASH_SOURCE[0]}")/test-harness.sh"
source "$(dirname "${BASH_SOURCE[0]}")/gate-tree.sh"
t_private_tmpdir
# shellcheck disable=SC2034  # read by the suites that source this file
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)" PY="${PREFLIGHT_PYTHON:-python3}" D='docs/'
