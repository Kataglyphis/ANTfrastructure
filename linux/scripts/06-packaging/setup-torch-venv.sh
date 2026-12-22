#!/usr/bin/env bash
set -Eeuo pipefail

# Torch venv creation and app assembly for Dockerfile.torch, behind one cross-mode skip guard.

# See docs/failure-modes.md § A packaging script dies with no message
# shellcheck source=linux/scripts/01-core/logging.sh
source /opt/scripts/core/logging.sh
install_err_trap

TORCH_APP_MODE="${TORCH_APP_MODE:-all}"
VENV="${VENV:-/opt/venv}"
BUILD_MODE="${BUILD_MODE:-native}"

# Discovery stays here because an image can lack either multiarch directory.
_mi="$(compgen -G '/usr/include/*-linux-gnu' 2>/dev/null | head -1 || true)"
_ml="$(compgen -G '/usr/lib/*-linux-gnu' 2>/dev/null | head -1 || true)"
source /opt/scripts/core/native-gcc-system-paths.sh || exit 1
native_gcc_system_paths "${_mi}" "${_ml}"

# Hard-require platform.sh: it feeds a fail-loud gate that a silent skip would disarm.
# shellcheck source=linux/scripts/01-core/module-bootstrap.sh
source /opt/scripts/core/module-bootstrap.sh
source_required_symbol elf_unresolved_needed 'FATAL: platform.sh (elf_unresolved_needed) not found' \
  /opt/scripts/core/platform.sh "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../01-core/platform.sh"
source_required_symbol clear_unmounted_apt_lists 'FATAL: package-image-wiring.sh (clear_unmounted_apt_lists) not found' \
  /opt/scripts/packaging/package-image-wiring.sh "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/package-image-wiring.sh"

source_required_symbol wheelhouse_manifest 'FATAL: wheelhouse-manifest.sh (wheelhouse_manifest) not found' \
  /opt/scripts/core/wheelhouse-manifest.sh "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../01-core/wheelhouse-manifest.sh"
source_required_symbol apt_update_retry 'FATAL: ubuntu-mirror.sh (apt_update_retry) not found' \
  /opt/scripts/core/ubuntu-mirror.sh "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../01-core/ubuntu-mirror.sh"
source_required_symbol uv_lock_export 'FATAL: uv-lock-export.sh (uv_lock_export) not found' \
  /opt/scripts/core/uv-lock-export.sh "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../01-core/uv-lock-export.sh"

cross_skip() {
  if [ "${BUILD_MODE}" = "cross" ]; then
    echo "Skipping ${1:-torch step} in pure cross artifact mode"
    return 0
  fi
  return 1
}

# `test -d` does not glob, so resolve the site-packages dir once; empty output means none.
venv_site_packages() {
  compgen -G "${VENV}/lib/python3.*/site-packages" 2>/dev/null | head -1
}

setup_torch_venv() {
  cross_skip "torch venv creation" && return 0

  if [ -f /opt/scripts/core/cross-env.sh ]; then
    # shellcheck disable=SC1091
    source /opt/scripts/core/cross-env.sh
  fi

  local python_bin
  python_bin="$(command -v "python${PYTHON_MAJOR_MINOR:-}" || command -v python3 || true)"
  if [ -z "${python_bin}" ]; then
    python_bin="$(find /usr/local/bin -name 'python3.*' -type f 2>/dev/null | head -1 || true)"
  fi

  test -x "${python_bin}" || {
    echo "Python interpreter not found in the base image" >&2
    ls -1 /usr/local/bin/python* 2>/dev/null || true
    exit 1
  }

  # No --system-site-packages: apt's python3-* belong to the distro python3, not the image's PYTHON_VERSION.
  uv venv --seed --python="${python_bin}" "${VENV}"
}

seed_opencv5_bindings() {
  # A .pth, so `import cv2` finds the source-built OpenCV 5 bindings rather than a PyPI wheel.
  local cv2_dir
  cv2_dir="$(find /opt/opencv5/lib/python3.*/site-packages -maxdepth 1 -name cv2 -type d 2>/dev/null | head -1 || true)"
  if [ -n "${cv2_dir}" ]; then
    local site_pkg_dir
    site_pkg_dir="$(venv_site_packages)"
    local pth="${site_pkg_dir}/opencv5.pth"
    local parent
    parent="$(dirname "${cv2_dir}")"
    if [ -d "${site_pkg_dir}" ]; then
      echo "${parent}" > "${pth}" 2>/dev/null || true
    fi
    echo "Added OpenCV5 bindings .pth: ${parent}"

    # A cross-built cv2 carries the host's x86_64 suffix; rename it to the target's.
    local host_arch target_suffix so_dir
    host_arch="$(uname -m)"
    target_suffix="$(python3 -c 'import sysconfig; print(sysconfig.get_config_var("EXT_SUFFIX"))' 2>/dev/null || true)"
    if [ "${host_arch}" != "x86_64" ] && [ -n "${target_suffix}" ]; then
      so_dir="$(find "${cv2_dir}" -name 'python-3.*' -type d 2>/dev/null | head -1 || true)"
      if [ -n "${so_dir}" ]; then
        local old_so
        old_so="$(find "${so_dir}" -name 'cv2.cpython-3*.so' -type f 2>/dev/null | head -1 || true)"
        if [ -n "${old_so}" ] && [ ! "${old_so}" = "${so_dir}/cv2${target_suffix}" ]; then
          mv "${old_so}" "${so_dir}/cv2${target_suffix}" 2>/dev/null || true
          echo "Renamed cv2 .so to target suffix: ${target_suffix}"
        fi
      fi
    fi
  fi
}

# Exactly cv2.abi3.so's unresolved sonames: our non-manylinux wheel bundles nothing, so drop none.
_install_cv2_runtime_apt() {
  apt-get install -y --no-install-recommends \
    libgirepository-2.0-dev libcairo2-dev libgirepository1.0-dev \
    gir1.2-glib-2.0 gir1.2-gtk-3.0 \
    git libopenblas-dev liblapack-dev \
    libgtk-3-dev \
    libglib2.0-dev \
    libjpeg-dev \
    libtiff-dev \
    libpng-dev \
    libsdl2-dev \
    libnotify-dev \
    libsm-dev \
    libxtst-dev \
    freeglut3-dev \
    libxxf86vm-dev \
    libegl1-mesa-dev \
    libglu1-mesa-dev \
    pkg-config \
    libfreetype-dev \
    libqhull-dev \
    libharfbuzz-dev \
    libfribidi-dev \
    libtbb12 \
    libunwind8 \
    libdc1394-25 \
    libva2 libva-drm2 libva-x11-2 libvdpau1 \
    libaom3 libdav1d7 libsvtav1enc2 libx265-215 libvpx12 \
    libmp3lame0 libopus0 libvorbis0a libvorbisenc2 \
    libopencore-amrnb0 libopencore-amrwb0 \
    libass9 libsndio7.0 libopenexr-3-1-30 libgraphene-1.0-0 \
    libavformat62 libavcodec62 libswscale9 libswresample6 libavdevice62 libavfilter11 \
    libhdf5-310 libavif16
}

# Exactly what emit_runtime_apt_manifest recorded; best-effort, with the ffmpeg smoke as the backstop.
_install_ffmpeg_runtime_codecs() {
  if [ -s /opt/ffmpeg/runtime-apt-packages.txt ]; then
    local _ff_pkgs
    _ff_pkgs="$(tr '\n' ' ' < /opt/ffmpeg/runtime-apt-packages.txt)"
    if [ -n "${_ff_pkgs// /}" ]; then
      # shellcheck disable=SC2086
      if apt-get install -y --no-install-recommends ${_ff_pkgs} 2>/dev/null; then
        echo "Installed FFmpeg runtime codec libs from manifest: ${_ff_pkgs}"
      else
        echo "Batch ffmpeg runtime-lib install failed; retrying best-effort per package"
        local _ff_pkg
        for _ff_pkg in ${_ff_pkgs}; do
          apt-get install -y --no-install-recommends "${_ff_pkg}" >/dev/null 2>&1 \
            || echo "  (best-effort: ${_ff_pkg} unavailable for this arch, skipped)"
        done
      fi
    fi
  else
    echo "No /opt/ffmpeg/runtime-apt-packages.txt manifest; relying on the hardcoded codec-lib baseline"
  fi
}

# Fail loud: the codec installs are best-effort and the ffmpeg smoke skips without binfmt.
_assert_ffmpeg_so_closure() {
  : "${ALLOW_BROKEN_FFMPEG:=0}"
  if [ -x /opt/ffmpeg/bin/ffmpeg ] && command -v ldd >/dev/null 2>&1; then
    local _ff_unresolved
    # --transitive is the loader's view, with setup_torch_deps' LD_LIBRARY_PATH.
    _ff_unresolved="$(elf_unresolved_needed --transitive /opt/ffmpeg/bin/ffmpeg)"
    if [ -n "${_ff_unresolved}" ]; then
      echo "FATAL: /opt/ffmpeg/bin/ffmpeg has unresolved shared libraries on the runtime loader path:" >&2
      printf '  %s (not found)\n' ${_ff_unresolved} >&2
      echo "  Install the providing apt package(s) in setup_torch_deps or via the ffmpeg runtime-apt manifest (emit_runtime_apt_manifest)." >&2
      if [ "${ALLOW_BROKEN_FFMPEG}" = "1" ]; then
        echo "WARNING: ALLOW_BROKEN_FFMPEG=1 -- shipping ffmpeg with unresolved libraries anyway." >&2
      else
        rm -rf /var/lib/apt/lists/*
        exit 1
      fi
    else
      echo "FFmpeg shared-library closure fully resolved on the runtime loader path"
    fi
  fi
}

_torch_clear_unmounted_apt_lists() {
  clear_unmounted_apt_lists
}

_torch_write_missing_marker() {
  local arch="$1" reason="$2"
  mkdir -p "${VENV}" 2>/dev/null || true
  printf '%s: %s\n' "${arch}" "${reason}" > "${VENV}/.torch-missing" 2>/dev/null || true
}

setup_torch_deps() {
  cross_skip "torch environment assembly" && return 0

  # Exported, so the helper subshells and the closure gate see the /opt libs.
  export LD_LIBRARY_PATH="/usr/local/lib:/opt/opencv5/lib:/opt/gstreamer/lib:/opt/libcamera/lib:/opt/ffmpeg/lib:${LD_LIBRARY_PATH:-}"

  apt_update_retry apt-get update
  _install_cv2_runtime_apt
  _install_ffmpeg_runtime_codecs
  _assert_ffmpeg_so_closure
  openblas_torch_runtime_install "${LOCAL_WHEELS_DIR:-/opt/wheels}" || exit 1

  # A cache mount here: wiping it saves nothing and costs sibling arches a re-download.
  _torch_clear_unmounted_apt_lists
}

install_riscv64_runtime_libs() {
  apt_update_retry apt-get update
  # The riscv64 torch links libsleef.so.3 dynamically and is never auditwheel-repaired.
  apt-get install -y --no-install-recommends libsleef3 \
    || echo "WARNING: libsleef3 unavailable via apt; import torch will fail (libsleef.so.3 missing)"
  _torch_clear_unmounted_apt_lists
}

torch_wheel_missing_fallback() {
  # No torch wheel: the assemble path would resolve upstream torch and die under QEMU, so ship OpenCV only.
  local arch; arch="${1:-$(uname -m)}"
  local opencv_wheel
  opencv_wheel="$(ls /opt/wheels/opencv_contrib_python-*.whl 2>/dev/null | head -1 || true)"
  if [ -n "${opencv_wheel}" ]; then
    "${VENV}/bin/pip" install --no-deps "${opencv_wheel}"
  elif [ -d /opt/opencv5/lib ]; then
    local cv2_src
    cv2_src="$(find /opt/opencv5/lib -maxdepth 3 -name cv2 -type d 2>/dev/null | head -1 || true)"
    local _sp
    _sp="$(venv_site_packages)"
    if [ -n "${cv2_src}" ] && [ -n "${_sp}" ]; then
      cp -a "${cv2_src}" "${_sp}/" 2>/dev/null || true
    fi
  fi
  if "${VENV}/bin/python" -c "import cv2; print('cv2', cv2.__version__)" 2>/dev/null; then
    echo "cv2 import OK"
  else
    echo "WARNING: cv2 not available (cross-compiled OpenCV may lack Python bindings for riscv64)"
  fi
  # The sentinel smoke-runtime-image.sh surfaces, so a torch-less image cannot pass unnoticed.
  _torch_write_missing_marker "${arch}" 'no torch wheel in /opt/wheels at build time; assemble-torch-app.sh skipped'
  {
    echo "############################################################"
    echo "WARNING: SHIPPING ${arch} RUNTIME IMAGE WITHOUT PYTORCH"
    echo "  (no torch wheel in /opt/wheels; app assembly was skipped)"
    echo "  Sentinel: ${VENV}/.torch-missing -- runtime smoke will flag it."
    echo "############################################################"
  } >&2
  echo "${arch} fallback venv ready (no torch wheel in /opt/wheels; skipped app assembly)"
}

# Probes the headers the pip builds need with their compiler and flags: <1 s instead of a 9-min failed compile.
verify_native_source_headers() {
  local cc="${CC:-gcc}" cxx="${CXX:-g++}" tmp rc=0
  command -v "${cc}" >/dev/null 2>&1 || cc=gcc
  command -v "${cxx}" >/dev/null 2>&1 || cxx=g++
  tmp="$(mktemp -d)"
  printf '#include <string.h>\nint main(void){return (int)strlen("");}\n' > "${tmp}/t.c"
  printf '#include <cstdlib>\n#include <string>\nint main(){std::string s; return std::atoi("0")+(int)s.size();}\n' > "${tmp}/t.cpp"
  printf '#include <stdio.h>\n#include <jpeglib.h>\nint main(void){struct jpeg_decompress_struct c; (void)c; return 0;}\n' > "${tmp}/j.c"
  # shellcheck disable=SC2086  # intentional word-splitting of the *FLAGS vars
  "${cc}"  ${CPPFLAGS:-} ${CFLAGS:-}   "${tmp}/t.c"   -o "${tmp}/t_c"   2>"${tmp}/c.err"   || { echo "PREFLIGHT FAIL: native C compile cannot find system headers (e.g. string.h)" >&2; sed 's/^/    /' "${tmp}/c.err" >&2; rc=1; }
  # shellcheck disable=SC2086
  "${cxx}" ${CPPFLAGS:-} ${CXXFLAGS:-} "${tmp}/t.cpp" -o "${tmp}/t_cpp" 2>"${tmp}/cpp.err" || { echo "PREFLIGHT FAIL: native C++ compile cannot resolve libstdc++ #include_next (<cstdlib> -> stdlib.h)" >&2; sed 's/^/    /' "${tmp}/cpp.err" >&2; rc=1; }
  # shellcheck disable=SC2086
  "${cc}"  ${CPPFLAGS:-} ${CFLAGS:-}   "${tmp}/j.c"   -c -o "${tmp}/j.o" 2>"${tmp}/j.err"   || { echo "PREFLIGHT FAIL: jpeglib.h not usable (Pillow JPEG support needs libjpeg-dev)" >&2; sed 's/^/    /' "${tmp}/j.err" >&2; rc=1; }
  rm -rf "${tmp}"
  if [ "${rc}" -ne 0 ]; then
    echo "Native source-build preflight FAILED with ${cc}/${cxx}; CPPFLAGS='${CPPFLAGS:-}' CXXFLAGS='${CXXFLAGS:-}'" >&2
    return 1
  fi
  echo "Native source-build preflight OK (C string.h, C++ #include_next stdlib.h, jpeglib.h) via ${cc}/${cxx}"
}

configure_foreign_arch_compiler_env() {
  local host_arch="$1"
  if [ "${host_arch}" != "x86_64" ]; then
    export CC=/opt/gcc-${GCC_VERSION:-16.2.0}/bin/gcc
    export CXX=/opt/gcc-${GCC_VERSION:-16.2.0}/bin/g++
    unset CC_LD CXX_LD RUSTC_WRAPPER SCCACHE_RECACHE
    echo "sccache bypass: CC=${CC} CXX=${CXX} (host ${host_arch})"
    # Abort in seconds, not after a multi-minute source build.
    verify_native_source_headers || exit 1
  fi
}

apply_torch_app_env_defaults() {
  : "${ONNX_PACKAGE:=onnxruntime}"
  : "${PYTORCH_EXTRA:=pytorch-cpu}"
  : "${SKIP_TORCH_TEST_EXTRAS:=true}"
  PY_PROTOBUF_VERSION="$(_stv_pin PY_PROTOBUF_VERSION "${STV_CORE_DIR:-/opt/scripts/core}/tool-pins.env")" || return 1
  export ONNX_PACKAGE PYTORCH_EXTRA SKIP_TORCH_TEST_EXTRAS PY_PROTOBUF_VERSION
}

setup_torch_app() {
  cross_skip "torch application install" && return 0

  local host_arch
  host_arch="$(uname -m)"

  # Only riscv64 has no index torch to fall back to, so only it stops without a chain wheel.
  if [ "${host_arch}" = "riscv64" ]; then
    install_riscv64_runtime_libs
    if ! compgen -G "/opt/wheels/torch-*.whl" >/dev/null; then
      torch_wheel_missing_fallback "${host_arch}"
      return 0
    fi
    echo "riscv64 torch wheel present in /opt/wheels; routing through assemble-torch-app.sh"
  fi

  configure_foreign_arch_compiler_env "${host_arch}"

  apply_torch_app_env_defaults
  /opt/scripts/03-media/final/assemble-torch-app.sh "${TORCH_APP_MODE}"

  verify_torch_import_or_fail "${host_arch}"
}

verify_torch_import_or_fail() {
  # A silent uv sync failure drops torch with no other signal, so check it here, not in the runtime smoke.
  local host_arch="$1" ver _import_err
  # From /: a pytorch source tree in the CWD would shadow the installed torch via sys.path[0].
  if ver="$(cd / && "${VENV}/bin/python" -c 'import torch; print(torch.__version__)' 2>/dev/null)"; then
    echo "torch import OK (${ver}, ${host_arch})"
    return 0
  fi
  # Name the real import error, from the same neutral dir.
  _import_err="$(cd / && "${VENV}/bin/python" -c 'import torch' 2>&1 || true)"
  if [ "${ALLOW_TORCHLESS_RUNTIME:-0}" = "1" ]; then
    _torch_write_missing_marker "${host_arch}" 'torch not importable after assemble-torch-app; ALLOW_TORCHLESS_RUNTIME=1'
    echo "WARNING: torch not importable but ALLOW_TORCHLESS_RUNTIME=1 -- shipping torch-less (sentinel written)" >&2
    return 0
  fi
  {
    echo "ERROR: torch is not importable in ${VENV} after assemble-torch-app (${host_arch})."
    echo "  torch is expected here (installed by uv sync via the ml-ai extra). A silent"
    echo "  uv-sync failure most likely dropped it -- scan the assemble output above for"
    echo "  'uv sync ... had issues' or 'Extra ... is not defined'. Set"
    echo "  ALLOW_TORCHLESS_RUNTIME=1 to knowingly ship a torch-less image."
    echo "  ---- actual 'import torch' error ----"
    printf '  %s\n' "${_import_err:-(no output captured)}"
    echo "  -------------------------------------"
  } >&2
  exit 1
}

# After the extras, so the guide renderer's pin wins over the markdown-it-py myst-parser pulled in. docs/shared-script-libraries.md#the-parser-in-the-image
install_dartdoc_guide_parser() {
  cross_skip "dartdoc guide parser" && return 0
  local req rc=0
  req="$(mktemp --suffix=.txt)"
  # The project's uv.lock is the only copy of the pin; the export lives as long as this install.
  uv_lock_export /opt/scripts/packaging/dartdoc "${req}" \
    && uv pip install --python "${VENV}/bin/python" --require-hashes -r "${req}" || rc=$?
  rm -f -- "${req}"
  [ "${rc}" -eq 0 ] || { echo "ERROR: the dartdoc guide parser did not install from quality/dartdoc's uv.lock (exit ${rc})" >&2; exit 1; }
  dartdoc_guide_parser_requirers_met
}

# uv pip install only warns when the pin breaks a requirer such as myst-parser, so that fails the RUN here.
dartdoc_guide_parser_requirers_met() {
  local out rc=0 broken
  out="$(uv pip check --python "${VENV}/bin/python" 2>&1)" || rc=$?
  broken="$(printf '%s\n' "${out}" | grep -wE 'markdown-it-py|mdurl' || true)"
  if [ "${rc}" -le 1 ] && [ -z "${broken}" ]; then
    return 0
  fi
  printf '%s\n' "${broken:-${out}}" | sed 's/^/  /' >&2
  echo "ERROR: ${VENV} holds a package whose markdown-it-py or mdurl requirement quality/dartdoc's uv.lock breaks (uv pip check exit ${rc})" >&2
  exit 1
}

# <key> <file>: one pin from the image's own copy of the pin files.
_stv_pin() {
  local v
  v="$(sed -n "s/^$1=//p" "$2" 2>/dev/null | head -1)"
  [ -n "${v}" ] || { echo "ERROR: $1 is not pinned in $2" >&2; return 1; }
  printf '%s' "${v}"
}

# auditwheel and its patchelf on every arch (CON190); brotli for fontTools' WOFF2 (CON359); Playwright's wheel where one exists, its browsers in their own RUN (CON137).
install_image_python_tools() {
  cross_skip "image python tools" && return 0
  local core="${STV_CORE_DIR:-/opt/scripts/core}" aw pe pw br
  local -a pkgs
  aw="$(_stv_pin PY_AUDITWHEEL_VERSION "${core}/versions.env")" || return 1
  pe="$(_stv_pin PY_PATCHELF_VERSION "${core}/versions.env")" || return 1
  br="$(_stv_pin PY_BROTLI_VERSION "${core}/versions.env")" || return 1
  pkgs=("auditwheel==${aw}" "patchelf==${pe}")
  case "$(uname -m)" in
    x86_64|aarch64) pw="$(_stv_pin PY_PLAYWRIGHT_VERSION "${core}/tool-pins.env")" || return 1; pkgs+=("playwright==${pw}") ;;
    *) echo "NOTE: Playwright publishes no $(uname -m) wheel; ${VENV} ships without it" ;;
  esac
  uv pip install --python "${VENV}/bin/python" "${pkgs[@]}"
  # No wheel for this CPython: brotli builds against the venv's pinned setuptools, never a fetched one.
  uv pip install --python "${VENV}/bin/python" --no-build-isolation "brotli==${br}"
  "${VENV}/bin/auditwheel" --version
}

cleanup_wheelhouse() {
  : "${KEEP_WHEELHOUSE:=0}"
  # Nothing after venv assembly reads /opt/wheels; KEEP_WHEELHOUSE=1 keeps it for debugging.
  if [ "${BUILD_MODE}" = "cross" ]; then
    echo "Keeping /opt/wheels (pure cross artifact mode; venv assembly deferred)"
    return 0
  fi
  if [ "${KEEP_WHEELHOUSE}" = "1" ]; then
    echo "Keeping /opt/wheels (KEEP_WHEELHOUSE=1)"
    return 0
  fi
  # A read-only bind mount never ships and cannot be removed; only the COPY fallback is a real dir.
  if mountpoint -q /opt/wheels 2>/dev/null; then
    echo "/opt/wheels is a bind-mount (AP3) — ephemeral, nothing to remove"
    return 0
  fi
  rm -rf /opt/wheels
  echo "Removed /opt/wheels after successful venv assembly (set KEEP_WHEELHOUSE=1 to keep)"
}

# uid 1001 cannot write __pycache__ into /opt/venv, so compile once as root with the target python.
bytecompile_venv() {
  : "${VENV_COMPILE:=1}"
  [ "${VENV_COMPILE}" = "1" ] || { echo "VENV_COMPILE=0 — skipping venv byte-compile"; return 0; }
  local py="${VENV}/bin/python"
  [ -x "${py}" ] || return 0
  echo "Byte-compiling ${VENV}/lib (AP2; may be slow under qemu on cross arches)..."
  "${py}" -m compileall -q -j0 "${VENV}/lib" 2>/dev/null \
    || echo "  (compileall best-effort — some modules skipped; non-fatal)"
}

# Keeps /opt/venv's chain ORT wheels for consumer CI. See docs/python-ci.md § Trap 3 — ONNX Runtime comes from the chain, not PyPI
stage_chain_ort_wheels() {
  cross_skip "chain ORT wheel store" && return 0
  local store="${ORT_CHAIN_WHEEL_DIR:?ORT_CHAIN_WHEEL_DIR is unset (Dockerfile.torch ENV)}"
  local census=/opt/scripts/03-media/final/ort-venv-census.py out wheel
  mkdir -p "${store}"
  out="$("${VENV}/bin/python" -I "${census}" --purge-list)" || { echo "ERROR: the ORT census cannot read ${VENV}" >&2; exit 1; }
  if [ -z "${out}" ]; then
    echo "${VENV} carries no ONNX Runtime; ${store} stays empty"
    return 0
  fi
  out="$("${VENV}/bin/python" -I "${census}" --check --store /opt/wheels 2>&1)" \
    || { printf '%s\n' "${out}" >&2; echo "ERROR: ${VENV}'s ONNX Runtime is not the chain's" >&2; exit 1; }
  while IFS= read -r wheel; do
    cp -f "/opt/wheels/${wheel}" "${store}/"
  done < <(printf '%s\n' "${out}" | sed -n 's/^ORT-CENSUS chain .* = \([^/]*\.whl\)$/\1/p')
  "${VENV}/bin/python" -I "${census}" --check --store "${store}" \
    || { echo "ERROR: ${store} does not hold exactly the chain wheels ${VENV} was installed from" >&2; exit 1; }
}

# Never fatal. See docs/cross-build-verification.md § Measuring the torch RUN's wait before `uv venv`
_STV_T0="$(date +%s)"
_stv_mark() {
  local now
  now="$(date +%s)"
  echo "[torch-venv:timing] $1 epoch=${now} +$((now - _STV_T0))s"
}

_stv_wheelhouse_line() {
  local d="${1:-/opt/wheels}" counts="" digest=""
  if [ -d "${d}" ]; then
    counts="$(find "${d}" -type f -printf '%s\n' 2>/dev/null | awk '{n++; s+=$1} END {printf "files=%d bytes=%d", n, s}' || true)"
    digest="$( (wheelhouse_manifest "${d}" | sha256sum) 2>/dev/null || true)"
  fi
  digest="${digest%% *}"
  echo "[torch-venv] wheelhouse ${counts:-files=0 bytes=0} sha256=${digest:-none}"
}

main() {
  _stv_mark start
  _stv_wheelhouse_line
  setup_torch_venv
  _stv_mark setup_torch_venv
  seed_opencv5_bindings
  _stv_mark seed_opencv5_bindings
  setup_torch_deps
  _stv_mark setup_torch_deps
  setup_torch_app
  _stv_mark setup_torch_app
  install_dartdoc_guide_parser
  _stv_mark install_dartdoc_guide_parser
  install_image_python_tools
  _stv_mark install_image_python_tools
  stage_chain_ort_wheels
  _stv_mark stage_chain_ort_wheels
  bytecompile_venv
  _stv_mark bytecompile_venv
  cleanup_wheelhouse
  _stv_mark cleanup_wheelhouse
}

main "$@"
