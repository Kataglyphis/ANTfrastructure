#!/usr/bin/env bash
# 06-packaging/install-pinned-dev-tools.sh offline, with a fake Slang release; see docs/consumer-image-contract.md#slangc-and-googletest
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

t_summary
