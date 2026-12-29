#!/usr/bin/env bash
# CON307 on compiled fixtures: the GenAI producer makes its run paths absolute in its lib dir and wheel, and the runtime smoke refuses a relative or empty entry.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: linux/scripts/06-packaging/*.py linux/scripts/06-packaging/*.sh
# shellcheck source=linux/scripts/tests/ort-run-path-fixture.sh
source "${TESTS_DIR}/ort-run-path-fixture.sh"
t_private_tmpdir
PRODUCER="${TESTS_DIR}/../03-media/build/onnxruntime/build/60-build-genai.sh"
SMOKE="${TESTS_DIR}/../06-packaging/smoke-runtime-image.sh"

for _tool in cc readelf; do t_skip_unless "${_tool}" command -v "${_tool}"; done
WORK="$(mktemp -d)"
SANDBOX="$(t_rt_sandbox)"
trap 'rm -rf "${WORK}" "${SANDBOX}"' EXIT
printf 'int fixture(void) { return 0; }\n' > "${WORK}/fixture.c"
BROKEN='usr/local/lib/onnxruntime-cpu/lib:'
FIXED='/usr/local/lib/onnxruntime-cpu/lib'


# <tree> <GenAI run path>: an image-shaped tree with the chain core, a venv binding on $ORIGIN, a link and a linker script.
_tree() {
  local tree="${WORK}/$1" capi="${WORK}/$1/opt/venv/lib/python3.15/site-packages/onnxruntime/capi"
  _lib "${tree}/usr/local/lib/onnxruntime-genai/lib/libonnxruntime-genai.so" "$2"
  _lib "${tree}/usr/local/lib/onnxruntime-cpu/lib/libonnxruntime.so.1.31.1"
  ln -s libonnxruntime.so.1.31.1 "${tree}/usr/local/lib/onnxruntime-cpu/lib/libonnxruntime.so"
  printf 'INPUT(libonnxruntime.so.1.31.1)\n' > "${tree}/usr/local/lib/onnxruntime-cpu/lib/libscript.so"
  _lib "${capi}/onnxruntime_pybind11_state.so" '$ORIGIN' RPATH
  printf '%s\n' "${tree}"
}

# _rt_run's arguments are bash -lc <program> <name> <roots...>; this runs the program on the host instead.
RUN_HERE='local program="$3"; shift 4; bash -c "${program}" ort-run-path "$@"'
# <tree> [_rt_run body]: check_ort_run_paths with its probe run on this host over the tree instead of inside an image.
_check() {
  local body="${2:-${RUN_HERE}}"
  bash -c "source '${SANDBOX}/rt.sh' >/dev/null 2>&1
_ORT_RUN_PATH_ROOTS=('$1/usr/local/lib/onnxruntime-*' '$1/opt/venv/lib/python3*/site-packages/onnxruntime*')
_rt_run() { ${body}; }
check_ort_run_paths img arm64
echo \"FAILURES=\${FAILURES}\"" 2>&1
}

_findings() { bash -c "source '${SANDBOX}/check-ort-runtime.sh'; ort_run_path_findings \"\$@\"" _ "$@"; }
# <roots...>: the in-image probe program, run on this host.
_probe() { bash -c "source '${SANDBOX}/check-ort-runtime.sh'; bash -c \"\$(ort_run_path_probe)\" ort-run-path \"\$@\"" _ "$@" 2>&1; }

t_case "findings: the shipped GenAI run path has a relative and an empty entry"
_out="$(_findings lib.so RUNPATH "${BROKEN}")"
t_assert_contains "${_out}" "lib.so: RUNPATH entry usr/local/lib/onnxruntime-cpu/lib is relative"
t_assert_contains "${_out}" "lib.so: RUNPATH [${BROKEN}] has an empty entry"
t_assert_eq 2 "$(printf '%s\n' "${_out}" | wc -l | tr -d ' ')"

t_case "findings: absolute and \$ORIGIN entries pass"
t_assert_eq "" "$(_findings lib.so RUNPATH "${FIXED}:\$ORIGIN:\$ORIGIN/../lib:\${ORIGIN}:\${ORIGIN}/x")"

t_case "findings: a leading, an inner and a lone empty entry are each refused"
for _value in ":${FIXED}" "${FIXED}::/opt/x" ""; do
  t_assert_contains "$(_findings lib.so RPATH "${_value}")" "RPATH [${_value}] has an empty entry"
done

t_case "findings: \$ORIGIN counts only as a whole first component"
t_assert_contains "$(_findings lib.so RUNPATH "\$ORIGINAL/lib")" "entry \$ORIGINAL/lib is relative"
t_assert_contains "$(_findings lib.so RUNPATH "lib/\$ORIGIN")" "entry lib/\$ORIGIN is relative"

BROKEN_TREE="$(_tree broken "${BROKEN}")"
FIXED_TREE="$(_tree fixed "${FIXED}")"

t_case "probe: real readelf rows for RUNPATH and RPATH, only ELF files counted, links skipped"
_out="$(_with_roots "${BROKEN_TREE}" _probe)"
t_assert_contains "${_out}" "$(printf 'RUNPATH-ENTRY\t%s\tRUNPATH\t%s' \
  "${BROKEN_TREE}/usr/local/lib/onnxruntime-genai/lib/libonnxruntime-genai.so" "${BROKEN}")"
t_assert_contains "${_out}" "$(printf '\tRPATH\t$ORIGIN')"
t_assert_contains "${_out}" "RUNPATH-PROBE DONE 3"

t_case "probe: one library alone, which readelf prints without a File: header, keeps its name and count"
_out="$(_probe "${BROKEN_TREE}/usr/local/lib/onnxruntime-genai")"
t_assert_contains "${_out}" "$(printf 'RUNPATH-ENTRY\t%s\tRUNPATH\t%s' \
  "${BROKEN_TREE}/usr/local/lib/onnxruntime-genai/lib/libonnxruntime-genai.so" "${BROKEN}")"
t_assert_contains "${_out}" "RUNPATH-PROBE DONE 1"

t_case "check: the fixed tree passes, and the line says how many libraries it read"
_out="$(_check "${FIXED_TREE}")"
t_assert_contains "${_out}" "PASS ORT run paths: 3 shipped ORT and GenAI libraries name only absolute or \$ORIGIN directories (arm64)"
t_assert_contains "${_out}" "FAILURES=0"

t_case "check: the run path :latest ships fails once per bad entry"
_out="$(_check "${BROKEN_TREE}")"
t_assert_contains "${_out}" "FAIL ORT run path (arm64): ${BROKEN_TREE}/usr/local/lib/onnxruntime-genai/lib/libonnxruntime-genai.so: RUNPATH entry usr/local/lib/onnxruntime-cpu/lib is relative"
t_assert_contains "${_out}" "has an empty entry"
t_assert_contains "${_out}" "FAILURES=2"

t_case "check: a relative legacy RPATH fails as well"
_lib "${FIXED_TREE}/usr/local/lib/onnxruntime-ep-qnn/lib/libQnnHtp.so" lib RPATH
t_assert_contains "$(_check "${FIXED_TREE}")" "RPATH entry lib is relative"
rm -r "${FIXED_TREE}/usr/local/lib/onnxruntime-ep-qnn"

t_case "check: a tree without any ORT library fails"
mkdir -p "${WORK}/empty"
_out="$(_check "${WORK}/empty")"
t_assert_contains "${_out}" "ORT run-path probe read no library under ${WORK}/empty/usr/local/lib/onnxruntime-*"
t_assert_contains "${_out}" "FAILURES=1"

t_case "check: a probe that never finishes, or finds no readelf, fails"
for _body in ':' 'echo RUNPATH-PROBE NO-READELF'; do
  _out="$(_check "${FIXED_TREE}" "${_body}")"
  t_assert_contains "${_out}" "ORT run-path probe printed no RUNPATH-PROBE DONE line (arm64)"
  t_assert_contains "${_out}" "FAILURES=1"
done

t_case "check: the image roots are every ORT prefix and the venv's ORT packages, and main() runs the check"
t_assert_contains "$(t_rt_call "${SANDBOX}" 'printf "%s|" "${_ORT_RUN_PATH_ROOTS[@]}"')" \
  '/usr/local/lib/onnxruntime-*|/opt/venv/lib/python3*/site-packages/onnxruntime*|'
t_assert_contains "$(sed -n '/^main()/,/^}/p' "${SMOKE}")" 'check_ort_run_paths "${image_tag}" "${target_arch}"'

# The producer's functions, with err and info as the build's common.sh behaves.
for _fn in genai_read_run_path genai_absolute_run_path genai_fix_run_paths genai_finish_wheels; do
  _src="$(t_fn_src "${PRODUCER}" "${_fn}")" || exit 1
  eval "${_src}"
done
t_source_functions "${TESTS_DIR}/../01-core/common.sh" wheel_archive_run || exit 1
err() { printf 'ERR:%s\n' "$*"; exit 1; }
info() { printf 'INFO:%s\n' "$*"; }

t_case "producer: the slash CMake strips comes back, empty entries go, \$ORIGIN stays"
t_assert_eq "${FIXED}" "$(genai_absolute_run_path "${BROKEN}")"
t_assert_eq '/opt/a:/opt/b:$ORIGIN:${ORIGIN}/x' "$(genai_absolute_run_path ':opt/a::/opt/b:$ORIGIN:${ORIGIN}/x:')"
t_assert_eq "" "$(genai_absolute_run_path "::")"

# A patchelf that logs its arguments and relinks the fixture as asked; STUB_MODE=noop leaves it alone, fail fails.
mkdir -p "${WORK}/bin"
cat > "${WORK}/bin/patchelf" <<SH
#!/bin/sh
printf '%s\n' "\$*" >> "${WORK}/patchelf.log"
case "\${STUB_MODE}" in fail) exit 1 ;; noop) exit 0 ;; esac
if [ "\$1" = --set-rpath ]; then exec cc -shared -fPIC -Wl,--enable-new-dtags "-Wl,-rpath,\$2" -o "\$3" "${WORK}/fixture.c"; fi
exec cc -shared -fPIC -o "\$2" "${WORK}/fixture.c"
SH
chmod +x "${WORK}/bin/patchelf"

# <lib dir> [noop|fail]: genai_fix_run_paths on the dir, in a subshell so err's exit stays there.
_fix() {
  : > "${WORK}/patchelf.log"
  (export PATH="${WORK}/bin:${PATH}" STUB_MODE="${2:-}"; genai_fix_run_paths "$1") 2>&1
}

t_case "producer: the shipped run path becomes absolute, and readelf reads the new one back"
_dir="${WORK}/fix-broken"
_lib "${_dir}/libonnxruntime-genai.so" "${BROKEN}"
ln -s libonnxruntime-genai.so "${_dir}/libonnxruntime-genai.so.0"
_out="$(_fix "${_dir}")"
t_assert_contains "${_out}" "INFO:GenAI run path of libonnxruntime-genai.so: '${BROKEN}' -> '${FIXED}'"
t_assert_eq "--set-rpath ${FIXED} ${_dir}/libonnxruntime-genai.so" "$(cat "${WORK}/patchelf.log")"
t_assert_eq "${FIXED}" "$(genai_read_run_path "${_dir}/libonnxruntime-genai.so")"

t_case "producer: a run path readelf still reads as broken after patchelf stops the build"
_lib "${_dir}/libonnxruntime-genai.so" "${BROKEN}"
t_assert_contains "$(_fix "${_dir}" noop)" "ERR:${_dir}/libonnxruntime-genai.so: run path reads '${BROKEN}' after patchelf, not '${FIXED}'"

t_case "producer: a failing patchelf stops the build"
t_assert_contains "$(_fix "${_dir}" fail)" "ERR:patchelf cannot set the run path of ${_dir}/libonnxruntime-genai.so"

t_case "producer: a list of empty entries is removed, not written back empty"
_lib "${_dir}/libonnxruntime-genai.so" ':'
_out="$(_fix "${_dir}")"
t_assert_eq "--remove-rpath ${_dir}/libonnxruntime-genai.so" "$(cat "${WORK}/patchelf.log")"
t_assert_contains "${_out}" "INFO:GenAI run path of libonnxruntime-genai.so: ':' -> ''"
_lib "${_dir}/libonnxruntime-genai.so" ':'
t_assert_contains "$(_fix "${_dir}" fail)" "ERR:patchelf cannot remove the run path of ${_dir}/libonnxruntime-genai.so"

t_case "producer: an absolute run path and a library without one stay untouched"
_dir="${WORK}/fix-clean"
_lib "${_dir}/libonnxruntime-genai.so" "${FIXED}"
_lib "${_dir}/libonnxruntime-genai-cuda.so"
_out="$(_fix "${_dir}")"
t_assert_eq "" "$(cat "${WORK}/patchelf.log")"
t_assert_eq "" "${_out}"

t_case "producer: a lib dir without a GenAI library is left to the artifact gate"
mkdir -p "${WORK}/fix-empty"
t_assert_eq "" "$(_fix "${WORK}/fix-empty")"
t_assert_eq "" "$(cat "${WORK}/patchelf.log")"

t_case "producer: the build fixes the copied libraries"
t_assert_grep "${PRODUCER}" '^  genai_fix_run_paths "\$\{GENAI_OUTPUT_DIR\}/lib"$'

# A python that plays `-m wheel unpack|pack`: unpack lays wheel-libs out as the package; pack, like wheel, needs its -d dir to exist.
fake_py() {
  printf '%s %s\n' "$3" "$4" >> "${WORK}/wheel.log"
  case "$3:${WHEEL_MODE}" in
    unpack:no-package) mkdir -p "$6/onnxruntime_genai-0.19.0/onnxruntime_genai-0.19.0.dist-info" ;;
    unpack:*)
      mkdir -p "$6/onnxruntime_genai-0.19.0/onnxruntime_genai" "$6/onnxruntime_genai-0.19.0/onnxruntime_genai-0.19.0.dist-info"
      [ "${WHEEL_MODE}" = no-metadata ] || printf 'Metadata-Version: 2.4\nName: onnxruntime-genai\n\nAbout\n' > "$6/onnxruntime_genai-0.19.0/onnxruntime_genai-0.19.0.dist-info/METADATA"
      cp -a "${WORK}/wheel-libs/." "$6/onnxruntime_genai-0.19.0/onnxruntime_genai/" ;;
    pack:pack-fails) return 1 ;;
    pack:no-wheel) ;;
    pack:*) tar -C "$4" -cf "$6/onnxruntime_genai-0.19.0-cp315-cp315-linux_aarch64.whl" . ;;
  esac
}
WHEELS="${WORK}/wheels"
WHL="${WHEELS}/onnxruntime_genai-0.19.0-cp315-cp315-linux_aarch64.whl"
_lib "${WORK}/wheel-libs/libonnxruntime-genai.so" "${BROKEN}"
_lib "${WORK}/wheel-libs/onnxruntime_genai.cpython-315-aarch64-linux-gnu.so" '$ORIGIN'
LICENSES="${WORK}/licenses"
mkdir -p "${LICENSES}/llguidance-crates/toktrie-1.0"
printf 'MIT llguidance' > "${LICENSES}/llguidance-LICENSE"
printf 'MIT toktrie' > "${LICENSES}/llguidance-crates/toktrie-1.0/LICENSE"
# [mode] [licence dir]: a fresh wheel dir, then genai_finish_wheels over it with the fake python.
_fix_wheels() {
  rm -rf "${WHEELS}" "${WORK}/wheel.log"
  mkdir -p "${WHEELS}" && printf original > "${WHL}"
  : > "${WORK}/patchelf.log"
  (export PATH="${WORK}/bin:${PATH}" WHEEL_MODE="${1:-}" HOST_PYTHON=fake_py; genai_finish_wheels "${WHEELS}" "${2:-${LICENSES}}") 2>&1
}

t_case "producer: the library a GenAI wheel embeds is fixed, and the repacked wheel replaces the original"
_out="$(_fix_wheels)"
t_assert_contains "${_out}" "INFO:GenAI run path of libonnxruntime-genai.so: '${BROKEN}' -> '${FIXED}'"
t_assert_contains "$(cat "${WORK}/wheel.log")" "unpack ${WHL}"
t_assert_eq 1 "$(wc -l < "${WORK}/patchelf.log" | tr -d ' ')"
mkdir -p "${WORK}/repacked" && tar -C "${WORK}/repacked" -xf "${WHL}"
t_assert_eq "${FIXED}" "$(genai_read_run_path "${WORK}/repacked/onnxruntime_genai/libonnxruntime-genai.so")"
t_assert_eq '$ORIGIN' "$(genai_read_run_path "${WORK}/repacked/onnxruntime_genai/onnxruntime_genai.cpython-315-aarch64-linux-gnu.so")"
t_assert_eq 1 "$(find "${WHEELS}" -type f | wc -l | tr -d ' ')"

t_case "producer: the wheel carries the licence texts of its static llguidance, and METADATA names them (CON327)"
_info="${WORK}/repacked/onnxruntime_genai-0.19.0.dist-info"
t_assert_eq "MIT llguidance|MIT toktrie" "$(cat "${_info}/licenses/llguidance-LICENSE")|$(cat "${_info}/licenses/llguidance-crates/toktrie-1.0/LICENSE")"
t_assert_eq $'Metadata-Version: 2.4\nLicense-File: llguidance-LICENSE\nLicense-File: llguidance-crates/toktrie-1.0/LICENSE\nName: onnxruntime-genai\n\nAbout' "$(cat "${_info}/METADATA")"

t_case "producer: a wheel whose run paths are already clean gets the texts too"
_lib "${WORK}/wheel-libs/libonnxruntime-genai.so" "${FIXED}"
t_assert_eq "" "$(_fix_wheels)"
t_assert_contains "$(tar -tf "${WHL}")" "dist-info/licenses/llguidance-LICENSE"
_lib "${WORK}/wheel-libs/libonnxruntime-genai.so" "${BROKEN}"

t_case "producer: no licence text or no METADATA stops the build"
mkdir -p "${WORK}/no-licenses"
t_assert_contains "$(_fix_wheels "" "${WORK}/no-licenses")" "ERR:no licence text in ${WORK}/no-licenses for ${WHL}"
t_assert_contains "$(_fix_wheels "" "${WORK}/missing")" "ERR:cannot add the licence texts of ${WORK}/missing to ${WHL}"
t_assert_contains "$(_fix_wheels no-metadata)" "ERR:${WHL} has no METADATA"

t_case "producer: a wheel without the package, a failed repack or a repack without a wheel stops the build"
t_assert_contains "$(_fix_wheels no-package)" "ERR:${WHL} has no onnxruntime_genai package"
t_assert_contains "$(_fix_wheels pack-fails)" "ERR:cannot repack ${WHL}"
t_assert_contains "$(_fix_wheels no-wheel)" "ERR:repacking ${WHL} did not make exactly one wheel"

t_case "producer: a wheel dir without a GenAI wheel is left alone"
rm -rf "${WHEELS}" && mkdir -p "${WHEELS}"
t_assert_eq "" "$(HOST_PYTHON=fake_py genai_finish_wheels "${WHEELS}" "${LICENSES}" 2>&1)"

t_case "producer: the wheels are finished once every licence text is staged"
t_assert_grep "${PRODUCER}" '^genai_finish_wheels "\$\{GENAI_OUTPUT_DIR\}/wheels" "\$\{GENAI_OUTPUT_DIR\}/licenses/onnxruntime-genai"$'
_line() { grep -n "^ *$1 " "${PRODUCER}" | tail -1 | cut -d: -f1; }
t_assert_ok test "$(_line genai_install_llguidance_crate_licenses)" -lt "$(_line genai_finish_wheels)"

t_summary
