#!/usr/bin/env bash
# OpenVINO at OPENVINO_VERSION/OPENVINO_COMMIT from source into /opt/openvino, amd64 only: docs/linux-accelerator-images.md#openvino-and-its-onnx-runtime-plugin
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../../core/common.sh"
media_common_init "${SCRIPT_DIR}"
# shellcheck source=openvino-common.sh
source "${SCRIPT_DIR}/openvino-common.sh"

OPENVINO_PREFIX="${OPENVINO_PREFIX:-/opt/openvino}"
# /var/tmp, not the RUN's tmpfs: the source with its submodules and the build tree take well over 10 GB.
OPENVINO_WORK_DIR="${OPENVINO_WORK_DIR:-/var/tmp/openvino-build}"
OPENVINO_REPO="${OPENVINO_REPO:-https://github.com/openvinotoolkit/openvino.git}"

# <dir>: the pinned commit and its recursive submodules, whose commits the superproject pins.
openvino_fetch() {
  local dir="$1" commit
  commit="$(openvino_commit_pin)" || return 1
  retry 3 10 "OpenVINO git clone" clone_or_update_repo "${OPENVINO_REPO}" "${dir}" "${commit}" || return 1
  openvino_assert_head "${dir}" "${commit}" || return 1
  retry 3 10 "OpenVINO submodules" git -C "${dir}" submodule update -q --init --recursive --depth 1 --jobs 8 || return 1
}

# Configure, build and install; the launcher pin is asserted after configure, as every chain CMake build does.
openvino_compile() {
  local src="$1" build="$2" launcher
  local -a args=()
  openvino_cmake_args "${src}" "${build}" "${OPENVINO_PREFIX}" args
  append_cmake_cache_linker_args args || return $?
  launcher="${CMAKE_COMPILER_CACHE_PIN:-}"
  if cross_build_is_active; then append_cmake_cross_args args; fi
  info ">>> OpenVINO ${OPENVINO_VERSION} ($(openvino_commit_pin | cut -c1-12)): ${NPROC} jobs into ${OPENVINO_PREFIX}"
  cmake "${args[@]}"
  cmake_assert_compiler_cache_pin "${build}" "${launcher}"
  cmake --build "${build}" --parallel "${NPROC}"
  rm -rf "${OPENVINO_PREFIX}"
  cmake --install "${build}"
}

# Licence texts and the provenance line beside the install.
openvino_stage_notices() {
  local src="$1"
  mkdir -p "${OPENVINO_PREFIX}/licenses"
  cp -a "${src}/LICENSE" "${src}/licensing/"*.txt "${OPENVINO_PREFIX}/licenses/"
  printf 'openvino %s %s\n' "${OPENVINO_VERSION}" "$(openvino_commit_pin)" > "${OPENVINO_PREFIX}/provenance.txt"
}

main() {
  if [ "$(cross_target_arch)" != amd64 ]; then
    mkdir -p "${OPENVINO_PREFIX}"
    echo "Skipping OpenVINO (amd64 only, target $(cross_target_arch))"
    return 0
  fi
  openvino_pins_ok || die "OpenVINO pins are missing or malformed"
  NPROC="$(media_jobs)"
  openvino_fetch "${OPENVINO_WORK_DIR}/src" || die "OpenVINO ${OPENVINO_VERSION} source fetch failed"
  openvino_compile "${OPENVINO_WORK_DIR}/src" "${OPENVINO_WORK_DIR}/build"
  openvino_stage_notices "${OPENVINO_WORK_DIR}/src"
  openvino_verify_install "${OPENVINO_PREFIX}" || die "the OpenVINO install under ${OPENVINO_PREFIX} is incomplete"
  rm -rf "${OPENVINO_WORK_DIR}"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@"
fi
