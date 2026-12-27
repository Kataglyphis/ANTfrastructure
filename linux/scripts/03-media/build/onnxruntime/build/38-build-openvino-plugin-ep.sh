#!/usr/bin/env bash
# Intel's out-of-tree ONNX Runtime plugin EP for OpenVINO, built against the chain's ORT and the chain's /opt/openvino on amd64: docs/linux-accelerator-images.md#openvino-and-its-onnx-runtime-plugin
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=35-build-migraphx-plugin-ep.sh
source "${SCRIPT_DIR}/35-build-migraphx-plugin-ep.sh"

OVEP_OUTPUT_DIR="${OVEP_OUTPUT_DIR:-/usr/local/lib/onnxruntime-ep-openvino}"
OVEP_ORT_DIR="${OVEP_ORT_DIR:-/usr/local/lib/onnxruntime-cpu}"
OVEP_OPENVINO_DIR="${OVEP_OPENVINO_DIR:-/opt/openvino}"
OVEP_WORK_DIR="${OVEP_WORK_DIR:-/tmp/onnxruntime-ep-openvino}"
OVEP_SO=libonnxruntime_providers_openvino_plugin.so

ovep_source_url() { printf 'https://github.com/onnxruntime/onnxruntime-ep-openvino/archive/refs/tags/v%s.tar.gz' "$1"; }

# <ort dir> <shim dir>: the shared shim plus what this plugin reads: headers as onnxruntime/<name>.h and a ConfigVersion its find_package(onnxruntime 1.30.0) accepts.
ovep_ort_prefix() {
  local dir so version hdr
  dir="$(mgxep_ort_prefix "$1" "$2")" || return 1
  so="$(readlink -f "${dir}/lib/libonnxruntime.so")"; version="${so##*/libonnxruntime.so.}"
  [[ "${version}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { printf 'ERROR: cannot read the ORT version from %s\n' "${so}" >&2; return 1; }
  hdr="$(dirname "$(readlink -f "$(find -L "${dir}/include" -name onnxruntime_cxx_api.h | head -n 1)")")"
  [ -f "${hdr}/onnxruntime_cxx_api.h" ] || { printf 'ERROR: no onnxruntime_cxx_api.h under %s/include\n' "$1" >&2; return 1; }
  rm -f "${dir}/include"; mkdir -p "${dir}/include"; ln -s "${hdr}" "${dir}/include/onnxruntime"
  printf 'set(PACKAGE_VERSION "%s")\nif(PACKAGE_FIND_VERSION VERSION_GREATER PACKAGE_VERSION)\n  set(PACKAGE_VERSION_COMPATIBLE FALSE)\nelse()\n  set(PACKAGE_VERSION_COMPATIBLE TRUE)\nendif()\n' \
    "${version}" > "${dir}/lib/cmake/onnxruntime/onnxruntimeConfigVersion.cmake"
  printf '%s' "${dir}"
}

# <so>: the closure resolves through the shipped /opt/openvino lib dir, as 000-openvino.conf makes it in the image, and links OpenVINO's runtime.
ovep_closure_report() {
  LD_LIBRARY_PATH="${OVEP_OPENVINO_DIR}/${OPENVINO_LIBDIR_REL}${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}" ldd "$1"
}
ovep_closure_ok() { plugin_ep_closure_links "$1" ovep_closure_report 'libopenvino\.so\.[0-9.]+' libopenvino.so; }
ovep_verify_library() { plugin_ep_verify_library "$1" ovep_closure_ok; }

# The pinned source and every seed into the work tree; sets OVEP_VERSION, OVEP_SHA, OVEP_SRC and the OVEP_DEFINES the configure takes.
ovep_sources() {
  local work="${OVEP_WORK_DIR}" declared seeded
  OVEP_VERSION="$(mgxep_pin ORT_OPENVINO_EP_VERSION)"; OVEP_SHA="$(plugin_ep_sha_pin ORT_OPENVINO_EP_SOURCE_SHA256)"
  OVEP_SRC="$(plugin_ep_source onnxruntime-ep-openvino "$(ovep_source_url "${OVEP_VERSION}")" ORT_OPENVINO_EP_SOURCE_SHA256 "${work}")"
  [ "$(tr -d '[:space:]' < "${OVEP_SRC}/VERSION_NUMBER")" = "${OVEP_VERSION}" ] || err "the v${OVEP_VERSION} tarball's VERSION_NUMBER is not ${OVEP_VERSION}"
  declared="${work}/declared.txt"; seeded="${work}/seeded.txt"
  plugin_ep_declared_git "${OVEP_SRC}/cmake/deps.cmake" > "${declared}"
  OVEP_DEFINES=()
  plugin_ep_git_seed_all openvino "${work}" "${seeded}" OVEP_DEFINES
  plugin_ep_assert_seeded "${declared}" "${seeded}" ""
}

# <work dir> <file name>: the module from the plugin's own install rule; the build tree's copy has an empty run path entry.
ovep_installed_module() {
  cmake --install "$1/build/plugin" --prefix "$1/install" >&2 || return 1
  plugin_ep_built_module "$1/install" "$2"
}

# Configure against the chain ORT and /opt/openvino, build, and name the module in OVEP_SO_PATH.
ovep_compile() {
  local work="${OVEP_WORK_DIR}" ort_prefix
  ort_prefix="$(ovep_ort_prefix "${OVEP_ORT_DIR}" "${work}/ort")"
  # shellcheck disable=SC2034  # filled and read through namerefs
  local -a cmake_args=()
  plugin_ep_cmake_args cmake_args "${OVEP_SRC}" "${work}" "-DOpenVINO_DIR=${OVEP_OPENVINO_DIR}/runtime/cmake" "-DGIT_COMMIT_ID=v${OVEP_VERSION}" \
    -DOVEP_PLUGIN_PRODUCTION_BUILD=ON -DOVEP_PLUGIN_BUILD_TESTS=OFF -DOVEP_PLUGIN_BUILD_TOOLS=OFF
  info ">>> OpenVINO plugin EP ${OVEP_VERSION}: ${#OVEP_DEFINES[@]} pinned seeds, ${JOBS} jobs, OpenVINO at ${OVEP_OPENVINO_DIR}"
  ONNXRUNTIME_ROOT_DIR="${ort_prefix}" INTEL_OPENVINO_DIR="${OVEP_OPENVINO_DIR}" plugin_ep_configure_and_build "${work}" cmake_args OVEP_DEFINES
  OVEP_SO_PATH="$(readlink -f "$(ovep_installed_module "${work}" "${OVEP_SO}.${OVEP_VERSION}")")"
}

# Install the module under its loader name with every licence text linked into it, write the provenance, and pass G2.
ovep_stage() {
  local ov
  local -a g2
  ov="$(cat "${OVEP_OPENVINO_DIR}/provenance.txt")" || err "${OVEP_OPENVINO_DIR} has no provenance.txt naming the OpenVINO it was built from"
  plugin_ep_install "${OVEP_SO_PATH}" "${OVEP_OUTPUT_DIR}" onnxruntime-ep-openvino "${OVEP_SRC}" "${OVEP_WORK_DIR}" LICENSE third-party-programs.txt
  mv "${OVEP_OUTPUT_DIR}/lib/${OVEP_SO_PATH##*/}" "${OVEP_OUTPUT_DIR}/lib/${OVEP_SO}"
  plugin_ep_provenance "${OVEP_OUTPUT_DIR}" "onnxruntime-ep-openvino ${OVEP_VERSION}" "source-sha256 ${OVEP_SHA}" "${ov}"
  plugin_ep_g2_records g2 "${OVEP_WORK_DIR}"
  ort_assert_chain_only openvino-ep --stamp "${OVEP_OUTPUT_DIR}/ort-provenance/openvino-ep.json" --chain "${OVEP_ORT_DIR}" "${g2[@]}" \
    || err "the OpenVINO plugin's build inputs reach an ONNX Runtime other than the chain's"
}

ovep_build() {
  # The empty tree keeps the media merge's COPY valid on the arches that do not build it.
  case "${TARGET_ARCH:-${TARGETARCH:-}}" in
    amd64|x86_64) ;;
    *) plugin_ep_skip "${OVEP_OUTPUT_DIR}" "Skipping the OpenVINO plugin EP (amd64 only, target ${TARGET_ARCH:-${TARGETARCH:-<unset>}})"; return 0 ;;
  esac
  plugin_ep_build_env "${OVEP_WORK_DIR}"
  # shellcheck source=../../../../01-core/cmake-cache-linker.sh
  source "${PLUGIN_EP_CORE}/cmake-cache-linker.sh"
  # shellcheck source=../../../ort-provenance.sh
  source "${SCRIPT_DIR}/../../../ort-provenance.sh"
  [ -f "${OVEP_OPENVINO_DIR}/runtime/cmake/OpenVINOConfig.cmake" ] || err "amd64 builds the OpenVINO plugin EP, but ${OVEP_OPENVINO_DIR} holds no OpenVINO"
  ovep_sources
  ovep_compile
  ovep_stage
  plugin_ep_finish "${OVEP_OUTPUT_DIR}" "${OVEP_SO}" "OpenVINO plugin EP" ovep_verify_library
}

# shellcheck source=../../openvino/openvino-common.sh
source "${SCRIPT_DIR}/../../openvino/openvino-common.sh"
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  plugin_ep_main ovep_build ovep_verify_library "${OVEP_OUTPUT_DIR}/lib/${OVEP_SO}" "$@"
fi
