#!/usr/bin/env bash
# build-genai-android.sh <ORT source dir> <install dir>: GenAI with llguidance against the Android ORT just built (LAI-H6).
set -euo pipefail

ORT_SRC="${1:?usage: build-genai-android.sh <ORT source dir> <install dir>}"
INSTALL_DIR="${2:?usage: build-genai-android.sh <ORT source dir> <install dir>}"
: "${ANDROID_ABI:?ANDROID_ABI must be set (android-build-preamble.sh)}"
: "${ANDROID_API_LEVEL:?ANDROID_API_LEVEL must be set}"
UPSTREAM=/opt/scripts/upstream/llguidance
# The desktop chain's build path: OxidANT's verify_chain_build wants it embedded, as on Linux.
GENAI_SRC=/opt/onnxruntime-genai
ORT_HOME=/opt/onnxruntime-genai-android-ort

_ort_source_fetch_lib=/opt/scripts/03-media/onnxruntime/source-fetch.sh
[ -f "${_ort_source_fetch_lib}" ] || _ort_source_fetch_lib="$(dirname "${BASH_SOURCE[0]}")/../build/lib/source-fetch.sh"
# shellcheck disable=SC1090
source "${_ort_source_fetch_lib}"

say() { printf '[genai-android] %s\n' "$*" >&2; }
die() { say "ERROR: $*"; exit 1; }

case "${ANDROID_ABI}" in
  arm64-v8a) rust_target=aarch64-linux-android clang_target=aarch64-linux-android ;;
  x86_64) rust_target=x86_64-linux-android clang_target=x86_64-linux-android ;;
  *) die "no GenAI build wired for Android ABI ${ANDROID_ABI}" ;;
esac

# The pins 20-fetch.sh uses for the desktop GenAI: the same tag and dependency commits, verified.
genai_tag="$(ort_source_pin onnxruntime-genai)" || die "no onnxruntime-genai pin"
genai_tag="${genai_tag%%|*}"
ort_source_fetch onnxruntime-genai "${genai_tag}" https://github.com/microsoft/onnxruntime-genai.git "${GENAI_SRC}" \
  || die "cannot fetch onnxruntime-genai ${genai_tag}"
ext_url="$(ort_source_dep_url "${GENAI_SRC}/cmake/deps.txt" onnxruntime_extensions onnxruntime-extensions)" \
  || die "GenAI deps.txt disagrees with the onnxruntime-extensions pin"
ort_source_fetch onnxruntime-extensions - "${ext_url}" "${GENAI_SRC}/.pinned-deps/onnxruntime-extensions" \
  || die "cannot fetch onnxruntime-extensions"
guidance_url="$(ort_source_dep_url "${GENAI_SRC}/cmake/deps.txt" llguidance llguidance)" \
  || die "GenAI deps.txt disagrees with the llguidance pin"
guidance_src="${GENAI_SRC}/.pinned-deps/llguidance"
ort_source_fetch llguidance - "${guidance_url}" "${guidance_src}" || die "cannot fetch llguidance"
# The hub's security bumps before Corrosion builds it, checked again after (CON333).
bash /opt/scripts/core/apply-patch.sh "${UPSTREAM}/patches/0001-cargo-lock-security-bumps.patch" "${guidance_src}" \
  "llguidance Cargo.lock: the security pins of ${UPSTREAM}/security-pins.txt"
/usr/bin/python3 -I "${UPSTREAM}/check-cargo-lock.py" --lock "${guidance_src}/Cargo.lock" --pins "${UPSTREAM}/security-pins.txt" \
  || die "llguidance locks a crate its security pin refuses"

# GenAI reads ORT_HOME/include flat; the Android install keeps ORT's source layout.
rm -rf "${ORT_HOME}" && mkdir -p "${ORT_HOME}/include" "${ORT_HOME}/lib"
cp "${ORT_SRC}/include/onnxruntime/core/session/"*.h "${ORT_HOME}/include/"
cp "${INSTALL_DIR}/lib/libonnxruntime.so" "${ORT_HOME}/lib/"

rustup target list --installed | grep -qx "${rust_target}" || rustup target add "${rust_target}" \
  || die "no Rust std for ${rust_target}, so llguidance cannot build"
toolchain="${ANDROID_NDK_HOME}/toolchains/llvm/prebuilt/linux-x86_64/bin"
cargo_env="$(tr 'a-z-' 'A-Z_' <<< "${rust_target}")"
export "CARGO_TARGET_${cargo_env}_LINKER=${toolchain}/${clang_target}${ANDROID_API_LEVEL}-clang"
export "CC_${rust_target//-/_}=${toolchain}/${clang_target}${ANDROID_API_LEVEL}-clang"
export "AR_${rust_target//-/_}=${toolchain}/llvm-ar"

cd "${GENAI_SRC}"
# The system Python: apt's python3-requests is there, and build.py imports it.
/usr/bin/python3 build.py \
  --android --android_abi "${ANDROID_ABI}" --android_api "${ANDROID_API_LEVEL}" \
  --android_home "${ANDROID_HOME}" --android_ndk_path "${ANDROID_NDK_HOME}" \
  --ort_home "${ORT_HOME}" --config Release --parallel \
  --skip_tests --skip_examples --skip_wheel --use_guidance --no_telemetry \
  --cmake_extra_defines "Rust_CARGO_TARGET=${rust_target}" CMAKE_POLICY_VERSION_MINIMUM=3.5 \
  "FETCHCONTENT_SOURCE_DIR_ONNXRUNTIME_EXTENSIONS=${GENAI_SRC}/.pinned-deps/onnxruntime-extensions" \
  "FETCHCONTENT_SOURCE_DIR_LLGUIDANCE=${guidance_src}"
/usr/bin/python3 -I "${UPSTREAM}/check-cargo-lock.py" --lock "${guidance_src}/Cargo.lock" --pins "${UPSTREAM}/security-pins.txt" \
  || die "the build rewrote llguidance's lock to a refused crate"

genai_so="$(find build -name 'libonnxruntime-genai.so' -type f | head -1)"
[ -n "${genai_so}" ] || die "the build made no libonnxruntime-genai.so"
cp "${genai_so}" "${INSTALL_DIR}/lib/"
cp src/ort_genai.h src/ort_genai_c.h "${INSTALL_DIR}/include/"
mkdir -p "${INSTALL_DIR}/licenses/onnxruntime-genai"
cp LICENSE ThirdPartyNotices.txt "${INSTALL_DIR}/licenses/onnxruntime-genai/"
cp "${guidance_src}/LICENSE" "${INSTALL_DIR}/licenses/onnxruntime-genai/llguidance-LICENSE"
# The crates llguidance links in ship their own texts, staged as the desktop GenAI stages them (CON327).
crate_home="$(mktemp -d)"
(cd "${guidance_src}" && CARGO_HOME="${crate_home}" cargo fetch --locked) || die "cargo cannot fetch llguidance's locked crates"
CARGO_HOME="${crate_home}" /usr/bin/python3 /opt/scripts/06-packaging/stage-cargo-licenses.py \
  --workspace "${guidance_src}" --root-package llguidance --target "${rust_target}" \
  --policy "${UPSTREAM}/crate-license-policy.json" --output-dir "${INSTALL_DIR}/licenses/onnxruntime-genai/llguidance-crates" \
  || die "cannot stage the licence texts of llguidance's crates"
rm -rf "${crate_home}"
# llguidance links in statically, so the library names its entry points and no libllguidance ships beside it.
"${toolchain}/llvm-nm" -D --defined-only "${INSTALL_DIR}/lib/libonnxruntime-genai.so" | grep -q ' OgaCreateModel$' \
  || die "libonnxruntime-genai.so exports no OgaCreateModel"
say "GenAI ${genai_tag} for ${ANDROID_ABI} in ${INSTALL_DIR}/lib, with llguidance"

cd /opt
rm -rf "${GENAI_SRC}" "${ORT_HOME}"
