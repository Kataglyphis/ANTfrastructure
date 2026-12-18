#!/usr/bin/env bash
# CON307 pass on compiled fixtures: empty run paths go once, RPATH stays, a dirty chain core is refused, GenAI and clean libraries keep their bytes; not covered: a real image, an ld.so load.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/test-harness.sh
source "${TESTS_DIR}/test-harness.sh"
# shellcheck source=linux/scripts/tests/ort-run-path-fixture.sh
source "${TESTS_DIR}/ort-run-path-fixture.sh"
t_private_tmpdir
PASS="${TESTS_DIR}/../06-packaging/normalize-ort-run-paths.sh"
# shellcheck source=linux/scripts/06-packaging/normalize-ort-run-paths.sh
source "${PASS}"
GATE="${TESTS_DIR}/../06-packaging/check-ort-runtime.sh"
TORCH_DOCKERFILE="${TESTS_DIR}/../../Dockerfile.torch"

for _tool in cc readelf patchelf; do t_skip_unless "${_tool}" command -v "${_tool}"; done
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
printf 'int fixture(void) { return 0; }\n' > "${WORK}/fixture.c"
EMPTY='$ORIGIN:/opt/onnxruntime/build_native_cpu/Release/dnnl/install/lib:'
CLEAN='$ORIGIN:/opt/onnxruntime/build_native_cpu/Release/dnnl/install/lib'


# <file>: its run path as readelf prints it, read the way the gate reads it.
_runpath() { LC_ALL=C readelf -dW "$1" | sed -n 's/^.*(\(RUNPATH\|RPATH\)).*: \[\(.*\)\]$/\1 \2/p'; }

# <tree> [old]: an image-shaped tree of ORT's libraries as the media build now leaves them, plugins and GenAI with empty entries; old gives the chain core the pre-fix one.
_tree() {
  local tree="$1" venv="$1/opt/venv/lib/python3.15/site-packages" core='$ORIGIN'
  [ "${2:-}" != old ] || core="${EMPTY}"
  _lib "${tree}/usr/local/lib/onnxruntime-cpu/lib/libonnxruntime.so.1.31.1" "${core}"
  ln -s libonnxruntime.so.1.31.1 "${tree}/usr/local/lib/onnxruntime-cpu/lib/libonnxruntime.so.1"
  _lib "${tree}/usr/local/lib/onnxruntime-cpu/lib/libonnxruntime_providers_dnnl.so" "${core}"
  _lib "${tree}/usr/local/lib/onnxruntime-cpu/lib/libonnxruntime_providers_shared.so" '$ORIGIN'
  _lib "${tree}/usr/local/lib/onnxruntime-genai/lib/libonnxruntime-genai.so" '/usr/local/lib/onnxruntime-cpu/lib:'
  _lib "${tree}/usr/local/lib/onnxruntime-ep-amdgpu/lib/libmigraphx-ep.so" '$ORIGIN:/opt/x:' RPATH
  _lib "${tree}/usr/local/lib/onnxruntime-ep-openvino/lib/libonnxruntime_providers_openvino_plugin.so" '/opt/openvino/runtime/lib/intel64:'
  printf 'INPUT(libonnxruntime.so.1.31.1)\n' > "${tree}/usr/local/lib/onnxruntime-cpu/lib/libscript.so"
  _lib "${venv}/onnxruntime/capi/libonnxruntime.so.1.31.1" "${core}"
  _lib "${venv}/onnxruntime/capi/libonnxruntime_providers_dnnl.so" "${core}"
  _lib "${venv}/onnxruntime/capi/onnxruntime_pybind11_state.so" '$ORIGIN'
  _lib "${venv}/onnxruntime_genai/libonnxruntime-genai.so" '/usr/local/lib/onnxruntime-cpu/lib:'
  printf '%s\n' "${tree}"
}

# <tree>: the pass over the tree's two gate roots, quoted so that the pass itself expands them.
_pass() {
  local tree="$1"
  _with_roots "${tree}" bash "${PASS}" 2>&1
}

# The gate's probe and findings over the roots given, scanned in a subshell so the suite keeps its options.
# shellcheck source=linux/scripts/06-packaging/check-ort-runtime.sh
_gate() { ( source "${GATE}"; ort_run_path_scan <<< "$(bash -c "$(ort_run_path_probe)" ort-run-path "$@")" ); }

t_case "clean: the pass drops every empty entry and keeps the rest in order"
t_assert_eq "${CLEAN}" "$(ort_run_path_clean "${EMPTY}")"
t_assert_eq "/a:/b" "$(ort_run_path_clean ':/a::/b:')"
t_assert_eq "" "$(ort_run_path_clean '::')"
t_assert_eq "" "$(ort_run_path_clean '')"
t_assert_eq '$ORIGIN' "$(ort_run_path_clean '$ORIGIN')"

TREE="$(_tree "${WORK}/image")"
ORT_FILES=(
  "${TREE}/usr/local/lib/onnxruntime-ep-openvino/lib/libonnxruntime_providers_openvino_plugin.so"
  "${TREE}/usr/local/lib/onnxruntime-ep-amdgpu/lib/libmigraphx-ep.so"
)
CORE_FILES=(
  "${TREE}/usr/local/lib/onnxruntime-cpu/lib/libonnxruntime.so.1.31.1"
  "${TREE}/usr/local/lib/onnxruntime-cpu/lib/libonnxruntime_providers_dnnl.so"
  "${TREE}/opt/venv/lib/python3.15/site-packages/onnxruntime/capi/libonnxruntime.so.1.31.1"
  "${TREE}/opt/venv/lib/python3.15/site-packages/onnxruntime/capi/libonnxruntime_providers_dnnl.so"
)
_sums() {
  sha256sum "${ORT_FILES[@]}" "${CORE_FILES[@]}" "${TREE}/usr/local/lib/onnxruntime-cpu/lib/libonnxruntime_providers_shared.so" \
    "${TREE}/usr/local/lib/onnxruntime-genai/lib/libonnxruntime-genai.so" \
    "${TREE}/opt/venv/lib/python3.15/site-packages/onnxruntime/capi/onnxruntime_pybind11_state.so" \
    "${TREE}/opt/venv/lib/python3.15/site-packages/onnxruntime_genai/libonnxruntime-genai.so" \
    "${TREE}/usr/local/lib/onnxruntime-cpu/lib/libscript.so"
}
BEFORE="$(_sums)"

t_case "pass: the plugins' empty entries go once, and the count is the ORT libraries read"
_out="$(_pass "${TREE}")"; _rc=$?
t_assert_eq 0 "${_rc}"
t_assert_contains "${_out}" "ORT run path of libonnxruntime_providers_openvino_plugin.so: '/opt/openvino/runtime/lib/intel64:' -> '/opt/openvino/runtime/lib/intel64'"
t_assert_contains "${_out}" "ORT run paths: 2 of 8 ORT libraries had an empty entry and were rewritten"
t_assert_eq "RUNPATH /opt/openvino/runtime/lib/intel64" "$(_runpath "${ORT_FILES[0]}")"

t_case "pass: a legacy RPATH is rewritten as RPATH, not turned into RUNPATH"
t_assert_eq 'RPATH $ORIGIN:/opt/x' "$(_runpath "${ORT_FILES[1]}")"

t_case "pass: the chain core and its siblings, GenAI, clean and text files keep their bytes"
t_assert_eq "$(printf '%s\n' "${BEFORE}" | grep -v -e openvino_plugin -e migraphx)" \
  "$(_sums | grep -v -e openvino_plugin -e migraphx)"

t_case "pass: a chain core that left the build with an empty entry is refused, not rewritten, since its proof names its bytes"
_old="$(_tree "${WORK}/old" old)"
_core="${_old}/usr/local/lib/onnxruntime-cpu/lib/libonnxruntime.so.1.31.1"
_core_sum="$(sha256sum < "${_core}")"
_out="$(_pass "${_old}")"; _rc=$?
t_assert_eq 1 "${_rc}"
t_assert_contains "${_out}" "ERROR: ${_core} beside the chain core still has an empty run path entry"
t_assert_eq "${_core_sum}" "$(sha256sum < "${_core}")" "the refused core keeps its bytes"
_capi="${_old}/opt/venv/lib/python3.15/site-packages/onnxruntime/capi"
rm -f "${_old}/usr/local/lib/onnxruntime-cpu/lib/"libonnxruntime*
_out="$(_pass "${_old}")"; _rc=$?
t_assert_eq 1 "${_rc}"
t_assert_contains "${_out}" "ERROR: ${_capi}/libonnxruntime.so.1.31.1 beside the chain core"
rm -f "${_capi}/libonnxruntime.so.1.31.1"
_lib "${_capi}/libonnxruntime.so.1.31.1" '$ORIGIN'
_out="$(_pass "${_old}")"; _rc=$?
t_assert_eq 1 "${_rc}"
t_assert_contains "${_out}" "ERROR: ${_capi}/libonnxruntime_providers_dnnl.so beside the chain core" "a clean core still guards its sibling"

t_case "gate: after the pass the gate's own probe finds only the two GenAI copies, not one ORT library"
_findings="$(_with_roots "${TREE}" _gate)"
t_assert_eq 2 "$(printf '%s\n' "${_findings}" | grep -c 'has an empty entry')"
t_assert_eq "" "$(printf '%s\n' "${_findings}" | grep -v genai || true)"

t_case "idempotent: a second pass rewrites nothing and changes no byte"
_before2="$(_sums)"
_out="$(_pass "${TREE}")"; _rc=$?
t_assert_eq 0 "${_rc}"
t_assert_contains "${_out}" "ORT run paths: 0 of 8 ORT libraries had an empty entry and were rewritten"
t_assert_eq "${_before2}" "$(_sums)"

t_case "failure: a patchelf that fails stops the pass, and the library is named"
_stub="${WORK}/stub"; mkdir -p "${_stub}"
printf '#!/bin/sh\nexit 1\n' > "${_stub}/patchelf"; chmod +x "${_stub}/patchelf"
_broken="$(_tree "${WORK}/broken")"
_out="$(export PATH="${_stub}:${PATH}"; _pass "${_broken}")"; _rc=$?
t_assert_eq 1 "$([ "${_rc}" -ne 0 ] && echo 1 || echo 0)"
t_assert_contains "${_out}" "ERROR: patchelf cannot set the run path of ${_broken}/usr/local/lib/onnxruntime-ep-amdgpu/lib/libmigraphx-ep.so"

t_case "failure: a tree without any ORT library is an error, not a pass"
mkdir -p "${WORK}/empty/usr/local/lib/onnxruntime-cpu"
_out="$(bash "${PASS}" "${WORK}/empty/usr/local/lib/onnxruntime-*" 2>&1)"; _rc=$?
t_assert_eq 1 "${_rc}"
t_assert_contains "${_out}" "ERROR: no ORT library under: ${WORK}/empty/usr/local/lib/onnxruntime-*"

t_case "wiring: the pass reads the gate's own roots, and the runtime image's final stage runs it once"
t_assert_contains "$(cat "${PASS}")" 'ort_run_path_pass "${_ORT_RUN_PATH_ROOTS[@]}"'
t_assert_contains "$(sed -n '/^FROM torch AS final/,$p' "${TORCH_DOCKERFILE}")" "    bash /tmp/ort-run-paths/normalize-ort-run-paths.sh"

t_summary
