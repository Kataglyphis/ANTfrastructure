#!/usr/bin/env bash
# The head of every script lane_replay.py writes: what a runner gives its steps, and the verdict on each. See docs/lane-receipts.md#what-is-replayed
set -uo pipefail

LANE_FILES="$(mktemp -d)"
export CI=true GITHUB_ACTIONS=true GITHUB_WORKSPACE="${PWD}" RUNNER_TEMP="${LANE_FILES}" RUNNER_OS=Linux
export GITHUB_ENV="${LANE_FILES}/env" GITHUB_OUTPUT="${LANE_FILES}/output" GITHUB_PATH="${LANE_FILES}/path"
export GITHUB_STEP_SUMMARY="${LANE_FILES}/summary"
case "$(uname -m)" in aarch64) export RUNNER_ARCH=ARM64 ;; *) export RUNNER_ARCH=X64 ;; esac
: > "${GITHUB_ENV}"; : > "${GITHUB_OUTPUT}"; : > "${GITHUB_PATH}"; : > "${GITHUB_STEP_SUMMARY}"

# lane_begin <step>: the headline, and the clock of the step.
lane_begin() {
  LANE_STEP="$1" LANE_START="${SECONDS}"
  printf '\n=== %s\n' "${LANE_STEP}"
}

# lane_end <exit code> <continue-on-error>: the first red step ends the job, as nothing after it could make the lane green.
lane_end() {
  local line
  printf '=== %s: exit %s after %s s\n' "${LANE_STEP}" "$1" "$((SECONDS - LANE_START))"
  [ "$1" -eq 0 ] || [ "$2" = true ] || exit "$1"
  # What the step wrote to GITHUB_ENV, for the steps after it.
  while IFS= read -r line; do
    [[ "${line}" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]] || { printf 'lane-replay: cannot read this GITHUB_ENV line: %s\n' "${line}" >&2; exit 2; }
    export "${line?}"
  done < "${GITHUB_ENV}"
  : > "${GITHUB_ENV}"
  [ ! -s "${GITHUB_PATH}" ] || { printf 'lane-replay: %s wrote GITHUB_PATH, which this tool does not replay\n' "${LANE_STEP}" >&2; exit 2; }
}
