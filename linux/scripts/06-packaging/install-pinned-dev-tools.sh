#!/usr/bin/env bash
# The pinned slangc and googletest source, so a consumer build downloads neither: docs/consumer-image-contract.md#slangc-and-googletest
set -euo pipefail

: "${PDT_SLANG_PREFIX:=/opt/slang}"
: "${PDT_GOOGLETEST_DIR:=/opt/googletest}"
: "${TEST_RUNTIMES_CACHE_DIR:=}"
: "${TR_CORE_DIR:=$(cd "$(dirname "${BASH_SOURCE[0]}")/../01-core" 2>/dev/null && pwd || echo /opt/scripts/core)}"
: "${TOOL_PINS_ENV:=${TR_CORE_DIR}/tool-pins.env}"
: "${VERSIONS_ENV:=${TR_CORE_DIR}/versions.env}"
: "${PDT_SLANG_SOURCE:=/opt/slang-source}"
# shellcheck source=linux/scripts/06-packaging/slang-source.sh
source "$(dirname "${BASH_SOURCE[0]}")/slang-source.sh"

pdt_die() { printf 'install-pinned-dev-tools: ERROR: %s\n' "$*" >&2; exit 1; }

# <dpkg arch>: "<asset arch> <sha key>"; non-zero where Slang publishes no Linux build.
pdt_slang_asset() {
  local machine
  sls_has_release "$1" || return 1
  machine="$(sls_machine "$1")"
  printf '%s SLANG_LINUX_%s_SHA256\n' "${machine}" "${machine^^}"
}

# <prefix> <version>: slangc reports the pin and emits WGSL and SPIR-V for a compute shader.
pdt_verify_slang() {
  local prefix="$1" version="$2" got probe
  got="$("${prefix}/bin/slangc" -version 2>&1 | head -1)"
  [ "${got}" = "${version}" ] || pdt_die "slangc reports '${got}', the pin is SLANG_VERSION=${version}"
  probe="$(mktemp -d)"
  printf '%s\n' 'RWStructuredBuffer<float> o;' \
    '[shader("compute")] [numthreads(1,1,1)] void main(uint3 i : SV_DispatchThreadID) { o[i.x] = 42.0; }' > "${probe}/p.slang"
  "${prefix}/bin/slangc" -target wgsl -entry main -stage compute -o "${probe}/p.wgsl" "${probe}/p.slang" \
    || pdt_die "slangc ${version} could not emit WGSL for a compute shader"
  grep -q '@compute' "${probe}/p.wgsl" || pdt_die "slangc ${version} emitted WGSL without an @compute entry"
  "${prefix}/bin/slangc" -target spirv -entry main -stage compute -o "${probe}/p.spv" "${probe}/p.slang" \
    || pdt_die "slangc ${version} could not emit SPIR-V for a compute shader"
  [ "$(od -An -tx1 -N4 "${probe}/p.spv" | tr -d ' \n')" = 03022307 ] || pdt_die "slangc ${version} wrote no SPIR-V module"
  rm -rf "${probe}"
}

# <arch> <version>: the android stage's build, refused unless its stamp names this pin, commit and arch.
pdt_install_slang_source() {
  local arch="$1" version="$2" stamp="${PDT_SLANG_SOURCE}/.slang-source" want got
  [ -f "${stamp}" ] || pdt_die "Slang publishes no ${arch} Linux build and ${PDT_SLANG_SOURCE} holds no source build (Dockerfile.android, stage slang-source)"
  want="$(printf 'version=%s\ncommit=%s\narch=%s' "${version}" "${SLANG_SOURCE_COMMIT:?SLANG_SOURCE_COMMIT is not pinned in versions.env}" "${arch}")"
  got="$(grep -E '^(version|commit|arch)=' "${stamp}" || true)"
  [ "${got}" = "${want}" ] || pdt_die "${stamp} says '${got//$'\n'/ }', the pin is '${want//$'\n'/ }'"
  cp -a "${PDT_SLANG_SOURCE}/." "${PDT_SLANG_PREFIX}/"
  pdt_verify_slang "${PDT_SLANG_PREFIX}" "${version}"
  echo "OK: slangc ${version} built from source for ${arch} at ${PDT_SLANG_PREFIX}/bin/slangc emits WGSL and SPIR-V"
}

pdt_install_slang() {
  local arch="$1" version="${SLANG_VERSION:?SLANG_VERSION is not pinned in versions.env}" asset key sha tmp
  rm -rf "${PDT_SLANG_PREFIX:?}"
  mkdir -p "${PDT_SLANG_PREFIX}"
  if ! read -r asset key < <(pdt_slang_asset "${arch}"); then
    pdt_install_slang_source "${arch}" "${version}"
    return 0
  fi
  sha="${!key:?${key} is not pinned in versions.env}"
  tmp="$(mktemp -d)"
  download_verified_cached "https://github.com/shader-slang/slang/releases/download/v${version}/slang-${version}-linux-${asset}.tar.gz" \
    "${sha}" "${tmp}/slang.tar.gz" "${TEST_RUNTIMES_CACHE_DIR}" || pdt_die "the verified Slang ${version} download failed"
  tar -xzf "${tmp}/slang.tar.gz" -C "${PDT_SLANG_PREFIX}"
  rm -rf "${tmp}"
  # The SDK's slang is built without LLVM too; this 150 MB library serves only CPU targets.
  rm -f "${PDT_SLANG_PREFIX}/lib/libslang-llvm.so"
  pdt_verify_slang "${PDT_SLANG_PREFIX}" "${version}"
  echo "OK: slangc ${version} at ${PDT_SLANG_PREFIX}/bin/slangc emits WGSL and SPIR-V"
}

pdt_install_googletest() {
  local version="${GOOGLETEST_VERSION:?GOOGLETEST_VERSION is not pinned in tool-pins.env}" tmp
  tmp="$(mktemp -d)"
  download_verified_cached "https://github.com/google/googletest/releases/download/v${version}/googletest-${version}.tar.gz" \
    "${GOOGLETEST_SHA256:?GOOGLETEST_SHA256 is not pinned in tool-pins.env}" "${tmp}/googletest.tar.gz" "${TEST_RUNTIMES_CACHE_DIR}" \
    || pdt_die "the verified googletest ${version} download failed"
  rm -rf "${PDT_GOOGLETEST_DIR:?}"
  mkdir -p "${PDT_GOOGLETEST_DIR}/src"
  tar -xzf "${tmp}/googletest.tar.gz" -C "${PDT_GOOGLETEST_DIR}/src" --strip-components=1
  rm -rf "${tmp}"
  [ -f "${PDT_GOOGLETEST_DIR}/src/CMakeLists.txt" ] && [ -f "${PDT_GOOGLETEST_DIR}/src/googletest/include/gtest/gtest.h" ] \
    || pdt_die "googletest-${version}.tar.gz holds no CMake project with gtest/gtest.h"
  printf '%s\n' "${version}" > "${PDT_GOOGLETEST_DIR}/VERSION"
  echo "OK: googletest ${version} source at ${PDT_GOOGLETEST_DIR}/src"
}

main() {
  local lib
  for lib in downloads.sh load-versions-env.sh; do
    # shellcheck source=/dev/null
    source "${TR_CORE_DIR}/${lib}"
  done
  load_versions_env "${VERSIONS_ENV}"
  load_versions_env "${TOOL_PINS_ENV}"
  pdt_install_slang "$(dpkg --print-architecture)"
  pdt_install_googletest
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@"
fi
