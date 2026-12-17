#!/usr/bin/env bash
# CON328 on fixture trees: the runtime smoke refuses a shared llguidance in GenAI's install. Not covered: the shipped install, which needs a chain build.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: linux/scripts/06-packaging/*.py linux/scripts/06-packaging/*.sh
t_private_tmpdir
SMOKE="${TESTS_DIR}/../06-packaging/smoke-runtime-image.sh"
WORK="$(mktemp -d)"
SANDBOX="$(t_rt_sandbox)"
trap 'rm -rf "${WORK}" "${SANDBOX}"' EXIT
GENAI="${WORK}/usr/local/lib/onnxruntime-genai"

# <file>...: a GenAI install holding its library and each file given, relative to the install.
_install() {
  local f
  rm -rf "${GENAI}" && mkdir -p "${GENAI}/lib"
  printf 'genai\n' > "${GENAI}/lib/libonnxruntime-genai.so"
  for f in "$@"; do printf 'elf\n' > "${GENAI}/${f}"; done
}

# _rt_run's arguments are bash -lc <program> <name> <roots...>; this runs the program on the host instead.
RUN_HERE='local program="$3"; shift 4; bash -c "${program}" llguidance-absent "$@"'
# <root> [_rt_run body]: check_genai_llguidance_absent with its probe run on this host over <root>.
_check() {
  local root="$1" body="${2:-${RUN_HERE}}"
  bash -c "source '${SANDBOX}/rt.sh' >/dev/null 2>&1
_GENAI_INSTALL_ROOT='${root}'
_rt_run() { ${body}; }
check_genai_llguidance_absent img arm64
echo \"FAILURES=\${FAILURES}\"" 2>&1
}

t_case "check: an install with no shared llguidance passes"
_install
_out="$(_check "${GENAI}")"
t_assert_contains "${_out}" "PASS GenAI install ships no shared llguidance (arm64)"
t_assert_contains "${_out}" "FAILURES=0"

t_case "check: a shared libllguidance in the install fails and names it"
_install lib/libllguidance.so
_out="$(_check "${GENAI}")"
t_assert_contains "${_out}" "FAIL GenAI install ships an unused llguidance shared library (arm64): ${GENAI}/lib/libllguidance.so"
t_assert_contains "${_out}" "FAILURES=1"

t_case "check: an image without a GenAI install is a SKIP, not a failure"
_out="$(_check "${WORK}/absent")"
t_assert_contains "${_out}" "SKIP: no GenAI install in this image (arm64)"
t_assert_contains "${_out}" "FAILURES=0"

t_case "check: a probe that never reports DONE fails"
_out="$(_check "${GENAI}" ':')"
t_assert_contains "${_out}" "FAIL llguidance probe printed no DONE line (arm64)"
t_assert_contains "${_out}" "FAILURES=1"

t_case "check: main() runs the check after the run-path check, and the function is defined"
t_assert_contains "$(sed -n '/^main()/,/^}/p' "${SMOKE}")" 'check_genai_llguidance_absent "${image_tag}" "${target_arch}"'
t_assert_contains "$(t_rt_call "${SANDBOX}" 'declare -F check_genai_llguidance_absent')" 'check_genai_llguidance_absent'

t_summary
