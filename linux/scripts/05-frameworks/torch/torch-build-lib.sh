#!/usr/bin/env bash
# The torch source builds' shared half, sourced by build-app-wheelhouse.sh (riscv64 cross) and build-torch-rocm-wheels.sh (amd64 ROCm).

if [ -f /opt/scripts/core/cross-env.sh ]; then
    # shellcheck disable=SC1091
    source /opt/scripts/core/cross-env.sh
fi

# common.sh brings shell_quote_args, which cross-env.sh does not source; top level, so their declarations stay global.
for _core_leaf in common.sh qnn-sdk.sh cmake-cache-linker.sh downloads.sh; do
    for _core_file in \
        "/opt/scripts/core/${_core_leaf}" \
        "$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)/../../01-core/${_core_leaf}"; do
        if [ -f "${_core_file}" ]; then
            # shellcheck disable=SC1090,SC1091
            source "${_core_file}"
            break
        fi
    done
done
unset _core_leaf _core_file

# The free-threaded twin helpers sit two levels up in the repo and in the RUN's per-file mount alike; a missing one fails the twin pass.
_ftw="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)/../../03-media/free-threaded-wheels.sh"
if [ -f "${_ftw}" ]; then
    # shellcheck source=../../03-media/free-threaded-wheels.sh
    source "${_ftw}"
fi
unset _ftw

# versions.env directly: the media stages run these builds outside the orchestrator.
for _lvf in \
    "/opt/scripts/core/load-versions-env.sh" \
    "$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)/../../01-core/load-versions-env.sh"; do
    if [ -f "${_lvf}" ]; then
        # shellcheck source=../../01-core/load-versions-env.sh
        source "${_lvf}"
        break
    fi
done
unset _lvf
for _evf in \
    "/opt/scripts/core/versions.env" \
    "$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)/../../01-core/versions.env"; do
    if [ -f "${_evf}" ]; then
        # Not `set -a; source`: load_versions_env keeps orchestrator-forwarded values.
        load_versions_env "${_evf}"
        break
    fi
done
unset _evf

# [MB per job]: an explicit MAX_JOBS, else the jobs this memory estimate allows, torch's own by default.
_torch_select_max_jobs() {
    if [ -n "${MAX_JOBS:-}" ]; then
        printf '%s' "${MAX_JOBS}"
        return 0
    fi

    # Torch's aten TUs peak ~4 GB per cc1plus, so use the heavy profile.
    if [ -n "${1:-}" ] && declare -F compute_jobs_with_mem_cap >/dev/null 2>&1; then
        compute_jobs_with_mem_cap "" "$1"
    elif declare -F compute_cpp_heavy_jobs >/dev/null 2>&1; then
        compute_cpp_heavy_jobs ""
    elif declare -F compute_jobs_with_mem_cap >/dev/null 2>&1; then
        compute_jobs_with_mem_cap "" 4096
    else
        nproc
    fi
}

parse_wheel_version() {
    local wheel_path="$1"
    local package_name="$2"
    local wheel_basename=""

    wheel_basename="$(basename "${wheel_path}")"
    wheel_basename="${wheel_basename%.whl}"
    wheel_basename="${wheel_basename#${package_name}-}"
    wheel_basename="${wheel_basename%%-cp*}"
    printf '%s' "${wheel_basename}"
}

# <torch|torchvision> <dest>: a release tag is upstream's tarball checked against versions.env; any other ref is a git clone of that ref.
torch_fetch_source() {
    local component="$1" dest="$2" ref url sha mode archive
    case "${component}" in
        torch)
            ref="${PYTORCH_REF:?resolve_torch_source_refs first}" mode=file
            url="https://github.com/pytorch/pytorch/releases/download/${ref}/pytorch-${ref}.tar.gz" ;;
        torchvision)
            ref="${TORCHVISION_REF:?resolve_torch_source_refs first}" mode=stream
            url="https://github.com/pytorch/vision/archive/refs/tags/${ref}.tar.gz" ;;
        *) return 2 ;;
    esac
    rm -rf "${dest}"
    if [[ ! "${ref}" =~ ^v[0-9]+\.[0-9]+ ]]; then
        case "${component}" in
            torch) git_clone_ref https://github.com/pytorch/pytorch.git "${ref}" "${dest}" --recursive --shallow-submodules ;;
            torchvision) git_clone_ref https://github.com/pytorch/vision.git "${ref}" "${dest}" ;;
        esac
        return $?
    fi
    # resolve_torch_source_refs refuses a release ref apart from its version, so the pin's sha256 is this tarball's.
    case "${component}" in
        torch) sha="${PYTORCH_SOURCE_SHA256:?PYTORCH_SOURCE_SHA256 unset: versions.env pins the torch source tarball}" ;;
        torchvision) sha="${TORCHVISION_SOURCE_SHA256:?TORCHVISION_SOURCE_SHA256 unset: versions.env pins the vision source tarball}" ;;
    esac
    archive="$(mktemp "${TMPDIR:-/tmp}/${component}-src.XXXXXX.tar.gz")" || return 1
    if ! download_verified_file "${url}" "${sha}" "${archive}" "${mode}"; then
        rm -f "${archive}"
        return 1
    fi
    # Root in a rootless build cannot chown to the tarball's unmapped uids.
    mkdir -p "${dest}" && tar --no-same-owner -xzf "${archive}" -C "${dest}" --strip-components=1
    local rc=$?
    rm -f "${archive}"
    return "${rc}"
}

# <array name>: the C and C++ compiler cache both torch builds take, so the multi-hour aten compile hits; no launcher builds plain.
torch_append_compiler_cache_args() {
    local -n _tacc_ref="$1"
    local _tacc_launcher
    compiler_cache_launcher_env || return $?
    _tacc_launcher="$(compiler_cache_launcher)" || return $?
    append_cmake_compiler_cache_pin _tacc_ref "${_tacc_launcher}"
}

git_clone_ref() {
    local url="$1"
    local ref="$2"
    local dest_dir="$3"
    shift 3

    rm -rf "${dest_dir}"
    git clone "$@" --branch "${ref}" --depth 1 "${url}" "${dest_dir}"
}

# A wheel without its ABI-tagged torch/_C fails here: PyTorch 2.15 names it from the target SOABI itself, so nothing is injected.
_torch_require_c_extension() {
    local dist_dir="$1" wheel_path listing pyabi
    shopt -s nullglob
    local -a wheels=("${dist_dir}"/torch-*.whl)
    shopt -u nullglob
    [ "${#wheels[@]}" -gt 0 ] || return 0
    wheel_path="${wheels[0]}"
    pyabi="$(basename "${wheel_path}" | sed -nE 's/.*-cp[0-9]+-cp([0-9]+t?)-.*/\1/p')"
    if [ -z "${pyabi}" ]; then
        warn "$(basename "${wheel_path}") carries no -cpXY-cpXY- tag; cannot tell which torch/_C it needs"
        return 1
    fi
    # Read first: `unzip -l | grep -q` dies of SIGPIPE, which pipefail reports as absent.
    if ! listing="$(unzip -l "${wheel_path}" 2>&1)"; then
        warn "cannot list ${wheel_path}: ${listing}"
        return 1
    fi
    if grep -qE " torch/_C\.cpython-${pyabi}-[^/]*\.so$" <<<"${listing}"; then
        return 0
    fi
    warn "$(basename "${wheel_path}") has no torch/_C.cpython-${pyabi}-*.so, so import torch fails: a torch before 2.15.0 drops it on a cross build"
    return 1
}

# torch still turns BUILD_PYTHON off with only a warning when FindPython misses Development.Module, and ships no torch_python or _C.
# shellcheck disable=SC2154  # src_dir is the caller's, through dynamic scope
_torch_require_build_python() {
    if grep -qx -e 'BUILD_PYTHON:BOOL=ON' "${src_dir}/build/CMakeCache.txt" 2>/dev/null; then
        return 0
    fi
    warn "torch: $1 turned BUILD_PYTHON off (FindPython found no Development.Module for the target Python), so the wheel has no _C"
    return 1
}

# Both builds' phases read component-local state through Bash dynamic scope.
# shellcheck disable=SC2154

# The build venv's own executors, no isolation: scikit-build-core drives torch and vision alike.
_wheelhouse_build_pip_wheel() {
    "${BUILD_PYTHON}" -m pip install --quiet --disable-pip-version-check \
        "scikit-build-core>=1.0" "setuptools>=77.0.0,<82" numpy "packaging>=24.2" pyyaml || return $?
    "${BUILD_PYTHON}" -m pip wheel --no-build-isolation --no-deps \
        --wheel-dir "${dist_dir}" .
}

_wheelhouse_start_twin() {
    local component="$1" venv="$2"
    shift 2
    declare -F ft_twin_start >/dev/null || { warn "${component}: free-threaded-wheels.sh is not mounted; its RUN needs the per-file mount"; return 2; }
    ft_twin_start "${component}" "${venv}" "${BUILD_PYTHON}" pip setuptools wheel numpy "$@" || return $?
    t0="$(date +%s)"
}

# The FT_TORCH_TWIN twin: the warm tree again on a free-threaded venv, through the caller's _torch_cmake_args and _torch_run_setup_py.
# shellcheck disable=SC2034,SC2154
_torch_build_free_threaded_wheel() {
    local venv="${APP_WHEELHOUSE_BUILD_ROOT}/torch-ft-venv" t0
    _wheelhouse_start_twin torch "${venv}" packaging pyyaml typing-extensions six \
        || { [ $? -eq 1 ] && return 0; return 1; }
    local BUILD_PYTHON="${venv}/bin/python" dist_dir="${APP_WHEELHOUSE_BUILD_ROOT}/dist-torch-free-threaded"
    local python_sysconfig_export cmake_args_string ft_include="${FT_TARGET_INCLUDE:-}" ft_library="${FT_TARGET_LIBRARY:-}"
    if [ -z "${ft_include}" ]; then
        ft_include="$("${BUILD_PYTHON}" -I -c 'import sysconfig; print(sysconfig.get_paths()["include"])')" || return 1
    fi
    local CROSS_PYTHON_INCLUDE_DIR="${ft_include}" CROSS_PYTHON_LIBRARY="${ft_library}"
    local -a cmake_args=()
    python_sysconfig_export="$(ft_target_env)"
    # Built afresh, not the GIL pass's string plus overrides: its -DPYTHON_INCLUDE_DIR heads torch_python's include path (CON79 1b).
    _torch_cmake_args cmake_args
    # On the command line: the toolchain file's CACHE sets cannot move the GIL pass's cached Python, nor its FindPython results.
    cmake_args+=("-U" "_Python*" "-U" "Python_NumPy*" "-U" "Python3_NumPy*"
        # scikit-build-core's -C init cache sets FIND_ABI for a 3.Xt interpreter, and CMake 4.4.5's cross FindPython then finds no Development.Module.
        "-U" "Python_FIND_ABI" "-U" "Python3_FIND_ABI"
        "-DPython_INCLUDE_DIR=${ft_include}" "-DPython3_INCLUDE_DIRS=${ft_include}" ${ft_library:+"-DPython_LIBRARY=${ft_library}"})
    cmake_args_string="$(shell_quote_args "${cmake_args[@]}")"
    rm -rf "${dist_dir}"; mkdir -p "${dist_dir}"
    # The GIL pass's module would otherwise ride into the twin, as IREE's did.
    rm -f "${src_dir}"/torch/_C.cpython-*.so
    if ! _torch_run_setup_py; then
        warn "torch: the free-threaded pass over ${src_dir} failed"
        return 1
    fi
    _torch_require_build_python "the free-threaded configure" || return 1
    log "torch: the free-threaded pass took $(( $(date +%s) - t0 ))s in the warm tree"
    _torch_require_c_extension "${dist_dir}" || return 1
    retag_directory_wheels "${dist_dir}" torch "${wheel_platform}" "${BUILD_PYTHON}"
    ft_twin_store_built "${dist_dir}" "${APP_WHEELHOUSE_FT_DIR}" || return 1
    rm -rf "${venv}" "${dist_dir}"
}
