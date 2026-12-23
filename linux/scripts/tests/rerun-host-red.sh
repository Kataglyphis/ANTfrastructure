#!/usr/bin/env bash
# rerun-host-red.sh <suite>...: suites red on a developer's host, run again in the CI image; see docs/test-tiers.md#suites-red-on-a-host
set -uo pipefail
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ "$#" -gt 0 ] || { echo "usage: rerun-host-red.sh <test-*.sh>..." >&2; exit 2; }

# The image starts as root, which no permission fixture survives; CI's runner is an ordinary user.
if [ "$(id -u)" = 0 ]; then
  _uid="$(stat -c %u "${TESTS_DIR}")" _gid="$(stat -c %g "${TESTS_DIR}")"
  # A rootless engine shows the checkout as root's, so the image's own user stands in: its SDK caches are that user's.
  [ "${_uid}" != 0 ] || { _uid="$(id -u kataglyphis 2>/dev/null || echo 1000)"; _gid="$(id -g kataglyphis 2>/dev/null || echo 1000)"; }
  _home="$(mktemp -d)" && chown "${_uid}" "${_home}" || exit 2
  exec setpriv --reuid="${_uid}" --regid="${_gid}" --clear-groups env HOME="${_home}" \
    GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.directory "GIT_CONFIG_VALUE_0=*" bash "${BASH_SOURCE[0]}" "$@"
fi

_log="$(mktemp)" || exit 2
trap 'rm -f "${_log}"' EXIT
RUN_TESTS_ONLY="$*" bash "${TESTS_DIR}/run-tests.sh" 2>&1 | tee "${_log}"
if [ "${PIPESTATUS[0]}" -eq 0 ]; then
  echo "rerun-host-red: all $# suite(s) pass in the image"
  exit 0
fi

# A suite that only lacks a prerequisite cannot be graded here either, so CI grades it; anything else fails.
_verdict="$(sed 's/\x1b\[[0-9;]*m//g' "${_log}" | awk '
  /^== test-[^ ]+ ==$/ { suite = $2; next }
  /^[0-9]+ suite\(s\) failed: / { for (i = 4; i <= NF; i++) failed[$i] = 1; next }
  /^  FAIL \[[^]]*\] prerequisite missing: / { lacks[suite] = 1; next }
  /^  (FAIL \[|LEFTOVER:|REPO CHANGED:|TIMEOUT:)/ { broken[suite] = 1 }
  END {
    for (s in failed) { n++; if (broken[s] || !lacks[s]) bad++; else names = names " " s }
    if (n && !bad) print names
  }')"
if [ -n "${_verdict}" ]; then
  echo "rerun-host-red: not graded here, a prerequisite is missing in the image; CI runs:${_verdict}"
  exit 0
fi
echo "rerun-host-red: a suite fails in the image too" >&2
exit 1
