#!/usr/bin/env bash
# elf-closure.sh: every ELF in a bundle finds its libraries inside it; missing ones go to --lib-dir. See docs/linux-build-basics.md#the-elf-closure-walker
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../01-core/logging.sh
source "${SCRIPT_DIR}/../01-core/logging.sh"
# shellcheck source=elf-needed.sh
source "${SCRIPT_DIR}/elf-needed.sh"
# shellcheck source=glibc-sonames.sh
source "${SCRIPT_DIR}/glibc-sonames.sh"
# shellcheck source=check-ort-provenance.sh
source "${SCRIPT_DIR}/check-ort-provenance.sh"

usage() {
  cat <<'USAGE'
usage: elf-closure.sh --bundle DIR --lib-dir DIR [options]
  --search DIR               look here for a missing library, in the order given
  --from SONAME-GLOB=DIR     such a library comes from DIR or nowhere (the chain ORT, the compiler's libstdc++)
  --ldconfig                 then the ld.so cache
  --ldd                      a file's libraries are what ldd lists for it, transitively, found where the loader finds them
  --direct-only GLOB         inspect only direct NEEDED entries for matching bundle-relative files
  --reject-source-root DIR   fail rather than copy a library from this source tree
  --system SONAME-GLOB       the target provides it
  --exclude SONAME-GLOB      never bundled: the target's own copy is the one to load (libcamera)
  --no-default-system        drop the built-in glibc and GL dispatch list, for a bundle that carries its C runtime
  --glibc-system             of that list keep glibc alone, with or without --no-default-system
  --relocatable              a run path entry outside the bundle is dead on the target: dropped, or refused in an unpatched file
  --library-path DIR[:DIR...] bundle-relative directories every launcher hands the loader; a library there resolves
  --no-runpath               copy only; the caller sets the RUNPATHs or the loader's --library-path
  --protect GLOB             never patch such a file; its libraries are preloaded instead (preload.list)
  --allow-unresolved SONAME  a library that may stay missing
  --check                    copy and patch nothing; fail on what would be needed
  --copies FILE              write "<soname><TAB><source>" for each library copied in
USAGE
}

BUNDLE=""
LIB_DIR=""
CHECK_ONLY=false
USE_LDCONFIG=false
USE_LDD=false
RELOCATABLE=false
RUNPATH=true
DEFAULT_SYSTEM=true
GLIBC_SYSTEM=false
SEARCH=()
FROM=()
PROTECT=()
DIRECT_ONLY=()
REJECT_SOURCE_ROOTS=()
EXTRA_SYSTEM=()
LIBRARY_PATH=""
COPIES_FILE=""
declare -A ALLOWED_UNRESOLVED=()
while [ $# -gt 0 ]; do
  case "$1" in
    --bundle) BUNDLE="$(realpath -m "${2:?}")"; shift 2 ;;
    --lib-dir) LIB_DIR="$(realpath -m "${2:?}")"; shift 2 ;;
    --search) [ -d "${2:?}" ] && SEARCH+=("$(realpath "$2")"); shift 2 ;;
    --from) FROM+=("${2:?}"); shift 2 ;;
    --ldconfig) USE_LDCONFIG=true; shift ;;
    --ldd) USE_LDD=true; shift ;;
    --direct-only) DIRECT_ONLY+=("${2:?}"); shift 2 ;;
    --reject-source-root) [ -d "${2:?}" ] || err "no rejected source root: $2"; REJECT_SOURCE_ROOTS+=("$(realpath "$2")"); shift 2 ;;
    --allow-unresolved) ALLOWED_UNRESOLVED[${2:?}]=1; shift 2 ;;
    --protect) PROTECT+=("${2:?}"); shift 2 ;;
    --system | --exclude) EXTRA_SYSTEM+=("${2:?}"); shift 2 ;;
    --no-default-system) DEFAULT_SYSTEM=false; shift ;;
    --glibc-system) DEFAULT_SYSTEM=false; GLIBC_SYSTEM=true; shift ;;
    --relocatable) RELOCATABLE=true; shift ;;
    --library-path) LIBRARY_PATH="${2:?}"; shift 2 ;;
    --copies) COPIES_FILE="$(realpath -m "${2:?}")"; shift 2 ;;
    --no-runpath) RUNPATH=false; shift ;;
    --check) CHECK_ONLY=true; shift ;;
    -h | --help) usage; exit 0 ;;
    *) printf 'unknown argument: %s\n' "$1" >&2; exit 2 ;;
  esac
done
[ -d "${BUNDLE}" ] || err "no bundle at ${BUNDLE}"
[ -n "${LIB_DIR}" ] || err "--lib-dir is required"
ort_bundle_library_dirs LIBRARY_DIRS "${BUNDLE}" "${LIBRARY_PATH}" || err "the closure's --library-path must name directories inside ${BUNDLE}"
for rule in "${FROM[@]}"; do
  case "${rule}" in ?*=?*) ;; *) err "--from needs SONAME-GLOB=DIR: ${rule}" ;; esac
done
mkdir -p "${LIB_DIR}"
[ -z "${COPIES_FILE}" ] || : > "${COPIES_FILE}"

SYSTEM_SONAMES=()
# glibc and the GL dispatch libraries the host's driver plugs into; a clean host lacks GLib and X11, so they travel. See docs/linux-build-basics.md#the-default-system-list
if [ "${DEFAULT_SYSTEM}" = true ] || [ "${GLIBC_SYSTEM}" = true ]; then
  glibc_sonames SYSTEM_SONAMES || err "the names of glibc's libraries cannot be read"
fi
if [ "${DEFAULT_SYSTEM}" = true ]; then
  SYSTEM_SONAMES+=(
    'libGL.so.1' 'libEGL.so.1' 'libGLX.so.0' 'libOpenGL.so.0'
  )
fi
# --system and --exclude: what the package's own Depends bring (a distro's GStreamer), or what must stay the target's.
SYSTEM_SONAMES+=("${EXTRA_SYSTEM[@]}")

glob_match() {
  # shellcheck disable=SC2254  # the glob is the point: ld-linux*.so*
  case "$1" in $2) return 0 ;; esac
  return 1
}

is_system() {
  local pattern
  for pattern in "${SYSTEM_SONAMES[@]}"; do
    if glob_match "$1" "${pattern}"; then return 0; fi
  done
  return 1
}

is_elf() {
  if [ "$(head -c 4 -- "$1" 2>/dev/null)" = $'\x7fELF' ]; then return 0; fi
  return 1
}

in_bundle() {
  case "$(realpath -m "$1")/" in "${BUNDLE}"/*) return 0 ;; esac
  return 1
}

runpath_dirs() {
  local file="$1" origin raw dir
  origin="$(dirname "$(realpath "${file}")")"
  raw="$(readelf -d "${file}" 2>/dev/null | awk '/\((RUNPATH|RPATH)\)/ { gsub(/[][]/, "", $NF); print $NF }')"
  local -a dirs=()
  IFS=':' read -r -a dirs <<< "${raw}"
  for dir in "${dirs[@]}"; do
    dir="${dir//\$\{ORIGIN\}/${origin}}"
    printf '%s\n' "${dir//\$ORIGIN/${origin}}"
  done
}

resolvable() {
  local file="$1" soname="$2" dir origin
  # A NEEDED entry with a slash is a path; glibc expands $ORIGIN in it (python-build-standalone's libpython3.so).
  if [[ "${soname}" == */* ]]; then
    origin="$(dirname "$(realpath "${file}")")"
    soname="${soname//\$\{ORIGIN\}/${origin}}"
    soname="${soname//\$ORIGIN/${origin}}"
    [ -e "${soname}" ] || return 1
    [ "${RELOCATABLE}" = false ] || in_bundle "${soname}" || return 1
    return 0
  fi
  while IFS= read -r dir; do
    [ -n "${dir}" ] && [ -e "${dir}/${soname}" ] || continue
    if [ "${RELOCATABLE}" = false ] || in_bundle "${dir}"; then return 0; fi
  done < <(runpath_dirs "${file}")
  return 1
}

ldd_has_direct_dependency() {
  local soname="$1" origin="$2" rows="$3" name path expanded
  expanded="${soname//\$\{ORIGIN\}/${origin}}"
  expanded="${expanded//\$ORIGIN/${origin}}"
  while read -r name path; do
    [ -n "${name}" ] || continue
    [ "${name}" != "${soname}" ] || return 0
    if [[ "${soname}" == */* && "${path}" == /* ]] &&
      [ "$(realpath -m "${expanded}")" = "$(realpath -m "${path}")" ]; then return 0; fi
  done <<< "${rows}"
  return 1
}

validate_ldd_direct_dependencies() {
  local file="$1" direct="$2" rows="$3" soname origin
  origin="$(dirname "$(realpath "${file}")")"
  while IFS= read -r soname; do
    [ -n "${soname}" ] || continue
    if ! ldd_has_direct_dependency "${soname}" "${origin}" "${rows}"; then
      printf 'ERROR: ldd omitted direct dependency %s from %s\n' "${soname}" "${file}" >&2
      return 1
    fi
  done <<< "${direct}"
}

# Some glibc versions label the loader with the inspected object's path, hiding its SONAME from the closure walker.
normalize_ldd_loader_aliases() {
  local file="$1" direct="$2" rows="$3" name path loader
  while read -r name path; do
    [ -n "${name}" ] || continue
    loader="${path##*/}"
    if is_loader_self_alias "${file}" "${name}" "${path}" && [ -f "${path}" ] &&
      [[ $'\n'${direct}$'\n' == *$'\n'"${loader}"$'\n'* ]]; then
      printf '%s %s\n' "${loader}" "${path}"
    else
      printf '%s %s\n' "${name}" "${path}"
    fi
  done <<< "${rows}"
}

ldd_dependencies() {
  local file="$1" direct="$2" output rows status=0
  output="$(LC_ALL=C ldd "${file}" 2>&1)" || status=$?
  if [ "${status}" -ne 0 ]; then
    if [ -z "${direct}" ] && [[ "${output}" == *'not a dynamic executable'* || "${output}" == *'statically linked'* ]]; then
      return 0
    fi
    printf 'ERROR: ldd failed for %s (exit %s): %s\n' "${file}" "${status}" "${output}" >&2
    return 1
  fi
  rows="$(printf '%s\n' "${output}" | awk '
    $2 == "=>" && $3 ~ /^\// { print $1, $3; next }
    $2 == "=>" && $3 == "not" { print $1, "?"; next }
    $1 ~ /^\// { m = $1; sub(/.*\//, "", m); print m, $1 }')"
  rows="$(normalize_ldd_loader_aliases "${file}" "${direct}" "${rows}")"
  validate_ldd_direct_dependencies "${file}" "${direct}" "${rows}" || return 1
  [ -z "${rows}" ] || printf '%s\n' "${rows}"
}

# deps <file>: "<soname> <path>" per library the file loads; the path is "-" for a NEEDED entry, "?" when ldd found none.
deps() {
  local file="$1" direct="$2" rel="${1#"${BUNDLE}"/}" glob
  for glob in "${DIRECT_ONLY[@]}"; do
    if glob_match "${rel}" "${glob}"; then
      [ -z "${direct}" ] || printf '%s\n' "${direct}" | awk '{ print $1, "-" }'
      return 0
    fi
  done
  if [ "${USE_LDD}" = false ]; then
    [ -z "${direct}" ] || printf '%s\n' "${direct}" | awk '{ print $1, "-" }'
    return 0
  fi
  ldd_dependencies "${file}" "${direct}"
}

# find_source <soname> <ldd path>: the library to copy, from --from, --search, --ldconfig, then where ldd found it.
find_source() {
  local soname="$1" rule dir path=""
  for rule in "${FROM[@]}"; do
    glob_match "${soname}" "${rule%%=*}" || continue
    [ -e "${rule#*=}/${soname}" ] || return 1
    printf '%s' "${rule#*=}/${soname}"
    return 0
  done
  for dir in "${SEARCH[@]}"; do
    if [ -e "${dir}/${soname}" ]; then printf '%s' "${dir}/${soname}"; return 0; fi
  done
  if [ "${USE_LDCONFIG}" = true ]; then
    path="$(ldconfig -p 2>/dev/null | awk -v n="${soname}" '$1 == n { print $NF; exit }' || true)"
  fi
  case "${path}:$2" in :/*) path="$2" ;; esac
  [ -n "${path}" ] && [ -e "${path}" ] || return 1
  printf '%s' "${path}"
}

# A protected file (the chain ORT, which G6 grades byte for byte) is never patched: its libraries are preloaded instead.
is_protected() {
  local rel="${1#"${BUNDLE}"/}" glob
  for glob in "${PROTECT[@]}"; do
    if glob_match "${rel}" "${glob}"; then return 0; fi
  done
  return 1
}

declare -A PRELOAD=()

# The lib dir is not on a protected file's RUNPATH; sitecustomize.py loads the library first, and the soname then matches.
link_to_lib_dir() {
  local file="$1" soname="$2"
  if is_protected "${file}"; then PRELOAD[${soname}]=1; return 0; fi
  add_origin_runpath "${file}"
}

add_origin_runpath() {
  local file="$1" rel token
  rel="$(realpath --relative-to="$(dirname "$(realpath "${file}")")" "${LIB_DIR}")"
  token='$ORIGIN'
  [ "${rel}" = "." ] || token="\$ORIGIN/${rel}"
  local raw
  raw="$(readelf -d "${file}" 2>/dev/null | awk '/\((RUNPATH|RPATH)\)/ { gsub(/[][]/, "", $NF); print $NF }')"
  # Whole entries: a substring test reads $ORIGIN/.. as $ORIGIN, and the needed entry never lands (2026-10-17).
  case ":${raw}:" in *":${token}:"*) return 0 ;; esac
  chmod u+w "${file}"
  patchelf --add-rpath "${token}" "${file}"
}

unresolved=()
copied=()

# run_path_tag <file>: "RPATH <entries>" or "RUNPATH <entries>"; nothing when the file has neither.
run_path_tag() {
  readelf -d "$1" 2>/dev/null | awk '/\((RUNPATH|RPATH)\)/ { t = $2; gsub(/[()]/, "", t); v = $NF; gsub(/[][]/, "", v); print t, v; exit }'
}

set_run_path() {
  local file="$1" tag="$2" keep="$3"
  chmod u+w "${file}"
  if [ -z "${keep}" ]; then patchelf --remove-rpath "${file}"; return; fi
  if [ "${tag}" = RPATH ]; then patchelf --force-rpath --set-rpath "${keep}" "${file}"; return; fi
  patchelf --set-rpath "${keep}" "${file}"
}

# --relocatable: only $ORIGIN inside the bundle survives a move, and a build host's DT_RPATH outranks the launcher's path. See docs/linux-build-basics.md#dead-run-path-entries
drop_dead_run_path() {
  local file="$1" rel="${1#"${BUNDLE}"/}" tag raw entry origin expanded keep="" dead=""
  read -r tag raw < <(run_path_tag "${file}") || return 0
  origin="$(dirname "$(realpath "${file}")")"
  while IFS= read -r entry; do
    [ -n "${entry}" ] || continue
    expanded="${entry//\$\{ORIGIN\}/${origin}}"
    expanded="${expanded//\$ORIGIN/${origin}}"
    if [ "${expanded}" != "${entry}" ] && in_bundle "${expanded}"; then keep="${keep:+${keep}:}${entry}"; continue; fi
    dead="${dead:+${dead} }${entry}"
  done < <(tr ':' '\n' <<< "${raw}")
  [ -n "${dead}" ] || return 0
  if is_protected "${file}"; then
    unresolved+=("${rel}: protected, and its DT_${tag} names ${dead} outside the bundle")
    return 0
  fi
  if [ "${RUNPATH}" = false ]; then
    # Such a file keeps its bytes; a dead DT_RUNPATH comes after the launcher's path, a dead DT_RPATH does not.
    if [ "${tag}" = RPATH ]; then unresolved+=("${rel}: unpatched, and its DT_RPATH names ${dead} outside the bundle"); fi
    return 0
  fi
  if [ "${CHECK_ONLY}" = true ]; then unresolved+=("${rel}: ${tag} entry outside the bundle: ${dead}"); return 0; fi
  set_run_path "${file}" "${tag}" "${keep}"
  info "  dropped ${tag} ${dead} from ${rel}"
}

# already_in_lib_dir <file> <soname>: the library is there; the file still has to reach it.
already_in_lib_dir() {
  local file="$1" soname="$2" rel="${1#"${BUNDLE}"/}"
  [ "${RUNPATH}" = true ] || return 0
  if is_protected "${file}"; then
    if [ "${CHECK_ONLY}" != true ]; then PRELOAD[${soname}]=1; return 0; fi
    grep -qxF -- "${soname}" "${LIB_DIR}/preload.list" 2>/dev/null ||
      unresolved+=("${rel}: ${soname} (protected, and not in preload.list)")
    return 0
  fi
  if [ "${CHECK_ONLY}" = true ]; then
    unresolved+=("${rel}: ${soname} (in the lib dir, but not on its RUNPATH)")
    return 0
  fi
  add_origin_runpath "${file}"
}

# ld.so searches the launcher's library path before any RUNPATH; a link out of the bundle is dead on the target.
on_library_path() {
  local dir
  for dir in "${LIBRARY_DIRS[@]}"; do
    if [ -e "${BUNDLE}${dir%/}/$1" ] && in_bundle "${BUNDLE}${dir%/}/$1"; then return 0; fi
  done
  return 1
}

is_loader_self_alias() {
  if [[ "$2" == /* ]] && [[ "${3##*/}" == ld-linux*.so* ]] && [ "$(realpath -m "$2")" = "$(realpath -m "$1")" ]; then
    return 0
  fi
  return 1
}

# A pathname NEEDED cannot be redirected by a RUNPATH; copying its basename would leave it pointing at the image.
record_pathname_dependency() {
  local file="$1" soname="$2" resolved="$3"
  if [ "${resolved}" != - ] && [ "${resolved}" != '?' ] && in_bundle "${resolved}"; then return 0; fi
  if [ "${resolved}" = - ] && resolvable "${file}" "${soname}"; then return 0; fi
  unresolved+=("${file#"${BUNDLE}"/}: non-relocatable dependency ${soname}")
  return 0
}

# An already resolved dependency needs no copy; a non-relocatable path is recorded here too.
handle_existing_dependency() {
  local file="$1" soname="$2"
  if is_system "${soname}"; then return 0; fi
  # ldd can label the loader with the inspected library's own absolute path; it is not a dependency on itself.
  if is_loader_self_alias "$@"; then return 0; fi
  if [[ "${soname}" != */* ]] && on_library_path "${soname}"; then return 0; fi
  if [[ "${soname}" == */* ]] && [ "${RELOCATABLE}" = true ]; then
    record_pathname_dependency "${file}" "${soname}" "$3"
    return 0
  fi
  case "$3" in
    -) if resolvable "${file}" "${soname}"; then return 0; fi ;;
    /*) if in_bundle "$3"; then return 0; fi ;;
  esac
  return 1
}

source_is_allowed() {
  local file="$1" soname="$2" found="$3" reject_root
  for reject_root in "${REJECT_SOURCE_ROOTS[@]}"; do
    case "$(realpath "${found}")/" in
      "${reject_root}"/*) unresolved+=("${file#"${BUNDLE}"/}: ${soname} from host runtime ${reject_root}"); return 1 ;;
    esac
  done
  return 0
}

# close_needed <file> <soname> <ldd path>: one library is the system's, inside the bundle, copied in, or unresolved.
close_needed() {
  local file="$1" soname="$2" found
  if handle_existing_dependency "$@"; then return 0; fi
  if [ -e "${LIB_DIR}/${soname}" ]; then
    already_in_lib_dir "${file}" "${soname}"
    return 0
  fi
  found="$(find_source "${soname}" "$3")" || found=""
  if [ -z "${found}" ] || [ "${CHECK_ONLY}" = true ]; then
    if [ -n "${ALLOWED_UNRESOLVED[${soname}]:-}" ]; then
      warn "  allowed unresolved: ${file#"${BUNDLE}"/} needs ${soname}"
      return 0
    fi
    unresolved+=("${file#"${BUNDLE}"/}: ${soname}")
    return 0
  fi
  if ! source_is_allowed "${file}" "${soname}" "${found}"; then return 0; fi
  cp -L -- "${found}" "${LIB_DIR}/${soname}"
  chmod 0644 "${LIB_DIR}/${soname}"
  copied+=("${soname} <- ${found}")
  [ -z "${COPIES_FILE}" ] || printf '%s\t%s\n' "${soname}" "${found}" >> "${COPIES_FILE}"
  queue+=("${LIB_DIR}/${soname}")
  if [ "${RUNPATH}" = true ]; then link_to_lib_dir "${file}" "${soname}"; fi
}

mapfile -t queue < <(find "${BUNDLE}" -type f \( -name '*.so' -o -name '*.so.*' -o -perm -u+x \) -print)
declare -A seen=()
while [ "${#queue[@]}" -gt 0 ]; do
  file="${queue[0]}"
  queue=("${queue[@]:1}")
  [ -z "${seen[${file}]:-}" ] || continue
  seen[${file}]=1
  is_elf "${file}" || continue
  if [ "${RELOCATABLE}" = true ]; then drop_dead_run_path "${file}"; fi
  direct="$(elf_dynamic_needed "${file}")" || exit 1
  if [ "${RELOCATABLE}" = true ] && [ "${USE_LDD}" = true ]; then
    while read -r soname; do
      [[ "${soname}" == */* ]] || continue
      resolvable "${file}" "${soname}" || unresolved+=("${file#"${BUNDLE}"/}: non-relocatable dependency ${soname}")
    done <<< "${direct}"
  fi
  dependency_rows="$(deps "${file}" "${direct}")" || exit 1
  while read -r soname path; do
    [ -n "${soname}" ] || continue
    close_needed "${file}" "${soname}" "${path}"
  done <<< "${dependency_rows}"
done

if [ "${CHECK_ONLY}" != true ] && [ "${#PRELOAD[@]}" -gt 0 ]; then
  printf '%s\n' "${!PRELOAD[@]}" | sort > "${LIB_DIR}/preload.list"
  info "  preload.list: $(tr '\n' ' ' < "${LIB_DIR}/preload.list")"
fi
for line in "${copied[@]}"; do info "  copied ${line}"; done
if [ "${#unresolved[@]}" -gt 0 ]; then
  printf 'ERROR: %d library reference(s) resolve neither inside the bundle nor to the system allowlist:\n' "${#unresolved[@]}" >&2
  printf '  %s\n' "${unresolved[@]}" >&2
  exit 1
fi
info "ELF closure: every NEEDED resolves inside ${BUNDLE} or to the system allowlist (${#copied[@]} copied)"
