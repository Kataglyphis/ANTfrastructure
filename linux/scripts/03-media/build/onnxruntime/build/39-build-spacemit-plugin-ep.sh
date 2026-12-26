#!/usr/bin/env bash
# SpacemiT's plugin EP for the K3's AI cores, cross-built with SpacemiT's GCC against the chain's ORT on riscv64: docs/riscv64-rva23-baseline.md#the-onnx-runtime-plugin-for-the-k3s-ai-cores
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=35-build-migraphx-plugin-ep.sh
source "${SCRIPT_DIR}/35-build-migraphx-plugin-ep.sh"

SMTEP_OUTPUT_DIR="${SMTEP_OUTPUT_DIR:-/usr/local/lib/onnxruntime-ep-spacemit}"
SMTEP_ORT_DIR="${SMTEP_ORT_DIR:-/usr/local/lib/onnxruntime-cpu}"
# Not /tmp: the unpacked compiler takes 3 GB, and the stage's /tmp is memory.
SMTEP_WORK_DIR="${SMTEP_WORK_DIR:-/var/tmp/onnxruntime-ep-spacemit}"
SMTEP_SO=libonnxruntime_ep_spacemit.so
# What the module loads from its own folder: its own core, built here, and SpacemiT's finished runtime.
SMTEP_BESIDE=(libspacemit_core.so.2 libspert.so.1)

smtep_toolchain_url() { printf 'https://github.com/spacemit-com/toolchain/releases/download/v%s/spacemit-toolchain-linux-glibc-x86_64-v%s.tar.xz' "$1" "$1"; }

# <plugin source> <archive dir>: rewrites the source's cmake/deps.txt to the archives of spacemit-ep-deps.txt, fetched by our sha256; what is not in the table loses its URL, so the build cannot download it.
smtep_seed_deps() {
  local deps="$1/cmake/deps.txt" dl="$2" name sha row url archive
  local out="$1/cmake/deps.pinned"
  mkdir -p "${dl}"; : > "${out}"
  while IFS='|' read -r name sha; do
    case "${name}" in ''|\#*) continue ;; esac
    [[ "${sha}" =~ ^[0-9a-f]{64}$ ]] || { printf 'ERROR: %s has no 64-hex sha256 in spacemit-ep-deps.txt\n' "${name}" >&2; return 1; }
    row="$(grep -E "^${name};" "${deps}")" || { printf 'ERROR: the plugin source no longer names %s\n' "${name}" >&2; return 1; }
    url="$(printf '%s' "${row}" | cut -d';' -f2 | tr '|' '\n' | grep -v '^https\?://nexus\.' | head -n 1 || true)"
    [ -n "${url}" ] || { printf 'ERROR: %s has no public URL\n' "${name}" >&2; return 1; }
    archive="${dl}/${name}-${url##*/}"
    download_verified_file "${url}" "${sha}" "${archive}" || return 1
    printf '%s;%s;%s\n' "${name}" "${archive}" "${row##*;}" >> "${out}"
  done < "${SMTEP_DEPS_TABLE:-${SCRIPT_DIR}/spacemit-ep-deps.txt}"
  [ -s "${out}" ] || { printf 'ERROR: spacemit-ep-deps.txt names no dependency\n' >&2; return 1; }
  mv "${out}" "${deps}"
}

# <ort dir> <shim dir>: the plugin looks for onnxruntime_c_api.h directly under include/, where the chain keeps core/session/.
smtep_ort_prefix() {
  local dir header
  dir="$(mgxep_ort_prefix "$1" "$2")" || return 1
  header="$(readlink -f "$(find -L "${dir}/include" -name onnxruntime_c_api.h | head -n 1)")"
  rm -f "${dir}/include"; ln -s "${header%/*}" "${dir}/include"
  printf '%s' "${dir}"
}

# <so>: every library it needs is the chain's ORT, one of SMTEP_BESIDE in its folder or the C/C++ runtime.
smtep_closure_ok() { plugin_ep_needed_ok "$1" "${SMTEP_ORT_DIR}" 'libspacemit_core\.so|libspert\.so' SpacemiT; }

# <so>: the exports, a run path of the module's own folder, and the closure of the module and of everything it loads from there.
smtep_verify_library() {
  local rc=0 lib
  plugin_ep_verify_library "$1" smtep_closure_ok || rc=1
  for lib in "${SMTEP_BESIDE[@]}"; do
    if [ -e "${1%/*}/${lib}" ]; then smtep_closure_ok "${1%/*}/${lib}" || rc=1
    else printf 'ERROR: %s is missing beside %s\n' "${lib}" "$1" >&2; rc=1; fi
  done
  plugin_ep_dynamic_has "$1" '\((RPATH|RUNPATH)\).*\[\$ORIGIN\]' "has a run path that is not \$ORIGIN alone" || rc=1
  return "${rc}"
}

# The compiler, the plugin with its kernels in place, every archive the build unpacks, and mimalloc's licence.
smtep_sources() {
  local work="${SMTEP_WORK_DIR}" version kernels url
  mkdir -p "${work}/dl"
  version="$(mgxep_pin SPACEMIT_TOOLCHAIN_VERSION)"; url="$(smtep_toolchain_url "${version}")"
  download_verified_file "${url}" "$(plugin_ep_sha_pin SPACEMIT_TOOLCHAIN_SHA256)" "${work}/dl/${url##*/}"
  mgxep_extract "${work}/dl/${url##*/}" "${work}/toolchain"; rm -f "${work}/dl/${url##*/}"
  SMTEP_COMMIT="$(mgxep_pin ORT_SPACEMIT_EP_COMMIT)"; kernels="$(mgxep_pin ORT_SPACEMIT_EP_KERNEL_COMMIT)"
  SMTEP_SRC="$(plugin_ep_source spacemit-ep "https://github.com/spacemit-com/spacemit-ep/archive/${SMTEP_COMMIT}.tar.gz" ORT_SPACEMIT_EP_SOURCE_SHA256 "${work}")"
  rm -rf "${SMTEP_SRC}/thirdparty/spine-kernel"
  mv "$(plugin_ep_source spine-kernel "https://github.com/spacemit-com/spine-kernel/archive/${kernels}.tar.gz" ORT_SPACEMIT_EP_KERNEL_SHA256 "${work}")" "${SMTEP_SRC}/thirdparty/spine-kernel"
  smtep_seed_deps "${SMTEP_SRC}" "${work}/deps"
  version="$(mgxep_pin SPERT_MIMALLOC_VERSION)"
  download_verified_file "https://raw.githubusercontent.com/microsoft/mimalloc/v${version}/LICENSE" "$(plugin_ep_sha_pin SPERT_MIMALLOC_LICENSE_SHA256)" "${work}/mimalloc-LICENSE"
}

# SpacemiT's GCC alone: the chain's flags and its compiler cache belong to another compiler, and isl's release tarball needs no autotools.
smtep_compile() {
  local work="${SMTEP_WORK_DIR}" ort_prefix
  ort_prefix="$(smtep_ort_prefix "${SMTEP_ORT_DIR}" "${work}/ort")"
  local -a clean=(env -u CC -u CXX -u CPP -u AR -u CFLAGS -u CXXFLAGS -u CPPFLAGS -u LDFLAGS -u CMAKE_TOOLCHAIN_FILE -u CMAKE_C_COMPILER_LAUNCHER -u CMAKE_CXX_COMPILER_LAUNCHER
    ACLOCAL=true AUTOMAKE=true AUTOCONF=true AUTOHEADER=true "RISCV_ROOT_PATH=${work}/toolchain")
  info ">>> SpacemiT plugin EP ${SMTEP_COMMIT:0:12}: ${JOBS} jobs, chain ORT at ${SMTEP_ORT_DIR}"
  "${clean[@]}" cmake -S "${SMTEP_SRC}" -B "${work}/build" -G Ninja -DCMAKE_BUILD_TYPE=Release \
    "-DCMAKE_TOOLCHAIN_FILE=${SMTEP_SRC}/cmake/linux_riscv64.toolchain.cmake" "-DONNXRUNTIME_INSTALL_DIR=${ort_prefix}" "-DCMAKE_INSTALL_PREFIX=${work}/sdk" \
    -DSPACEMIT_EP_BUILD_{TESTS,BENCHMARKS,TOOLS,SAMPLES,PYTHON,EPC_PYTHON,DUMP_IO_TENSOR}=OFF -DSPACEMIT_EP_KERNEL_DEBUG_PROFILE{,_DETAIL}=OFF \
    2>&1 | tee "${work}/configure.log"
  "${clean[@]}" cmake --build "${work}/build" --parallel "${JOBS}"
  "${clean[@]}" cmake --install "${work}/build" > "${work}/install.log"
}

# The module and SpacemiT's finished runtime with every licence text, the provenance, and G2 over the build's inputs.
smtep_stage() {
  local work="${SMTEP_WORK_DIR}" out="${SMTEP_OUTPUT_DIR}" spert dir name
  local -a g2
  plugin_ep_install_module "$(readlink -f "${work}/sdk/lib/${SMTEP_SO}")" "${out}" spacemit-ep "${SMTEP_SRC}" LICENSE LICENSES THIRD-PARTY-NOTICES.md
  [ -e "${out}/lib/${SMTEP_SO}" ] || mv "${out}"/lib/"${SMTEP_SO}".* "${out}/lib/${SMTEP_SO}"
  spert="$(find "${work}/build/_deps/spine_runtime_sdk-src/lib" -name 'libspert.so.[0-9]*.[0-9]*' -type f | head -n 1)"
  [ -n "${spert}" ] || err "SpacemiT's runtime package holds no libspert.so.N.N.N"
  install -m 0644 "${spert}" "${out}/lib/libspert.so.1"
  install -m 0644 "$(readlink -f "${work}/sdk/lib/libspacemit_core.so.2")" "${out}/lib/libspacemit_core.so.2"
  "${work}/toolchain/bin/riscv64-unknown-linux-gnu-strip" --strip-unneeded "${out}/lib/${SMTEP_SO}" "${out}/lib/libspacemit_core.so.2"
  for dir in "${work}"/build/_deps/*-src "${work}/build/isl-prefix/src/isl" "${SMTEP_SRC}/thirdparty/spine-kernel"; do
    name="${dir##*/}"; name="${name%-src}"
    [ "${name}" != protoc_binary ] || continue
    mkdir -p "${out}/licenses/${name}"
    find "${dir}" -maxdepth 1 \( -iname 'LICENSE*' -o -iname 'COPYING*' \) -type f -exec cp -a {} "${out}/licenses/${name}/" \;
    # mp11's archive names the Boost licence and does not hold it.
    [ "${name}" != mp11 ] || cp "${SMTEP_SRC}/LICENSES/BSL-1.0.txt" "${out}/licenses/${name}/"
    [ -n "$(ls -A "${out}/licenses/${name}")" ] || err "${name} is linked into the plugin and brings no licence text"
  done
  install -D -m 0644 "${work}/mimalloc-LICENSE" "${out}/licenses/mimalloc/LICENSE"
  plugin_ep_provenance "${out}" "spacemit-ep ${SMTEP_COMMIT}" "source-sha256 ${ORT_SPACEMIT_EP_SOURCE_SHA256}" "spine-kernel ${ORT_SPACEMIT_EP_KERNEL_COMMIT}" \
    "libspert.so.1 ${spert##*libspert.so.} (SpacemiT's finished file, no source published)"
  plugin_ep_g2_records g2 "${work}"
  ort_assert_chain_only spacemit-ep --stamp "${out}/ort-provenance/spacemit-ep.json" --chain "${SMTEP_ORT_DIR}" "${g2[@]}" \
    || err "the SpacemiT plugin's build inputs reach an ONNX Runtime other than the chain's"
}

smtep_build() {
  # The empty tree keeps the media merge's COPY valid on the arches that do not build it.
  case "${TARGET_ARCH:-${TARGETARCH:-}}" in
    riscv64) ;;
    *) plugin_ep_skip "${SMTEP_OUTPUT_DIR}" "Skipping the SpacemiT plugin EP (riscv64 only, target ${TARGET_ARCH:-${TARGETARCH:-<unset>}})"; return 0 ;;
  esac
  plugin_ep_build_env "${SMTEP_WORK_DIR}"
  # shellcheck source=../../../ort-provenance.sh
  source "${SCRIPT_DIR}/../../../ort-provenance.sh"
  smtep_sources
  smtep_compile
  smtep_stage
  plugin_ep_finish "${SMTEP_OUTPUT_DIR}" "${SMTEP_SO}" "SpacemiT plugin EP" smtep_verify_library
  rm -rf "${SMTEP_WORK_DIR}"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  plugin_ep_main smtep_build smtep_verify_library "${SMTEP_OUTPUT_DIR}/lib/${SMTEP_SO}" "$@"
fi
