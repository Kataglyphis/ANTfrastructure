#!/usr/bin/env bash
# The Android SDK is open to every user: the installer's chmod, the add-on's copy, and the smoke that reads the rights. A fixture tree stands in for the SDK.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/../06-packaging/smoke-common.sh"
INSTALLER="${TESTS_DIR}/../02-toolchain/android-sdk.sh"
SMOKE="${TESTS_DIR}/../06-packaging/smoke-android.sh"
ADDON="${TESTS_DIR}/../../Dockerfile.android-addon"
t_skip_unless "chmod mode bits (Git Bash derives them from the file)" t_posix_modes
t_source_functions "${INSTALLER}" open_sdk_to_every_user || exit 1
t_source_functions "${SMOKE}" _unusable _check_open_to_every_user check_sdk_root check_adb \
  _check_ndk_object _check_ndk_compiler check_ndk check_build_tools check_android_cmake || exit 1
t_export_pins ANDROID_NDK_VERSION ANDROID_API_LEVEL ANDROID_BUILD_TOOLS

ANDROID_HOME="$(t_mktemp -d)/sdk"
export ANDROID_HOME ANDROID_SDK_ROOT="${ANDROID_HOME}"
NDK_BIN="${ANDROID_HOME}/ndk/${ANDROID_NDK_VERSION}/toolchains/llvm/prebuilt/linux-x86_64/bin"
TOOLS="${ANDROID_HOME}/build-tools/${ANDROID_BUILD_TOOLS}"

# <mode> <path...>: a file of the SDK with that mode.
_file() {
  local mode="$1" path
  shift
  for path in "$@"; do
    mkdir -p "$(dirname "${path}")"
    printf '#!/bin/sh\nexit 0\n' > "${path}"
    chmod "${mode}" "${path}"
  done
}
_mode() { stat -c %a "${ANDROID_HOME}/$1"; }

# As the android CLI leaves it: tools for their owner alone; one closed directory and one closed file stand for a stricter archive.
_file 744 "${ANDROID_HOME}/platform-tools/adb"
_file 644 "${ANDROID_HOME}/platform-tools/source.properties"
_file 600 "${ANDROID_HOME}/closed/NOTICE"
chmod 700 "${ANDROID_HOME}/closed"

t_case "the smoke finds what only the owner may read or run, with the count and one path"
found="$(FAILURES=0; check_sdk_root 2>&1; echo "failures=${FAILURES}")"
t_assert_contains "${found}" "SDK path(s) are closed to other users, e.g. ${ANDROID_HOME}/"
t_assert_contains "${found}" "failures=1"
# Root sees into the closed directory, any other user does not.
want=3; [ "$(id -u)" -eq 0 ] || [ -x "${ANDROID_HOME}/closed" ] || want=2
t_assert_contains "${found}" "FAIL ${want} SDK path(s)"

t_case "the installer opens the tree, and a plain file gets no execute bit"
open_sdk_to_every_user
t_assert_eq "755 644 755 644" \
  "$(_mode platform-tools/adb) $(_mode platform-tools/source.properties) $(_mode closed) $(_mode closed/NOTICE)"

t_case "the smoke passes the opened tree"
found="$(FAILURES=0; check_sdk_root 2>&1; echo "failures=${FAILURES}")"
t_assert_contains "${found}" "PASS Every user can read and run the SDK"
t_assert_contains "${found}" "failures=0"

t_case "the installer opens a restored cache tree too, before anything reads the SDK or fills the cache"
t_assert_eq $'verify_sdk_license\nopen_sdk_to_every_user\nndk_dir=' \
  "$(grep -oE '^(verify_sdk_license|open_sdk_to_every_user)$|^ndk_dir=' "${INSTALLER}")"

t_case "the add-on opens the SDK itself, since its artifact may be older than the installer's chmod"
t_assert_grep "${ADDON}" '^COPY --link --chmod=a[+]rX --from=android-payload /opt/android-sdk /opt/android-sdk$'

# Mode 644 stands for a tool this user may not run, whoever runs the suite.
_file 644 "${ANDROID_HOME}/platform-tools/adb" "${NDK_BIN%/toolchains/*}/ndk-build" \
  "${NDK_BIN}/aarch64-linux-android${ANDROID_API_LEVEL}-clang" "${TOOLS}/aapt2" "${TOOLS}/zipalign"

t_case "a tool that is there but closed is called closed, a missing one missing"
found="$(FAILURES=0; { check_adb; check_build_tools; } 2>&1; echo "failures=${FAILURES}")"
t_assert_contains "${found}" "adb: uid $(id -u) cannot run ${ANDROID_HOME}/platform-tools/adb"
t_assert_contains "${found}" "zipalign: uid $(id -u) cannot run ${TOOLS}/zipalign"
t_assert_contains "${found}" "apksigner: not found at ${TOOLS}/apksigner"
t_assert_contains "${found}" "failures=4"

t_case "an NDK clang that cannot run fails; only riscv64 may be absent"
found="$(FAILURES=0; check_ndk 2>&1; echo "failures=${FAILURES}")"
t_assert_contains "${found}" "ndk-build: uid $(id -u) cannot run"
t_assert_contains "${found}" "NDK clang for aarch64: uid $(id -u) cannot run"
t_assert_contains "${found}" "NDK clang for x86_64: not found at"
t_assert_contains "${found}" "INFO: the NDK has no riscv64 clang for API ${ANDROID_API_LEVEL}"
t_assert_contains "${found}" "failures=3"

t_case "CMake is the program, not its shell completion of the same name, whatever order the disk lists them in"
_file 644 "${ANDROID_HOME}/cmake/4.1.2/share/bash-completion/completions/cmake"
_file 755 "${ANDROID_HOME}/cmake/4.1.2/bin/cmake"
find() { command find "$@" | LC_ALL=C sort -r; }
found="$(FAILURES=0; check_android_cmake 2>&1; echo "failures=${FAILURES}")"
unset -f find
t_assert_contains "${found}" "PASS Android CMake:"
t_assert_contains "${found}" "failures=0"

t_summary
