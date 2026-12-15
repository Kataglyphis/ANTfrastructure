#!/usr/bin/env bash
# The LiteCore headers and the Samsung dispatch switch of the android LiteRT build; see docs/qnn-linux.md#the-samsung-exynos-dispatch-is-off
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
ROOT="${TESTS_DIR}/../../.."
ANDROID_DIR="${ROOT}/linux/scripts/03-media/build/litert/android"
BUILD="${ANDROID_DIR}/build-android.sh"
HELPER="${ANDROID_DIR}/litert-samsung-dispatch.sh"
_src="$(cat "${BUILD}")"
_helper="$(cat "${HELPER}")"
_env="$(cat "${ROOT}/linux/scripts/01-core/versions.env")"
_df="$(cat "${ROOT}/linux/Dockerfile.android")"

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT

# A LiteRT tree whose vendors file carries upstream's force-enable anchor.
_mk_tree() {
  local root="${_work}/$1"
  mkdir -p "${root}/litert/vendors" "${root}/build"
  cat > "${root}/litert/vendors/CMakeLists.txt" <<'CM'
option(LITERT_ENABLE_SAMSUNG "Enable Samsung NPU build" ON)
if(LITECORE_HEADERS_DIR AND NOT LITERT_ENABLE_SAMSUNG)
  set(LITERT_ENABLE_SAMSUNG ON CACHE BOOL "" FORCE)
endif()
CM
  printf '%s' "${root}"
}

# <switch> <tree> <download stub body>: runs the helper; prints its rc and CMake args, its stderr goes to <tree>/err.
_run() {
  local tree="$2"
  (
    export LITERT_SAMSUNG_DISPATCH="$1" LITECORE_VERSION=1.2.0 LITECORE_SHA256=abc
    eval "download_verified_file() { printf '%s\n' \"\$1\" >> '${tree}/fetched'; $3; }"
    # shellcheck disable=SC1090
    source "${HELPER}"
    litert_samsung_dispatch_cmake_args "${tree}" "${tree}/build" 2>"${tree}/err"
    rc=$?
    printf 'RC=%s\nARGS=%s\n' "${rc}" "${LITERT_SAMSUNG_CMAKE_ARGS[*]}"
  )
}

t_case "the switch lives in versions.env at 0, and Dockerfile.android forwards it beside the LiteCore pin"
t_assert_contains "${_env}" $'\nLITECORE_VERSION=' "LITECORE_VERSION is a versions.env key"
t_assert_contains "${_env}" $'\nLITECORE_SHA256=' "LITECORE_SHA256 sits beside it"
t_assert_contains "${_env}" $'\nLITERT_SAMSUNG_DISPATCH=0\n' "the owner exception keeps the Samsung dispatch off"
t_assert_contains "${_df}" $'\nARG LITECORE_VERSION=' "the version ARG, defaulted for a plain docker build (the arg-consistency gate keeps it at versions.env)"
t_assert_contains "${_df}" $'\nARG LITECORE_SHA256=' "the sha ARG beside it"
t_assert_contains "${_df}" $'\nARG LITERT_SAMSUNG_DISPATCH=' "the switch ARG"
t_assert_contains "${_df}" '    LITECORE_VERSION=${LITECORE_VERSION} \' "the ENV forward"
t_assert_contains "${_df}" '    LITECORE_SHA256=${LITECORE_SHA256} \' "the ENV forward of the sha"
t_assert_contains "${_df}" '    LITERT_SAMSUNG_DISPATCH=${LITERT_SAMSUNG_DISPATCH} \' "the ENV forward of the switch"

t_case "every 0/1 switch the litert android scripts read is an ARG and an ENV in both android Dockerfiles"
_switches=()
while IFS= read -r _k; do
  if grep -rqwe "${_k}" "${ANDROID_DIR}"; then _switches+=("${_k}"); fi
done < <(grep -oE '^[A-Z][A-Z0-9_]*=[01]([[:space:]]|$)' "${ROOT}/linux/scripts/01-core/versions.env" | cut -d= -f1 || true)
t_assert_contains " ${_switches[*]} " " LITERT_SAMSUNG_DISPATCH " "the scan finds the Samsung switch, so it is not vacuous"
for _f in Dockerfile.android Dockerfile.android-addon; do
  for _k in "${_switches[@]}"; do
    t_assert_grep "${ROOT}/linux/${_f}" "^ARG ${_k}(=|\$)"
    t_assert_grep "${ROOT}/linux/${_f}" "^    ${_k}=\\\$\{${_k}\} \\\\\$"
  done
done

t_case "build-android.sh asks the helper for the Samsung args and checks the configured build against the switch"
t_assert_contains "${_src}" 'litert_samsung_dispatch_cmake_args "${litert_tree}" "${PWD}" || exit 1' "the helper runs before configure"
t_assert_contains "${_src}" '"${LITERT_SAMSUNG_CMAKE_ARGS[@]}"' "its args reach the cmake call"
t_assert_contains "${_src}" 'litert_samsung_dispatch_verify "${PWD}" || exit 1' "the configured build is checked"
t_assert_eq "" "$(printf '%s\n' "${_src}" | grep -e 'LITECORE_HEADERS_DIR=')" "no second LITECORE_HEADERS_DIR beside the helper's"

t_case "the fetch goes through download_verified_file, never plain curl, and the sha is never literal"
t_assert_contains "${_helper}" ': "${LITECORE_VERSION:?' "a missing version fails before any download"
t_assert_contains "${_helper}" ': "${LITECORE_SHA256:?' "a missing sha fails before any download"
t_assert_contains "${_helper}" 'download_verified_file "${url}" "${LITECORE_SHA256}" "${root}/litecore.tar.gz"' \
  "the asset mirror is asked first and the sha is the only gate"
t_assert_eq "" "$(printf '%s\n%s\n' "${_src}" "${_helper}" | grep -e 'curl .*litecore')" "no plain curl of the archive"
t_assert_eq "" "$(printf '%s\n%s\n' "${_src}" "${_helper}" | grep -e 'litecore_sha256=')" "no literal sha in the scripts"
t_assert_contains "${_helper}" 'exynos-ai-litecore-v${LITECORE_VERSION}/include' "the include dir follows the pin"

t_case "switch 0: no LiteCore download, the dispatch is OFF in the CMake args, and the stage says so"
_t0="$(_mk_tree off)"
_out0="$(_run 0 "${_t0}" 'return 0')"
t_assert_contains "${_out0}" "RC=0"
t_assert_ok test ! -e "${_t0}/fetched"
t_assert_contains "${_out0}" "-DLITERT_ENABLE_SAMSUNG:BOOL=OFF" "the dispatch is off"
t_assert_contains "${_out0}" "-DLITECORE_HEADERS_DIR=${_t0}/build/_litecore-absent" "a stub dir keeps upstream's unhashed download off"
t_assert_ok test -d "${_t0}/build/_litecore-absent"
t_assert_grep "${_t0}/err" 'INFO.*LITERT_SAMSUNG_DISPATCH=0 -- Samsung Exynos dispatch OFF'

t_case "switch 0: the stub cannot force-enable Samsung, because the force-enable is patched out once"
t_assert_no_grep "${_t0}/litert/vendors/CMakeLists.txt" 'if\(LITECORE_HEADERS_DIR AND NOT LITERT_ENABLE_SAMSUNG\)'
t_assert_grep "${_t0}/litert/vendors/CMakeLists.txt" 'KATAGLYPHIS-NO-SAMSUNG-DISPATCH'
_before="$(cat "${_t0}/litert/vendors/CMakeLists.txt")"
_run 0 "${_t0}" 'return 0' >/dev/null
t_assert_eq "${_before}" "$(cat "${_t0}/litert/vendors/CMakeLists.txt")" "a second run patches nothing"

t_case "switch 0: a moved anchor fails loudly instead of letting the stub force-enable Samsung"
_tm="$(_mk_tree moved)"
printf 'option(LITERT_ENABLE_SAMSUNG "x" ON)\n' > "${_tm}/litert/vendors/CMakeLists.txt"
t_assert_contains "$(_run 0 "${_tm}" 'return 0')" "RC=1"
t_assert_grep "${_tm}/err" 'upstream changed'

t_case "switch 1 with a failing download: non-zero, and the message says download, not checksum"
_t1="$(_mk_tree dlfail)"
_out1="$(_run 1 "${_t1}" "echo 'curl: (22) The requested URL returned error: 403' >&2; return 1")"
t_assert_contains "${_out1}" "RC=1"
t_assert_grep "${_t1}/err" 'FATAL.*download or checksum failed -- download failed'
t_assert_no_grep "${_t1}/err" 'checksum failed:'
t_assert_grep "${_t1}/err" 'error: 403'

t_case "switch 1 with a checksum mismatch: the message says checksum"
_t2="$(_mk_tree shafail)"
_out2="$(_run 1 "${_t2}" "echo 'Checksum verification FAILED for x: x: FAILED' >&2; return 1")"
t_assert_contains "${_out2}" "RC=1"
t_assert_grep "${_t2}/err" 'FATAL.*download or checksum failed -- checksum failed'

t_case "switch 1 with a good archive: the dispatch is ON with the pinned headers, behaviour as before the switch"
_t3="$(_mk_tree on)"
mkdir -p "${_work}/arch/exynos-ai-litecore-v1.2.0/include"
: > "${_work}/arch/exynos-ai-litecore-v1.2.0/include/graph_wrapper_api.h"
tar -czf "${_work}/litecore.tar.gz" -C "${_work}/arch" .
_out3="$(_run 1 "${_t3}" "cp '${_work}/litecore.tar.gz' \"\$3\"")"
t_assert_contains "${_out3}" "RC=0"
t_assert_contains "${_out3}" "-DLITERT_ENABLE_SAMSUNG:BOOL=ON"
t_assert_contains "${_out3}" "-DLITECORE_HEADERS_DIR=${_t3}/build/_litecore/exynos-ai-litecore-v1.2.0/include"
t_assert_grep "${_t3}/fetched" 'ai-litecore-ubuntu2404-v1\.2\.0\.tar\.gz$'

t_case "any other value fails: an unforwarded switch must not pick a side"
_t4="$(_mk_tree unset)"
t_assert_contains "$(_run '' "${_t4}" 'return 0')" "RC=1"
t_assert_grep "${_t4}/err" "is not 0 or 1"
t_assert_ok test ! -e "${_t4}/fetched"

# <switch> <cache value> <ninja names the library: yes|no>: litert_samsung_dispatch_verify's rc.
_verify() {
  local d="${_work}/verify-$1-$2-$3"
  mkdir -p "${d}"
  printf 'LITERT_ENABLE_SAMSUNG:BOOL=%s\n' "$2" > "${d}/CMakeCache.txt"
  if [ "$3" = yes ]; then printf 'build litert/vendors/samsung/dispatch/libLiteRtDispatch_Samsung.so: x\n'; fi > "${d}/build.ninja"
  # shellcheck disable=SC1090
  ( LITERT_SAMSUNG_DISPATCH="$1"; source "${HELPER}"; litert_samsung_dispatch_verify "${d}" ) >/dev/null 2>&1
  echo $?
}

t_case "the configured build must match the switch: absent when 0, present when 1"
t_assert_eq 0 "$(_verify 0 OFF no)" "0 and no Samsung target"
t_assert_eq 1 "$(_verify 0 OFF yes)" "0 but the library is still built"
t_assert_eq 1 "$(_verify 0 ON no)" "0 but the cache says ON"
t_assert_eq 0 "$(_verify 1 ON yes)" "1 and the library is built"
t_assert_eq 1 "$(_verify 1 ON no)" "1 but no library"
t_assert_eq 1 "$(_verify 1 OFF yes)" "1 but the cache says OFF"

t_summary
