#!/usr/bin/env bash
# A --no-push chain hands the runtime lane its own android digest; no registry fallback. docs/linux-cross-builds.md#the-wrappers-wheelhouse-two-deliveries
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/runtime-wheels-fixtures.sh"
SCRIPTS="${TESTS_DIR}/.."
CORE="${SCRIPTS}/01-core"
unset CROSS_NO_PUSH ARTIFACT_CONTEXT_ROOT ARTIFACT_CONTEXT_MODE CROSS_CONTEXT_WORKDIR IMAGE_REPO IMAGE_REGISTRY_PREFIX \
  RUNTIME_ANDROID_PIN_amd64 RUNTIME_ANDROID_PIN_arm64 PUSH_IMAGES PUSH_INTERMEDIATE_IMAGES NERDCTL_BIN

_D1="sha256:$(printf '1%.0s' $(seq 64))"
_D3="sha256:$(printf '3%.0s' $(seq 64))"
_PUB="sha256:$(printf '8%.0s' $(seq 64))"

_FNS="$(t_fn_src "${CORE}/cross-stage-build.sh" cross_no_push_android_pins)" || exit 1
for _fn in runtime_android_pin runtime_android_pin_in_layout _runtime_package_artifact_context runtime_build_package_image \
           _runtime_build_wrapper append_runtime_image_output; do
  _FNS+=$'\n'"$(t_fn_src "${CORE}/runtime-build-fns.sh" "${_fn}")" || exit 1
done
for _fn in oci_layout_digests runtime_use_local_artifact_context runtime_artifact_context_dir runtime_artifact_context_ref \
           runtime_pushes_wrapper_images runtime_pushes_intermediate_images; do
  _FNS+=$'\n'"$(t_fn_src "${CORE}/context-management.sh" "${_fn}")" || exit 1
done
_FNS+=$'\n'"$(t_fn_src "${CORE}/tag-naming.sh" runtime_android_pin_varname)" || exit 1
_FNS+=$'\n'"$(t_fn_src "${CORE}/build-helpers.sh" arch_list_to_words)" || exit 1
_FNS+=$'\n'"$(t_fn_src "${CORE}/ancestry.sh" ancestry_label_args)" || exit 1
_FNS+=$'\n'"$(t_fn_src "${SCRIPTS}/build-cross-chain.sh" run_runtime_stage)" || exit 1

# The registry would name _PUB, an older chain's android: any lookup is recorded and fails the suite's assertions.
_STUBS="${RW_LANE_STUBS}"$'\n''ANCESTRY_PARENT_DIGEST_KEY=org.kataglyphis.parent-digest ANCESTRY_PARENT_STAGE_KEY=org.kataglyphis.parent-stage ANCESTRY_RUN_ID_KEY=org.kataglyphis.run-id
cross_android_tag_prefix() { printf "repo:cross-android"; }
runtime_artifact_image_ref() { printf "repo:cross-android-%s" "$1"; }
runtime_package_tag() { printf "repo:latest-package-%s" "$1"; }
runtime_wrapper_tag() { printf "repo:latest-%s" "$1"; }
append_package_build_args() { local -n _p=$1; _p+=(--build-arg "ARTIFACT_IMAGE=$4"); }
append_wrapper_build_args() { :; }
append_fresh_run_args_when() { :; }
_runtime_resolve_parent_context() { printf -v "$3" "%s" "runtime_$1"; }
_runtime_finish_stage() { :; }
run_nerdctl_build() { shift; { printf "BUILD-BEGIN\n"; printf "%s\n" "$@"; printf "BUILD-END\n"; } >> "${BLOG}"; }
cross_stage_ensure_parent_available() { :; }
cross_stage_assemble_runtime_helper_args() { local -n _h=$1; _h=(--image x); }
_chain_runtime_lane_disk_gate() { :; }
_chain_disk_watch_start() { :; }
_chain_disk_watch_stop() { :; }
_chain_addon_images() { :; }
_chain_status_emit() { printf "STATUS %s %s\n" "$1" "$2" >> "${BLOG}"; }
run() { env | grep -E "^(RUNTIME_ANDROID_PIN_|ARTIFACT_CONTEXT_)" | sort | sed "s/^/LANE-ENV /" >> "${BLOG}"; }
nerdctl() { printf "NERDCTL %s\n" "$*" >> "${BLOG}"; }'

_W="$(mktemp -d)"
export BLOG="${_W}/blog" PUBLISHED="repo@${_PUB}" TARGET_ARCHES="amd64,arm64" FINAL_IMAGE=x REPO_ROOT="${_W}" NERDCTL_BIN=nerdctl \
  PACKAGE_DOCKERFILE_PATH=linux/Dockerfile.package

_run() { bash -c "set -uo pipefail"$'\n'"${_STUBS}"$'\n'"${_FNS}"$'\n'"$1" 2>&1; }
_layout() {  # <arch> <index.json>: the layout cross_stage_context_dir writes for this run's android
  mkdir -p "${_W}/flow/android-$1"; : > "${_W}/flow/android-$1/oci-layout"; printf '%s' "$2" > "${_W}/flow/android-$1/index.json"
}
_one() { printf '{"schemaVersion":2,"manifests":[{"mediaType":"x","digest":"%s","size":1}]}' "$1"; }
_fresh() { rm -rf "${_W}/flow"; : > "${BLOG}"; }
_blog() { cat "${BLOG}"; }
_STAGE='run_runtime_stage; echo "STAGE-RC=$?"'

t_case "0bdd398: a --no-push chain hands the runtime lane this run's android digest, never the published one"
_fresh; _layout amd64 "$(_one "${_D1}")"; _layout arm64 "$(_one "${_D3}")"
_out="$(CROSS_NO_PUSH=1 CROSS_CONTEXT_WORKDIR="${_W}/flow" IMAGE_REPO=repo _run "${_STAGE}")"
t_assert_contains "${_out}" "STAGE-RC=0"
t_assert_contains "$(_blog)" "LANE-ENV RUNTIME_ANDROID_PIN_amd64=repo@${_D1}" "amd64's pin is its layout's digest"
t_assert_contains "$(_blog)" "LANE-ENV RUNTIME_ANDROID_PIN_arm64=repo@${_D3}" "each arch gets its own layout's digest"
t_assert_contains "$(_blog)" "LANE-ENV ARTIFACT_CONTEXT_ROOT=${_W}/flow/android" "beside the layout the package reads"
t_assert_eq "" "$(grep -E "^REGISTRY|${_PUB}" "${BLOG}" || true)" "the registry is never asked"
_fresh; _layout amd64 "$(_one "${_D1}")"; _layout arm64 "$(_one "${_D3}")"
_out="$(CROSS_NO_PUSH=1 CROSS_CONTEXT_WORKDIR="${_W}/flow" RUNTIME_ANDROID_PIN_amd64="repo@${_PUB}" _run "${_STAGE}")"
t_assert_contains "$(_blog)" "LANE-ENV RUNTIME_ANDROID_PIN_amd64=repo@${_D1}" "an inherited published pin is replaced by this run's"

t_case "the runtime lane: package parent, wrapper parent and the core all name this run's android"
_LANE='runtime_build_package_image amd64 || echo "PKG-RC=$?"
w_tag="" w_parent="" w_args=(); _runtime_build_wrapper amd64 w_tag w_parent w_args || echo "WRAP-RC=$?"'
_fresh; _layout amd64 "$(_one "${_D1}")"
_out="$(ARTIFACT_CONTEXT_ROOT="${_W}/flow/android" RUNTIME_ANDROID_PIN_amd64="repo@${_D1}" IMAGE_REPO=repo CROSS_RUN_ID=r1 _run "${_LANE}")"
t_assert_eq "" "$(printf '%s\n' "${_out}" | grep -E 'PKG-RC|WRAP-RC' || true)" "both build"
t_assert_contains "$(_blog)" "runtime_artifact=oci-layout://${_W}/flow/android-amd64" "the package copies from this run's layout"
t_assert_eq 2 "$(grep -c -x -F "org.kataglyphis.parent-digest=repo@${_D1}" "${BLOG}")" "package and wrapper record the layout's digest as their parent"
t_assert_eq "" "$(grep -E "^REGISTRY|${_PUB}" "${BLOG}" || true)" "and nothing names the published android"

t_case "a --no-push lane without its own android identity fails loudly"
_fresh; _layout amd64 "$(_one "${_D1}")"
_out="$(CROSS_NO_PUSH=1 CROSS_CONTEXT_WORKDIR="${_W}/flow" _run "${_STAGE}")"
t_assert_contains "${_out}" "arm64: the android layout ${_W}/flow/android-arm64 names no manifest, not one" "a missing arch layout is named"
t_assert_contains "${_out}" "STAGE-RC=1" "the runtime stage fails"
t_assert_contains "$(_blog)" "STATUS runtime failed" "and says so in the chain status"
t_assert_eq "" "$(grep -E '^(LANE-ENV|REGISTRY)' "${BLOG}" || true)" "before the lane starts, without a registry lookup"
_fresh; _layout amd64 '{"manifests":[{"digest":"'"${_D1}"'"},{"digest":"'"${_D3}"'"}]}'; _layout arm64 "$(_one "${_D3}")"
_out="$(CROSS_NO_PUSH=1 CROSS_CONTEXT_WORKDIR="${_W}/flow" _run "${_STAGE}")"
t_assert_contains "${_out}" "names ${_D1}" "a layout with two manifests names no one android"
t_assert_contains "${_out}" "STAGE-RC=1"
_fresh
_out="$(CROSS_NO_PUSH=1 _run "${_STAGE}")"
t_assert_contains "${_out}" "--no-push without this run's android layout" "no handoff workdir is refused, not read from the registry"
t_assert_contains "${_out}" "STAGE-RC=1"
for _pin in "" "repo:cross-android-amd64" "repo@${_PUB}"; do
  _fresh; _layout amd64 "$(_one "${_D1}")"
  _out="$(ARTIFACT_CONTEXT_ROOT="${_W}/flow/android" RUNTIME_ANDROID_PIN_amd64="${_pin}" IMAGE_REPO=repo _run "${_LANE}")"
  t_assert_contains "${_out}" "PKG-RC=1" "the lane refuses pin '${_pin}' under ARTIFACT_CONTEXT_ROOT"
  t_assert_eq "" "$(grep -E '^(REGISTRY|BUILD-BEGIN)' "${BLOG}" || true)" "pin '${_pin}': no registry lookup and no build"
done

for _pin in "" "repo:cross-android-amd64"; do
  _out="$(ARTIFACT_CONTEXT_ROOT="${_W}/flow/android" ARTIFACT_CONTEXT_MODE=dir RUNTIME_ANDROID_PIN_amd64="${_pin}" \
    IMAGE_REPO=repo _run 'runtime_android_pin amd64; echo " RC=$?"')"
  t_assert_contains "${_out}" "needs the digest of the android image this run built" "a directory artifact still needs a digest pin, not '${_pin}'"
  t_assert_contains "${_out}" " RC=1"
done

t_case "a pushing chain is unchanged"
_fresh
_out="$(_run 'cross_no_push_android_pins; echo "RC=$? PIN=${RUNTIME_ANDROID_PIN_amd64:-}"')"
t_assert_contains "${_out}" "RC=0 PIN=" "no --no-push: nothing is exported"
_out="$(IMAGE_REPO=repo _run 'runtime_android_pin amd64')"
t_assert_eq "repo@${_PUB}" "${_out}" "without a pin the lane still resolves the published android"
_out="$(RUNTIME_ANDROID_PIN_amd64="repo@${_D3}" _run 'runtime_android_pin amd64')"
t_assert_eq "repo@${_D3}" "${_out}" "and a threaded pin still wins"

rm -rf "${_W}"
t_summary
