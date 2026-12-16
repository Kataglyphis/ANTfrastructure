#!/usr/bin/env bash
# build-genai-android.sh <ORT source dir> <install dir> <source-fetch.sh>: GenAI with llguidance against the Android ORT just built (LAI-H6).

say() { printf '[genai-android] %s\n' "$*" >&2; }
err() { say "ERROR: $*"; exit 1; }

# <ORT source dir> <libonnxruntime.so> <ORT home> <Android ABI>: on Android GenAI's ortlib.cmake reads the ORT AAR layout, not include/ and lib/.
genai_android_stage_ort() {
  rm -rf "$3" || err "cannot clear the ORT home $3"
  mkdir -p "$3/headers" "$3/jni/$4" || err "cannot create the ORT home $3"
  cp "$1/include/onnxruntime/core/session/"*.h "$3/headers/" || err "no ORT session headers under $1"
  cp "$2" "$3/jni/$4/libonnxruntime.so" || err "cannot stage $2 for $4"
}

[[ "${BASH_SOURCE[0]}" == "$0" ]] || return 0
set -euo pipefail

_usage="usage: build-genai-android.sh <ORT source dir> <install dir> <source-fetch.sh>"
ORT_SRC="${1:?${_usage}}"
INSTALL_DIR="${2:?${_usage}}"
_ort_source_fetch_lib="${3:?${_usage}}"
: "${ANDROID_ABI:?ANDROID_ABI must be set (android-build-preamble.sh)}"
: "${ANDROID_API_LEVEL:?ANDROID_API_LEVEL must be set}"
# Dockerfile.android's android-genai-inputs stage, mounted whole.
GENAI_INPUTS=/opt/scripts/genai
UPSTREAM="${GENAI_INPUTS}/llguidance"
# The desktop chain's build path: OxidANT's verify_chain_build wants it embedded, as on Linux.
GENAI_SRC=/opt/onnxruntime-genai
ORT_HOME=/opt/onnxruntime-genai-android-ort

case "${ANDROID_ABI}" in
  arm64-v8a) rust_target=aarch64-linux-android clang_target=aarch64-linux-android ;;
  x86_64) rust_target=x86_64-linux-android clang_target=x86_64-linux-android ;;
  *) err "no GenAI build wired for Android ABI ${ANDROID_ABI}" ;;
esac

# shellcheck disable=SC1090
source "${_ort_source_fetch_lib}"
# shellcheck source=../build/lib/llguidance-lock.sh
source "${GENAI_INPUTS}/llguidance-lock.sh"
# The apt python3, which carries the requests build.py imports.
export HOST_PYTHON=/usr/bin/python3 GENAI_CARGO_LICENSE_STAGER="${GENAI_INPUTS}/cargo-licenses/stage-cargo-licenses.py"

# The pins 20-fetch.sh uses for the desktop GenAI: the same tag and dependency commits, verified.
genai_tag="$(ort_source_pin onnxruntime-genai)" || err "no onnxruntime-genai pin"
genai_tag="${genai_tag%%|*}"
ort_source_fetch onnxruntime-genai "${genai_tag}" https://github.com/microsoft/onnxruntime-genai.git "${GENAI_SRC}" \
  || err "cannot fetch onnxruntime-genai ${genai_tag}"
ext_url="$(ort_source_dep_url "${GENAI_SRC}/cmake/deps.txt" onnxruntime_extensions onnxruntime-extensions)" \
  || err "GenAI deps.txt disagrees with the onnxruntime-extensions pin"
ort_source_fetch onnxruntime-extensions - "${ext_url}" "${GENAI_SRC}/.pinned-deps/onnxruntime-extensions" \
  || err "cannot fetch onnxruntime-extensions"
guidance_url="$(ort_source_dep_url "${GENAI_SRC}/cmake/deps.txt" llguidance llguidance)" \
  || err "GenAI deps.txt disagrees with the llguidance pin"
guidance_src="${GENAI_SRC}/.pinned-deps/llguidance"
ort_source_fetch llguidance - "${guidance_url}" "${guidance_src}" || err "cannot fetch llguidance"
genai_patch_llguidance_lock "${guidance_src}" "${UPSTREAM}"

genai_android_stage_ort "${ORT_SRC}" "${INSTALL_DIR}/lib/libonnxruntime.so" "${ORT_HOME}" "${ANDROID_ABI}"

grep -qx "${rust_target}" < <(rustup target list --installed) || rustup target add "${rust_target}" \
  || err "no Rust std for ${rust_target}, so llguidance cannot build"
toolchain="${ANDROID_NDK_HOME}/toolchains/llvm/prebuilt/linux-x86_64/bin"
cargo_env="$(tr 'a-z-' 'A-Z_' <<< "${rust_target}")"
export "CARGO_TARGET_${cargo_env}_LINKER=${toolchain}/${clang_target}${ANDROID_API_LEVEL}-clang"
export "CC_${rust_target//-/_}=${toolchain}/${clang_target}${ANDROID_API_LEVEL}-clang"
export "AR_${rust_target//-/_}=${toolchain}/llvm-ar"

cd "${GENAI_SRC}"
"${HOST_PYTHON}" build.py \
  --android --android_abi "${ANDROID_ABI}" --android_api "${ANDROID_API_LEVEL}" \
  --android_home "${ANDROID_HOME}" --android_ndk_path "${ANDROID_NDK_HOME}" \
  --ort_home "${ORT_HOME}" --config Release --parallel \
  --skip_tests --skip_examples --skip_wheel --use_guidance --no_telemetry \
  --cmake_extra_defines "Rust_CARGO_TARGET=${rust_target}" CMAKE_POLICY_VERSION_MINIMUM=3.5 \
  "FETCHCONTENT_SOURCE_DIR_ONNXRUNTIME_EXTENSIONS=${GENAI_SRC}/.pinned-deps/onnxruntime-extensions" \
  "FETCHCONTENT_SOURCE_DIR_LLGUIDANCE=${guidance_src}"
genai_check_llguidance_lock "${guidance_src}" "${UPSTREAM}"

genai_so="$(find build -name 'libonnxruntime-genai.so' -type f | head -1)"
[ -n "${genai_so}" ] || err "the build made no libonnxruntime-genai.so"
cp "${genai_so}" "${INSTALL_DIR}/lib/"
cp src/ort_genai.h src/ort_genai_c.h "${INSTALL_DIR}/include/"
mkdir -p "${INSTALL_DIR}/licenses/onnxruntime-genai"
cp LICENSE ThirdPartyNotices.txt "${INSTALL_DIR}/licenses/onnxruntime-genai/"
cp "${guidance_src}/LICENSE" "${INSTALL_DIR}/licenses/onnxruntime-genai/llguidance-LICENSE"
genai_install_llguidance_crate_licenses "${guidance_src}" "${INSTALL_DIR}" "${UPSTREAM}" "${rust_target}"
# llguidance links in statically, so the library names its entry points and no libllguidance ships beside it.
grep -q ' OgaCreateModel$' < <("${toolchain}/llvm-nm" -D --defined-only "${INSTALL_DIR}/lib/libonnxruntime-genai.so") \
  || err "libonnxruntime-genai.so exports no OgaCreateModel"
say "GenAI ${genai_tag} for ${ANDROID_ABI} in ${INSTALL_DIR}/lib, with llguidance"

cd /opt
rm -rf "${GENAI_SRC}" "${ORT_HOME}"
