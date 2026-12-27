#!/usr/bin/env bash
# Sourced core, so it sets no shell options. docs/cpp-and-python-tooling.md#linuxscriptslibcode-qualitysh--the-shared-library

[ -n "${_CODE_QUALITY_SH_LOADED:-}" ] && return 0
_CODE_QUALITY_SH_LOADED=1

# shellcheck source=./log-bootstrap.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/log-bootstrap.sh"

# Declares has_tool/require_tools only when the caller has not, so a project's own win.
# shellcheck source=../01-core/tool-checks.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../01-core/tool-checks.sh"

_code_quality_project_root() {
  printf '%s\n' "${CODE_QUALITY_PROJECT_ROOT:-$(pwd)}"
}

# shellcheck source=cli-value-options.sh
source "$(dirname "${BASH_SOURCE[0]}")/cli-value-options.sh" || { unset _CODE_QUALITY_SH_LOADED; return 1; }

# The CMake formatters are the hub's locked quality/<tool> projects; paths resolve from this file, so a vendored checkout works too.
_CQ_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
_CQ_CORE="${_CQ_LIB_DIR}/../01-core"
_CQ_QUALITY="${_CQ_LIB_DIR}/../../../quality"

_code_quality_default_venv_create() {
  # shellcheck source=../01-core/python_uv.sh
  source "${_CQ_CORE}/python_uv.sh"
  # No --python pin: the CI image's UV_PYTHON decides, and a pin fails there.
  uv_venv_create "${venv_dir}" ""
}

_code_quality_default_install_requirements() {
  # shellcheck source=../01-core/python_uv.sh
  source "${_CQ_CORE}/python_uv.sh"
  # In gersemi's own folder uv obeys its [tool.uv] and never builds it; cmake-format stays here for a relative TMPDIR or UV_* path.
  [[ "${tool}" != gersemi ]] || { venv_dir="$(cd "${venv_dir}" && pwd)" && cd "${_CQ_QUALITY}/${tool}"; } || return 1
  uv_pip_install_locked_project "${venv_dir}" "${_CQ_QUALITY}/${tool}"
}

_code_quality_apply_default_bootstrap() {
  local project="${_CQ_QUALITY}/${tool}"
  [[ -f "${project}/pyproject.toml" && -f "${project}/uv.lock" ]] || err "${tool} not found and the hub's locked project ${project} is missing."
  [[ -n "${create_script}" ]] || create_script=_code_quality_default_venv_create
  [[ -n "${install_script}" ]] || install_script=_code_quality_default_install_requirements
}

# <tool>: puts the hub's locked quality/<tool> on PATH through a venv.
_code_quality_provision() {
  local tool="$1" root venv_dir create_script install_script
  root="$(_code_quality_project_root)"
  venv_dir="${CODE_QUALITY_VENV_DIR:-${root}/.venv}"
  create_script="${CODE_QUALITY_UV_VENV_CREATE_SCRIPT:-}"
  install_script="${CODE_QUALITY_UV_INSTALL_REQUIREMENTS_SCRIPT:-}"

  # Unset knobs mean the hub's venv and pinned requirements, not a refusal.
  _code_quality_apply_default_bootstrap

  if ! has_tool uv; then
    err "Required tool not found: uv (needed to manage ${venv_dir} and install requirements)"
  fi

  info "${tool} not found. Preparing Python environment..."

  # A venv from the other platform dies in uv with "Exec format error"; probe and recreate.
  if [[ -d "${venv_dir}" ]]; then
    local venv_python="${venv_dir}/bin/python"
    [[ -x "${venv_python}" ]] || venv_python="${venv_dir}/Scripts/python.exe"
    if [[ -x "${venv_python}" ]] && "${venv_python}" -c 'pass' >/dev/null 2>&1; then
      info "Found .venv - installing requirements..."
    else
      info "Found .venv but its interpreter does not run here (foreign platform or broken) - recreating..."
      rm -rf "${venv_dir}"
      (cd "${root}" && "${create_script}")
    fi
  else
    info "No .venv found - creating one with uv..."
    (cd "${root}" && "${create_script}")
  fi
  (cd "${root}" && "${install_script}")

  if [[ "${tool}" == cmake-format ]]; then
    # cmake-format 0.6.13 dies on 3.15's re.Scanner; the helper patches its lexer and is a no-op below 3.15.
    local venv_py="${venv_dir}/bin/python"
    [[ -x "${venv_py}" ]] || venv_py="${venv_dir}/Scripts/python.exe"
    "${venv_py}" -I "${_CQ_LIB_DIR}/cmakelang-py315.py" || err "cmakelang-py315.py could not patch cmake-format in ${venv_dir}."
  fi

  # A Windows-created venv has Scripts/; neither existing is a broken venv, failed by name.
  local activate="${venv_dir}/bin/activate"
  [[ -f "${activate}" ]] || activate="${venv_dir}/Scripts/activate"
  if [[ ! -f "${activate}" ]]; then
    err "No activate script in ${venv_dir} (neither bin/activate nor Scripts/activate exists)."
  fi
  # shellcheck disable=SC1090
  source "${activate}"

  if ! has_tool "${tool}"; then
    err "${tool} is still not available after installing requirements."
  fi
}

# True when the gersemi on PATH is the locked release; another one may format differently.
_code_quality_gersemi_is_locked() {
  local pin
  pin="$(sed -n 's/^dependencies = \["gersemi==\([0-9.]*\)"\].*/\1/p' "${_CQ_QUALITY}/gersemi/pyproject.toml" 2>/dev/null)"
  # Not grep -q: it stops reading early, and pipefail then turns gersemi's SIGPIPE into a mismatch.
  gersemi --version 2>/dev/null | grep -Fx "gersemi ${pin:-without a pin}" > /dev/null
}

code_quality_ensure_gersemi() {
  _code_quality_gersemi_is_locked && return 0
  _code_quality_provision gersemi
  _code_quality_gersemi_is_locked || err "The gersemi on PATH is not the release ${_CQ_QUALITY}/gersemi pins."
}

# For a consumer that has not moved to gersemi yet; see shared/config/README.md
code_quality_ensure_cmake_format() {
  has_tool cmake-format || _code_quality_provision cmake-format
}

# File enumeration
_code_quality_name_predicate() {
  _CODE_QUALITY_NAME_PREDICATE=('(')
  local first=1 ext
  for ext in "$@"; do
    [[ ${first} -eq 1 ]] || _CODE_QUALITY_NAME_PREDICATE+=(-o)
    _CODE_QUALITY_NAME_PREDICATE+=(-name "*.${ext}")
    first=0
  done
  _CODE_QUALITY_NAME_PREDICATE+=(')')
}

# Dependency and output trees git never lists: a walk that enters them grades a dependency's own sources.
CODE_QUALITY_UNTRACKED_EXCLUDES=(
  '*/node_modules/*' '*/.pub-cache/*' '*/.dart_tool/*' '*/.gradle/*' '*/.cxx/*' '*/.cargo/*' '*/flutter/ephemeral/*' '*/.claude/worktrees/*'
)

# The files under the roots that match _CODE_QUALITY_NAME_PREDICATE, outside every untracked tree.
_code_quality_find_sources() {
  local skip=() excl
  for excl in "${CODE_QUALITY_UNTRACKED_EXCLUDES[@]}"; do
    skip+=(-not -path "${excl}")
  done
  find "$@" -type f "${skip[@]}" "${_CODE_QUALITY_NAME_PREDICATE[@]}"
}

# Hub helpers create these in consumer trees; a consumer's list adds to them. docs/shared-script-libraries.md#05-frameworksflutterlane-prologuesh
CODE_QUALITY_CMAKE_DEFAULT_EXCLUDES=(
  "${CODE_QUALITY_UNTRACKED_EXCLUDES[@]}"
)

# Paths stay relative to the search root, so a report names the file as the caller sees it.
code_quality_find_cmake_files() {
  local root="${CODE_QUALITY_CMAKE_SEARCH_ROOT:-.}"
  local find_args=("${root}" -type f '(' -name 'CMakeLists.txt' -o -name '*.cmake' ')')

  local excl
  for excl in "${CODE_QUALITY_CMAKE_DEFAULT_EXCLUDES[@]}" \
              "${CODE_QUALITY_CMAKE_EXCLUDE_PATHS[@]:-}"; do
    [[ -n "${excl}" ]] || continue
    find_args+=(-not -path "${excl}")
  done

  find "${find_args[@]}"
}

_code_quality_find_extension_sources() {
  local configured_name="$1" defaults="$2"
  shift 2
  [[ $# -gt 0 ]] || return 0

  local -n configured="$configured_name"
  local exts=("${configured[@]:-}")
  if [[ -z "${exts[0]:-}" ]]; then
    IFS=' ' read -r -a exts <<< "$defaults"
  fi
  _code_quality_name_predicate "${exts[@]}"
  _code_quality_find_sources "$@"
}

# A module interface is a unit of its own, with a compile-DB entry like any source.
_CQ_UNIT_EXTENSIONS='c cc cpp cxx ixx cppm ccm cxxm mpp mxx'

# Extensions come from CODE_QUALITY_CPP_FORMAT_EXTENSIONS.
code_quality_find_cpp_files() {
  _code_quality_find_extension_sources CODE_QUALITY_CPP_FORMAT_EXTENSIONS "${_CQ_UNIT_EXTENSIONS} h hh hpp hxx ipp inl" "$@"
}

# Headers are excluded: clang-tidy needs a compile-DB entry.
code_quality_find_clang_tidy_files() {
  _code_quality_find_extension_sources CODE_QUALITY_CLANG_TIDY_EXTENSIONS "${_CQ_UNIT_EXTENSIONS}" "$@"
}

# IWYU's own clang cannot load the build's module files, so it reads only units that neither declare nor import one.
code_quality_find_iwyu_files() {
  local file
  while IFS= read -r file; do
    grep -qE '^[[:space:]]*(export[[:space:]]+)?(module|import)[[:space:]]+[[:alnum:]_<"]' "${file}" || printf '%s\n' "${file}"
  done < <(code_quality_find_clang_tidy_files "$@")
}

# Tracked files, not `dart format .`: CI installs Flutter inside the workspace, and the walk would reformat it.
code_quality_find_dart_files() {
  code_quality_find_tracked_files "${1:-.}" '*.dart'
}

# The one owner of the never-graded trees; a caller that restates the list drifts from the other gates.
code_quality_find_tracked_files() {
  local root="${1:-.}"
  shift
  command -v git >/dev/null 2>&1 || return 0

  local f
  git -C "$root" ls-files -- "$@" 2>/dev/null | while IFS= read -r f; do
    case "$f" in
      build/*|*/build/*|ExternalLib/*|*/ExternalLib/*|third_party/*|*/third_party/*) continue ;;
      flutter/*|*/flutter/*|rust_builder/*|*/rust_builder/*) continue ;;
    esac
    if [ "$root" = "." ]; then printf '%s\n' "$f"; else printf '%s/%s\n' "$root" "$f"; fi
  done
}

# Formatting steps. A leading --check reports drift (non-zero, offenders on stderr) without writing.
code_quality_run_gersemi() {
  local mode=-i status=0 unclean=() cache cr=$'\r' bom=$'\xef\xbb\xbf'
  if [[ "${1:-}" == "--check" ]]; then
    mode=--check
    shift
  fi
  [[ $# -gt 0 ]] || return 0

  # gersemi passes a CR or a BOM, so the family's LF rule is held here; in variables, as Git Bash loses $'\r' inside <( ).
  mapfile -t unclean < <(grep -lU -e "${cr}" -e "^${bom}" -- "$@")
  if [[ ${#unclean[@]} -eq 0 ]]; then
    :
  elif [[ "${mode}" == --check ]]; then
    printf 'CR line endings or a BOM: %s\n' "${unclean[@]}" >&2
    status=1
  else
    sed -i -e "s/^${bom}//" -e 's/\r\+$//' -e 's/\r/\n/g' -- "${unclean[@]}"
  fi

  # gersemi's cache passes a file by size and time, so each run gets an empty one.
  cache="$(mktemp -d)" || return 1
  # Without --config a missing .gersemirc means 80 columns, and a misspelt key in it is only a warning.
  gersemi --cache-dir "${cache}" "${mode}" --warnings-as-errors --config .gersemirc -- "$@" || status=$?
  rm -rf -- "${cache}"
  return "${status}"
}

code_quality_run_cmake_format() {
  local mode=(-i)
  if [[ "${1:-}" == "--check" ]]; then
    mode=(--check)
    shift
  fi
  [[ $# -gt 0 ]] || return 0

  local config="${CODE_QUALITY_CMAKE_FORMAT_CONFIG-.cmake-format.yaml}"
  local args=()
  if [[ -n "${config}" && -f "${config}" ]]; then
    args+=(-c "${config}")
  fi
  args+=("${mode[@]}")

  cmake-format "${args[@]}" "$@"
}

# Sets CODE_QUALITY_CLANG_FORMAT to a clang-format of LLVM_RELEASE (the environment's, else versions.env's), or errs: releases format differently.
code_quality_require_pinned_clang_format() {
  local want="${LLVM_RELEASE:-}" candidate version
  if [[ -z "${want}" ]]; then
    # shellcheck source=../01-core/load-versions-env.sh
    want="$(source "${_CQ_CORE}/load-versions-env.sh" && load_versions_env "${_CQ_CORE}/versions.env" && printf '%s' "${LLVM_RELEASE:-}")"
  fi
  [[ -n "${want}" ]] || err "LLVM_RELEASE is unset and ${_CQ_CORE}/versions.env names none, so no clang-format can be graded."
  for candidate in ${CODE_QUALITY_CLANG_FORMAT_CANDIDATES:-/usr/local/llvm-target/bin/clang-format} "$(command -v clang-format || true)"; do
    [[ -n "${candidate}" && -x "${candidate}" ]] || continue
    version="$("${candidate}" --version 2>/dev/null || true)"
    # Anchored, so 23.1.30 does not pass for 23.1.3.
    if grep -Eq "clang-format version ${want//./\\.}([^0-9.]|\$)" <<<"${version}"; then
      CODE_QUALITY_CLANG_FORMAT="${candidate}"
      info "clang-format: ${candidate} (${want}, the hub's LLVM_RELEASE)"
      return 0
    fi
  done
  err "No clang-format ${want} (the hub's LLVM_RELEASE) in ${CODE_QUALITY_CLANG_FORMAT_CANDIDATES:-/usr/local/llvm-target/bin/clang-format} or on PATH; another release formats differently."
}

# One invocation, unlike Windows. docs/cpp-and-python-tooling.md#known-divergences-from-the-windows-path--read-before-unifying-the-two
code_quality_run_clang_format() {
  [[ $# -gt 0 ]] || return 0

  info "Running clang-format on $# files..."
  "${CODE_QUALITY_CLANG_FORMAT:-clang-format}" -i "$@"
}

# Always returns 0; gate on CODE_QUALITY_CLANG_FORMAT_DEVIATIONS, which this sets.
code_quality_check_clang_format() {
  CODE_QUALITY_CLANG_FORMAT_DEVIATIONS=0
  [[ $# -gt 0 ]] || return 0

  local total=$# file
  local deviating=()
  for file in "$@"; do
    if ! "${CODE_QUALITY_CLANG_FORMAT:-clang-format}" --dry-run -Werror "${file}" >/dev/null 2>&1; then
      deviating+=("${file}")
    fi
  done

  CODE_QUALITY_CLANG_FORMAT_DEVIATIONS=${#deviating[@]}
  info "clang-format: ${#deviating[@]} of ${total} files deviate from .clang-format."

  local shown=0
  for file in "${deviating[@]}"; do
    [[ ${shown} -lt 20 ]] || break
    info "  deviates: ${file}"
    shown=$((shown + 1))
  done
  if [[ ${#deviating[@]} -gt 20 ]]; then
    info "  ... and $(( ${#deviating[@]} - 20 )) more"
  fi

  return 0
}

# <workspace> <root> <in> <out>: rewrites whole path tokens only, including those inside command strings; a joined option off this list keeps its path.
_code_quality_remap_compile_db() {
  local from to mark=$'\001'
  from="$(printf '%s' "$1" | sed -E 's/[][\\.^$*+?(){}|#]/\\&/g')"
  to="$(printf '%s' "$2" | sed -E 's/[\\&#]/\\&/g')"
  local options='I|L|F|B|o|T|MF|MT|MQ|isystem|iquote|idirafter|imacros|include|isysroot|iprefix|iwithprefix|iwithprefixbefore'
  local lead="(^|[\"'[:space:]=:,])(-(${options}))?" trail="([\"'\\[:space:]/:,]|\$)"
  # The marker lets the loop catch neighbours sharing a separator and cannot rematch a root that contains the workspace.
  sed -E -e ':a' -e "s#${lead}${from}${trail}#\\1\\2${mark}\\4#g" -e 'ta' -e "s#${mark}#${to}#g" "$3" > "$4"
}

# Compile DB: sets CODE_QUALITY_COMPILE_DB_DIR (pair with code_quality_cleanup_compile_db); never regenerates one.
code_quality_prepare_compile_db() {
  local build_dir="$1"
  local compile_db_path="${build_dir}/compile_commands.json"

  CODE_QUALITY_COMPILE_DB_DIR="${build_dir}"
  CODE_QUALITY_COMPILE_DB_TEMP_DIR=""

  if [[ ! -f "${compile_db_path}" ]]; then
    err "Missing ${compile_db_path}. Run CMake configure first.${CODE_QUALITY_COMPILE_DB_HINT:+ ${CODE_QUALITY_COMPILE_DB_HINT}}"
    return 1
  fi

  local workspace="${CODE_QUALITY_CONTAINER_WORKSPACE-/workspace}"
  [[ -n "${workspace}" ]] || return 0

  local root
  root="$(_code_quality_project_root)"

  local toolchain_prefix="${CODE_QUALITY_GCC_TOOLCHAIN_PREFIX-/opt/gcc-}"
  local toolchain_probe="${CODE_QUALITY_GCC_TOOLCHAIN_PROBE_DIR:-}"

  # If the compile DB was generated in a container (/workspace), remap paths for local runs.
  if grep -qF "${workspace}" "${compile_db_path}"; then
    CODE_QUALITY_COMPILE_DB_TEMP_DIR="$(mktemp -d)"
    info "Remapping container paths in compile_commands.json..."
    _code_quality_remap_compile_db "${workspace}" "${root}" "${compile_db_path}" "${CODE_QUALITY_COMPILE_DB_TEMP_DIR}/compile_commands.json"

    # Drop container-only GCC toolchain flags if that toolchain path is unavailable locally.
    if [[ -n "${toolchain_probe}" && -n "${toolchain_prefix}" && ! -d "${toolchain_probe}" ]]; then
      sed -E -i \
        -e "s#[[:space:]]--gcc-toolchain=${toolchain_prefix}[^[:space:]\"]+##g" \
        -e "s#[[:space:]]?-Wl,-rpath,${toolchain_prefix}[^[:space:]\"]+/lib64##g" \
        -e "s#[[:space:]]-L${toolchain_prefix}[^[:space:]\"]+/lib64##g" \
        "${CODE_QUALITY_COMPILE_DB_TEMP_DIR}/compile_commands.json"
    fi

    CODE_QUALITY_COMPILE_DB_DIR="${CODE_QUALITY_COMPILE_DB_TEMP_DIR}"
  fi

  return 0
}

# Removes the temporary remapped compile DB, if one was created.
code_quality_cleanup_compile_db() {
  if [[ -n "${CODE_QUALITY_COMPILE_DB_TEMP_DIR:-}" ]]; then
    rm -rf "${CODE_QUALITY_COMPILE_DB_TEMP_DIR}"
    CODE_QUALITY_COMPILE_DB_TEMP_DIR=""
  fi
}

# <log> <file>...: prints how many requested units the IWYU log reports on, matched by path suffix.
_code_quality_iwyu_units_read() {
  local log="$1" unit path count=0
  shift
  local reported=()
  mapfile -t reported < <(sed -nE -e 's/^The full include-list for (.*):$/\1/p' \
    -e 's/^\((.*) has correct #includes\/fwd-decls\)$/\1/p' "${log}")
  for unit in "$@"; do
    unit="${unit#./}"
    for path in "${reported[@]}"; do
      path="${path#./}"
      if [[ "${path}" == "${unit}" || "${path}" == */"${unit}" ]]; then
        count=$((count + 1))
        break
      fi
    done
  done
  printf '%s\n' "${count}"
}

# IWYU, report only (owner, CON295 (a)): <compile-db-dir> <log> <file>...; red when a unit was not read.
code_quality_run_iwyu() {
  local db_dir="$1" log="$2"
  shift 2
  if [[ $# -eq 0 ]]; then
    info "IWYU: no unit without modules to read"
    return 0
  fi
  mkdir -p "$(dirname "${log}")"
  # Its exit status counts suggestions in some releases, so the per-unit report decides.
  local status=0
  # The distro IWYU's resource dir lacks compiler-rt's sanitizer headers, which abseil includes in an ASan unit.
  local resource_dir="" resource_include=()
  if resource_dir="$(clang++ -print-resource-dir 2>/dev/null)"; then
    resource_include=(-idirafter "${resource_dir}/include")
  fi
  iwyu_tool -p "${db_dir}" "$@" -- "${resource_include[@]}" "${CODE_QUALITY_IWYU_ARGS[@]}" >"${log}" 2>&1 || status=$?
  local errors changed units_read
  # A missing header is "fatal error:", and that unit was read no further than an "error:" one.
  errors="$(grep -cE ': (fatal )?error:' "${log}" || true)"
  changed="$({ grep -oE '^The full include-list for .*:$' "${log}" || true; } | sort -u | wc -l)"
  units_read="$(_code_quality_iwyu_units_read "${log}" "$@")"
  cat "${log}"
  info "IWYU: ${changed} file(s) with include suggestions from ${units_read} of $# unit(s) read; report only"
  if [[ "${errors}" -gt 0 ]]; then
    err "IWYU could not read some units (${errors} error line(s) in ${log}); it graded nothing there."
    return 1
  fi
  if [[ "${units_read}" -lt $# ]]; then
    err "IWYU reported on ${units_read} of $# unit(s) (iwyu_tool exited ${status}); the rest was graded by nothing."
    return 1
  fi
}

# clang-tidy: <compile-db-dir> <file>...; one invocation, flags from CODE_QUALITY_CLANG_TIDY_ARGS/_FIX.
code_quality_run_clang_tidy() {
  local db_dir="$1"
  shift
  [[ $# -gt 0 ]] || return 0

  local args=(-p "${db_dir}")
  append_cli_nonempty_args args '' "${CODE_QUALITY_CLANG_TIDY_ARGS[@]:-}"
  if [[ "${CODE_QUALITY_CLANG_TIDY_FIX:-false}" == "true" ]]; then
    args+=(-fix)
  fi

  info "Running clang-tidy on $# files..."
  clang-tidy "${args[@]}" "$@"
}

# Whole gates over a project's roots, each red when it graded nothing. docs/cpp-and-python-tooling.md#whole-gates-for-a-project

# <count> <what> <gate>: a walk that found no file is a broken scope, never a pass.
_code_quality_require_files() {
  [[ "$1" -eq 0 ]] || return 0
  err "No $2: the $3 gate would grade nothing."
  return 1
}

# <root>...: every C/C++ file is formatted as the pinned clang-format would.
code_quality_gate_clang_format() {
  local files=()
  mapfile -t files < <(code_quality_find_cpp_files "$@")
  _code_quality_require_files "${#files[@]}" "C/C++ file under $*" clang-format || return 1
  code_quality_require_pinned_clang_format || return 1
  code_quality_check_clang_format "${files[@]}"
  if [[ "${CODE_QUALITY_CLANG_FORMAT_DEVIATIONS}" -gt 0 ]]; then
    err "${CODE_QUALITY_CLANG_FORMAT_DEVIATIONS} file(s) deviate from .clang-format; rewrite them with ${CODE_QUALITY_CLANG_FORMAT} -i."
    return 1
  fi
}

# Every CMake file the walk finds; it checks and never rewrites the checkout.
code_quality_gate_cmake_format() {
  local files=() ensure=code_quality_ensure_gersemi run=code_quality_run_gersemi config=.gersemirc
  local legacy="${CODE_QUALITY_CMAKE_FORMAT_CONFIG-.cmake-format.yaml}"
  # A consumer that has not moved to gersemi keeps cmake-format, as in Invoke-CmakeFormatStep; see shared/config/README.md
  if [[ -f "${legacy}" && ! -f .gersemirc ]]; then
    ensure=code_quality_ensure_cmake_format run=code_quality_run_cmake_format config="${legacy}"
  fi
  mapfile -t files < <(code_quality_find_cmake_files)
  _code_quality_require_files "${#files[@]}" "CMake file under ${CODE_QUALITY_CMAKE_SEARCH_ROOT:-.}" "CMake format" || return 1
  "${ensure}" || return 1
  info "checking ${#files[@]} CMake file(s) against ${config}"
  if ! "${run}" --check "${files[@]}"; then
    err "CMake file(s) deviate from ${config}; rewrite them with ${run} from ${BASH_SOURCE[0]}."
    return 1
  fi
}

# clang-tidy and IWYU match a compile DB's entries by path, and it records absolute ones.
_code_quality_absolute_paths() {
  local file
  while IFS= read -r file; do
    [[ "${file}" == /* ]] || file="$(pwd)/${file#./}"
    printf '%s\n' "${file}"
  done
}

# <build-dir> <runner> <argument>...: the runner over a readable copy of the compile DB, which is removed whatever the verdict.
_code_quality_over_compile_db() {
  local runner="$2" status=0
  code_quality_prepare_compile_db "$1" || return 1
  # A subshell: err exits, and the temporary copy must still go.
  ("${runner}" "${CODE_QUALITY_COMPILE_DB_DIR}" "${@:3}") || status=$?
  code_quality_cleanup_compile_db
  return "${status}"
}

# <compile-db-dir> <log> <unit>...
_code_quality_logged_clang_tidy() {
  local log="$2" status=0
  mkdir -p "$(dirname "${log}")"
  code_quality_run_clang_tidy "$1" "${@:3}" >"${log}" 2>&1 || status=$?
  cat "${log}"
  return "${status}"
}

# <build-dir> <log> <root>...: clang-tidy over every unit, its findings in the log and on stdout.
code_quality_gate_clang_tidy() {
  local units=()
  mapfile -t units < <(code_quality_find_clang_tidy_files "${@:3}" | _code_quality_absolute_paths)
  _code_quality_require_files "${#units[@]}" "C++ unit under ${*:3}" clang-tidy || return 1
  _code_quality_over_compile_db "$1" _code_quality_logged_clang_tidy "$2" "${units[@]}"
}

# <build-dir> <log> <root>...: the IWYU report over the units without modules.
code_quality_gate_iwyu() {
  local units=()
  mapfile -t units < <(code_quality_find_iwyu_files "${@:3}" | _code_quality_absolute_paths)
  _code_quality_over_compile_db "$1" code_quality_run_iwyu "$2" "${units[@]}"
}

# <configure-preset> <target> <scan-tree> <report-dir>: Clang's analyzer over the target; both directories are deleted first.
code_quality_gate_scan_build() {
  local preset="$1" target="$2" tree="${3:?scan tree required}" reports="${4:?report directory required}" units
  # ccc-analyzer falls back to gcc without these.
  local compilers=("--use-cc=clang" "--use-c++=clang++")
  rm -rf -- "${tree}" "${reports}"
  mkdir -p "${reports}"
  # A built tree or a cache hit compiles nothing, so nothing is analysed; the preset names clang++, so the wrappers are passed.
  scan-build "${compilers[@]}" bash -c \
    'cmake --preset "$1" -B "$2" -D COMPILER_CACHE= -D CMAKE_C_COMPILER="${CC}" -D CMAKE_CXX_COMPILER="$3"' \
    configure "${preset}" "${tree}" "${_CQ_LIB_DIR%/*}/scan-build-cxx.sh" || return 1
  scan-build "${compilers[@]}" -o "${reports}" -plist-html --keep-empty --status-bugs \
    --exclude /_deps/ --exclude /third_party/ \
    cmake --build "${tree}" --target "${target}" || return 1
  # A unit the analyzer could not parse lands in failures/ and was never analysed.
  if [[ -n "$(find "${reports}" -type d -name failures)" ]]; then
    err "scan-build could not analyse some units; their preprocessed sources are under ${reports}/*/failures."
    return 1
  fi
  units="$(find "${reports}" -type f -name '*.plist' | wc -l)"
  info "scan-build: ${units} translation unit(s) analysed"
  if [[ "${units}" -eq 0 ]]; then
    err "scan-build analysed no translation unit; it graded nothing."
    return 1
  fi
}
