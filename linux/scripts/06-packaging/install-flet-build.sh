#!/usr/bin/env bash
set -euo pipefail

# Flet's Android build on the image's Flutter, JDK and SDK, its caches warm, amd64 only: docs/consumer-image-contract.md#flet-builds-android-apks-offline

FB_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# The image passes /opt/scripts/core; a checkout finds it beside this directory.
: "${TR_CORE_DIR:=${FB_HERE%/*}/01-core}"
: "${VERSIONS_ENV:=${TR_CORE_DIR}/versions.env}"
: "${FLUTTER_ROOT:=/opt/flutter}"
: "${ANDROID_PAYLOAD_DIR:=/opt/android}"
: "${FLET_HOME:=/opt/flet}"
: "${FLET_CACHE_DIR:=${FLET_HOME}/cache}"
: "${FLET_BIN_DIR:=/usr/local/bin}"
: "${GRADLE_USER_HOME:=/opt/gradle}"
: "${PUB_CACHE:=/opt/pub-cache}"
: "${TEST_RUNTIMES_CACHE_DIR:=}"
: "${FB_SKIP_WARM:=0}"
: "${FB_PYTHON:=/usr/local/bin/python3}"
: "${RUNTIME_UID:=1001}"
FB_ABIS=(arm64-v8a x86_64)
FB_SEED_ABIS=(arm64-v8a x86_64 armeabi-v7a)

# The trees the image ENV names, on every arch, owned by the image user who writes them.
fb_hand_over() {
  mkdir -p "${FLET_CACHE_DIR}" "${GRADLE_USER_HOME}" "${PUB_CACHE}"
  find "${FLET_CACHE_DIR}" "${GRADLE_USER_HOME}" "${PUB_CACHE}" "$@" ! -user "${RUNTIME_UID}" \
    -exec chown -h "${RUNTIME_UID}:${RUNTIME_UID}" {} +
}

fb_record_off() {
  mkdir -p "${ANDROID_PAYLOAD_DIR}"
  printf 'reason=%s\narch=%s\n' "$1" "$2" > "${ANDROID_PAYLOAD_DIR}/.flet-build-off"
}

# <abi>: the versions.env infix of that ABI's pins.
fb_abi_key() {
  case "$1" in
    arm64-v8a) printf '%s' ARM64_V8A ;;
    x86_64) printf '%s' X86_64 ;;
    armeabi-v7a) printf '%s' ARMEABI_V7A ;;
    *) return 1 ;;
  esac
}

# <abi>: the Rust target PyO3 cross-builds the module for.
fb_rust_target() {
  case "$1" in
    arm64-v8a) printf '%s' aarch64-linux-android ;;
    x86_64) printf '%s' x86_64-linux-android ;;
    *) return 1 ;;
  esac
}

# <url> <sha256> <dest>: a verified copy at the exact path Flet or its Gradle plugin looks for.
fb_fetch() {
  mkdir -p "$(dirname "$3")"
  download_verified_cached "$1" "$2" "$3" "${TEST_RUNTIMES_CACHE_DIR}"
}

# Everything `flet build apk` downloads per build, at the cache paths flet-cli and serious_python read.
fb_seed_cache() {
  local abi key pb="https://github.com/flet-dev/python-build/releases/download/${FLET_PYTHON_BUILD_DATE}"
  local short="${FLET_PYTHON_VERSION%.*}" upstream
  fb_fetch "${pb}/manifest.json" "${FLET_PYTHON_BUILD_MANIFEST_SHA256}" \
    "${FLET_CACHE_DIR}/python-build/manifest-${FLET_PYTHON_BUILD_DATE}.json"
  fb_fetch "https://github.com/astral-sh/python-build-standalone/releases/download/${FLET_HOST_PYTHON_BUILD_DATE}/cpython-${FLET_PYTHON_VERSION}+${FLET_HOST_PYTHON_BUILD_DATE}-x86_64-unknown-linux-gnu-install_only_stripped.tar.gz" \
    "${FLET_HOST_PYTHON_SHA256}" \
    "${FLET_CACHE_DIR}/python-build-standalone/${FLET_HOST_PYTHON_BUILD_DATE}/cpython-${FLET_PYTHON_VERSION}+${FLET_HOST_PYTHON_BUILD_DATE}-x86_64-unknown-linux-gnu-install_only_stripped.tar.gz"
  for abi in "${FB_SEED_ABIS[@]}"; do
    key="$(fb_abi_key "${abi}")"
    fb_fetch "${pb}/python-android-dart-${FLET_PYTHON_VERSION}-${abi}.tar.gz" "$(fb_pin "FLET_PYTHON_ANDROID_${key}_SHA256")" \
      "${FLET_CACHE_DIR}/python-build/v${FLET_PYTHON_VERSION}/python-android-dart-${FLET_PYTHON_VERSION}-${abi}.tar.gz"
    fb_fetch "https://github.com/flet-dev/dart-bridge/releases/download/v${FLET_DART_BRIDGE_VERSION}/libdart_bridge-android-${abi}-py${short}.so" \
      "$(fb_pin "FLET_DART_BRIDGE_${key}_SHA256")" \
      "${FLET_CACHE_DIR}/dart-bridge/v${FLET_DART_BRIDGE_VERSION}/libdart_bridge-android-${abi}-py${short}.so"
  done
  upstream="$(mktemp)"
  fb_fetch "https://github.com/flet-dev/flet/releases/download/v${FLET_BUILD_VERSION}/flet-build-template.zip" \
    "${FLET_BUILD_TEMPLATE_SHA256}" "${upstream}"
  mkdir -p "${FLET_CACHE_DIR}/build-template/v${FLET_BUILD_VERSION}"
  # flet-cli reads a cached template without revalidating it, so the patched copy is the one every build renders.
  python3 -I "${FB_HERE}/flet-build-toolchain.py" patch-template --src "${upstream}" \
    --dst "${FLET_CACHE_DIR}/build-template/v${FLET_BUILD_VERSION}/flet-build-template.zip" \
    --flutter-root "${FLUTTER_ROOT}" --ndk "${ANDROID_NDK_VERSION:?}" --build-tools "${ANDROID_BUILD_TOOLS:?}" \
    --compile-sdk "${ANDROID_COMPILE_SDK:?}" --cmake "${ANDROID_CMAKE_VERSION:?}"
  rm -f "${upstream}"
}

# <key>: a pin's value, an error naming the key when versions.env lacks it.
fb_pin() {
  [ -n "${!1:-}" ] || { echo "ERROR: ${1} is not pinned in ${VERSIONS_ENV}; refusing unverified bytes" >&2; return 1; }
  printf '%s' "${!1}"
}

fb_install_cli() {
  local got
  rm -rf "${FLET_HOME:?}/venv"
  uv venv -q --python "${FB_PYTHON}" "${FLET_HOME}/venv"
  uv pip install -q --python "${FLET_HOME}/venv/bin/python" --require-hashes -r "${FB_HERE}/flet-build.requirements.txt"
  got="$("${FLET_HOME}/venv/bin/python" -I -c 'import importlib.metadata as m; print(m.version("flet-cli"))')"
  [ "${got}" = "${FLET_BUILD_VERSION}" ] || { echo "ERROR: flet-cli ${got} installed, the pin says ${FLET_BUILD_VERSION}" >&2; return 1; }
  install -m 644 "${FB_HERE}/flet-build-shim.py" "${FLET_HOME}/flet-build-shim.py"
  printf '{"flutter_version": "%s", "compile_sdk": "%s", "build_tools": "%s", "wheelhouse": "%s", "python_dist": "%s", "bridge_dist": "%s"}\n' \
    "${FLUTTER_VERSION:?}" "${ANDROID_COMPILE_SDK}" "${ANDROID_BUILD_TOOLS}" "${FLET_HOME}/wheels" \
    "${FLET_CACHE_DIR}/python-build/v${FLET_PYTHON_VERSION}" "${FLET_CACHE_DIR}/dart-bridge/v${FLET_DART_BRIDGE_VERSION}" \
    > "${FLET_HOME}/flet-build.json"
  mkdir -p "${FLET_BIN_DIR}"
  printf '#!/bin/sh\nexec %s -I %s "$@"\n' "${FLET_HOME}/venv/bin/python" "${FLET_HOME}/flet-build-shim.py" > "${FLET_BIN_DIR}/flet-build"
  chmod 755 "${FLET_BIN_DIR}/flet-build"
}

# The Android wheels a bare Flet app installs, per ABI, so serious_python's pip needs no index.
fb_wheelhouse() {
  local abi short
  short="${FLET_PYTHON_VERSION%.*}"
  rm -rf "${FLET_HOME:?}/wheels"
  for abi in "${FB_ABIS[@]}"; do
    "${FB_PYTHON}" -m pip download --quiet --disable-pip-version-check --only-binary :all: \
      --platform "android_24_${abi//-/_}" --python-version "${short}" --implementation cp --abi "cp${short//./}" \
      --extra-index-url https://pypi.flet.dev --require-hashes -r "${FB_HERE}/flet-build-android-wheels.requirements.txt" \
      -d "${FLET_HOME}/wheels"
  done
}

# The major of the JDK that JAVA_HOME names, which the shim hands to Flet's exact-version check.
fb_jdk_major() {
  local out
  out="$("${JAVA_HOME:?}/bin/javac" -version 2>&1)" || { echo "ERROR: ${JAVA_HOME}/bin/javac does not run" >&2; return 1; }
  out="${out#javac }"
  printf '%s' "${out%%.*}"
}

# libpython and a PyO3 config per ABI, so a PyO3 module cross-builds without Python headers.
fb_stage_python() {
  local abi dir lib listing tarball
  for abi in "${FB_ABIS[@]}"; do
    dir="${ANDROID_PAYLOAD_DIR}/python/${abi}"
    tarball="${FLET_CACHE_DIR}/python-build/v${FLET_PYTHON_VERSION}/python-android-dart-${FLET_PYTHON_VERSION}-${abi}.tar.gz"
    rm -rf "${dir:?}"
    mkdir -p "${dir}/lib"
    # Listed whole first: grep -m1 in a pipe closed it under tar, whose SIGPIPE pipefail reported as a missing lib.
    listing="$(tar -tzf "${tarball}")" || { echo "ERROR: ${tarball##*/} does not list" >&2; return 1; }
    lib="$(grep -m1 -E "(^|/)libpython${FLET_PYTHON_VERSION%.*}\.so$" <<< "${listing}")" \
      || { echo "ERROR: ${tarball##*/} carries no libpython${FLET_PYTHON_VERSION%.*}.so" >&2; return 1; }
    tar -xzf "${tarball}" -C "${dir}/lib" --strip-components="$(tr -cd / <<< "${lib}" | wc -c)" "${lib}"
    python3 -I "${FB_HERE}/flet-build-toolchain.py" pyo3-config --lib-dir "${dir}/lib" \
      --python "${FLET_PYTHON_VERSION%.*}" --out "${dir}/pyo3-config.txt"
  done
  if command -v rustup >/dev/null 2>&1; then
    for abi in "${FB_ABIS[@]}"; do rustup target add "$(fb_rust_target "${abi}")"; done
  fi
}

# One stub `flet build apk` for both ABIs fills Flutter's, pub's, Gradle's and pip's caches.
fb_warm() {
  local app apk
  app="$(mktemp -d)"
  printf '[project]\nname = "fletwarm"\nversion = "0.1.0"\nrequires-python = ">=3.12"\ndependencies = ["flet==%s"]\n[tool.flet]\norg = "dev.kataglyphis"\n' \
    "${FLET_BUILD_VERSION}" > "${app}/pyproject.toml"
  printf 'import flet as ft\nft.run(lambda page: page.add(ft.Text("warm")))\n' > "${app}/main.py"
  # serious_python resolves the app before flet's doctor step would fetch sky_engine.
  "${FLUTTER_ROOT}/bin/flutter" --suppress-analytics precache --android --no-ios --no-web --no-linux --no-macos \
    --no-windows --no-fuchsia
  # No daemon may outlive the RUN that started it.
  (cd "${app}" && env GRADLE_OPTS=-Dorg.gradle.daemon=false 'ORG_GRADLE_PROJECT_kotlin.compiler.execution.strategy=in-process' \
    "${FLET_BIN_DIR}/flet-build" build apk --yes --no-rich-output --arch "${FB_ABIS[@]}")
  apk="$(find "${app}/build/apk" -name '*.apk' | head -1)"
  [ -n "${apk}" ] || { echo "ERROR: the warm build produced no APK" >&2; return 1; }
  local abi_args=()
  for abi in "${FB_ABIS[@]}"; do abi_args+=(--abi "${abi}"); done
  python3 -I "${FB_HERE}/flet-build-toolchain.py" apk-abis --apk "${apk}" --python "${FLET_PYTHON_VERSION%.*}" "${abi_args[@]}"
  rm -rf "${app:?}"
  # Rebuilt on demand offline, and the wrapper zips are dead once unpacked.
  rm -rf "${GRADLE_USER_HOME:?}/daemon" "${GRADLE_USER_HOME}/caches/build-cache-1"
  if [ -d "${GRADLE_USER_HOME}/wrapper/dists" ]; then
    find "${GRADLE_USER_HOME}/wrapper/dists" -name '*.zip' -delete
  fi
}

# <arch>: why this image gets no Flet build, or nothing when it gets one.
fb_off_reason() {
  if [ "$1" != amd64 ]; then
    echo "the image ships an Android SDK on amd64 only"
  elif [ -f "${ANDROID_PAYLOAD_DIR}/.android-payload-off" ]; then
    echo "this image ships no Android SDK (.android-payload-off)"
  fi
}

main() {
  local arch off
  # shellcheck source=/dev/null
  source "${TR_CORE_DIR}/downloads.sh"
  # shellcheck source=/dev/null
  source "${TR_CORE_DIR}/load-versions-env.sh"
  load_versions_env "${VERSIONS_ENV}"
  arch="${FB_ARCH:-$(dpkg --print-architecture)}"
  fb_hand_over
  off="$(fb_off_reason "${arch}")"
  if [ -n "${off}" ]; then
    fb_record_off "${off}" "${arch}"
    echo "NOTE: no Flet Android build on ${arch}: ${off}"
    return 0
  fi
  [ -x "${FLUTTER_ROOT}/bin/flutter" ] || { echo "ERROR: no ${FLUTTER_ROOT}/bin/flutter; flet build needs the image's Flutter" >&2; return 1; }
  : "${FLET_BUILD_VERSION:?}" "${FLET_PYTHON_BUILD_DATE:?}" "${FLET_PYTHON_VERSION:?}" "${FLET_DART_BRIDGE_VERSION:?}"
  : "${FLET_HOST_PYTHON_BUILD_DATE:?}" "${FLET_BUILD_TEMPLATE_SHA256:?}" "${FLET_HOST_PYTHON_SHA256:?}"
  : "${FLET_PYTHON_BUILD_MANIFEST_SHA256:?}"
  rm -f "${ANDROID_PAYLOAD_DIR}/.flet-build-off"
  export FLET_CACHE_DIR GRADLE_USER_HOME PUB_CACHE
  fb_seed_cache
  fb_install_cli
  fb_wheelhouse
  fb_stage_python
  [ "${FB_SKIP_WARM}" = 1 ] || fb_warm
  # The warm build's precache wrote root-owned files into the Flutter tree uid 1001 must own.
  fb_hand_over "${FLUTTER_ROOT}"
  echo "OK: flet-build ${FLET_BUILD_VERSION} on Flutter ${FLUTTER_VERSION}, JDK $(fb_jdk_major), ABIs ${FB_ABIS[*]}"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@"
fi
