#!/usr/bin/env bash
# PIE, RELRO, BIND_NOW, the stack protector and _FORTIFY_SOURCE in shipped ELF files. See docs/linux-build-basics.md#the-elf-hardening-gate
set -euo pipefail
# First, because the logger behind it has a fail of its own that counts nothing.
# shellcheck source=linux/scripts/lib/gpu-profile-env.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib/gpu-profile-env.sh"

# Usage: verify-elf-hardening.sh [--in PACKAGE... --] SPEC...; SPEC is FILE[:executable|library][:fortify|no-fortify], by default executable and fortify.
usage() {
  echo 'usage: verify-elf-hardening.sh [--in PACKAGE... --] FILE[:executable|library][:fortify|no-fortify]...' >&2
  exit 2
}
packages=()
if [[ "${1:-}" == --in ]]; then
  shift
  while [[ $# -gt 0 && "$1" != -- ]]; do packages+=("$1"); shift; done
  [[ $# -gt 0 && ${#packages[@]} -gt 0 ]] || usage
  shift
fi
[[ $# -gt 0 ]] || usage
failures=0 graded=0

fail() {
  printf 'hardening FAIL: %s\n' "$*" >&2
  failures=$((failures + 1))
}

undefined_imports() {
  LC_ALL=C readelf --dyn-syms -W "$1" | awk '$7 == "UND" && $8 != "" { sub(/@.*/, "", $8); print $8 }'
}

# Usage: check_elf FILE LABEL KIND FORTIFY; one line per ELF, ok with what it found, or one FAIL line per missing property.
check_elf() {
  local file="$1" label="$2" kind="$3" fortify="$4" header program dynamic imports fortified verdict="" before="${failures}"
  header="$(LC_ALL=C readelf -hW "${file}" 2>/dev/null)" || { fail "${label}: not an ELF file"; return 0; }
  program="$(LC_ALL=C readelf -lW "${file}")" || { fail "${label}: readelf -l failed"; return 0; }
  dynamic="$(LC_ALL=C readelf -dW "${file}")" || { fail "${label}: readelf -d failed"; return 0; }
  imports="$(undefined_imports "${file}")" || { fail "${label}: readelf --dyn-syms failed"; return 0; }
  if [[ "${kind}" == executable ]]; then
    if grep -Eq '^ *Type: +DYN ' <<< "${header}" && grep -Eq '^ *INTERP ' <<< "${program}"; then
      verdict+=" PIE"
    else
      fail "${label}: not PIE (needs ELF type DYN and an INTERP segment)"
    fi
  fi
  if grep -Eq '^ *GNU_RELRO ' <<< "${program}"; then verdict+=" RELRO"; else fail "${label}: no GNU_RELRO segment (-z relro)"; fi
  if grep -Eq '\(FLAGS\).*\bBIND_NOW\b|\(FLAGS_1\).*\bNOW\b' <<< "${dynamic}"; then
    verdict+=" BIND_NOW"
  else
    fail "${label}: no BIND_NOW (DT_FLAGS BIND_NOW or DT_FLAGS_1 NOW, -z now)"
  fi
  if grep -qx '__stack_chk_fail' <<< "${imports}"; then
    verdict+=" __stack_chk_fail"
  else
    fail "${label}: no __stack_chk_fail import (stack protector)"
  fi
  # A binary that calls nothing _FORTIFY_SOURCE can bound imports no __*_chk: its spec says no-fortify.
  fortified="$(grep -E -m 1 '^__[A-Za-z0-9_]+_chk$' <<< "${imports}" || true)"
  if [[ -n "${fortified}" ]]; then
    verdict+=" ${fortified}"
  elif [[ "${fortify}" == fortify ]]; then
    fail "${label}: no __*_chk import (_FORTIFY_SOURCE)"
  fi
  if [[ ${failures} -eq ${before} ]]; then printf 'hardening ok: %s:%s\n' "${label}" "${verdict}"; fi
}

# Usage: package_elf ROOT NAME; the one ELF of that name, for a launcher script of the same name does not count.
package_elf() {
  local candidate
  local -a found=()
  while IFS= read -r -d '' candidate; do
    if readelf -h "${candidate}" > /dev/null 2>&1; then found+=("${candidate}"); fi
  done < <(find "$1" -type f -name "$2" -print0)
  [[ ${#found[@]} -eq 1 ]] || return 1
  printf '%s\n' "${found[0]}"
}

# Usage: check_spec SPEC [PACKAGE ROOT]; a file, or the ELF of that name in an unpacked package.
check_spec() {
  local file name kind fortify
  IFS=: read -r name kind fortify <<< "$1"
  file="${name}"
  graded=$((graded + 1))
  if [[ $# -gt 1 ]]; then
    file="$(package_elf "$3" "${name}")" || { fail "$2: not exactly one ELF named ${name}"; return 0; }
  fi
  [[ -f "${file}" ]] || { fail "${file}: no such file"; return 0; }
  check_elf "${file}" "${2:+$2/}${name}" "${kind:-executable}" "${fortify:-fortify}"
}

# Usage: open_package PACKAGE WORK; unpacks it into WORK and sets GPU_PACKAGE_ROOT.
open_package() {
  local format
  case "${1,,}" in
    *.deb) format=deb ;;
    *.tar.gz | *.tgz) format=tar ;;
    *.appimage) format=appimage ;;
    *) fail "$1: neither a .deb, a .tar.gz nor an .AppImage"; return 1 ;;
  esac
  [[ -f "$1" ]] || { fail "$1: no such package"; return 1; }
  gpu_package_open "${format}" "$1" "$2" || { fail "$1: cannot be unpacked"; return 1; }
}

for spec in "$@"; do
  if [[ ! "${spec}" =~ ^[^:]+(:(executable|library)?(:(fortify|no-fortify)?)?)?$ ]]; then
    printf 'verify-elf-hardening.sh: bad spec %s (FILE[:executable|library][:fortify|no-fortify])\n' "${spec}" >&2
    exit 2
  fi
done

if [[ ${#packages[@]} -eq 0 ]]; then
  for spec in "$@"; do check_spec "${spec}"; done
else
  work="$(mktemp -d)"
  trap 'rm -rf -- "${work}"' EXIT
  for package in "${packages[@]}"; do
    open_package "${package}" "$(mktemp -d -p "${work}")" || continue
    for spec in "$@"; do check_spec "${spec}" "${package##*/}" "${GPU_PACKAGE_ROOT}"; done
  done
fi

if [[ ${failures} -gt 0 ]]; then
  printf 'hardening: %d check(s) failed\n' "${failures}" >&2
  exit 1
fi
printf 'hardening: %d ELF file(s) passed\n' "${graded}"
