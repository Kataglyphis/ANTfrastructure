#!/usr/bin/env bash
set -euo pipefail

# shellcheck disable=SC1091
source "$(dirname "${BASH_SOURCE[0]}")/../../android-build-preamble.sh"
android_build_preamble_init "Android ONNX Runtime build" "${ANDROID_API_LEVEL:-34}"

case "${TARGET_ARCH}" in
  riscv64|riscv|rv64*)
    echo "Skipping Android ONNX Runtime build for riscv64 because upstream build.sh does not support that Android ABI"
    exit 0
    ;;
esac

# No default version: a dropped build-arg must fail loudly, not build a stale release.
ORT_VERSION="${1:-${ONNXRUNTIME_VERSION:?ONNXRUNTIME_VERSION not forwarded into the android stage (see Dockerfile.android ARG/ENV) and no version given as $1}}"
INSTALL_DIR="${ONNXRUNTIME_ROOT_ANDROID:-/opt/android/onnxruntime}"

apt_update_retry apt-get update && apt-get install -y --no-install-recommends \
    git cmake ninja-build python3 python3-pip python3-requests openjdk-21-jdk curl

PARALLEL_JOBS="$(media_jobs)"

_ort_source_fetch_lib=/opt/scripts/03-media/onnxruntime/source-fetch.sh
[ -f "${_ort_source_fetch_lib}" ] || _ort_source_fetch_lib="$(dirname "${BASH_SOURCE[0]}")/../build/lib/source-fetch.sh"
# shellcheck disable=SC1090
source "${_ort_source_fetch_lib}"
ort_source_fetch onnxruntime "${ORT_VERSION}" "https://github.com/microsoft/onnxruntime.git" /opt/onnxruntime-android
cd /opt/onnxruntime-android

# Patch Android Gradle Plugin 7.4.2 -> 8.3.1 (JDK 21) and re-enable buildConfig
android_apply_patch \
  "onnxruntime/001-android-gradle-agp8-compat.patch" \
  "$(pwd)" \
  "ONNX Runtime Android Gradle AGP 8 compat"

# Without it the library kills an arm64 app on x86 Android while it loads (docs/upstream-patches-onnxruntime.md entry 141).
android_apply_patch \
  "onnxruntime/005-cpuinfo-l2-count.patch" \
  "$(pwd)" \
  "ONNX Runtime cpuinfo L2 count"

: "${ANDROID_HOME:?ANDROID_HOME must be set}"
: "${ANDROID_NDK_HOME:?ANDROID_NDK_HOME must be set}"

# <build dir> <name pattern> <destination>: the build tree holds several copies of each file, so the first of each name, without ORT's own test libraries.
ort_copy_built() {
  local artifact base
  mkdir -p "$3"
  while IFS= read -r -d '' artifact; do
    base="$(basename "${artifact}")"
    [ -e "$3/${base}" ] || cp "${artifact}" "$3/"
  done < <(find "$1/Release" -name "$2" ! -name "*_test_*" -print0)
}

# <abi> <install dir> <build dir> [build.sh arguments]: ONNX Runtime and GenAI for one ABI, as lib/, include/ and licenses/.
ort_android_build() {
  local abi="$1" install="$2" build="$3"
  shift 3
  # --no_telemetry keeps Microsoft's 1DS SDK out, --skip_tests alone still compiles every test; no comment between the `\` lines.
  ./build.sh \
    --no_telemetry \
    --allow_running_as_root \
    --android \
    --android_sdk_path "${ANDROID_HOME}" \
    --android_ndk_path "${ANDROID_NDK_HOME}" \
    --android_abi "${abi}" \
    --android_api "${ANDROID_API_LEVEL}" \
    --build_dir "${build}" \
    --build_shared_lib \
    --config Release \
    --parallel "$PARALLEL_JOBS" \
    --skip_tests \
    --cmake_extra_defines onnxruntime_BUILD_UNIT_TESTS=OFF \
    --use_nnapi \
    --use_xnnpack \
    --update \
    --build "$@"

  mkdir -p "${install}/include"
  cp -R include/* "${install}/include/"
  ort_copy_built "${build}" "libonnxruntime*.so" "${install}/lib"
  # The copy succeeds on zero matches, so prove the install landed before the tree goes.
  [ -s "${install}/lib/libonnxruntime.so" ] \
    || { echo "ERROR: no libonnxruntime.so under ${install}/lib after the ${abi} build (--build_shared_lib output missing)" >&2; exit 1; }

  # GenAI against this ORT before its source goes, so the APK can decode locally (LAI-H6).
  ANDROID_ABI="${abi}" ANDROID_API_LEVEL="${ANDROID_API_LEVEL}" \
    bash "$(dirname "${BASH_SOURCE[0]}")/build-genai-android.sh" /opt/onnxruntime-android "${install}" "${_ort_source_fetch_lib}"
}

ort_android_build "${ANDROID_ABI}" "${INSTALL_DIR}" "$(pwd)/build/Android" --build_java
ort_copy_built build/Android "*.aar" "${INSTALL_DIR}/java"
ls "${INSTALL_DIR}/java/"*.aar >/dev/null 2>&1 \
  || { echo "ERROR: no .aar under ${INSTALL_DIR}/java after build (--build_java output missing)" >&2; exit 1; }

# The emulator's own ABI, a complete root of its own: docs/android-python.md#onnx-runtime-for-the-emulator
if [ "${ANDROID_ABI}" != x86_64 ]; then
  ort_android_build x86_64 "${INSTALL_DIR}/x86_64" "$(pwd)/build/Android-x86_64"
fi

cd /opt
rm -rf onnxruntime-android
