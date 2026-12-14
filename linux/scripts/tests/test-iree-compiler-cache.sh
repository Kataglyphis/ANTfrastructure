#!/usr/bin/env bash
# IREE's LLVM build takes the shared resolver's pick; ccache's knobs apply only when that pick is ccache. Not covered: a real compile.
set -u
source "${BASH_SOURCE[0]%/*}/test-harness.sh"
IREE_SH="${_T_SCRIPTS}/05-frameworks/torch/iree-wheelhouse.sh"
_fns="$(t_fn_src "${IREE_SH}" _iree_setup_compiler_cache)"$'\n'"$(t_fn_src "${IREE_SH}" _iree_ccache_env)" || exit 1
_cw="$(t_mktemp -d)"
mkdir -p "${_cw}/bin"
printf '#!/bin/sh\ncase "$1" in --get-config) echo "64.0 GB" ;; esac\n' > "${_cw}/bin/ccache"; chmod +x "${_cw}/bin/ccache"

# _setup <resolver body>: runs the setup with that resolver, prints the args, the launcher and the cache knobs it exported.
_setup() {
  env -u CCACHE_MAXSIZE -u SCCACHE_CACHE_SIZE -u IREE_CCACHE_MAXSIZE CCACHE_DIR="${_cw}/cc" PATH="${_cw}/bin:${PATH}" bash -c "
warn() { echo \"WARN \$*\"; }
compiler_cache_launcher_env() { echo ENV-SET; }
compiler_cache_launcher() { $1; }
${_fns}
ccache_cmake_args=()
_iree_setup_compiler_cache || echo RC=\$?
printf 'ARG %s\n' \"\${ccache_cmake_args[@]}\"
echo \"LAUNCHER=\${_iree_launcher} CCACHE_MAXSIZE=\${CCACHE_MAXSIZE:-} SCCACHE_CACHE_SIZE=\${SCCACHE_CACHE_SIZE:-}\"" 2>&1
}

t_case "sccache: the resolver's launcher, sccache's cap, none of ccache's knobs, and the log names it (mutation)"
_out="$(_setup 'printf %s /opt/scripts/core/sccache-launcher.sh')"
t_assert_contains "${_out}" "ARG -DCMAKE_CXX_COMPILER_LAUNCHER=/opt/scripts/core/sccache-launcher.sh"
t_assert_contains "${_out}" "ENV-SET" "the server address is set where the compiles run"
t_assert_contains "${_out}" "CCACHE_MAXSIZE= SCCACHE_CACHE_SIZE=64G"
t_assert_contains "${_out}" "IREE compiles through /opt/scripts/core/sccache-launcher.sh"
t_assert_eq "0" "$(printf '%s\n' "${_out}" | grep -c 'ccache ON' || true)" "the old line called an sccache build ccache"

t_case "ccache: the resolver's fallback gets ccache's size and the limit it really carries"
_out="$(_setup 'printf ccache')"
t_assert_contains "${_out}" "ARG -DCMAKE_C_COMPILER_LAUNCHER=ccache"
t_assert_contains "${_out}" "CCACHE_MAXSIZE=64G SCCACHE_CACHE_SIZE="
t_assert_contains "${_out}" "IREE ccache limit now: 64.0 GB"

t_case "no cache: no launcher, no ccache by name, and the rebuild is said out loud (mutation)"
_out="$(_setup 'return 1')"
t_assert_contains "${_out}" "WARN no compiler cache: IREE's bundled LLVM rebuilds from scratch"
t_assert_eq "0" "$(printf '%s\n' "${_out}" | grep -c -e '^ARG -D' || true)" "nothing pins a launcher"
t_assert_contains "${_out}" "LAUNCHER= "

t_summary
