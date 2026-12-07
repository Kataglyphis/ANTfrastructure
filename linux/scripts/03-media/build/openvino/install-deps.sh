#!/usr/bin/env bash
# OpenVINO's build dependencies, amd64 only: TBB and the OpenCL headers come from Ubuntu, everything else from the pinned submodules.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../../core/common.sh"
media_install_deps_init "${SCRIPT_DIR}"

if [ "$(cross_target_arch)" != amd64 ]; then
  echo "Skipping OpenVINO deps (amd64 only, target $(cross_target_arch))"
  exit 0
fi

install_deps_preamble build-essential cmake git pkg-config ninja-build
install_target_packages libtbb-dev opencl-c-headers opencl-clhpp-headers ocl-icd-opencl-dev
