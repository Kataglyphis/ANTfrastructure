#!/usr/bin/env bash
# The Android ONNX Runtime's two roots, the device's and the emulator's, over a stand-in build.sh; not covered: a real compile.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
BA="${TESTS_DIR}/../03-media/build/onnxruntime/android/build-android.sh"

_WORK="$(t_mktemp -d)"
{
  printf 'set -euo pipefail\nANDROID_HOME=/sdk ANDROID_NDK_HOME=/ndk ANDROID_API_LEVEL=34 PARALLEL_JOBS=1 _ort_source_fetch_lib=fetch\n'
  sed -n '/^# <build dir> <name pattern>/,/^fi$/p' "${BA}"
} > "${_WORK}/body.sh"
printf '#!/bin/sh\nprintf "%%s" "$ANDROID_ABI" > "$2/lib/libonnxruntime-genai.so"\n' > "${_WORK}/build-genai-android.sh"
mkdir -p "${_WORK}/src/include"
printf 'header' > "${_WORK}/src/include/onnxruntime_c_api.h"
cat > "${_WORK}/src/build.sh" <<'EOF'
#!/bin/bash
printf '%s\n' "$*" >> ../build-calls
while [ $# -gt 0 ]; do
  case "$1" in --android_abi) abi="$2" ;; --build_dir) dir="$2" ;; --build_java) java=1 ;; esac
  shift
done
mkdir -p "${dir}/Release/copy"
[ "${abi}" = "${FAKE_NO_LIBRARY:-}" ] || printf '%s' "${abi}" | tee "${dir}/Release/copy/libonnxruntime.so" > "${dir}/Release/libonnxruntime.so"
printf test > "${dir}/Release/libonnxruntime_runtime_path_test_shared_library.so"
[ -z "${java:-}" ] || printf '%s' "${abi}" > "${dir}/Release/onnxruntime-release.aar"
EOF
chmod +x "${_WORK}/src/build.sh"

# _build <ABI> <root>: the script's own steps for that device ABI.
_build() { cp -R "${_WORK}/src" "$2.src"; (cd "$2.src" && ANDROID_ABI="$1" INSTALL_DIR="$2" bash "${_WORK}/body.sh" 2>&1; echo "RC=$?"); }

t_case "an arm64-v8a image gets a second complete root for the x86_64 emulator (mutation)"
_R="${_WORK}/arm"
t_assert_contains "$(_build arm64-v8a "${_R}")" "RC=0"
t_assert_eq "arm64-v8a arm64-v8a" "$(cat "${_R}/lib/libonnxruntime.so") $(cat "${_R}/lib/libonnxruntime-genai.so")"
t_assert_eq "x86_64 x86_64" "$(cat "${_R}/x86_64/lib/libonnxruntime.so") $(cat "${_R}/x86_64/lib/libonnxruntime-genai.so")"
for _root in "${_R}" "${_R}/x86_64"; do t_assert_ok test -s "${_root}/include/onnxruntime_c_api.h"; done
t_assert_eq "arm64-v8a" "$(cat "${_R}/java/onnxruntime-release.aar")" "the Java archive is the device's"
t_assert_fails test -e "${_R}/x86_64/java"
t_assert_eq "" "$(find "${_R}" -name "*_test_*")" "ONNX Runtime's own test library stays out"
t_assert_eq 2 "$(grep -c -e '--cmake_extra_defines onnxruntime_BUILD_UNIT_TESTS=OFF --' "${_WORK}/build-calls")" "neither ABI compiles the tests nobody ships"

t_case "an x86_64 image has one root, and no second build"
t_assert_contains "$(_build x86_64 "${_WORK}/x86")" "RC=0"
t_assert_eq "x86_64" "$(cat "${_WORK}/x86/lib/libonnxruntime.so")"
t_assert_fails test -e "${_WORK}/x86/x86_64"

t_case "a build without its library stops the image, for either ABI (mutation)"
export FAKE_NO_LIBRARY=x86_64
_OUT="$(_build arm64-v8a "${_WORK}/none")"
t_assert_contains "${_OUT}" "no libonnxruntime.so under ${_WORK}/none/x86_64/lib after the x86_64 build"
t_assert_contains "${_OUT}" "RC=1"

t_summary
