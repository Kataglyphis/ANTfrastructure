#!/usr/bin/env bash
# lane_replay.py and lane-prelude.sh on throwaway workflow files; not covered: a real container, which prove-lane.sh starts.
set -euo pipefail
# shellcheck disable=SC2086 # the interpreter may be a command line
${PREFLIGHT_PYTHON:-python3} "$(dirname "${BASH_SOURCE[0]}")/lane_replay_tests.py" "$@"
