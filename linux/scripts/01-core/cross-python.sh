# Python cross-compilation helpers, sourced by cross-env.sh.

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  echo "This script is meant to be sourced, not executed" >&2
  exit 1
fi

[ -z "${_CROSS_PYTHON_LOADED:-}" ] || return 0
source "$(dirname "${BASH_SOURCE[0]}")/platform.sh" || exit $?
declare -F host_python_path >/dev/null || { echo "Error: platform.sh lacks host_python_path" >&2; exit 1; }
_CROSS_PYTHON_LOADED=1

host_python_bin() {
  host_python_path derived
}

host_python_major_minor() {
  local python_bin

  if [ -n "${PYTHON_MAJOR_MINOR:-}" ]; then
    printf '%s' "${PYTHON_MAJOR_MINOR}"
    return 0
  fi

  python_bin="$(host_python_bin)" || return 1
  "${python_bin}" -c 'import sys; print(f"{sys.version_info.major}.{sys.version_info.minor}")'
}

cross_target_python_stage_root() {
  local target_arch=""

  target_arch="$(cross_require_single_target_arch "$(default_target_arch "${1:-}")" "target Python staging")" || return 1
  printf '%s' "${PYTHON_CROSS_STAGE_ROOT:-/opt/python-cross}/${target_arch}"
}

cross_target_python_active_stage_root() {
  local requested_arch
  requested_arch="$(default_target_arch "${1:-}")"
  local active_root="${PYTHON_CROSS_ACTIVE_ROOT:-/opt/python-target}"
  local stage_root=""

  if [ -d "${active_root}/usr/local" ]; then
    printf '%s' "${active_root}"
    return 0
  fi

  stage_root="$(cross_target_python_stage_root "${requested_arch}" 2>/dev/null || true)"
  if [ -n "${stage_root}" ] && [ -d "${stage_root}/usr/local" ]; then
    printf '%s' "${stage_root}"
    return 0
  fi

  return 1
}

cross_target_python_root() {
  local active_root=""

  active_root="$(cross_target_python_active_stage_root "$@" 2>/dev/null || true)"
  if [ -n "${active_root}" ] && [ -d "${active_root}/usr/local" ]; then
    printf '%s' "${active_root}/usr/local"
    return 0
  fi

  return 1
}

# <triplet> <root>: the dir under <root>/lib holding _sysconfigdata__linux_<triplet>.py, or rc 1.
cross_target_sysconfigdata_dir() {
  local triplet="${1:-}" root="${2:-}" dir=""
  [ -n "${triplet}" ] && [ -n "${root}" ] && [ -d "${root}/lib" ] || return 1
  # -maxdepth 4: a staged interpreter keeps it in lib/python3.X/ or its lib-dynload/.
  dir="$(find "${root}/lib" -maxdepth 4 -name "_sysconfigdata__linux_${triplet}.py" -printf '%h\n' -quit 2>/dev/null || true)"
  [ -n "${dir}" ] || return 1
  printf '%s' "${dir}"
}

# <target arch> <root>: an export that gives a cross wheel build the target's sysconfig, copied or synthesised into <root>/sysconfigdata-<triplet>.
cross_target_sysconfig_export() {
  local target_arch="${1:-}" root="${2:-}" target_triplet="" machine="" name="" stage_root="" dir="" sysdir=""
  [ -n "${target_arch}" ] || return 0
  target_triplet="$(cross_target_triplet_for_arch "${target_arch}" 2>/dev/null || true)"
  [ -n "${target_triplet}" ] || return 0
  machine="${target_triplet%%-*}"
  name="_sysconfigdata__linux_${target_triplet}"

  stage_root="$(cross_target_python_root "${target_arch}" 2>/dev/null || true)"
  dir="$(cross_target_sysconfigdata_dir "${target_triplet}" "${stage_root}" || true)"

  # A dir of its own: the target stdlib beside the module must not shadow the pinned interpreter's.
  sysdir="${root}/sysconfigdata-${target_triplet}"
  mkdir -p "${sysdir}" || return 1
  if [ -n "${dir}" ]; then
    cp -f "${dir}/${name}.py" "${sysdir}/" || return 1
  else
    "${BUILD_PYTHON:-${MEDIA_HOST_PYTHON:-python3}}" - "${sysdir}/${name}.py" "${target_triplet}" <<'PY' || return 1
import pprint
import sys
import sysconfig

out, triplet = sys.argv[1], sys.argv[2]
mm = "".join(str(part) for part in sys.version_info[:2])
data = dict(sysconfig.get_config_vars())
data["SOABI"] = f"cpython-{mm}-{triplet}"
data["EXT_SUFFIX"] = "." + data["SOABI"] + ".so"
data["MULTIARCH"] = triplet
with open(out, "w") as fh:
    fh.write("build_time_vars = ")
    fh.write(pprint.pformat(data, width=1000))
    fh.write("\n")
PY
  fi

  printf 'export _PYTHON_SYSCONFIGDATA_NAME=%q; export _PYTHON_HOST_PLATFORM=%q; export PYTHONPATH=%q${PYTHONPATH:+:${PYTHONPATH}}' \
    "${name}" "linux_${machine}" "${sysdir}"
}

cross_target_python_major_minor() {
  if [ -n "${TARGET_PYTHON_MAJOR_MINOR:-}" ]; then
    printf '%s' "${TARGET_PYTHON_MAJOR_MINOR}"
    return 0
  fi

  host_python_major_minor
}

# _resolve_first_path <-d|-f> <path>...: prints the first that passes the test; host:<path> counts only outside cross builds.
_resolve_first_path() {
  local test_flag="${1:--d}"
  shift
  local candidate
  for candidate in "$@"; do
    case "${candidate}" in
      host:*) cross_build_is_active && continue; candidate="${candidate#host:}" ;;
    esac
    [ -n "${candidate}" ] || continue
    # The linter cannot parse a dynamic test operator; it is valid at runtime.
    # shellcheck disable=SC1072,SC1073
    [ "${test_flag}" "${candidate}" ] && { printf '%s' "${candidate}"; return 0; }
  done
  return 1
}

# A cross build's libpython must be the target's ELF machine; the build host's x86-64 copy cannot link riscv64.
_cross_target_python_lib_matches() {
  local want got
  cross_build_is_active || return 0
  want="$(arch_elf_machine_grep_for "$(cross_target_arch)")" || return 1
  got="$(readelf -h "$1" 2>/dev/null | sed -n 's/^[[:space:]]*Machine:[[:space:]]*//p')"
  if [ -n "${got}" ] && [ "${got}" = "${want}" ]; then return 0; fi
  return 1
}

cross_target_python_include_dir() {
  local python_mm python_root
  python_mm="$(cross_target_python_major_minor)" || return 1
  python_root="$(cross_target_python_root "$@" 2>/dev/null || true)"
  _resolve_first_path -d \
    "${python_root:+${python_root}/include/python${python_mm}}" \
    "host:/usr/local/include/python${python_mm}" \
    "host:/usr/include/python${python_mm}"
}

# The caller owns these locals so nested path probes cannot overwrite its parent scope.
_cross_target_python_build_context() {
  python_mm="$(cross_target_python_major_minor)" || return 1
  triplet="$(cross_target_triplet 2>/dev/null || true)"
  python_root="$(cross_target_python_root "$@" 2>/dev/null || true)"
}

cross_target_python_arch_include_dir() {
  local python_mm triplet python_root
  _cross_target_python_build_context "$@" || return 1
  _resolve_first_path -d \
    "${python_root:+${python_root}/include/${triplet}/python${python_mm}}" \
    "${python_root:+${python_root}/include/python${python_mm}}" \
    "host:/usr/local/include/${triplet}/python${python_mm}" \
    "/usr/include/${triplet}/python${python_mm}" \
    "host:/usr/local/include/python${python_mm}" \
    "host:/usr/include/python${python_mm}"
}

_cross_target_python_lib_subdir() {
  local suffix="$1"
  shift
  local triplet python_root
  python_root="$(cross_target_python_root "$@" 2>/dev/null || true)"
  triplet="$(cross_target_triplet 2>/dev/null || true)"
  _resolve_first_path -d \
    "${python_root:+${python_root}/lib${suffix}}" \
    "host:/usr/local/lib${suffix}" \
    "/usr/lib/${triplet}${suffix}" \
    "host:/usr/lib${suffix}"
}

cross_target_python_libdir() { _cross_target_python_lib_subdir '' "$@"; }

cross_target_python_library() {
  local python_mm triplet python_root candidate
  _cross_target_python_build_context "$@" || return 1
  for candidate in \
    "${python_root:+${python_root}/lib/libpython${python_mm}.so}" \
    "${python_root:+${python_root}/lib/libpython${python_mm}.so.1.0}" \
    "/usr/local/lib/libpython${python_mm}.so" \
    "/usr/local/lib/libpython${python_mm}.so.1.0" \
    "/usr/lib/${triplet}/libpython${python_mm}.so" \
    "/usr/lib/${triplet}/libpython${python_mm}.so.1.0" \
    "/usr/lib/libpython${python_mm}.so" \
    "/usr/lib/libpython${python_mm}.so.1.0"; do
    _cross_target_python_lib_candidate_ok "${candidate}" || continue
    printf '%s' "${candidate}"
    return 0
  done
  return 1
}

# A candidate is a file with the target's ELF machine: the build host's libpython cannot link the target.
_cross_target_python_lib_candidate_ok() {
  [ -n "$1" ] && [ -f "$1" ] || return 1
  _cross_target_python_lib_matches "$1"
}

cross_target_python_pkgconfig_dir() { _cross_target_python_lib_subdir /pkgconfig "$@"; }

# pkg-config searches PKG_CONFIG_PATH before the cross file's pkg_config_libdir; see docs/linux-cross-failures.md.
cross_prepend_target_python_pkg_config_path() {
  local python_dir
  python_dir="$(cross_target_python_pkgconfig_dir)" || return 1
  case ":${PKG_CONFIG_PATH:-}:" in
    ":${python_dir}:"*) ;;
    *) PKG_CONFIG_PATH="${python_dir}${PKG_CONFIG_PATH:+:${PKG_CONFIG_PATH}}" ;;
  esac
  export PKG_CONFIG_PATH
}

_cross_target_python_pc_path() {
  local suffix="$1" python_mm pkgconfig_dir
  python_mm="$(cross_target_python_major_minor)" || return 1
  pkgconfig_dir="$(cross_target_python_pkgconfig_dir)" || return 1
  printf '%s' "${pkgconfig_dir}/python-${python_mm}${suffix}.pc"
}

cross_target_python_pc() { _cross_target_python_pc_path ''; }
cross_target_python_embed_pc() { _cross_target_python_pc_path -embed; }

cross_target_python_dev_ready() {
  local include_dir
  local arch_include_dir
  local pc_file
  local embed_pc_file

  include_dir="$(cross_target_python_include_dir)" || return 1
  arch_include_dir="$(cross_target_python_arch_include_dir)" || return 1
  pc_file="$(cross_target_python_pc)" || return 1
  embed_pc_file="$(cross_target_python_embed_pc)" || return 1

  [ -d "${include_dir}" ] || return 1
  [ -d "${arch_include_dir}" ] || return 1
  [ -f "${pc_file}" ] || return 1
  [ -f "${embed_pc_file}" ] || return 1
  cross_target_python_library >/dev/null
}

cross_collect_python_dev_paths() {
  local -n _ccpdp_paths="$1"
  shift
  while [ "$#" -gt 0 ]; do
    if command -v "cross_target_python_$1" >/dev/null 2>&1; then
      _ccpdp_paths["$1"]="$("cross_target_python_$1" 2>/dev/null || true)"
    fi
    shift
  done
}

# Literal caller-bound providers retain alias argv while absent probes keep the prior value.
cross_capture_python_dev_path() {
  if command -v "cross_target_python_$1" >/dev/null 2>&1; then
    "$3" "${@:4}" 2>/dev/null || true
  else
    printf '%s' "$2"
  fi
}

cross_python_provider_api_ready() {
  if ! declare -F cross_capture_python_dev_path >/dev/null; then
    printf '%s\n' 'ERROR: target Python probes require cross_capture_python_dev_path' >&2
    return 1
  fi
}
