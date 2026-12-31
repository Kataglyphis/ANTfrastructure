#!/usr/bin/env bash
# start-pull.sh <image> <attempts> <timeout-seconds> <output file>: pulls in the background; the action's wait step finds the pull by the state= line.
set -euo pipefail
# A directory of its own, so a second prologue in the job never reads the first one's verdict.
state="$(mktemp -d "${RUNNER_TEMP:?}/prologue-pull.XXXXXX")/pull"
nohup bash "$(dirname "${BASH_SOURCE[0]}")/pull-image.sh" "$1" "$2" "$3" "${state}" > "${state}.log" 2>&1 < /dev/null &
echo "$!" > "${state}.pid"
echo "state=${state}" >> "$4"
echo "Pulling $1 in the background (pid $!); a later step of this action waits for it."
