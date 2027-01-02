#!/usr/bin/env bash
# What BuildKit reads from both buildkitd.toml files; it drops a key in the wrong table without a word. Not covered: the daemon itself.
set -u
source "${BASH_SOURCE[0]%/*}/test-harness.sh"
ROOT="${_T_SCRIPTS}/../.."

# <file> <worker>: the worker's own settings, then every key of its gcpolicy blocks BuildKit has no name for there.
_settings() {
  "${PREFLIGHT_PYTHON:-python3}" -I - "$1" "$2" <<'PY'
import sys
import tomllib

with open(sys.argv[1], "rb") as handle:
    worker = tomllib.load(handle)["worker"][sys.argv[2]]
known = {"all", "filters", "keepBytes", "keepDuration", "maxUsedSpace", "minFreeSpace", "reservedSpace"}
print("limit", worker.get("max-parallelism"))
print("lost", *sorted({key for policy in worker["gcpolicy"] for key in policy} - known))
PY
}

t_case "the limit on parallel steps belongs to the worker, not to the last gcpolicy block"
t_assert_contains "$(_settings "${ROOT}/linux/host-config/buildkitd.toml" oci)" "limit 4"

t_case "no gcpolicy block holds a key BuildKit drops there"
t_assert_eq "lost" "$(_settings "${ROOT}/linux/host-config/buildkitd.toml" oci | tail -n 1)"
t_assert_eq "lost" "$(_settings "${ROOT}/windows/buildkitd.toml" containerd | tail -n 1)"

t_summary
