#!/usr/bin/env bash
# python_uv.sh - shared Python/uv helpers for CI and build scripts

_PYTHON_UV_LOADED="${_PYTHON_UV_LOADED:-}"

if [ -z "$_PYTHON_UV_LOADED" ]; then
set -euo pipefail

_MODULE_DIR="${BASH_SOURCE[0]%/*}"
source "$_MODULE_DIR/logging.sh" || { echo "Error: failed to source logging.sh" >&2; exit 1; }
# shellcheck source=linux/scripts/01-core/python-probe.sh
source "$_MODULE_DIR/python-probe.sh" || return 1
# shellcheck source=linux/scripts/01-core/verified-script-install.sh
source "$_MODULE_DIR/verified-script-install.sh"
_uv_installer_source_status=$?
if [ "${_uv_installer_source_status}" -ne 0 ]; then return "${_uv_installer_source_status}"; fi
unset _uv_installer_source_status
if ! declare -F verified_script_install >/dev/null; then
  printf 'ERROR: python_uv.sh requires verified_script_install from verified-script-install.sh\n' >&2
  return 1
fi

_PYTHON_UV_LOADED=1

# X.Y of the pinned interpreter: the image's own ENV, else versions.env beside this file. docs/python-ci.md#upgrading-python
python_pinned_major_minor() {
  local mm="${PYTHON_MAJOR_MINOR:-}"
  if [ -z "${mm}" ] && [ -f "${_MODULE_DIR}/versions.env" ]; then
    mm="$(sed -n 's/^PYTHON_VERSION=\([0-9]*\.[0-9]*\)\..*/\1/p' "${_MODULE_DIR}/versions.env" | head -n 1)"
  fi
  [ -n "${mm}" ] || { echo "python_uv.sh: no PYTHON_MAJOR_MINOR, and no PYTHON_VERSION in ${_MODULE_DIR}/versions.env" >&2; return 1; }
  printf '%s\n' "${mm}"
}
# Best effort here: a caller that needs the default fails where it reads it (${DEFAULT_PYTHON_VERSION:?...}).
if [ -z "${DEFAULT_PYTHON_VERSION:-}" ]; then
  DEFAULT_PYTHON_VERSION="$(python_pinned_major_minor 2>/dev/null)" || DEFAULT_PYTHON_VERSION=""
fi
declare -g DEFAULT_PYTHON_VERSION
declare -g EXPERIMENTAL_PYTHON_VERSIONS="${EXPERIMENTAL_PYTHON_VERSIONS:-${DEFAULT_PYTHON_VERSION:+${DEFAULT_PYTHON_VERSION}t}}"
declare -g _CURRENT_VENV_PATH=""
# The ORT census: the checkout's copy, else the torch image's (Dockerfile.torch COPYs it into final/).
declare -g _UV_ORT_CENSUS
_UV_ORT_CENSUS="$(cd "$_MODULE_DIR/.." && pwd)/03-media/runtime/ort-venv-census.py"
[ -f "${_UV_ORT_CENSUS}" ] || _UV_ORT_CENSUS="${_UV_ORT_CENSUS%/runtime/*}/final/ort-venv-census.py"

timestamp() {
  date +%Y%m%d-%H%M%S
}

python_workspace_prefer_mount() {
  local mount="${1:-/workspace}"
  if [ -d "$mount" ] && [ -f "$mount/pyproject.toml" ]; then
    WORKSPACE_ROOT="$mount"
  fi
  return 0
}

detect_workspace() {
  local script_dir
  script_dir="$(cd "$(dirname "${BASH_SOURCE[1]:-${BASH_SOURCE[0]}}")" && pwd)"
  local repo_root
  repo_root="$(cd "$script_dir/../.." 2>/dev/null && pwd || cd "$script_dir/.." && pwd)"
  WORKSPACE_ROOT="${WORKSPACE_ROOT:-$repo_root}"
  python_workspace_prefer_mount
  export WORKSPACE_ROOT
  info "Workspace: $WORKSPACE_ROOT"
}

is_experimental_python() {
  local version="$1"
  for exp_v in $EXPERIMENTAL_PYTHON_VERSIONS; do
    if [[ "$version" == "$exp_v" ]]; then
      return 0
    fi
  done
  return 1
}

_uv_install_hash_failure() {
  rm -f "$1"
  die "uv install.sh does not match pinned UV_INSTALL_SH_SHA256 (upstream rotated it, or tampering)"
}

uv_ensure_installed() {
  local uv_install_sh uv_install_sha uv_install_version uv_found="" uv_have="" uv_local="$HOME/.local/bin/uv"
  uv_install_version="${UV_VERSION:-}"
  uv_install_sha="${UV_INSTALL_SH_SHA256:-}"
  if [ -f "$_MODULE_DIR/versions.env" ]; then
    [ -n "$uv_install_version" ] || uv_install_version="$(sed -n 's/^UV_VERSION=//p' "$_MODULE_DIR/versions.env")"
    [ -n "$uv_install_sha" ] || uv_install_sha="$(sed -n 's/^UV_INSTALL_SH_SHA256=//p' "$_MODULE_DIR/versions.env")"
  fi
  [ -n "$uv_install_version" ] || die "uv_ensure_installed: no UV_VERSION, and no versions.env beside python_uv.sh"
  if command -v uv >/dev/null 2>&1; then
    uv_found="$(command -v uv)"
    uv_have="$(uv --version | awk '{print $2}')"
  fi
  if [ "$uv_have" != "$uv_install_version" ]; then
    # The installer writes only ~/.local/bin; a stale uv found first elsewhere would still win outside this shell.
    if [ -n "$uv_found" ] && [ "$uv_found" != "$uv_local" ]; then
      die "uv_ensure_installed: ${uv_found} is uv ${uv_have}, not the pinned ${uv_install_version}, and would shadow ${uv_local}; remove or update ${uv_found}"
    fi
    [ -z "$uv_have" ] || info "uv ${uv_have} is not the pinned ${uv_install_version}; replacing ${uv_found}"
    info "Installing uv..."
    uv_install_sh="$(mktemp "${TMPDIR:-/tmp}/uv-install-XXXXXX.sh")"
    # Download to a file, never curl | sh (a truncated stream runs half a script); the versioned URL does not rotate with a release.
    verified_script_install "$uv_install_sh" \
      "https://astral.sh/uv/${uv_install_version}/install.sh" "$uv_install_sha" _uv_install_hash_failure
    export PATH="$HOME/.local/bin:$PATH"
    [ "$(uv --version | awk '{print $2}')" = "$uv_install_version" ] \
      || die "uv_ensure_installed: the installer did not leave uv ${uv_install_version}: $(uv --version)"
  fi
  info "uv version: $(uv --version)"
}

# uv discovery request for X.Y[.Z]: `+gil`, as a plain 3.14+ may pick a free-threaded build; `uv python install` rejects `+gil`.
uv_python_request() {
  if [[ "$1" =~ ^[0-9]+(\.[0-9]+)*$ ]]; then printf '%s+gil' "$1"; else printf '%s' "$1"; fi
}

# The shipped image's ENV names its own two interpreters; a download for either would hide an image that lost one (CON66).
uv_image_ships_python() {
  [ -n "${PYTHON_CROSS_ACTIVE_ROOT:-}" ] && [ -n "${PYTHON_MAJOR_MINOR:-}" ] || return 1
  case "$1" in "${PYTHON_MAJOR_MINOR}" | "${PYTHON_MAJOR_MINOR}t") return 0 ;; esac
  return 1
}

# Installs the interpreter through uv when missing; the name keeps a free-threaded `t`, so `X.Yt` never matches `pythonX.Y`.
uv_ensure_python_available() {
  local req_version="$1"
  local exe_ver
  if [[ "${req_version}" =~ ^[0-9]+(\.[0-9]+)*t?$ ]]; then
    exe_ver="${req_version}"
  else
    exe_ver="$(printf '%s' "$req_version" | sed 's/[^0-9.]//g')"
    [ -n "$exe_ver" ] || exe_ver="$req_version"
  fi

  local exe_name="python${exe_ver}"
  if command -v "${exe_name}" >/dev/null 2>&1; then
    info "Found interpreter: ${exe_name}"
    return 0
  fi

  if uv_image_ships_python "${req_version}"; then
    warn "${exe_name} is missing, though this image ships it (docs/consumer-image-contract.md#the-free-threaded-python); not downloading one: pull a current image"
    return 1
  fi

  info "Interpreter ${exe_name} not found. Trying to install via uv..."
  uv_ensure_installed

  # A failed install only warns; callers decide how to proceed.
  if uv python install "${exe_ver}" 2>/dev/null; then
    info "uv installed python ${exe_ver}; re-checking for ${exe_name}"
    # Ensure uv's bin is on PATH (uv python install may place runtimes in ~/.local)
    export PATH="$HOME/.local/bin:$PATH"
    if command -v "${exe_name}" >/dev/null 2>&1; then
      info "Successfully installed ${exe_name} via uv"
      return 0
    fi
  else
    warn "uv could not install python ${exe_ver} (uv python install failed)"
  fi

  warn "Interpreter ${exe_name} still not available. Ensure Python ${req_version} is installed on the system or provide an explicit path when creating the venv."
  return 1
}

uv_venv_create() {
  local venv_path="$1"
  # An explicit "" skips the --python pin so uv honours UV_PYTHON; omitted means DEFAULT_PYTHON_VERSION.
  local python_version="${2-$DEFAULT_PYTHON_VERSION}"
  local clear_flag="${3:---clear}"

  info "Creating virtual environment at: $venv_path (Python ${python_version:-<uv default>})"

  if [ -d "$venv_path" ]; then
    info "Removing existing virtual environment"
    rm -rf "$venv_path"
  fi

  local uv_args=(venv --seed "$venv_path")
  local -a uv_env=()
  if [ -n "$python_version" ]; then
    if uv_image_ships_python "$python_version"; then
      uv_ensure_python_available "$python_version" || return 1
      # A caller's own UV_PYTHON_DOWNLOADS still wins.
      uv_env=(env "UV_PYTHON_DOWNLOADS=${UV_PYTHON_DOWNLOADS:-never}")
    else
      # Best effort; callers can pass an explicit interpreter path instead.
      uv_ensure_python_available "$python_version" || true
    fi
    uv_args+=("--python=$(uv_python_request "$python_version")")
  fi

  "${uv_env[@]}" uv "${uv_args[@]}" $clear_flag || return 1
  [ "${#uv_env[@]}" -eq 0 ] || info "Python ${python_version}: the image's own interpreter, ${uv_env[1]} ($("$venv_path/bin/python" -c 'import sys; print(sys.base_prefix, sys.version.split()[0])' 2>/dev/null))"
  _CURRENT_VENV_PATH="$venv_path"
  # Explicit: the trailing assignment would otherwise BE the exit status.
  return 0
}

# --python is load-bearing: UV_PYTHON beats an activated venv. docs/python-ci.md#trap-2--uv_python-beats-the-activated-venv
uv_pip_install_requirements() {
  local venv_path="${1:-.venv}"
  local requirements_file="${2:-requirements.txt}"

  local venv_python
  if ! venv_python="$(python_venv_executable "$venv_path")"; then
    die "No usable venv at $venv_path (neither bin/python nor Scripts/python.exe) - create it first with uv_venv_create"
  fi
  if [ ! -f "$requirements_file" ]; then
    die "Requirements file not found: $requirements_file"
  fi

  info "Installing $requirements_file into $venv_path"
  uv pip install --python "$venv_python" -r "$requirements_file"
}

# Export the lock to a temporary file so a tool install preserves the rest of the venv.
uv_pip_install_locked_project() {
  local venv_path="${1:?venv required}" project="${2:?project required}" venv_python output status=0
  # shellcheck source=linux/scripts/01-core/uv-image-overlay.sh
  source "${_MODULE_DIR}/uv-image-overlay.sh" || { printf 'ERROR: uv-image-overlay.sh is missing\n' >&2; return 1; }
  declare -F uv_image_overlay_cleanup >/dev/null || { printf 'ERROR: uv-image-overlay cleanup is missing\n' >&2; return 1; }
  venv_python="$(python_venv_executable "$venv_path")" || return 1
  [ -f "${project}/pyproject.toml" ] && [ -f "${project}/uv.lock" ] || return 1
  output="$(mktemp)" || return 1
  env -u UV_PYTHON -u UV_PROJECT_ENVIRONMENT -u UV_WORKING_DIR -u UV_PROJECT uv export --project "$project" --python "$venv_python" \
    --locked --no-dev --no-emit-project --format requirements-txt --output-file "$output" >/dev/null || status=$?
  if [ "$status" -eq 0 ] && ! grep -qE '^[[:space:]]*[[:alnum:]][[:alnum:]_.-]*(\[[^]]+\])?==' "$output"; then
    printf 'ERROR: locked project exported no pinned packages\n' >&2
    status=1
  fi
  if [ "$status" -eq 0 ] && [ -n "${ORT_CHAIN_WHEEL_DIR:-}" ] && grep -qiE '^[[:space:]]*onnxruntime([_.-][[:alnum:]._-]+)?(\[[^]]+\])?==' "$output"; then
    printf 'ERROR: locked tool project would replace chain ONNX Runtime\n' >&2
    status=1
  fi
  if [ "$status" -eq 0 ]; then
    env -u UV_PYTHON -u UV_PROJECT_ENVIRONMENT -u UV_WORKING_DIR -u UV_PROJECT uv pip install --python "$venv_python" \
      --no-deps --require-hashes -r "$output" || status=$?
  fi
  uv_image_overlay_cleanup "$status" "$output"
}

uv_venv_activate() {
  local venv_path="$1"
  
  if [ ! -d "$venv_path" ]; then
    die "Virtual environment not found: $venv_path"
  fi
  
  info "Activating virtual environment: $venv_path"
  # shellcheck disable=SC1090
  source "$venv_path/bin/activate"
  _CURRENT_VENV_PATH="$venv_path"
}

uv_venv_deactivate() {
  if [ -n "${VIRTUAL_ENV:-}" ]; then
    deactivate || true
  fi
  _CURRENT_VENV_PATH=""
}

uv_venv_remove() {
  local venv_path="${1:-$_CURRENT_VENV_PATH}"
  
  if [ -z "$venv_path" ]; then
    return 0
  fi
  
  if [ -d "$venv_path" ]; then
    info "Removing virtual environment: $venv_path"
    rm -rf "$venv_path"
  fi
  
  if [ "$venv_path" = "$_CURRENT_VENV_PATH" ]; then
    _CURRENT_VENV_PATH=""
  fi
}

# Conflicting extras, one group per line. docs/python-ci.md#trap-1----all-extras-is-fatal-with-declared-conflicts
_uv_conflict_groups() {
  local pyproject="${1:-pyproject.toml}"
  [ -f "$pyproject" ] || return 0
  awk '
    function extras(s,   out, piece) {
      out = ""
      while (match(s, /extra[[:space:]]*=[[:space:]]*"[^"]+"/)) {
        piece = substr(s, RSTART, RLENGTH)
        s = substr(s, RSTART + RLENGTH)
        if (match(piece, /"[^"]+"/)) out = out " " substr(piece, RSTART + 1, RLENGTH - 2)
      }
      sub(/^ /, "", out)
      return out
    }
    /^[[:space:]]*conflicts[[:space:]]*=/ { inblock = 1; depth = 0; group = "" }
    inblock {
      n = length($0)
      for (i = 1; i <= n; i++) {
        c = substr($0, i, 1)
        if (c == "[") { depth++; if (depth == 2) group = "" }
        else if (c == "]") {
          if (depth == 2) { g = extras(group); if (g != "") print g; group = "" }
          depth--
          if (depth <= 0) { inblock = 0; exit }
        }
        else if (depth >= 2) group = group c
      }
      if (depth >= 2) group = group " "
    }
  ' "$pyproject"
}

# Greedy in declaration order, so each family keeps its first-declared member; UV_SYNC_EXTRAS overrides.
_uv_extras_to_exclude() {
  local groups keep=" " drop=" " a b
  groups="$(_uv_conflict_groups "${1:-pyproject.toml}")" || return 0
  [ -n "$groups" ] || return 0
  while read -r a b; do
    [ -n "$a" ] || continue
    for e in "$a" "$b"; do
      [ -n "$e" ] || continue
      case "$keep$drop" in *" $e "*) continue ;; esac
      # conflicts with something already kept?
      local conflicted=0 x y
      while read -r x y; do
        case " $x $y " in
          *" $e "*)
            local other="$x"; [ "$x" = "$e" ] && other="$y"
            case "$keep" in *" $other "*) conflicted=1 ;; esac
            ;;
        esac
      done <<< "$groups"
      if [ "$conflicted" -eq 1 ]; then drop="$drop$e "; else keep="$keep$e "; fi
    done
  done <<< "$groups"
  echo "$drop" | tr -s ' ' | sed 's/^ //;s/ $//'
}

_uv_sync_extra_args() {
  local -n sync_extra_args="$1"
  if [ -n "${UV_SYNC_EXTRAS:-}" ]; then
    # Explicit wins: the project knows which combination it wants.
    info "UV_SYNC_EXTRAS set — syncing extras: ${UV_SYNC_EXTRAS}"
    local -a _extras=()
    IFS=',' read -r -a _extras <<<"${UV_SYNC_EXTRAS}"
    local _e
    for _e in "${_extras[@]}"; do
      [ -n "${_e}" ] || continue
      sync_extra_args+=(--extra "$_e")
    done
  else
    sync_extra_args+=(--all-extras)
    local _excl
    _excl="$(_uv_extras_to_exclude pyproject.toml)"
    if [ -n "$_excl" ]; then
      info "Project declares conflicting extras; --all-extras alone would fail."
      info "Excluding (keeping the first-declared of each family): ${_excl}"
      info "Set UV_SYNC_EXTRAS to choose a different combination."
      for _e in $_excl; do
        sync_extra_args+=(--no-extra "$_e")
      done
    fi
  fi

}

_uv_group_ort_guard() {
  [ -n "${ORT_CHAIN_WHEEL_DIR:-}" ] || return 0
  if [ ! -f uv.lock ] || [ ! -r uv.lock ]; then
    printf 'ERROR: group sync needs a readable uv.lock to protect chain ORT\n' >&2
    return 1
  fi
  if ! python3 -c 'import sys, tomllib
with open(sys.argv[1], "rb") as source:
    packages = tomllib.load(source).get("package", [])
sys.exit(any(p["name"].lower().replace("_", "-").startswith("onnxruntime") for p in packages))' uv.lock; then
    printf 'ERROR: group sync cannot prove ORT selection in uv.lock; use a full chain sync\n' >&2
    return 1
  fi
}

_uv_sync_args() {
  local -n _sync_out="$1"
  shift
  local use_locked=0
  local -a only_groups=()

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --locked) use_locked=1; shift ;;
      --only-group)
        if [ "$#" -lt 2 ] || [[ -z "$2" || "$2" == -* ]]; then
          printf 'ERROR: --only-group requires a group name\n' >&2
          return 2
        fi
        only_groups+=(--only-group "$2"); shift 2 ;;
      *) shift ;;
    esac
  done

  _sync_out=(sync --dev)

  if [ "${#only_groups[@]}" -gt 0 ]; then
    _sync_out=(sync "${only_groups[@]}")
  else
    _uv_sync_extra_args _sync_out
  fi

  if [ $use_locked -eq 1 ] || [ -f uv.lock ]; then
    if [ -f uv.lock ]; then
      info "uv.lock found — using locked sync"
    fi
    _sync_out+=(--locked)
  else
    info "No uv.lock found — performing non-locked sync"
  fi
  
  if [ "${#only_groups[@]}" -gt 0 ]; then
    _uv_group_ort_guard || return 1
    _UV_CHAIN_ORT_SKIPPED=""
  else
    _uv_chain_ort_skip_args _sync_out
  fi
}

uv_sync_project() {
  local -a sync_args=()
  _uv_sync_args sync_args "$@" || return $?

  # Why venv creation branches on the interpreter: docs/cross-build-verification.md
  local _venv="${_CURRENT_VENV_PATH:-${VIRTUAL_ENV:-}}"
  # Pin only a writable venv: an unwritable pin fails deep in the sync instead of falling back.
  local _pinned=0
  if [ -n "$_venv" ] && [ -x "$_venv/bin/python" ] && [ -w "$_venv/lib" ]; then
    sync_args+=(--python "$_venv/bin/python")
    info "uv sync pinned to ${_venv}/bin/python"
    _pinned=1
  elif [ -n "$_venv" ] && [ -x "$_venv/bin/python" ]; then
    warn "Refusing to pin uv sync to ${_venv}: ${_venv}/lib is not writable by uid $(id -u)."
    warn "  Falling back to uv's own discovery rather than failing mid-sync."
  else
    # Say why: a pin that silently does not apply is how the sync ends up in /opt/venv.
    warn "No usable venv resolved for uv sync."
    warn "  VIRTUAL_ENV='${VIRTUAL_ENV:-}'  _CURRENT_VENV_PATH='${_CURRENT_VENV_PATH:-}'"
    if [ -n "$_venv" ]; then
      warn "  '${_venv}/bin/python' is not executable"
    fi
  fi

  # Clear UV_PYTHON and VIRTUAL_ENV for this call only: the images point both at the root-owned /opt/venv.
  local -a _env_clear=(-u UV_PYTHON -u VIRTUAL_ENV)

  if [ "$_pinned" -eq 1 ]; then
    # UV_PROJECT_ENVIRONMENT decides where sync installs; --python only picks the interpreter.
    _env_clear+=("UV_PROJECT_ENVIRONMENT=${_venv}")
    info "uv sync target environment: ${_venv}"
  else
    warn "uv sync is UNPINNED; dropping --active and VIRTUAL_ENV so it cannot target a system venv."
    _venv="${UV_PROJECT_ENVIRONMENT:-${PWD}/.venv}"
  fi

  info "uv ${sync_args[*]}"
  env "${_env_clear[@]}" uv "${sync_args[@]}" || return
  uv_reconcile_chain_ort "${_venv}"
}

# uv run without the images' /opt/venv redirections; our own venv is named explicitly for --active.
uv_run() {
  local _venv="${_CURRENT_VENV_PATH:-}"
  if [ -n "${_venv}" ] && [ -x "${_venv}/bin/python" ]; then
    env -u UV_PYTHON "VIRTUAL_ENV=${_venv}" uv run --active "$@"
  else
    env -u UV_PYTHON -u VIRTUAL_ENV uv run "$@"
  fi
}

# uv run re-syncs to the lock and would restore PyPI ORT, so hold sync off; release only our own hold.
_uv_chain_ort_hold_sync() {
  if [ "$1" = hold ] && [ -z "${UV_NO_SYNC:-}" ]; then
    export UV_NO_SYNC=1
    _UV_CHAIN_ORT_NO_SYNC=1
  elif [ "$1" = release ] && [ "${_UV_CHAIN_ORT_NO_SYNC:-0}" = 1 ]; then
    unset UV_NO_SYNC
    _UV_CHAIN_ORT_NO_SYNC=0
  fi
  return 0
}

# ORT distributions in the venv of interpreter $1, from the same census assemble-torch-app.sh uses.
_uv_chain_ort_names() {
  local out
  out="$("$1" -I "${_UV_ORT_CENSUS}" --purge-list 2>&1)" || { printf '%s\n' "${out}"; return 1; }
  printf '%s\n' "${out}" | sed -n 's/^ORT-CENSUS PURGE \([a-z0-9][a-z0-9-]*\)$/\1/p'
}

# Moves the venv's ORT onto the chain wheels. docs/python-ci.md#trap-3--onnx-runtime-comes-from-the-chain-not-pypi
uv_reconcile_chain_ort() {
  local venv="$1" store="${ORT_CHAIN_WHEEL_DIR:-}" gil py names
  local -a drop=() wheels=() installed=()
  py="${venv}/bin/python"
  [ -x "${py}" ] || py="${venv}/Scripts/python.exe"
  _uv_chain_ort_preflight "${store}" "${py}" || return 1
  gil="${store}"
  store="$(_uv_chain_ort_store "${store}" "${py}" "${venv}")"
  if ! names="$(_uv_chain_ort_names "${py}")"; then
    [ -z "${store}" ] || { printf 'ERROR: chain ORT: cannot list %s: %s\n' "${venv}" "${names}" >&2; return 1; }
    warn "chain ORT: ${venv} not inspected; ONNX Runtime provenance unchecked (${names})"
    return 0
  fi
  [ -z "${names}" ] || mapfile -t drop <<< "${names}"
  installed=("${drop[@]}")
  _uv_chain_ort_add_skipped drop
  if [ "${#drop[@]}" -eq 0 ] || [ -z "${store}" ]; then
    _uv_chain_ort_notice "${venv}" "${py}" "${store}" "${drop[@]}"
    return
  fi
  mapfile -t wheels < <(_uv_chain_ort_wheels "${store}" "${gil}")
  if [ "${#wheels[@]}" -eq 0 ]; then
    _uv_chain_ort_no_wheel "${store}" "${gil}" "${drop[*]}"
    return 1
  fi
  _uv_chain_ort_abi_fits "${venv}" "${py}" "${wheels[@]}" || return 1
  info "chain ORT: replacing ${drop[*]} in ${venv} with ${wheels[*]##*/}"
  _uv_chain_ort_uninstall "${py}" "${installed[@]}" || return 1
  uv pip install --python "${py}" --no-index --no-deps --force-reinstall "${wheels[@]}" || {
    printf 'ERROR: chain ORT: %s does not take the chain wheels [%s]\n' "${venv}" "${wheels[*]##*/}" >&2
    return 1
  }
  _uv_chain_ort_prove "${venv}" "${py}" "${store}" || return 1
  _uv_chain_ort_hold_sync hold
}

# <array name>: inside our images the sync leaves the lock's ORT to the chain wheels, since PyPI's lag a new Python by months.
_uv_chain_ort_skip_args() {
  local -n _args="$1"
  local ort
  _UV_CHAIN_ORT_SKIPPED=""
  [ -n "${ORT_CHAIN_WHEEL_DIR:-}" ] && [ -f uv.lock ] || return 0
  for ort in $(sed -n 's/^name = "\(onnxruntime[a-z0-9-]*\)"[[:space:]]*$/\1/p' uv.lock | grep -E '^onnxruntime(-|$)' | sort -u); do
    _args+=(--no-install-package "${ort}")
    _UV_CHAIN_ORT_SKIPPED+="${ort} "
  done
  [ -z "${_UV_CHAIN_ORT_SKIPPED}" ] || info "chain ORT: the sync leaves ${_UV_CHAIN_ORT_SKIPPED% } to the chain wheels"
}

# <array name>: what the sync left out on purpose needs the chain wheels as much as what PyPI installed.
_uv_chain_ort_add_skipped() {
  local -n _drop="$1"
  local skipped
  for skipped in ${_UV_CHAIN_ORT_SKIPPED:-}; do
    [[ " ${_drop[*]} " == *" ${skipped} "* ]] || _drop+=("${skipped}")
  done
}

# <py> <dist>...: removes the PyPI ORT that reached the venv; a skipped one never did.
_uv_chain_ort_uninstall() {
  local py="$1"
  shift
  [ "$#" -eq 0 ] || uv pip uninstall --python "${py}" "$@"
}

# Inside our images (a store is declared) the store, the interpreter and the census must all exist.
_uv_chain_ort_preflight() {
  if [ -n "$1" ] && { [ ! -d "$1" ] || [ ! -x "$2" ] || [ ! -f "${_UV_ORT_CENSUS}" ]; }; then
    printf 'ERROR: chain ORT: need the store %s, the interpreter %s and the census %s\n' "$1" "$2" "${_UV_ORT_CENSUS}" >&2
    return 1
  fi
  return 0
}

# <store> <py> <venv>: a cp3XYt venv inside our images takes the twins (PYTHON_WHEELS_FREE_THREADED), the same chain build, as Windows' Select-UvChainOrtWheelStore does.
_uv_chain_ort_store() {
  # Images built before 2026-10-12 name the twin store PYTHON_WHEELS_CP314T.
  local twins="${PYTHON_WHEELS_FREE_THREADED:-${PYTHON_WHEELS_CP314T:-}}"
  if [ -n "$1" ] && [ -n "${twins}" ] && [ -d "${twins}" ]; then
    case "$(_uv_chain_ort_abi "$2" 2>/dev/null)" in
      cp*t) info "chain ORT: $3 is free-threaded, so it takes the twins in ${twins}" >&2; printf '%s\n' "${twins}"; return 0 ;;
    esac
  fi
  printf '%s\n' "$1"
}

# <store> <GIL store> <dists>: why no store wheel can replace the venv's ORT.
_uv_chain_ort_no_wheel() {
  printf 'ERROR: chain ORT: the store %s holds no onnxruntime wheel for %s\n' "$1" "$3" >&2
  [ "$1" = "$2" ] || printf '  It is the twin store of this free-threaded venv, and holds no twin of an ORT flavour in %s.\n' "$2" >&2
}

# <store> <GIL store>: the store's ORT wheels; of the twins only the flavours the GIL store holds, since one venv takes one core.
_uv_chain_ort_wheels() {
  local w d
  for w in "$1"/onnxruntime[-_]*.whl; do
    [ -f "${w}" ] || continue
    d="${w##*/}"
    if [ "$1" = "$2" ] || compgen -G "$2/${d%%-*}-*.whl" >/dev/null; then printf '%s\n' "${w}"; fi
  done
}

# The wheel ABI tag of interpreter $1 (cp3XY, cp3XYt); rc 1 with its output.
_uv_chain_ort_abi() {
  local abi
  abi="$("$1" -I -c 'import sys, sysconfig; print("cp%d%d%s" % (*sys.version_info[:2], "t" if sysconfig.get_config_var("Py_GIL_DISABLED") else ""))' 2>&1)" || {
    printf '%s\n' "${abi}"
    return 1
  }
  abi="${abi//$'\r'/}"
  printf '%s\n' "${abi##*$'\n'}"
}

# Every store wheel must fit this venv's ABI tag (cp3XY, cp3XYt) before uv touches anything.
_uv_chain_ort_abi_fits() {
  local venv="$1" py="$2" abi w tag bad=""
  shift 2
  abi="$(_uv_chain_ort_abi "${py}")" || {
    printf 'ERROR: chain ORT: cannot read the ABI tag of %s: %s\n' "${py}" "${abi}" >&2
    return 1
  }
  for w in "$@"; do
    tag="${w##*/}"; tag="${tag%.whl}"; tag="${tag%-*}"; tag="${tag##*-}"
    case "${tag}" in "${abi}"|abi3|none) ;; *) bad+=" ${w##*/}" ;; esac
  done
  if [ -z "${bad}" ]; then return 0; fi
  printf 'ERROR: chain ORT: %s is a %s venv, and the chain wheels are built for the image interpreter:%s\n' "${venv}" "${abi}" "${bad}" >&2
  printf '  An ORT project runs its in-image legs on that interpreter: drop this leg or list it in EXPERIMENTAL_PYTHON_VERSIONS.\n' >&2
  return 1
}

# With no ORT dist to purge, nothing may import as ORT either (an unowned copy inside our images).
_uv_chain_ort_unowned() {
  local venv="$1" py="$2" store="$3" out
  out="$("${py}" -I -c 'import importlib.util as u, sys; hits = [p for p in ("onnxruntime", "onnxruntime_genai", "onnxruntime_extensions") if u.find_spec(p)]; print(*hits); sys.exit(1 if hits else 0)' 2>&1)" && return 0
  printf 'ERROR: chain ORT: %s imports ONNX Runtime with no distribution to purge (%s):\n%s\n' "${venv}" "${out//$'\r'/}" \
    "$("${py}" -I "${_UV_ORT_CENSUS}" --check --store "${store}" 2>&1)" >&2
  return 1
}

# The census proves the bytes; the import catches a missing library that the census and ABI check both pass.
_uv_chain_ort_prove() {
  local venv="$1" py="$2" store="$3" out
  out="$("${py}" -I "${_UV_ORT_CENSUS}" --check --store "${store}" 2>&1)" || {
    printf 'ERROR: chain ORT: %s still carries a non-chain ONNX Runtime:\n%s\n' "${venv}" "${out}" >&2
    return 1
  }
  info "${out}"
  out="$("${py}" -I -c 'import sys; print(sys.version); import onnxruntime' 2>&1)" || {
    printf 'ERROR: chain ORT: the chain onnxruntime does not import in %s (the store is built for the image interpreter):\n%s\n' "${venv}" "${out}" >&2
    return 1
  }
  return 0
}

# Nothing to replace: release the hold, or outside our images report what uv resolved. Args: venv py store dists...
_uv_chain_ort_notice() {
  local venv="$1" py="$2" store="$3"
  shift 3
  if [ "$#" -eq 0 ]; then
    [ -z "${store}" ] || _uv_chain_ort_unowned "${venv}" "${py}" "${store}" || return 1
    _uv_chain_ort_hold_sync release
    return 0
  fi
  warn "==== NOTICE: ${venv} runs ONNX Runtime from outside the chain: $* ===="
  warn "  No chain wheel store here (ORT_CHAIN_WHEEL_DIR unset), so it stays as uv resolved it;"
  warn "  inside our images it is reconciled onto the chain wheels or the sync fails."
}

fi
