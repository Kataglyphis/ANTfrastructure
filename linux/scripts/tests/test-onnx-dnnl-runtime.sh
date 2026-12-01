#!/usr/bin/env bash
# A fake oneDNN install and zip-level wheel stand-ins prove the DNNL staging rules, not ORT's real build tree (CON191).
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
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

t_case "the native build, its free-threaded twin and the install tail all call the DNNL staging"
t_assert_contains "$(cat "${LIB}/../30-build-native.sh")" 'add_onnx_dnnl_runtime_to_wheels "${NATIVE_CPU_BUILD_DIR}/${NATIVE_CPU_CONFIG}/dist"'
t_assert_contains "$(cat "${LIB}/common.sh")" 'add_onnx_dnnl_runtime_to_wheels "${build_dir}/${config}/dist"'
t_assert_contains "$(cat "${LIB}/common.sh")" 'stage_onnx_dnnl_runtime "${build_dir}" "${build_config}" "${output_dir}" || return $?'
t_assert_contains "$(cat "${_T_SCRIPTS}/06-packaging/python-app-bundle.sh")" 'ALLOWED_UNRESOLVED=()'

t_summary
