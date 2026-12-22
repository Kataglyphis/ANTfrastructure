#!/usr/bin/env bash
# Cross CPython takes the compiler-cache launcher and its sysconfig names none; no cross configure or make runs here, so the image run is the proof.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
BUILD_PY="${TESTS_DIR}/../02-toolchain/python/build_python.sh"
SCRUB_SH="${TESTS_DIR}/../02-toolchain/python/sysconfig-scrub.sh"
DOCKERFILE="${TESTS_DIR}/../../Dockerfile.toolchain"
LAUNCHER=/opt/scripts/core/sccache-launcher.sh

_fns=""
for _f in python_cross_cache_wrap python_cross_sysconfig_dir python_cross_scrub_sysconfig \
          python_cross_verify_sysconfig python_cross_finish_sysconfig \
          python_cross_stage_root_for_arch python_cross_stage_prefix_for_arch; do
  _src="$(t_fn_src "${BUILD_PY}" "${_f}")" || exit 1
  _fns+="${_src}"$'\n'
done
for _f in python_sysconfig_text_files python_scrub_sysconfig_cache python_sysconfig_names_cache \
          python_sysconfig_links_libpython python_sysconfig_file_clean; do
  _src="$(t_fn_src "${SCRUB_SH}" "${_f}")" || exit 1
  _fns+="${_src}"$'\n'
done

# The collaborators build_python.sh sources from 01-core, stubbed; err exits like logging.sh's.
_STUBS='info() { :; }
warn() { printf "WARN %s\n" "$*" >&2; }
err() { printf "ERR %s\n" "$*" >&2; exit 1; }
arch_normalize() { printf "%s" "$1"; }
compiler_cache_launcher_env() { printf "ENV\n" >&2; }
compiler_cache_launcher() { printf "%s" "${STUB_LAUNCHER:-}"; [ -n "${STUB_LAUNCHER:-}" ]; }
PY_PREFIX=/usr/local
PY_STAGE_ROOT=/opt/python-cross'

# <body>: the extracted helpers in a fresh bash with the stubs; stdout and stderr both.
_bp() { bash -c "${_STUBS}"$'\n'"${_fns}"$'\n'"$1" 2>&1; }

_work="$(t_mktemp -d)"

t_case "the resolver's launcher prefixes CC and CXX, and the wrap records it for the scrub"
_out="$(_bp 'export CC=aarch64-linux-gnu-gcc CXX=aarch64-linux-gnu-g++ STUB_LAUNCHER=/opt/scripts/core/sccache-launcher.sh
python_cross_cache_wrap
printf "SET %s|%s|%s\n" "${CC}" "${CXX}" "${PY_CROSS_CACHE_LAUNCHER}"')"
t_assert_contains "${_out}" "ENV" "the wrap primes the server env where the compiles run"
t_assert_contains "${_out}" "SET /opt/scripts/core/sccache-launcher.sh aarch64-linux-gnu-gcc|/opt/scripts/core/sccache-launcher.sh aarch64-linux-gnu-g++|/opt/scripts/core/sccache-launcher.sh" "CC and CXX take the launcher"

t_case "an empty resolver answer leaves CC and CXX bare and records nothing"
_out="$(_bp 'export CC=aarch64-linux-gnu-gcc CXX=aarch64-linux-gnu-g++; unset STUB_LAUNCHER
python_cross_cache_wrap
printf "SET %s|%s|[%s]\n" "${CC}" "${CXX}" "${PY_CROSS_CACHE_LAUNCHER}"')"
t_assert_contains "${_out}" "SET aarch64-linux-gnu-gcc|aarch64-linux-gnu-g++|[]" "an empty answer changes nothing"

t_case "a resolver answer the scrub cannot strip stops the cross stage before configure"
_out="$(_bp 'export CC=cc CXX=c++ STUB_LAUNCHER="/opt/x y"
python_cross_cache_wrap
echo REACHED')"
t_assert_contains "${_out}" "ERR compiler cache launcher" "a name with a space is refused"
t_assert_eq "0" "$(printf '%s\n' "${_out}" | grep -c -F REACHED || true)" "nothing runs after the refusal"

t_case "the native PGO build never takes the launcher"
_native="$(t_fn_src "${BUILD_PY}" python_build_native_variant)" || exit 1
t_assert_eq "0" "$(printf '%s\n' "${_native}" | grep -c -E 'python_cross_cache_wrap|compiler_cache_' || true)" "no resolver call in the native build"

t_case "the cross configure wraps CC after its target env exists and before it configures"
_cfg="$(t_fn_src "${BUILD_PY}" _python_cross_configure)" || exit 1
_order="$(printf '%s\n' "${_cfg}" | awk '/prepare_cross_target_env "/ {p = NR} /^  python_cross_cache_wrap( \|\| return \$\?)?$/ {w = NR} /^  \($/ {s = NR} END {print (p && w && s && p < w && w < s) ? "ordered" : "unordered"}')"
t_assert_eq "ordered" "${_order}" "prepare, then wrap, then the configure subshell"

_payload="$(t_fn_src "${BUILD_PY}" build_cross_target_python_payload)" || exit 1
# <variant>: the real payload function with every step stubbed; prints what reached the finisher.
_finished_variant() {
  _bp "${_payload}
for _f in _python_cross_configure _python_cross_build _python_cross_altinstall_staging _python_cross_install_staging \\
          _python_cross_fixup_libdynload _python_cross_stage_into_compiler; do eval \"\${_f}() { :; }\"; done
arch_deb_multiarch_triplet_for() { printf aarch64-linux-gnu; }
build_deb_multiarch_triplet() { printf x86_64-linux-gnu; }
python_cross_finish_sysconfig() { printf 'FINISHED %s\n' \"\$*\"; }
PY_LDVERSION=3.15 PYTHON_VERSION=3.15.2 PY_VARIANT=$1
build_cross_target_python_payload /src arm64"
}
t_case "both target variants finish their staged sysconfig, and each target dumps its stats"
t_assert_eq "FINISHED arm64 aarch64-linux-gnu" "$(_finished_variant gil)" "the GIL tree"
t_assert_eq "FINISHED arm64 aarch64-linux-gnu" "$(_finished_variant freethreaded)" "the free-threaded tree"
_stage="$(t_fn_src "${BUILD_PY}" stage_requested_cross_python_payloads)" || exit 1
t_assert_eq "1" "$(printf '%s\n' "${_stage}" | grep -c -F 'dump_compiler_cache_stats' || true)" "one stats dump per cross target"

t_case "the locator finds the GIL module in lib-dynload and the free-threaded module in lib"
_gil="${_work}/gil/lib/python3.15/lib-dynload"
mkdir -p "${_gil}"
cat > "${_gil}/_sysconfigdata__linux_aarch64-linux-gnu.py" <<'PY'
build_time_vars = {'CC': 'sccache aarch64-linux-gnu-gcc -pthread', 'CXX': '/opt/scripts/core/sccache-launcher.sh aarch64-linux-gnu-g++', 'LDSHARED': '/opt/scripts/core/sccache-launcher.sh aarch64-linux-gnu-gcc -shared'}
PY
_ft="${_work}/ft/lib/python3.15t"
mkdir -p "${_ft}/config-3.15t-aarch64-linux-gnu"
printf '%s\n' "build_time_vars = {'CC': 'sccache aarch64-linux-gnu-gcc', 'CXX': '${LAUNCHER} aarch64-linux-gnu-g++'}" > "${_ft}/_sysconfigdata_t__linux_aarch64-linux-gnu.py"
printf 'CC=\t%s aarch64-linux-gnu-gcc\n' "${LAUNCHER}" > "${_ft}/config-3.15t-aarch64-linux-gnu/Makefile"
t_assert_eq "${_gil}" "$(_bp "python_cross_sysconfig_dir '${_work}/gil' aarch64-linux-gnu")" "GIL module dir"
t_assert_eq "${_ft}" "$(_bp "python_cross_sysconfig_dir '${_work}/ft' aarch64-linux-gnu")" "free-threaded module dir"

t_case "the scrub strips the bare word and the launcher path from the GIL module"
_out="$(_bp "python_cross_scrub_sysconfig '${_gil}' ${LAUNCHER}; cat '${_gil}/_sysconfigdata__linux_aarch64-linux-gnu.py'")"
t_assert_contains "${_out}" "'CC': 'aarch64-linux-gnu-gcc -pthread'" "the bare word goes"
t_assert_contains "${_out}" "'CXX': 'aarch64-linux-gnu-g++'" "the launcher path goes"
t_assert_contains "${_out}" "'LDSHARED': 'aarch64-linux-gnu-gcc -shared'" "the link line keeps its flags"
t_assert_eq "" "$(grep -r -l -e sccache "${_gil}" || true)" "no file in the module dir still names sccache"

t_case "the scrub reaches the free-threaded module and its config Makefile"
_bp "python_cross_scrub_sysconfig '${_ft}' ${LAUNCHER}" > /dev/null
t_assert_eq "" "$(grep -r -l -e sccache "${_ft}" || true)" "module and Makefile are both clean"
t_assert_contains "$(cat "${_ft}/config-3.15t-aarch64-linux-gnu/Makefile")" "aarch64-linux-gnu-gcc" "the Makefile keeps its compiler"

# <dir> <build_time_vars>: a cross sysconfig module with these values.
_module() { mkdir -p "$1"; printf 'build_time_vars = %s\n' "$2" > "$1/_sysconfigdata__linux_aarch64-linux-gnu.py"; }

# <name> <build_time_vars> <launcher>: the verify over one module with these values; PASSED means the stage goes on.
_verified() {
  _module "${_work}/$1" "$2"
  _bp "python_cross_verify_sysconfig '${_work}/$1' '$3'; echo PASSED"
}

t_case "the verify fails while the launcher path survives, or a bare cache word does, and passes a clean tree"
_out="$(_verified left "{'CXX': '${LAUNCHER} aarch64-linux-gnu-g++'}" "${LAUNCHER}")"
t_assert_contains "${_out}" "names the compiler cache launcher" "the exact path is caught"
t_assert_eq "0" "$(printf '%s\n' "${_out}" | grep -c -F PASSED || true)" "a surviving path stops the stage"
_out="$(_verified bare "{'CC': 'sccache aarch64-linux-gnu-gcc'}" '')"
t_assert_contains "${_out}" "names a compiler cache launcher" "a bare word is caught with no launcher"
_out="$(_verified clean "{'CC': 'aarch64-linux-gnu-gcc', 'LIBPYTHON': ''}" "${LAUNCHER}")"
t_assert_contains "${_out}" "PASSED" "a clean tree passes"

t_case "the verify fails a cross tree whose LIBPYTHON is not empty, and names the value"
_out="$(_verified linked "{'CC': 'aarch64-linux-gnu-gcc', 'LIBPYTHON': '-lpython3.15'}" '')"
t_assert_contains "${_out}" "links libpython into everything built against it: 'LIBPYTHON': '-lpython3.15"
t_assert_contains "${_out}" "ERR cross sysconfig under" "the stage stops"

_stage_root="${_work}/stage"; mkdir -p "${_stage_root}"
_mod="${_stage_root}/arm64/usr/local/lib/python3.15/lib-dynload"
# <launcher>: the finisher over the arm64 stage; PASSED means the stage goes on.
_finished() { _bp "PY_STAGE_ROOT='${_stage_root}'; PY_CROSS_CACHE_LAUNCHER=$1; python_cross_finish_sysconfig arm64 aarch64-linux-gnu; echo PASSED"; }

t_case "a cross stage without its target module fails, and a present one comes out clean"
t_assert_contains "$(_finished '')" "ERR cross stage for arm64 ships no" "a missing module is refused"
_module "${_mod}" "{'CC': 'sccache aarch64-linux-gnu-gcc', 'CXX': '${LAUNCHER} aarch64-linux-gnu-g++'}"
t_assert_contains "$(_finished "${LAUNCHER}")" "PASSED" "a present module is scrubbed and verified in place"
t_assert_eq "" "$(grep -r -l -e sccache "${_mod}" || true)" "and names no cache"

t_case "a cross stage whose module links libpython stops: its finisher runs the gate"
_module "${_mod}" "{'CC': 'aarch64-linux-gnu-gcc', 'LIBPYTHON': '-lpython3.15'}"
_out="$(_finished '')"
t_assert_contains "${_out}" "ERR cross sysconfig under ${_mod}" "the gate names the tree"
t_assert_eq "0" "$(printf '%s\n' "${_out}" | grep -c -F PASSED || true)" "nothing runs after it"

_run="$(awk '/^RUN /{blk = ""; inrun = 1} inrun {blk = blk $0 "\n"} inrun && $0 !~ /\\$/ {if (blk ~ /build_python\.sh/) printf "%s", blk; inrun = 0}' "${DOCKERFILE}")"
t_case "the Python RUN keeps the sccache mount, the S3 secret and per-file core binds, and no ccache mount"
t_assert_contains "${_run}" "target=/var/cache/sccache" "sccache mount"
t_assert_eq "0" "$(printf '%s\n' "${_run}" | grep -c -e 'target=/var/cache/ccache' || true)" "sccache is the only compiler cache"
t_assert_contains "${_run}" "type=secret,id=sccache_s3,required=false" "S3 secret"
t_assert_eq "0" "$(printf '%s\n' "${_run}" | grep -c -E 'source=linux/scripts/01-core/?,' || true)" "no whole-directory core bind"

_closure="$(printf '%s\n' "${_run}" | sed -n 's#.*source=\(linux/scripts/01-core/[^,]*\),target=/opt/scripts/core/\([^,]*\),ro.*#\1 \2#p')"
t_case "the Python RUN binds the resolver's closure, each file under its own name"
for _need in common.sh compiler-cache-utils.sh compiler-cache.sh cross-active-fallback.sh load-versions-env.sh sccache-launcher.sh versions.env; do
  t_assert_eq "1" "$(printf '%s\n' "${_closure}" | grep -c -F -x "linux/scripts/01-core/${_need} ${_need}" || true)" "${_need} is bound at /opt/scripts/core"
done

t_case "the bound closure sources common.sh under strict mode and loads its pins"
_core="${_work}/core"; mkdir -p "${_core}"
while read -r _src _dst; do
  cp "${TESTS_DIR}/../../../${_src}" "${_core}/${_dst}"
done <<< "${_closure}"
_out="$(bash -c 'set -Eeuo pipefail; export USE_SCCACHE=0; source "$1/common.sh"; compiler_cache_launcher_env; compiler_cache_launcher >/dev/null || true; echo LOADED' _ "${_core}" 2>&1 || true)"
t_assert_contains "${_out}" "LOADED" "common.sh loads under set -u with only the bound files"

t_summary
