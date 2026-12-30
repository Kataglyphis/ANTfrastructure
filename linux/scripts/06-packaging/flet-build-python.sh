#!/usr/bin/env bash
# Sourced by install-flet-build.sh: CPython at PYTHON_VERSION and Flet's Dart bridge, built from source for each Android ABI. docs/android-python.md#how-it-is-built

FB_PYTHON_LIBS=(BZIP2 LIBFFI OPENSSL SQLITE XZ ZSTD)
# CPython's build leaves out an extension module it cannot build and still succeeds, so these are checked.
FB_PYTHON_MODULES=(_bz2 _ctypes _decimal _hashlib _lzma _sqlite3 _ssl _zstd)
# The API level of the android_24 wheels, not the image's ANDROID_API_LEVEL.
FB_PYTHON_API=24

# <url> <sha256> <dir>: a verified source archive, unpacked without its top directory.
fb_unpack() {
  mkdir -p "$3"
  fb_fetch "$1" "$2" "$3.tar.gz"
  tar -xzf "$3.tar.gz" -C "$3" --strip-components=1
}

# <work dir>: CPython's source, and the libraries its Android tooling unpacks, each against its pin.
fb_python_sources() {
  local lib tag abi file asked pinned=""
  fb_unpack "https://www.python.org/ftp/python/${PYTHON_VERSION}/Python-${PYTHON_VERSION}.tgz" "${PYTHON_TGZ_SHA256:?}" "$1/cpython"
  for lib in "${FB_PYTHON_LIBS[@]}"; do
    tag="$(fb_pin "CPYTHON_ANDROID_DEP_${lib}_TAG")"
    pinned+="${tag} "
    for abi in "${FB_ABIS[@]}"; do
      file="${tag}-$(fb_triplet "${abi}").tar.gz"
      fb_fetch "https://github.com/beeware/cpython-android-source-deps/releases/download/${tag}/${file}" \
        "$(fb_pin "CPYTHON_ANDROID_DEP_${lib}_$(fb_abi_key "${abi}")_SHA256")" "$1/deps/${file}"
    done
  done
  # A library that CPython asks for and no pin names would be downloaded unchecked.
  asked="$(sed -nE 's/^ *"([a-z0-9]+-[0-9.]+-[0-9]+)",?$/\1/p' "$1/cpython/Platforms/Android/__main__.py" | LC_ALL=C sort | tr '\n' ' ')"
  pinned="$(tr ' ' '\n' <<< "${pinned% }" | LC_ALL=C sort | tr '\n' ' ')"
  [ "${asked}" = "${pinned}" ] \
    || { echo "ERROR: CPython ${PYTHON_VERSION} asks for '${asked% }', versions.env pins '${pinned% }' (CPYTHON_ANDROID_DEP_*)" >&2; return 1; }
}

# <work dir>: CPython for this machine, then for each ABI, with CPython's own Android tooling.
fb_compile_python() {
  local abi ndk
  # The tooling looks under ANDROID_HOME for the NDK version it names itself, and would install that one.
  ndk="$(sed -n 's/^ndk_version=//p' "$1/cpython/Platforms/Android/android-env.sh" | head -1)"
  mkdir -p "$1/sdk/ndk"
  ln -sfn "${ANDROID_NDK_HOME:?}" "$1/sdk/ndk/${ndk:?}"
  (
    cd "$1/cpython" || exit 1
    # GNU make puts TARGET_ARCH into its own compile rule, and an image from before CON379 exports it.
    unset TARGET_ARCH
    export ANDROID_HOME="$1/sdk" ANDROID_API_LEVEL="${FB_PYTHON_API}" CACHE_DIR="$1/deps"
    "${FB_PYTHON}" Platforms/Android configure-build
    "${FB_PYTHON}" Platforms/Android make-build
    for abi in "${FB_ABIS[@]}"; do
      # 3.15 builds its bundled libmpdec only when asked; without one there is no _decimal.
      "${FB_PYTHON}" Platforms/Android configure-host "$(fb_triplet "${abi}")" -- --with-system-libmpdec=no
      "${FB_PYTHON}" Platforms/Android make-host "$(fb_triplet "${abi}")"
    done
  )
}

# <work dir>: the archive serious_python unpacks and the Dart bridge, per ABI, where the build looks for them.
fb_pack_python() {
  local tools="$1/python-build/android" abi prefix module args=()
  local dist="${FLET_CACHE_DIR}/python-build/v${PYTHON_VERSION}" bridge="${FLET_CACHE_DIR}/dart-bridge/v${FLET_DART_BRIDGE_VERSION}"
  fb_unpack "https://github.com/flet-dev/python-build/archive/refs/tags/${FLET_PYTHON_BUILD_DATE}.tar.gz" \
    "${FLET_PYTHON_BUILD_SOURCE_SHA256:?}" "$1/python-build"
  fb_unpack "https://github.com/flet-dev/dart-bridge/archive/refs/tags/v${FLET_DART_BRIDGE_VERSION}.tar.gz" \
    "${FLET_DART_BRIDGE_SOURCE_SHA256:?}" "$1/dart-bridge"
  mkdir -p "$1/bin" "${dist}" "${bridge}"
  # package-for-dart.sh compiles the standard library with the python3.X on PATH, which must be this very version.
  printf '#!/bin/sh\nexec "%s" "$@"\n' "$1/cpython/cross-build/build/python" > "$1/bin/python${PYTHON_VERSION%.*}"
  chmod 755 "$1/bin/python${PYTHON_VERSION%.*}"
  for module in "${FB_PYTHON_MODULES[@]}"; do args+=(--module "${module}"); done
  for abi in "${FB_ABIS[@]}"; do
    prefix="$1/cpython/cross-build/$(fb_triplet "${abi}")/prefix"
    mkdir -p "${tools}/install/android/${abi}"
    ln -sfn "${prefix}" "${tools}/install/android/${abi}/python-${PYTHON_VERSION}"
    (cd "${tools}" && PATH="$1/bin:${PATH}" NDK_HOME="${ANDROID_NDK_HOME}" bash ./package-for-dart.sh install "${PYTHON_VERSION}" "${abi}") \
      > "$1/pack-${abi}.log" 2>&1 || { tail -20 "$1/pack-${abi}.log" >&2; return 1; }
    cp "${tools}/dist/python-android-dart-${PYTHON_VERSION}-${abi}.tar.gz" "${dist}/"
    NDK_HOME="${ANDROID_NDK_HOME}" bash "$1/dart-bridge/android/build.sh" "${prefix}" "${abi}" "${bridge}"
    python3 -I "${FB_HERE}/flet-build-toolchain.py" python-dist --python "${PYTHON_VERSION%.*}" \
      --tarball "${dist}/python-android-dart-${PYTHON_VERSION}-${abi}.tar.gz" "${args[@]}"
  done
}

fb_own_python() {
  local work
  work="$(mktemp -d)"
  fb_python_sources "${work}"
  fb_compile_python "${work}"
  fb_pack_python "${work}"
  rm -rf "${work:?}"
  # serious_python packs an app with a Python of the same minor, and wants its pip.
  rm -rf "${FLET_HOME:?}/host-python"
  "${FB_PYTHON}" -m venv "${FLET_HOME}/host-python"
}

# serious_python compiles its list of Python versions in, so the cached packages get the manifest's row too.
fb_version_tables() {
  local package version
  version="$(unzip -p "${FLET_CACHE_DIR}/build-template/v${FLET_BUILD_VERSION}/flet-build-template.zip" '*/pubspec.yaml' \
    | sed -nE 's/^  serious_python: *([0-9.]+)$/\1/p')"
  [ -n "${version}" ] || { echo "ERROR: Flet's template pins no serious_python version" >&2; return 1; }
  for package in serious_python serious_python_android; do
    "${FLUTTER_ROOT}/bin/dart" pub cache add "${package}" --version "${version}"
  done
  python3 -I "${FB_HERE}/flet-build-toolchain.py" python-tables --manifest "${FLET_CACHE_DIR}/python-build/manifest.json" \
    --pub-cache "${PUB_CACHE}" --version "${version}"
}
