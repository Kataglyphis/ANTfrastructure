#!/usr/bin/env bash
# 38-build-openvino-plugin-ep.sh's git seed gate, ORT shim, library verdict, skip, verify stage and the image wiring; no download, no compiler, no Intel device.
set -u
# test-deps: linux/scripts/03-media/build/onnxruntime/build/plugin-ep-seeds.txt
EP_SCRIPT=38-build-openvino-plugin-ep.sh
# shellcheck source=linux/scripts/tests/plugin-ep-fixture.sh
source "$(dirname "${BASH_SOURCE[0]}")/plugin-ep-fixture.sh"
IFS=$'\n\t'

# cmake/deps.cmake of onnxruntime-ep-openvino v1.9.0, recorded: three git dependencies, googletest made available unconditionally.
plugin_ep_declared_git "${TESTS_DIR}/fixtures/onnxruntime-ep-openvino-deps.cmake.txt" > "${_T}/declared.txt"

t_case "versions.env's pins seed exactly the repositories and tags upstream declares, googletest included"
t_assert_eq 3 "$(wc -l < "${_T}/declared.txt")"
t_assert_eq "nlohmann_json https://github.com/nlohmann/json.git v3.12.0" "$(grep '^nlohmann_json ' "${_T}/declared.txt")"
plugin_ep_git_seed_rows openvino > "${_T}/rows.txt" || t_fail "a pin is unset or odd"
_seeds_cover "${_T}" 3 ""
grep -v '^googletest ' "${_T}/seeded.txt" > "${_T}/no-gtest.txt"
t_assert_contains "$(plugin_ep_assert_seeded "${_T}/declared.txt" "${_T}/no-gtest.txt" "" 2>&1)" "googletest (https://github.com/google/googletest.git v1.17.0) has no hash-pinned seed" \
  "the plugin makes googletest available even with its tests off"
t_assert_contains "$(ORT_OPENVINO_EP_JSON_SHA256=short plugin_ep_git_seed_rows openvino 2>&1)" "is not a 64-hex sha256"

t_case "the ORT shim gives the headers as onnxruntime/<name>.h and a ConfigVersion with the chain library's version"
_ort="${_T}/ort-cpu"; mkdir -p "${_ort}/lib" "${_ort}/include/onnxruntime/core/session"
: > "${_ort}/lib/libonnxruntime.so.1.31.1"
for h in onnxruntime_c_api.h onnxruntime_cxx_api.h; do : > "${_ort}/include/onnxruntime/core/session/${h}"; done
_shim="$(ovep_ort_prefix "${_ort}" "${_T}/shim")"
t_assert_ok test -f "${_shim}/include/onnxruntime/onnxruntime_cxx_api.h"
t_assert_contains "$(cat "${_shim}/lib/cmake/onnxruntime/onnxruntimeConfigVersion.cmake")" 'set(PACKAGE_VERSION "1.31.1")'
t_assert_contains "$(cd "${_T}" && cmake -DPACKAGE_FIND_VERSION=1.30.0 -P "${_shim}/lib/cmake/onnxruntime/onnxruntimeConfigVersion.cmake" 2>&1; echo rc=$?)" "rc=0"
t_assert_contains "$(printf 'include("%s")\nif(NOT PACKAGE_VERSION_COMPATIBLE)\n message(FATAL_ERROR old)\nendif()\n' "${_shim}/lib/cmake/onnxruntime/onnxruntimeConfigVersion.cmake" > "${_T}/v.cmake"; cmake -DPACKAGE_FIND_VERSION=1.32.0 -P "${_T}/v.cmake" 2>&1)" "old" \
  "an ORT older than the plugin asks for is refused"
mv "${_ort}/lib/libonnxruntime.so.1.31.1" "${_ort}/lib/libonnxruntime.so.1.31"
t_assert_contains "$(ovep_ort_prefix "${_ort}" "${_T}/shim2" 2>&1)" "cannot read the ORT version"

t_case "the library verdict wants both exports, a resolvable closure and a link against OpenVINO's runtime"
printf 'not an elf' > "${_T}/fake.so"
t_assert_contains "$(ovep_verify_library "${_T}/fake.so" 2>&1)" "does not export CreateEpFactories"
t_assert_contains "$(ovep_verify_library "${_T}/fake.so" 2>&1)" "does not link libopenvino.so"
t_assert_contains "$(t_fn_src "${EP}" ovep_closure_report)" '${OVEP_OPENVINO_DIR}/${OPENVINO_LIBDIR_REL}' "ldd resolves through the shipped lib dir"
_ov_needed() ( _lib="$1"; ovep_closure_report() { :; }; readelf() { printf ' 0x0000000000000001 (NEEDED) Shared library: [%s]\n' "${_lib}"; }; ovep_closure_ok "${_T}/fake.so" 2>&1; echo "rc=$?" )
t_assert_contains "$(_ov_needed libc.so.6)" "does not link libopenvino.so" "a module that links only other libraries is not the OpenVINO plugin"
t_assert_eq "rc=0" "$(_ov_needed libopenvino.so.2650)" "the versioned runtime soname satisfies the check"

t_case "off amd64 the build leaves only the empty tree the media merge COPYs; amd64 without OpenVINO stops"
t_assert_contains "$(OVEP_OUTPUT_DIR="${_T}/placeholder" TARGET_ARCH=arm64 ovep_build 2>&1)" "Skipping the OpenVINO plugin EP (amd64 only, target arm64)"
t_assert_eq "" "$(ls -A "${_T}/placeholder")"
t_assert_contains "$(t_fn_src "${EP}" ovep_build)" 'err "amd64 builds the OpenVINO plugin EP, but ${OVEP_OPENVINO_DIR} holds no OpenVINO"'
t_assert_contains "$(t_fn_src "${EP}" ovep_stage)" 'ort_assert_chain_only openvino-ep' "G2 runs over the plugin's build inputs"
t_assert_contains "$(t_fn_src "${EP}" ovep_stage)" '"source-sha256 ${OVEP_SHA}" "${ov}"' "the provenance names the OpenVINO the prefix says it is, not a pin this stage never receives"
t_assert_contains "$(t_fn_src "${EP}" ovep_stage)" 'ov="$(cat "${OVEP_OPENVINO_DIR}/provenance.txt")" || err'

t_case "the verify stage: skipped off amd64, fatal on amd64 without the plugin, and an in-tree OpenVINO EP in the chain ORT fails"
TARGET_ARCH=riscv64 _verify onnxruntime-ep-openvino "${_T}/placeholder"
t_assert_eq 0 "${_rc}"; t_assert_contains "${_out}" "SKIP [onnxruntime-ep-openvino]"
TARGET_ARCH=amd64 _verify onnxruntime-ep-openvino "${_T}/placeholder"
t_assert_eq 1 "${_rc}"; t_assert_contains "${_out}" "libonnxruntime_providers_openvino_plugin.so"
mkdir -p "${_T}/cpu/lib" "${_T}/cpu/include/onnxruntime/core/session"; echo api > "${_T}/cpu/include/onnxruntime/core/session/onnxruntime_c_api.h"
printf 'x' > "${_T}/cpu/lib/libonnxruntime.so.1"; printf 'x' > "${_T}/cpu/lib/libonnxruntime_providers_openvino.so"
_verify onnxruntime-cpu "${_T}/cpu"
t_assert_eq 1 "${_rc}"; t_assert_contains "${_out}" "that EP ships as the plugin in /usr/local/lib/onnxruntime-ep-openvino"

t_case "the image wiring: its own stage over the chain ORT, the media merge, the package ENV and the census contract"
_image_wiring openvino openvino libonnxruntime_providers_openvino_plugin.so ORT_OPENVINO_EP_ROOT OV_ON

t_case "every plugin configures offline with Ninja and Release, then its own arguments, then the cache linker"
_cmk() { local -a _ca=(); append_cmake_cache_linker_args() { local -n _l="$1"; _l+=(LINKER); }; plugin_ep_cmake_args _ca /s /w -DX=1; printf '%s ' "${_ca[@]}"; }
t_assert_eq "-S /s -B /w/build -G Ninja -DCMAKE_BUILD_TYPE=Release -DFETCHCONTENT_FULLY_DISCONNECTED=ON -DX=1 LINKER " "$(_cmk)"

t_case "the installed plugin has only \$ORIGIN as run path, where the build tree's copy has an empty entry"
t_needs cmake command -v cmake
t_needs c++ command -v c++
t_needs readelf command -v readelf
_ip="${_T}/installed"; mkdir -p "${_ip}/src/plugin" "${_ip}/ov"
echo 'int ov() { return 1; }' > "${_ip}/ov.cc"; echo 'int ov(); int ep() { return ov(); }' > "${_ip}/src/plugin/ep.cc"
c++ -shared -fPIC -o "${_ip}/ov/libov.so" "${_ip}/ov.cc"
printf '%s\n' 'cmake_minimum_required(VERSION 3.25)' 'project(p LANGUAGES CXX)' 'add_subdirectory(plugin)' > "${_ip}/src/CMakeLists.txt"
# The properties of v1.9.0's plugin/CMakeLists.txt: the target fixes BUILD_WITH_INSTALL_RPATH, so a -D cannot change it.
cat > "${_ip}/src/plugin/CMakeLists.txt" <<EOF
add_library(ep SHARED ep.cc)
target_link_libraries(ep PRIVATE ${_ip}/ov/libov.so)
set_target_properties(ep PROPERTIES INSTALL_RPATH "\$ORIGIN" BUILD_RPATH_USE_ORIGIN TRUE BUILD_WITH_INSTALL_RPATH FALSE)
install(TARGETS ep RUNTIME DESTINATION "\$<CONFIG>/bin" LIBRARY DESTINATION "\$<CONFIG>/lib")
EOF
cmake -S "${_ip}/src" -B "${_ip}/build" -DCMAKE_BUILD_TYPE=Release >/dev/null && cmake --build "${_ip}/build" >/dev/null
_runpath() { LC_ALL=C readelf -dW "$1" | sed -n 's/^.*(RUNPATH).*: \[\(.*\)\]$/\1/p'; }
t_assert_contains "$(_runpath "${_ip}/build/plugin/libep.so")" "${_ip}/ov" "the build tree's copy names the link directory"
_so="$(ovep_installed_module "${_ip}" libep.so 2>/dev/null)"
t_assert_eq "${_ip}/install/Release/lib/libep.so" "${_so}"
t_assert_eq "\$ORIGIN" "$(_runpath "${_so}")"
t_assert_contains "$(declare -f ovep_compile)" "ovep_installed_module" "the build ships the installed module"

t_summary
