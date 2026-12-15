#!/usr/bin/env bash
set -euo pipefail

# shellcheck disable=SC1091
source "$(dirname "${BASH_SOURCE[0]}")/../../android-build-preamble.sh"
android_build_preamble_init "Android OpenCV build" "${ANDROID_API_LEVEL:-34}"

OPENCV_VERSION="${OPENCV_VERSION:-${1:?OPENCV_VERSION not forwarded into the android stage (see Dockerfile.android ARG/ENV) and no version given as $1}}"
INSTALL_DIR="${OPENCV_ROOT_ANDROID:-/opt/android/opencv}"

apt_update_retry apt-get update && apt-get install -y --no-install-recommends \
    git cmake ninja-build python3 openjdk-21-jdk ant

android_clone_shallow "https://github.com/opencv/opencv.git" "${OPENCV_VERSION}" opencv-android

# OpenCV 5.0 always adds samples/, whose add_android_project is undefined with BUILD_ANDROID_PROJECTS=OFF.
rm -rf samples/android samples/cpp samples/python samples/java samples/cpp
mkdir -p samples
cat > samples/CMakeLists.txt <<'EOF'
# Stub: samples disabled for cross-compile Android build
EOF

: "${ANDROID_NDK_HOME:?ANDROID_NDK_HOME must be set}"
: "${ANDROID_HOME:?ANDROID_HOME must be set}"

# The NDK's clang rejects OpenCV's by-copy lambda capture of sizeless RVV types, which Linux GCC accepts.
declare -a OPENCV_ANDROID_EXTRA_ARGS=()
case "${ANDROID_ABI}" in
  riscv64)
    OPENCV_ANDROID_EXTRA_ARGS+=( -DWITH_HAL_RVV=OFF -DCPU_BASELINE_DISABLE=RVV )
    ;;
esac

ANDROID_CMAKE_TARGET_ARGS=()
android_cmake_target_args ANDROID_CMAKE_TARGET_ARGS
mkdir -p build-android && cd build-android
cmake -GNinja \
  "${ANDROID_CMAKE_TARGET_ARGS[@]}" \
  -DANDROID_SDK="${ANDROID_HOME}" \
  -DCMAKE_BUILD_TYPE=Release \
  -DBUILD_SHARED_LIBS=ON \
  -DBUILD_TESTS=OFF \
  -DBUILD_PERF_TESTS=OFF \
  -DBUILD_JAVA=OFF \
  -DBUILD_ANDROID_PROJECTS=OFF \
  -DBUILD_EXAMPLES=OFF \
  -DBUILD_opencv_samples=OFF \
  -DCMAKE_INSTALL_PREFIX="${INSTALL_DIR}" \
  "${OPENCV_ANDROID_EXTRA_ARGS[@]}" \
  ..

PARALLEL_JOBS="$(media_jobs)"
ninja -j"${PARALLEL_JOBS}" install || cmake --build . --target install -j1

cd /opt
rm -rf opencv-android
