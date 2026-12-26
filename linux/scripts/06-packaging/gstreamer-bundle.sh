#!/usr/bin/env bash
# The image's own GStreamer into a package: plugins, scanner, NSS modules, launcher lines, and proof that its elements load from there alone; see docs/linux-package-launchers.md#gstreamer-in-a-bundle
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../01-core/logging.sh
source "${SCRIPT_DIR}/../01-core/logging.sh"

usage() {
  printf 'usage: %s copy --dest DIR [--plugin NAME]... [--optional NAME]... [--plugin-dir DIR]...\n' "$0"
  printf '       %s check --plugins DIR [--lib-dir DIR] ELEMENT...\n' "$0"
  printf '       %s scanner --dest DIR [--scanner-dir DIR] [--loader FILE]\n' "$0"
  printf '       %s nss --plugins DIR --dest DIR\n' "$0"
  printf '       %s env --root NAME --plugins DIR {--app ID | --registry FILE} [--scanner FILE]\n' "$0"
}

# copy: libgst<NAME>.so from the image's plugin directories, symlinks resolved; a missing required one fails.
gst_copy() {
  local dest="" name dir file found
  local -a required=() optional=() dirs=()
  while [ $# -gt 0 ]; do
    case "$1" in
      --dest) dest="${2:?}"; shift 2 ;;
      --plugin) required+=("${2:?}"); shift 2 ;;
      --optional) optional+=("${2:?}"); shift 2 ;;
      --plugin-dir) dirs+=("${2:?}"); shift 2 ;;
      *) usage >&2; return 2 ;;
    esac
  done
  [ -n "${dest}" ] || { usage >&2; return 2; }
  if [ "${#dirs[@]}" -eq 0 ]; then
    dirs+=("$(pkg-config --variable=pluginsdir gstreamer-1.0)")
    dirs+=("${LIBCAMERA_PREFIX:-/opt/libcamera}/lib/gstreamer-1.0")
  fi
  mkdir -p "${dest}"
  for name in "${required[@]}" "${optional[@]}"; do
    found=""
    for dir in "${dirs[@]}"; do
      file="${dir}/libgst${name}.so"
      [ -f "${file}" ] && { found="${file}"; break; }
    done
    if [ -z "${found}" ]; then
      case " ${optional[*]} " in
        *" ${name} "*) info "  optional GStreamer plugin ${name}: not in this image" ;;
        *) err "GStreamer plugin ${name} is in none of: ${dirs[*]}" ;;
      esac
      continue
    fi
    cp -L "${found}" "${dest}/libgst${name}.so"
    info "  GStreamer plugin ${name} <- ${found}"
  done
  return 0
}

# check: each element through the image's gst-inspect, under the environment a package gives GStreamer.
gst_check() {
  local plugins="" libdir="" element out file failures=0 work
  local inspect="${GST_INSPECT:-gst-inspect-1.0}"
  while [ $# -gt 0 ]; do
    case "$1" in
      --plugins) plugins="${2:?}"; shift 2 ;;
      --lib-dir) libdir="${2:?}"; shift 2 ;;
      --) shift; break ;;
      -*) usage >&2; return 2 ;;
      *) break ;;
    esac
  done
  [ -d "${plugins}" ] || err "no plugin directory at ${plugins:-<unset>}"
  [ $# -gt 0 ] || err "check names no element"
  command -v "${inspect}" >/dev/null 2>&1 || err "no ${inspect} to ask"
  work="$(mktemp -d)"
  for element in "$@"; do
    out="$(env -u GST_PLUGIN_PATH_1_0 -u GST_PLUGIN_SCANNER_1_0 -u GST_REGISTRY_1_0 GST_PLUGIN_PATH="${plugins}" GST_PLUGIN_SYSTEM_PATH= \
      GST_PLUGIN_SYSTEM_PATH_1_0= GST_REGISTRY="${work}/registry.bin" GST_REGISTRY_FORK=no \
      LD_LIBRARY_PATH="${libdir:-${plugins}/..}" "${inspect}" "${element}" 2>&1)" || {
      printf 'FAIL %s: no bundled plugin provides it\n' "${element}"
      failures=$((failures + 1))
      continue
    }
    file="$(awk '$1 == "Filename" { print $2; exit }' <<<"${out}")"
    case "${file}" in
      "${plugins}"/*) printf 'ok   %s (%s)\n' "${element}" "${file#"${plugins}"/}" ;;
      *) printf 'FAIL %s: loaded from %s, outside the package\n' "${element}" "${file:-<no Filename>}"
        failures=$((failures + 1)) ;;
    esac
  done
  rm -rf "${work}"
  [ "${failures}" -eq 0 ] || err "${failures} element(s) would be missing on a host without the image"
  info "  $# GStreamer element(s) load from ${plugins} alone"
  return 0
}

# _launcher_path <option> <value>: the value becomes launcher code, so only characters that a shell takes literally pass.
_launcher_path() {
  [[ "$2" =~ ^[A-Za-z0-9_+-][A-Za-z0-9_./+-]*$ ]] || err "$1 needs a relative path without spaces or shell characters, not '$2'"
}

# _options "<required>..." "<optional>..." <argument>...: puts the value of each option into the caller's variable of the same name.
_options() {
  local must="$1" known=" $1 $2 " name
  shift 2
  while [ $# -gt 0 ]; do
    case "${known}" in *" $1 "*) ;; *) usage >&2; return 2 ;; esac
    name="${1#--}"
    printf -v "${name//-/_}" '%s' "${2:?}"
    shift 2
  done
  for name in ${must}; do
    name="${name#--}"
    [ -n "${!name}" ] || { usage >&2; return 2; }
  done
}

# scanner: the image's gst-plugin-scanner; --loader, relative to DIR's parent, adds a wrapper for a bundle whose glibc lies beside its loader.
gst_scanner() {
  local dest="" scanner_dir="" loader=""
  _options "--dest" "--scanner-dir --loader" "$@"
  dest="$(realpath -m -- "${dest}")"
  [ -z "${loader}" ] || { _launcher_path --loader "${loader}"; _launcher_path "--dest with --loader" "${dest##*/}"; }
  [ -n "${scanner_dir}" ] || scanner_dir="$(pkg-config --variable=pluginscannerdir gstreamer-1.0)"
  [ -f "${scanner_dir}/gst-plugin-scanner" ] || err "gst-plugin-scanner is not in '${scanner_dir}'"
  mkdir -p "${dest}"
  cp -L "${scanner_dir}/gst-plugin-scanner" "${dest}/gst-plugin-scanner"
  chmod 0755 "${dest}/gst-plugin-scanner"
  info "  gst-plugin-scanner <- ${scanner_dir}"
  [ -n "${loader}" ] || return 0
  cat > "${dest}/gst-plugin-scanner-wrapper" <<WRAPPER
#!/bin/sh
here="\$(cd -- "\$(dirname -- "\$0")/.." && pwd)"
exec "\$here/${loader}" --library-path "\$here/$(dirname -- "${loader}")" "\$here/${dest##*/}/gst-plugin-scanner" "\$@"
WRAPPER
  chmod 0755 "${dest}/gst-plugin-scanner-wrapper"
}

# nss: the modules that NSS opens at run time, from beside the libnss3 that a bundled plugin links; no ELF names them, so no closure copies them.
gst_nss() {
  local plugins="" dest="" file needed nss="" module
  _options "--plugins --dest" "" "$@"
  [ -d "${plugins}" ] || err "no plugin directory at ${plugins}"
  for file in "${plugins}"/*.so; do
    needed="$(ldd "${file}")" || err "ldd cannot read ${file}"
    nss="$(awk '$1 == "libnss3.so" { print $3; exit }' <<<"${needed}")"
    [ -z "${nss}" ] || break
  done
  if [ -z "${nss}" ]; then
    info "  no plugin in ${plugins} links NSS"
    return 0
  fi
  [ -f "${nss}" ] || err "${file##*/} links libnss3.so, which this image does not have"
  mkdir -p "${dest}"
  for module in libsoftokn3.so libfreeblpriv3.so libfreebl3.so; do
    [ -f "$(dirname -- "${nss}")/${module}" ] || err "NSS module ${module} is not beside ${nss}"
    cp -L "$(dirname -- "${nss}")/${module}" "${dest}/${module}"
  done
  info "  NSS modules for ${file##*/} <- $(dirname -- "${nss}")"
}

# env: the lines of a sh launcher whose variable NAME holds the package's root; --app gives each installed copy its registry, --registry one file that yields to the caller's GST_REGISTRY.
gst_env() {
  local root="" plugins="" app="" registry="" scanner="" scan=GST_REGISTRY_FORK=no
  local host="GST_PLUGIN_PATH_1_0 GST_PLUGIN_SCANNER_1_0 GST_REGISTRY_1_0"
  _options "--root --plugins" "--app --registry --scanner" "$@"
  if [ -z "${app}${registry}" ] || { [ -n "${app}" ] && [ -n "${registry}" ]; }; then usage >&2; return 2; fi
  [[ "${root}" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || err "--root needs the name of a shell variable, not '${root}'"
  _launcher_path --plugins "${plugins}"
  _launcher_path "--app or --registry" "${app}${registry}"
  # A scan in this process can register webrtcsink before its encoders, so the fork stays on where the scanner travels.
  if [ -n "${scanner}" ]; then
    _launcher_path --scanner "${scanner}"
    scan="GST_PLUGIN_SCANNER=\"\$${root}/${scanner}\""
    host+=" GST_REGISTRY_FORK"
  fi
  # GStreamer reads a _1_0 name before the plain one, so a host's value would win over the lines below.
  printf 'unset %s\n' "${host}"
  printf 'export GST_PLUGIN_PATH="$%s/%s" GST_PLUGIN_SYSTEM_PATH= GST_PLUGIN_SYSTEM_PATH_1_0= %s\n' "${root}" "${plugins}" "${scan}"
  if [ -n "${registry}" ]; then
    printf 'export GST_REGISTRY="${GST_REGISTRY:-${XDG_CACHE_HOME:-${HOME:-/tmp}/.cache}/%s}"\n' "${registry}"
  else
    printf "copy=\$(printf %%s \"\$%s\" | cksum | cut -d' ' -f1)\n" "${root}"
    printf 'export GST_REGISTRY="${XDG_CACHE_HOME:-${HOME:-/tmp}/.cache}/%s/gstreamer-$copy.bin"\n' "${app}"
  fi
}

subcommand="${1:-}"
[ $# -eq 0 ] || shift
case "${subcommand}" in
  copy) gst_copy "$@" ;;
  check) gst_check "$@" ;;
  scanner) gst_scanner "$@" ;;
  nss) gst_nss "$@" ;;
  env) gst_env "$@" ;;
  --help) usage >&2 ;;
  *) usage >&2; exit 2 ;;
esac
