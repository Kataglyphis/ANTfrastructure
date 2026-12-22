#!/usr/bin/env bash
# cerbero's hard-coded `ccache` reaches the resolver's launcher through the shim; not covered: a real cerbero build or sccache's hit rate on it.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SRC="${TESTS_DIR}/../03-media/build/gstreamer/android/build-android-from-source.sh"
DOCKERFILE="${TESTS_DIR}/../../Dockerfile.android"

W="$(mktemp -d)"
trap 'rm -rf "${W}"' EXIT
mkdir -p "${W}/real" "${W}/launch dir"
# The distro ccache the image installs; reaching it means the shim lost the PATH race.
printf '#!/usr/bin/env bash\necho REAL-CCACHE "$@"\n' > "${W}/real/ccache"
printf '#!/usr/bin/env bash\necho LAUNCHER "$@"\n' > "${W}/launch dir/sccache-launcher.sh"
chmod 755 "${W}/real/ccache" "${W}/launch dir/sccache-launcher.sh"
LAUNCHER="${W}/launch dir/sccache-launcher.sh"

# _lacks <text> <needle> [message]: the harness's own contains, negated.
_lacks() { t_assert_eq "absent" "$(case "$1" in *"$2"*) echo present ;; *) echo absent ;; esac)" "${3:-lacks: $2}"; }

# _run <resolver body> <script>: the shim function and the lines that key use_ccache on it, with a stub resolver.
_run() {
  bash -c "$(t_fn_src "${SRC}" cerbero_compiler_cache_shim)
setup_sccache() { :; }
_resolve_compiler_cache_launcher() { $1; }
TMPDIR='${W}'
$(sed -n '/^CERBERO_CACHE_SHIM_DIR=/,/^# API level to cerbero/p' "${SRC}")
$2" 2>&1
}

t_case "the shim forwards a compile to the resolver's launcher, arguments intact"
_out="$(_run "printf '%s\n' '${LAUNCHER}'" 'printf "USE=%s\n" "${CERBERO_USE_CCACHE}"; PATH="${CERBERO_CACHE_SHIM_DIR}:'"${W}"'/real:${PATH}" ccache clang -c "a b.c" -o a.o')"
t_assert_contains "${_out}" "USE=True"
t_assert_contains "${_out}" "LAUNCHER clang -c a b.c -o a.o"
_lacks "${_out}" "REAL-CCACHE"

t_case "a second ccache, which vvdec's CMake adds to cerbero's, is dropped, by name or by path"
_out="$(_run "printf '%s\n' '${LAUNCHER}'" 'PATH="${CERBERO_CACHE_SHIM_DIR}:${PATH}" ccache ccache clang++ -c "a b.cpp"; "${CERBERO_CACHE_SHIM_DIR}/ccache" "${CERBERO_CACHE_SHIM_DIR}/ccache" clang -c c.c; "${CERBERO_CACHE_SHIM_DIR}/ccache" ccache -s; echo "rc=$?"')"
t_assert_contains "${_out}" "LAUNCHER clang++ -c a b.cpp"
t_assert_contains "${_out}" "LAUNCHER clang -c c.c"
t_assert_contains "${_out}" "rc=2" "a doubled ccache command is still refused"

t_case "the shim is the ccache cerbero finds first on PATH"
_out="$(_run "printf '%s\n' '${LAUNCHER}'" 'PATH="${CERBERO_CACHE_SHIM_DIR}:'"${W}"'/real:${PATH}" command -v ccache; printf "DIR=%s\n" "${CERBERO_CACHE_SHIM_DIR}"')"
_dir="$(printf '%s\n' "${_out}" | sed -n 's/^DIR=//p')"
t_assert_eq "${_dir}/ccache" "$(printf '%s\n' "${_out}" | head -n 1)" "cerbero's CC='ccache clang' and CMAKE_*_COMPILER_LAUNCHER=ccache resolve to the shim"
_lacks "${_dir}" "ccache" "cerbero strips the string 'ccache' from CC, so the shim dir must not hold it"

t_case "a ccache command is refused loudly, naming the launcher"
for _cmd in -s -z -M --version ""; do
  _out="$(_run "printf '%s\n' '${LAUNCHER}'" '"${CERBERO_CACHE_SHIM_DIR}/ccache" '"${_cmd:+${_cmd}}"'; echo "rc=$?"')"
  t_assert_contains "${_out}" "rc=2" "ccache ${_cmd:-<no args>} exits 2"
  t_assert_contains "${_out}" "is a ccache command; this build caches through ${LAUNCHER}"
  _lacks "${_out}" "LAUNCHER " "ccache ${_cmd:-<no args>} never reaches the launcher"
done

t_case "the opt-out writes no shim and turns cerbero's ccache off"
_out="$(_run "return 0" 'printf "USE=%s LAUNCHER=[%s]\n" "${CERBERO_USE_CCACHE}" "${CERBERO_CACHE_LAUNCHER}"; ls -A "${CERBERO_CACHE_SHIM_DIR}"; echo listed')"
t_assert_contains "${_out}" "USE=False LAUNCHER=[]"
_lacks "${_out}" "ccache
listed" "the shim dir stays empty"

t_case "a failing resolver fails the build before cerbero runs"
_out="$(_run "return 1" 'echo REACHED')"
_lacks "${_out}" "REACHED"

t_case "without the resolver loaded the shim refuses instead of guessing a tool"
_out="$(bash -c "$(t_fn_src "${SRC}" cerbero_compiler_cache_shim)
setup_sccache() { :; }
cerbero_compiler_cache_shim '${W}/none'; echo rc=\$?" 2>&1)"
t_assert_contains "${_out}" "needs 01-core/compiler-cache.sh, the one resolver"
t_assert_contains "${_out}" "rc=1"
_out="$(bash -c "$(t_fn_src "${SRC}" cerbero_compiler_cache_shim)
_resolve_compiler_cache_launcher() { printf x; }
cerbero_compiler_cache_shim '${W}/none'; echo rc=\$?" 2>&1)"
t_assert_contains "${_out}" "rc=1" "setup_sccache, which wires cerbero's cargo, is required too"

t_case "the cerbero config and run take the shim, and cargo the same launcher"
_src="$(cat "${SRC}")"
t_assert_contains "${_src}" 'use_ccache = ${CERBERO_USE_CCACHE}'
_lacks "${_src}" "/usr/bin/ccache" "the distro binary no longer decides use_ccache"
_build="$(sed -n '/^# Build$/,/^)$/p' "${SRC}")"
_order="$(printf '%s\n' "${_build}" | grep -n -e 'unset RUSTUP_HOME CARGO_HOME RUSTC_WRAPPER' -e 'setup_sccache || exit 1' -e 'export PATH="${CERBERO_CACHE_SHIM_DIR}:${PATH}"' -e 'cerbero-uninstalled .* bootstrap' | cut -d: -f2- | sed 's/^ *//' | cut -c1-30)"
t_assert_eq 'unset RUSTUP_HOME CARGO_HOME R
setup_sccache || exit 1
[ -z "${CERBERO_CACHE_LAUNCHER
uv run ./cerbero-uninstalled -' "${_order}" "setup_sccache after the unset, the shim on PATH, both before cerbero's bootstrap"

t_case "the Android library RUNs mount sccache's cache and no ccache cache"
t_assert_eq "5" "$(grep -c -e '--mount=type=cache,target=/var/cache/sccache,id=sccache-${TARGETARCH} \\$' "${DOCKERFILE}" | awk '{print ($1>=5)?5:$1}')" "every library stage keeps the sccache mount"
t_assert_eq "0" "$(grep -c -e 'target=/var/cache/ccache' "${DOCKERFILE}")" "no Android RUN mounts a ccache store nothing writes"

t_summary
