#!/usr/bin/env bash
# Intel's NPU user space at INTEL_NPU_DRIVER_VERSION on amd64; sourced by setup-package-image.sh: docs/linux-accelerator-images.md#intels-npu-user-space

# The two debs a container loads; intel-fw-npu is firmware the host kernel reads, the ddeb only debug symbols.
INTEL_NPU_DRIVER_DEBS="intel-level-zero-npu intel-driver-compiler-npu"
# What OpenVINO's NPU plugin dlopens: Level Zero's NPU driver and the driver's compiler.
INTEL_NPU_DRIVER_FILES="/usr/lib/x86_64-linux-gnu/libze_intel_npu.so.1 /usr/lib/x86_64-linux-gnu/libopenvino_intel_npu_compiler.so"

# <version> <build> <ubuntu version>: the release tarball for that Ubuntu.
intel_npu_driver_url() {
  printf 'https://github.com/intel/linux-npu-driver/releases/download/v%s/linux-npu-driver-v%s.%s-ubuntu%s.tar.gz' "$1" "$1" "$2" "${3//./}"
}

# The three pins, refused when empty or malformed: a missing one would install an unverified driver.
intel_npu_driver_pins_ok() {
  pin_format_ok INTEL_NPU_DRIVER_VERSION '^[0-9]+\.[0-9]+\.[0-9]+$' 'a release' || return 1
  pin_format_ok INTEL_NPU_DRIVER_BUILD '^[0-9]{8}-[0-9]+$' 'a <date>-<run> build id' || return 1
  pin_format_ok INTEL_NPU_DRIVER_SHA256 '^[0-9a-f]{64}$' 'a 64-hex sha256'
}

# <dir>: the debs INTEL_NPU_DRIVER_DEBS names, one line each, or a named failure for the first one missing.
intel_npu_driver_debs() {
  local name deb
  for name in ${INTEL_NPU_DRIVER_DEBS}; do
    deb="$(find "$1" -maxdepth 2 -name "${name}_${INTEL_NPU_DRIVER_VERSION}.*_amd64.deb" | head -n 1)"
    [ -n "${deb}" ] || { echo "ERROR: the NPU driver tarball has no ${name}_${INTEL_NPU_DRIVER_VERSION}.*_amd64.deb" >&2; return 1; }
    printf '%s\n' "${deb}"
  done
}

# [machine]: on x86-64, the verified tarball's two debs through apt (it pulls libtbb12 for the compiler) and every file the plugin loads present.
install_intel_npu_driver() {
  local machine="${1:-}" work f rc=0
  local -a debs=()
  [ -n "${machine}" ] || machine="$(uname -m)"
  [ "${machine}" = x86_64 ] || { echo "NOTE: Intel publishes the NPU driver for x86-64 only; none on ${machine}"; return 0; }
  intel_npu_driver_pins_ok || return 1
  work="$(mktemp -d)"
  download_verified_file "$(intel_npu_driver_url "${INTEL_NPU_DRIVER_VERSION}" "${INTEL_NPU_DRIVER_BUILD}" "${UBUNTU_VERSION:?}")" \
    "${INTEL_NPU_DRIVER_SHA256}" "${work}/npu.tar.gz" && tar -xzf "${work}/npu.tar.gz" -C "${work}" || rc=1
  [ "${rc}" -ne 0 ] || mapfile -t debs < <(intel_npu_driver_debs "${work}")
  [ "${rc}" -ne 0 ] || [ "${#debs[@]}" -eq 2 ] || rc=1
  [ "${rc}" -ne 0 ] || apt-get install -y --no-install-recommends "${debs[@]}" || rc=1
  rm -rf "${work}"
  [ "${rc}" -eq 0 ] || { echo "ERROR: Intel NPU driver ${INTEL_NPU_DRIVER_VERSION} did not install" >&2; return 1; }
  for f in ${INTEL_NPU_DRIVER_FILES}; do [ -e "${f}" ] || { echo "ERROR: the NPU driver installed no ${f}" >&2; rc=1; }; done
  [ "${rc}" -eq 0 ] || return 1
  echo "OK: Intel NPU driver ${INTEL_NPU_DRIVER_VERSION} (${INTEL_NPU_DRIVER_BUILD})"
}
