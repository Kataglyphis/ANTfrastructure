#!/usr/bin/env bash
# The pinned Emscripten release's own Clang and Binaryen, where upstream publishes no Linux archive: docs/web-ai-runtimes.md#emscripten

EMS_LLVM_REPO=https://github.com/llvm/llvm-project.git
EMS_BINARYEN_REPO=https://github.com/WebAssembly/binaryen.git
EMS_PATCHES="$(dirname "${BASH_SOURCE[0]}")/../patches/binaryen"

# What upstream's archive carries, and the two shared libraries these link.
EMS_LLVM_TOOLS="llvm-addr2line;llvm-ar;llvm-cov;llvm-cxxfilt;llvm-dwarfdump;llvm-dwp;llvm-nm;llvm-objcopy;llvm-objdump;llvm-profdata;llvm-ranlib;llvm-readobj;llvm-size;llvm-strings;llvm-strip;llvm-symbolizer"
EMS_LLVM_COMPONENTS="LLVM;clang-cpp;clang;clang-resource-headers;clang-scan-deps;lld;${EMS_LLVM_TOOLS}"

# emscripten-releases' src/build.py, without LTO and without a backend for the build host.
EMS_LLVM_CMAKE_OPTS=(
  -DCMAKE_BUILD_TYPE=Release
  "-DLLVM_ENABLE_PROJECTS=lld;clang"
  -DLLVM_TARGETS_TO_BUILD=WebAssembly
  -DLLVM_BUILD_LLVM_DYLIB=ON
  -DLLVM_LINK_LLVM_DYLIB=ON
  -DLLVM_INSTALL_TOOLCHAIN_ONLY=ON
  "-DLLVM_TOOLCHAIN_TOOLS=${EMS_LLVM_TOOLS}"
  "-DLLVM_DISTRIBUTION_COMPONENTS=${EMS_LLVM_COMPONENTS}"
  -DLLVM_INCLUDE_TESTS=OFF
  -DLLVM_INCLUDE_EXAMPLES=OFF
  -DLLVM_INCLUDE_BENCHMARKS=OFF
  -DLLVM_ENABLE_BINDINGS=OFF
  -DLLVM_ENABLE_LIBXML2=OFF
  -DLLVM_ENABLE_ZLIB=OFF
  -DLLVM_ENABLE_ZSTD=OFF
  -DLLVM_ENABLE_LIBEDIT=OFF
  -DLLVM_TOOL_LTO_BUILD=OFF
  -DCLANG_ENABLE_STATIC_ANALYZER=OFF
)
EMS_BINARYEN_CMAKE_OPTS=(
  -DCMAKE_BUILD_TYPE=Release
  -DBUILD_TESTS=OFF
  -DENABLE_WERROR=OFF
)

# shellcheck source=linux/scripts/06-packaging/slang-source.sh
source "$(dirname "${BASH_SOURCE[0]}")/slang-source.sh"

# <dpkg arch>: the versions.env key of upstream's archive; non-zero where upstream publishes none.
ems_archive_key() {
  local -A key=([amd64]=ORT_EMSDK_WASM_BINARIES_LINUX_X64_SHA256 [arm64]=ORT_EMSDK_WASM_BINARIES_LINUX_ARM64_SHA256)
  [ -n "${key[$1]:-}" ] || return 1
  printf '%s' "${key[$1]}"
}

# <repo> <commit> <dir>
ems_fetch() {
  local got
  git init --quiet "$3" || return 1
  git -C "$3" fetch --quiet --depth 1 "$1" "$2" || { sls_err "git fetch of $2 from $1 failed"; return 1; }
  git -C "$3" checkout --quiet FETCH_HEAD || return 1
  got="$(git -C "$3" rev-parse HEAD)" || return 1
  [ "${got}" = "$2" ] || { sls_err "$1 gave ${got}, the pin is $2"; return 1; }
}

# <src> <work> <out> <launcher> [cross args]: the table generators run on the build host, the rest is for the target.
ems_build_llvm() {
  local src="$1/llvm" work="$2" out="$3" launcher="$4" cc cxx
  local -a SLS_CMAKE_OPTS=("${EMS_LLVM_CMAKE_OPTS[@]}")
  shift 4
  cc="$(resolve_host_compiler_for_lang c)" || return 1
  cxx="$(resolve_host_compiler_for_lang cxx)" || return 1
  sls_configure "${src}" "${work}/llvm-host" "${cc}" "${cxx}" "${launcher}" || return 1
  cmake --build "${work}/llvm-host" --target llvm-tblgen llvm-min-tblgen clang-tblgen --parallel "${SLS_JOBS:-1}" || return 1
  sls_configure "${src}" "${work}/llvm-build" "${CC:-gcc}" "${CXX:-g++}" "${launcher}" \
    "-DCMAKE_INSTALL_PREFIX=${out}" "-DLLVM_NATIVE_TOOL_DIR=${work}/llvm-host/bin" "$@" || return 1
  cmake --build "${work}/llvm-build" --target install-distribution-stripped --parallel "${SLS_JOBS:-1}" || return 1
  sls_assert_target "${out}/bin/clang" "${TARGET_ARCH}"
}

# <src> <work> <out> <launcher> [cross args]
ems_build_binaryen() {
  local src="$1" work="$2" out="$3" launcher="$4"
  local -a SLS_CMAKE_OPTS=("${EMS_BINARYEN_CMAKE_OPTS[@]}")
  shift 4
  bash "${SLS_CORE_DIR:?}/apply-patch.sh" "${EMS_PATCHES}/001-gcc16-directory-iterator-stub.patch" "${src}" || return 1
  sls_compile "${src}" "${work}/binaryen-build" "${launcher}" "$@" || return 1
  cmake --install "${work}/binaryen-build" --prefix "${out}" --strip || return 1
  sls_assert_target "${out}/bin/wasm-opt" "${TARGET_ARCH}"
}

# <out> <arch> <launcher> <work>
ems_build() {
  local out="$1" arch="$2" launcher="$3" work="$4"
  local -a extra=()
  export TARGET_ARCH="${arch}"
  sls_cross_setup "${arch}" "${work}" extra || return 1
  [ "${#extra[@]}" -eq 0 ] || extra+=("-DLLVM_HOST_TRIPLE=$(arch_deb_multiarch_triplet_for "${arch}")")
  ems_build_llvm "${work}/llvm" "${work}" "${out}" "${launcher}" ${extra[@]+"${extra[@]}"} || return 1
  ems_build_binaryen "${work}/binaryen" "${work}" "${out}" "${launcher}" ${extra[@]+"${extra[@]}"}
}

# <out>: Clang and Binaryen for this image's arch, or a marker where upstream's archive serves it.
ems_produce() {
  local arch
  arch="$(arch_oci)"
  mkdir -p "$1"
  ems_archive_key "${arch}" >/dev/null || { ems_from_source "$1" "${arch}"; return; }
  sls_skip "$1/.emscripten-archive" "Emscripten publishes a ${arch} Linux archive"
}

# <out> <arch>
ems_from_source() {
  local out="$1" arch="$2" launcher work
  [ -n "${ORT_EMSDK_LLVM_COMMIT:-}" ] && [ -n "${ORT_EMSDK_BINARYEN_COMMIT:-}" ] \
    || { sls_err "ORT_EMSDK_LLVM_COMMIT and ORT_EMSDK_BINARYEN_COMMIT must both be pinned"; return 1; }
  sls_workspace launcher work || return $?
  ems_fetch "${EMS_LLVM_REPO}" "${ORT_EMSDK_LLVM_COMMIT}" "${work}/llvm" || return 1
  ems_fetch "${EMS_BINARYEN_REPO}" "${ORT_EMSDK_BINARYEN_COMMIT}" "${work}/binaryen" || return 1
  ems_build "${out}" "${arch}" "${launcher}" "${work}" || return 1
  ems_stamp "${arch}" > "${out}/.emscripten-source"
  rm -rf "${work}"
  echo "OK: emscripten-source: Clang and Binaryen of Emscripten ${ORT_EMSDK_VERSION} built for ${arch} in ${out}"
}

# <arch>: what the producer records and the package stage demands.
ems_stamp() {
  printf 'version=%s\nllvm=%s\nbinaryen=%s\narch=%s\n' "${ORT_EMSDK_VERSION:?}" "${ORT_EMSDK_LLVM_COMMIT:?}" "${ORT_EMSDK_BINARYEN_COMMIT:?}" "$1"
}

[ "${BASH_SOURCE[0]}" != "$0" ] || { set -euo pipefail; sls_main ems_produce "$@"; }
