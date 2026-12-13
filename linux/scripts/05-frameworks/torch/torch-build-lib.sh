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

_torch_select_max_jobs() {
    if [ -n "${MAX_JOBS:-}" ]; then
        printf '%s' "${MAX_JOBS}"
        return 0
    fi

    # Torch's aten TUs peak ~4 GB per cc1plus, so use the heavy profile.
    if declare -F compute_cpp_heavy_jobs >/dev/null 2>&1; then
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
    compiler_cache_launcher_env 2>/dev/null || true
    _tacc_launcher="$(compiler_cache_launcher 2>/dev/null || true)"
    append_cmake_compiler_cache_pin _tacc_ref "${_tacc_launcher}"
    return 0
}

git_clone_ref() {
    local url="$1"
    local ref="$2"
    local dest_dir="$3"
    shift 3

    rm -rf "${dest_dir}"
    git clone "$@" --branch "${ref}" --depth 1 "${url}" "${dest_dir}"
}

# A cross bdist_wheel can drop torch._C; inject the cmake-built one and repack. No-op on a healthy wheel.
_torch_ensure_c_extension() {
    local dist_dir="$1"
    local wheel_path built_c_ext staging suffix triplet pyabi listing dest_name
    local build_torch_dir
    shopt -s nullglob
    local -a wheels=("${dist_dir}"/torch-*.whl)
    shopt -u nullglob
    [ "${#wheels[@]}" -gt 0 ] || return 0
    wheel_path="${wheels[0]}"

    # Read first: `unzip -l | grep -q` dies of SIGPIPE, which pipefail reports as absent.
    if ! listing="$(unzip -l "${wheel_path}" 2>/dev/null)"; then
        warn "cannot list ${wheel_path} (unzip failed); skipping the torch _C extension check"
        return 0
    fi
    # Already carries the top-level compiled extension? nothing to do.
    if grep -qE ' torch/_C[^/]*\.so$' <<<"${listing}"; then
        return 0
    fi

    # cmake links the ABI-mangled name; a literal torch/_C.so never appears. The wheel's own ABI, as the free-threaded twin's tree holds both.
    build_torch_dir="${APP_WHEELHOUSE_BUILD_ROOT}/pytorch/torch"
    pyabi="$(basename "${wheel_path}" | sed -nE 's/.*-cp[0-9]+-cp([0-9]+t?)-.*/\1/p')"
    [ -n "${pyabi}" ] || pyabi="314"
    shopt -s nullglob
    local -a built_c_exts=("${build_torch_dir}"/_C.cpython-"${pyabi}"-*.so)
    shopt -u nullglob
    # nullglob cannot drop a metacharacter-free word, so test the plain name.
    [ ! -f "${build_torch_dir}/_C.so" ] || built_c_exts+=("${build_torch_dir}/_C.so")
    if [ "${#built_c_exts[@]}" -eq 0 ]; then
        warn "torch wheel lacks torch/_C*.so and no cmake-built ${build_torch_dir}/_C*.so exists; import torch WILL fail (missing C extension)"
        return 0
    fi
    built_c_ext="${built_c_exts[0]}"

    # Keep an ABI-mangled name, else synthesise one from the wheel's -cpXYZ- tag.
    dest_name="$(basename "${built_c_ext}")"
    if [ "${dest_name}" = "_C.so" ]; then
        triplet="$(cross_target_triplet 2>/dev/null || echo riscv64-linux-gnu)"
        suffix="cpython-${pyabi}-${triplet}.so"
        dest_name="_C.${suffix}"
    fi

    staging="${APP_WHEELHOUSE_BUILD_ROOT}/torch-cext-repack"
    rm -rf "${staging}"
    mkdir -p "${staging}"
    unzip -q -o "${wheel_path}" -d "${staging}"
    cp "${built_c_ext}" "${staging}/torch/${dest_name}"
    log "Injected missing torch/${dest_name} into $(basename "${wheel_path}") (pytorch ${PYTORCH_REF} cross bdist_wheel dropped the compiled C extension)"

    rm -f "${wheel_path}"
    if ! ( cd "${staging}" && "${BUILD_PYTHON}" -m wheel pack . -d "${dist_dir}" ); then
        warn "wheel pack failed while repackaging the torch _C extension"
        return 1
    fi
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
    # torch only warns when FindPython misses Development.Module, then ships a wheel without torch_python or _C.
    if ! grep -qx -e 'BUILD_PYTHON:BOOL=ON' "${src_dir}/build/CMakeCache.txt" 2>/dev/null; then
        warn "torch: the free-threaded configure turned BUILD_PYTHON off (FindPython found no Development.Module for the target 3.Xt), so the twin has no _C"
        return 1
    fi
    log "torch: the free-threaded pass took $(( $(date +%s) - t0 ))s in the warm tree"
    _torch_ensure_c_extension "${dist_dir}" || return 1
    retag_directory_wheels "${dist_dir}" torch "${wheel_platform}" "${BUILD_PYTHON}"
    ft_twin_store_built "${dist_dir}" "${APP_WHEELHOUSE_FT_DIR}" || return 1
    rm -rf "${venv}" "${dist_dir}"
}
