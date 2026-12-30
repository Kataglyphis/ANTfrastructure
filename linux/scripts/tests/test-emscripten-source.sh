#!/usr/bin/env bash
# 06-packaging/emscripten-source.sh offline, git, cmake and readelf stubbed; see docs/web-ai-runtimes.md § Emscripten
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SUBJECT="${TESTS_DIR}/../06-packaging/emscripten-source.sh"
_LLVM="$(printf 'a%.0s' {1..40})"
_BINARYEN="$(printf 'b%.0s' {1..40})"

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT

# <target arch>: ems_produce on an amd64 build host, every tool recorded; FAKE_* turn one of them wrong.
_run() {
  rm -rf "${_work}/out" "${_work}/calls"
  RC=0
  OUT="$(bash -c 'source "$1"
    CALLS="$2/calls"; _ARCH="$3"; source "${1%/*}/../tests/source-build-stubs.sh"
    _program() { mkdir -p "$2/out/bin"; printf "#!/bin/sh\n" > "$2/out/bin/$1"; chmod +x "$2/out/bin/$1"; }
    cmake() {
      printf "CMAKE %s\n" "$*" >> "${CALLS}"
      case "$*" in *install-distribution*) _program clang "${WORK}" ;; "--install "*) _program wasm-opt "${WORK}" ;; esac
    }
    git() {
      case "$*" in
        init*) mkdir -p "${@: -1}" ;;
        *fetch*) printf "FETCH %s %s\n" "${@: -2:1}" "${@: -1}" >> "${CALLS}"; printf "%s" "${@: -1}" > "$2/head" ;;
        *rev-parse*) printf "%s\n" "${FAKE_HEAD:-$(cat "$2/head")}" ;;
      esac
    }
    bash() { printf "BASH %s\n" "${*##*/}" >> "${CALLS}"; }
    WORK="$2" SLS_CORE_DIR=/core SLS_JOBS=4 TMPDIR="$2" ORT_EMSDK_VERSION=4.0.23 ORT_EMSDK_LLVM_COMMIT="$4" ORT_EMSDK_BINARYEN_COMMIT="$5"
    ems_produce "$2/out"' _ "${SUBJECT}" "${_work}" "$1" "${_LLVM}" "${BINARYEN-${_BINARYEN}}" 2>&1)" || RC=$?
  CALLS="$(cat "${_work}/calls" 2>/dev/null)"
}

t_case "an arch with upstream's archive gets a marker and compiles nothing"
for _a in amd64 arm64; do
  _run "${_a}"
  t_assert_eq 0 "${RC}" "${OUT}"
  t_assert_eq "reason=Emscripten publishes a ${_a} Linux archive" "$(cat "${_work}/out/.emscripten-archive")"
  t_assert_eq "" "${CALLS}" "${_a}: no fetch, no compile"
done

t_case "riscv64 builds both programs' pinned commits for itself, the table generators for the build host"
_run riscv64
t_assert_eq 0 "${RC}" "${OUT}"
t_assert_contains "${CALLS}" "FETCH https://github.com/llvm/llvm-project.git ${_LLVM}"
t_assert_contains "${CALLS}" "FETCH https://github.com/WebAssembly/binaryen.git ${_BINARYEN}"
_host="$(printf '%s\n' "${CALLS}" | grep 'CMAKE -S .*/llvm-host ')"
_target="$(printf '%s\n' "${CALLS}" | grep 'CMAKE -S .*/llvm-build ')"
t_assert_contains "${_host}" "-DCMAKE_C_COMPILER=/usr/bin/gcc -DCMAKE_CXX_COMPILER=/usr/bin/g++"
t_assert_contains "${CALLS}" "--target llvm-tblgen llvm-min-tblgen clang-tblgen"
t_assert_contains "${_target}" "-DCMAKE_C_COMPILER=riscv64-linux-gnu-gcc -DCMAKE_CXX_COMPILER=riscv64-linux-gnu-g++"
t_assert_contains "${_target}" "/llvm-host/bin"
t_assert_contains "${_target}" "-DLLVM_TARGETS_TO_BUILD=WebAssembly"
t_assert_contains "${_target}" "-DLLVM_HOST_TRIPLE=riscv64-linux-gnu"
t_assert_contains "$(printf '%s\n' "${CALLS}" | grep 'CMAKE -S .*/binaryen-build ')" "-DCMAKE_CXX_COMPILER=riscv64-linux-gnu-g++"
t_assert_eq $'PIN llvm-host\nPIN llvm-build\nPIN binaryen-build' "$(printf '%s\n' "${CALLS}" | sed -n 's#^PIN .*/\([a-z-]*\) /l/sccache-launcher.sh$#PIN \1#p')" "every configure is gated on the cache launcher"
t_assert_eq "BASH apply-patch.sh 001-gcc16-directory-iterator-stub.patch binaryen" "$(printf '%s\n' "${CALLS}" | grep '^BASH')" "GCC 16 cannot link the pinned Binaryen without it"
t_assert_eq "version=4.0.23
llvm=${_LLVM}
binaryen=${_BINARYEN}
arch=riscv64" "$(cat "${_work}/out/.emscripten-source")"

t_case "a source that is not the pinned commit, a program for another machine, or a missing pin fails the stage"
FAKE_HEAD=deadbeef _run riscv64
t_assert_eq 1 "${RC}"
t_assert_contains "${OUT}" "https://github.com/llvm/llvm-project.git gave deadbeef, the pin is ${_LLVM}"
FAKE_MACHINE='Advanced Micro Devices X86-64' _run riscv64
t_assert_eq 1 "${RC}"
t_assert_contains "${OUT}" "bin/clang is a 'Advanced Micro Devices X86-64' ELF, not RISC-V"
t_assert_fails test -e "${_work}/out/.emscripten-source"
BINARYEN='' _run riscv64
t_assert_eq 1 "${RC}"
t_assert_contains "${OUT}" "ORT_EMSDK_LLVM_COMMIT and ORT_EMSDK_BINARYEN_COMMIT must both be pinned"

t_summary
