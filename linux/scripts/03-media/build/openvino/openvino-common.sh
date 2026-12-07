#!/usr/bin/env bash
# The OpenVINO prefix contract the build, the plugin EP and FFmpeg share; sourced, sets no shell options.

# The archive layout cmake --install gives on x86-64; the plugin EP's CMake and FFmpeg's probe both read it.
OPENVINO_LIBDIR_REL="runtime/lib/intel64"

# Both pins, refused when empty or malformed: a moved tag never stands in for the commit.
openvino_pins_ok() {
  pin_format_ok OPENVINO_VERSION '^[0-9]{4}\.[0-9]+\.[0-9]+$' 'a release tag' || return 1
  pin_format_ok OPENVINO_COMMIT '^[0-9a-f]{40}$' 'a full commit'
}

openvino_commit_pin() {
  openvino_pins_ok || return 1
  printf '%s' "${OPENVINO_COMMIT}"
}

# <dir> <commit>: the checkout is the pinned commit, whatever the remote served.
openvino_assert_head() {
  local head
  head="$(git -C "$1" rev-parse HEAD 2>/dev/null || true)"
  [ "${head}" = "$2" ] || { echo "ERROR: OpenVINO checkout is at ${head:-<unreadable>}, not the pinned $2" >&2; return 1; }
}

# <src> <build> <prefix> <array name>: every network fetch off (system TBB, no prebuilt NPU compiler, FetchContent disconnected), CPU, GPU and NPU on.
openvino_cmake_args() {
  local -n _oca_out="$4"
  _oca_out=(-S "$1" -B "$2" -G Ninja -DCMAKE_BUILD_TYPE=Release "-DCMAKE_INSTALL_PREFIX=$3"
    -DENABLE_INTEL_CPU=ON -DENABLE_INTEL_GPU=ON -DENABLE_INTEL_NPU=ON -DENABLE_INTEL_NPU_COMPILER=OFF
    -DTHREADING=TBB -DENABLE_SYSTEM_TBB=ON -DENABLE_TBBBIND_2_5=OFF -DENABLE_SYSTEM_OPENCL=ON
    -DENABLE_SYSTEM_PUGIXML=OFF -DENABLE_SYSTEM_PROTOBUF=OFF -DENABLE_SYSTEM_FLATBUFFERS=OFF -DENABLE_SYSTEM_SNAPPY=OFF -DENABLE_SYSTEM_LEVEL_ZERO=OFF
    -DENABLE_PYTHON=OFF -DENABLE_WHEEL=OFF -DENABLE_JS=OFF -DENABLE_SAMPLES=OFF -DENABLE_TESTS=OFF -DENABLE_TEMPLATE=OFF
    -DENABLE_OV_JAX_FRONTEND=OFF -DENABLE_DOCS=OFF -DENABLE_NCC_STYLE=OFF -DENABLE_CLANG_FORMAT=OFF -DENABLE_CPPLINT=OFF -DENABLE_MLIR_FOR_GPU=OFF
    -DENABLE_PKGCONFIG_GEN=ON -DFETCHCONTENT_FULLY_DISCONNECTED=ON -DCMAKE_COMPILE_WARNING_AS_ERROR=OFF)
}

# The files every consumer of the prefix reads: the runtime and C API, the three device plugins, the ONNX and IR frontends, the CMake package and openvino.pc.
openvino_required_files() {
  local lib="${OPENVINO_LIBDIR_REL}"
  printf '%s\n' "${lib}/libopenvino.so" "${lib}/libopenvino_c.so" \
    "${lib}/libopenvino_intel_cpu_plugin.so" "${lib}/libopenvino_intel_gpu_plugin.so" "${lib}/libopenvino_intel_npu_plugin.so" \
    "${lib}/libopenvino_onnx_frontend.so" "${lib}/libopenvino_ir_frontend.so.${OPENVINO_VERSION}" \
    "${lib}/pkgconfig/openvino.pc" runtime/cmake/OpenVINOConfig.cmake runtime/include/openvino/openvino.hpp \
    runtime/include/openvino/c/openvino.h licenses/LICENSE provenance.txt
}

# <prefix>: each OpenVINO library openvino.pc links is installed; one it names but never installs fails FFmpeg's link check.
openvino_pc_libs_ok() {
  local lib="$1/${OPENVINO_LIBDIR_REL}" l rc=0
  for l in $(sed -n 's/^Libs: //p' "${lib}/pkgconfig/openvino.pc" 2>/dev/null); do
    case "${l}" in
      -lopenvino*) [ -e "${lib}/lib${l#-l}.so" ] || { echo "ERROR: openvino.pc links ${l}, which ${lib} does not hold" >&2; rc=1; } ;;
    esac
  done
  return "${rc}"
}

# <prefix>: every required file present, openvino.pc at OPENVINO_VERSION and linking only what is installed; each miss is printed.
openvino_verify_install() {
  local prefix="$1" f rc=0
  while IFS= read -r f; do
    [ -e "${prefix}/${f}" ] || { echo "ERROR: ${prefix}/${f} is missing" >&2; rc=1; }
  done < <(openvino_required_files)
  grep -Fx "Version: ${OPENVINO_VERSION}" "${prefix}/${OPENVINO_LIBDIR_REL}/pkgconfig/openvino.pc" >/dev/null 2>&1 \
    || { echo "ERROR: ${prefix}'s openvino.pc does not report ${OPENVINO_VERSION}" >&2; rc=1; }
  openvino_pc_libs_ok "${prefix}" || rc=1
  return "${rc}"
}
