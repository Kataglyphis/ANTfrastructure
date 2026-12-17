#!/usr/bin/env bash
# <hub tree> [dest] [bin dir]: the gate tools at the hub's pins, through the gates' own bootstraps; see docs/gates-image.md#how-it-is-built
set -euo pipefail

SRC="${1:?the hub files the gates image reads}"
DEST="${2:-/opt/gates}"
BIN_DIR="${3:-/usr/local/bin}"
CORE_DIR="${SRC}/linux/scripts/01-core"
err() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# shellcheck source=linux/scripts/01-core/lint-tool-release.sh
source "${CORE_DIR}/lint-tool-release.sh"

# The binary gates fetch a pinned, sha256-checked release; this puts that release on PATH.
gates_install_release_tools() {
  local tool cache_var GATES_TOOL_BIN=""
  for tool in shellcheck actionlint hadolint; do
    cache_var="${tool^^}_CACHE_DIR"
    export "${cache_var}=${DEST}/tools"
    lint_tool_ensure "${tool}" GATES_TOOL_BIN
    [ -x "${GATES_TOOL_BIN}" ] || err "${tool}: the bootstrap left no binary at ${GATES_TOOL_BIN}"
    ln -sf "${GATES_TOOL_BIN}" "${BIN_DIR}/${tool}"
  done
}

# lint-secrets.sh owns the gitleaks pin and fetch; a scan of an empty tree runs that bootstrap alone.
gates_install_gitleaks() {
  local empty found
  empty="$(mktemp -d)"
  XDG_CACHE_HOME="${DEST}/cache" PATH="/usr/bin:/bin" bash "${SRC}/linux/scripts/lint-secrets.sh" "${empty}" >/dev/null
  rm -rf "${empty}"
  found="$(find "${DEST}/cache" -type f -name gitleaks -perm -u+x | head -n1)"
  [ -n "${found}" ] || err "gitleaks: lint-secrets.sh's bootstrap left no binary under ${DEST}/cache"
  ln -sf "${found}" "${BIN_DIR}/gitleaks"
}

# Hardlinked from the uv cache in one layer, so the venv costs no second copy and a later locked sync finds every wheel.
gates_install_python_tools() {
  local py="/opt/python/bin/python3"
  export UV_CACHE_DIR="${DEST}/uv-cache" UV_LINK_MODE=hardlink UV_PYTHON_DOWNLOADS=never
  mkdir -p "${DEST}/quality/cmake-format"
  cp "${SRC}/quality/pyproject.toml" "${SRC}/quality/uv.lock" "${DEST}/quality/"
  cp "${SRC}/quality/cmake-format/pyproject.toml" "${SRC}/quality/cmake-format/uv.lock" "${DEST}/quality/cmake-format/"
  UV_PROJECT_ENVIRONMENT="${DEST}/venv" uv sync --project "${DEST}/quality" --locked --no-install-project --python "${py}"
  UV_PROJECT_ENVIRONMENT="${DEST}/cmake-format" uv sync --project "${DEST}/quality/cmake-format" --locked --no-install-project --python "${py}"
  "${DEST}/cmake-format/bin/python" -I "${SRC}/linux/scripts/lib/cmakelang-py315.py" \
    || err "cmakelang-py315.py could not patch cmake-format in ${DEST}/cmake-format"
  ln -sf "${DEST}/cmake-format/bin/cmake-format" "${BIN_DIR}/cmake-format"
  # lint-python-types.sh runs ruff and ty through uvx at their pins; this caches both tool environments.
  # shellcheck source=linux/scripts/01-core/load-versions-env.sh
  source "${CORE_DIR}/load-versions-env.sh"
  load_versions_env "${CORE_DIR}/tool-pins.env"
  uvx "ruff@${RUFF_VERSION:?}" --version
  uvx "ty@${TY_VERSION:?}" --version
}

# No apt cache mount: the lists leave the layer, which is about its size.
gates_install_jq() {
  # shellcheck source=linux/scripts/01-core/ubuntu-mirror.sh
  source "${CORE_DIR}/ubuntu-mirror.sh"
  apt_update_retry apt-get update
  apt-get install -y --no-install-recommends jq
  apt-get clean
  rm -rf /var/lib/apt/lists/*
}

mkdir -p "${DEST}" "${BIN_DIR}"
gates_install_jq
gates_install_release_tools
gates_install_gitleaks
gates_install_python_tools
