#!/usr/bin/env bash
# What 06-packaging's source builds call from 01-core, stubbed for an amd64 build host: _ARCH is the target, CALLS the record.

arch_oci() { printf "%s" "${_ARCH}"; }
build_arch_oci() { printf amd64; }
arch_deb_multiarch_triplet_for() { printf "%s-linux-gnu" "$1"; }
resolve_host_compiler_for_lang() { [ "$1" = c ] && printf /usr/bin/gcc || printf /usr/bin/g++; }
setup_linux_cross_env() { export CC=riscv64-linux-gnu-gcc CXX=riscv64-linux-gnu-g++; }
compiler_cache_launcher_env() { :; }
compiler_cache_launcher() { printf /l/sccache-launcher.sh; }
append_cmake_compiler_cache_pin() { local -n _a=$1; _a+=("-DCMAKE_CXX_COMPILER_LAUNCHER=$2"); }
cmake_assert_compiler_cache_pin() { printf "PIN %s %s\n" "$1" "$2" >> "${CALLS}"; }
readelf() { printf "  Machine:                           %s\n" "${FAKE_MACHINE:-RISC-V}"; }
