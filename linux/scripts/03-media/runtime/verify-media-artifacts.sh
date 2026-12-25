#!/usr/bin/env bash
set -euo pipefail
# Usage: verify-media-artifacts.sh <stage> [prefix_dir]; stops the build before an empty stage is consumed.

case "${1:-}" in
  -h|--help)
    echo "Usage: $0 <stage> [prefix_dir]"
    echo ""
    echo "Validate that a media build stage produced actual output (shared libs,"
    echo "binaries, headers) before downstream stages consume it."
    echo ""
    echo "Stages: onnxruntime-cpu, onnxruntime-genai, onnxruntime-gpu, onnxruntime-ep-amdgpu, onnxruntime-ep-qnn,"
    echo "        onnxruntime-pkgconfig, litert, litert-headers, opencv, opencv-core,"
    echo "        ffmpeg, gstreamer, libcamera, app-wheels, torch-chain-wheels, llama-cpp, sizes, media-inputs"
    exit 0
    ;;
esac

STAGE="${1:-}"
PREFIX="${2:-}"

fail_check() {
  echo "FAIL [${STAGE}]: $*" >&2
  FAILURES=$((FAILURES + 1))
}

pass_check() {
  echo "OK   [${STAGE}]: $*" >&2
}

FAILURES=0

# <dir> <tag>: one torch and one torchvision +<tag> wheel that bring no ROCm and no MKL of their own. docs/linux-accelerator-images.md#the-rocm-image-ships-one-rocm-ours
_torch_rocm_wheel_report() {
  python3 -I - "$1" "$2" <<'PY'
import pathlib
import re
import sys
import zipfile

prefix, tag = pathlib.Path(sys.argv[1]), sys.argv[2]
mkl = re.compile(r"/lib/lib(mkl_|iomp5)")
bundled = re.compile(r"/lib/lib(amdhip64|hsa-runtime64|amd_comgr|rocblas|hipblas|hipblaslt|MIOpen|rccl|rocsolver|hipsolver|rocsparse|hipsparse|rocfft|hipfft|rocrand|hiprand|roctx64|rocm_smi64|amd_smi|hiprtc|hipfile)[.-]")
bad = []
for dist in ("torch", "torchvision"):
    wheels = sorted(prefix.glob(f"{dist}-*.whl"))
    if len(wheels) != 1 or f"+{tag}-" not in wheels[0].name:
        bad.append(f"want one {dist}-<v>+{tag}-*.whl in {prefix}, found {[w.name for w in wheels] or 'none'}")
        continue
    with zipfile.ZipFile(wheels[0]) as z:
        names = z.namelist()
        meta = [n for n in names if n.endswith(".dist-info/METADATA")]
        reqs = [line.split(":", 1)[1].strip() for n in meta for line in z.read(n).decode().splitlines() if line.startswith("Requires-Dist:")]
    for req in reqs:
        if re.match(r"(rocm|triton|pytorch-triton)", req.lower()):
            bad.append(f"{wheels[0].name} requires {req}: a second ROCm at install time")
        if re.match(r"(mkl|intel-openmp)", req.lower()):
            bad.append(f"{wheels[0].name} requires {req}: MKL, which ignores AVX-512 on AMD")
    libs = sorted(n for n in names if bundled.search("/" + n.split("/", 1)[-1]) and n.startswith(f"{dist}/"))
    if libs:
        bad.append(f"{wheels[0].name} bundles {', '.join(libs[:4])}: the image's ROCm must serve them")
    if any(mkl.search("/" + n.split("/", 1)[-1]) for n in names):
        bad.append(f"{wheels[0].name} bundles MKL, which ignores AVX-512 on AMD")
    if not any(b.startswith(wheels[0].name) for b in bad):
        print(f"{wheels[0].name}: no ROCm and no MKL of its own")
for line in bad:
    print("BAD " + line)
sys.exit(1 if bad else 0)
PY
}

verify_torch_rocm_wheels() {
  local out nl=$'\n'
  if out="$(_torch_rocm_wheel_report "$1" "$2" 2>&1)"; then
    pass_check "the chain's ROCm ${2} torch and torchvision wheels: ${out//${nl}/; }"
  else
    fail_check "${out}"
  fi
}

verify_dir_not_empty() {
  local dir="$1"
  local label="${2:-directory}"

  if [ ! -d "${dir}" ]; then
    fail_check "${label} not found: ${dir}"
    return 1
  fi
  if [ -z "$(ls -A "${dir}" 2>/dev/null || true)" ]; then
    fail_check "${label} is empty: ${dir}"
    return 1
  fi
  return 0
}

verify_file_nonempty() {
  if [ ! -s "$1" ]; then
    fail_check "$2 is empty: $1"
    return 1
  fi
  return 0
}

verify_file_exists() {
  local file="$1"
  local label="${2:-file}"

  if [ ! -f "${file}" ] && [ ! -L "${file}" ]; then
    fail_check "${label} not found: ${file}"
    return 1
  fi
  verify_file_nonempty "${file}" "${label}"
}

# <prefix> <pc_name> <label> [optional]: "optional" downgrades a miss to INFO.
verify_pkgconfig() {
  local prefix="$1" pc_name="$2" label="$3" optional="${4:-}"
  local pc
  # `|| true`: an absent prefix must be a "not found" verdict, not a set -e abort.
  pc="$(find "${prefix}" -name "${pc_name}" -type f 2>/dev/null | head -1 || true)"
  if [ -n "${pc}" ]; then
    pass_check "${label} pkg-config: ${pc}"
  elif [ "${optional}" = "optional" ]; then
    echo "INFO [${STAGE}]: ${pc_name} not found" >&2
  else
    fail_check "${label} pkg-config (${pc_name}) not found under ${prefix}"
  fi
}

verify_shared_lib() {
  local dir="$1"
  local glob_pattern="$2"
  local label="${3:-shared library}"

  local found=""
  found="$(find "${dir}" -maxdepth 2 -name "${glob_pattern}" -type f 2>/dev/null | head -1 || true)"
  if [ -z "${found}" ]; then
    fail_check "${label} (${glob_pattern}) not found in ${dir}"
    return 1
  fi
  verify_file_nonempty "${found}" "${label}" || return 1
  pass_check "${label}: ${found}"
  return 0
}

# Side-effect-free, for one-of logic: `verify_x A || verify_x B` counts A's failure even when B passes.
probe_lib() {
  local dir="$1" glob_pattern="$2"
  if [ -n "$(find "${dir}" -maxdepth 2 -name "${glob_pattern}" -type f 2>/dev/null | head -1 || true)" ]; then return 0; fi
  return 1
}

# Exactly one verdict for "at least one of these dir:pattern pairs must match".
verify_any_lib() {
  local label="$1"; shift
  local pair dir pattern
  for pair in "$@"; do
    dir="${pair%%:*}"; pattern="${pair#*:}"
    if probe_lib "${dir}" "${pattern}"; then
      pass_check "${label}: $(find "${dir}" -maxdepth 2 -name "${pattern}" -type f 2>/dev/null | head -1 || true)"
      return 0
    fi
  done
  fail_check "${label}: none of the expected libraries found ($*)"
  return 1
}

# Informational only: never touches FAILURES or returns non-zero.
report_prefix_sizes() {
  echo "--- Size: per-prefix disk usage (informational, ${TARGET_ARCH:-${TARGETARCH:-native}}) ---" >&2
  du -sh /opt/* 2>/dev/null | sort -h | sed 's/^/    /' >&2 || true
  # onnxruntime/litert install under /usr/local, not /opt — surface them too.
  du -sh /usr/local/lib/onnxruntime-* 2>/dev/null | sort -h | sed 's/^/    /' >&2 || true
  echo "    ---- total /opt ----" >&2
  du -sh /opt 2>/dev/null | sed 's/^/    /' >&2 || true
  echo "" >&2
}

# <module> <label>: both entry points ORT's plugin loader calls, through the probe the plugin builds share (every plugin stage runs in the RUN that mounts it).
verify_plugin_ep_exports() {
  local so="$1" label="$2" sym
  # shellcheck source=../build/onnxruntime/build/plugin-ep-exports.sh
  source "$(dirname "${BASH_SOURCE[0]}")/../build/onnxruntime/build/plugin-ep-exports.sh"
  for sym in CreateEpFactories ReleaseEpFactory; do
    if plugin_ep_module_has_export "${so}" "${sym}"; then pass_check "${label} exports ${sym}"
    else fail_check "${label} does not export ${sym}"; fi
  done
}

# <module> <label>: ORT 1.31's in-tree CUDA module exports both plugin entry points too; only its GetProvider bridge tells the legacy EP from the plugin.
verify_no_legacy_bridge() {
  if plugin_ep_module_has_export "$1" GetProvider; then fail_check "$2 exports the legacy GetProvider bridge: the in-tree EP, not the plugin"
  else pass_check "$2 has no GetProvider bridge"; fi
}

# <prefix> <in-tree module glob> <plugin prefix>: an in-tree provider beside its plugin would be a second EP of the same kind.
refuse_in_tree_provider() {
  local found
  if found="$(find "$1/lib" -maxdepth 1 -name "$2" -print -quit 2>/dev/null)" && [ -n "${found}" ]; then
    echo "FAIL [${STAGE}]: ${2%\**} in ${1##*/}: that EP ships as the plugin in $3"
    exit 1
  fi
}

# <prefix> <module> <label>: a plugin EP tree: the module, its provenance and licence texts, and the two exports the loader looks up by name.
verify_plugin_ep_tree() {
  local prefix="$1" so="$2" label="$3"
  verify_shared_lib "${prefix}/lib" "${so}" "${label}"
  verify_file_nonempty "${prefix}/provenance.txt" "${label} provenance"
  verify_dir_not_empty "${prefix}/licenses" "${label} licence texts"
  verify_plugin_ep_exports "${prefix}/lib/${so}" "${label}"
}

case "${STAGE}" in
  onnxruntime-cpu)
    PREFIX="${PREFIX:-/usr/local/lib/onnxruntime-cpu}"
    verify_dir_not_empty "${PREFIX}/lib" "ONNX Runtime CPU lib dir"
    verify_shared_lib "${PREFIX}/lib" "libonnxruntime.so*" "libonnxruntime.so"
    verify_dir_not_empty "${PREFIX}/include" "ONNX Runtime CPU include dir"
    verify_file_exists "${PREFIX}/include/onnxruntime/core/session/onnxruntime_c_api.h" "ONNX Runtime C API header"
    refuse_in_tree_provider "${PREFIX}" 'libonnxruntime_providers_qnn.so*' /usr/local/lib/onnxruntime-ep-qnn
    refuse_in_tree_provider "${PREFIX}" 'libonnxruntime_providers_openvino.so*' /usr/local/lib/onnxruntime-ep-openvino
    ;;

  onnxruntime-genai)
    PREFIX="${PREFIX:-/usr/local/lib/onnxruntime-genai}"
    if [ "${BUILD_GENAI:-true}" != "true" ]; then
      echo "SKIP [${STAGE}]: BUILD_GENAI is not true"
      exit 0
    fi
    # Mirror 60-build-genai.sh's skips; keep both cross allowlists in lockstep. See docs/gen1-riscv64-genai.md
    _vma_host="$(uname -m)"
    case "${_vma_host}" in x86_64) _vma_host=amd64 ;; aarch64) _vma_host=arm64 ;; esac
    _vma_target="${TARGET_ARCH:-${TARGETARCH:-${_vma_host}}}"
    case "${_vma_target}" in x86_64) _vma_target=amd64 ;; aarch64) _vma_target=arm64 ;; esac
    # The producer's marker wins; the env test is only a fallback.
    if [ "${_vma_target}" = "riscv64" ] \
       && { [ -f "${PREFIX}/.gen1-lane-off" ] \
            || [ "${GENAI_ALLOW_RISCV64:-false}" != "true" ]; }; then
      echo "SKIP [${STAGE}]: riscv64 GenAI lane is off (GEN1 escape hatch); producer created a placeholder tree"
      exit 0
    fi
    # Any other producer skip is still a failure with the lane on; say why.
    if [ -f "${PREFIX}/.gen1-skip-reason" ]; then
      echo "FAIL [${STAGE}]: producer skipped the GenAI build: $(cat "${PREFIX}/.gen1-skip-reason" 2>/dev/null)" >&2
      exit 1
    fi
    case "${_vma_target}" in
      arm64|riscv64) _vma_genai_cross_ok=1 ;;
      *)             _vma_genai_cross_ok=0 ;;
    esac
    if [ "${BUILD_MODE:-native}" = "cross" ] \
       && [ "${_vma_target}" != "${_vma_host}" ] \
       && [ "${_vma_genai_cross_ok}" = "0" ]; then
      echo "SKIP [${STAGE}]: only the arm64/riscv64 cross lanes build GenAI (producer skips ${_vma_target})"
      exit 0
    fi
    # A wheel serves Python only; the C, C++ and Rust bindings need the library and both headers. See docs/language-ai.md
    verify_any_lib "ONNX Runtime GenAI library" \
      "${PREFIX}/lib:libonnxruntime-genai*.so*" \
      "${PREFIX}/lib:libonnxruntime_genai*.so*" || true
    verify_file_exists "${PREFIX}/include/ort_genai.h" "GenAI C++ header" || true
    verify_file_exists "${PREFIX}/include/ort_genai_c.h" "GenAI C header" || true
    verify_file_exists "${PREFIX}/licenses/onnxruntime-genai/LICENSE" "GenAI LICENSE" || true
    verify_file_exists "${PREFIX}/licenses/onnxruntime-genai/ThirdPartyNotices.txt" "GenAI ThirdPartyNotices" || true
    # A static llguidance links its crates in, so their texts come with it (CON327).
    if [ -e "${PREFIX}/licenses/onnxruntime-genai/llguidance-LICENSE" ]; then
      verify_file_exists "${PREFIX}/licenses/onnxruntime-genai/llguidance-crates/manifest.json" "llguidance crate licence manifest" || true
    fi
    # Linked statically, so a shared copy is dead weight (CON328).
    if compgen -G "${PREFIX}/lib/libllguidance*" > /dev/null; then
      fail_check "GenAI install ships an unused llguidance shared library: $(ls "${PREFIX}/lib/"libllguidance*)"
    fi
    ;;

  onnxruntime-gpu)
    PREFIX="${PREFIX:-/usr/local/lib/onnxruntime-gpu}"
    if [ "${ENABLE_NVIDIA:-false}" != "true" ]; then
      echo "SKIP [${STAGE}]: no ONNX Runtime GPU build (the rocm variant's GPU EP is the plugin MIGraphX EP)"
      exit 0
    fi
    verify_dir_not_empty "${PREFIX}" "ONNX Runtime GPU output dir"
    verify_plugin_ep_exports "${PREFIX}/lib/libonnxruntime_providers_cuda.so" "CUDA plugin EP"
    verify_no_legacy_bridge "${PREFIX}/lib/libonnxruntime_providers_cuda.so" "CUDA plugin EP"
    refuse_in_tree_provider "${PREFIX}" 'libonnxruntime_providers_tensorrt.so*' /usr/local/lib/onnxruntime-ep-tensorrt
    ;;

  onnxruntime-ep-amdgpu)
    PREFIX="${PREFIX:-/usr/local/lib/onnxruntime-ep-amdgpu}"
    if [ "${ENABLE_AMD:-false}" != "true" ]; then
      echo "SKIP [${STAGE}]: AMD disabled"
      exit 0
    fi
    verify_plugin_ep_tree "${PREFIX}" libmigraphx-ep.so "MIGraphX plugin EP"
    ;;

  onnxruntime-ep-qnn)
    PREFIX="${PREFIX:-/usr/local/lib/onnxruntime-ep-qnn}"
    if [ ! -f "${PREFIX}/lib/libonnxruntime_providers_qnn.so" ]; then
      if [ "${TARGET_ARCH:-${TARGETARCH:-}}" = arm64 ]; then fail_check "arm64 builds the plugin QNN EP, but ${PREFIX}/lib/libonnxruntime_providers_qnn.so is missing"; exit 1; fi
      echo "SKIP [${STAGE}]: no plugin QNN EP (arm64-only)"
      exit 0
    fi
    verify_plugin_ep_tree "${PREFIX}" libonnxruntime_providers_qnn.so "plugin QNN EP"
    verify_shared_lib "${PREFIX}/lib" 'libQnnHtp.so' "QAIRT HTP backend beside the plugin"
    verify_dir_not_empty "${PREFIX}/licenses/qairt" "QAIRT licence text"
    ;;

  onnxruntime-ep-tensorrt)
    PREFIX="${PREFIX:-/usr/local/lib/onnxruntime-ep-tensorrt}"
    if [ "${ENABLE_NVIDIA:-false}" != "true" ] || [ "${ENABLE_TENSORRT:-true}" = "false" ]; then
      echo "SKIP [${STAGE}]: no plugin TensorRT EP (ENABLE_NVIDIA=${ENABLE_NVIDIA:-false}, ENABLE_TENSORRT=${ENABLE_TENSORRT:-true})"
      exit 0
    fi
    verify_plugin_ep_tree "${PREFIX}" libonnxruntime_ep_tensorrt.so "plugin TensorRT EP"
    verify_dir_not_empty "${PREFIX}/licenses/protobuf" "protobuf licence text beside the plugin"
    ;;

  onnxruntime-ep-openvino)
    PREFIX="${PREFIX:-/usr/local/lib/onnxruntime-ep-openvino}"
    case "${TARGET_ARCH:-${TARGETARCH:-}}" in
      amd64|x86_64) ;;
      *) echo "SKIP [${STAGE}]: no plugin OpenVINO EP (amd64-only)"; exit 0 ;;
    esac
    verify_plugin_ep_tree "${PREFIX}" libonnxruntime_providers_openvino_plugin.so "plugin OpenVINO EP"
    verify_dir_not_empty "${PREFIX}/licenses/onnxruntime-ep-openvino" "the plugin's own licence text"
    ;;

  onnxruntime-ep-spacemit)
    PREFIX="${PREFIX:-/usr/local/lib/onnxruntime-ep-spacemit}"
    case "${TARGET_ARCH:-${TARGETARCH:-}}" in
      riscv64) ;;
      *) echo "SKIP [${STAGE}]: no plugin SpacemiT EP (riscv64-only)"; exit 0 ;;
    esac
    verify_plugin_ep_tree "${PREFIX}" libonnxruntime_ep_spacemit.so "plugin SpacemiT EP"
    verify_file_nonempty "${PREFIX}/lib/libspacemit_core.so.2" "SpacemiT's core beside the plugin"
    verify_file_nonempty "${PREFIX}/lib/libspert.so.1" "SpacemiT's runtime beside the plugin"
    verify_dir_not_empty "${PREFIX}/licenses/mimalloc" "the licence text of the mimalloc in SpacemiT's runtime"
    ;;

  onnxruntime-pkgconfig)
    PREFIX="${PREFIX:-/usr/local/lib/onnxruntime-cpu}"
    verify_file_exists "${PREFIX}/runtime/lib/pkgconfig/libonnxruntime.pc" "ONNX Runtime pkg-config"
    ;;

  litert)
    PREFIX="${PREFIX:-/usr/local}"
    # LiteRT's own files: CPython already fills /usr/local/include and lib.
    if [ ! -d "${PREFIX}/include/tensorflow/lite" ] && [ ! -d "${PREFIX}/include/tflite" ]; then
      fail_check "no LiteRT header tree under ${PREFIX}/include (tensorflow/lite or tflite)"
    else
      pass_check "LiteRT header tree present"
    fi
    verify_any_lib "LiteRT library (shared or static)" \
      "${PREFIX}/lib:libtensorflow-lite*.so*" \
      "${PREFIX}/lib:libtflite*.so*" \
      "${PREFIX}/lib:libtensorflow-lite*.a" \
      "${PREFIX}/lib:libtflite*.a"
    ;;

  litert-headers)
    PREFIX="${PREFIX:-/usr/local}"
    # One verdict: `verify_A || verify_B` would count A's failure.
    if [ -d "${PREFIX}/include/tensorflow/lite" ] \
       && [ -n "$(ls -A "${PREFIX}/include/tensorflow/lite" 2>/dev/null || true)" ]; then
      pass_check "TFLite headers: ${PREFIX}/include/tensorflow/lite"
    elif [ -d "${PREFIX}/include/tflite" ] \
       && [ -n "$(ls -A "${PREFIX}/include/tflite" 2>/dev/null || true)" ]; then
      pass_check "LiteRT headers: ${PREFIX}/include/tflite"
    else
      fail_check "no non-empty LiteRT header dir under ${PREFIX}/include"
    fi
    ;;

  opencv-core)
    PREFIX="${PREFIX:-/opt/opencv5}"
    # Hard one-of: a build without libopencv_core must fail.
    verify_any_lib "libopencv_core.so" \
      "${PREFIX}/lib:libopencv_core.so*" \
      "${PREFIX}/lib64:libopencv_core.so*"
    ;;

  opencv)
    PREFIX="${PREFIX:-/opt/opencv5}"
    if [ -d "${PREFIX}/lib" ]; then
      pass_check "OpenCV lib dir: ${PREFIX}/lib"
    elif [ -d "${PREFIX}/lib64" ]; then
      pass_check "OpenCV lib dir: ${PREFIX}/lib64"
    else
      fail_check "No OpenCV lib dir found under ${PREFIX}"
    fi
    verify_pkgconfig "${PREFIX}" "opencv5.pc" "OpenCV"
    ;;

  ffmpeg)
    PREFIX="${PREFIX:-/opt/ffmpeg}"
    verify_file_exists "${PREFIX}/bin/ffmpeg" "ffmpeg binary"
    verify_file_exists "${PREFIX}/bin/ffprobe" "ffprobe binary"
    # No -version run: configure-runtime.sh registers the libs with ldconfig later.
    verify_dir_not_empty "${PREFIX}/lib" "FFmpeg lib dir"
    ;;

  gstreamer)
    PREFIX="${PREFIX:-/opt/gstreamer}"
    verify_file_exists "${PREFIX}/bin/gst-launch-1.0" "gst-launch-1.0"
    verify_file_exists "${PREFIX}/bin/gst-inspect-1.0" "gst-inspect-1.0"
    # No --version run: configure-runtime.sh registers the libs with ldconfig later.
    verify_dir_not_empty "${PREFIX}/lib" "GStreamer lib dir"
    ;;

  libcamera)
    PREFIX="${PREFIX:-/opt/libcamera}"
    # libcamera binaries may be installed to different paths depending on meson config
    cam_bin="$(find "${PREFIX}" -name "cam" -type f 2>/dev/null | head -1 || true)"
    lc_bin="$(find "${PREFIX}" -name "lc-compliance" -type f 2>/dev/null | head -1 || true)"
    if [ -n "${cam_bin}" ] || [ -n "${lc_bin}" ]; then
      pass_check "libcamera binary: ${cam_bin:-${lc_bin}}"
    else
      echo "INFO [libcamera]: no cam or lc-compliance binary found" >&2
    fi
    # pkg-config may be in lib/pkgconfig, lib64/pkgconfig, or any subdirectory
    verify_pkgconfig "${PREFIX}" "libcamera.pc" "libcamera" optional
    ;;

  app-wheels)
    PREFIX="${PREFIX:-/opt/app-wheels}"
    if [ "${TARGET_ARCH:-${TARGETARCH:-amd64}}" != "riscv64" ]; then
      echo "SKIP [${STAGE}]: not riscv64"
      exit 0
    fi
    # A real .whl, not "not empty": a failed wheelhouse build leaves a .placeholder.
    if probe_lib "${PREFIX}" "*.whl"; then
      pass_check "app wheelhouse contains wheels"
    elif [ "${ALLOW_EMPTY_APP_WHEELS:-0}" = "1" ]; then
      echo "INFO [${STAGE}]: wheelhouse empty but ALLOW_EMPTY_APP_WHEELS=1" >&2
    else
      fail_check "no *.whl in ${PREFIX} (riscv64 has no PyPI wheels; a placeholder-only wheelhouse ships a torch-less image). Set ALLOW_EMPTY_APP_WHEELS=1 only for a deliberate wheel-less image."
    fi
    ;;

  torch-chain-wheels)
    PREFIX="${PREFIX:-/opt/torch-rocm-wheels}"
    verify_torch_rocm_wheels "${PREFIX}" "${3:?usage: torch-chain-wheels <prefix> <local tag>; build-torch-rocm-wheels.sh passes rocm<ROCM_VERSION> or openblas}"
    ;;

  armnn)
    echo "=== Arm NN stage integrity check ==="
    case "${TARGET_ARCH:-${TARGETARCH:-}}" in
      arm64|aarch64)
        verify_dir_not_empty "/opt/armnn/lib" "Arm NN libs"
        verify_dir_not_empty "/opt/acl/lib" "ACL libs"
        ;;
      *)
        echo "Skipping Arm NN check (arm64 only, got ${TARGET_ARCH:-${TARGETARCH:-unknown}})"
        ;;
    esac
    ;;

  llama-cpp)
    echo "=== llama.cpp stage integrity check ==="
    case "${TARGET_ARCH:-${TARGETARCH:-}}" in
      riscv64)
        verify_file_exists "/opt/llama-cpp/bin/llama-server" "llama-server"
        verify_file_exists "/opt/llama-cpp/bin/llama-bench" "llama-bench"
        verify_file_exists "/opt/llama-cpp/licenses/LICENSE" "the llama.cpp licence"
        ;;
      *)
        echo "Skipping llama.cpp check (riscv64 only, got ${TARGET_ARCH:-${TARGETARCH:-unknown}})"
        ;;
    esac
    ;;

  sizes)
    report_prefix_sizes
    ;;

  media-inputs)
    echo "=== Media inputs stage integrity check ==="
    verify_dir_not_empty "${ONNXRUNTIME_OUTPUT_DIR:-/usr/local/lib/onnxruntime-cpu}/lib" "ONNX CPU libs in media-inputs"
    # One verdict: `verify_A || verify_B` would count A's failure.
    verify_any_lib "OpenCV libs in media-inputs" \
      "${OPENCV_OUTPUT_DIR:-/opt/opencv5}/lib:libopencv_core.so*" \
      "${OPENCV_OUTPUT_DIR:-/opt/opencv5}/lib64:libopencv_core.so*"
    verify_file_exists "${FFMPEG_PREFIX:-/opt/ffmpeg}/bin/ffmpeg" "ffmpeg in media-inputs" || true
    # Optional TVM libs, checked here so a loss at the package COPY is attributable.
    for _tvm_lib in /usr/local/lib/libtvm.so /usr/local/lib/libtvm_runtime.so; do
      [ -e "${_tvm_lib}" ] && verify_file_exists "${_tvm_lib}" "TVM ${_tvm_lib##*/} in media-inputs" || true
    done
    case "${TARGET_ARCH:-${TARGETARCH:-}}" in
      arm64|aarch64)
        verify_dir_not_empty "/opt/armnn/lib" "Arm NN in media-inputs" || true
        verify_dir_not_empty "/opt/acl/lib" "ACL in media-inputs" || true
        ;;
      riscv64)
        verify_file_exists "/opt/llama-cpp/bin/llama-server" "llama-server in media-inputs" || true
        ;;
    esac
    # This arm runs on every media build, so the size report needs no RUN line of its own.
    report_prefix_sizes
    ;;

  *)
    echo "ERROR: Unknown verification stage: ${STAGE}" >&2
    echo "Known stages: onnxruntime-cpu, onnxruntime-genai, onnxruntime-gpu, onnxruntime-ep-amdgpu, onnxruntime-ep-qnn, onnxruntime-pkgconfig, litert, litert-headers, opencv, opencv-core, ffmpeg, gstreamer, libcamera, app-wheels, torch-chain-wheels, armnn, llama-cpp, sizes, media-inputs" >&2
    exit 1
    ;;
esac

if [ "${FAILURES}" -gt 0 ]; then
  echo ""
  echo "=== ${FAILURES} artifact verification failure(s) for stage ${STAGE} ===" >&2
  echo "The build produced incomplete or missing artifacts. The image build will" >&2
  echo "be aborted to prevent propagating broken artifacts to downstream stages." >&2
  exit 1
fi

echo "OK   [${STAGE}]: All artifact checks passed" >&2
exit 0
