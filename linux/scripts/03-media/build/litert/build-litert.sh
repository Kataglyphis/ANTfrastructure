#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../../core/common.sh"
media_common_init "${SCRIPT_DIR}"
# shellcheck source=linux/scripts/03-media/build/litert/litert-wheel.sh
source "${SCRIPT_DIR}/litert-wheel.sh"

case "${1:-}" in
  -h|--help)
    echo "Usage: $0 [version]"
    echo ""
    echo "Build and install LiteRT (TensorFlow Lite) from source."
    echo ""
    echo "Arguments:"
    echo "  version  LiteRT release tag (default: v2.3.0 or \$LITERT_VERSION)"
    echo ""
    echo "Environment:"
    echo "  LITERT_PREFIX   Install prefix (default: /usr/local)"
    echo "  BUILD_TYPE      Release | Debug (default: Release)"
    echo "  FORCE_REBUILD=1 Force rebuild even if already installed"
    echo "  USE_CCACHE      Compile through sccache (default: true)"
    echo "  USE_LLD         Use lld linker (default: true)"
    exit 0
    ;;
esac

LITERT_VERSION="${LITERT_VERSION:-${1:-v2.3.0}}"
: "${LITERT_SRC:=${TMPDIR:-/tmp}/litert-$$}"
: "${LITERT_PREFIX:=/usr/local}"
: "${BUILD_TYPE:=Release}"
# torch_cpu TUs peak near 4 GB per cc1plus, twice what media_jobs budgets; see docs/build-parallelism-memory-tuning.md
: "${NPROC:=$(compute_cpp_heavy_jobs "" 2>/dev/null || media_jobs)}"
: "${SKIP_DEP_INSTALL:=false}"

setup_host_python_with_major_minor

info Building LiteRT ${LITERT_VERSION}
info Using JOBS=${NPROC}
info Install prefix: ${LITERT_PREFIX}

fetch_litert() {
    info Fetching LiteRT ${LITERT_VERSION} source...
    retry 3 10 "LiteRT git clone" clone_or_update_repo "https://github.com/google-ai-edge/LiteRT.git" "${LITERT_SRC}" "${LITERT_VERSION}"
    cd "${LITERT_SRC}"
    info "LiteRT version: $(git describe --tags 2>/dev/null || echo 'unknown')"
}

resolve_host_compiler() {
    local lang="$1"
    resolve_host_compiler_for_lang "${lang}"
}

resolve_litert_tflite_host_tools_dir() {
    local candidate=""

    for candidate in \
        "${LITERT_SRC}/host_flatc_build/_deps/flatbuffers-build" \
        "${LITERT_SRC}/litert/host_flatc_build/_deps/flatbuffers-build" \
        "${LITERT_SRC}/litert/cmake_build/flatbuffers-flatc/bin" \
        "${LITERT_SRC}/litert/cmake_build/_deps/flatbuffers-build"; do
        if [ -x "${candidate}/flatc" ]; then
            printf '%s' "${candidate}"
            return 0
        fi
    done

    candidate="$(command -v flatc 2>/dev/null || true)"
    if [ -n "${candidate}" ]; then
        dirname "${candidate}"
        return 0
    fi

    return 1
}

append_litert_preferred_cmake_compiler_args() {
  local -n out_args_ref=$1
  local native_clang=""
  local native_clangxx=""

  if cross_build_is_active; then
      return 0
  fi

  # GCC 16 ICEs in LiteRT's Samsung vendor code, so native builds prefer the toolchain image's Clang.
  if [ -x /usr/local/bin/clang ] && [ -x /usr/local/bin/clang++ ]; then
      native_clang="/usr/local/bin/clang"
      native_clangxx="/usr/local/bin/clang++"
  else
      native_clang="$(command -v clang 2>/dev/null || true)"
      native_clangxx="$(command -v clang++ 2>/dev/null || true)"
  fi

  if [ -n "${native_clang}" ] && [ -n "${native_clangxx}" ]; then
      out_args_ref+=(
          "-DCMAKE_C_COMPILER=${native_clang}"
          "-DCMAKE_CXX_COMPILER=${native_clangxx}"
          "-DCMAKE_ASM_COMPILER=${native_clang}"
          "-DCMAKE_C_FLAGS=-Wno-c2y-extensions"
          "-DCMAKE_CXX_FLAGS=-Wno-c2y-extensions"
      )
      info Using native Clang toolchain for LiteRT: ${native_clang} / ${native_clangxx}
      info Disabling Clang C2y extension pedantic errors for bundled googlebenchmark
  fi
}

append_litert_cache_linker_args() {
  append_cmake_cache_linker_args "$@" || return $?
}

# Shared with the android lane so neither loses eigen's fallback mirror.
# shellcheck source=android/litert-eigen-fetch.sh
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/android/litert-eigen-fetch.sh"

# Under android/ too, because Dockerfile.android COPYs only that dir.
# shellcheck source=android/litert-qairt-guard.sh
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/android/litert-qairt-guard.sh"
# shellcheck source=android/litert-tensor-examples.sh
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/android/litert-tensor-examples.sh"

litert_cross_wheel_platform_tag() {
    wheel_platform_tag_with_fallback required
}

# Must name the dir that directly HOLDS Qnn*.h; see docs/qnn-linux.md#qairt_headers_dir
_litert_qairt_include_dir() {
    local inc="${LITERT_QNN_HOME}/include/QNN"
    [ -f "${inc}/QnnLog.h" ] || err "LiteRT: ${inc}/QnnLog.h missing -- QAIRT layout moved; QAIRT_HEADERS_DIR must name the dir holding Qnn*.h"
    printf '%s\n' "${inc}"
}

# Upstream vendors the Samsung .cc/.h files but not the SDK header they include.
_litert_samsung_sdk_present() {
    local header
    header="$(find "${LITERT_SRC}" /usr/include /usr/local/include \
        -name graph_wrapper_api.h -print -quit 2>/dev/null)" || return 1
    if [ -n "${header}" ]; then return 0; fi
    return 1
}

_litert_disable_samsung_vendor() {
    local arch="${TARGET_ARCH:-${TARGETARCH:-amd64}}"
    info "Removing Samsung vendor sources to avoid GCC 16.1.0 ICE in cross builds (arch=${arch})"
    rm -rf "${LITERT_SRC}/litert/vendors/samsung" 2>/dev/null || true
    mkdir -p "${LITERT_SRC}/litert/vendors/samsung"
    cat > "${LITERT_SRC}/litert/vendors/samsung/CMakeLists.txt" <<CMAKE_EOF
message(STATUS "Samsung vendor disabled for ${arch}")
CMAKE_EOF
}

# Keeps the target toolchain env away from LiteRT's nested host-only flatc build.
_litert_configure_cross_host_flatbuffers() {
    local -n _lcf_args="$1"
    local host_cc="$2" host_cxx="$3"

    if command -v append_cmake_cross_archiver_args >/dev/null 2>&1; then
        append_cmake_cross_archiver_args _lcf_args resolve_cross_archive_tool
    fi

    # A leaked target toolchain, cache or linker env fails CMake's host compiler checks.
    unset CC CXX AR AS LD NM RANLIB STRIP OBJCOPY
    unset CMAKE_C_COMPILER_LAUNCHER CMAKE_CXX_COMPILER_LAUNCHER CMAKE_ASM_COMPILER_LAUNCHER
    unset CMAKE_EXE_LINKER_FLAGS CMAKE_SHARED_LINKER_FLAGS CMAKE_MODULE_LINKER_FLAGS
    unset LDFLAGS
    [ -z "${host_cc}" ]  || host_cc="$(prepare_host_compiler_wrapper "${host_cc}" host-gcc)"
    [ -z "${host_cxx}" ] || host_cxx="$(prepare_host_compiler_wrapper "${host_cxx}" host-g++)"
    info Using host C compiler for flatbuffers: ${host_cc:-unresolved}
    info Using host C++ compiler for flatbuffers: ${host_cxx:-unresolved}
    [ -z "${host_cc}" ]  || _lcf_args+=("-DLITERT_HOST_C_COMPILER=${host_cc}")
    [ -z "${host_cxx}" ] || _lcf_args+=("-DLITERT_HOST_CXX_COMPILER=${host_cxx}")
    info Using cross archive tool: ${cross_ar:-unresolved}
    info Using cross ranlib tool: ${cross_ranlib:-unresolved}
}

configure_litert() {
    info Configuring LiteRT build...

    litert_prune_tensor_examples "${LITERT_SRC}"
    cd "${LITERT_SRC}/litert"

    local host_cc host_cxx
    host_cc="$(resolve_host_compiler c)"
    host_cxx="$(resolve_host_compiler cxx)"

    local preset="default"
    [ "${BUILD_TYPE}" = "Debug" ] && preset="default-debug"
    info Using preset: ${preset}

    # ruy_profiler_instrumentation is absent in some submodule combinations, so keep ruy without its profiler.
    local cmake_args=(
        "-DCMAKE_POSITION_INDEPENDENT_CODE=ON"
        "-DRUY_PROFILER=0"
        "-DRUY_ENABLE_INSTRUMENTATION=OFF"
        "-DRUY_PROFILER_INSTRUMENTATION=OFF"
        "-DRUY_BUILD_TOOLS=OFF"
        "-DRUY_BUILD_TESTING=OFF"
        "-DCMAKE_INSTALL_PREFIX=${LITERT_PREFIX}"
        "-DCMAKE_INSTALL_LIBDIR=lib"
        "-DCMAKE_POLICY_VERSION_MINIMUM=${CMAKE_POLICY_VERSION_MINIMUM:-3.5}"
        "-DLITERT_AUTO_BUILD_TFLITE=ON"
        # The GPU delegate needs a target GPU driver at build time; only a staged QAIRT SDK turns NPU on.
        "-DLITERT_ENABLE_GPU=OFF"
        "-DLITERT_ENABLE_NPU=OFF"
        "-DTFLITE_ENABLE_XNNPACK=ON"
        "-DTFLITE_ENABLE_RUY=ON"
        "-DPython3_EXECUTABLE=${HOST_PYTHON_BIN}"
    )

    cmake_args+=("${LITERT_EIGEN_FETCH_FLAGS[@]}")

    # QAIRT_HEADERS_DIR, not NPU, is the Qualcomm switch; see docs/qnn-linux.md#what-is-real-and-what-was-invented
    litert_vendor_header_stub="${LITERT_SRC}/litert/.vendor-headers-absent"
    mkdir -p "${litert_vendor_header_stub}"
    # Upstream's NeuroPilot and LiteCore downloads skip when the header dir exists, so a stub keeps them off.
    cmake_args+=("-DNEUROPILOT_HEADERS_DIR=${litert_vendor_header_stub}"
                 "-DLITECORE_HEADERS_DIR=${litert_vendor_header_stub}")
    if [ -n "${LITERT_QNN_HOME:-}" ]; then
        local qairt_inc
        qairt_inc="$(_litert_qairt_include_dir)"
        info "LiteRT: Qualcomm dispatch ON (QAIRT headers from ${qairt_inc})"
        cmake_args+=("-DQAIRT_HEADERS_DIR=${qairt_inc}" "-DLITERT_ENABLE_NPU=ON")
    else
        # Any QAIRT_HEADERS_DIR force-enables Qualcomm, so patch out upstream's unhashed download instead.
        _litert_disable_qairt_header_download
    fi

    append_litert_preferred_cmake_compiler_args cmake_args
    if command -v append_cmake_cross_args >/dev/null 2>&1; then
        append_cmake_cross_args cmake_args
    fi

    # Cross GCC 16 ICEs on the Samsung vendor code, and native builds lack its unvendored SDK header.
    if cross_build_is_active || ! _litert_samsung_sdk_present; then
        _litert_disable_samsung_vendor
    fi

    if cross_build_is_active; then
        _litert_configure_cross_host_flatbuffers cmake_args "${host_cc}" "${host_cxx}"
    fi

    append_litert_cache_linker_args cmake_args

    info "LiteRT CMake args: ${cmake_args[*]}"
    cmake --preset "${preset}" "${cmake_args[@]}"
    cmake_assert_compiler_cache_pin "${LITERT_SRC}/litert/$(litert_build_subdir)" "${CMAKE_COMPILER_CACHE_PIN:-}" \
        || err "LiteRT does not compile through the compiler cache it was given"
}

litert_build_subdir() {
    [ "${BUILD_TYPE}" = "Debug" ] && printf 'cmake_build_debug' || printf 'cmake_build'
}

build_litert() {
    info Building LiteRT with ${NPROC} parallel jobs...

    cd "${LITERT_SRC}/litert"
    run_cmake_build_with_fallback "$(litert_build_subdir)" "${NPROC}"
}

# tensorflow/lite -> tflite/; since v2.3.0 a real tensorflow/lite holding only a bazel BUILD alias stands in its place.
_litert_link_tensorflow_lite() {
    local link="${LITERT_SRC}/tensorflow/lite" stray
    mkdir -p "${LITERT_SRC}/tensorflow"
    if [ -d "${link}" ] && [ ! -L "${link}" ]; then
        stray="$(find "${link}" -type f ! -name BUILD ! -name '*.bzl' -print -quit)"
        [ -z "${stray}" ] || err "${link} holds sources (${stray}), not just bazel files; refusing to replace it with the tflite link"
        rm -rf "${link:?}"
    fi
    ln -snf "${LITERT_SRC}/tflite" "${link}"
}

# The C API CMakeLists expects tensorflow/lite under TF_SOURCE_DIR, but LiteRT keeps it in tflite/.
_tflite_c_prepare_symlink() {
    info Creating tensorflow/lite symlink for C API build compatibility...
    _litert_link_tensorflow_lite
}

_tflite_c_cmake_args() {
    local -n _tca_args="$1"
    _tca_args=(
        "-DCMAKE_BUILD_TYPE=${BUILD_TYPE}"
        "-DCMAKE_INSTALL_PREFIX=${LITERT_PREFIX}"
        "-DCMAKE_INSTALL_LIBDIR=lib"
        "-DTFLITE_C_BUILD_SHARED_LIBS=ON"
        "-DTF_SOURCE_DIR=${LITERT_SRC}"
        "-DCMAKE_POSITION_INDEPENDENT_CODE=ON"
        "-DCMAKE_POLICY_VERSION_MINIMUM=${CMAKE_POLICY_VERSION_MINIMUM:-3.5}"
    )

    _tca_args+=("${LITERT_EIGEN_FETCH_FLAGS[@]}")

    append_litert_preferred_cmake_compiler_args _tca_args
    if command -v append_cmake_cross_args >/dev/null 2>&1; then
        append_cmake_cross_args _tca_args
    fi

    if cross_build_is_active; then
        local tflite_host_tools_dir
        tflite_host_tools_dir="$(resolve_litert_tflite_host_tools_dir || true)"
        if command -v append_cmake_cross_archiver_args >/dev/null 2>&1; then
            append_cmake_cross_archiver_args _tca_args resolve_cross_archive_tool
        fi
        if [ -z "${tflite_host_tools_dir}" ]; then
            err Could not resolve TFLite host tools directory containing flatc for cross build
        fi
        _tca_args+=("-DTFLITE_HOST_TOOLS_DIR=${tflite_host_tools_dir}")
        info Using TFLite host tools dir: ${tflite_host_tools_dir}
    fi

    append_litert_cache_linker_args _tca_args
}

# Some LiteRT revisions omit the C API install rule, hence the manual .so copy.
_tflite_c_install_and_verify() {
    local c_api_build="$1"
    info Installing TFLite C API...
    mkdir -p "${LITERT_PREFIX}/lib"
    if ! cmake --install .; then
        warn TFLite C API cmake install failed; falling back to manual library copy...
    fi
    find . -name "libtensorflowlite_c*.so*" -exec cp -av {} "${LITERT_PREFIX}/lib/" \; 2>/dev/null || true

    if [ -f "${LITERT_PREFIX}/lib/libtensorflowlite_c.so" ] || \
       ls "${c_api_build}"/libtensorflowlite_c*.so* 2>/dev/null; then
        info TFLite C API build complete - libtensorflowlite_c.so available
    else
        warn libtensorflowlite_c.so not found after build!
        info Checking build directory for any .so files:
        find "${c_api_build}" -name "*.so*" -ls 2>/dev/null || echo "No .so files found"
    fi
}

build_tflite_c_api() {
    info Building TensorFlow Lite C API library...

    local c_api_src="${LITERT_SRC}/tflite/c"
    if [ ! -d "${c_api_src}" ]; then
        warn TFLite C API source not found at ${c_api_src}; skipping C API build
        return 0
    fi

    _tflite_c_prepare_symlink

    local c_api_build="${LITERT_SRC}/tflite_c_build"
    mkdir -p "${c_api_build}"
    cd "${c_api_build}"

    local cmake_args=()
    _tflite_c_cmake_args cmake_args

    info Configuring TFLite C API...
    info C API source: ${c_api_src}
    info TF_SOURCE_DIR: ${LITERT_SRC}
    info Expected tensorflow/lite at: ${LITERT_SRC}/tensorflow/lite
    info "TFLite C API CMake args: ${cmake_args[*]}"
    ls -la "${LITERT_SRC}/tensorflow/lite" 2>/dev/null || warn tensorflow/lite symlink may not exist

    if ! cmake "${c_api_src}" "${cmake_args[@]}"; then
        err TFLite C API cmake configure failed!
        err This is required for GStreamer tflite plugin support.
        err Check the cmake output above for details.
    fi
    cmake_assert_compiler_cache_pin "${c_api_build}" "${CMAKE_COMPILER_CACHE_PIN:-}" \
        || err "the TFLite C API does not compile through the compiler cache it was given"

    info Building TFLite C API...
    run_cmake_build_with_fallback . "${NPROC}" || err "TFLite C API build failed!"

    _tflite_c_install_and_verify "${c_api_build}"
}

install_litert() {
    info Installing LiteRT to ${LITERT_PREFIX}...

    local build_dir; build_dir="${LITERT_SRC}/litert/$(litert_build_subdir)"

    cd "${LITERT_SRC}/litert"

    if ! cmake --build "${build_dir}" --target install; then
      warn "cmake --target install failed; using manual copy only"
    fi

    install_manual

    # The QNN delegate finds its backend libs on the library search path at runtime.
    if [ -n "${LITERT_QNN_HOME:-}" ]; then
        info "LiteRT: staging QNN backend libs beside ${LITERT_PREFIX}"
        stage_qnn_runtime "${LITERT_QNN_HOME}" "${LITERT_PREFIX}"
    fi

    ldconfig || true

    mkdir -p "${LITERT_PREFIX}/wheels"

    _litert_build_wheel
}

_install_manual_libs_and_symlinks() {
    local build_dir="$1" lib_dir="$2"

    info Copying shared libraries...
    find "${build_dir}" -name "*.so*" -exec cp -v {} "${lib_dir}/" \; 2>/dev/null || true

    info Copying static libraries...
    find "${build_dir}" -name "*.a" -exec cp -v {} "${lib_dir}/" \; 2>/dev/null || true

    # GStreamer links libtensorflow-lite, which LiteRT ships as libLiteRt.
    for lib in "${lib_dir}"/libLiteRt.so*; do
        [ -f "${lib}" ] || continue
        libname=$(basename "${lib}")
        tfname="${libname/libLiteRt/libtensorflow-lite}"
        ln -sf "${libname}" "${lib_dir}/${tfname}"
        info Created symlink: ${tfname} -> ${libname}
    done
}

_install_manual_headers() {
    local src_dir="$1" include_dir="$2"

    info "Copying headers (C++ and C API)..."
    cd "${src_dir}"

    # cpio needs --null to match find's -print0, or it copies only the first header.
    if [ -d "tensorflow/lite" ]; then
        info Found tensorflow/lite source layout...
        find tensorflow/lite -type f \( -name "*.h" -o -name "*.hpp" \) -print0 | cpio -pdm --null "${include_dir}/"
    elif [ -d "litert" ]; then
        info Found litert source layout...
        find litert -type f \( -name "*.h" -o -name "*.hpp" \) -print0 | cpio -pdm --null "${include_dir}/"
    fi

    # libcamera's awb_nn.cpp reaches these through the tensorflow/lite symlink below.
    info Copying tflite C++ compatibility headers...
    if [ -d "tflite" ]; then
        cp -Rv "tflite" "${include_dir}/" 2>/dev/null || true
        info tflite headers copied to ${include_dir}/tflite
    fi

    info Ensuring strict C API compatibility...
    if [ -d "litert/c" ]; then
        cp -Rv "litert/c" "${include_dir}/"
    else
        warn "litert/c headers not found in source tree; C API consumers may miss headers"
    fi

    # Consumers include <tensorflow/lite/...>, which LiteRT ships as tflite/.
    info Creating tensorflow/lite compat symlink...
    mkdir -p "${include_dir}/tensorflow"
    ln -sfn "../tflite" "${include_dir}/tensorflow/lite"
    info Created tensorflow/lite compatibility symlink

    if [ -f "${include_dir}/tensorflow/lite/interpreter.h" ]; then
        info Verified: tensorflow/lite/interpreter.h is accessible
    else
        warn tensorflow/lite/interpreter.h is NOT accessible via symlink!
        info Contents of ${include_dir}/tflite:
        ls -la "${include_dir}/tflite" 2>/dev/null || echo "  (directory not found)"
    fi
}

# Where CMake puts the FlatBuffers headers depends on the subproject name, so probe, then search.
_install_manual_flatbuffers() {
    local build_dir="$1" include_dir="$2"

    fb_found=0
    local _fbsrc
    for _fbsrc in "_deps/flatbuffers-src/include" "flatbuffers-flatc/include"; do
        if [ -d "${build_dir}/${_fbsrc}" ]; then
            info "Copying flatbuffers headers from ${_fbsrc}..."
            cp -Rv "${build_dir}/${_fbsrc}"/* "${include_dir}/" 2>/dev/null || true
            fb_found=1
        fi
    done
    if [ -d "${build_dir}/flatbuffers-flatc/include/flatbuffers" ]; then
        info Copying flatbuffers headers from flatbuffers-flatc/include/flatbuffers...
        mkdir -p "${include_dir}/flatbuffers" || true
        cp -Rv "${build_dir}/flatbuffers-flatc/include/flatbuffers"/* "${include_dir}/flatbuffers/" 2>/dev/null || true
        fb_found=1
    fi
    if [ "$fb_found" -eq 0 ]; then
        local fbheader fbdir
        if ! declare -F first_match_using >/dev/null; then
            printf 'ERROR: FlatBuffers header discovery requires first_match_using from guard-helpers.sh\n' >&2
            exit 1
        fi
        fbheader=$(
            _litert_header_caller_argv=("$@")
            _litert_header_find() {
                local -a _litert_header_exec_argv=("$@")
                set -- "${_litert_header_caller_argv[@]}"
                find "${_litert_header_exec_argv[@]}"
            }
            first_match_using _litert_header_find "${LITERT_SRC}/litert" -type f -path "*/flatbuffers/flatbuffers.h"
        )
        if [ -n "$fbheader" ]; then
            fbdir=$(dirname "$fbheader")
            info "Found flatbuffers header at $fbheader; copying from $fbdir..."
            mkdir -p "${include_dir}/flatbuffers" || true
            cp -Rv "$fbdir"/* "${include_dir}/flatbuffers/" 2>/dev/null || true
            fb_found=1
        fi
    fi
    if [ "$fb_found" -eq 0 ]; then
        warn "FlatBuffers headers not found in expected build locations; some targets may fail to compile"
    fi
}

# tflite/util.h includes absl/types/span.h, which the tflite headers do not ship.
_install_manual_abseil() {
    local include_dir="$1"
    if ! install_abseil_headers "${include_dir}"; then
        warn "Abseil headers not found; tflite-consuming targets (e.g. libcamera awb_nn) may fail to compile"
        if [ -f "${include_dir}/absl/types/span.h" ]; then
            info "Verified: absl/types/span.h is accessible"
        fi
    else
        info "Verified: absl/types/span.h is accessible"
    fi
}

_install_manual_pkgconfig() {
    local lib_dir="$1"

    mkdir -p "${lib_dir}/pkgconfig"

    local static_libs=""
    for lib in "${lib_dir}"/*.a; do
        [ -f "${lib}" ] || continue
        libname=$(basename "${lib}" .a)
        static_libs="${static_libs} -l${libname}"
    done

    generate_pkgconfig_file "${lib_dir}/pkgconfig/litert.pc" \
      "LiteRT" "Google LiteRT Runtime Library" \
      "${LITERT_VERSION}" "${LITERT_PREFIX}" \
      "-L\${libdir} -lLiteRt -ltensorflow-lite" \
      "-I\${includedir}"

    # The 9th argument is Libs.private; the empty 8th is Requires.
    generate_pkgconfig_file "${lib_dir}/pkgconfig/tensorflow-lite.pc" \
      "TensorFlow Lite" "TensorFlow Lite Library (via LiteRT)" \
      "${LITERT_VERSION}" "${LITERT_PREFIX}" \
      "-L\${libdir} -ltensorflow-lite" \
      "-I\${includedir}" \
      "" \
      "${static_libs} -lpthread -ldl"

    generate_pkgconfig_file "${lib_dir}/pkgconfig/tensorflowlite_c.pc" \
      "TensorFlow Lite C API" "TensorFlow Lite C API Library (via LiteRT)" \
      "${LITERT_VERSION}" "${LITERT_PREFIX}" \
      "-L\${libdir} -ltensorflowlite_c" \
      "-I\${includedir}" \
      "" \
      "-lpthread -ldl"
}

install_manual() {
    local build_dir; build_dir="${LITERT_SRC}/litert/$(litert_build_subdir)"

    local lib_dir="${LITERT_PREFIX}/lib"
    local include_dir="${LITERT_PREFIX}/include"

    mkdir -p "${lib_dir}"
    mkdir -p "${include_dir}"

    _install_manual_libs_and_symlinks "${build_dir}" "${lib_dir}"
    _install_manual_headers "${LITERT_SRC}" "${include_dir}"
    _install_manual_flatbuffers "${build_dir}" "${include_dir}"
    _install_manual_abseil "${include_dir}"
    _install_manual_pkgconfig "${lib_dir}"
}

verify_installation() {
    info Verifying LiteRT installation...

    local found_libs=false
    if ls "${LITERT_PREFIX}/lib"/*[Ll]ite[Rr]t* 2>/dev/null; then
        found_libs=true
    fi
    if ls "${LITERT_PREFIX}/lib"/*tensorflow* 2>/dev/null; then
        found_libs=true
    fi

    if [ "${found_libs}" = "false" ]; then
        warn No LiteRT/TensorFlow Lite libraries found in ${LITERT_PREFIX}/lib
        ls -la "${LITERT_PREFIX}/lib" 2>/dev/null || true
        return 1
    fi

    if [ -f "${LITERT_PREFIX}/lib/pkgconfig/litert.pc" ]; then
        info LiteRT pkg-config:
        cat "${LITERT_PREFIX}/lib/pkgconfig/litert.pc"
    fi

    if [ -f "${LITERT_PREFIX}/lib/pkgconfig/tensorflow-lite.pc" ]; then
        info TensorFlow Lite pkg-config:
        cat "${LITERT_PREFIX}/lib/pkgconfig/tensorflow-lite.pc"
    fi

    info LiteRT ${LITERT_VERSION} installed successfully
}

cleanup() {
    if [ "${KEEP_SOURCES:-0}" = "1" ]; then
        info "KEEP_SOURCES=1, skipping cleanup of ${LITERT_SRC}"
        return 0
    fi
    info Cleaning up...
    rm -rf "${LITERT_SRC}" || true
}

main() {
    if [ -d "${LITERT_PREFIX}/lib" ] && [ -f "${LITERT_PREFIX}/include/tflite/interpreter.h" ]; then
        if [ "${FORCE_REBUILD:-0}" != "1" ]; then
            info "LiteRT already installed at ${LITERT_PREFIX} (set FORCE_REBUILD=1 to force)"
            return 0
        fi
    fi

    info LiteRT build started
    fetch_litert
    # QNN is opt-in: without a staged QAIRT zip this stays empty and the flags are unchanged.
    if command -v resolve_qnn_sdk >/dev/null 2>&1; then
        LITERT_QNN_HOME="$(resolve_qnn_sdk)"
    fi
    configure_litert
    build_litert
    build_tflite_c_api
    install_litert
    # Only LiteRT's libs, since the prefix also holds libpython; before verify, so it checks the stripped libs.
    declare -F strip_media_libs >/dev/null 2>&1 \
        && strip_media_libs "${LITERT_PREFIX}/lib" \
            'libtensorflow-lite*.so*' 'libtensorflowlite_c*.so*' 'libtflite*.so*' || true
    verify_installation
    cleanup
    info LiteRT build complete
}

main "$@"
