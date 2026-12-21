#!/usr/bin/env bash
# pack.sh pack|unpack <cache directory>: swaps its files for one stream and back; a failure costs the saving or the cache, never the job.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
mode="$1"
dir="$2"
tools="${RUNNER_TOOL_CACHE:-/nonexistent}"
# C:/ paths, which Git Bash and a Windows Python both read.
if command -v cygpath > /dev/null; then
  here="$(cygpath -m "${here}")"
  dir="$(cygpath -m "${dir}")"
  tools="$(cygpath -m "${tools}")"
fi
name=compiler-cache.tar.zst

# A Python whose standard library has zstd (3.14 or later); the Windows runner has it only in its tool cache.
find_python() {
  local python
  for python in "${PACK_PYTHON:-python3}" python "${tools}"/Python/3.1[4-9].*/x64/python.exe; do
    if "${python}" -c 'import compression.zstd' > /dev/null 2>&1; then echo "${python}"; return 0; fi
  done
  return 1
}
kilobytes() { du -sk "$1" | cut -f1; }

pack() {
  local python before after
  if [[ ! -d "${dir}" ]] || [[ -z "$(ls -A "${dir}")" ]]; then return 0; fi
  if ! python="$(find_python)"; then echo "::notice::no Python 3.14 here; saving the compiler cache unpacked"; return 0; fi
  if ! "${python}" "${here}/pack.py" pack "${dir}" "${dir}.${name}"; then
    echo "::warning::could not pack the compiler cache; saving it unpacked"
    rm -f -- "${dir}.${name}"
    return 0
  fi
  before="$(kilobytes "${dir}")"
  after="$(kilobytes "${dir}.${name}")"
  # Each restore pays for the unpacking, so a small saving is not worth it (C++20 module files shrink by 7 %).
  if (( after * 100 > before * 80 )); then
    echo "packed ${before} KB into ${after} KB, too little to pay for the unpacking; saving it unpacked"
    rm -f -- "${dir}.${name}"
    return 0
  fi
  echo "packed ${before} KB into ${after} KB"
  mv -- "${dir}" "${dir}.unpacked"
  mkdir -- "${dir}"
  mv -- "${dir}.${name}" "${dir}/${name}"
}

unpack() {
  local python
  if [[ ! -f "${dir}/${name}" ]]; then return 0; fi
  mv -- "${dir}/${name}" "${dir}.${name}"
  if ! python="$(find_python)"; then
    echo "::warning::the compiler cache is packed and there is no Python 3.14 here; starting without a cache"
  elif ! "${python}" "${here}/pack.py" unpack "${dir}.${name}" "${dir}"; then
    echo "::warning::could not unpack the compiler cache; starting without a cache"
    rm -rf -- "${dir}"
    mkdir -- "${dir}"
  fi
  rm -f -- "${dir}.${name}"
}

case "${mode}" in
  pack) pack ;;
  unpack) unpack ;;
  *) echo "::error::usage: pack.sh pack|unpack <cache directory>"; exit 2 ;;
esac
