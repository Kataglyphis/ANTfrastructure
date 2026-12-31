#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck disable=SC1091
if [ -f "${SCRIPT_DIR}/../01-core/modules.sh" ]; then
  source "${SCRIPT_DIR}/../01-core/modules.sh"
elif [ -f "/opt/scripts/core/modules.sh" ]; then
  source "/opt/scripts/core/modules.sh"
else
  echo "Error: modules.sh not found (expected ${SCRIPT_DIR}/../01-core/modules.sh or /opt/scripts/core/modules.sh)" >&2
  exit 1
fi
source_modules_framework "${SCRIPT_DIR}"

source_module common.sh
source_module repos.sh
source_module core.sh
source_module llvm.sh
source_module gcc.sh
source_module vulkan.sh

source_module cross-env.sh
# The CUDA cross target (gpu stage, CROSS_NVIDIA_SBSA=1): tvm-config.sh's _tvm_emit_cuda_cross_args reads it.
source_module cross-cuda.sh
source_module qnn-sdk.sh

# shellcheck disable=SC1091
source "${SCRIPT_DIR}/tvm-detect.sh"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/tvm-config.sh"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/tvm-python.sh"

usage() {
  cat <<'EOF'
Build Apache TVM from source on Ubuntu 24.04.

Usage:
  tvm.sh [options]

Options:
  --workdir DIR        Directory to clone into (default: /opt/src if writable, else $HOME/src)
  --prefix DIR         Install prefix for 'cmake --install' (default: <workdir>/tvm-install)
  --ref REF            Git ref (branch/tag/commit) to checkout (default: main)
  --build-type TYPE    CMake build type (default: Release)
  --llvm-config PATH   Path to llvm-config binary (auto-detect if unset)
  --llvm-dir DIR       Path to LLVM CMake package dir (uses LLVMConfig.cmake)
  --use-vulkan         Enable Vulkan runtime/codegen in TVM (default)
  --clean              Remove build dir before building
  --no-apt             Skip apt dependency installation
  --no-python          Skip Python venv + pip editable install
  -h, --help           Show this help

Environment overrides:
  TVM_WORKDIR, TVM_PREFIX, TVM_REF, TVM_BUILD_TYPE, TVM_LLVM_CONFIG, TVM_LLVM_DIR
  TVM_JOBS (optional override for parallel build jobs)
  TVM_MB_PER_JOB (optional; default: 2000)

Examples:
  ./tvm.sh
  ./tvm.sh --ref v0.23.0
  ./tvm.sh --llvm-config /usr/bin/llvm-config-21
  ./tvm.sh --clean
EOF
}

pick_default_workdir() {
  # Prefer /opt/src (container-friendly) if writable; otherwise use $HOME/src
  if [ -w /opt ] || [ -w /opt/src ] || { mkdir -p /opt/src 2>/dev/null && [ -w /opt/src ]; }; then
    echo "/opt/src"
  else
    echo "${HOME}/src"
  fi
}

install_deps() {
  require_sudo
  detect_system

  # Dockerfile.toolchain provides the compilers and Python; install only TVM's own deps.
  apt_install \
    pkg-config ninja-build \
    libopenblas-dev
}

_tvm_gcc_commands() {
  local -n cc_name="$1" cxx_name="$2"
  cc_name="gcc-${GCC_WANTED}"
  cxx_name="g++-${GCC_WANTED}"
  command -v "$cc_name" >/dev/null 2>&1 || cc_name=gcc
  command -v "$cxx_name" >/dev/null 2>&1 || cxx_name=g++
}

require_toolchain_compilers() {
  local gcc_bin gxx_bin
  _tvm_gcc_commands gcc_bin gxx_bin


  command -v "$gcc_bin" >/dev/null 2>&1 || die "Expected GCC from linux/Dockerfile.toolchain, but '${gcc_bin}' is unavailable"
  command -v "$gxx_bin" >/dev/null 2>&1 || die "Expected G++ from linux/Dockerfile.toolchain, but '${gxx_bin}' is unavailable"

  if [ -n "${CC:-}" ]; then
    command -v "${CC}" >/dev/null 2>&1 || die "CC=${CC} is set but not available"
  fi
  if [ -n "${CXX:-}" ]; then
    command -v "${CXX}" >/dev/null 2>&1 || die "CXX=${CXX} is set but not available"
  fi
}


# main() phase helpers share its locals by dynamic scope: call them only from main(), in its order.
# shellcheck disable=SC2154

# Parse CLI options into main()'s option locals.
parse_tvm_args() {
  # Value options take the next word; the flags below set a fixed value.
  local -A _tvm_value_var=(
    [k--workdir]=workdir [k--prefix]=prefix [k--ref]=ref [k--build-type]=build_type
    [k--llvm-config]=llvm_config [k--llvm-dir]=llvm_dir
  )
  while [ $# -gt 0 ]; do
    if [[ -n "${_tvm_value_var[k$1]+x}" ]]; then
      [ $# -ge 2 ] || die "$1 expects a value"
      printf -v "${_tvm_value_var[k$1]}" '%s' "$2"
      shift 2
      continue
    fi
    case "$1" in
      --use-vulkan|--use-cuda|--use-opencl)
        printf -v "use_${1#--use-}" '%s' 1; shift ;;
      --clean)       do_clean=1; shift ;;
      --no-apt)      do_apt=0; shift ;;
      --no-python)   do_python=0; shift ;;
      -h|--help)     usage; exit 0 ;;
      *) die "Unknown argument: $1" ;;
    esac
  done
}

# Derive parallel jobs + workdir-relative paths; default the install prefix.
resolve_tvm_paths() {
  jobs="$(compute_jobs_with_mem_cap "${requested_jobs}" "${mb_per_job}")"
  mkdir -p "$workdir"
  tvm_dir="$workdir/tvm"
  build_dir="$tvm_dir/build"
  [ -n "$prefix" ] || prefix="$workdir/tvm-install"
}

# Install apt build deps and optionally source a pre-installed Vulkan SDK.
install_tvm_deps_phase() {
  if [ "$do_apt" -ne 1 ]; then
    log "Skipping apt dependency installation (--no-apt)"
    return 0
  fi
  log "Installing build dependencies via apt"
  install_deps
  # If a Vulkan SDK is already installed, source it and avoid extra apt installs.
  if [ "$use_vulkan" -eq 1 ] && try_source_vulkan_env; then
    log "Detected Vulkan SDK under ${VULKAN_PREFIX:-/opt/vulkan}; sourced setup-env.sh"
  fi
}

# Submodules refresh on a fresh clone or when the checkout moved.
fetch_tvm_source() {
  local _tvm_cloned=0
  # The fallback clone leaves submodules empty, and a TVM_COMMIT at the branch head does not move HEAD.
  local _tvm_needs_submodules=0
  # TVM_COMMIT beats the tag: tags move, and TVM is a compiler whose output ships.
  local _tvm_want="${TVM_COMMIT:-$ref}"
  if [ ! -d "$tvm_dir/.git" ]; then
    log "Cloning TVM into $tvm_dir at ${_tvm_want}"
    if git clone --depth 1 --branch "${ref}" --recursive https://github.com/apache/tvm.git "$tvm_dir" 2>/dev/null \
       && [ -z "${TVM_COMMIT:-}" ]; then
      _tvm_cloned=1
    else
      # commit pin, or the tag-clone failed: full-init then pin below
      rm -rf "$tvm_dir"
      git clone https://github.com/apache/tvm.git "$tvm_dir"
      _tvm_cloned=1
      _tvm_needs_submodules=1
    fi
  fi

  local _curr_ref; _curr_ref="$(git -C "$tvm_dir" rev-parse HEAD 2>/dev/null || true)"
  log "Fetching + checking out ref: ${_tvm_want}"
  fetch_repository_ref_best_effort "$tvm_dir" "${_tvm_want}"
  git -C "$tvm_dir" checkout "${_tvm_want}"
  if [ "$_tvm_cloned" -eq 0 ] || [ "$_tvm_needs_submodules" -eq 1 ] \
     || [ "$_curr_ref" != "$(git -C "$tvm_dir" rev-parse HEAD 2>/dev/null || true)" ]; then
    git -C "$tvm_dir" submodule update --init --recursive
  fi
}

# NumPy 2.6 scalars reach TVM as tensors without it, so no model compiles. See docs/upstream-patches-ml-evidence.md § 179
patch_tvm_ffi() {
  local ffi_dir="${tvm_dir}/3rdparty/tvm-ffi" patches="${SCRIPT_DIR}/../patches/tvm-ffi" core_dir="${SCRIPT_DIR}/../core" patch
  [ -d "${patches}" ] || patches="${SCRIPT_DIR}/../../../shared/upstream/tvm-ffi/patches"
  [ -d "${core_dir}" ] || core_dir="${SCRIPT_DIR}/../01-core"
  # git skips a patch without a word when the folder is no checkout of its own.
  [ -e "${ffi_dir}/.git" ] || die "TVM: ${ffi_dir} is no git checkout, so its patches cannot be applied"
  for patch in "${patches}"/*.patch; do
    bash "${core_dir}/apply-patch.sh" "${patch}" "${ffi_dir}" || die "TVM: $(basename "${patch}") does not fit the tvm-ffi that TVM pins"
  done
  # setuptools-scm dates the version of a changed tree, and both ffi wheels must carry the same one.
  git -C "${ffi_dir}" diff --name-only | git -C "${ffi_dir}" update-index --assume-unchanged --stdin
}

# Sets llvm_config/llvm_dir/llvm_cmake_value/llvm_ignore_paths; a CMake package wins over llvm-config.
resolve_tvm_llvm() {
  [ -n "$llvm_config" ] || llvm_config="$(detect_llvm_config)"
  [ -z "$llvm_dir" ] || llvm_dir="$(normalize_llvm_cmake_dir "$llvm_dir")"

  if cross_build_is_active; then
    [ -n "$llvm_dir" ] || llvm_dir="$(detect_cross_llvm_cmake_dir)"
  else
    # Not llvm-config-<major>: on amd64 that is apt's bootstrap LLVM, which the image does not carry.
    [ -n "$llvm_dir" ] || llvm_dir="$(detect_native_llvm_cmake_dir)"
  fi
  if [ -n "$llvm_dir" ]; then
    llvm_dir="$(normalize_llvm_cmake_dir "$llvm_dir")"
    validate_detected_llvm_cmake_package "$llvm_dir"
    # patch_tvm_findllvm_dylib_fallback keeps FindLLVM from running this package's llvm-config.
    log "Using LLVM CMake package: $llvm_dir"
    llvm_cmake_value="ON"
  else
    llvm_config="$(sanitize_llvm_config_for_target "$llvm_config")"
  fi

  if [ -n "$llvm_dir" ] && cross_build_is_active; then
    llvm_ignore_paths="$(detect_vulkan_llvm_cmake_ignore_paths)"
    [ -z "${llvm_ignore_paths}" ] || log "Ignoring Vulkan LLVM CMake packages: ${llvm_ignore_paths}"
  fi

  # Finalize llvm_cmake_value when a CMake package dir was not selected above.
  if [ -n "$llvm_dir" ]; then
    return 0
  elif [ -z "$llvm_config" ]; then
    log "llvm-config not found; continuing without LLVM (some TVM features will be disabled)"
  else
    log "Using LLVM: $llvm_config --link-static"
    llvm_cmake_value="$llvm_config --link-static"
  fi
}

# GCC by default. Sets desired_cc/desired_cxx.
select_tvm_compilers() {
  local gcc_bin gxx_bin
  _tvm_gcc_commands gcc_bin gxx_bin

  desired_cc="$(command -v "${CC:-$gcc_bin}" 2>/dev/null || echo "${CC:-$gcc_bin}")"
  desired_cxx="$(command -v "${CXX:-$gxx_bin}" 2>/dev/null || echo "${CXX:-$gxx_bin}")"
}

# Cross builds need vulkan.sh's target libvulkan, else Vulkan goes off; native uses the SDK env.
resolve_tvm_vulkan() {
  [ "$use_vulkan" -eq 1 ] || return 0
  cross_build_is_active || return 0

  local lib
  lib="$(detect_vulkan_library || true)"
  if [ -z "$lib" ] || [ ! -r "$lib" ]; then
    log "No target-arch libvulkan found for cross build; disabling Vulkan (USE_VULKAN=OFF)."
    use_vulkan=0
    return 0
  fi

  if ! elf_matches_target "$lib"; then
    log "libvulkan ${lib} ELF arch does not match target; disabling Vulkan (USE_VULKAN=OFF)."
    use_vulkan=0
    return 0
  fi

  vulkan_library="$lib"
  local archroot
  archroot="$(dirname "$(dirname "$lib")")"
  [ -d "${archroot}/include" ] && vulkan_include="${archroot}/include"
  log "Using target Vulkan loader: ${vulkan_library} (include: ${vulkan_include:-default})"
}

# Drops a SPIRV-Tools library whose ELF arch is not the target's: SDK libs may be x86_64-only.
resolve_tvm_spirv_tools() {
  [ "$use_vulkan" -eq 1 ] || return 0

  spirv_tools_lib="$(detect_spirv_tools_library || true)"

  if [ -n "$spirv_tools_lib" ] && [ -f "$spirv_tools_lib" ] && ! elf_matches_target "$spirv_tools_lib"; then
    log "SPIRV-Tools library ${spirv_tools_lib} ELF arch does not match target; building Vulkan without SPIRV-Tools."
    spirv_tools_lib=""
  fi

  if [ -z "$spirv_tools_lib" ]; then
    log "Vulkan enabled without SPIRV-Tools library; TVM will use Vulkan without SPIRV assembly support."
  elif ! is_under_opt_vulkan "$spirv_tools_lib"; then
    die "Vulkan enabled but SPIRV-Tools library resolved outside /opt/vulkan ($spirv_tools_lib). Only /opt/vulkan is allowed."
  fi
}

# Both native and wheel configures consume this driver's resolved SDK and compiler state.
append_tvm_resolved_cmake_args() {
  append_tvm_cmake_args \
    --out "$1" \
    --python-module "$2" \
    --build-type "$build_type" \
    --cc "$desired_cc" \
    --cxx "$desired_cxx" \
    --llvm-cmake-value "$llvm_cmake_value" \
    --llvm-dir "$llvm_dir" \
    --llvm-ignore-paths "$llvm_ignore_paths" \
    --use-vulkan "$use_vulkan" \
    --use-cuda "$use_cuda" \
    --use-opencl "$use_opencl" \
    --spirv-tools-lib "$spirv_tools_lib" \
    --cross-link-flags "$cross_link_flags" \
    --vulkan-library "$vulkan_library" \
    --vulkan-include "$vulkan_include"
}

# Assemble the CMake args (incl. cross link flags + SPIRV-Tools) and configure.
configure_tvm_cmake() {
  log "Configuring CMake (type=$build_type)"
  local cmake_args=(
    -G Ninja
    -DCMAKE_INSTALL_PREFIX="$prefix"
  )
  # No `local`: assign into main()'s cross_link_flags so the wheel path sees it too.
  cross_link_flags=""
  if cross_build_is_active; then
    cross_link_flags="$(cross_linker_search_flags || true)"
  fi

  resolve_tvm_vulkan
  resolve_tvm_spirv_tools

  append_tvm_resolved_cmake_args cmake_args OFF

  # pipefail keeps a failed configure fatal; the log holds TVM_LLVM_VERSION, the proof of the LLVM found.
  local configure_log="${build_dir}/cmake-configure.log"
  cmake -S "$tvm_dir" -B "$build_dir" "${cmake_args[@]}" 2>&1 | tee "$configure_log"

  [ "$llvm_cmake_value" = "OFF" ] || assert_tvm_llvm_version_matches_pin "$configure_log"
}

# <out-var> <relative-file> <marker> <what>: names a TVM source file and returns 1 when it already carries the marker.
_tvm_source_unpatched() {
  local -n _tvm_source_out="$1"
  _tvm_source_out="${tvm_dir}/$2"
  [ -f "${_tvm_source_out}" ] || die "TVM $2 not found at ${_tvm_source_out}"
  if grep -q -e "$3" "${_tvm_source_out}"; then
    log "TVM $2 already patched for $4"
    return 1
  fi
  return 0
}

# <file> <anchor-line> <marker> <line...>: inserts the lines after the one exact anchor, or dies.
_tvm_insert_after_anchor() {
  local file="$1" anchor="$2" marker="$3"
  shift 3
  [ "$(grep -c -x -F -e "$anchor" "$file" || true)" = 1 ] \
    || die "TVM ${file##*/}: expected one line '${anchor}' (TVM ${ref} layout changed?)"
  printf '%s\n' "$@" > "${file}.insert" || die "Failed to stage the TVM ${file##*/} patch"
  awk -v anchor="$anchor" -v insert="${file}.insert" \
    '{ print } $0 == anchor { while ((getline line < insert) > 0) print line }' "$file" > "${file}.patched" \
    || die "Failed to patch TVM ${file##*/}"
  mv "${file}.patched" "$file"
  rm -f "${file}.insert"
  grep -q -e "$marker" "$file" || die "Failed to patch TVM ${file##*/}"
  return 0
}

# A dylib LLVM package leaves LLVM_LIBS empty and FindLLVM runs the target llvm-config; link the LLVM target.
patch_tvm_findllvm_dylib_fallback() {
  local findllvm
  _tvm_source_unpatched findllvm cmake/utils/FindLLVM.cmake 'cross-dylib fallback' 'the dylib fallback' || return 0
  grep -q 'set(LLVM_CONFIG .*llvm-config")' "$findllvm" \
    || die "TVM FindLLVM.cmake: expected llvm-config fallback line not found (TVM ${ref} layout changed?)"
  sed -i \
    -e 's|.*message(STATUS "Fall back to using llvm-config").*|      message(STATUS "cross-dylib fallback: linking imported LLVM dylib target")|' \
    -e 's|.*set(LLVM_CONFIG .*llvm-config").*|      set(LLVM_LIBS LLVM) # cross-dylib fallback: link imported dylib, do not exec target llvm-config|' \
    "$findllvm"
  grep -q 'cross-dylib fallback' "$findllvm" || die "Failed to patch TVM FindLLVM.cmake"
  log "Patched TVM FindLLVM.cmake: link imported LLVM dylib target when components resolve empty"
}

# A shared LLVM lets another process-wide LLVM interpose its data; see docs/linux-cross-builds.md#tvm-links-a-private-static-llvm
patch_tvm_findllvm_private_static() {
  local findllvm
  _tvm_source_unpatched findllvm cmake/utils/FindLLVM.cmake 'private static LLVM' 'a private static LLVM' || return 0
  _tvm_insert_after_anchor "$findllvm" '    llvm_map_components_to_libnames(LLVM_LIBS "all")' 'private static LLVM' \
    '    # private static LLVM: an installed package maps "all" to nothing, so pick its static targets' \
    '    if(NOT LLVM_LIBS)' \
    '      set(LLVM_LIBS ${LLVM_AVAILABLE_LIBS})' \
    '    endif()' \
    '    set(_tvm_llvm_static "")' \
    '    foreach(_tvm_llvm_lib IN LISTS LLVM_LIBS)' \
    '      if(TARGET ${_tvm_llvm_lib})' \
    '        get_target_property(_tvm_llvm_type ${_tvm_llvm_lib} TYPE)' \
    '        if(_tvm_llvm_type STREQUAL "STATIC_LIBRARY")' \
    '          list(APPEND _tvm_llvm_static ${_tvm_llvm_lib})' \
    '        endif()' \
    '      endif()' \
    '    endforeach()' \
    '    set(LLVM_LIBS ${_tvm_llvm_static})'
  log "Patched TVM FindLLVM.cmake: link only the static LLVM targets"
}

# Inline LLVM members instantiated in TVM's own objects stay exported despite the hidden archives.
patch_tvm_compiler_llvm_symbols_local() {
  local cmakelists
  _tvm_source_unpatched cmakelists CMakeLists.txt 'private-llvm.map' 'local llvm:: symbols' || return 0
  printf '%s\n' '{' '  local: _ZN4llvm*; _ZNK4llvm*;' '};' > "${tvm_dir}/private-llvm.map"
  _tvm_insert_after_anchor "$cmakelists" 'set_property(TARGET tvm_compiler APPEND PROPERTY LINK_OPTIONS "${TVM_VISIBILITY_FLAG}")' 'private-llvm.map' \
    'set_property(TARGET tvm_compiler APPEND PROPERTY LINK_OPTIONS "-Wl,--version-script=${CMAKE_CURRENT_SOURCE_DIR}/private-llvm.map")'
  log "Patched TVM CMakeLists.txt: libtvm_compiler keeps its llvm:: symbols local"
}

# <libtvm_compiler.so>: fails unless LLVM is linked in statically and none of it is exported.
assert_tvm_private_llvm() {
  local lib="$1" dynamic symbols exported
  [ -f "$lib" ] || die "TVM private LLVM: ${lib} was not built"
  dynamic="$(readelf -d -W "$lib")" || die "TVM private LLVM: readelf -d failed on ${lib}"
  symbols="$(readelf --dyn-syms -W "$lib")" || die "TVM private LLVM: readelf --dyn-syms failed on ${lib}"
  case "$dynamic" in
    *'Shared library: [libLLVM'*) die "TVM private LLVM: ${lib} needs a shared libLLVM" ;;
  esac
  exported="$(printf '%s\n' "$symbols" | awk '$7 != "UND" && $8 ~ /^_ZN4llvm/ { print $8 }')"
  [ -z "$exported" ] || die "TVM private LLVM: ${lib} exports $(printf '%s\n' "$exported" | wc -l) llvm:: symbol(s): $(printf '%s\n' "$exported" | head -n 20 | tr '\n' ' ')"
  log "TVM private LLVM: ${lib} links LLVM statically and exports none of it"
  return 0
}

# No LLVM 23 patch here: versions.env's TVM_COMMIT pins v0.27.0, which carries the guards.

main() {
  # Operator knobs from the header: their defaults live here, next to the readers.
  : "${TVM_WORKDIR:=$(pick_default_workdir)}"
  : "${TVM_PREFIX:=}"
  : "${TVM_JOBS:=}"
  : "${TVM_MB_PER_JOB:=2000}"
  # Option locals (populated by parse_tvm_args).
  local workdir; workdir="${TVM_WORKDIR}"
  local ref="${TVM_REF:?tvm.sh: TVM_REF unset}"
  local build_type="${TVM_BUILD_TYPE:-Release}"
  local llvm_config="${TVM_LLVM_CONFIG:-}"
  local llvm_dir="${TVM_LLVM_DIR:-}"
  local llvm_ignore_paths=""
  local prefix="${TVM_PREFIX}"
  local use_vulkan="${TVM_USE_VULKAN:-1}"
  local use_cuda="${TVM_USE_CUDA:-0}"
  local use_opencl="${TVM_USE_OPENCL:-0}"
  local requested_jobs="${TVM_JOBS}"
  local mb_per_job="${TVM_MB_PER_JOB}"
  local llvm_cmake_value="OFF"
  local do_clean=0
  local do_apt=1
  local do_python=1
  # Derived locals declared here so the phase helpers assign into main()'s scope.
  local jobs="" tvm_dir="" build_dir=""
  local desired_cc="" desired_cxx="" spirv_tools_lib=""
  # Cross Vulkan loader/headers resolved by resolve_tvm_vulkan (target arch dir).
  local vulkan_library="" vulkan_include=""
  # Set by configure_tvm_cmake and read by tvm_build_wheel, both via dynamic scope.
  local cross_link_flags=""

  parse_tvm_args "$@"
  resolve_tvm_paths

  if cross_build_is_active; then
    setup_linux_cross_env
  fi

  install_tvm_deps_phase
  require_toolchain_compilers
  fetch_tvm_source
  patch_tvm_ffi
  patch_tvm_findllvm_dylib_fallback
  patch_tvm_findllvm_private_static
  patch_tvm_compiler_llvm_symbols_local
  resolve_tvm_llvm

  if [ "$do_clean" -eq 1 ]; then
    log "Cleaning build directory: $build_dir"
    rm -rf "$build_dir"
  fi
  mkdir -p "$build_dir"

  select_tvm_compilers
  configure_tvm_cmake

  log "Building TVM (jobs=$jobs, mb_per_job=$mb_per_job)"
  cmake --build "$build_dir" --parallel "$jobs"
  [ "$llvm_cmake_value" = "OFF" ] || assert_tvm_private_llvm "$build_dir/lib/libtvm_compiler.so"

  log "Installing TVM to $prefix"
  cmake --install "$build_dir"

  # QNN runtime staging (backlog QNN-LINUX, mirrors Windows build-tvm #121).
  if [ -n "${TVM_QNN_HOME:-}" ]; then
    log "Staging QNN backend libs beside the TVM install ($prefix)"
    stage_qnn_runtime "${TVM_QNN_HOME}" "$prefix"
  fi

  if [ "$do_python" -eq 1 ]; then
    tvm_build_wheel
  else
    log "Skipping Python setup (--no-python)"
  fi

  log "Done. Build dir: $build_dir"
  log "Install prefix: $prefix"
}

main "$@"
