#!/usr/bin/env bash
# Exercises the real bundle's early license staging, not the later runtime or package build.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/python-app-license-fixture.sh"
SCRIPT="${TESTS_DIR}/../06-packaging/python-app-bundle.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
python_app_license_fixture "$work/project" "$work/bundle"

_bundle() {
  env "$@" bash "$SCRIPT" --repo-root "$work/project" --out-dir "$work/bundle" \
    --work-dir "$work/work" --ort-wheel-dir "$work/no-wheels" 2>&1
}

_bundle_fails_with() {
  local expected="$1" out rc
  shift
  out="$(_bundle "$@")"; rc=$?
  t_assert_eq 1 "$rc"
  t_assert_contains "$out" "$expected"
}

t_case 'a project license is copied into the real bundle before runtime staging'
out="$(_bundle)"; rc=$?
t_assert_eq 1 "$rc"
t_assert_contains "$out" 'no chain ONNX Runtime wheel' 'the fixture stops at the later missing-wheel gate'
t_assert_eq 'Original project terms' "$(cat "$work/bundle/LICENSE")"

t_case 'a GPU image cannot claim a different execution provider'
_bundle_fails_with 'GPU image requires CUDAExecutionProvider' ENABLE_NVIDIA=true ENABLE_AMD=false PYTHON_APP_REQUIRE_PROVIDER=MIGraphXExecutionProvider
_bundle_fails_with 'no chain ONNX Runtime wheel' ENABLE_NVIDIA=true ENABLE_AMD=false PYTHON_APP_REQUIRE_PROVIDER=CUDAExecutionProvider
_bundle_fails_with 'at most one GPU image variant' ENABLE_NVIDIA=true ENABLE_AMD=true

t_case 'host GPU runtime mode is explicit and requires a GPU provider'
_bundle_fails_with 'host GPU runtime requires CUDA or MIGraphX' PYTHON_APP_HOST_GPU_RUNTIME=true
_bundle_fails_with 'host GPU runtime requires a matching GPU image variant' ENABLE_NVIDIA=false ENABLE_AMD=false PYTHON_APP_REQUIRE_PROVIDER=CUDAExecutionProvider PYTHON_APP_HOST_GPU_RUNTIME=true
_bundle_fails_with 'PYTHON_APP_HOST_GPU_RUNTIME must be true or false' PYTHON_APP_HOST_GPU_RUNTIME=invalid
_bundle_fails_with 'no chain ONNX Runtime wheel' ENABLE_AMD=true PYTHON_APP_HOST_GPU_RUNTIME=true

t_case 'an AMD image bundle carries the plugin MIGraphX EP beside the chain core (the fixture stops before that step)'
t_assert_contains "$(cat "$SCRIPT")" 'cp -L "${plugin_module}" "$(ort_python_provider_file "${site_packages}/onnxruntime/capi" migraphx)"' \
  'the image module is copied into capi, where the self-test and the package proof read it'
t_assert_contains "$(cat "$SCRIPT")" 'err "the rocm image carries no plugin MIGraphX EP at ${plugin_module}"' 'a rocm image without the module fails the bundle'
t_assert_contains "$(cat "$SCRIPT")" '  ort_stage_plugin_core "${site_packages}/onnxruntime/capi" || err ' 'the chain core the module links travels beside it'
t_assert_contains "$(cat "$SCRIPT")" '  stage_plugin_ep_notices "$(ort_amdgpu_ep_root)" "${BUNDLE}/licenses/onnxruntime-ep-amdgpu/image" || err ' \
  "the image root's licence texts and provenance travel with the module"
t_assert_contains "$(cat "$SCRIPT")" '  closure_args+=(--library-path "${ort_library_path}")' 'the closure takes capi as the launchers state it'
t_assert_contains "$(cat "$SCRIPT")" 'if [ -n "${ort_library_path}" ]; then loader_args+=(--library-path "${ort_library_path}"); fi' \
  'every launcher hands the loader capi'
t_assert_contains "$(cat "$SCRIPT")" 'if [ -n "${ort_library_path}" ]; then census_args+=(--library-path "${ort_library_path}"); fi' \
  'G6 takes the same library path'

t_case "the plugin's texts fit beside those that the app takes from the license catalogue"
_PACKAGING="${TESTS_DIR}/../06-packaging"
_notices="$(sed -n 's|^ *stage_plugin_ep_notices "$(ort_amdgpu_ep_root)" "${BUNDLE}/\([^"]*\)".*|\1|p' "$SCRIPT")"
printf '[[component]]\nid = "onnxruntime-ep-amdgpu"\nplatforms = ["linux"]\nfiles = ["lib/plugin.so"]\n' > "$work/native.toml"
t_assert_ok python3 -I "${_PACKAGING}/third_party_notices_catalogue.py" "$work/native.toml" "$work/both/licenses" --platform linux
t_assert_ok test -f "$work/both/licenses/onnxruntime-ep-amdgpu/LICENSE"
mkdir -p "$work/plugin/licenses"
printf 'plugin terms\n' > "$work/plugin/licenses/LICENSE"
printf 'commit abc\n' > "$work/plugin/provenance.txt"
t_assert_ok bash -c 'source "$1"; stage_plugin_ep_notices "$2" "$3"' _ "${_PACKAGING}/ort-runtime-bundle.sh" "$work/plugin" "$work/both/${_notices}"
t_assert_contains "$(cat "${_PACKAGING}/verify-python-gpu-package.py")" "PLUGIN_NOTICES = \"${_notices}\"" 'the check of the finished package reads the same folder'

t_case 'missing or empty license fails before an existing bundle is reset'
printf 'keep existing bundle\n' > "$work/bundle/sentinel"
rm "$work/project/LICENSE"
out="$(_bundle)"; rc=$?
t_assert_eq 1 "$rc"
t_assert_contains "$out" 'license is missing, empty or unreadable'
t_assert_eq 'keep existing bundle' "$(cat "$work/bundle/sentinel")"
printf '  \n\t' > "$work/project/LICENSE"
out="$(_bundle)"; rc=$?
t_assert_eq 1 "$rc"
t_assert_contains "$out" 'license is missing, empty or unreadable'
t_assert_eq 'keep existing bundle' "$(cat "$work/bundle/sentinel")"
: > "$work/project/LICENSE"
out="$(_bundle)"; rc=$?
t_assert_eq 1 "$rc"
t_assert_contains "$out" 'license is missing, empty or unreadable'
t_assert_eq 'keep existing bundle' "$(cat "$work/bundle/sentinel")"

t_summary
