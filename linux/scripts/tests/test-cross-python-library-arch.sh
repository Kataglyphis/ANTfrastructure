#!/usr/bin/env bash
# Pins cross-python.sh's arch guard, host-path gating and the target python .pc winning pkg-config; no libcamera build, and not what meson links.
set -euo pipefail
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
work="$(t_mktemp -d)"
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
source "${TESTS_DIR}/../01-core/cross-env.sh"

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

target_pc="${stage}/riscv64/usr/local/lib/pkgconfig"
host_pc="${work}/host-pkgconfig"
mkdir -p "${target_pc}" "${host_pc}"
for _d in "${target_pc}:target" "${host_pc}:host"; do
  printf 'Name: Python\nDescription: d\nVersion: 3.15\nLibs: -L/%s/lib\nCflags: -I/%s/include\n' "${_d##*:}" "${_d##*:}" > "${_d%%:*}/python-3.15.pc"
done

t_case "cross: the target Python's pkg-config dir leads PKG_CONFIG_PATH"
t_assert_eq "${target_pc}:${host_pc}" "$(PKG_CONFIG_PATH="${host_pc}"; cross_prepend_target_python_pkg_config_path; printf '%s' "${PKG_CONFIG_PATH}")"

t_case "cross: a second call does not duplicate the target dir"
t_assert_eq "${target_pc}:${host_pc}" "$(PKG_CONFIG_PATH="${host_pc}"; cross_prepend_target_python_pkg_config_path; cross_prepend_target_python_pkg_config_path; printf '%s' "${PKG_CONFIG_PATH}")"

t_case "cross: an unset PKG_CONFIG_PATH becomes the target dir alone"
t_assert_eq "${target_pc}" "$(unset PKG_CONFIG_PATH; cross_prepend_target_python_pkg_config_path; printf '%s' "${PKG_CONFIG_PATH}")"

if command -v pkg-config >/dev/null 2>&1; then
  t_case "pkg-config: PKG_CONFIG_PATH beats a target-first PKG_CONFIG_LIBDIR (the trap)"
  t_assert_eq "-I/host/include" "$(PKG_CONFIG_LIBDIR="${target_pc}:${host_pc}" PKG_CONFIG_PATH="${host_pc}" pkg-config --cflags python-3.15 | tr -d ' ')"

  t_case "pkg-config: after the prepend the target python .pc wins"
  t_assert_eq "-I/target/include" "$(export PKG_CONFIG_LIBDIR="${host_pc}" PKG_CONFIG_PATH="${host_pc}"; cross_prepend_target_python_pkg_config_path; pkg-config --cflags python-3.15 | tr -d ' ')"
fi

lc="${TESTS_DIR}/../03-media/build/libcamera/build-libcamera.sh"
prepend_line="$(grep -n -m1 -e '^[[:space:]]*cross_prepend_target_python_pkg_config_path$' "${lc}" | cut -d: -f1 || true)"
setup_line="$(grep -n -m1 -e 'meson setup "' "${lc}" | cut -d: -f1 || true)"
t_case "libcamera: the cross branch prepends the target python .pc dir before meson setup"
t_assert_eq "yes" "$([ -n "${prepend_line}" ] && [ -n "${setup_line}" ] && [ "${prepend_line}" -lt "${setup_line}" ] && echo yes || echo no)"

t_summary
