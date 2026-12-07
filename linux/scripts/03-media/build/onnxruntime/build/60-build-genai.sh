#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/lib/common.sh"

# <src_dir> <out_dir>: both headers or no build, since the C, C++ and Rust bindings compile against them.
genai_copy_headers() {
  local hdr
  for hdr in ort_genai.h ort_genai_c.h; do
    [ -s "$1/src/${hdr}" ] || err "GenAI header ${hdr} not found in $1/src"
    cp "$1/src/${hdr}" "$2/include/" || err "cannot copy GenAI header ${hdr} to $2/include"
  done
  info "Copied GenAI headers to $2/include/"
}

# <llguidance src> <upstream dir>: llguidance's lock pins crates with advisories; the hub's bumps go in before Corrosion builds (CON333).
genai_patch_llguidance_lock() {
  bash "${GENAI_APPLY_PATCH:-/opt/scripts/core/apply-patch.sh}" "$2/patches/0001-cargo-lock-security-bumps.patch" "$1" \
    "llguidance Cargo.lock: the security pins of $2/security-pins.txt" || err "cannot apply llguidance's lock bumps to $1"
  genai_check_llguidance_lock "$1" "$2"
}

# <llguidance src> <upstream dir>: after the build too, so a lock cargo rewrote cannot ship a refused version.
genai_check_llguidance_lock() {
  "${HOST_PYTHON:-python3}" -I "$2/check-cargo-lock.py" --lock "$1/Cargo.lock" --pins "$2/security-pins.txt" \
    || err "llguidance at $1 locks a crate its security pin refuses"
}

# <src_dir> <out_dir>: consumers ship GenAI and its static llguidance, so the install carries their original texts (CON327).
genai_install_licenses() {
  local dest="$2/licenses/onnxruntime-genai" name guidance
  mkdir -p "${dest}" || err "cannot create ${dest}"
  for name in LICENSE ThirdPartyNotices.txt; do
    [ -s "$1/${name}" ] || err "GenAI source has no ${name} at $1"
    cp "$1/${name}" "${dest}/" || err "cannot copy GenAI ${name} to ${dest}"
  done
  # The pinned llguidance copy is GenAI's FetchContent source since CON333; build/ holds it when FetchContent cloned it.
  guidance="$(find "$1/.pinned-deps/llguidance" "$1/build" -maxdepth 6 -path '*llguidance*' -type f -name LICENSE 2>/dev/null | sort | head -1)"
  if [ -n "${guidance}" ]; then
    cp "${guidance}" "${dest}/llguidance-LICENSE" || err "cannot copy ${guidance} to ${dest}"
  else
    warn "no llguidance LICENSE under $1/build: this GenAI was built without --use_guidance"
  fi
  info "GenAI licence texts in ${dest}: $(ls "${dest}" | tr '\n' ' ')"
}

# Corrosion's cargo target: the cross lane's, else rustc's host.
genai_rust_target() {
  if [ "${GENAI_CROSS_BUILD:-false}" = true ]; then
    [ -n "${CROSS_RUST_TARGET:-}" ] || err "cross GenAI build without CROSS_RUST_TARGET"
    printf '%s\n' "${CROSS_RUST_TARGET}"
  else
    rustc -vV | sed -n 's/^host: //p'
  fi
}

# <llguidance src> <out_dir> <upstream dir> <rust target>: the crates llguidance links in ship their own texts too (CON327).
genai_install_llguidance_crate_licenses() {
  local dest="$2/licenses/onnxruntime-genai/llguidance-crates" home
  rm -rf "${dest}" || err "cannot clear ${dest}"
  # A scratch CARGO_HOME, so the whole lock's crates never land in the image's /usr/local/cargo layer.
  home="$(mktemp -d "${TMPDIR:-/tmp}/genai-crate-licenses.XXXXXX")" || err "cannot create a scratch CARGO_HOME"
  # The build downloads only what it compiles; cargo metadata reads every locked crate, the host's too.
  local failed=""
  (cd "$1" && CARGO_HOME="${home}" "${GENAI_CARGO:-cargo}" fetch --locked) || failed="cargo cannot fetch llguidance's locked crates into ${home}"
  [ -n "${failed}" ] || CARGO_HOME="${home}" "${HOST_PYTHON:-python3}" "${GENAI_CARGO_LICENSE_STAGER:-/opt/scripts/06-packaging/stage-cargo-licenses.py}" \
    --workspace "$1" --root-package llguidance --target "$4" --policy "$3/crate-license-policy.json" --output-dir "${dest}" \
    || failed="cannot stage the licence texts of llguidance's crates from $1 into ${dest}"
  # The scratch CARGO_HOME goes before a refusal, so a failed stage leaves nothing in TMPDIR.
  rm -rf "${home}"
  [ -z "${failed}" ] || err "${failed}"
}

# <file>: its RUNPATH or RPATH as readelf prints it, empty when it has none.
genai_read_run_path() {
  local dynamic
  dynamic="$(LC_ALL=C readelf -dW "$1" 2>/dev/null)" || return 1
  sed -n 's/^.*(\(RUNPATH\|RPATH\)).*: \[\(.*\)\]$/\2/p' <<< "${dynamic}"
}

# <run path>: CMake before 4.5 strips the cross toolchain's CMAKE_SYSROOT=/ off each build-tree entry, and every CMake pads it with ':'.
genai_absolute_run_path() {
  local entry out="" rest="$1:"
  while [ -n "${rest}" ]; do
    entry="${rest%%:*}" rest="${rest#*:}"
    case "${entry}" in
      "") continue ;;
      /* | '$ORIGIN' | '$ORIGIN/'* | '${ORIGIN}' | '${ORIGIN}/'*) ;;
      *) entry="/${entry}" ;;
    esac
    out="${out:+${out}:}${entry}"
  done
  printf '%s\n' "${out}"
}

# <dir>: build-tree copies keep CMake's run path, so ld.so would search the working directory; GENAI_RUN_PATHS_FIXED counts the patched ones.
genai_fix_run_paths() {
  local so have want got
  GENAI_RUN_PATHS_FIXED=0
  while IFS= read -r so; do
    have="$(genai_read_run_path "${so}")" || err "readelf cannot read ${so}"
    want="$(genai_absolute_run_path "${have}")"
    [ "${want}" != "${have}" ] || continue
    if [ -n "${want}" ]; then
      patchelf --set-rpath "${want}" "${so}" || err "patchelf cannot set the run path of ${so}"
    else
      patchelf --remove-rpath "${so}" || err "patchelf cannot remove the run path of ${so}"
    fi
    got="$(genai_read_run_path "${so}")" || err "readelf cannot read ${so} after patchelf"
    [ "${got}" = "${want}" ] || err "${so}: run path reads '${got}' after patchelf, not '${want}'"
    info "GenAI run path of ${so##*/}: '${have}' -> '${got}'"
    GENAI_RUN_PATHS_FIXED=$((GENAI_RUN_PATHS_FIXED + 1))
  done < <(find "$1" -maxdepth 1 -type f -name 'libonnxruntime-genai*.so*' | sort)
}

# <wheel dir>: each GenAI wheel embeds the same build-tree libraries, and a cross wheel gets no auditwheel repair.
genai_fix_wheel_run_paths() {
  local whl tmp pkg
  local -a packed
  for whl in "$1"/onnxruntime_genai*.whl; do
    [ -f "${whl}" ] || continue
    tmp="$(mktemp -d)"
    wheel_archive_run unpack "${whl}" "${tmp}/unpacked" "${HOST_PYTHON}" || err "cannot unpack ${whl}"
    pkg="$(find "${tmp}/unpacked" -mindepth 2 -maxdepth 2 -type d -name onnxruntime_genai | head -1)"
    [ -n "${pkg}" ] || err "${whl} has no onnxruntime_genai package"
    genai_fix_run_paths "${pkg}"
    # A wheel whose run paths are already clean keeps its bytes, RECORD and zip timestamps.
    if [ "${GENAI_RUN_PATHS_FIXED}" -eq 0 ]; then
      rm -rf "${tmp}"
      continue
    fi
    wheel_archive_run pack "${pkg%/*}" "${tmp}" "${HOST_PYTHON}" || err "cannot repack ${whl}"
    packed=("${tmp}"/*.whl)
    [ "${#packed[@]}" -eq 1 ] && [ -f "${packed[0]}" ] || err "repacking ${whl} did not make exactly one wheel"
    mv -f "${packed[0]}" "${whl}" || err "cannot replace ${whl}"
    rm -rf "${tmp}"
  done
}

parse_common_args "$@"
detect_jobs

setup_host_python_environment
HOST_PYTHON="${HOST_PYTHON_BIN}"

# A skip still creates the output tree, so the Dockerfile's COPY --from=onnxruntime succeeds.
[[ "${BUILD_GENAI}" != "true" ]] && {
  info "Skipping GenAI build (BUILD_GENAI=${BUILD_GENAI})"
  ensure_onnx_output_tree "${GENAI_OUTPUT_DIR}"
  echo "[INFO] Created placeholder GenAI output dir: ${GENAI_OUTPUT_DIR}"
  exit 0
}

ARCH="$(arch_oci 2>/dev/null || uname -m 2>/dev/null || echo unknown)"

# See docs/gen1-riscv64-genai.md § The escape hatch: `GENAI_ALLOW_RISCV64`
GENAI_ALLOW_RISCV64="${GENAI_ALLOW_RISCV64:-false}"
if [ "${ARCH}" = "riscv64" ] && [ "${GENAI_ALLOW_RISCV64}" != "true" ]; then
  info "Skipping onnxruntime-genai on ${ARCH}: GENAI_ALLOW_RISCV64=${GENAI_ALLOW_RISCV64} (GEN1 escape hatch)"
  # Create placeholder output directories so later Dockerfile COPYs succeed
  ensure_onnx_output_tree "${GENAI_OUTPUT_DIR}"
  # See docs/gen1-riscv64-genai.md § The `.gen1-lane-off` marker
  : > "${GENAI_OUTPUT_DIR}/.gen1-lane-off" 2>/dev/null || true
  echo "[INFO] Created placeholder GenAI output dir (GEN1 lane off): ${GENAI_OUTPUT_DIR}" || true
  exit 0
fi

# The cross allowlist must match verify-media-artifacts.sh's onnxruntime-genai arm.
GENAI_CROSS_BUILD=false
if cross_build_is_active; then
  case "${ARCH}" in
    arm64|riscv64) ;;
    *)
      info "Skipping onnxruntime-genai cross build for ${ARCH}: only the arm64/riscv64 cross lanes are wired (see GENAI-DRIFT, GEN1)"
      ensure_onnx_output_tree "${GENAI_OUTPUT_DIR}"
      exit 0
      ;;
  esac
  command -v setup_linux_cross_env >/dev/null 2>&1 \
    || err "cross mode but setup_linux_cross_env is unavailable (01-core cross-env.sh not loaded)"
  if ! { command -v cross_target_python_dev_ready >/dev/null 2>&1 && cross_target_python_dev_ready; }; then
    # Without target Python dev files the binding would compile against the host's headers.
    warn "Skipping onnxruntime-genai ${ARCH} cross build: target Python dev files not ready (GENAI-DRIFT stays open; the app lock's PyPI genai fills in)"
    ensure_onnx_output_tree "${GENAI_OUTPUT_DIR}"
    # The lane is on, so the verifier still fails; this file makes it name the real cause.
    printf 'target Python dev files not ready\n' \
      > "${GENAI_OUTPUT_DIR}/.gen1-skip-reason" 2>/dev/null || true
    exit 0
  fi
  setup_linux_cross_env
  GENAI_CROSS_BUILD=true
  info "Cross-building onnxruntime-genai for ${ARCH} (triplet ${CROSS_TARGET_TRIPLET}, rust target ${CROSS_RUST_TARGET})"
fi

info "Checking for ONNX Runtime at: ${NATIVE_CPU_OUTPUT_DIR}"
info "NATIVE_CPU_OUTPUT_DIR=${NATIVE_CPU_OUTPUT_DIR}"

if [[ ! -d "${NATIVE_CPU_OUTPUT_DIR}/lib" ]]; then
  err "Native CPU build lib directory not found at ${NATIVE_CPU_OUTPUT_DIR}/lib. Run 30-build-native.sh first."
fi

info "Contents of ${NATIVE_CPU_OUTPUT_DIR}/lib:"
ls -la "${NATIVE_CPU_OUTPUT_DIR}/lib/" || true

if [[ -z "$(ls -A "${NATIVE_CPU_OUTPUT_DIR}/lib"/*.so* 2>/dev/null)" ]]; then
  err "No .so files found in ${NATIVE_CPU_OUTPUT_DIR}/lib. Run 30-build-native.sh first."
fi

ensure_onnxruntime_symlink "${NATIVE_CPU_OUTPUT_DIR}"
if [[ ! -e "${NATIVE_CPU_OUTPUT_DIR}/lib/libonnxruntime.so" ]] && [[ ! -L "${NATIVE_CPU_OUTPUT_DIR}/lib/libonnxruntime.so" ]]; then
  err "No libonnxruntime.so* files found in ${NATIVE_CPU_OUTPUT_DIR}/lib"
fi

if [[ ! -f "${NATIVE_CPU_OUTPUT_DIR}/include/onnxruntime_c_api.h" ]]; then
  err "ONNX Runtime header not found at ${NATIVE_CPU_OUTPUT_DIR}/include/onnxruntime_c_api.h. Run 30-build-native.sh first."
fi
info "Found onnxruntime_c_api.h at ${NATIVE_CPU_OUTPUT_DIR}/include/onnxruntime_c_api.h"

[[ -d "${GENAI_SRC_DIR}" ]] || err "GenAI source not found at ${GENAI_SRC_DIR}. Run 20-fetch.sh first."

# See docs/gen1-riscv64-genai.md § The upstream patch: `cmake/target_platform.cmake`
if [ "${ARCH}" = "riscv64" ]; then
  _genai_apply_patch="/opt/scripts/core/apply-patch.sh"
  _genai_patch_file="/opt/scripts/patches/onnxruntime-genai/001-riscv64-target-platform.patch"
  [ -f "${_genai_patch_file}" ] \
    || err "GEN1: riscv64 genai patch not found at ${_genai_patch_file} — is linux/scripts/patches bind-mounted into the genai RUN (Dockerfile.media)?"
  bash "${_genai_apply_patch}" "${_genai_patch_file}" "${GENAI_SRC_DIR}" \
    "onnxruntime-genai riscv64: teach cmake/target_platform.cmake the riscv64 arm (GEN1)"
fi

info ">>> GenAI build: ${GENAI_CONFIG} (${JOBS} parallel jobs)"

info "Using existing Python virtual environment (expected at /opt/python/.venv)"

# G2 grades this RUN's shared uv cache, so a PyPI ORT that an earlier build cached there must go first.
command -v uv >/dev/null 2>&1 && uv cache clean onnxruntime >/dev/null 2>&1 || true

info "Installing Python build dependencies (pip, numpy, wheel, setuptools, requests)"
ensure_uv_python_packages "${HOST_PYTHON}" pip numpy wheel setuptools requests

info "Using Python: ${HOST_PYTHON}"
info "NumPy version: $(${HOST_PYTHON} -c 'import numpy; print(numpy.__version__)')"

ensure_onnx_output_tree "${GENAI_OUTPUT_DIR}"

cd "${GENAI_SRC_DIR}"

# See docs/gen1-riscv64-genai.md § The riscv64-only preflight
GENAI_GUIDANCE_ARGS=(--use_guidance)
if [ "${ARCH}" = "riscv64" ]; then
  _genai_rust_target="${CROSS_RUST_TARGET:-}"
  if [ -z "${_genai_rust_target}" ] && command -v rust_target_triple_for_arch >/dev/null 2>&1; then
    _genai_rust_target="$(rust_target_triple_for_arch "${ARCH}" 2>/dev/null || true)"
  fi
  if [ -n "${_genai_rust_target}" ] && command -v rustup >/dev/null 2>&1 \
     && _genai_rust_installed="$(rustup target list --installed 2>/dev/null)" \
     && [ -n "${_genai_rust_installed}" ] \
     && ! grep -qx -- "${_genai_rust_target}" <<<"${_genai_rust_installed}"; then
    warn "GEN1: rustup has no std for ${_genai_rust_target} — dropping --use_guidance for ${ARCH} so Corrosion cannot abort the stage (the wheel ships WITHOUT llguidance; fix install-rust.sh/CROSS_TARGETS and rebuild to restore parity)"
    GENAI_GUIDANCE_ARGS=()
  fi
fi

GENAI_BASE_ARGS=(
  --config "${GENAI_CONFIG}"
  --skip_tests
  --skip_examples
  ${GENAI_GUIDANCE_ARGS[@]+"${GENAI_GUIDANCE_ARGS[@]}"}
  # GenAI's telemetry defaults on and fetches the 1DS SDK, whose vendored sqlite fails GCC 16's -Werror.
  --no_telemetry
  --cmake_extra_defines
  "CMAKE_POLICY_VERSION_MINIMUM=${CMAKE_POLICY_VERSION_MINIMUM}"
)
_genai_extensions_src="$(genai_extensions_src_dir)"
[ -d "${_genai_extensions_src}/.git" ] || err "verified onnxruntime-extensions source missing at ${_genai_extensions_src}; run 20-fetch.sh first"
GENAI_BASE_ARGS+=(--cmake_extra_defines "FETCHCONTENT_SOURCE_DIR_ONNXRUNTIME_EXTENSIONS=${_genai_extensions_src}")
_genai_llguidance_src="" _genai_llguidance_upstream=/opt/scripts/upstream/llguidance
if [ "${#GENAI_GUIDANCE_ARGS[@]}" -gt 0 ]; then
  _genai_llguidance_src="$(genai_llguidance_src_dir)"
  [ -d "${_genai_llguidance_src}/.git" ] || err "verified llguidance source missing at ${_genai_llguidance_src}; run 20-fetch.sh first"
  genai_patch_llguidance_lock "${_genai_llguidance_src}" "${_genai_llguidance_upstream}"
  GENAI_BASE_ARGS+=(--cmake_extra_defines "FETCHCONTENT_SOURCE_DIR_LLGUIDANCE=${_genai_llguidance_src}")
fi

append_onnx_lld_build_args GENAI_BASE_ARGS
append_onnx_ccache_build_args GENAI_BASE_ARGS

_GENAI_MODULE_EXT=""
if [ "${GENAI_CROSS_BUILD}" = "true" ]; then
  _genai_target_py_include="$(cross_target_python_include_dir)" \
    || err "cross_target_python_include_dir failed despite cross_target_python_dev_ready passing"
  _genai_py_mm="$(host_python_major_minor)" || err "cannot resolve host python major.minor"
  # Without the target's EXT_SUFFIX pybind11 names the module for the host, and the target Python cannot import it.
  _GENAI_MODULE_EXT=".cpython-${_genai_py_mm//./}-${CROSS_TARGET_TRIPLET}.so"
  append_onnx_cross_toolchain_args GENAI_BASE_ARGS
  GENAI_BASE_ARGS+=(
    # A cross build cannot run tests or benchmarks, so it does not compile them.
    ENABLE_TESTS=OFF
    ENABLE_MODEL_BENCHMARK=OFF
    # See docs/gen1-riscv64-genai.md § Corrosion cross wiring, for reference
    "Rust_CARGO_TARGET=${CROSS_RUST_TARGET}"
    # pybind11's classic mode overwrites the predefined target include dir and suffix unless PYBIND11_PYTHONLIBS_OVERWRITE=OFF.
    "Python_EXECUTABLE=${HOST_PYTHON}"
    "PYTHON_EXECUTABLE=${HOST_PYTHON}"
    "PYTHON_INCLUDE_DIR=${_genai_target_py_include}"
    PYBIND11_PYTHONLIBS_OVERWRITE=OFF
    "PYTHON_MODULE_EXTENSION=${_GENAI_MODULE_EXT}"
  )
  # setuptools honours _PYTHON_HOST_PLATFORM, so the wheel is born with the target platform tag.
  _PYTHON_HOST_PLATFORM="$(cross_wheel_platform_tag)" \
    || err "cross_wheel_platform_tag failed for ${ARCH}"
  export _PYTHON_HOST_PLATFORM
  # A GPU cross build: nvcc's host compiler and the target's driver stub, as 30-build-native-nvidia.sh passes them.
  if [ "${ENABLE_NVIDIA:-false}" = "true" ]; then
    _genai_cuda_cross=()
    append_cmake_cuda_cross_args _genai_cuda_cross || err "append_cmake_cuda_cross_args failed"
    [ "${#_genai_cuda_cross[@]}" -gt 0 ] || err "GenAI GPU cross build, but the base image has no CUDA cross target (gpu stage with CROSS_NVIDIA_SBSA=1)"
    GENAI_BASE_ARGS+=("${_genai_cuda_cross[@]#-D}")
  fi
fi

# G2 (verify-genai-ort.sh) reads build.py's output for ORT fetch traces; each retry appends, so a fetch in a failed attempt counts.
GENAI_BUILD_LOG="${GENAI_SRC_DIR}/build/genai-build.log"
mkdir -p "${GENAI_SRC_DIR}/build"
: > "${GENAI_BUILD_LOG}"

# The cross env's target LIBRARY_PATH breaks cargo's host build-script links ("libgcc_s.so.1 is incompatible with elf64-x86-64"); GPU and CPU builds alike drop it. docs/gen1-riscv64-genai.md § Corrosion cross wiring
if [ "${GENAI_CROSS_BUILD}" = "true" ]; then
  info "GenAI cross: clearing LIBRARY_PATH for the build (host build-script links; was: ${LIBRARY_PATH:-<unset>})"
  unset LIBRARY_PATH
fi

if [ "${ENABLE_NVIDIA:-false}" = "true" ]; then
  ORT_HOME="${NATIVE_GPU_OUTPUT_DIR:-/usr/local/lib/onnxruntime-gpu}"
  info "Building onnxruntime-genai with GPU ORT from ${ORT_HOME}"

  ensure_onnxruntime_symlink "${ORT_HOME}"
  if [[ ! -e "${ORT_HOME}/lib/libonnxruntime.so" ]] && [[ ! -L "${ORT_HOME}/lib/libonnxruntime.so" ]]; then
    warn "No versioned libonnxruntime.so found in ${ORT_HOME}/lib"
  fi

  # Never --use_trt_rtx: it is TensorRT-RTX, not TensorRT, and its wheel requires onnxruntime-trt-rtx, which the chain never builds.
  _genai_gpu_args=(--use_cuda --cuda_home "${CUDA_HOME:-/usr/local/cuda}")
  info "GenAI build args: ${GENAI_BASE_ARGS[*]} ${_genai_gpu_args[*]}"
  retry 3 10 "ONNX Runtime GenAI GPU build" "${HOST_PYTHON}" build.py \
    "${GENAI_BASE_ARGS[@]}" \
    --ort_home "${ORT_HOME}" \
    "${_genai_gpu_args[@]}" 2>&1 | tee -a "${GENAI_BUILD_LOG}"
else
  ORT_HOME="${NATIVE_CPU_OUTPUT_DIR}"
  info "Building onnxruntime-genai with CPU ORT from ${ORT_HOME}"

  info "GenAI build args: ${GENAI_BASE_ARGS[*]}"
  retry 3 10 "ONNX Runtime GenAI CPU build" "${HOST_PYTHON}" build.py \
    "${GENAI_BASE_ARGS[@]}" \
    --ort_home "${ORT_HOME}" 2>&1 | tee -a "${GENAI_BUILD_LOG}"
fi

[ -z "${_genai_llguidance_src}" ] || genai_check_llguidance_lock "${_genai_llguidance_src}" "${_genai_llguidance_upstream}"

collect_wheels_from_tree "${GENAI_SRC_DIR}/build" "${GENAI_OUTPUT_DIR}" "GenAI wheel"

if [ "${GENAI_CROSS_BUILD}" = "true" ]; then
  # See docs/gen1-riscv64-genai.md § The cross-wheel gate in the producer; the GPU build's distribution is onnxruntime_genai_cuda (2026-10-28).
  _genai_dist="onnxruntime_genai"
  [ "${ENABLE_NVIDIA:-false}" != "true" ] || _genai_dist="onnxruntime_genai_cuda"
  _genai_whl="$(ls "${GENAI_OUTPUT_DIR}/wheels/${_genai_dist}"-*.whl 2>/dev/null | head -1 || true)"
  [ -n "${_genai_whl}" ] \
    || err "cross GenAI build produced no ${_genai_dist} wheel in ${GENAI_OUTPUT_DIR}/wheels"

  # A host-arch ELF or host-suffixed module would install fine and fail only at import.
  _genai_tmp="$(mktemp -d)"
  "${HOST_PYTHON}" -m zipfile -e "${_genai_whl}" "${_genai_tmp}/" \
    || err "cannot unpack ${_genai_whl} for verification"
  { _genai_module="$(find "${_genai_tmp}" -type f -name "onnxruntime_genai${_GENAI_MODULE_EXT}" 2>/dev/null)" \
    && [ -n "${_genai_module}" ]; } \
    || err "GenAI wheel's python module is not named onnxruntime_genai${_GENAI_MODULE_EXT} (host EXT_SUFFIX leaked in?): $(find "${_genai_tmp}" -name '*.so*' -printf '%f ' 2>/dev/null)"
  if command -v assert_elf_arch >/dev/null 2>&1; then
    while IFS= read -r _genai_so; do
      assert_elf_arch "${_genai_so}" "${ARCH}"
    done < <(find "${_genai_tmp}" -type f \( -name '*.so' -o -name '*.so.*' \) 2>/dev/null)
    info "GenAI cross wheel verified: module suffix ${_GENAI_MODULE_EXT}, all ELF objects are ${ARCH}"
  else
    warn "assert_elf_arch unavailable; skipped ELF machine check on the GenAI cross wheel"
  fi
  rm -rf "${_genai_tmp}"
elif [ -z "$(ls -A "${GENAI_OUTPUT_DIR}/wheels" 2>/dev/null || true)" ]; then
  maybe_build_source_wheel "${GENAI_SRC_DIR}" "${GENAI_OUTPUT_DIR}" "${HOST_PYTHON}" "GenAI"
fi
genai_fix_wheel_run_paths "${GENAI_OUTPUT_DIR}/wheels"

genai_copy_headers "${GENAI_SRC_DIR}" "${GENAI_OUTPUT_DIR}"

GENAI_LIB_DIR="${GENAI_SRC_DIR}/build/Linux/${GENAI_CONFIG}"
if [[ -d "${GENAI_LIB_DIR}" ]]; then
  apply_shared_library_action "${GENAI_LIB_DIR}" 1 2 \
    'libonnxruntime-genai*.so*' '*.so' cp -t "${GENAI_OUTPUT_DIR}/lib/"
  # GenAI links llguidance statically, so its shared library is 38 MB nothing loads (CON328).
  rm -f "${GENAI_OUTPUT_DIR}/lib/"libllguidance*
  genai_fix_run_paths "${GENAI_OUTPUT_DIR}/lib"
fi
genai_install_licenses "${GENAI_SRC_DIR}" "${GENAI_OUTPUT_DIR}"
if [ -n "${_genai_llguidance_src:-}" ]; then
  _genai_crate_target="$(genai_rust_target)" && [ -n "${_genai_crate_target}" ] || err "cannot name the cargo target llguidance was built for"
  genai_install_llguidance_crate_licenses "${_genai_llguidance_src}" "${GENAI_OUTPUT_DIR}" "${_genai_llguidance_upstream}" "${_genai_crate_target}"
fi

symlink_output_libraries_into_usr_local "${GENAI_OUTPUT_DIR}"

report_onnx_build_output "GenAI build complete" "${GENAI_OUTPUT_DIR}"
