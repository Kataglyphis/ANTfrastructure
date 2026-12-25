#!/usr/bin/env bash
# llama.cpp with SpacemiT's AI instructions at LLAMA_CPP_SPACEMIT_COMMIT into /opt/llama-cpp, riscv64 only: docs/riscv64-rva23-baseline.md#llamacpp-on-the-k3s-ai-cores
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../../core/common.sh"
media_common_init "${SCRIPT_DIR}"

LLAMA_CPP_PREFIX="${LLAMA_CPP_PREFIX:-/opt/llama-cpp}"
LLAMA_CPP_WORK_DIR="${LLAMA_CPP_WORK_DIR:-/tmp/llama-cpp-build}"
LLAMA_CPP_REPO="${LLAMA_CPP_REPO:-https://github.com/ggml-org/llama.cpp}"
LLAMA_CPP_PATCH_DIR="${LLAMA_CPP_PATCH_DIR:-/opt/scripts/patches/llama-cpp}"
LLAMA_CPP_PATCHES=(001-spacemit-attention-longer-texts.patch 002-spacemit-attention-row-maxima.patch 003-spacemit-vfwmadot-word.patch)
LLAMA_CPP_PROGRAMS=(llama-server llama-bench)

# <dir>: the pinned commit and nothing else, with every patch on top.
llama_cpp_fetch() {
  local dir="$1" patch
  pin_format_ok LLAMA_CPP_SPACEMIT_COMMIT '^[0-9a-f]{40}$' 'a full commit' || return 1
  git init -q "${dir}" || return 1
  retry 3 10 "llama.cpp git fetch" git -C "${dir}" fetch -q --depth 1 "${LLAMA_CPP_REPO}" "${LLAMA_CPP_SPACEMIT_COMMIT}" || return 1
  git -C "${dir}" checkout -q FETCH_HEAD || return 1
  [ "$(git -C "${dir}" rev-parse HEAD)" = "${LLAMA_CPP_SPACEMIT_COMMIT}" ] || { echo "ERROR: llama.cpp is not at the pinned commit" >&2; return 1; }
  for patch in "${LLAMA_CPP_PATCHES[@]}"; do
    bash "${LLAMA_CPP_APPLY_PATCH:-/opt/scripts/core/apply-patch.sh}" "${LLAMA_CPP_PATCH_DIR}/${patch}" "${dir}" "llama.cpp: ${patch%.patch}" || return 1
  done
}

# <src> <build> <array name>: the RVA23 vector set plus SpacemiT's; clang needs xsmtvdotii named, as llama.cpp names it for GCC alone.
llama_cpp_cmake_args() {
  local -n _lca_out="$3"
  local flags="-Xclang -target-feature -Xclang +xsmtvdotii" extension
  _lca_out=(-S "$1" -B "$2" -G Ninja -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF -DGGML_NATIVE=OFF -DGGML_CCACHE=OFF
    -DGGML_CPU_RISCV64_SPACEMIT=ON -DGGML_CPU_REPACK=OFF "-DCMAKE_C_FLAGS=${flags}" "-DCMAKE_CXX_FLAGS=${flags}"
    -DLLAMA_OPENSSL=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_APP=OFF -DLLAMA_BUILD_UI=OFF -DLLAMA_USE_PREBUILT_UI=OFF)
  for extension in RVV RV_ZVFH RV_ZFH RV_ZICBOP RV_ZIHINTPAUSE RV_ZBA; do _lca_out+=("-DGGML_${extension}=ON"); done
}

# <configure log>: without IME2 the build runs on the A100 cores and is several times slower, with no other sign.
llama_cpp_has_ai_instructions() {
  grep -q 'IME_SPEC:.*IME2' "$1" || { echo "ERROR: llama.cpp was configured without the A100 cores' instructions" >&2; return 1; }
}

llama_cpp_compile() {
  local src="$1" build="$2" compiler rc=0
  # shellcheck disable=SC2034  # filled and read by name
  local -a args=()
  llama_cpp_cmake_args "${src}" "${build}" args
  # clang, not the chain's GCC: its binutils 2.46 has none of SpacemiT's instructions.
  for compiler in clang-riscv64 clang++-riscv64; do command -v "${compiler}" >/dev/null || die "no ${compiler} wrapper"; done
  # No pipe: a subshell would lose the compiler cache's exports before the build.
  cmake_configure_cached "${build}" args -DCMAKE_C_COMPILER=clang-riscv64 -DCMAKE_CXX_COMPILER=clang++-riscv64 -DCMAKE_ASM_COMPILER=clang-riscv64 \
    > "${build}.configure.log" 2>&1 || rc=$?
  cat "${build}.configure.log"
  [ "${rc}" -eq 0 ] || return "${rc}"
  llama_cpp_has_ai_instructions "${build}.configure.log"
  cmake --build "${build}" --parallel "$(media_jobs)" --target "${LLAMA_CPP_PROGRAMS[@]}"
}

# <src> <build>: the two programs, llama.cpp's licence and those of its bundled libraries, and the provenance line.
llama_cpp_stage() {
  local program notice name
  rm -rf "${LLAMA_CPP_PREFIX}"
  mkdir -p "${LLAMA_CPP_PREFIX}/bin" "${LLAMA_CPP_PREFIX}/licenses"
  for program in "${LLAMA_CPP_PROGRAMS[@]}"; do install -m 0755 "$2/bin/${program}" "${LLAMA_CPP_PREFIX}/bin/"; done
  cp "$1/LICENSE" "$1/licenses/LICENSE-jsonhpp" "${LLAMA_CPP_PREFIX}/licenses/"
  while IFS= read -r notice; do
    name="${notice%/*}"
    cp "${notice}" "${LLAMA_CPP_PREFIX}/licenses/LICENSE-${name##*/}"
  done < <(find "$1/vendor" -name 'LICENSE*' | sort)
  printf 'llama.cpp %s\n' "${LLAMA_CPP_SPACEMIT_COMMIT}" > "${LLAMA_CPP_PREFIX}/provenance.txt"
  media_strip_prefixes_if_available "${LLAMA_CPP_PREFIX}"
}

main() {
  if [ "$(cross_target_arch)" != riscv64 ]; then
    mkdir -p "${LLAMA_CPP_PREFIX}"
    echo "Skipping llama.cpp (riscv64 only, target $(cross_target_arch))"
    return 0
  fi
  llama_cpp_fetch "${LLAMA_CPP_WORK_DIR}/src" || die "llama.cpp source fetch failed"
  llama_cpp_compile "${LLAMA_CPP_WORK_DIR}/src" "${LLAMA_CPP_WORK_DIR}/build"
  llama_cpp_stage "${LLAMA_CPP_WORK_DIR}/src" "${LLAMA_CPP_WORK_DIR}/build"
  rm -rf "${LLAMA_CPP_WORK_DIR}"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@"
fi
