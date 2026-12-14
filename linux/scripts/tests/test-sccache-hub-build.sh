#!/usr/bin/env bash
# The hub's sccache build: its id names the pinned source rev, each patch is a git am patch, and -iwithsysroot reaches the cache key as an include path.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"

ROOT="$(cd "${TESTS_DIR}/../../.." && pwd)"
PATCHES="${ROOT}/shared/upstream/sccache/patches"
source "${ROOT}/linux/scripts/01-core/load-versions-env.sh"
load_versions_env "${ROOT}/linux/scripts/01-core/versions.env"

t_case "SCCACHE_BUILD_ID is <version>-<rev7>-<label>, and rev7 is SCCACHE_SOURCE_REV's"
t_assert_eq 40 "$(printf '%s' "${SCCACHE_SOURCE_REV:-}" | tr -cd 'a-f0-9' | wc -c)" "SCCACHE_SOURCE_REV is a full lowercase commit id"
IFS=- read -r id_version id_rev id_label <<< "${SCCACHE_BUILD_ID:-}"
t_assert_contains "${id_version}" "."
t_assert_eq "${SCCACHE_SOURCE_REV:0:7}" "${id_rev}" "the build id names the pinned rev"
t_assert_eq 1 "$([ -n "${id_label}" ] && echo 1 || echo 0)" "the build id carries a label"

t_case "every patch is a git format-patch that git am can apply"
n=0
for p in "${PATCHES}"/*.patch; do
  [ -e "${p}" ] || continue
  n=$((n + 1))
  t_assert_eq 0 "$(head -n 1 "${p}" | grep -cvE '^From [0-9a-f]{40} ')" "${p##*/} starts with a From <sha> line"
  t_assert_contains "$(grep -m1 '^Subject: ' "${p}")" "[PATCH]"
done
t_assert_eq 1 "$([ "${n}" -ge 1 ] && echo 1 || echo 0)" "patches/ holds at least one patch"

t_case "-iwithsysroot is a clang preprocessor path argument, so its directory is part of the cache key"
IWS="$(grep -l -e '-iwithsysroot' "${PATCHES}"/*.patch | head -n 1)"
t_assert_contains "${IWS}" "iwithsysroot"
t_assert_contains "$(grep -e '^+ *take_arg!("-iwithsysroot"' "${IWS}")" "PathBuf, CanBeSeparated, PreprocessorArgumentPath"
t_assert_contains "$(grep -e '^+++ ' "${IWS}")" "src/compiler/clang.rs"
t_assert_contains "$(grep -e '^+ *fn test_iwithsysroot' "${IWS}")" "test_iwithsysroot"

t_summary
