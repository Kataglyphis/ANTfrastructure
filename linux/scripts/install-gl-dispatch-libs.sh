#!/usr/bin/env bash
# Installs the GL dispatch libraries the ELF and deb tests read from the host, retrying apt on a partial index.
set -euo pipefail

GL_DISPATCH_PACKAGES=(libegl1 libgl1 libglx0 libopengl0)

install_gl_dispatch_libs() {
  local attempts=3 delay="${INSTALL_GL_RETRY_DELAY:-15}"
  local attempt
  for ((attempt = 1; attempt <= attempts; attempt++)); do
    if sudo apt-get update -q && sudo apt-get install -y -q --no-install-recommends "${GL_DISPATCH_PACKAGES[@]}"; then
      return 0
    fi
    echo "install-gl-dispatch-libs: apt attempt ${attempt}/${attempts} failed" >&2
    if ((attempt < attempts)); then sleep "${delay}"; fi
  done
  echo "install-gl-dispatch-libs: apt could not install ${GL_DISPATCH_PACKAGES[*]}" >&2
  return 1
}

install_gl_dispatch_libs
