#!/usr/bin/env bash
# Every dependency archive the MIGraphX build fetches must be held to the source's requirements.txt; a real tarball is outside this suite.
set -uo pipefail
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
DIR="${TESTS_DIR}/../03-media/build/migraphx"
PREPARE="${DIR}/prepare-source-build.sh"

t_case "each fetched dependency's pin is checked against requirements.txt"
while IFS='|' read -r name key _sha _url; do
  [ "${name}" = migraphx ] && continue
  _hits="$(grep -F '/requirements.txt"' "${PREPARE}" | grep -cF "\${${key}}" || true)"
  t_assert_eq "1" "${_hits}" "${name} (${key}) is fetched but never compared with requirements.txt"
done < "${DIR}/source-archives.txt"

t_case "the suite reads a real table, not an empty one"
t_assert_ok test "$(grep -c '|' "${DIR}/source-archives.txt")" -ge 7

t_summary
