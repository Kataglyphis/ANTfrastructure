#!/usr/bin/env bash
# slangc at SLANG_VERSION from source where Slang publishes no Linux build: docs/consumer-image-contract.md#slangc-and-googletest

# Upstream's android-base preset, its own cross configuration; LLVM and DXIL would fetch prebuilt binaries at configure time.
SLS_CMAKE_OPTS=(
  -DCMAKE_BUILD_TYPE=Release
  -DSLANG_SLANG_LLVM_FLAVOR=DISABLE
  -DSLANG_ENABLE_DXIL=OFF
  -DSLANG_ENABLE_GFX=OFF
  -DSLANG_ENABLE_SLANG_RHI=OFF
  -DSLANG_ENABLE_TESTS=OFF
  -DSLANG_ENABLE_EXAMPLES=OFF
  -DSLANG_ENABLE_REPLAYER=OFF
  -DSLANG_ENABLE_XLIB=OFF
  -DSLANG_ENABLE_CUDA=OFF
  -DSLANG_ENABLE_OPTIX=OFF
  -DSLANG_ENABLE_NVAPI=OFF
  -DSLANG_ENABLE_AFTERMATH=OFF
  -DSLANG_ENABLE_RELEASE_DEBUG_INFO=OFF
  -DSLANG_INSTALL_USER_SKILLS=OFF
)
SLS_REPO=https://github.com/shader-slang/slang.git

sls_err() { printf '%s: ERROR: %s\n' "$(basename "$0" .sh)" "$*" >&2; }

# <dpkg arch>: Slang's machine name, as its release asset names spell it.
sls_machine() {
  case "$1" in
    amd64) printf 'x86_64' ;;
    arm64) printf 'aarch64' ;;
    *) printf '%s' "$1" ;;
  esac
}

# <dpkg arch>: zero when a SLANG_LINUX_<MACHINE>_SHA256 pin names a release build for it.
sls_has_release() {
  local key
  key="SLANG_LINUX_$(sls_machine "$1" | tr '[:lower:]' '[:upper:]')_SHA256"
  [ -n "${!key:-}" ] || return 1
  return 0
}

# <dpkg arch>: the e_machine readelf prints for it.
sls_elf_machine() {
  case "$1" in
    amd64) printf 'Advanced Micro Devices X86-64' ;;
    arm64) printf 'AArch64' ;;
    riscv64) printf 'RISC-V' ;;
    *) return 1 ;;
  esac
}

# <version> <commit> <dir>: the tag with its submodules, refused unless it is the pinned commit.
sls_fetch() {
  local got
  git clone --quiet --depth 1 --branch "v$1" --recurse-submodules --shallow-submodules --jobs 8 "${SLS_REPO}" "$3" || {
    sls_err "git clone of ${SLS_REPO} v$1 failed"
    return 1
  }
  got="$(git -C "$3" rev-parse HEAD)" || return 1
  if [ "${got}" != "$2" ]; then
    sls_err "v$1 is commit ${got}, the pin is SLANG_SOURCE_COMMIT=$2"
    return 1
  fi
  return 0
}

# <src> <build> <cc> <cxx> <launcher> [cmake args]: configures, then proves the cache launcher survived.
sls_configure() {
  local src="$1" build="$2" cc="$3" cxx="$4" launcher="$5"
  local -a pin=()
  shift 5
  append_cmake_compiler_cache_pin pin "${launcher}"
  cmake -S "${src}" -B "${build}" -G Ninja -DCMAKE_C_COMPILER="${cc}" -DCMAKE_CXX_COMPILER="${cxx}" \
    "${SLS_CMAKE_OPTS[@]}" ${pin[@]+"${pin[@]}"} "$@" || return 1
  cmake_assert_compiler_cache_pin "${build}" "${launcher}"
}

# <src> <build> <launcher> [cmake args]: configured and built with the target's compiler.
sls_compile() {
  local src="$1" build="$2" launcher="$3"
  shift 3
  sls_configure "${src}" "${build}" "${CC:-gcc}" "${CXX:-g++}" "${launcher}" "$@" || return 1
  cmake --build "${build}" --parallel "${SLS_JOBS:-1}"
}

# <src> <work> <launcher>: the build host's generators, which a cross build cannot run from its own output.
sls_build_generators() {
  local cc cxx
  cc="$(resolve_host_compiler_for_lang c)"
  cxx="$(resolve_host_compiler_for_lang cxx)"
  sls_configure "$1" "$2/gen-build" "${cc}" "${cxx}" "$3" || return 1
  cmake --build "$2/gen-build" --target all-generators --parallel "${SLS_JOBS:-1}" || return 1
  cmake --install "$2/gen-build" --prefix "$2/generators" --component generators
}

# <target arch> <triplet> <work> <out array>: cmake args that cross-compile against the build host's generators.
sls_cross_args() {
  local -n _sca_out="$4"
  _sca_out=(
    -DCMAKE_SYSTEM_NAME=Linux
    "-DCMAKE_SYSTEM_PROCESSOR=$(sls_machine "$1")"
    "-DCMAKE_LIBRARY_ARCHITECTURE=$2"
    -DCMAKE_FIND_ROOT_PATH_MODE_PROGRAM=NEVER
    "-DSLANG_GENERATORS_PATH=$3/generators/bin"
  )
}

# <target arch> <work> <out array>: the cross toolchain's environment and cmake args; nothing on a native build host.
sls_cross_setup() {
  local triplet
  [ "$1" != "$(build_arch_oci)" ] || return 0
  triplet="$(arch_deb_multiarch_triplet_for "$1")" || return 1
  export BUILD_MODE=cross TARGET_ARCH="$1"
  setup_linux_cross_env || { sls_err "no cross toolchain for $1"; return 1; }
  sls_cross_args "$1" "${triplet}" "$2" "$3"
}

# <file> <arch>: an installed program is an ELF for <arch>; it cannot run on a cross host.
sls_assert_target() {
  local want got
  want="$(sls_elf_machine "$2")" || { sls_err "no ELF machine known for $2"; return 1; }
  [ -x "$1" ] || { sls_err "the install left no $1"; return 1; }
  got="$(readelf -h "$1" 2>/dev/null | sed -n 's/^ *Machine: *//p')"
  [ "${got}" = "${want}" ] || { sls_err "$1 is a '${got}' ELF, not ${want}"; return 1; }
}

# <out> <arch> <launcher> <work> <src>: builds and installs into <out>; cross when <arch> is not the build host's.
sls_build() {
  local out="$1" arch="$2" launcher="$3" work="$4" src="$5"
  local -a extra=()
  if [ "${arch}" != "$(build_arch_oci)" ]; then
    sls_build_generators "${src}" "${work}" "${launcher}" || return 1
  fi
  sls_cross_setup "${arch}" "${work}" extra || return 1
  sls_compile "${src}" "${work}/build" "${launcher}" ${extra[@]+"${extra[@]}"} || return 1
  cmake --install "${work}/build" --prefix "${out}" || return 1
  rm -f "${out}/lib/libslang-llvm.so"
  sls_assert_target "${out}/bin/slangc" "${arch}"
}

# <launcher var> <work var>: the compile cache's launcher and an empty work directory.
sls_workspace() {
  local -n _sw_launcher="$1" _sw_work="$2"
  compiler_cache_launcher_env || return $?
  _sw_launcher="$(compiler_cache_launcher)" || return $?
  _sw_work="$(mktemp -d "${TMPDIR:-/tmp}/$(basename "$0" .sh).XXXXXX")"
}

# <marker file> <reason>: the package stage installs upstream's release instead.
sls_skip() {
  printf 'reason=%s\n' "$2" > "$1"
  echo "NOTE: $2, so nothing is built here"
}

# <out>: /opt/slang-source for this image's arch, or a marker where Slang's release serves it.
sls_produce() {
  local out="$1" arch version="${SLANG_VERSION:-}" commit="${SLANG_SOURCE_COMMIT:-}" launcher work
  arch="$(arch_oci)"
  mkdir -p "${out}"
  if sls_has_release "${arch}"; then
    sls_skip "${out}/.slang-release" "Slang publishes a ${arch} Linux build"
    return 0
  fi
  [ -n "${version}" ] && [ -n "${commit}" ] || { sls_err "SLANG_VERSION and SLANG_SOURCE_COMMIT must both be pinned"; return 1; }
  sls_workspace launcher work || return $?
  sls_fetch "${version}" "${commit}" "${work}/src" || return 1
  sls_build "${out}" "${arch}" "${launcher}" "${work}" "${work}/src" || return 1
  printf 'version=%s\ncommit=%s\narch=%s\nbuilt_by=%s\n' "${version}" "${commit}" "${arch}" "$(build_arch_oci)" > "${out}/.slang-source"
  rm -rf "${work}"
  echo "OK: slang-source: slangc ${version} (${commit}) built for ${arch} in ${out}"
}

# <core dir>: the image's shared helpers, after the mounted pins so those win.
sls_load_core() {
  local f
  for f in load-versions-env.sh common.sh cmake-cache-linker.sh compiler-resolution.sh cross-env.sh; do
    [ -f "$1/${f}" ] || { sls_err "$1/${f} is missing"; return 1; }
  done
  # shellcheck source=linux/scripts/01-core/load-versions-env.sh
  source "$1/load-versions-env.sh" || return 1
  load_versions_env "${SLS_VERSIONS_ENV:?SLS_VERSIONS_ENV names the mounted versions.env}"
  for f in common.sh cmake-cache-linker.sh compiler-resolution.sh cross-env.sh; do
    # shellcheck source=/dev/null
    source "$1/${f}" || return 1
  done
  SLS_JOBS="$(compute_jobs "${JOBS:-}")"
}

# <producer> <out-dir>: the entry point of Dockerfile.android's slang-source and emscripten-source stages.
sls_main() {
  [ "$#" -eq 2 ] || { sls_err "usage: $(basename "$0") <out-dir>"; return 2; }
  unset BUILDARCH BUILDPLATFORM
  SLS_CORE_DIR=/opt/scripts/core
  sls_load_core "${SLS_CORE_DIR}" || return 1
  "$1" "$2"
}

[ "${BASH_SOURCE[0]}" != "$0" ] || { set -euo pipefail; sls_main sls_produce "$@"; }
