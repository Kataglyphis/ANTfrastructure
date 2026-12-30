#!/usr/bin/env bash
# 06-packaging/install-emscripten.sh offline, on fake archives of the pinned release; see docs/web-ai-runtimes.md § Emscripten
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-scope: fixtures
SUBJECT="${TESTS_DIR}/../06-packaging/install-emscripten.sh"
DOCKERFILES="${TESTS_DIR}/../.."

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT

# <file> <e_machine>: a program that is only an ELF header.
_elf() {
  mkdir -p "$(dirname "$1")"
  python3 -I -c 'import sys; open(sys.argv[1], "wb").write(b"\x7fELF" + bytes(14) + int(sys.argv[2]).to_bytes(2, "little") + bytes(12))' "$1" "$2"
  chmod +x "$1"
}

_TOOLS="clang clang++ wasm-ld llvm-ar llvm-nm llvm-objcopy wasm-opt wasm-emscripten-finalize wasm-metadce"

# <archive name> <e_machine> <version>: upstream's layout, its closure compiler always x64.
_archive() {
  local root="${_work}/rel/install" tool
  rm -rf "${_work}/rel"
  for tool in ${_TOOLS}; do _elf "${root}/bin/${tool}" "$2"; done
  _elf "${root}/emscripten/node_modules/google-closure-compiler-linux/compiler" 62
  mkdir -p "${root}/emscripten/test" "${root}/emscripten/cache" "${root}/lib/clang/22"
  : > "${root}/emscripten/test/huge"
  : > "${root}/emscripten/cache/libc.a"
  printf '%s-git\n' "$3" > "${root}/emscripten/emscripten-version.txt"
  tar -cJf "${_work}/$1" -C "${_work}/rel" install
}

# <arch> [NAME=value...]: a full run whose downloads come from the fakes; the URL and sha256 it asked for are printed.
_run() {
  local arch="$1"
  shift
  rm -rf "${_work}/out"
  RC=0
  OUT="$(env EMI_ARCH="${arch}" EMI_PREFIX="${_work}/out" EMI_SOURCE="${_work}/src" FAKES="${_work}" "$@" bash -c 'source "$1"
    source() { builtin source "$@"; case "$1" in */downloads.sh) download_verified_cached() { echo "FETCH $1 $2"; cp "${FAKES}/${1##*/}" "$3"; } ;; esac; }
    main' _ "${SUBJECT}" 2>&1)" || RC=$?
}
_pin() { sed -n "s/^$1=//p" "${TESTS_DIR}/../01-core/versions.env" | head -1; }
_VER="$(_pin ORT_EMSDK_VERSION)"
_archive wasm-binaries.tar.xz 62 "${_VER}"
_archive wasm-binaries-arm64.tar.xz 183 "${_VER}"

t_case "amd64 unpacks upstream's archive whole, but for its test suite, and points Emscripten at it"
_run amd64
t_assert_eq 0 "${RC}" "${OUT}"
t_assert_contains "${OUT}" "/$(_pin ORT_EMSDK_RELEASE)/wasm-binaries.tar.xz $(_pin ORT_EMSDK_WASM_BINARIES_LINUX_X64_SHA256)"
t_assert_contains "${OUT}" "OK: Emscripten ${_VER} for amd64"
t_assert_ok test -f "${_work}/out/emscripten/cache/libc.a"
t_assert_ok test -f "${_work}/out/emscripten/node_modules/google-closure-compiler-linux/compiler"
t_assert_fails test -e "${_work}/out/emscripten/test"
t_assert_eq "LLVM_ROOT = '${_work}/out/bin'
BINARYEN_ROOT = '${_work}/out'
NODE_JS = '/usr/local/bin/node'" "$(cat "${_work}/out/emscripten/.emscripten")"

t_case "arm64 takes its own archive and loses the x64 closure compiler, which has a Java twin"
_run arm64
t_assert_eq 0 "${RC}" "${OUT}"
t_assert_contains "${OUT}" "/wasm-binaries-arm64.tar.xz $(_pin ORT_EMSDK_WASM_BINARIES_LINUX_ARM64_SHA256)"
t_assert_contains "${OUT}" "NOTE: dropped"
t_assert_fails test -e "${_work}/out/emscripten/node_modules/google-closure-compiler-linux/compiler"

t_case "an archive of another release, one without a tool, or with programs of another machine stops the stage"
_archive wasm-binaries.tar.xz 62 9.9.9
_run amd64
t_assert_eq 1 "${RC}"
t_assert_contains "${OUT}" "the archive holds Emscripten '9.9.9-git', the pin is ORT_EMSDK_VERSION=${_VER}"
_archive wasm-binaries.tar.xz 183 "${_VER}"
_run amd64
t_assert_eq 1 "${RC}"
t_assert_contains "${OUT}" "foreign: bin"
t_assert_contains "${OUT}" "the tree holds programs that do not run on amd64"
_TOOLS="${_TOOLS/wasm-opt /}" _archive wasm-binaries.tar.xz 62 "${_VER}"
_run amd64
t_assert_eq 1 "${RC}"
t_assert_contains "${OUT}" "bin/wasm-opt is missing"

# <binaryen commit>: the android stage's tree.
_source_build() {
  local tool
  rm -rf "${_work}/src"
  for tool in ${_TOOLS}; do _elf "${_work}/src/bin/${tool}" 243; done
  printf 'version=%s\nllvm=%s\nbinaryen=%s\narch=riscv64\n' "${_VER}" "$(_pin ORT_EMSDK_LLVM_COMMIT)" "$1" > "${_work}/src/.emscripten-source"
}

t_case "riscv64 takes the archive's scripts and libraries, and our Clang and Binaryen"
_archive wasm-binaries.tar.xz 62 "${_VER}"
_source_build "$(_pin ORT_EMSDK_BINARYEN_COMMIT)"
_run riscv64
t_assert_eq 0 "${RC}" "${OUT}"
t_assert_ok test -f "${_work}/out/emscripten/cache/libc.a"
t_assert_eq "$(sha256sum < "${_work}/src/bin/clang")" "$(sha256sum < "${_work}/out/bin/clang")"
t_assert_fails test -e "${_work}/out/lib/clang/22"

t_case "riscv64 without a source build, or with one of other commits, stops the stage"
_source_build 0000000000000000000000000000000000000000
_run riscv64
t_assert_eq 1 "${RC}"
t_assert_contains "${OUT}" "binaryen=0000000000000000000000000000000000000000 arch=riscv64', the pins are 'version=${_VER}"
rm -rf "${_work}/src"
_run riscv64
t_assert_eq 1 "${RC}"
t_assert_contains "${OUT}" "Emscripten publishes no riscv64 Linux archive"

t_case "the image takes the tree owned by its user, whose emcc writes new library variants, and finds it last on PATH"
t_assert_contains "$(cat "${DOCKERFILES}/Dockerfile.package")" 'COPY --link --chown=${RUNTIME_UID}:${RUNTIME_UID} --from=emscripten-src /opt/emscripten /opt/emscripten'
t_assert_contains "$(cat "${DOCKERFILES}/Dockerfile.package")" 'ENV PATH="${PATH}:/opt/emscripten/emscripten"'
t_assert_contains "$(cat "${DOCKERFILES}/Dockerfile.android")" 'COPY --link --from=emscripten-source /opt/emscripten-source /opt/emscripten-source'

t_case "the contract probe reads the version from the line the released emcc prints"
_expr="$(sed -n "s/.*emcc --version.*sed -n '\\(.*\\)')\".*/\\1/p" "${TESTS_DIR}/../06-packaging/runtime-consumer-contract.sh")"
t_assert_eq 4.0.23 "$(printf 'emcc (Emscripten gcc/clang-like replacement + linker emulating GNU ld) 4.0.23-git (7a5d93b5)\n' | sed -n "${_expr}")"

t_summary
