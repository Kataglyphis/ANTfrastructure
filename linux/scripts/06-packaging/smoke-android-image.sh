#!/usr/bin/env bash
# The Android add-on's tools, run as its runtime user (uid 1001, not root); see docs/addon-images.md#the-android-add-on-latest-android
set -euo pipefail

_SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
# shellcheck source=linux/scripts/06-packaging/smoke-common.sh
source "${_SCRIPT_DIR}/smoke-common.sh"

: "${ANDROID_HOME:?ANDROID_HOME names the SDK the image sets}"
: "${ANDROID_PAYLOAD_DIR:=/opt/android}"
_android_ok=0

_android_row() {
  local name="$1"; shift
  if "$@" >/dev/null 2>&1; then
    pass "${name}"
    _android_ok=$((_android_ok + 1))
  else
    fail "${name}"
  fi
}

# The SDK, NDK, build tools and platforms, as the chain's android-smoke checks them.
bash "${_SCRIPT_DIR}/smoke-android.sh"

# The /opt prefixes :latest's ARCH-PARITY table asserted before the Android stack moved here.
_ANDROID_ADDON_PREFIXES="android android-sdk"

# <root>: one row per prefix, present and not empty.
android_prefix_rows() {
  local root="${1:-/opt}" p
  for p in ${_ANDROID_ADDON_PREFIXES}; do
    _android_row "${root}/${p} is present and not empty" compgen -G "${root}/${p}/*"
  done
}

android_prefix_rows /opt
_android_row "the add-on carries no payload-off marker" test ! -e "${ANDROID_PAYLOAD_DIR}/.android-payload-off"
_android_row "the emulator binary is present" test -x "${ANDROID_HOME}/emulator/emulator"
_android_row "one x86_64 system image is present" compgen -G "${ANDROID_HOME}/system-images/android-*/google_apis/x86_64"

# Judges /opt/android's ABI here, since :latest no longer carries it: docs/linux-cross-builds.md#the-android-abi-is-a-target-not-the-build-host
_ANDROID_ABI_MACHINE="arm64-v8a:183 x86_64:62 x86:3 riscv64:243"

_android_abi_want() {
  local row
  for row in ${_ANDROID_ABI_MACHINE}; do
    [ "${row%%:*}" = "$1" ] && { printf '%s' "${row#*:}"; return 0; }
  done
  return 1
}

# Scans .a members too: `file` on an archive does not report its members' machine.
_android_abi_py() {
  cat <<'PY'
import collections
import os
import struct
import sys


def machine(b):
    return struct.unpack_from("<H", b, 18)[0] if b[:4] == b"\x7fELF" else None

def archive_machine(path):
    with open(path, "rb") as fh:
        if fh.read(8) != b"!<arch>\n":
            return None
        for _ in range(6):                      # skip "/" and "//" bookkeeping members
            head = fh.read(60)
            if len(head) < 60:
                return None
            size = int(head[48:58].decode("ascii", "replace").strip() or 0)
            body = fh.read(min(size, 20))
            fh.seek(size - len(body) + (size % 2), 1)
            got = machine(body)
            if got:
                return got
    return None

def abi_tree(path):
    parts = os.path.relpath(path, sys.argv[1]).split(os.sep)
    if parts[:2] == ["onnxruntime", "x86_64"] or (parts[0] == "python" and len(parts) > 2):
        return parts[1]
    return ""

seen, sample = collections.Counter(), {}
for root, _dirs, files in os.walk(sys.argv[1]):
    for name in files:
        path = os.path.join(root, name)
        try:
            if name.endswith(".a"):
                got = archive_machine(path)
            elif name.endswith(".so") or ".so." in name:
                with open(path, "rb") as fh:
                    got = machine(fh.read(20))
            else:
                continue
        except OSError:
            continue
        if got:
            key = (abi_tree(path), got)
            seen[key] += 1
            sample.setdefault(key, path)
for key, count in seen.most_common():
    print(f"MACH {key[1]} {count} {sample[key]}")
PY
}

# <probe text>: the advertised ABI, then the MACH lines of _android_abi_py. Judges it; a missing claim fails.
android_abi_gate() {
  local out="$1" abi want mach count path tree total=0 bad=0
  abi="$(printf '%s' "${out}" | sed -n 's/^ABI //p' | head -1)"
  if [ -z "${abi}" ] || [ "${abi}" = unset ]; then
    fail "the add-on does not advertise ANDROID_TARGET_ABI -- a consumer cannot tell which Android ABI /opt/android was built for"
    return 0
  fi
  if ! _android_abi_want "${abi}" >/dev/null; then
    fail "ANDROID_TARGET_ABI=${abi} in the add-on is not an ABI this gate knows (${_ANDROID_ABI_MACHINE})"
    return 0
  fi
  while read -r _tag mach count path; do
    [ "${_tag}" = MACH ] || continue
    total=$((total + count))
    tree="${abi}"
    # flet-build targets two ABIs, so its Python has one tree per ABI, and the directory names the claim.
    case "${path}" in
      "${ANDROID_PAYLOAD_DIR}"/python/*/*) tree="${path#"${ANDROID_PAYLOAD_DIR}"/python/}"; tree="${tree%%/*}" ;;
      "${ANDROID_PAYLOAD_DIR}"/onnxruntime/x86_64/*) tree=x86_64 ;;
    esac
    want="$(_android_abi_want "${tree}")" || want=unknown
    if [ "${mach}" != "${want}" ]; then
      fail "/opt/android carries ${count} object(s) of ELF machine ${mach} but that tree is for ${tree} (machine ${want}) -- e.g. ${path}; a consumer linking for ${tree} gets \"is incompatible\" at link time"
      bad=$((bad + 1))
    fi
  done <<EOF
$(printf '%s' "${out}")
EOF
  if [ "${total}" -eq 0 ]; then
    echo "  WARN no Android ELF objects found under /opt/android -- non-fatal"
  elif [ "${bad}" -eq 0 ]; then
    echo "  OK  ${total} Android object(s) are all ${abi}, flet's Python and the emulator's ONNX Runtime each their own directory's ABI"
  fi
}

# What the add-on says and holds: the advertised ABI, then one MACH line per ELF machine under /opt/android.
android_abi_probe() {
  printf 'ABI %s\n' "${ANDROID_TARGET_ABI:-unset}"
  _android_abi_py | python3 - "${ANDROID_PAYLOAD_DIR}"
}

# LiteRT's C API as an app's native code uses it, from the shipped tree alone.
android_litert_links() {
  local root="${LITERT_ROOT_ANDROID:-/nonexistent}" machine
  case "${ANDROID_TARGET_ABI:-}" in
    arm64-v8a) machine=aarch64 ;;
    x86_64) machine=x86_64 ;;
    *) return 1 ;;
  esac
  printf '%s\n' '#include "litert/c/litert_compiled_model.h"' '#include "litert/c/litert_environment.h"' \
    'int main(void) { LiteRtEnvironment e; return LiteRtCreateEnvironment(0, 0, &e) != kLiteRtStatusOk; }' \
    | "${ANDROID_NDK_HOME}/toolchains/llvm/prebuilt/linux-x86_64/bin/${machine}-linux-android${ANDROID_API_LEVEL}-clang" \
      -x c - "-I${root}/include" "-L${root}/lib" -lLiteRt -o /dev/null
}

# <minor>: the Android Python for both ABIs flet-build targets is the image's own minor, never Flet's older one.
android_python_rows() {
  local abi
  for abi in arm64-v8a x86_64; do
    _android_row "libpython$1 for ${abi}" test -s "${ANDROID_PAYLOAD_DIR}/python/${abi}/lib/libpython$1.so"
    _android_row "the pyo3-config of Python $1 for ${abi}" grep -qx "lib_name=python$1" "${ANDROID_PAYLOAD_DIR}/python/${abi}/pyo3-config.txt"
  done
}
android_python_rows "$(python3 -c 'import sys; print("%d.%d" % sys.version_info[:2])')"

_android_row "the GStreamer tree is present" test -d "${GSTREAMER_ROOT_ANDROID:-/nonexistent}"
_android_row "the ONNX Runtime tree is present" test -d "${ONNXRUNTIME_ROOT_ANDROID:-/nonexistent}"
for _l in libonnxruntime.so libonnxruntime-genai.so; do
  _android_row "${_l} for the x86_64 emulator" test -s "${ONNXRUNTIME_ROOT_ANDROID:-/nonexistent}/x86_64/lib/${_l}"
done
_android_row "an app compiles and links LiteRT from the shipped tree" android_litert_links
_android_row "the OpenCV tree is present" test -d "${OPENCV_ROOT_ANDROID:-/nonexistent}"

# flet-build's prerequisites: the Android Rust targets, writable caches and the cached build template. CON342 moved them here.
_android_row "flet-build is on PATH" command -v flet-build
for _t in aarch64-linux-android x86_64-linux-android; do
  _android_row "rustup has ${_t}" sh -c 'rustup target list --installed | grep -qx "$1"' _ "${_t}"
done
for _d in "${FLET_CACHE_DIR:-/nonexistent}" "${GRADLE_USER_HOME:-/nonexistent}" "${PUB_CACHE:-/nonexistent}"; do
  _android_row "${_d} is writable by the runtime user" sh -c ': > "$1/.smoke-probe.$$" && rm -f "$1/.smoke-probe.$$"' _ "${_d}"
done
_android_row "flet's build template is cached" compgen -G "${FLET_CACHE_DIR:-/nonexistent}/build-template/*/flet-build-template.zip"

# The ABI of the payload, judged last so its verdict sits beside the trees it reads.
android_abi_gate "$(android_abi_probe)"

[ "${_android_ok}" -gt 0 ] || { printf 'android-smoke: asserted nothing\n' >&2; exit 1; }
smoke_summary
