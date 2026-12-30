#!/usr/bin/env bash
# shellcheck shell=bash
# What the browser builds share: Emscripten at the pin ONNX Runtime Web is built with, without the image's own toolchain settings. See docs/web-ai-runtimes.md § Emscripten

# shellcheck source=../onnxruntime/build/lib/emsdk-pin.sh
source "$(dirname "${BASH_SOURCE[0]}")/../onnxruntime/build/lib/emsdk-pin.sh"

# <what> <out dir> <work dir>: makes both folders; 1 on a host the pinned Emscripten does not run on.
web_build_wanted() {
  # The final stage's COPY fails on a missing folder, so it exists even where nothing is built.
  mkdir -p "$2" "$3"
  [ "$(uname -m)" != x86_64 ] || return 0
  info "No $1 here: the pinned Emscripten is for x86_64, and the files are the same on every arch"
  return 1
}

# <dir>: the pinned emsdk, installed from verified archives. The pins must be loaded.
web_fetch_emsdk() {
  retry 3 10 "emsdk git clone" clone_or_update_repo "${EMSDK_REPO:-https://github.com/emscripten-core/emsdk.git}" "$1" "${ORT_EMSDK_COMMIT}" || return 1
  ort_emsdk_install "$1"
}

# The image's own toolchain settings, a foreign arch's above all, would reach Emscripten through CMake.
web_clear_native_env() {
  local name
  for name in $(compgen -e); do
    case "${name}" in
      CC|CXX|CPP|AR|AS|LD|NM|RANLIB|STRIP|OBJCOPY|CFLAGS|CXXFLAGS|CPPFLAGS|LDFLAGS|PKG_CONFIG*|CMAKE_*) unset "${name}" ;;
    esac
  done
}

# <emsdk dir>: emcc on PATH, its clang calls and CMake's behind the hub's compiler cache.
web_emscripten_env() {
  web_clear_native_env
  compiler_cache_launcher_env || return $?
  EM_COMPILER_WRAPPER="$(compiler_cache_launcher)" || return $?
  export EM_COMPILER_WRAPPER CMAKE_GENERATOR=Ninja
  export CMAKE_C_COMPILER_LAUNCHER="${EM_COMPILER_WRAPPER}" CMAKE_CXX_COMPILER_LAUNCHER="${EM_COMPILER_WRAPPER}"
  set +u
  # shellcheck disable=SC1091
  source "$1/emsdk_env.sh" || return $?
  set -u
}

# <build dir> <target> <out dir> <file under the build dir>...: builds it and installs the files, never those of a failed build.
web_build_install() {
  local build="$1" file
  cmake --build "${build}" --target "$2" --parallel "$(media_jobs)" || return $?
  for file in "${@:4}"; do
    install -D -m 644 -t "$3" "${build}/${file}" || return $?
  done
}

# <version> <licence file> <out dir>: what every engine's folder says about itself.
web_install_version() {
  printf '%s\n' "$1" > "$3/VERSION" || return $?
  install -m 644 "$2" "$3/LICENSE"
}
