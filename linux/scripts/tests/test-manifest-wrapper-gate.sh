#!/usr/bin/env bash
# The decision, not the registry: collaborators stubbed; see docs/cross-build-verification.md#the-wrapper-generation-gate-_manifest_wrapper_gate
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SUBJECT="${TESTS_DIR}/../build-runtime-manifest.sh"

_fn=""
for fn in _manifest_collect_wrapper_runs _manifest_warn_generation_mismatch _manifest_wrapper_gate; do
  definition="$(t_fn_src "${SUBJECT}" "${fn}")" || exit 1
  _fn+="${definition}"$'\n'
done

# _gate: env RIDS (one run-id per arch, empty = unstamped) and COHERENT/ANDROID_STALE/TAG_FAILS as 0|1.
_gate() {
  (
    set +e
    RIDS="${RIDS:-r1,r1,r1}"
    TARGET_ARCHES="${TARGET_ARCHES:-amd64,arm64,riscv64}"
    BUILD_IMAGES="${BUILD_IMAGES:-1}"
    FORCE_MANIFEST="${FORCE_MANIFEST:-0}"
    IMAGE_NAME="${IMAGE_NAME:-img:latest}"
    eval "${_fn}"
    arch_list_to_words() { printf '%s' "${1//,/ }"; }
    runtime_wrapper_tag() { [ "${TAG_FAILS:-0}" = "1" ] && return 1; printf 'img:runtime-%s' "$1"; }
    # Stateless: the caller reads it in a command substitution, which would discard a counter.
    ancestry_recorded_run_id() {
      local a="${1##*-}" i=1 x
      for x in ${TARGET_ARCHES//,/ }; do
        [ "${x}" = "${a}" ] && printf '%s' "$(printf '%s' "${RIDS}" | cut -d, -f"${i}")"
        i=$((i + 1))
      done
    }
    ancestry_run_ids_coherent() { return "${COHERENT:-0}"; }
    runtime_ancestry_assert_wrappers() { return "${ANDROID_STALE:-0}"; }
    warn() { printf 'WARN %s\n' "$*"; }
    log()  { printf 'LOG %s\n' "$*"; }
    _manifest_wrapper_gate
    printf 'RC=%s\n' "$?"
  )
}
# Every call sits in a command substitution, so an assignment prefix cannot leak into the next case.

t_case "one generation across all three arches passes"
out="$(_gate)"
t_assert_contains "${out}" "RC=0"
t_assert_contains "${out}" "generation check: OK"

t_case "tags that span generations REFUSE, on the build path too"
out="$(COHERENT=1 _gate)"
t_assert_contains "${out}" "RC=1"
t_assert_contains "${out}" "would MIX releases"
t_assert_contains "$(COHERENT=1 BUILD_IMAGES=0 _gate)" "RC=1"

t_case "a missing run-id WARNS on the build path and REFUSES on the repair path"
out="$(RIDS="r1,,r1" _gate)"
t_assert_contains "${out}" "RC=0"
t_assert_contains "${out}" "1/3 wrapper tag(s) carry no run-id provenance"
out="$(RIDS="r1,,r1" BUILD_IMAGES=0 _gate)"
t_assert_contains "${out}" "RC=1"
t_assert_contains "${out}" "CANNOT be ruled out"

t_case "a wrapper older than the android artifact is advisory on a build, fatal on a repair"
t_assert_contains "$(ANDROID_STALE=1 _gate)" "RC=0"
out="$(ANDROID_STALE=1 BUILD_IMAGES=0 _gate)"
t_assert_contains "${out}" "RC=1"
t_assert_contains "${out}" "predates the current android artifact"

t_case "--force assembles anyway, and says so"
out="$(COHERENT=1 FORCE_MANIFEST=1 _gate)"
t_assert_contains "${out}" "RC=0"
t_assert_contains "${out}" "--force set"

t_case "a repo with no wrapper tag scheme opts out instead of refusing"
t_assert_contains "$(TAG_FAILS=1 _gate)" "RC=0"

# Build-only phases sit behind one test; one leaking out would rebuild what --manifest-only only publishes.
_MANIFEST_SH="${TESTS_DIR}/../build-runtime-manifest.sh"
_main_src="$(t_fn_src "${_MANIFEST_SH}" main)" || exit 1
_build_src="$(t_fn_src "${_MANIFEST_SH}" _manifest_build_and_smoke)" || exit 1

t_case "main() asks the build-only question exactly ONCE"
t_assert_eq "1" "$(printf '%s\n' "${_main_src}" | grep -c -e 'BUILD_IMAGES.*-eq 1' || true)" \
  "three copies of one test is how a phase ends up on the wrong side of it"
t_assert_contains "${_main_src}" "_manifest_build_and_smoke" "and it guards the extracted region"

t_case "every build-only phase is INSIDE that region, not in main()"
for _phase in ensure_foreign_binfmt run_parallel_arch_loop smoke-runtime-image.sh smoke-web-engines.sh; do
  t_assert_contains "${_build_src}" "${_phase}" "${_phase} belongs to the build-only half"
  t_assert_eq "0" "$(printf '%s\n' "${_main_src}" | grep -c -e "${_phase}" || true)" \
    "${_phase} in main() would run on --manifest-only, which exists NOT to build"
done

t_case "publishing stays outside it: --manifest-only must still create the index"
t_assert_contains "${_main_src}" "create_manifest" "the whole point of --manifest-only"
t_assert_eq "0" "$(printf '%s\n' "${_build_src}" | grep -c -e 'create_manifest' || true)"

t_summary
