#!/usr/bin/env bash
# Fixture cases for verify_engine_deps_pins.py; the real snapshot is red by design, so it is checked by hand.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
GATE="${TESTS_DIR}/../verify_engine_deps_pins.py"
COMMIT="d2ed487e5b1552fb14459160f83229151411779a"
SHA="0123456789abcdef0123456789abcdef01234567"
GOOD_ROW="riscv64-flutter-engine | linux/scripts/05-frameworks/flutter/riscv64-engine-DEPS | ${COMMIT} | commit+tag | fixture"

# deps_with <git-expr> <cipd-version-expr>: a snapshot with one git and one CIPD dependency.
deps_with() {
  printf '%s\n' "vars = {" "  'rev': '${SHA}'," "}" "deps = {" "  'src/a': $1," \
    "  'src/b': {'packages': [{'package': 'flutter/x', 'version': $2}], 'dep_type': 'cipd'}," "}"
}

# cipd_with <package> <version>: a snapshot whose one CIPD dependency is <package> at <version>.
cipd_with() {
  printf '%s\n' "vars = {" "  'rev': '${SHA}'," "}" "deps = {" "  'src/a': 'https://h.example/a.git@' + Var('rev')," \
    "  'src/b': {'packages': [{'package': '$1', 'version': '$2'}], 'dep_type': 'cipd'}," "}"
}

# make_root <deps> <allow-text> <versions-commit> [digest-allow-text]: a checkout the gate reads; the digest file exists only when a 4th argument is given.
make_root() {
  local d
  d="$(t_mktemp -d)"
  mkdir -p "${d}/linux/scripts/05-frameworks/flutter" "${d}/linux/scripts/01-core"
  printf '%s\n' "$1" > "${d}/linux/scripts/05-frameworks/flutter/riscv64-engine-DEPS"
  printf '%s\n' "$2" > "${d}/linux/scripts/engine-deps.allow"
  printf 'FLUTTER_RISCV64_MAIN_COMMIT=%s\n' "$3" > "${d}/linux/scripts/01-core/versions.env"
  if [ "$#" -ge 4 ]; then printf '%s\n' "$4" > "${d}/linux/scripts/engine-cipd-digest.allow"; fi
  printf '%s\n' "${d}"
}

# expect_fail <case> <needle> <deps> <allow-text> [versions-commit] [digest-allow-text]: the gate exits 1 and names the problem.
expect_fail() {
  local root out rc=0
  t_case "$1"
  root="$(make_root "$3" "$4" "${5:-${COMMIT}}" "${6:-}")"
  out="$(python3 "${GATE}" --root "${root}" 2>&1)" || rc=$?
  t_assert_eq 1 "${rc}" "$1: exits 1"
  t_assert_contains "${out}" "$2" "$1: names the problem"
}

t_case "a pinned snapshot passes and reports what it counted"
GOOD_ROOT="$(make_root "$(deps_with "'https://h.example/a.git@' + Var('rev')" "'version:1.2'")" "${GOOD_ROW}" "${COMMIT}")"
t_assert_rc 0 python3 "${GATE}" --root "${GOOD_ROOT}"
t_assert_contains "$(python3 "${GATE}" --root "${GOOD_ROOT}" 2>&1)" \
  "OK: riscv64 engine DEPS at d2ed487e5b15: 1 git dependencies pinned by commit, 1 CIPD packages pinned by tag" \
  "the OK line names the commit and both counts"

expect_fail "a git dependency pinned to a branch fails" "is not pinned by a 40-hex commit" \
  "$(deps_with "'https://h.example/a.git@main'" "'version:1.2'")" "${GOOD_ROW}"
expect_fail "a CIPD version with no key fails" "a bare version or ref (no key:), not a tag" \
  "$(deps_with "'https://h.example/a.git@' + Var('rev')" "'latest'")" "${GOOD_ROW}"
expect_fail "a bare esbuild-style version fails" "a bare version or ref (no key:), not a tag" \
  "$(deps_with "'https://h.example/a.git@' + Var('rev')" "'0.19.5'")" "${GOOD_ROW}"
expect_fail "a digest-shaped CIPD version fails" "a digest-shaped ID, not a tag" \
  "$(deps_with "'https://h.example/a.git@' + Var('rev')" "'Vk7WiSKwQdBHbCrZ9PtRl3po2WpRFQZSag9M6-sxF_0C'")" "${GOOD_ROW}"
expect_fail "a snapshot that names no dependency fails" "would assert nothing" \
  "$(printf '%s\n' "vars = {}" "deps = {}")" "${GOOD_ROW}"
expect_fail "an unknown dep_type fails" "unknown dep_type or shape" \
  "$(printf '%s\n' "deps = {" "  'src/c': {'dep_type': 'gcs', 'objects': []}," "}")" "${GOOD_ROW}"
expect_fail "a duplicate key fails" "is not a unique string" \
  "$(printf '%s\n' "deps = {" "  'src/a': 'https://h.example/a.git@${SHA}'," "  'src/a': 'https://h.example/b.git@${SHA}'," "}")" "${GOOD_ROW}"
expect_fail "a call other than Var fails with its line" "Call is not a literal, '+' or Var()" \
  "$(printf '%s\n' "deps = {" "  'src/a': 'https://h.example/a.git@' + str(1)," "}")" "${GOOD_ROW}"
expect_fail "a Var with no definition fails" "Var('nope') is not in vars" \
  "$(deps_with "'https://h.example/a.git@' + Var('nope')" "'version:1.2'")" "${GOOD_ROW}"
expect_fail "a Var loop fails" "loops" \
  "$(printf '%s\n' "vars = {" "  'a': Var('b')," "  'b': Var('a')," "}" "deps = {" "  'src/a': 'https://h.example/a.git@' + Var('a')," "}")" "${GOOD_ROW}"
expect_fail "an empty allow file fails" "expected one exception row, found 0" \
  "$(deps_with "'https://h.example/a.git@' + Var('rev')" "'version:1.2'")" ""
expect_fail "two exception rows fail" "expected one exception row, found 2" \
  "$(deps_with "'https://h.example/a.git@' + Var('rev')" "'version:1.2'")" "${GOOD_ROW}"$'\n'"${GOOD_ROW}"
expect_fail "a row under another name fails" "row name is 'other'" \
  "$(deps_with "'https://h.example/a.git@' + Var('rev')" "'version:1.2'")" "${GOOD_ROW/riscv64-flutter-engine/other}"
expect_fail "a row whose rule is not commit+tag fails" "row rule is 'commit'" \
  "$(deps_with "'https://h.example/a.git@' + Var('rev')" "'version:1.2'")" "${GOOD_ROW/commit+tag/commit}"
expect_fail "a row without a reason fails" "row has no reason" \
  "$(deps_with "'https://h.example/a.git@' + Var('rev')" "'version:1.2'")" \
  "riscv64-flutter-engine | linux/scripts/05-frameworks/flutter/riscv64-engine-DEPS | ${COMMIT} | commit+tag |"
expect_fail "a row commit that is not 40-hex fails" "is not a 40-hex commit" \
  "$(deps_with "'https://h.example/a.git@' + Var('rev')" "'version:1.2'")" "${GOOD_ROW/${COMMIT}/XYZ}"
expect_fail "a row commit that drifted from versions.env fails" "drifted from" \
  "$(deps_with "'https://h.example/a.git@' + Var('rev')" "'version:1.2'")" "${GOOD_ROW}" \
  "1111111111111111111111111111111111111111"
expect_fail "a row naming a missing snapshot fails" "is missing" \
  "$(deps_with "'https://h.example/a.git@' + Var('rev')" "'version:1.2'")" "${GOOD_ROW/riscv64-engine-DEPS/nope}"

RECLIENT="flutter_internal/rbe/reclient_cfgs"
DIG="Vk7WiSKwQdBHbCrZ9PtRl3po2WpRFQZSag9M6-sxF_0C"
OTHER="ZSzNVewpYqPN3lhIVHVFrJEJ41t27c5IlAAO1hC9MXEC"
DIGEST_ROW="${RECLIENT} | ${DIG} | fixture"

t_case "a digest listed for its own package passes and is reported"
DIG_ROOT="$(make_root "$(cipd_with "${RECLIENT}" "${DIG}")" "${GOOD_ROW}" "${COMMIT}" "${DIGEST_ROW}")"
t_assert_rc 0 python3 "${GATE}" --root "${DIG_ROOT}"
t_assert_contains "$(python3 "${GATE}" --root "${DIG_ROOT}" 2>&1)" "1 CIPD packages pinned by a digest" \
  "the OK line counts the listed digest"

expect_fail "a digest with no listing fails" "a digest-shaped ID, not a tag" \
  "$(cipd_with "${RECLIENT}" "${DIG}")" "${GOOD_ROW}" "${COMMIT}" ""
expect_fail "a listing for another package does not cover a digest" "a digest-shaped ID, not a tag" \
  "$(cipd_with "${RECLIENT}" "${DIG}")" "${GOOD_ROW}" "${COMMIT}" "flutter/x | ${DIG} | fixture"
expect_fail "a listed package at another digest fails" "does not pin it by that digest" \
  "$(cipd_with "${RECLIENT}" "${OTHER}")" "${GOOD_ROW}" "${COMMIT}" "${DIGEST_ROW}"
expect_fail "a listing the DEPS no longer pins is stale" "does not pin it by that digest" \
  "$(cipd_with "flutter/x" "version:1.2")" "${GOOD_ROW}" "${COMMIT}" "${DIGEST_ROW}"
expect_fail "a row whose digest is not a digest fails" "needs a CIPD package name and an instance digest" \
  "$(cipd_with "${RECLIENT}" "${DIG}")" "${GOOD_ROW}" "${COMMIT}" "${RECLIENT} | not-a-digest | fixture"
expect_fail "a row with no reason fails" "a row is 'package | instance digest | reason'" \
  "$(cipd_with "${RECLIENT}" "${DIG}")" "${GOOD_ROW}" "${COMMIT}" "${RECLIENT} | ${DIG} |"
expect_fail "a package listed twice fails" "is listed twice" \
  "$(cipd_with "${RECLIENT}" "${DIG}")" "${GOOD_ROW}" "${COMMIT}" "${DIGEST_ROW}"$'\n'"${DIGEST_ROW}"

t_summary
