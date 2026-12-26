#!/usr/bin/env bash
# The finished Linux packages of one GPU variant against the image's ONNX Runtime and the locked model. See docs/linux-gpu-package-checks.md#check-a-whole-candidate
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/01-core/platform.sh
source "${here}/../01-core/platform.sh"
# shellcheck source=linux/scripts/lib/gpu-profile-env.sh
source "${here}/../lib/gpu-profile-env.sh"
# shellcheck source=linux/scripts/lib/gpu-variants.sh
source "${here}/../lib/gpu-variants.sh"
# shellcheck source=linux/scripts/06-packaging/ort-runtime-bundle.sh
source "${here}/ort-runtime-bundle.sh"
# shellcheck source=linux/scripts/06-packaging/ort-package-proof.sh
source "${here}/ort-package-proof.sh"

usage() {
  cat >&2 <<'USAGE'
usage: verify-gpu-packages.sh --lib DIR --notices DIR [OPTION...] nvidia|amd ARCH PACKAGE...
  PACKAGE is a .tar.gz, .deb or .AppImage, at most one of each. DIR and PROGRAM lie below the application's directory.
  --at FORMAT=DIR           that directory in a tar, deb or appimage, by default the package's root; '*' is the one top directory
  --core NAME               a core the program loads, by default libonnxruntime.so.1, which AMD's plugin always needs
  --reject-links            no ONNX Runtime library may be a link
  --plugin-notices DIR      the texts of AMD's plugin; amd needs it
  --models DIR --lock FILE  the model files and the data lock that pins them
  --program PROGRAM         an executable that every package carries with the same bytes
  --deb-field NAME=PATTERN  a field of the DEB, whose Architecture must always be ARCH's
USAGE
  exit 2
}

declare -A at=([tar]='' [deb]='' [appimage]='') seen=()
cores=() programs=() fields=() strict=(--reject-invalid)
lib='' notices='' plugin_notices='' models='' lock='' program_sums=''
while [[ "${1:-}" == --* ]]; do
  if [[ "$1" == --reject-links ]]; then strict+=("$1"); shift; continue; fi
  [[ -n "${2:-}" ]] || usage
  case "$1" in
    --at) case "$2" in tar=?* | deb=?* | appimage=?*) at["${2%%=*}"]="${2#*=}" ;; *) usage ;; esac ;;
    --lib) lib="$2" ;;
    --core) ort_core_name "$2" || usage; cores+=("$2") ;;
    --notices) notices="$2" ;;
    --plugin-notices) plugin_notices="$2" ;;
    --models) models="$2" ;;
    --lock) lock="$2" ;;
    --program) programs+=("$2") ;;
    --deb-field) [[ "$2" == ?*=?* ]] || usage; fields+=("$2") ;;
    *) usage ;;
  esac
  shift 2
done
[[ $# -ge 3 && -n "${lib}" && -n "${notices}" && "${models:+set}" == "${lock:+set}" ]] || usage
vendor="$1" arch="$(arch_normalize "$2")"
shift 2
[[ ${#cores[@]} -gt 0 ]] || cores=(libonnxruntime.so.1)
kind="$(gpu_variant_fact "linux-${vendor}-${arch/#amd64/x64}" provider)" || exit 2
if [[ "${kind}" == migraphx ]]; then
  cores+=("${ORT_PLUGIN_CORE}")
  [[ -n "${plugin_notices}" ]] || usage
fi

# Usage: application_dir DIR; prints where the open package keeps the application.
application_dir() {
  local -a tops
  if [[ "$1" != '*' ]]; then printf '%s\n' "${GPU_PACKAGE_ROOT}${1:+/$1}"; return 0; fi
  mapfile -d '' -t tops < <(find "${GPU_PACKAGE_ROOT}" -mindepth 1 -maxdepth 1 -print0)
  if [[ ${#tops[@]} -eq 1 && -d "${tops[0]}" && ! -L "${tops[0]}" ]]; then printf '%s\n' "${tops[0]}"; return 0; fi
  echo 'The package must have one top directory' >&2
  return 1
}

# Usage: check_deb_fields DEB
check_deb_fields() {
  local field value
  for field in "Architecture=${arch}" "${fields[@]}"; do
    value="$(dpkg-deb --field "$1" "${field%%=*}")" || return 1
    # shellcheck disable=SC2053 # the caller's value is a pattern
    [[ "${value}" == ${field#*=} ]] || { printf 'DEB %s is "%s", not %s\n' "${field%%=*}" "${value}" "${field#*=}" >&2; return 1; }
  done
}

# Usage: check_programs APPLICATION
check_programs() {
  local program sums
  [[ ${#programs[@]} -gt 0 ]] || return 0
  for program in "${programs[@]}"; do ort_package_require_program "${GPU_PACKAGE_ROOT}" "$1/${program}" || return 1; done
  sums="$(cd "$1" && sha256sum -- "${programs[@]}")" || return 1
  [[ "${program_sums:=${sums}}" == "${sums}" ]] || { echo "The programs are not those of the first package" >&2; return 1; }
}

# Usage: check_package FORMAT FILE
check_package() {
  local app
  if [[ "$1" == deb ]]; then check_deb_fields "$2" || return 1; fi
  gpu_package_open "$1" "$2" "${work}" || return 1
  app="$(application_dir "${at[$1]}")" || return 1
  check_programs "${app}" || return 1
  ort_package_verify_gpu_tree "${strict[@]}" ${plugin_notices:+--plugin-notices "${app}/${plugin_notices}"} \
    "${kind}" "${GPU_PACKAGE_ROOT}" "${app}/${lib}" "${app}/${notices}" "${cores[@]}" || return 1
  if [[ -n "${lock}" ]]; then
    python3 -I "${here}/../../../shared/python/verify_locked_files.py" --root "${GPU_PACKAGE_ROOT}" --directory "${app}/${models}" --lock "${lock}" || return 1
  fi
  # The next package may need the space.
  rm -rf -- "${GPU_PACKAGE_ROOT}"
}

work="$(mktemp -d)"
trap 'rm -rf -- "${work}"' EXIT
for package in "$@"; do
  format="$(gpu_package_format "${package}")" || exit 1
  [[ -z "${seen[${format}]:-}" ]] || { printf 'Expected one %s package, got %s and %s\n' "${format}" "${seen[${format}]}" "${package}" >&2; exit 1; }
  seen["${format}"]="${package}"
  check_package "${format}" "${package}" || { printf 'GPU package check failed: %s\n' "${package}" >&2; exit 1; }
done
printf 'PASS: %d finished %s package(s) for %s match the image and the lock\n' "$#" "${vendor}" "${arch}"
