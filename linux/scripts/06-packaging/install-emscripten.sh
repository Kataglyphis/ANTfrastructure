#!/usr/bin/env bash
# Emscripten at ORT Web's pin for the image's arch, unpacked on the build host: docs/web-ai-runtimes.md#emscripten
set -euo pipefail

: "${EMI_PREFIX:=/opt/emscripten}"
: "${EMI_SOURCE:=/opt/emscripten-source}"
: "${EMI_NODE:=/usr/local/bin/node}"
: "${TR_CORE_DIR:=$(cd "$(dirname "${BASH_SOURCE[0]}")/../01-core" 2>/dev/null && pwd || echo /opt/scripts/core)}"
EMI_ARCHIVES=https://storage.googleapis.com/webassembly/emscripten-releases-builds/linux
# shellcheck source=linux/scripts/06-packaging/emscripten-source.sh
source "$(dirname "${BASH_SOURCE[0]}")/emscripten-source.sh"

emi_die() { printf 'install-emscripten: ERROR: %s\n' "$*" >&2; exit 1; }

# <arch>: the archive whose scripts and prebuilt libraries the arch takes; without its own, the x64 one.
emi_archive_name() {
  case "$1" in
    arm64) printf 'wasm-binaries-arm64.tar.xz' ;;
    *) printf 'wasm-binaries.tar.xz' ;;
  esac
}

# <arch> <tar args>: the verified archive under the prefix, without upstream's own test suite.
emi_unpack() {
  local arch="$1" name key tmp
  shift
  name="$(emi_archive_name "${arch}")"
  key="$(ems_archive_key "${arch}" || ems_archive_key amd64)"
  tmp="$(mktemp -d)"
  download_verified_cached "${EMI_ARCHIVES}/${ORT_EMSDK_RELEASE:?}/${name}" "${!key:?${key} is not pinned in versions.env}" \
    "${tmp}/${name}" "${TEST_RUNTIMES_CACHE_DIR}" || emi_die "the verified Emscripten ${ORT_EMSDK_VERSION} download failed"
  rm -rf "${EMI_PREFIX:?}"
  mkdir -p "${EMI_PREFIX}"
  tar -xJf "${tmp}/${name}" -C "${EMI_PREFIX}" --strip-components=1 --exclude='install/emscripten/test' "$@"
  rm -rf "${tmp}"
}

# <arch>: the android stage's Clang and Binaryen in place of the archive's x64 programs.
emi_install_source() {
  local stamp="${EMI_SOURCE}/.emscripten-source" want got
  [ -f "${stamp}" ] || emi_die "Emscripten publishes no $1 Linux archive and ${EMI_SOURCE} holds no source build (Dockerfile.android, stage emscripten-source)"
  want="$(ems_stamp "$1")"
  got="$(cat "${stamp}")"
  [ "${got}" = "${want}" ] || emi_die "${stamp} says '${got//$'\n'/ }', the pins are '${want//$'\n'/ }'"
  cp -a "${EMI_SOURCE}/." "${EMI_PREFIX}/"
}

# <arch>: a program of another machine is dropped from node_modules, where a Java fallback exists, and refused elsewhere.
emi_check_machines() {
  python3 -I - "${EMI_PREFIX}" "$1" <<'PY' || emi_die "the tree holds programs that do not run on $1"
import os
import sys

root, arch = sys.argv[1:]
machine = {"amd64": 62, "arm64": 183, "riscv64": 243}[arch]
bad = []
for folder, _, names in os.walk(root):
    for name in names:
        path = os.path.join(folder, name)
        if os.path.islink(path):
            continue
        with open(path, "rb") as f:
            head = f.read(20)
        if head[:4] != b"\x7fELF" or int.from_bytes(head[18:20], "little") == machine:
            continue
        if os.sep + "node_modules" + os.sep in path:
            print("NOTE: dropped", os.path.relpath(path, root))
            os.remove(path)
        else:
            bad.append(os.path.relpath(path, root))
print("\n".join("foreign: " + p for p in sorted(bad)), end="\n" if bad else "", file=sys.stderr)
sys.exit(bool(bad))
PY
}

emi_write_config() {
  printf "LLVM_ROOT = '%s/bin'\nBINARYEN_ROOT = '%s'\nNODE_JS = '%s'\n" "${EMI_PREFIX}" "${EMI_PREFIX}" "${EMI_NODE}" \
    > "${EMI_PREFIX}/emscripten/.emscripten"
}

# <arch>
emi_verify() {
  local got tool
  got="$(tr -d '" \n' < "${EMI_PREFIX}/emscripten/emscripten-version.txt")"
  # Upstream's release tags carry "-git" in this file too.
  [ "${got%-git}" = "${ORT_EMSDK_VERSION}" ] || emi_die "the archive holds Emscripten '${got}', the pin is ORT_EMSDK_VERSION=${ORT_EMSDK_VERSION}"
  for tool in clang clang++ wasm-ld llvm-ar llvm-nm llvm-objcopy wasm-opt wasm-emscripten-finalize wasm-metadce; do
    [ -s "${EMI_PREFIX}/bin/${tool}" ] || emi_die "${EMI_PREFIX}/bin/${tool} is missing"
  done
  emi_check_machines "$1"
}

main() {
  local lib arch="${EMI_ARCH:-$(dpkg --print-architecture)}"
  for lib in downloads.sh load-versions-env.sh; do
    # shellcheck source=/dev/null
    source "${TR_CORE_DIR}/${lib}"
  done
  installer_pin_defaults
  load_versions_env "${VERSIONS_ENV}"
  : "${ORT_EMSDK_VERSION:?ORT_EMSDK_VERSION is not pinned in ${VERSIONS_ENV}}"
  if ems_archive_key "${arch}" >/dev/null; then
    emi_unpack "${arch}"
  else
    emi_unpack "${arch}" --exclude='install/bin' --exclude='install/lib'
    emi_install_source "${arch}"
  fi
  emi_write_config
  emi_verify "${arch}"
  echo "OK: Emscripten ${ORT_EMSDK_VERSION} for ${arch} at ${EMI_PREFIX}"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@"
fi
