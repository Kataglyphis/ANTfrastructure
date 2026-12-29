#!/usr/bin/env bash
# 06-packaging/install-pinned-dev-tools.sh offline, with fake Slang and wasm-bindgen releases; see docs/consumer-image-contract.md#slangc-and-googletest
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SUBJECT="${TESTS_DIR}/../06-packaging/install-pinned-dev-tools.sh"

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT

# A release tarball whose slangc reports $1 and writes the targets a real one would.
_fake_slang() {
  rm -rf "${_work}/rel"
  mkdir -p "${_work}/rel/bin" "${_work}/rel/lib"
  : > "${_work}/rel/lib/libslang-llvm.so"
  printf '%s\n' '#!/usr/bin/env bash' "[ \"\$1\" = -version ] && { echo '$1'; exit 0; }" \
    'while [ $# -gt 0 ]; do case "$1" in -target) t="$2"; shift 2 ;; -o) o="$2"; shift 2 ;; *) shift ;; esac; done' \
    'if [ "$t" = wgsl ]; then echo "@compute fn main() {}" > "$o"; else printf "\003\002\043\007" > "$o"; fi' > "${_work}/rel/bin/slangc"
  chmod +x "${_work}/rel/bin/slangc"
  tar -czf "${_work}/slang.tar.gz" -C "${_work}/rel" .
}

# <arch> <snippet>: the installer's functions with downloads served from the fake tarball.
_run() {
  bash -c 'source "$1"
    pdt_die() { printf "DIE %s\n" "$*"; exit 1; }
    download_verified_cached() { cp "${FAKE_TARBALL}" "$3"; }
    PDT_SLANG_PREFIX="$2/opt/slang" SLANG_VERSION=2026.23.1 SLANG_LINUX_X86_64_SHA256=x SLANG_LINUX_AARCH64_SHA256=y
    eval "$4"' _ "${SUBJECT}" "${_work}" "$1" "$2" 2>&1
}

t_case "amd64 and arm64 install the release, drop the LLVM library and prove a WGSL and SPIR-V emit"
_fake_slang 2026.23.1
for _a in amd64 arm64; do
  _out="$(FAKE_TARBALL="${_work}/slang.tar.gz" _run "${_a}" 'pdt_install_slang "$3"; ls "${PDT_SLANG_PREFIX}/lib"')"
  t_assert_contains "${_out}" "OK: slangc 2026.23.1" "${_a}"
  t_assert_eq 0 "$(printf '%s\n' "${_out}" | grep -c libslang-llvm || true)" "${_a}: the 150 MB LLVM library is not shipped"
done

t_case "a slangc that is not the pin stops the build (mutation)"
_fake_slang 2026.17.0
_out="$(FAKE_TARBALL="${_work}/slang.tar.gz" _run amd64 'pdt_install_slang "$3"')"
t_assert_contains "${_out}" "DIE slangc reports '2026.17.0', the pin is SLANG_VERSION=2026.23.1"

# <stamp text>: the android stage's tree, its slangc the fake release's.
_fake_source() {
  rm -rf "${_work}/src-tree"
  mkdir -p "${_work}/src-tree"
  cp -a "${_work}/rel/." "${_work}/src-tree/"
  printf '%s\n' "$1" > "${_work}/src-tree/.slang-source"
}
_SRC_STAMP=$'version=2026.23.1\ncommit=2cce5d213fa58ffe76336bd99a29a209e4ad1843\narch=riscv64\nbuilt_by=amd64'

t_case "riscv64 installs the android stage's source build, downloads nothing and proves the emit"
_fake_slang 2026.23.1
_fake_source "${_SRC_STAMP}"
_out="$(FAKE_TARBALL=/nonexistent _run riscv64 'PDT_SLANG_SOURCE="$2/src-tree" SLANG_SOURCE_COMMIT=2cce5d213fa58ffe76336bd99a29a209e4ad1843
  pdt_install_slang "$3"; ls -A "${PDT_SLANG_PREFIX}"')"
t_assert_contains "${_out}" "OK: slangc 2026.23.1 built from source for riscv64"
t_assert_contains "${_out}" ".slang-source" "the stamp ships, so the image says where its slangc came from"

t_case "riscv64 without a source build, or with one of another pin, stops the build (mutation)"
_out="$(FAKE_TARBALL=/nonexistent _run riscv64 'PDT_SLANG_SOURCE="$2/none" SLANG_SOURCE_COMMIT=c pdt_install_slang "$3"')"
t_assert_contains "${_out}" "DIE Slang publishes no riscv64 Linux build and ${_work}/none holds no source build"
_fake_source "${_SRC_STAMP/commit=2cce5d21/commit=00000000}"
_out="$(FAKE_TARBALL=/nonexistent _run riscv64 'PDT_SLANG_SOURCE="$2/src-tree" SLANG_SOURCE_COMMIT=2cce5d213fa58ffe76336bd99a29a209e4ad1843
  pdt_install_slang "$3"')"
t_assert_contains "${_out}" "the pin is 'version=2026.23.1 commit=2cce5d213fa58ffe76336bd99a29a209e4ad1843 arch=riscv64'"

t_case "the googletest source lands under src with its VERSION, and a tarball without gtest.h is refused"
mkdir -p "${_work}/gt/googletest-1.18.0/googletest/include/gtest"
: > "${_work}/gt/googletest-1.18.0/CMakeLists.txt"
: > "${_work}/gt/googletest-1.18.0/googletest/include/gtest/gtest.h"
tar -czf "${_work}/gt.tar.gz" -C "${_work}/gt" googletest-1.18.0
_out="$(FAKE_TARBALL="${_work}/gt.tar.gz" _run amd64 'PDT_GOOGLETEST_DIR="$2/opt/gt" GOOGLETEST_VERSION=1.18.0 GOOGLETEST_SHA256=z
  pdt_install_googletest; cat "${PDT_GOOGLETEST_DIR}/VERSION"; ls "${PDT_GOOGLETEST_DIR}/src"')"
t_assert_contains "${_out}" "OK: googletest 1.18.0 source"
t_assert_contains "${_out}" "CMakeLists.txt"
rm "${_work}/gt/googletest-1.18.0/googletest/include/gtest/gtest.h"
tar -czf "${_work}/gt.tar.gz" -C "${_work}/gt" googletest-1.18.0
_out="$(FAKE_TARBALL="${_work}/gt.tar.gz" _run amd64 'PDT_GOOGLETEST_DIR="$2/opt/gt" GOOGLETEST_VERSION=1.18.0 GOOGLETEST_SHA256=z
  pdt_install_googletest')"
t_assert_contains "${_out}" "DIE googletest-1.18.0.tar.gz holds no CMake project with gtest/gtest.h"

# <version of the CLI> [version of the test runner]: upstream's archive, its tools under one versioned directory.
_fake_wasm_bindgen() {
  local top="${_work}/wb/wasm-bindgen-0.2.131-target" tool
  rm -rf "${_work}/wb" "${_work}/cargo"
  mkdir -p "${top}" "${_work}/cargo/bin"
  for tool in wasm-bindgen wasm-bindgen-test-runner wasm2es6js; do
    printf '#!/bin/sh\necho "%s %s"\n' "${tool}" "$1" > "${top}/${tool}"
  done
  printf '#!/bin/sh\necho "wasm-bindgen-test-runner %s"\n' "${2:-$1}" > "${top}/wasm-bindgen-test-runner"
  chmod +x "${top}"/*
  tar -czf "${_work}/wb.tar.gz" -C "${_work}/wb" wasm-bindgen-0.2.131-target
}
_WB='download_verified_cached() { printf "DL %s %s\n" "${1##*/}" "$2"; cp "${FAKE_TARBALL}" "$3"; }
  CARGO_HOME="$2/cargo" WASM_BINDGEN_VERSION=0.2.131 WASM_BINDGEN_LINUX_X86_64_SHA256=w1 WASM_BINDGEN_LINUX_AARCH64_SHA256=w2 WASM_BINDGEN_LINUX_RISCV64_SHA256=w3
  pdt_install_wasm_bindgen "$3"'
_wb_run() { TMPDIR="${_work}" FAKE_TARBALL="${_work}/wb.tar.gz" _run "$1" "${_WB}; ls \"\${CARGO_HOME}/bin\" | tr '\n' ' '"; }

t_case "every arch installs upstream's wasm-bindgen, with the test runner that a wasm test lane calls, at its own checksum"
for _a in "amd64 x86_64-unknown-linux-musl w1" "arm64 aarch64-unknown-linux-musl w2" "riscv64 riscv64gc-unknown-linux-gnu w3"; do
  read -r _arch _triple _sha <<< "${_a}"
  _fake_wasm_bindgen 0.2.131
  _out="$(_wb_run "${_arch}")"
  t_assert_contains "${_out}" "DL wasm-bindgen-0.2.131-${_triple}.tar.gz ${_sha}" "${_arch}"
  t_assert_contains "${_out}" "OK: wasm-bindgen 0.2.131 with its test runner" "${_arch}"
  t_assert_contains "${_out}" "wasm-bindgen wasm-bindgen-test-runner wasm2es6js" "${_arch}"
done
t_assert_contains "$(_wb_run s390x)" "DIE tool-pins.env has no WASM_BINDGEN_LINUX_S390X_SHA256"

t_case "cargo's record names the three tools beside what it held, so a cargo install of another release replaces them (mutation)"
_WB_ENTRY=$'"wasm-bindgen-cli 0.2.131 (registry+https://github.com/rust-lang/crates.io-index)" = [\n    "wasm-bindgen",\n    "wasm-bindgen-test-runner",\n    "wasm2es6js",\n]'
_fake_wasm_bindgen 0.2.131
_wb_run amd64 > /dev/null
t_assert_eq "[v1]"$'\n'"${_WB_ENTRY}" "$(cat "${_work}/cargo/.crates.toml")" "a CARGO_HOME without a record gets a new one"
_fake_wasm_bindgen 0.2.131
printf '[v1]\n"cargo-c 0.10.28 (registry+x)" = [\n    "cargo-capi",\n]\n' > "${_work}/cargo/.crates.toml"
_wb_run amd64 > /dev/null
t_assert_eq $'[v1]\n"cargo-c 0.10.28 (registry+x)" = [\n    "cargo-capi",\n]\n'"${_WB_ENTRY}" "$(cat "${_work}/cargo/.crates.toml")" "the older entry stays"
_wb_run amd64 > /dev/null
t_assert_eq 1 "$(grep -c '^"wasm-bindgen-cli ' "${_work}/cargo/.crates.toml")" "a second run leaves one entry, or cargo refuses the file as a duplicate key"
t_assert_eq 1 "$(grep -c '^"cargo-c ' "${_work}/cargo/.crates.toml")" "and keeps the others"

t_case "a wasm-bindgen or a test runner that is not the pin stops the build (mutation)"
_fake_wasm_bindgen 0.2.130
t_assert_contains "$(_wb_run amd64)" "DIE wasm-bindgen reports 'wasm-bindgen 0.2.130', the pin is WASM_BINDGEN_VERSION=0.2.131"
_fake_wasm_bindgen 0.2.131 0.2.130
t_assert_contains "$(_wb_run amd64)" "DIE wasm-bindgen-test-runner reports 'wasm-bindgen-test-runner 0.2.130'"

t_case "the package stage's one call installs all three, and tool-pins.env holds a checksum per arch"
_main="$(t_fn_src "${SUBJECT}" main)"
for _fn in pdt_install_slang pdt_install_googletest pdt_install_wasm_bindgen; do t_assert_contains "${_main}" "${_fn}"; done
for _k in X86_64 AARCH64 RISCV64; do
  t_assert_eq 1 "$(grep -cE "^WASM_BINDGEN_LINUX_${_k}_SHA256=[0-9a-f]{64}$" "${TESTS_DIR}/../01-core/tool-pins.env")" "${_k}"
done

t_summary
