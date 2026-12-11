#!/usr/bin/env bash
# Pins cross-python.sh's arch guard, host-path gating and the target pkg-config order; no libcamera build, and not what meson links.
set -euo pipefail
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
{ read -r repo; read -r work; } < <(t_suite_init "$@")
t_needs readelf

# A complete 64-byte ELF64 header (readelf -h needs all of it); $1 is e_machine's low byte in octal (363 = RISC-V, 076 = x86-64).
elf_with_machine() {
  { printf '\177ELF\002\001\001\000'; head -c 8 /dev/zero; printf '\003\000'; printf "\\$1"; printf '\000'
    printf '\001\000\000\000'; head -c 24 /dev/zero; head -c 4 /dev/zero; printf '\100\000'; head -c 4 /dev/zero; printf '\100\000'; head -c 4 /dev/zero; }
}

stage="${work}/stage"
mkdir -p "${stage}/riscv64/usr/local/lib" "${stage}/amd64/usr/local/lib"
elf_with_machine 363 > "${stage}/riscv64/usr/local/lib/libpython3.15.so"
elf_with_machine 076 > "${stage}/amd64/usr/local/lib/libpython3.15.so"

export BUILD_MODE=cross TARGET_ARCH=riscv64 TARGETARCH=riscv64 BUILDARCH=amd64 PYTHON_MAJOR_MINOR=3.15
export PYTHON_CROSS_STAGE_ROOT="${stage}" PYTHON_CROSS_ACTIVE_ROOT="${work}/no-active"
# shellcheck disable=SC1091
source "${repo}/linux/scripts/01-core/cross-env.sh"

t_case "cross: the target libpython under the target stage is found"
t_assert_eq "${stage}/riscv64/usr/local/lib/libpython3.15.so" "$(cross_target_python_library)"

elf_with_machine 076 > "${stage}/riscv64/usr/local/lib/libpython3.15.so"
t_case "cross: an x86-64 libpython at the target root is rejected"
t_assert_eq "" "$(cross_target_python_library 2>/dev/null || true)"

export PYTHON_CROSS_STAGE_ROOT="${work}/empty"
t_case "cross: a missing target root never falls back to the build host's libpython"
t_assert_eq "" "$(cross_target_python_library 2>/dev/null || true)"
export PYTHON_CROSS_STAGE_ROOT="${stage}"

mkdir -p "${work}/host-include"
t_case "cross: a build-host include dir is never a target include dir"
t_assert_eq "" "$(_resolve_first_path -d "host:${work}/host-include")"

t_case "native: a build-host include dir is still used"
t_assert_eq "${work}/host-include" "$(export BUILD_MODE=native; _resolve_first_path -d "host:${work}/host-include")"

t_case "native: a staged libpython is taken without the arch check"
t_assert_eq "${stage}/amd64/usr/local/lib/libpython3.15.so" "$(export BUILD_MODE=native TARGET_ARCH=amd64 TARGETARCH=amd64; cross_target_python_library)"

mkdir -p "${stage}/riscv64/usr/local/lib/pkgconfig"
meson_libdir="$(cross_meson_pkg_config_libdir_python_first riscv64-linux-gnu 2>/dev/null || true)"
t_case "cross: the target Python's pkg-config dir leads the meson pkg-config list"
t_assert_eq "${stage}/riscv64/usr/local/lib/pkgconfig" "${meson_libdir%%:*}"

t_case "cross: the build host's pkg-config dir stays in the list behind the target one"
t_assert_eq "/usr/local/lib/pkgconfig" "$(printf '%s\n' "${meson_libdir//:/$'\n'}" | grep -x -F '/usr/local/lib/pkgconfig')"

t_summary
