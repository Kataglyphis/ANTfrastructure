#!/usr/bin/env bash
# The ORT home build-genai-android.sh stages for GenAI's Android cmake; not covered: a real build.py run.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
GA="${TESTS_DIR}/../03-media/build/onnxruntime/android/build-genai-android.sh"

_WORK="$(mktemp -d)"
trap 'rm -rf "${_WORK}"' EXIT

ORT_SRC="${_WORK}/ort-src"
mkdir -p "${ORT_SRC}/include/onnxruntime/core/session" "${_WORK}/install/lib"
for h in onnxruntime_c_api.h onnxruntime_cxx_api.h onnxruntime_cxx_inline.h onnxruntime_float16.h; do
  printf '%s\n' "${h}" > "${ORT_SRC}/include/onnxruntime/core/session/${h}"
done
printf 'so\n' > "${_WORK}/install/lib/libonnxruntime.so"

# _stage <ORT home> <ABI> [<lib>]: the script's staging function, sourced without running the build.
_stage() {
  bash -c 'source "$1" && genai_android_stage_ort "$2" "$3" "$4" "$5"' _ "${GA}" "${ORT_SRC}" "${3:-${_WORK}/install/lib/libonnxruntime.so}" "$1" "$2"
}

for abi in arm64-v8a x86_64; do
  t_case "${abi}: headers/ and jni/${abi}/, the paths GenAI's ortlib.cmake reads under ANDROID"
  home="${_WORK}/home-${abi}"
  t_assert_ok _stage "${home}" "${abi}"
  t_assert_eq ok "$([ -f "${home}/headers/onnxruntime_c_api.h" ] && echo ok)" "ORT_HEADER_DIR holds onnxruntime_c_api.h"
  t_assert_eq ok "$([ -f "${home}/headers/onnxruntime_float16.h" ] && echo ok)" "every session header is staged"
  t_assert_eq ok "$([ -f "${home}/jni/${abi}/libonnxruntime.so" ] && echo ok)" "ORT_LIB_DIR holds libonnxruntime.so"
  t_assert_eq absent "$([ -e "${home}/include" ] || [ -e "${home}/lib" ] || echo absent)" "no desktop include/ or lib/ beside the AAR layout"
done

t_case "a re-run replaces a stale ORT home"
home="${_WORK}/home-stale"
mkdir -p "${home}/lib" && printf 'old\n' > "${home}/lib/libonnxruntime.so"
t_assert_ok _stage "${home}" arm64-v8a
t_assert_eq absent "$([ -e "${home}/lib" ] || echo absent)" "the stale lib/ is gone"

t_case "a missing library or header tree fails loudly"
t_assert_fails _stage "${_WORK}/home-nolib" arm64-v8a "${_WORK}/install/lib/missing.so"
t_assert_contains "$(_stage "${_WORK}/home-nolib2" arm64-v8a "${_WORK}/install/lib/missing.so" 2>&1)" "cannot stage"
ORT_SRC="${_WORK}/no-src"
t_assert_fails _stage "${_WORK}/home-nohdr" arm64-v8a
ORT_SRC="${_WORK}/ort-src"

t_case "the build stages for the ABI it builds and hands that home to build.py"
t_assert_grep "${GA}" '^genai_android_stage_ort "\$\{ORT_SRC\}" "\$\{INSTALL_DIR\}/lib/libonnxruntime\.so" "\$\{ORT_HOME\}" "\$\{ANDROID_ABI\}"$'
t_assert_grep "${GA}" '--ort_home "\$\{ORT_HOME\}"'

t_summary
