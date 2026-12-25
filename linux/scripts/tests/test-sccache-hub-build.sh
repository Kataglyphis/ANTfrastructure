#!/usr/bin/env bash
# The hub's sccache build: its id names the pinned rev and each patch, each patch is a git am patch, every fix is in them, and Linux installs this build.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: shared/upstream/sccache/patches/0001-emcc-version-in-key.patch shared/upstream/sccache/patches/0002-emcc-separate-setting.patch shared/upstream/sccache/patches/0003-emcc-env-in-key.patch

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

t_case "the build id's label names each patch, in order, so a release says which patches it carries"
IFS=- read -r -a id_words <<< "${id_label}"
mapfile -t patch_files < <(cd "${PATCHES}" && LC_ALL=C ls -1 -- *.patch)
t_assert_eq "${#patch_files[@]}" "${#id_words[@]}" "one label word per patch: ${id_label} vs ${patch_files[*]}"
for i in "${!patch_files[@]}"; do
  words="-$(basename "${patch_files[$i]}" .patch)-"
  t_assert_contains "${words}" "-${id_words[$i]:-<none>}-" "label word $((i + 1)) names ${patch_files[$i]}"
done

t_case "each of the three emcc fixes is in its patch, code and test"
VERSION="${PATCHES}/0001-emcc-version-in-key.patch"
t_assert_contains "$(grep -e '^+compiler_version=__VERSION__ ' "${VERSION}")" "__EMSCRIPTEN_major__.__EMSCRIPTEN_minor__.__EMSCRIPTEN_tiny__"
t_assert_contains "$(grep -e '^+fn test_emscripten_version_affects_cache' "${VERSION}")" "test_emscripten_version"
SETTING="${PATCHES}/0002-emcc-separate-setting.patch"
t_assert_contains "$(grep -e '^+ *&join_emcc_settings(arguments),' "${SETTING}")" "join_emcc_settings"
t_assert_contains "$(grep -e '^+ *fn test_emcc_separate_setting' "${SETTING}")" "test_emcc_separate"
ENV_KEY="${PATCHES}/0003-emcc-env-in-key.patch"
t_assert_eq 2 "$(grep -c -e '^+ *"EMCC_CFLAGS",' "${ENV_KEY}")" "both cache keys hash EMCC_CFLAGS"
t_assert_eq 1 "$(grep -c -e '^+ *"EMCC_STRICT",' "${ENV_KEY}")" "the preprocessor cache key hashes EMCC_STRICT"

t_case "the Linux images install exactly this build: the hub's release base, at SCCACHE_BUILD_ID"
t_assert_eq "https://github.com/Kataglyphis/ANTfrastructure/releases/download/sccache-v" "${SCCACHE_LINUX_DOWNLOAD_BASE:-}" "the Linux base is the hub's releases"
t_assert_eq "${SCCACHE_BUILD_ID:-}" "${SCCACHE_LINUX_VERSION:-}" "the installed release is the one this rev builds"
t_assert_eq "https://github.com/mozilla/sccache/releases/download/v" "${SCCACHE_DOWNLOAD_BASE:-}" "Windows keeps mozilla's release"

t_summary
