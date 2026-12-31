#!/usr/bin/env bash
# llvm.sh - LLVM/Clang toolchain source-only helper.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  echo "This script is meant to be sourced, not executed" >&2
  exit 1
fi
set -euo pipefail

: "${LLVM_INSTALL_PROFILE:=minimal}"

llvm_build_script() {
  local script_dir candidate
  script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  for candidate in "${script_dir}/build-clang.sh" /opt/scripts/toolchain/build-clang.sh; do
    if [ -f "${candidate}" ]; then
      printf '%s' "${candidate}"
      return 0
    fi
  done
  return 1
}

build_llvm_clang_from_source() {
  local builder
  local -a args=(--version "${CLANG_WANTED}" --ccache)

  builder="$(llvm_build_script)" || die "LLVM source build script not found"
  [ -n "${LLVM_RELEASE:-}" ] && args+=(--release "${LLVM_RELEASE}")

  log "apt.llvm.org does not publish LLVM ${CLANG_WANTED} for Ubuntu ${DISTRO}; building from source"
  chmod +x "${builder}" || true
  bash "${builder}" "${args[@]}"
}

# Cross wrappers cannot mix apt drivers with the source LLVM loader winner.
llvm_selected_host_tool() {
  local base="$1" candidate=""
  local source_prefix
  source_prefix="/opt/llvm-target-$(build_arch_oci)" || return $?
  if [ -e "${source_prefix}" ] || [ -L "${source_prefix}" ]; then
    candidate="${source_prefix}/bin/${base}"
    [ -x "${candidate}" ] || return 1
    printf '%s' "${candidate}"
    return 0
  fi
  for candidate in "${base}-${CLANG_WANTED}" "${base}"; do
    command -v "${candidate}" >/dev/null 2>&1 || continue
    command -v "${candidate}"
    return 0
  done
  return 1
}

llvm_selected_host_clang() { llvm_selected_host_tool clang; }
llvm_selected_host_clangxx() { llvm_selected_host_tool clang++; }

register_versioned_llvm_binaries() {
  local full base tool

  # Every /usr/bin/*-${CLANG_WANTED} becomes the chosen alternative.
  for full in /usr/bin/*-"${CLANG_WANTED}"; do
    [ -e "$full" ] || continue

    base="$(basename "$full")"
    tool="${base%-${CLANG_WANTED}}"

    alt_install_and_set "${tool}" "/usr/bin/${tool}" "$full" 100
  done
}

# Per-target callback; host_clang, host_clangxx and gcc_prefix come from the caller by dynamic scope.
_llvm_install_cross_clang_wrapper() {
  local target_label="$1"
  local triplet sysroot wrapper _pair _name _bin

  triplet="$(arch_deb_multiarch_triplet_for "$target_label")" || return 0
  # Debian linker scripts already name absolute target paths below the filesystem root.
  sysroot="/"
  if [ "${target_label}" != "$(build_arch_oci)" ]; then
    [ -d "/usr/${triplet}" ] || {
      die "Expected cross target tree not found for ${target_label}: /usr/${triplet}"
      return 1
    }
  fi

  for _pair in "clang:${host_clang}" "clang++:${host_clangxx}"; do
    _name="${_pair%%:*}"; _bin="${_pair#*:}"
    wrapper="/usr/local/bin/${_name}-${target_label}"
    cat > "${wrapper}" <<EOF
#!/usr/bin/env bash
exec "${_bin}" --target=${triplet} --sysroot=${sysroot} --gcc-toolchain=${gcc_prefix} "\$@"
EOF
    chmod +x "${wrapper}"
    log "Installed LLVM wrapper: $(basename "${wrapper}")"
  done
}

install_cross_clang_wrappers() {
  local targets_raw="${CROSS_TARGETS:-amd64,arm64,riscv64}"
  local gcc_prefix host_clang host_clangxx

  cross_mode_requested || return 0

  host_clang="$(llvm_selected_host_clang)" || die "Host clang is unavailable"
  host_clangxx="$(llvm_selected_host_clangxx)" || die "Host clang++ is unavailable"
  targets_raw="$(arch_list_csv_normalize "${targets_raw}")" || die "Unsupported LLVM cross target list: ${targets_raw}"

  gcc_prefix="$(gcc_toolchain_prefix 2>/dev/null || true)"
  [ -d "${gcc_prefix}" ] || gcc_prefix="/usr"

  # amd64 is included (its wrapper targets sysroot "/").
  for_each_cross_target _llvm_install_cross_clang_wrapper --include-amd64 "${targets_raw}"
}

# Mapping lives in 01-core/arch-mapping.sh (loaded via common.sh).
llvm_cross_backend() {
  arch_to_llvm_target "$1" 2>/dev/null
}

# Every tree gets WebAssembly, for TVM's browser models; native HIP builds need AMDGPU beside the CPU backends.
llvm_cross_build_backends() {
  local target="$1" host targets backend result=""
  host="$(build_arch_oci)" || return $?
  if [ "${target}" != "${host}" ]; then
    backend="$(llvm_cross_backend "${target}")" || return $?
    printf '%s;WebAssembly' "${backend}"
    return 0
  fi
  targets="$(arch_list_csv_normalize "${CROSS_TARGETS:-amd64,arm64,riscv64}")" || return $?
  local -a backend_targets=()
  IFS=',' read -r -a backend_targets <<< "${targets}"
  for target in "${host}" "${backend_targets[@]}"; do
    backend="$(llvm_cross_backend "${target}")" || return $?
    case ";${result};" in
      *";${backend};"*) ;;
      *) result+="${result:+;}${backend}" ;;
    esac
  done
  printf '%s;AMDGPU;WebAssembly' "${result}"
}


llvm_cross_root() {
  : "${LLVM_CROSS_ROOT:=/opt/llvm-cross}"
  printf '%s' "${LLVM_CROSS_ROOT}"
}

llvm_cross_install_prefix() {
  local triplet

  triplet="$(arch_deb_multiarch_triplet_for "$1")" || return 1
  printf '%s' "$(llvm_cross_root)/${triplet}"
}

llvm_cross_bin_dir() {
  local prefix

  prefix="$(llvm_cross_install_prefix "$1")" || return 1
  printf '%s' "${prefix}/bin"
}

# _llvm_first_existing <test-flag> <candidate...>: the first candidate passing `test <flag>`, else 1.
_llvm_first_existing() {
  local test_flag="$1" candidate
  shift

  for candidate in "$@"; do
    test "${test_flag}" "${candidate}" || continue
    printf '%s' "${candidate}"
    return 0
  done

  return 1
}

llvm_cross_lib_dir() {
  local prefix="$1"

  _llvm_first_existing -d \
    "${prefix}/lib" \
    "${prefix}/lib64"
}

llvm_cross_cmake_dir() {
  local prefix config

  prefix="$(llvm_cross_install_prefix "$1")" || return 1
  config="$(_llvm_first_existing -f \
    "${prefix}/lib/cmake/llvm/LLVMConfig.cmake" \
    "${prefix}/lib64/cmake/llvm/LLVMConfig.cmake")" || return 1
  printf '%s' "${config%/LLVMConfig.cmake}"
}

llvm_cross_shared_umbrella_lib_path() {
  local prefix="$1"

  _llvm_first_existing -e \
    "${prefix}/lib/libLLVM.so" \
    "${prefix}/lib64/libLLVM.so"
}

llvm_cross_versioned_shared_umbrella_lib_path() {
  local prefix="$1"
  local nullglob_was_set=0
  local -a matches=()

  case ":${BASHOPTS}:" in
    *:nullglob:*) nullglob_was_set=1 ;;
  esac
  shopt -s nullglob
  matches=("${prefix}/lib"/libLLVM.so.* "${prefix}/lib64"/libLLVM.so.*)
  if [ "${nullglob_was_set}" -eq 0 ]; then
    shopt -u nullglob
  fi

  _llvm_first_existing -e "${matches[@]}"
}

llvm_cross_compat_shared_umbrella_lib_path() {
  local prefix="$1"
  local major; major="$(llvm_wanted_major)"

  major="$(version_major "${major}")"
  _llvm_first_existing -e \
    "${prefix}/lib/libLLVM-${major}.so" \
    "${prefix}/lib64/libLLVM-${major}.so"
}

llvm_cross_llvm_config_path() {
  local prefix="$1"
  local major; major="$(llvm_wanted_major)"

  major="$(version_major "${major}")"
  _llvm_first_existing -x \
    "${prefix}/bin/llvm-config" \
    "${prefix}/bin/llvm-config-${major}"
}

# Installed CPU-only trees cannot satisfy a later native GPU compiler contract.
llvm_cross_required_backends_available() {
  local expected actual config backend
  expected="$(llvm_cross_build_backends "$1")" || return
  config="$(llvm_cross_llvm_config_path "$2")" || return
  actual="$(llvm_cross_run_binary "$1" "${config}" --targets-built)" || return
  local -a required_backends=()
  IFS=';' read -r -a required_backends <<< "${expected}"
  for backend in "${required_backends[@]}"; do
    [[ " ${actual} " =~ [[:space:]]${backend}[[:space:]] ]] || return 1
  done
  return 0
}

llvm_cross_install_looks_complete() {
  local target_label="$1"
  local prefix

  prefix="$(llvm_cross_install_prefix "${target_label}")" || return 1
  llvm_cross_cmake_dir "${target_label}" >/dev/null 2>&1 || return 1
  llvm_cross_shared_umbrella_lib_path "${prefix}" >/dev/null 2>&1 || return 1
  llvm_cross_versioned_shared_umbrella_lib_path "${prefix}" >/dev/null 2>&1 || return 1
  llvm_cross_compat_shared_umbrella_lib_path "${prefix}" >/dev/null 2>&1 || return 1
  llvm_cross_llvm_config_path "${prefix}" >/dev/null 2>&1 || return 1
  llvm_cross_required_backends_available "${target_label}" "${prefix}" || return 1
  return 0
}

llvm_cross_first_executable() {
  _cross_first_executable "$@"
}

llvm_cross_qemu_binary() {
  # Every foreign arch needs an emulator, amd64 included on a non-amd64 host.
  [ "$1" = "$(build_arch_oci)" ] && return 0
  case "$1" in
    amd64)
      llvm_cross_first_executable qemu-x86_64 qemu-x86_64-static
      ;;
    arm64)
      llvm_cross_first_executable qemu-aarch64 qemu-aarch64-static
      ;;
    riscv64)
      llvm_cross_first_executable qemu-riscv64 qemu-riscv64-static
      ;;
    *)
      return 1
      ;;
  esac
}

llvm_cross_qemu_sysroot() {
  local target_label="$1"
  local triplet candidate loader
  local -a loaders=()

  [ "${target_label}" = "$(build_arch_oci)" ] && {
    printf '%s' "/"
    return 0
  }

  triplet="$(arch_deb_multiarch_triplet_for "${target_label}")" || return 1
  case "${target_label}" in
    amd64)
      # Only reachable when amd64 is FOREIGN, i.e. on a non-amd64 build host.
      loaders=(
        "lib64/ld-linux-x86-64.so.2"
        "lib/ld-linux-x86-64.so.2"
      )
      ;;
    arm64)
      loaders=(
        "lib/ld-linux-aarch64.so.1"
      )
      ;;
    riscv64)
      loaders=(
        "lib/ld-linux-riscv64-lp64d.so.1"
        "lib/ld-linux-riscv64-lp64.so.1"
        "lib/ld-linux-riscv64-ilp32d.so.1"
        "lib/ld-linux-riscv64-ilp32.so.1"
      )
      ;;
    *)
      return 1
      ;;
  esac

  for candidate in "/usr/${triplet}" "/"; do
    for loader in "${loaders[@]}"; do
      [ -e "${candidate}/${loader}" ] || continue
      printf '%s' "${candidate}"
      return 0
    done
  done

  return 1
}

_llvm_append_runtime_library_path() {
  local -n _larlp_state="$1"
  local dir="$2"
  case ":${_larlp_state}:" in
    *":${dir}:"*) ;;
    *) _larlp_state="${_larlp_state:+${_larlp_state}:}${dir}" ;;
  esac
  return 0
}

llvm_cross_target_runtime_library_path() {
  local target_label="$1"
  local prefix triplet gcc_prefix gcc_major runtime_libdir path="" dir

  prefix="$(llvm_cross_install_prefix "${target_label}")" || return 1
  triplet="$(arch_deb_multiarch_triplet_for "${target_label}")" || return 1
  gcc_prefix="$(gcc_toolchain_prefix 2>/dev/null || true)"
  [ -n "${gcc_prefix}" ] || gcc_prefix="/opt/gcc-${GCC_VERSION:-16.2.0}"
  gcc_major="${GCC_WANTED:-16}"
  gcc_major="$(version_major "${gcc_major}")"
  runtime_libdir="${gcc_prefix}/lib/gcc/${triplet}/${gcc_major}"

  path_require_directory_visitor _llvm_append_runtime_library_path || return $?
  path_visit_existing_directories _llvm_append_runtime_library_path path \
    "${prefix}/lib" \
    "${prefix}/lib64" \
    "${runtime_libdir}" \
    "${gcc_prefix}/${triplet}/lib" \
    "${gcc_prefix}/${triplet}/lib64" \
    "${gcc_prefix}/lib64" \
    "${gcc_prefix}/lib" \
    "/lib/${triplet}" \
    "/usr/lib/${triplet}" \
    "/usr/${triplet}/lib"

  printf '%s' "${path}"
}

llvm_cross_run_binary() {
  local target_label="$1"
  shift

  [ "$#" -gt 0 ] || return 1
  # Only foreign-arch binaries need the emulator; compare with build_arch_oci, never a literal amd64.
  if [ "${target_label}" = "$(build_arch_oci)" ]; then
    "$@"
    return 0
  fi

  local qemu_bin qemu_sysroot target_ld_library_path
  local -a qemu_args=()

  qemu_bin="$(llvm_cross_qemu_binary "${target_label}")" || \
    die "No qemu user-mode runner available for target LLVM ${target_label}"
  qemu_sysroot="$(llvm_cross_qemu_sysroot "${target_label}")" || \
    die "Could not locate a qemu sysroot for target LLVM ${target_label}"
  target_ld_library_path="$(llvm_cross_target_runtime_library_path "${target_label}")"

  qemu_args=("${qemu_bin}" -L "${qemu_sysroot}")
  if [ -n "${target_ld_library_path}" ]; then
    qemu_args+=( -E "LD_LIBRARY_PATH=${target_ld_library_path}" )
  fi

  env -u LD_LIBRARY_PATH "${qemu_args[@]}" "$@"
}

llvm_cross_populate_tool_wrapper_dir() {
  local wrapper_dir="$1"
  local tool _tv _bin

  mkdir -p "${wrapper_dir}"
  for tool in as ld ar nm ranlib strip objcopy; do
    # AS, LD, AR, NM, RANLIB, STRIP, OBJCOPY — env var name is the tool upper-cased.
    _tv="${tool^^}"
    _bin="${!_tv:-}"
    # Target == build host exports none of these, so fall back to the native tool on PATH.
    [ -n "${_bin}" ] || _bin="$(command -v "${tool}" 2>/dev/null || true)"
    [ -n "${_bin}" ] || {
      printf '[WARN] no %s and no %s on PATH; wrapper dir left without it\n' "${_tv}" "${tool}" >&2
      continue
    }
    ln -sfn "${_bin}" "${wrapper_dir}/${tool}"
  done
}

_LLVM_SH_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${_LLVM_SH_DIR}/llvm-validate.sh"

llvm_host_native_tool_dir() {
  local major; major="$(llvm_wanted_major)"
  local candidate

  major="$(version_major "${major}")"

  # The pinned host tree first, or the apt bootstrap's tablegen generates for a different source release.
  for candidate in \
    "/opt/llvm-target-$(build_arch_oci 2>/dev/null || echo amd64)/bin" \
    "/usr/local/llvm-${major}/bin" \
    "/usr/lib/llvm-${major}/bin" \
    "/usr/local/bin"; do
    [ -x "${candidate}/llvm-tblgen" ] || continue
    printf '%s' "${candidate}"
    return 0
  done

  if command -v llvm-tblgen >/dev/null 2>&1; then
    dirname "$(command -v llvm-tblgen)"
    return 0
  fi

  return 1
}

source "${_LLVM_SH_DIR}/llvm-cross.sh"

install_llvm_clang_minimal() {
  log "Installing minimal LLVM/Clang ${CLANG_WANTED}"
  add_llvm_repo
  apt_update_once

  apt_install_available \
    "clang-${CLANG_WANTED}" \
    "clang-tools-${CLANG_WANTED}" \
    "lld-${CLANG_WANTED}" \
    "lldb-${CLANG_WANTED}" \
    "llvm-${LLVM_WANTED}" \
    "llvm-${LLVM_WANTED}-dev" \
    "llvm-${LLVM_WANTED}-runtime" \
    "libclang-${CLANG_WANTED}-dev" \
    "libclang-rt-${CLANG_WANTED}-dev" \
    "libfuzzer-${CLANG_WANTED}-dev" \
    "libc++-${CLANG_WANTED}-dev" \
    "libc++abi-${CLANG_WANTED}-dev" \
    "libclang1-${CLANG_WANTED}"
  # clang-tools is required: it ships the clang-tblgen the cross target-clang build uses as CLANG_TABLEGEN.
}

install_llvm_clang_full() {
  log "Installing full LLVM/Clang ${CLANG_WANTED} (LLVM ${LLVM_WANTED})"
  add_llvm_repo
  apt_update_once

  # Base LLVM + Clang toolchain
  apt_install_available \
    "libllvm${LLVM_WANTED}" \
    "llvm-${LLVM_WANTED}" \
    "llvm-${LLVM_WANTED}-dev" \
    "llvm-${LLVM_WANTED}-runtime" \
    "clang-${CLANG_WANTED}" \
    "clang-tools-${CLANG_WANTED}" \
    "clangd-${CLANG_WANTED}" \
    "clang-tidy-${CLANG_WANTED}" \
    "clang-format-${CLANG_WANTED}" \
    "python3-clang-${CLANG_WANTED}" \
    "libclang-common-${CLANG_WANTED}-dev" \
    "libclang-${CLANG_WANTED}-dev" \
    "libclang1-${CLANG_WANTED}" \
    "lld-${CLANG_WANTED}" \
    "lldb-${CLANG_WANTED}"

  # Commonly useful extras from apt.llvm.org (installed when present)
  apt_install_available \
    "libclang-rt-${CLANG_WANTED}-dev" \
    "libpolly-${CLANG_WANTED}-dev" \
    "libfuzzer-${CLANG_WANTED}-dev" \
    "libc++-${CLANG_WANTED}-dev" \
    "libc++abi-${CLANG_WANTED}-dev" \
    "libomp-${CLANG_WANTED}-dev" \
    "libclc-${CLANG_WANTED}-dev" \
    "libunwind-${CLANG_WANTED}-dev" \
    "libmlir-${CLANG_WANTED}-dev" \
    "mlir-${CLANG_WANTED}-tools" \
    "libbolt-${CLANG_WANTED}-dev" \
    "bolt-${CLANG_WANTED}" \
    "flang-${CLANG_WANTED}" \
    "libllvmlibc-${CLANG_WANTED}-dev"
}

install_llvm_clang() {
  # Minimal by default, as the full extras have no downstream consumer; LLVM_INSTALL_PROFILE=full overrides.
  local profile="${LLVM_INSTALL_PROFILE}"
  local installed_from_source=0
  local target_arch=""

  target_arch="$(arch_normalize "${TARGET_ARCH:-${TARGETARCH:-${ARCH:-$(dpkg --print-architecture 2>/dev/null || uname -m)}}}")"

  if ! cross_mode_requested && [ "${target_arch}" = "riscv64" ]; then
    log "apt.llvm.org does not provide prebuilt LLVM/Clang packages for riscv64; building LLVM/Clang ${CLANG_WANTED} from source"
    build_llvm_clang_from_source
    installed_from_source=1
  elif declare -F llvm_repo_available >/dev/null 2>&1 && ! llvm_repo_available "${DISTRO}"; then
    build_llvm_clang_from_source
    installed_from_source=1
  else
    case "$profile" in
      full)    install_llvm_clang_full ;;
      minimal) install_llvm_clang_minimal ;;
      *) die "Unknown LLVM_INSTALL_PROFILE: ${profile} (expected: full|minimal)" ;;
    esac

    register_versioned_llvm_binaries
  fi

  # Show versions (non-fatal)
  tool_version clang --version
  tool_version clang++ --version
  tool_version clangd --version
  tool_version clang-format --version
  tool_version clang-tidy --version
  tool_version lld --version
  tool_version lldb --version
  tool_version llvm-config --version

  # Useful LLVM/MLIR/BOLT/Flang tools (present depending on installed packages)
  tool_version llvm-ar --version
  tool_version llvm-nm --version
  tool_version llvm-objdump --version
  tool_version llvm-profdata --version
  tool_version opt --version
  tool_version llc --version
  tool_version mlir-opt --version
  tool_version bolt --version
  tool_version flang --version
  tool_version flang-new --version

  [ "${installed_from_source}" = "1" ] && log "Installed LLVM/Clang ${CLANG_WANTED} from source"
  install_cross_llvm_runner_tools
  build_cross_llvm_targets
  install_cross_clang_wrappers
}

