#!/usr/bin/env bash
# Upstream downloads QAIRT and NeuroPilot unchecked while their vendor switch is on; both lanes need the switches off; see docs/qnn-linux.md
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
LITERT_DIR="${TESTS_DIR}/../03-media/build/litert"
GUARD="${LITERT_DIR}/android/litert-qairt-guard.sh"

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT

# A LiteRT tree whose vendors file carries v2.5.0's switch-gated download anchors.
_mk_tree() {
  local root="${_work}/$1"
  mkdir -p "${root}/litert/vendors"
  cat > "${root}/litert/vendors/CMakeLists.txt" <<'CM'
option(LITERT_ENABLE_MEDIATEK "Enable MediaTek NPU build" ${LITERT_ENABLE_ALL_VENDORS})
option(LITERT_ENABLE_QUALCOMM "Enable Qualcomm dispatch build" ${LITERT_ENABLE_ALL_VENDORS})
if(LITERT_ENABLE_MEDIATEK AND NOT NEUROPILOT_HEADERS_DIR)
  FetchContent_Declare(neuro_pilot URL ${NEUROPILOT_HEADERS_URL})
endif()
if(LITERT_ENABLE_QUALCOMM AND NOT QAIRT_HEADERS_DIR)
  file(DOWNLOAD "https://softwarecenter.qualcomm.com/.../v2.53.0.261127.zip" "${_qnn_archive}")
endif()
CM
  printf '%s' "${root}"
}

_vendors() { printf '%s' "$1/litert/vendors/CMakeLists.txt"; }

# <tree> <keep qualcomm>: prints RC= and ARGS=; stderr goes to ${_work}/err.
_run_guard() {
  ( source "${GUARD}"; litert_vendor_fetch_args "$1" "$2"; printf 'RC=%s\nARGS=%s\n' "$?" "${LITERT_VENDOR_FETCH_ARGS[*]}" ) 2>"${_work}/err"
}

t_case "the guard file exists where Dockerfile.android can COPY it"
t_assert_ok test -f "${GUARD}"

t_case "it lives under android/ — Dockerfile.android COPYs only that dir"
t_assert_eq "android" "$(basename "$(dirname "${GUARD}")")"

t_case "no staged SDK: Qualcomm and MediaTek are switched off, so neither unhashed download can run"
_t1="$(_mk_tree ok)"
_before="$(cat "$(_vendors "${_t1}")")"
_out1="$(_run_guard "${_t1}" 0)"
t_assert_contains "${_out1}" "RC=0"
t_assert_contains "${_out1}" "-DLITERT_ENABLE_QUALCOMM:BOOL=OFF"
t_assert_contains "${_out1}" "-DLITERT_ENABLE_MEDIATEK:BOOL=OFF"
t_assert_grep "${_work}/err" 'INFO.*Qualcomm dispatch OFF'

t_case "the switches replace the old patch: upstream's file is left as it was"
t_assert_eq "${_before}" "$(cat "$(_vendors "${_t1}")")"

t_case "a staged SDK keeps Qualcomm, and MediaTek stays off"
_out2="$(_run_guard "${_t1}" 1)"
t_assert_contains "${_out2}" "RC=0"
t_assert_eq "" "$(printf '%s\n' "${_out2}" | grep -e 'LITERT_ENABLE_QUALCOMM')" "no Qualcomm switch"
t_assert_contains "${_out2}" "-DLITERT_ENABLE_MEDIATEK:BOOL=OFF"

t_case "a missing vendors file fails, since the switches could no longer be shown to gate anything"
mkdir -p "${_work}/empty"
t_assert_contains "$(_run_guard "${_work}/empty" 0)" "RC=1"
t_assert_grep "${_work}/err" 'FATAL.*not found'

t_case "a MOVED Qualcomm gate fails loudly: CMake would ignore the switch and download QAIRT"
_t3="$(_mk_tree moved-qairt)"
sed -i 's/if(LITERT_ENABLE_QUALCOMM AND NOT QAIRT_HEADERS_DIR)/if(NOT QAIRT_HEADERS_DIR)/' "$(_vendors "${_t3}")"
t_assert_contains "$(_run_guard "${_t3}" 0)" "RC=1"
t_assert_grep "${_work}/err" 'LITERT_ENABLE_QUALCOMM.*upstream changed'

t_case "a MOVED MediaTek gate fails loudly too, with or without a staged SDK"
_t4="$(_mk_tree moved-neuropilot)"
sed -i 's/if(LITERT_ENABLE_MEDIATEK AND NOT NEUROPILOT_HEADERS_DIR)/if(NOT NEUROPILOT_HEADERS_DIR)/' "$(_vendors "${_t4}")"
t_assert_contains "$(_run_guard "${_t4}" 1)" "RC=1"
t_assert_grep "${_work}/err" 'LITERT_ENABLE_MEDIATEK.*upstream changed'

t_case "it logs without info()/warn() — the android stages never source logging.sh"
t_assert_fails grep -qE -e '^[[:space:]]*(info|warn|err)[[:space:]]' "${GUARD}"

t_case "the CROSS lane reaches the guard and passes its switches to cmake"
t_assert_contains "$(cat "${LITERT_DIR}/build-litert.sh")" "android/litert-qairt-guard.sh"
t_assert_contains "$(cat "${LITERT_DIR}/build-litert.sh")" 'litert_vendor_fetch_args "${LITERT_SRC}" "${keep_qualcomm}"'
t_assert_contains "$(cat "${LITERT_DIR}/build-litert.sh")" 'cmake_args+=("${LITERT_VENDOR_FETCH_ARGS[@]}")'

t_case "the cross lane switches Samsung off through the same anchored helper"
t_assert_contains "$(cat "${LITERT_DIR}/build-litert.sh")" "LITERT_ENABLE_SAMSUNG 'if(LITERT_ENABLE_SAMSUNG AND LITECORE_HEADERS_DIR)'"

t_case "the ANDROID lane reaches it too — the defect this test exists for"
t_assert_contains "$(cat "${LITERT_DIR}/android/build-android.sh")" "litert-qairt-guard.sh"

t_case "and the android lane actually CALLS it and hands its switches to cmake"
t_assert_contains "$(cat "${LITERT_DIR}/android/build-android.sh")" 'litert_vendor_fetch_args "${PWD}" 0 || exit 1'
t_assert_contains "$(cat "${LITERT_DIR}/android/build-android.sh")" '"${LITERT_VENDOR_FETCH_ARGS[@]}" \'

t_case "neither lane still defines its own copy of the function"
t_assert_eq "0" "$(grep -c -e '^litert_vendor_fetch_args()' "${LITERT_DIR}/build-litert.sh")"

t_summary
