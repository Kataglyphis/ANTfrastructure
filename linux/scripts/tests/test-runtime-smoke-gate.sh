#!/usr/bin/env bash
# _runtime_run_package_smoke: the `--target wrapper-smoke` gate on the package the wrapper builds on; the argument code is real, the engine is not.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SCRIPTS="${TESTS_DIR}/.."
DF="${SCRIPTS}/../Dockerfile.package"

# An inherited variant, push mode or knob would change every tag and context below.
unset CROSS_VARIANT ENABLE_NVIDIA ENABLE_AMD ENABLE_DEEPSTREAM ENABLE_TENSORRT WRAPPER_SMOKE_GATE ARTIFACT_CONTEXT_ROOT \
  PUSH_IMAGES PUSH_INTERMEDIATE_IMAGES RUNTIME_USE_LOCAL_CONTEXT_CHAIN DRY_RUN USE_FAST_UBUNTU_MIRROR
source "${SCRIPTS}/01-core/artifact-common.sh"
# The full table forks twice per pin, seconds a call.
_VERSION_BUILD_ARG_VARS=(GCC_VERSION LLVM_RELEASE)
log()  { :; }
warn() { :; }
PACKAGE_DOCKERFILE_PATH=linux/Dockerfile.package NERDCTL_BIN=stand-in-engine
# The android names are in the lane's environment too, so a gate that uses them again would show it.
export KATAGLYPHIS_ASSET_MIRROR=off RUNTIME_IMAGE_PREFIX=repo:runtime ARTIFACT_IMAGE_PREFIX=repo:cross-android RUNTIME_ANDROID_PIN_arm64=repo@sha256:android
RUNTIME_CONTEXT_WORKDIR="$(t_mktemp -d)" || exit 1

# _gate: one gate run; GATE_RC is its status, BUILDS how often the engine started, GATE_CMD the build command. ENGINE_RC fails the engine.
BUILDS=0 GATE_RC=0 GATE_CMD=()
run_nerdctl_build() { BUILDS=$((BUILDS + 1)); GATE_CMD=("$@"); return "${ENGINE_RC:-0}"; }
_gate() { BUILDS=0 GATE_RC=0 GATE_CMD=(); _runtime_run_package_smoke arm64 || GATE_RC=$?; }
# _values <flag>: what the build command passes with that flag, one per line.
_values() {
  local i
  for i in "${!GATE_CMD[@]}"; do [ "${GATE_CMD[i]}" != "$1" ] || printf '%s\n' "${GATE_CMD[i + 1]}"; done
}
_build_arg() { _values --build-arg | sed -n "s/^$1=//p"; }
# <wrapper tag>|<package it builds on>|<its context>: a dry run stops the wrapper before its own build.
_wrapper_reads() {
  local tag="" parent=""
  local -a args=()
  DRY_RUN=1 _runtime_build_wrapper arm64 tag parent args >/dev/null
  printf '%s|%s|%s' "${tag}" "${parent}" "$(printf '%s\n' "${args[@]}" | grep '^runtime_')"
}
_gate_reads() { printf 'repo:runtime-arm64|%s|%s' "$(_build_arg SMOKE_BASE)" "$(_values --build-context)"; }

t_case "a dry run and WRAPPER_SMOKE_GATE=0 pass without a build"
DRY_RUN=1 _gate
t_assert_eq "0 0" "${GATE_RC} ${BUILDS}" "dry run"
WRAPPER_SMOKE_GATE=0
_gate
t_assert_eq "0 0" "${GATE_RC} ${BUILDS}" "WRAPPER_SMOKE_GATE=0"
unset WRAPPER_SMOKE_GATE

t_case "by default the gate builds the wrapper-smoke target of the package's Dockerfile, for its arch"
_gate
t_assert_eq "0 1" "${GATE_RC} ${BUILDS}"
t_assert_eq "stand-in-engine" "${GATE_CMD[0]}"
t_assert_eq "wrapper-smoke" "$(_values --target)"
t_assert_eq "linux/Dockerfile.package" "$(_values -f)"
t_assert_eq "linux/arm64" "$(_values --platform)"
t_assert_eq "arm64" "$(_build_arg TARGET_ARCH)" "smoke-cross-all-arches.sh reads it, and its ARG has no default"

t_case "it smokes the exported package layout the wrapper build reads, and nothing else"
t_assert_eq "runtime_package" "$(_build_arg SMOKE_BASE)"
t_assert_eq "runtime_package=oci-layout://${RUNTIME_CONTEXT_WORKDIR}/package-arm64" "$(_values --build-context)" \
  "one context: nerdctl gives two OCI layouts the same key"
t_assert_eq "$(_wrapper_reads)" "$(_gate_reads)" "gate and wrapper must read the same package"

t_case "with --push-all it smokes the pushed package tag, as the wrapper builds on it"
export PUSH_IMAGES=1 PUSH_INTERMEDIATE_IMAGES=1
_gate
t_assert_eq "0 1" "${GATE_RC} ${BUILDS}"
t_assert_eq "repo:runtime-package-arm64" "$(_build_arg SMOKE_BASE)"
t_assert_eq "" "$(_values --build-context)"
t_assert_eq "$(_wrapper_reads)" "$(_gate_reads)" "gate and wrapper must read the same package"

t_case "a package that does not resolve fails the gate before the engine starts"
RUNTIME_IMAGE_PREFIX="" _gate 2>/dev/null
t_assert_eq "1 0" "${GATE_RC} ${BUILDS}" "the default would smoke a package built from scratch"
unset PUSH_IMAGES PUSH_INTERMEDIATE_IMAGES

t_case "neither base nor android reaches the gate, in a --no-push chain either"
for _root in "" "${RUNTIME_CONTEXT_WORKDIR}/android"; do
  ARTIFACT_CONTEXT_ROOT="${_root}" _gate
  t_assert_eq "0 1" "${GATE_RC} ${BUILDS}"
  t_assert_eq "runtime_package" "$(_values --build-context | cut -d= -f1)" "contexts with ARTIFACT_CONTEXT_ROOT='${_root}'"
  t_assert_eq 0 "$(_values --build-arg | grep -cE '^(BASE_IMAGE|ARTIFACT_IMAGE|PACKAGE_BASE_STAGE|FLUTTER_ENGINE_FROM)=|android' || true)" \
    "a second build of the package would be graded, not the one that ships"
done

t_case "the gate's result is an image without a name, so nothing is loaded or kept"
t_assert_eq "type=image" "$(_values --output)"
t_assert_eq "" "$(_values -t)$(_values --tag)"

t_case "a red smoke fails the gate"
ENGINE_RC=1 _gate
t_assert_eq "1 1" "${GATE_RC} ${BUILDS}"

t_case "Dockerfile.package's smoke stage starts from SMOKE_BASE, whose default is the package stage"
t_assert_eq "1" "$(sed -n '1,/^FROM /p' "${DF}" | grep -cx 'ARG SMOKE_BASE=package')" "a global ARG, or FROM reads it as empty"
t_assert_eq 'FROM ${SMOKE_BASE} AS wrapper-smoke' "$(grep -E '^FROM .* AS wrapper-smoke$' "${DF}")"
t_assert_grep "${DF}" '^FROM .* AS package$'

t_summary
