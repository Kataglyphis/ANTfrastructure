#!/usr/bin/env bash
# A fake oneDNN install and zip-level wheel stand-ins prove the DNNL staging rules, not ORT's real build tree (CON191).
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-scope: fixtures
LIB="${_T_SCRIPTS}/03-media/build/onnxruntime/build/lib"
PY="$(command -v python3 || command -v python)"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT

info() { :; }
source "${LIB}/dnnl-runtime.sh"

# The 01-core helper runs `python -m wheel`; this stand-in unpacks and packs the zip the same way.
wheel_archive_run() {
  local action="$1" source="$2" dest="$3"
  "$4" -I - "${action}" "${source}" "${dest}" <<'PY'
import pathlib, sys, zipfile
action, source, dest = sys.argv[1], pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3])
if action == "unpack":
    name = "-".join(source.name.split("-")[:2])
    zipfile.ZipFile(source).extractall(dest / name)
else:
    with zipfile.ZipFile(dest / (source.name + "-py3-none-any.whl"), "w") as out:
        for path in sorted(p for p in source.rglob("*") if p.is_file()):
            out.write(path, path.relative_to(source).as_posix())
PY
}

# _tree <dir> [no-lib|no-license]: an ORT build tree whose dnnl/install holds libdnnl.so.3 and oneDNN's texts.
_tree() {
  local prefix="$1/Release/dnnl/install"
  mkdir -p "${prefix}/lib" "${prefix}/share/doc/dnnl"
  [ "${2:-}" = no-lib ] || printf 'dnnl-bytes' > "${prefix}/lib/libdnnl.so.3.9"
  [ "${2:-}" = no-lib ] || ln -s libdnnl.so.3.9 "${prefix}/lib/libdnnl.so.3"
  [ "${2:-}" = no-license ] || printf 'Apache License 2.0\n' > "${prefix}/share/doc/dnnl/LICENSE"
  printf 'third-party programs\n' > "${prefix}/share/doc/dnnl/THIRD-PARTY-PROGRAMS"
}

# _wheel <path> <member...>: a wheel holding the named members.
_wheel() {
  local path="$1"; shift
  "${PY}" -I -c 'import sys, zipfile
with zipfile.ZipFile(sys.argv[1], "w") as z:
    for m in sys.argv[2:]: z.writestr(m, "x")' "${path}" "$@"
}

_members() { "${PY}" -I -c 'import sys, zipfile; print("\n".join(sorted(zipfile.ZipFile(sys.argv[1]).namelist())))' "$1"; }

t_case "an output tree with the DNNL EP gets libdnnl.so.3 and oneDNN's two texts"
t_needs "real symlinks (ln -s copies under Git Bash)" t_posix_symlinks
_tree "${work}/b1"
mkdir -p "${work}/o1/lib"; : > "${work}/o1/lib/libonnxruntime_providers_dnnl.so"
t_assert_eq 0 "$(t_rc stage_onnx_dnnl_runtime "${work}/b1" Release "${work}/o1")"
t_assert_eq "dnnl-bytes" "$(cat "${work}/o1/lib/libdnnl.so.3")" "the real file, not the build tree's link"
t_assert_ok test ! -L "${work}/o1/lib/libdnnl.so.3"
t_assert_eq "Apache License 2.0" "$(cat "${work}/o1/licenses/oneDNN/LICENSE")"
t_assert_ok test -s "${work}/o1/licenses/oneDNN/THIRD-PARTY-PROGRAMS"

t_case "an output tree without the DNNL EP is left alone"
mkdir -p "${work}/o2/lib"
t_assert_eq 0 "$(t_rc stage_onnx_dnnl_runtime "${work}/missing" Release "${work}/o2")"
t_assert_ok test ! -e "${work}/o2/lib/libdnnl.so.3"

t_case "a DNNL EP whose build tree has no libdnnl.so.3 refuses"
_tree "${work}/b3" no-lib
mkdir -p "${work}/o3/lib"; : > "${work}/o3/lib/libonnxruntime_providers_dnnl.so"
t_assert_eq 1 "$(t_rc stage_onnx_dnnl_runtime "${work}/b3" Release "${work}/o3")"
t_assert_contains "$(stage_onnx_dnnl_runtime "${work}/b3" Release "${work}/o3" 2>&1)" "holds no libdnnl.so.3"

t_case "oneDNN without its LICENSE refuses, so the library never ships without its text"
_tree "${work}/b4" no-license
mkdir -p "${work}/o4/lib"; : > "${work}/o4/lib/libonnxruntime_providers_dnnl.so"
t_assert_eq 1 "$(t_rc stage_onnx_dnnl_runtime "${work}/b4" Release "${work}/o4")"
t_assert_ok test ! -e "${work}/o4/lib/libdnnl.so.3"

t_case "a DNNL wheel gains libdnnl.so.3 in capi/ and oneDNN's texts, under its own name"
mkdir -p "${work}/dist"
_wheel "${work}/dist/onnxruntime_dnnl-1.31.1-py3-none-any.whl" onnxruntime/capi/libonnxruntime_providers_dnnl.so onnxruntime/__init__.py
_wheel "${work}/dist/onnxruntime_genai-0.17.0-py3-none-any.whl" onnxruntime_genai/__init__.py
_wheel "${work}/dist/onnxruntime_done-1.31.1-py3-none-any.whl" onnxruntime/capi/libonnxruntime_providers_dnnl.so onnxruntime/capi/libdnnl.so.3
_untouched="$(cksum < "${work}/dist/onnxruntime_genai-0.17.0-py3-none-any.whl")"
_done="$(cksum < "${work}/dist/onnxruntime_done-1.31.1-py3-none-any.whl")"
t_assert_eq 0 "$(t_rc add_onnx_dnnl_runtime_to_wheels "${work}/dist" "${work}/b1" Release "${PY}")"
_m="$(_members "${work}/dist/onnxruntime_dnnl-1.31.1-py3-none-any.whl")"
t_assert_contains "${_m}" "onnxruntime/capi/libdnnl.so.3"
t_assert_contains "${_m}" "onnxruntime/licenses/oneDNN/LICENSE"
t_assert_contains "${_m}" "onnxruntime/licenses/oneDNN/THIRD-PARTY-PROGRAMS"
t_assert_eq 3 "$(find "${work}/dist" -name '*.whl' | wc -l)" "no second wheel beside the repacked one"
t_assert_eq "${_untouched}" "$(cksum < "${work}/dist/onnxruntime_genai-0.17.0-py3-none-any.whl")" "a wheel without the DNNL EP keeps its bytes"
t_assert_eq "${_done}" "$(cksum < "${work}/dist/onnxruntime_done-1.31.1-py3-none-any.whl")" "a wheel that already carries libdnnl.so.3 keeps its bytes"

t_case "a DNNL wheel whose build tree has no libdnnl.so.3 fails and keeps its bytes"
mkdir -p "${work}/dist2"
_wheel "${work}/dist2/onnxruntime_dnnl-1.31.1-py3-none-any.whl" onnxruntime/capi/libonnxruntime_providers_dnnl.so
_before="$(cksum < "${work}/dist2/onnxruntime_dnnl-1.31.1-py3-none-any.whl")"
t_assert_eq 1 "$(t_rc add_onnx_dnnl_runtime_to_wheels "${work}/dist2" "${work}/b3" Release "${PY}")"
t_assert_eq "${_before}" "$(cksum < "${work}/dist2/onnxruntime_dnnl-1.31.1-py3-none-any.whl")"

# _elf <out> <ld flag...>: a shared object linked with the given run path flags.
_elf() {
  local out="$1"; shift
  printf 'int ort_fixture(void) { return 1; }\n' > "${out}.c"
  cc -shared -fPIC -o "${out}" "${out}.c" "$@"
}
# The prerequisites of every case that links, reads and patches a fixture ELF.
_needs_elf_tools() {
  t_needs cc command -v cc
  t_needs readelf command -v readelf
  t_needs patchelf command -v patchelf
  t_needs "real symlinks (ln -s copies under Git Bash)" t_posix_symlinks
}
_run_path() { LC_ALL=C readelf -dW "$1" | sed -n 's/^.*(\(RUNPATH\|RPATH\)).*: \[\(.*\)\]$/\1 \2/p'; }

t_case "a staged library that searched the build tree for libdnnl.so.3 searches \$ORIGIN instead, and its other entries stay"
_needs_elf_tools
_tree "${work}/b5"
mkdir -p "${work}/o5/lib"
_p5="${work}/b5/Release/dnnl/install"
_elf "${work}/o5/lib/libonnxruntime_providers_dnnl.so" "-Wl,-rpath,${_p5}/lib:/opt/keep" -Wl,--enable-new-dtags
_elf "${work}/o5/lib/libonnxruntime.so.1.31.1" "-Wl,-rpath,${_p5}/lib" -Wl,--disable-new-dtags
_elf "${work}/o5/lib/libother.so" "-Wl,-rpath,/opt/keep" -Wl,--enable-new-dtags
_other="$(cksum < "${work}/o5/lib/libother.so")"
t_assert_eq 0 "$(t_rc stage_onnx_dnnl_runtime "${work}/b5" Release "${work}/o5")"
t_assert_eq 0 "$(t_rc onnx_final_run_paths "${_p5}" "${work}/o5/lib")"
t_assert_eq 'RUNPATH $ORIGIN:/opt/keep' "$(_run_path "${work}/o5/lib/libonnxruntime_providers_dnnl.so")"
t_assert_eq 'RPATH $ORIGIN' "$(_run_path "${work}/o5/lib/libonnxruntime.so.1.31.1")" "a DT_RPATH stays a DT_RPATH"
t_assert_eq "${_other}" "$(cksum < "${work}/o5/lib/libother.so")" "a library that never named the build tree keeps its bytes"

t_case "a repacked DNNL wheel's libraries search \$ORIGIN, never the build tree a bundle cannot carry"
mkdir -p "${work}/dist5" "${work}/w5/onnxruntime/capi"
_elf "${work}/w5/onnxruntime/capi/onnxruntime_pybind11_state.so" "-Wl,-rpath,${_p5}/lib" -Wl,--enable-new-dtags
: > "${work}/w5/onnxruntime/capi/libonnxruntime_providers_dnnl.so"
"${PY}" -I -c 'import pathlib, sys, zipfile
root = pathlib.Path(sys.argv[2])
with zipfile.ZipFile(sys.argv[1], "w") as z:
    for p in sorted(root.rglob("*")):
        if p.is_file() and not p.name.endswith(".c"): z.write(p, p.relative_to(root).as_posix())' "${work}/dist5/onnxruntime_dnnl-1.31.1-py3-none-any.whl" "${work}/w5"
t_assert_eq 0 "$(t_rc add_onnx_dnnl_runtime_to_wheels "${work}/dist5" "${work}/b5" Release "${PY}")"
mkdir -p "${work}/x5"
"${PY}" -I -c 'import sys, zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])' "${work}/dist5/onnxruntime_dnnl-1.31.1-py3-none-any.whl" "${work}/x5"
t_assert_eq 'RUNPATH $ORIGIN' "$(_run_path "${work}/x5/onnxruntime/capi/onnxruntime_pybind11_state.so")"
t_assert_ok test -s "${work}/x5/onnxruntime/capi/libdnnl.so.3"

# _runpath_elf <out> <run path>: a fixture library with that DT_RUNPATH, as the ORT build links it.
_runpath_elf() { _elf "$1" "-Wl,-rpath,$2" -Wl,--enable-new-dtags; }

# The IFS the ORT build's lib/common.sh sets, which every native build script runs under.
_BUILD_IFS="$(grep -m1 -e '^IFS=' "${LIB}/common.sh")"
# _finalize_as_built <build dir> <output dir>: the install tail's run path steps, under the build's IFS.
_finalize_as_built() {
  eval "${_BUILD_IFS}"
  stage_onnx_dnnl_runtime "$1" Release "$2" || return $?
  onnx_final_run_paths "$1/Release/dnnl/install" "$2/lib" || return $?
  assert_onnx_final_run_paths "$1" "$2/lib"
}

t_case "the native-cpu tree as the chain built it: the core leaves the install tail with \$ORIGIN only, under the build's IFS"
_needs_elf_tools
t_assert_ok test -n "${_BUILD_IFS}"
_b6="${work}/opt/onnxruntime/build_native_cpu"
_p6="${_b6}/Release/dnnl/install"
_tree "${_b6}"
mkdir -p "${work}/o6/lib"
_runpath_elf "${work}/o6/lib/libonnxruntime.so.1.31.1" "\$ORIGIN:${_p6}/lib:"
_runpath_elf "${work}/o6/lib/libonnxruntime_providers_dnnl.so" "\$ORIGIN:${_p6}/lib:"
_elf "${work}/o6/lib/libonnxruntime_providers_shared.so"
_shared="$(cksum < "${work}/o6/lib/libonnxruntime_providers_shared.so")"
t_assert_eq "RUNPATH \$ORIGIN:${_p6}/lib:" "$(_run_path "${work}/o6/lib/libonnxruntime.so.1.31.1")" "the fixture has the shipped shape"
t_assert_eq 0 "$(t_rc _finalize_as_built "${_b6}" "${work}/o6")"
t_assert_eq 'RUNPATH $ORIGIN' "$(_run_path "${work}/o6/lib/libonnxruntime.so.1.31.1")" "no build-tree path, no empty entry"
t_assert_eq 'RUNPATH $ORIGIN' "$(_run_path "${work}/o6/lib/libonnxruntime_providers_dnnl.so")"
t_assert_eq "${_shared}" "$(cksum < "${work}/o6/lib/libonnxruntime_providers_shared.so")" "a library without a run path keeps its bytes"

t_case "an empty entry goes without the DNNL EP too, wherever it sits, and a run path of only empty entries is removed"
mkdir -p "${work}/o7/lib"
_runpath_elf "${work}/o7/lib/libonnxruntime_providers_y.so" ":\$ORIGIN::/opt/keep:/opt/keep"
_runpath_elf "${work}/o7/lib/libonnxruntime.so.1.31.1" "\$ORIGIN:"
_elf "${work}/o7/lib/libonnxruntime_providers_x.so" "-Wl,-rpath,:" -Wl,--disable-new-dtags
t_assert_eq 0 "$(t_rc _finalize_as_built "${work}/b7" "${work}/o7")"
t_assert_eq 'RUNPATH $ORIGIN' "$(_run_path "${work}/o7/lib/libonnxruntime.so.1.31.1")"
t_assert_eq "" "$(_run_path "${work}/o7/lib/libonnxruntime_providers_x.so")"
t_assert_eq 'RUNPATH $ORIGIN:/opt/keep' "$(_run_path "${work}/o7/lib/libonnxruntime_providers_y.so")" "leading and inner empty entries and a repeat go"

t_case "the install tail refuses a library that still names the build tree or an empty entry"
mkdir -p "${work}/o8/lib"
_runpath_elf "${work}/o8/lib/libonnxruntime.so.1.31.1" "\$ORIGIN:${_b6}/Release/_deps/x"
_out="$(assert_onnx_final_run_paths "${_b6}" "${work}/o8/lib" 2>&1)"; _rc=$?
t_assert_eq 1 "${_rc}"
t_assert_contains "${_out}" "names the build tree ${_b6}"
_runpath_elf "${work}/o8/lib/libonnxruntime.so.1.31.1" "\$ORIGIN:"
_out="$(assert_onnx_final_run_paths "${_b6}" "${work}/o8/lib" 2>&1)"; _rc=$?
t_assert_eq 1 "${_rc}"
t_assert_contains "${_out}" "has an empty entry"
t_assert_eq 0 "$(t_rc assert_onnx_final_run_paths "${_b6}" "${work}/o6/lib")" "the finalized tree passes"

t_case "the native build, its free-threaded twin and the install tail all call the DNNL staging and the run path steps"
t_assert_contains "$(cat "${LIB}/../30-build-native.sh")" 'add_onnx_dnnl_runtime_to_wheels "${NATIVE_CPU_BUILD_DIR}/${NATIVE_CPU_CONFIG}/dist"'
t_assert_contains "$(cat "${LIB}/common.sh")" 'add_onnx_dnnl_runtime_to_wheels "${build_dir}/${config}/dist"'
t_assert_contains "$(cat "${LIB}/common.sh")" 'stage_onnx_dnnl_runtime "${build_dir}" "${build_config}" "${output_dir}" || return $?'
t_assert_contains "$(cat "${LIB}/common.sh")" 'onnx_final_run_paths "$(onnx_dnnl_prefix "${build_dir}" "${build_config}")" "${output_dir}/lib" || return $?'
t_assert_contains "$(cat "${LIB}/common.sh")" 'assert_onnx_final_run_paths "${build_dir}" "${output_dir}/lib" || return $?'
t_assert_contains "$(cat "${_T_SCRIPTS}/06-packaging/python-app-bundle.sh")" 'ALLOWED_UNRESOLVED=()'

t_summary
