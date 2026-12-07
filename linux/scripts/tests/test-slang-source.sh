#!/usr/bin/env bash
# 06-packaging/slang-source.sh offline, git, cmake and readelf stubbed; see docs/consumer-image-contract.md#slangc-and-googletest
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SUBJECT="${TESTS_DIR}/../06-packaging/slang-source.sh"

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT

# <target arch> <snippet>: the producer's functions on an amd64 build host, every tool recorded in CALLS.
_run() {
  bash -c 'source "$1"
    CALLS="$2/calls"; : > "${CALLS}"
    _ARCH="$3"; arch_oci() { printf "%s" "${_ARCH}"; }
    build_arch_oci() { printf amd64; }
    arch_deb_multiarch_triplet_for() { printf "%s-linux-gnu" "$1"; }
    resolve_host_compiler_for_lang() { [ "$1" = c ] && printf /usr/bin/gcc || printf /usr/bin/g++; }
    setup_linux_cross_env() { export CC=riscv64-linux-gnu-gcc CXX=riscv64-linux-gnu-g++; }
    compiler_cache_launcher_env() { :; }
    compiler_cache_launcher() { printf /l/sccache-launcher.sh; }
    append_cmake_compiler_cache_pin() { local -n _a=$1; _a+=("-DCMAKE_CXX_COMPILER_LAUNCHER=$2"); }
    cmake_assert_compiler_cache_pin() { printf "PIN %s %s\n" "$1" "$2" >> "${CALLS}"; }
    cmake() {
      printf "CMAKE %s\n" "$*" >> "${CALLS}"
      if [ "$1" = --install ]; then mkdir -p "$4/bin" "$4/lib"; : > "$4/bin/slangc"; chmod +x "$4/bin/slangc"; : > "$4/lib/libslang-llvm.so"; fi
      return 0
    }
    git() {
      case "$1" in
        clone) printf "GIT %s\n" "$*" >> "${CALLS}"; mkdir -p "${@: -1}" ;;
        -C) printf "%s\n" "${FAKE_HEAD:-2cce5d213fa58ffe76336bd99a29a209e4ad1843}" ;;
      esac
    }
    readelf() { printf "  Machine:                           %s\n" "${FAKE_MACHINE:-RISC-V}"; }
    SLANG_VERSION=2026.23.1 SLANG_SOURCE_COMMIT=2cce5d213fa58ffe76336bd99a29a209e4ad1843
    SLANG_LINUX_X86_64_SHA256=x SLANG_LINUX_AARCH64_SHA256=y SLS_JOBS=4 TMPDIR="$2"
    eval "$4"' _ "${SUBJECT}" "${_work}" "$1" "$2" 2>&1
}

t_case "an arch with a pinned release asset gets a marker and compiles nothing"
for _a in amd64 arm64; do
  _out="$(_run "${_a}" 'sls_produce "$2/out-$3"; cat "$2/out-$3/.slang-release"; cat "${CALLS}"')"
  t_assert_contains "${_out}" "reason=Slang publishes a ${_a} Linux build" "${_a}"
  t_assert_eq 0 "$(printf '%s\n' "${_out}" | grep -c -e '^CMAKE' -e '^GIT' || true)" "${_a}: no clone, no compile"
done

t_case "the release decision is the SHA256 pin, so an arch loses its release with its pin (mutation)"
_out="$(_run arm64 'unset SLANG_LINUX_AARCH64_SHA256; sls_has_release arm64 && echo RELEASE || echo SOURCE')"
t_assert_contains "${_out}" "SOURCE"
_out="$(_run riscv64 'sls_has_release riscv64 && echo RELEASE || echo SOURCE')"
t_assert_contains "${_out}" "SOURCE"

t_case "riscv64 cross-builds the pinned tag against the build host's generators and stamps the result"
_out="$(_run riscv64 'sls_produce "$2/out"; cat "$2/out/.slang-source"; ls "$2/out/lib"; cat "${CALLS}"')"
t_assert_contains "${_out}" "OK: slang-source: slangc 2026.23.1 (2cce5d213fa58ffe76336bd99a29a209e4ad1843) built for riscv64"
t_assert_contains "${_out}" "GIT clone --quiet --depth 1 --branch v2026.23.1 --recurse-submodules"
t_assert_contains "${_out}" "-DCMAKE_C_COMPILER=/usr/bin/gcc -DCMAKE_CXX_COMPILER=/usr/bin/g++" "the generators use the host compiler"
t_assert_contains "${_out}" "--target all-generators"
t_assert_contains "${_out}" "-DCMAKE_C_COMPILER=riscv64-linux-gnu-gcc -DCMAKE_CXX_COMPILER=riscv64-linux-gnu-g++" "the target uses the cross compiler"
t_assert_contains "${_out}" "-DCMAKE_SYSTEM_PROCESSOR=riscv64"
t_assert_contains "${_out}" "/generators/bin"
t_assert_contains "${_out}" "-DSLANG_SLANG_LLVM_FLAVOR=DISABLE"
t_assert_contains "${_out}" "-DCMAKE_CXX_COMPILER_LAUNCHER=/l/sccache-launcher.sh" "both configures compile through the cache"
t_assert_eq 2 "$(printf '%s\n' "${_out}" | grep -c '^PIN .* /l/sccache-launcher.sh' || true)" "each configure is gated on its launcher"
t_assert_contains "${_out}" $'version=2026.23.1\ncommit=2cce5d213fa58ffe76336bd99a29a209e4ad1843\narch=riscv64\nbuilt_by=amd64'
t_assert_eq 0 "$(printf '%s\n' "${_out}" | grep -c '^libslang-llvm.so$' || true)" "no LLVM library ships"

t_case "a tag that moved off the pinned commit, or a slangc of the wrong arch, fails the stage (mutation)"
_rc=0; _out="$(FAKE_HEAD=deadbeef _run riscv64 'sls_produce "$2/out2"')" || _rc=$?
t_assert_contains "${_out}" "v2026.23.1 is commit deadbeef, the pin is SLANG_SOURCE_COMMIT=2cce5d213fa58ffe76336bd99a29a209e4ad1843"
t_assert_eq 1 "${_rc}"
_rc=0; _out="$(FAKE_MACHINE='Advanced Micro Devices X86-64' _run riscv64 'sls_produce "$2/out3"')" || _rc=$?
t_assert_contains "${_out}" "bin/slangc is a 'Advanced Micro Devices X86-64' ELF, not RISC-V"
t_assert_eq 1 "${_rc}"

t_case "a native build host compiles once, with no generators pass"
_out="$(_run amd64 'unset SLANG_LINUX_X86_64_SHA256; FAKE_MACHINE="Advanced Micro Devices X86-64" sls_produce "$2/out4"; cat "${CALLS}"')"
t_assert_contains "${_out}" "built for amd64"
t_assert_eq 0 "$(printf '%s\n' "${_out}" | grep -c 'all-generators' || true)" "no generators build"

t_summary
