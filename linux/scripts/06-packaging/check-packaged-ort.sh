#!/usr/bin/env bash
# On a host without a GPU runtime: a package loads its own ONNX Runtime, refuses its GPU by name and goes on with the CPU. See docs/linux-gpu-package-checks.md#check-which-onnx-runtime-loads
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/06-packaging/ort-runtime-bundle.sh
source "${here}/ort-runtime-bundle.sh"
# shellcheck source=linux/scripts/lib/gpu-profile-env.sh
source "${here}/../lib/gpu-profile-env.sh"

usage() {
  cat >&2 <<'USAGE'
usage: check-packaged-ort.sh [--gpu cuda|migraphx [--gpu-by-default]] [--appimage FILE] --lib DIR -- COMMAND [ARG...]
  COMMAND runs one inference with the packaged program. KATAGLYPHIS_ORT_DEVICE names the device, and {device} in COMMAND becomes it.
  --lib DIR         the package's ONNX Runtime directory, here or inside the AppImage
  --appimage FILE   the AppImage that COMMAND starts
  --gpu PROVIDER    the package's GPU provider
  --gpu-by-default  the package chooses its GPU when no device is named
USAGE
  exit 2
}
die() { printf 'Packaged ONNX Runtime check failed: %s\n' "$1" >&2; exit 1; }

gpu='' by_default=0 image='' lib=''
option() { [[ -n "$2" ]] || usage; printf -v "$1" '%s' "$2"; }
until [[ "${1:-}" == -- ]]; do
  case "${1:-}" in
    --gpu) option gpu "${2:-}"; shift ;;
    --gpu-by-default) by_default=1 ;;
    --appimage) option image "${2:-}"; shift ;;
    --lib) option lib "${2:-}"; shift ;;
    *) usage ;;
  esac
  shift
done
shift
[[ $# -gt 0 && -n "${lib}" ]] || usage
case "${gpu}:${by_default}" in :0 | cuda:? | migraphx:?) ;; *) usage ;; esac

work="$(realpath -e -- "$(mktemp -d)")"
# A helper that the program left behind may still write its loader record, so a failed removal is tried again and decides nothing.
cleanup() {
  for _ in 1 2 3 4 5; do rm -rf -- "${work}" 2>/dev/null && return 0; sleep 1; done
  return 0
}
trap cleanup EXIT
mkdir -- "${work}/trace"
GPU_PACKAGE_ENV=()
if [[ -n "${image}" ]]; then
  gpu_package_open appimage "${image}" "${work}" || die "cannot unpack ${image}"
  shipped="${GPU_PACKAGE_ROOT}/${lib}"
  origin=(--runtime-root "${work}/appimage-tmp" --appimage-subdir "${lib}")
else
  shipped="$(realpath -e -- "${lib}")" || die "the package has no ${lib}"
  origin=(--runtime-root "${shipped}" --resolve-root "${shipped}")
fi
[[ -d "${shipped}" ]] || die "the package has no ${lib}"

# start DEVICE RECORD COMMAND...: the command without the host's settings, its loader's record in RECORD; no DEVICE names none.
start() {
  local device="$1" record="$2" setting=()
  shift 2
  [[ -z "${device}" ]] || setting=(KATAGLYPHIS_ORT_DEVICE="${device}")
  gpu_package_env -u LD_LIBRARY_PATH "${GPU_PACKAGE_ENV[@]}" "${setting[@]}" \
    LD_DEBUG=libs LD_DEBUG_OUTPUT="${work}/trace/${record}" "${@//\{device\}/"${device}"}"
}

# runs DEVICE COMMAND...: the inference passes, with no ONNX Runtime but the package's.
runs() {
  start "$1" "$@" || die "the inference with the device $1 failed"
  python3 -I "${here}/../../../shared/python/verify_ort_loader_trace.py" --trace-prefix "${work}/trace/$1" "${origin[@]}" ||
    die "the inference with the device $1 did not load the ONNX Runtime in ${lib}"
}

# in_package FILE: a path the program printed lies in the package's ONNX Runtime directory.
in_package() {
  local dir
  dir="$(dirname -- "$(realpath -m -- "$1")")"
  if [[ "${dir}" == "${shipped}" || "${dir}" == "${work}"/appimage-tmp/appimage_extracted_+([0-9a-f])/"${lib}" ]]; then return 0; fi
  return 1
}

# refused DEVICE COMMAND...: the start fails to register the package's own GPU module, for a library of the vendor's runtime.
refused() {
  local label="${1:-the default device}" module text path paths=()
  module="$(ort_python_provider_file "${shipped}" "${gpu}")"
  [[ -f "${module}" ]] || die "the package has no ${module##*/}"
  if start "$1" refused "${@:2}" > "${work}/refused.log" 2>&1; then
    cat "${work}/refused.log" >&2
    die "${label} worked where no GPU runtime was expected"
  fi
  text="$(<"${work}/refused.log")"
  printf '%s\n' "${text}"
  [[ "${text}" =~ [:[:space:]](lib[A-Za-z0-9_+.-]*\.so[.0-9]*):\ cannot\ open\ shared\ object\ file ]] || die "${label} was refused without the name of a missing host library"
  [[ -z "$(find "${shipped}" -name "${BASH_REMATCH[1]}" -print -quit)" ]] || die "${label} did not find ${BASH_REMATCH[1]}, which the package has"
  ort_vendor_library "${gpu}" "${BASH_REMATCH[1]}" || die "${label} did not find ${BASH_REMATCH[1]}, which is no library of the ${gpu} runtime, so the package must bring it"
  # A provider that ONNX Runtime loads by itself names the same library, but it would fail on a real GPU too.
  mapfile -t paths < <(grep -oE "failed to register: /[^[:space:]:]*/${module##*/}" <<< "${text}" | sed 's/^[^/]*//')
  [[ ${#paths[@]} -gt 0 ]] || die "${label} was refused before ${module##*/} was registered as a plugin"
  for path in "${paths[@]}"; do in_package "${path}" || die "${label} was refused at ${path}, which is not the package's"; done
}

runs cpu "$@"
if [[ -n "${gpu}" ]]; then
  refused "${gpu}" "$@"
  [[ "${by_default}" -eq 0 ]] || refused '' "$@"
  runs auto "$@"
fi
printf 'PASS: the package loads its own ONNX Runtime%s\n' "${gpu:+, refuses ${gpu} without its host libraries and goes on with the CPU}"
