#!/usr/bin/env bash
# Stubbed builders and local artifacts cover WASM pass/copy policy, not compilation, npm or registry access.
set -u
# shellcheck source=linux/scripts/tests/script-stage-fixture.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/script-stage-fixture.sh"
t_private_tmpdir
declare work STEP
fixture_stage=40-build-wasm.sh
if [ "${1:-}" = --cache ]; then fixture_stage=web-wasm-cache.sh; shift; fi
script_stage_fixture_init work STEP "${fixture_stage}" "${1:-}" lib bin 'source tree' || exit 1
cp "${STEP}" "${work}/step.sh"
cp "${TESTS_DIR}/../01-core/logging.sh" "${work}/lib/logging.sh"
cp "${STEP%/*}/lib/ort-webgpu-wasm-proof.py" "${STEP%/*}/lib/ort-webgpu-build-proof.py" \
  "${STEP%/*}/lib/ort-webgpu-wasm-runtime.py" "${work}/lib/"
cp -a "${STEP%/*}/lib/webgpu-factory-probe" "${work}/lib/"
cp "${TESTS_DIR}/fixtures/webgpu-native/node" "${work}/bin/node"
if [ "${fixture_stage}" = web-wasm-cache.sh ]; then
  source "${TESTS_DIR}/onnx_web_cache_cases.sh"
  exit $?
fi
cat > "${work}/lib/common.sh" <<'STUB'
parse_common_args() { :; }
detect_jobs() { JOBS=3; }
git() { printf '%040d\n' 1; }
compiler_cache_launcher_env() { printf 'launcher-env\n' >> "$FIXTURE_ROOT/events"; export CMAKE_C_COMPILER_LAUNCHER=env-c CMAKE_CXX_COMPILER_LAUNCHER=env-cxx; }
compiler_cache_launcher() { [ "${FIXTURE_NO_CACHE:-0}" != 1 ] || return 1; printf '%s' "$FIXTURE_ROOT/core/sccache-launcher.sh"; }
source "$(dirname "${BASH_SOURCE[0]}")/logging.sh"
err() { _log_emit ERROR 2 "$@"; exit 87; }
STUB
cat > "${work}/lib/emsdk-pin.sh" <<'STUB'
ort_emsdk_ready() { printf 'emsdk-ready:%s\n' "$1" >> "$FIXTURE_ROOT/events"; [ "${FIXTURE_EMSDK_MISSING:-0}" != 1 ] || return 1; ORT_EMSDK_VERSION=4.0.23; }
STUB
mkdir -p "${work}/source tree/cmake/external/emsdk" && : > "${work}/source tree/cmake/external/emsdk/emsdk_env.sh"
t_source_functions "${TESTS_DIR}/../01-core/cmake-cache-linker.sh" cmake_assert_configured_entries || exit 1
t_source_functions "${TESTS_DIR}/../03-media/build/onnxruntime/build/lib/common.sh" assert_onnx_webgpu_static_plugin onnx_webgpu_enabled_for_target || exit 1
t_emit_optional_functions cmake_assert_configured_entries assert_onnx_webgpu_static_plugin onnx_webgpu_enabled_for_target >> "${work}/lib/common.sh"
cat > "${work}/source tree/build.sh" <<'STUB'
#!/usr/bin/env bash
pass=simd
for arg in "$@"; do
  case "$arg" in --use_jsep) pass=jsep ;; --use_webgpu) pass=asyncify ;; --enable_wasm_jspi) pass=jspi ;; esac
done
printf 'build:%s\n' "$pass" >> "$FIXTURE_ROOT/events"
printf 'wrapper:%s\n' "${EM_COMPILER_WRAPPER:-unset}" >> "$FIXTURE_ROOT/events"
printf 'cmake-launcher:%s\n' "${CMAKE_C_COMPILER_LAUNCHER:-unset},${CMAKE_CXX_COMPILER_LAUNCHER:-unset}" >> "$FIXTURE_ROOT/events"
printf '<%s>' "$@" > "$FIXTURE_ROOT/args.$pass"
[ "$FIXTURE_FAIL_PASS" != "$pass" ] || exit 9
mkdir -p "$BUILD_DIR/$WASM_CONFIG/nested space"
fixture_options=()
[ "$FIXTURE_ARTIFACTS" != none ] || fixture_options+=(--config-only)
flavor="$pass"; [ "$pass" != simd ] || flavor=cpu
python3 "$FIXTURE_WASM_PROOF" --cmake-dir "$BUILD_DIR/$WASM_CONFIG" --prefix "$BUILD_DIR/$WASM_CONFIG" --flavor "$flavor" --config "$WASM_CONFIG" "${fixture_options[@]}"
if [ "${FIXTURE_BAD_PLUGIN_PASS:-}" = "$pass" ]; then
  sed -i -e 's/onnxruntime_USE_EP_API_ADAPTERS:BOOL=ON/onnxruntime_USE_EP_API_ADAPTERS:BOOL=OFF/' \
    -e 's/onnxruntime_USE_JSEP:BOOL=ON/onnxruntime_USE_JSEP:BOOL=OFF/' "$BUILD_DIR/$WASM_CONFIG/CMakeCache.txt"
fi
[ "$FIXTURE_ARTIFACTS" != none ] || exit 0
stem=ort-wasm-simd-threaded
case "$pass" in
  simd) printf '\0asm\1\0\0\0' > "$BUILD_DIR/$WASM_CONFIG/$stem.wasm"; touch "$BUILD_DIR/$WASM_CONFIG/$stem.mjs.bak" ;;
  jsep) printf '\0asm\1\0\0\0' > "$BUILD_DIR/$WASM_CONFIG/$stem.jsep.wasm"; touch "$BUILD_DIR/$WASM_CONFIG/$stem.webnn.mjs" "$BUILD_DIR/$WASM_CONFIG/nested space/$stem.jsep.extra file" ;;
  *) : ;;
esac
touch "$BUILD_DIR/$WASM_CONFIG/unrelated.wasm"
mkdir -p "$BUILD_DIR/$WASM_CONFIG/$stem.directory.wasm"
STUB
cat > "${work}/bin/cp" <<'STUB'
#!/usr/bin/env bash
printf 'copy\n' >> "$FIXTURE_ROOT/events"
[ "$FIXTURE_COPY_FAIL" != 1 ] || exit 7
exec "$FIXTURE_REAL_CP" "$@"
STUB
cat > "${work}/bin/rm" <<'STUB'
#!/usr/bin/env bash
if [ "${!#}" = "$BUILD_DIR" ]; then
  count="$(cat "$FIXTURE_ROOT/reset-count")"
  count=$((count+1))
  printf '%s\n' "$count" > "$FIXTURE_ROOT/reset-count"
  [ "$count" != "$FIXTURE_RESET_FAIL_AT" ] || exit 7
fi
exec "$FIXTURE_REAL_RM" "$@"
STUB
printf 'MIT' > "${work}/source tree/LICENSE"; printf 'notices' > "${work}/source tree/ThirdPartyNotices.txt"
chmod +x "${work}/source tree/build.sh" "${work}/bin/cp" "${work}/bin/rm"
_wasm_case() {
  local failure="$1" flavors="$2" required="$3" copy_failure="$4" artifacts="${5:-present}"
  rm -rf "${work}/build tree" "${work}/output"
  : > "${work}/events"
  printf '0\n' > "${work}/reset-count"
  status=0
  output="$(env PATH="${work}/bin:${PATH}" FIXTURE_ROOT="${work}" FIXTURE_REAL_CP="$(command -v cp)" \
    FIXTURE_FAIL_PASS="$failure" FIXTURE_COPY_FAIL="$copy_failure" FIXTURE_ARTIFACTS="$artifacts" \
    FIXTURE_RESET_FAIL_AT="${FIXTURE_RESET_FAIL_AT:-0}" FIXTURE_REAL_RM="$(command -v rm)" \
    FIXTURE_WASM_PROOF="${TESTS_DIR}/wasm_proof_fixture.py" \
    ORT_VERSION=v1.31.0 FIXTURE_NO_CACHE="${FIXTURE_NO_CACHE:-0}" FIXTURE_EMSDK_MISSING="${FIXTURE_EMSDK_MISSING:-0}" \
    ORT_SRC_DIR="${work}/source tree" BUILD_DIR="${work}/build tree" WASM_CONFIG=Release WASM_OUTPUT_DIR="${work}/output" \
    CMAKE_POLICY_VERSION_MINIMUM=3.5 ORT_WASM_WEBGPU_FLAVORS="$flavors" ORT_WEB_REQUIRED="$required" \
    bash "${work}/step.sh" 2>&1)" || status=$?
}
t_case "all passes retain ordered flags, flavor distinctions and artifact patterns"
_wasm_case '' true 0 0
t_assert_eq 0 "${status}" "${output}"
t_assert_eq $'build:simd\nbuild:jsep\nbuild:asyncify\nbuild:jspi' "$(grep '^build:' "${work}/events")"
t_assert_eq "wrapper:${work}/core/sccache-launcher.sh" "$(grep '^wrapper:' "${work}/events" | sort -u)" \
  "every pass runs emcc with EM_COMPILER_WRAPPER set to the one resolver's launcher"
t_assert_eq "cmake-launcher:env-c,env-cxx" "$(grep '^cmake-launcher:' "${work}/events" | sort -u)" \
  "every pass keeps the CMake launcher in front of em++, as for every other compiler"
t_assert_eq "emsdk-ready:${work}/source tree/cmake/external/emsdk"$'\n'"launcher-env" "$(grep -v -e '^build:' -e '^wrapper:' -e '^cmake-launcher:' -e '^copy$' "${work}/events" | sort -u)" "the server address is exported and the pinned emsdk checked in this shell first"
common="<--build_dir><${work}/build tree><--config><Release><--build_wasm><--emsdk_version><4.0.23><--parallel><3><--cmake_extra_defines><CMAKE_POLICY_VERSION_MINIMUM=3.5><--skip_tests><--disable_wasm_exception_catching><--disable_rtti><--allow_running_as_root>"
simd='<--enable_wasm_simd><--enable_wasm_threads>'
reduced="<--disable_ml_ops><--disable_generation_ops><--disable_types><string><float4><float8><optional><sparsetensor><--include_ops_by_config><${work}/source tree/onnxruntime/wasm/reduced_types.config><--enable_reduced_operator_type_support>"
t_assert_eq "${common}${simd}" "$(cat "${work}/args.simd")"
t_assert_eq "${common}${simd}<--use_jsep><--use_webnn>" "$(cat "${work}/args.jsep")"
t_assert_eq "${common}${simd}<--use_webgpu><static_plugin><--use_webnn><--target><onnxruntime_webassembly><--cmake_extra_defines><CMAKE_PROJECT_TOP_LEVEL_INCLUDES=${work}/lib/webgpu-factory-probe/wasm.cmake>${reduced}" "$(cat "${work}/args.asyncify")"
t_assert_eq "${common/<--disable_wasm_exception_catching>/}${simd}<--use_webgpu><static_plugin><--use_webnn><--enable_wasm_jspi><--target><onnxruntime_webassembly><--cmake_extra_defines><CMAKE_PROJECT_TOP_LEVEL_INCLUDES=${work}/lib/webgpu-factory-probe/wasm.cmake>${reduced}" "$(cat "${work}/args.jspi")"
t_assert_eq $'LICENSE\nThirdPartyNotices.txt\nort-wasm-simd-threaded.asyncify.mjs\nort-wasm-simd-threaded.asyncify.wasm\nort-wasm-simd-threaded.jsep.extra file\nort-wasm-simd-threaded.jsep.mjs\nort-wasm-simd-threaded.jsep.wasm\nort-wasm-simd-threaded.jspi.mjs\nort-wasm-simd-threaded.jspi.wasm\nort-wasm-simd-threaded.mjs\nort-wasm-simd-threaded.wasm\nort-wasm-simd-threaded.webnn.mjs\nort-webgpu-factory-probe.LICENSE\nort-webgpu-wasm.asyncify.runtime.json\nort-webgpu-wasm.json\nort-webgpu-wasm.jspi.runtime.json' "$(find "${work}/output" -type f -printf '%f\n' | LC_ALL=C sort)" \
  "ORT's license texts ship beside the wasm, and a loader's *.mjs.bak never does"
t_assert_eq "asyncify cpu jsep jspi" "$(python3 -c 'import json, sys; print(*sorted(json.load(open(sys.argv[1]))["flavors"]))' "${work}/output/ort-webgpu-wasm.json")" \
  "every pass, core and WebGPU, leaves its receipt"
t_case "a JSEP pass configured without JSEP gets no receipt, and ORT_WEB_REQUIRED stops the build there"
FIXTURE_BAD_PLUGIN_PASS=jsep _wasm_case '' false 0 0
t_assert_eq 0 "${status}" "${output}"
t_assert_contains "${output}" 'Pass 2: JSEP (WebGPU/WebNN): no valid compiled-product receipt'
t_assert_eq "cpu" "$(python3 -c 'import json, sys; print(*sorted(json.load(open(sys.argv[1]))["flavors"]))' "${work}/output/ort-webgpu-wasm.json")"
FIXTURE_BAD_PLUGIN_PASS=jsep _wasm_case '' true 1 0
t_assert_eq 1 "${status}" "${output}"
t_assert_contains "${output}" 'onnxruntime_USE_JSEP does not uniquely match BOOL=ON'
t_assert_eq $'build:simd\nbuild:jsep' "$(grep '^build:' "${work}/events")"
t_case "operator CMake includes precede the required factory hook without splitting paths"
CMAKE_PROJECT_TOP_LEVEL_INCLUDES='/operator path/first.cmake;/second.cmake' _wasm_case '' true 1 0
t_assert_eq 0 "${status}" "${output}"
t_assert_contains "$(cat "${work}/args.asyncify")" "<CMAKE_PROJECT_TOP_LEVEL_INCLUDES=/operator path/first.cmake;/second.cmake;${work}/lib/webgpu-factory-probe/wasm.cmake>"
t_assert_contains "$(cat "${work}/args.jspi")" "<CMAKE_PROJECT_TOP_LEVEL_INCLUDES=/operator path/first.cmake;/second.cmake;${work}/lib/webgpu-factory-probe/wasm.cmake>"
t_case "without a usable sccache the wasm build fails before any pass, never compiling uncached"
FIXTURE_NO_CACHE=1 _wasm_case '' false 0 0
t_assert_eq 1 "${status}" "${output}"
t_assert_eq "" "$(grep '^build:' "${work}/events" 2>/dev/null)" "no pass ran"
t_case "without the pinned, verified emsdk installed no pass runs, so build.py's own emsdk install never fetches"
FIXTURE_EMSDK_MISSING=1 _wasm_case '' false 0 0
t_assert_eq 87 "${status}" "${output}"
t_assert_contains "${output}" "the pinned emsdk is not installed"
t_assert_eq "" "$(grep '^build:' "${work}/events" 2>/dev/null)" "no pass ran"

for pass in simd jsep; do
  t_case "${pass} mandatory build failure stops later passes"
  _wasm_case "$pass" true 0 0
  t_assert_eq 9 "${status}"
  expected=build:simd
  [ "$pass" != jsep ] || expected+=$'\nbuild:jsep'
  t_assert_eq "$expected" "$(grep '^build:' "${work}/events")"
done
t_case "an optional flavor failure retains mandatory artifacts and attempts later flavors"
_wasm_case asyncify true 0 0
t_assert_eq 0 "${status}"
t_assert_contains "${output}" 'WITHOUT this flavor'
t_assert_ok test -f "${work}/output/ort-wasm-simd-threaded.wasm"
t_assert_ok test -f "${work}/output/ort-wasm-simd-threaded.jspi.wasm"
t_assert_fails test -f "${work}/output/ort-wasm-simd-threaded.asyncify.wasm"
t_case "ORT_WEB_REQUIRED turns the same flavor failure fatal"
_wasm_case asyncify true 1 0
t_assert_eq 87 "${status}"
t_assert_contains "${output}" 'failed and ORT_WEB_REQUIRED=1'
t_assert_rc 1 grep -q '^build:jspi$' "${work}/events"
t_case "disabled WebGPU flavors run only mandatory passes"
_wasm_case '' false 0 0
t_assert_eq 0 "${status}"
t_assert_eq $'build:simd\nbuild:jsep' "$(grep '^build:' "${work}/events")"
for policy in copy-fails no-artifacts; do
  t_case "${policy}: collection remains best-effort for every pass"
  copy_failure=0; artifacts=present
  [ "$policy" != copy-fails ] || copy_failure=1
  [ "$policy" != no-artifacts ] || artifacts=none
  _wasm_case '' true 0 "$copy_failure" "$artifacts"
  t_assert_eq 0 "${status}"
  t_assert_eq 4 "$(grep -c '^build:' "${work}/events")"
  t_assert_eq '' "$(find "${work}/output" -type f -print)"
done
t_case "a successful WebGPU builder with a legacy configuration remains an optional flavor failure"
FIXTURE_BAD_PLUGIN_PASS=asyncify _wasm_case '' true 0 0
t_assert_eq 0 "${status}"
t_assert_contains "${output}" 'onnxruntime_USE_EP_API_ADAPTERS=OFF'
t_assert_fails test -f "${work}/output/ort-wasm-simd-threaded.asyncify.wasm"
t_assert_ok test -f "${work}/output/ort-wasm-simd-threaded.jspi.wasm"
for pass in asyncify jspi; do
  t_case "${pass}: ORT_WEB_REQUIRED rejects a legacy WebGPU configuration before collecting it"
  FIXTURE_BAD_PLUGIN_PASS="${pass}" _wasm_case '' true 1 0
  t_assert_eq 87 "${status}"
  t_assert_contains "${output}" 'failed and ORT_WEB_REQUIRED=1'
  t_assert_fails test -f "${work}/output/ort-wasm-simd-threaded.${pass}.wasm"
done
t_case "the shared WASM cache cannot reuse the old in-tree WebGPU binaries"
t_case "required collection rejects missing products and failed copies before later passes"
for policy in copy-fails no-artifacts; do
  copy_failure=0; artifacts=present
  [ "${policy}" != copy-fails ] || copy_failure=1
  [ "${policy}" != no-artifacts ] || artifacts=none
  _wasm_case '' true 1 "${copy_failure}" "${artifacts}"
  t_assert_eq 123 "${status}" "${output}"
  t_assert_eq build:simd "$(grep '^build:' "${work}/events")"
done
t_case "required flavor reset fails before a stale build tree can reach the builder"
FIXTURE_RESET_FAIL_AT=4 _wasm_case '' true 1 0
t_assert_eq 7 "${status}" "${output}"
t_assert_eq $'build:simd\nbuild:jsep' "$(grep '^build:' "${work}/events")"
t_case "the shared WASM cache cannot reuse the old in-tree WebGPU binaries"
t_assert_contains "$(cat "${TESTS_DIR}/../../Dockerfile.media")" 'id=onnxruntime-web-shared-${ONNXRUNTIME_VERSION}-${ONNXRUNTIME_WASM_BUILD_TYPE}-${ORT_WASM_WEBGPU_FLAVORS}-wgpu4,sharing=locked'
t_summary
