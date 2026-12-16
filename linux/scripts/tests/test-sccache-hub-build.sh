#!/usr/bin/env bash
# The hub's sccache build: its id names the pinned rev and each patch, each patch is a git am patch, both fixes are in them, and Linux installs this build.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: shared/upstream/sccache/patches/0001-clang-iwithsysroot-preprocessor-path.patch shared/upstream/sccache/patches/0002-plainasm-no-diagnostics-color.patch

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

t_case "-iwithsysroot is a clang preprocessor path argument, so its directory is part of the cache key"
IWS="$(grep -l -e '-iwithsysroot' "${PATCHES}"/*.patch | head -n 1)"
t_assert_contains "${IWS}" "iwithsysroot"
t_assert_contains "$(grep -e '^+ *take_arg!("-iwithsysroot"' "${IWS}")" "PathBuf, CanBeSeparated, PreprocessorArgumentPath"
t_assert_contains "$(grep -e '^+++ ' "${IWS}")" "src/compiler/clang.rs"
t_assert_contains "$(grep -e '^+ *fn test_iwithsysroot' "${IWS}")" "test_iwithsysroot"

t_case "clang gets no -fdiagnostics-color on a plain assembler input unless asked, so emcc's -Werror .s builds pass"
ASM="$(grep -l -e 'test_compile_plain_assembler_no_color' "${PATCHES}"/*.patch | head -n 1)"
t_assert_contains "${ASM}" "plainasm"
t_assert_contains "$(grep -e '^+++ ' "${ASM}")" "src/compiler/gcc.rs"
t_assert_contains "$(grep -e '^+ *ColorMode::Auto =>' "${ASM}")" "parsed_args.language != Language::Assembler"
t_assert_contains "$(grep -e '^+ *ColorMode::On =>' "${ASM}")" "true"

t_case "the Linux images install exactly this build: the hub's release base, at SCCACHE_BUILD_ID"
t_assert_eq "https://github.com/Kataglyphis/ANTfrastructure/releases/download/sccache-v" "${SCCACHE_LINUX_DOWNLOAD_BASE:-}" "the Linux base is the hub's releases"
t_assert_eq "${SCCACHE_BUILD_ID:-}" "${SCCACHE_LINUX_VERSION:-}" "the installed release is the one this rev builds"
t_assert_eq "https://github.com/mozilla/sccache/releases/download/v" "${SCCACHE_DOWNLOAD_BASE:-}" "Windows keeps mozilla's release"

t_summary
