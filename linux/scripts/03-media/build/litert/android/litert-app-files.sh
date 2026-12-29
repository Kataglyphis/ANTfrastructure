#!/usr/bin/env bash
# LiteRT has no install rule for what an app links, so libLiteRt.so and the C API's headers are placed here.
# shellcheck disable=SC2034 # LITERT_APP_LIB_TARGET is read by build-android.sh's ninja call
LITERT_APP_LIB_TARGET=litert_runtime_c_api_shared_lib

# <litert-root> <build-dir> <prefix> <strip-tool>: the unstripped library is mostly debug info.
litert_install_app_files() {
    local src="${1:?LiteRT source root required}" build="${2:?build dir required}"
    local prefix="${3:?install prefix required}" strip_tool="${4:?strip tool required}"
    local lib="${build}/c/libLiteRt.so" config="include/litert/build_common/build_config.h" wanted
    for wanted in "${lib}" "${build}/${config}" "${src}/litert/c/litert_environment.h"; do
        [ -f "${wanted}" ] || { printf 'FATAL: LiteRT: %s is missing, so no app could link this tree\n' "${wanted}" >&2; return 1; }
    done
    mkdir -p "${prefix}/lib" "${prefix}/include/litert/build_common" || return 1
    "${strip_tool}" --strip-unneeded -o "${prefix}/lib/libLiteRt.so" "${lib}" || return 1
    # The C API includes tflite's C headers; its C++ API would also need Abseil, so it stays out.
    (cd "${src}" && find litert/c tflite/c tflite/core/c tflite/core/async/c -name '*.h' \
        -exec cp --parents -t "${prefix}/include" {} +) || return 1
    cp "${build}/${config}" "${prefix}/${config}"
}
