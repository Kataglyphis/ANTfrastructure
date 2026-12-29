#!/usr/bin/env bash
# llama.cpp for SpacemiT's AI cores: the pin, the patches, the CMake arguments, the check of the configure log and the staged files. Not covered: the compile, which the riscv64 media stage runs.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
S="$(cd "${TESTS_DIR}/.." && pwd)"
BUILD="${S}/03-media/build/llama-cpp/build-llama-cpp.sh"
_T="$(t_mktemp -d)"

# _llama <arch> <command>: the build script's functions with the chain's helpers replaced.
_llama() {
  TARGET_ARCH="$1" LLAMA_CPP_PREFIX="${_T}/prefix" LLAMA_CPP_PATCH_DIR="${_T}/patches" \
    LLAMA_CPP_APPLY_PATCH="${S}/01-core/apply-patch.sh" LLAMA_CPP_REPO="${_T}/upstream" LLAMA_CPP_WORK_DIR="${_T}/work" bash -c '
    set -euo pipefail
    LLAMA_TEST_PATCHES="${TEST_PATCHES:-001-new.patch}"
    eval "$(sed -e "/^source /d" -e "/^SCRIPT_DIR=/d" -e "/^media_common_init /d" -e "/^if \[ \"\${BASH_SOURCE/,\$d" "$1")"
    read -r -a LLAMA_CPP_PATCHES <<< "${LLAMA_TEST_PATCHES}"
    cross_target_arch() { printf "%s" "${TARGET_ARCH}"; }
    die() { echo "ERROR: $*" >&2; exit 1; }
    retry() { shift 3; "$@"; }
    media_strip_prefixes_if_available() { echo "strip $1"; }
    pin_format_ok() { [[ "${!1:-}" =~ $2 ]] || { echo "ERROR: $1 is not $3" >&2; return 1; }; }
    '"$2" _ "${BUILD}" 2>&1
}

mkdir -p "${_T}/upstream" "${_T}/patches"
git -c init.defaultBranch=x init -q "${_T}/upstream"; echo old > "${_T}/upstream/f"; t_git_commit "${_T}/upstream"
git -C "${_T}/upstream" config uploadpack.allowAnySHA1InWant true
HEAD_SHA="$(git -C "${_T}/upstream" rev-parse HEAD)"
printf 'diff --git a/f b/f\n--- a/f\n+++ b/f\n@@ -1 +1 @@\n-old\n+new\n' > "${_T}/patches/001-new.patch"

t_case "another architecture gets an empty prefix and no download"
out="$(_llama amd64 'main')"
t_assert_contains "${out}" "Skipping llama.cpp (riscv64 only, target amd64)"
t_assert_eq "" "$(ls -A "${_T}/prefix")"

t_case "the pin must be a full commit"
t_assert_contains "$(LLAMA_CPP_SPACEMIT_COMMIT=master _llama riscv64 "llama_cpp_fetch ${_T}/a || true")" "is not a full commit"

t_case "the checkout is the pinned commit with every patch on top"
LLAMA_CPP_SPACEMIT_COMMIT="${HEAD_SHA}" _llama riscv64 "llama_cpp_fetch ${_T}/b" >/dev/null
t_assert_eq "new" "$(cat "${_T}/b/f")"
t_assert_eq "${HEAD_SHA}" "$(git -C "${_T}/b" rev-parse HEAD)"

t_case "a patch that no longer applies stops the build"
sed 's/^-old/-other/; s/^+new/+newer/' "${_T}/patches/001-new.patch" > "${_T}/patches/002-stale.patch"
t_assert_contains "$(TEST_PATCHES="001-new.patch 002-stale.patch" LLAMA_CPP_SPACEMIT_COMMIT="${HEAD_SHA}" _llama riscv64 "llama_cpp_fetch ${_T}/c || echo refused")" "refused"

t_case "SpacemiT's code is on, clang gets the extension's name and nothing is downloaded"
args=" $(_llama riscv64 'a=(); llama_cpp_cmake_args /s /b a; echo "${a[*]}"' | tr '\n' ' ') "
for f in -DGGML_CPU_RISCV64_SPACEMIT=ON -DGGML_RV_ZVFH=ON -DBUILD_SHARED_LIBS=OFF -DLLAMA_USE_PREBUILT_UI=OFF; do t_assert_contains "${args}" "${f}"; done
t_assert_contains "${args}" "-DCMAKE_CXX_FLAGS=-Xclang -target-feature -Xclang +xsmtvdotii"

t_case "clang comes after the chain's own compiler, and the launcher is checked"
out="$(_llama riscv64 "
  $(t_fn_src "${S}/01-core/cmake-cache-linker.sh" cmake_configure_cached)
  append_cmake_cache_linker_args() { local -n _x=\$1; _x+=(-DLAUNCHER=on); CMAKE_COMPILER_CACHE_PIN=sccache; export CACHE_ADDRESS=here; }
  cross_build_is_active() { :; }
  append_cmake_cross_args() { local -n _y=\$1; _y+=(-DCMAKE_C_COMPILER=chain-gcc); }
  cmake_assert_compiler_cache_pin() { echo \"PIN \$1 \$2\"; }
  cmake() { case \"\$1\" in --build) echo \"BUILD \${CACHE_ADDRESS:-lost} \$*\" ;; *) echo \"CONFIGURE \$*\"; echo IME_SPEC: IME2 ;; esac; }
  clang-riscv64() { :; }; clang++-riscv64() { :; }
  media_jobs() { echo 3; }
  llama_cpp_compile ${_T}/s ${_T}/b2")"
t_assert_contains "${out}" "-DLAUNCHER=on -DCMAKE_C_COMPILER=chain-gcc -DCMAKE_C_COMPILER=clang-riscv64 -DCMAKE_CXX_COMPILER=clang++-riscv64"
t_assert_contains "${out}" "PIN ${_T}/b2 sccache"
t_assert_contains "${out}" "BUILD here "
t_assert_contains "${out}" "--parallel 3 --target llama-server llama-bench"

t_case "a build without the AI cores' instructions is refused"
echo 'RISCV64_SPACEMIT_IME_SPEC: RISCV64_SPACEMIT_IME1;RISCV64_SPACEMIT_IME2' > "${_T}/good.log"; echo 'RISCV64_SPACEMIT_IME_SPEC: RISCV64_SPACEMIT_IME1' > "${_T}/bad.log"
t_assert_contains "$(_llama riscv64 "llama_cpp_has_ai_instructions ${_T}/good.log && echo fine")" "fine"
t_assert_contains "$(_llama riscv64 "llama_cpp_has_ai_instructions ${_T}/bad.log || echo refused")" "refused"

t_case "the prefix holds both programs, every licence text and the commit"
mkdir -p "${_T}/src/licenses" "${_T}/src/vendor/httplib" "${_T}/build/bin"
for f in LICENSE licenses/LICENSE-jsonhpp vendor/httplib/LICENSE; do echo "$f" > "${_T}/src/${f}"; done
for f in llama-server llama-bench llama-cli; do echo x > "${_T}/build/bin/${f}"; done
out="$(LLAMA_CPP_SPACEMIT_COMMIT="${HEAD_SHA}" _llama riscv64 "llama_cpp_stage ${_T}/src ${_T}/build")"
t_assert_eq "bin/llama-bench bin/llama-server licenses/LICENSE licenses/LICENSE-httplib licenses/LICENSE-jsonhpp provenance.txt" \
  "$(cd "${_T}/prefix" && find . -type f | sed 's|^\./||' | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')"
t_assert_eq "llama.cpp ${HEAD_SHA}" "$(cat "${_T}/prefix/provenance.txt")"
t_assert_contains "${out}" "strip ${_T}/prefix"

t_case "the shipped patch encodes vfwmadot directly and leaves upstream's start of every row's maximum alone"
P="${S}/patches/llama-cpp"
t_assert_eq "16" "$(grep -c '^+ *SMT_VFWMADOT(' "${P}/001-spacemit-attention-longer-texts.patch")"
t_assert_eq "0" "$(grep -c '^+ *"vfwmadot' "${P}/001-spacemit-attention-longer-texts.patch")"
t_assert_contains "$(cat "${P}/001-spacemit-attention-longer-texts.patch")" '.insn 4, 0x9e00402b | (" #vd " << 7) | (" #vs1 " << 15) | (" #vs2 " << 20)'
t_assert_eq "0" "$(grep -c '^-.*std::fill_n(M, QLEN, -INFINITY)' "${P}/001-spacemit-attention-longer-texts.patch")"

t_summary
