#!/usr/bin/env bash
set -euo pipefail

# Toolchain image smoke, run by Dockerfile.toolchain's bundle step; optional arg: comma-separated arches.

# versions.env beats the fallback literals below; orchestrator env values still win.
for _sve in /opt/scripts/core/load-versions-env.sh \
            "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../01-core/load-versions-env.sh"; do
  if [ -f "${_sve}" ]; then
    # shellcheck disable=SC1090
    source "${_sve}"
    # versions.env sits beside its loader in both layouts.
    [ ! -f "${_sve%/*}/versions.env" ] || load_versions_env "${_sve%/*}/versions.env"
    break
  fi
done
unset _sve
: "${GCC_VERSION:=16.2.0}"
: "${LLVM_RELEASE:=23.1.5}"   # was 22.1.8 — a whole MAJOR stale, uncovered by any gate
: "${PYTHON_VERSION:?versions.env carries PYTHON_VERSION; no fallback, so an upgrade is one line}"
: "${PYTHON_MAJOR_MINOR:=${PYTHON_VERSION%.*}}"
: "${GCC_PREFIX:=/opt/gcc-${GCC_VERSION}}"

# Source shared smoke utilities
_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${_SCRIPT_DIR}/smoke-common.sh"

# Load platform helpers (from 01-core or /opt/scripts/core) if available
smoke_load_platform

# A version string alone cannot prove that a host-built wrapper emits and links the selected target.
check_cross_clang() {
  local target_arch="$1" driver compiler
  for driver in clang clang++; do
    compiler="$(command -v "${driver}-${target_arch}" 2>/dev/null || true)"
    check_clang_version "${compiler}" "${LLVM_RELEASE}" "${driver} (${target_arch} wrapper)"
    validate_compiler_for_target "${compiler}" "${target_arch}" "${driver} (${target_arch} wrapper)" cross
  done
}


smoke_target() {
  local target_arch="$1"
  local triplet

  triplet="$(smoke_deb_triplet "${target_arch}" 2>/dev/null || true)"
  [ -n "${triplet}" ] || { fail "Unknown arch: ${target_arch}"; return; }

  echo "--- Target: ${target_arch} (${triplet}) ---"

  local cross_gcc="${GCC_PREFIX}/bin/${triplet}-gcc"
  local cross_gpp="${GCC_PREFIX}/bin/${triplet}-g++"
  local cross_ld="${GCC_PREFIX}/bin/${triplet}-ld"

  validate_compiler_for_target "${cross_gcc}" "${target_arch}" "cross-gcc (${target_arch})" cross

  if [ -x "${cross_gpp}" ]; then
    local expected_pat
    expected_pat="$(smoke_uname_name "${target_arch}" 2>/dev/null || true)"
    check_dumpmachine "${cross_gpp}" "${expected_pat}" "cross-g++ (${target_arch})"
  fi
  if [ -x "${cross_ld}" ]; then
    pass "cross-ld exists for ${target_arch}"
  else
    fail "cross-ld (${triplet}-ld) not found"
  fi

  check_cross_clang "${target_arch}"
  echo ""
}

print_smoke_header() {
  local host_arch="$1"
  local target_arches="$2"

  echo "=== Toolchain Smoke Test ==="
  echo "Host: ${host_arch}"
  echo "Targets: ${target_arches}"
  echo ""
}

# Derived from the build host, not hardcoded x86_64: an arm64 host gcc reports aarch64.
smoke_host_machine() {
  case "$(smoke_host_arch)" in
    amd64)   printf '%s' 'x86_64' ;;
    arm64)   printf '%s' 'aarch64' ;;
    riscv64) printf '%s' 'riscv64' ;;
    *)       printf '%s' "$(uname -m)" ;;
  esac
}

check_host_gcc() {
  # Host GCC
  echo "--- Host GCC ($(smoke_host_arch)) ---"
  check_version "${GCC_PREFIX}/bin/gcc --version" "${GCC_VERSION}" "host gcc"
  check_dumpmachine "${GCC_PREFIX}/bin/gcc" "$(smoke_host_machine)" "host gcc"
  check_version "${GCC_PREFIX}/bin/g++ --version" "${GCC_VERSION}" "host g++"
  echo ""
}

check_llvm_clang() {
  # LLVM/Clang
  echo "--- LLVM/Clang ---"
  check_clang_version clang "${LLVM_RELEASE}" "clang"
  check_dumpmachine "$(command -v clang)" "$(smoke_host_machine)" "host clang"
  check_clang_version clang++ "${LLVM_RELEASE}" "clang++"
  echo ""
}

# Every installed source utility must win PATH, not only the four compiler alternatives.
check_native_llvm_tools() {
  if python3 "${_SCRIPT_DIR}/probe-compiler-defaults.py" --llvm-version "${LLVM_RELEASE}" \
      --native-llvm-prefix "/opt/llvm-target-$(smoke_host_arch)"; then
    pass "native LLVM tool paths and full llvm-config pin"
  else
    fail "native LLVM tool selection or llvm-config pin"
  fi
}

check_rust() {
  local target_arches="$1" installed_targets

  # Rust
  echo "--- Rust/Cargo ---"
  # Pin against versions.env; an unset pin fails rather than passing vacuously.
  if [ -z "${RUST_VERSION:-}" ]; then
    fail "rustc/cargo: RUST_VERSION is unset, so there is nothing to pin against"
  else
    check_version "rustc --version" "${RUST_VERSION}" "rustc"
    check_version "cargo --version" "${CARGO_VERSION:-${RUST_VERSION}}" "cargo"
  fi
  # Compile and run: a toolchain with broken rlibs still prints a version.
  local _rs_tmp
  _rs_tmp="$(mktemp -d)"
  printf 'fn main(){assert_eq!(2+2,4);}\n' > "${_rs_tmp}/m.rs"
  if rustc -O "${_rs_tmp}/m.rs" -o "${_rs_tmp}/m" 2>/dev/null && "${_rs_tmp}/m"; then
    pass "rustc compiles and RUNS a host binary"
  else
    fail "rustc host compile/run FAILED"
  fi
  for target in $(smoke_arch_words "${target_arches}"); do
    local rust_target
    rust_target="$(smoke_rust_target "${target}" 2>/dev/null || true)"
    # An empty rust_target would make `grep -q ""` match every line.
    if [ -z "${rust_target}" ]; then
      fail "Rust target unknown for arch ${target} (no triple mapping)"
    elif installed_targets="$(rustup target list --installed 2>/dev/null)" \
         && grep -q "${rust_target}" <<<"${installed_targets}"; then
      # --installed lists a target without its std rlibs; emit-obj proves std works without running.
      printf 'pub fn f(x:i32)->i32{x*2}\n' > "${_rs_tmp}/l.rs"
      if rustc --target "${rust_target}" --crate-type=lib --emit=obj \
           "${_rs_tmp}/l.rs" -o "${_rs_tmp}/l.o" 2>/dev/null; then
        pass "Rust target ${rust_target} installed and usable (emit-obj OK)"
      else
        fail "Rust target ${rust_target} LISTED but cannot emit an object (std rlibs missing/broken)"
      fi
    else
      fail "Rust target ${rust_target} not installed"
    fi
  done
  # install-rust.sh adds it for Android lanes, whatever the image's arch.
  printf 'pub fn f(x:i32)->i32{x*2}\n' > "${_rs_tmp}/a.rs"
  if installed_targets="$(rustup target list --installed 2>/dev/null)" \
     && grep -qx 'aarch64-linux-android' <<<"${installed_targets}" \
     && rustc --target aarch64-linux-android --crate-type=lib --emit=obj \
          "${_rs_tmp}/a.rs" -o "${_rs_tmp}/a.o" 2>/dev/null; then
    pass "Rust target aarch64-linux-android installed and usable (emit-obj OK)"
  else
    fail "Rust target aarch64-linux-android missing or unusable: every Android build would download it"
  fi
  rm -rf "${_rs_tmp}"
  echo ""
}

check_node() {
  echo "--- Node.js ---"
  # smoke-media's WASM gate silently self-disables without node.
  if ! command -v node >/dev/null 2>&1; then
    fail "node not on PATH (the LiteRT-web WASM gate silently self-disables without it)"
    echo ""
    return 0
  fi
  if [ -n "${NODE_VERSION:-}" ]; then
    # Exact match: a prefix match also accepts prereleases like v26.8.0-alpha.
    if [ "$(node --version 2>/dev/null)" = "v${NODE_VERSION}" ]; then
      pass "node version matches pin (v${NODE_VERSION})"
    else
      fail "node $(node --version 2>/dev/null || echo '?') != pinned v${NODE_VERSION}"
    fi
  fi
  if node -e 'const a=require("assert");a.strictEqual(JSON.parse(JSON.stringify({x:1})).x,1);a.ok(require("crypto").createHash("sha256").update("x").digest("hex").length===64);' 2>/dev/null; then
    pass "node executes JS (JSON + crypto OK)"
  else
    fail "node present but cannot execute a trivial script"
  fi
  command -v npm >/dev/null 2>&1 && pass "npm present alongside node" || fail "npm missing alongside node"
  echo ""
}

check_python() {
  local target_arches="$1"

  # Python
  echo "--- Python ---"
  # Name the interpreter: a version string alone cannot tell the distro CPython from ours.
  local _py="/usr/local/bin/python${PYTHON_MAJOR_MINOR}"
  echo "  interpreter: ${_py} -> $(readlink -f "${_py}" 2>/dev/null || echo MISSING)" \
       "($(stat -c '%y' "${_py}" 2>/dev/null | cut -d. -f1 || echo '?'))"
  check_version "${_py} --version" "${PYTHON_VERSION}" "python${PYTHON_MAJOR_MINOR}"
  local py_sysver
  py_sysver="$(/usr/local/bin/python${PYTHON_MAJOR_MINOR} -c "import sys; print(sys.version)" 2>/dev/null | head -1 || true)"
  if grep -q "${PYTHON_VERSION}" <<<"${py_sysver}"; then
    pass "python${PYTHON_MAJOR_MINOR} sys.version: ${py_sysver}"
  else
    fail "python${PYTHON_MAJOR_MINOR} sys.version: ${py_sysver:-MISSING} (expected ${PYTHON_VERSION})"
  fi
  # A from-source CPython silently drops _ssl/_sqlite3/_lzma when a dev header is missing.
  if /usr/local/bin/python${PYTHON_MAJOR_MINOR} -c "
import ssl, sqlite3, lzma, bz2, zlib, hashlib, ctypes, decimal, uuid
ssl.create_default_context()
c = sqlite3.connect(':memory:'); c.execute('create table t(x int)')
c.execute('insert into t values(1)')
assert c.execute('select x from t').fetchone() == (1,)
assert lzma.decompress(lzma.compress(b'k'*100)) == b'k'*100
assert bz2.decompress(bz2.compress(b'k'*100)) == b'k'*100
assert hashlib.sha256(b'x').hexdigest().startswith('2d711642')
" 2>/dev/null; then
    pass "python stdlib battery (ssl/sqlite3/lzma/bz2/zlib/hashlib/ctypes) OK"
  else
    fail "python stdlib battery FAILED — from-source CPython is missing/mis-built an extension module (ssl? sqlite3? lzma?)"
  fi
  local host_arch_py
  host_arch_py="$(smoke_host_arch)"
  for cross_arch in $(smoke_arch_words "${target_arches}"); do
    local py_root="/opt/python-cross/${cross_arch}"
    # A missing staging dir for a requested foreign arch fails; it is the worst case, not a skip.
    if [ ! -d "${py_root}" ]; then
      if [ "${cross_arch}" != "${host_arch_py}" ]; then
        fail "cross-Python staging entirely ABSENT for ${cross_arch} (expected ${py_root})"
      fi
      continue
    fi
    if [ -d "${py_root}" ]; then
      if [ -f "${py_root}/usr/local/lib/pkgconfig/python-${PYTHON_MAJOR_MINOR}.pc" ]; then
        pass "Python ${PYTHON_MAJOR_MINOR} pkg-config exists for ${cross_arch}"
      else
        fail "Python ${PYTHON_MAJOR_MINOR} pkg-config missing for ${cross_arch} (expected ${py_root}/usr/local/lib/pkgconfig/python-${PYTHON_MAJOR_MINOR}.pc)"
      fi
      if [ -f "${py_root}/usr/local/bin/python${PYTHON_MAJOR_MINOR}" ]; then
        pass "Python ${PYTHON_MAJOR_MINOR} binary staged for ${cross_arch}"
      else
        fail "Python ${PYTHON_MAJOR_MINOR} binary not staged for ${cross_arch} (expected ${py_root}/usr/local/bin/python${PYTHON_MAJOR_MINOR})"
      fi
    fi
  done
  echo ""
}

# The --disable-gil twin: Dockerfile.package COPYs each arch's staged tree, the build arch's included. docs/consumer-image-contract.md#the-free-threaded-python
check_free_threaded_python() {
  local target_arches="$1" ft="/usr/local/bin/python${PYTHON_MAJOR_MINOR}t" report arch root

  echo "--- Free-threaded Python ---"
  report="$("${ft}" -c 'import ssl, sqlite3, ctypes, lzma, bz2, zlib, sys, sysconfig; print(sys.version.split()[0], sys._is_gil_enabled(), sysconfig.get_config_var("Py_GIL_DISABLED"))' 2>&1 | tail -1)" || true
  if [ "${report}" = "${PYTHON_VERSION} False 1" ]; then
    pass "python${PYTHON_MAJOR_MINOR}t ${PYTHON_VERSION} runs without the GIL, ssl/sqlite3/ctypes/lzma/bz2/zlib OK"
  else
    fail "python${PYTHON_MAJOR_MINOR}t reports '${report:-MISSING}', expected '${PYTHON_VERSION} False 1'"
  fi
  for arch in $(smoke_arch_words "${target_arches}"); do
    root="/opt/python-cross-ft/${arch}/opt/python-freethreaded"
    if [ -x "${root}/bin/python${PYTHON_MAJOR_MINOR}t" ] && [ -f "${root}/lib/pkgconfig/python-${PYTHON_MAJOR_MINOR}t.pc" ]; then
      pass "free-threaded Python ${PYTHON_MAJOR_MINOR}t staged for ${arch}"
    else
      fail "free-threaded Python ${PYTHON_MAJOR_MINOR}t not staged for ${arch} (expected ${root}/bin/python${PYTHON_MAJOR_MINOR}t and its python-${PYTHON_MAJOR_MINOR}t.pc)"
    fi
  done
  echo ""
}

run_cross_targets() {
  local target_arches="$1"
  local host_arch="$2"

  # Cross-compilers for each target
  for arch in $(smoke_arch_words "${target_arches}"); do
    [ "${arch}" = "${host_arch}" ] && continue
    smoke_target "${arch}"
  done
}

main() {
  # Dockerfile.toolchain passes no argument, so honour CROSS_TARGETS for narrowed builds.
  local target_arches="${1:-${CROSS_TARGETS:-amd64,arm64,riscv64}}"
  local host_arch

  host_arch="$(smoke_host_arch)"
  print_smoke_header "${host_arch}" "${target_arches}"
  check_host_gcc
  check_llvm_clang
  check_cross_clang "${host_arch}"
  check_native_llvm_tools
  check_rust "${target_arches}"
  check_node
  check_python "${target_arches}"
  check_free_threaded_python "${target_arches}"
  run_cross_targets "${target_arches}" "${host_arch}"

  smoke_summary
}

main "$@"
