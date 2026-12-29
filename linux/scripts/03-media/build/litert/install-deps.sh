#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../../core/common.sh"
media_install_deps_init "${SCRIPT_DIR}"

echo "[INFO] Installing LiteRT dependencies..."

target_packages=(
    libopenblas-dev
    liblapack-dev
)

if is_cross; then
  report_cross_python_development "[INFO] " "[WARN] " "skipping LiteRT Python wheel support"
fi

install_deps_preamble build-essential cmake git patch pkg-config curl unzip cpio gfortran ninja-build

install_target_packages "${target_packages[@]}"

# Do not wipe /var/lib/apt/lists: it is a BuildKit cache mount, so that saves no size and forces re-downloads.

echo "[INFO] Using existing Python venv (expected at /opt/python/.venv)..."
export PATH="${HOME}/.local/bin:${PATH}"

# The litert stage's ARGs carry these pins: this RUN mounts no versions.env.
uv pip install --upgrade pip "setuptools==${PY_SETUPTOOLS_VERSION:?litert install-deps.sh: PY_SETUPTOOLS_VERSION unset}" "wheel==${PY_WHEEL_VERSION:?litert install-deps.sh: PY_WHEEL_VERSION unset}"
uv pip install "cython==${PY_CYTHON_VERSION:?litert install-deps.sh: PY_CYTHON_VERSION unset}" "pybind11==${PY_PYBIND11_VERSION:?litert install-deps.sh: PY_PYBIND11_VERSION unset}"
uv pip install numpy
