#!/usr/bin/env bash
# The ORT census over recorded facts and synthetic ELF trees, not a real image; see docs/cross-build-verification.md#e-ort-single-source
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# shellcheck source=linux/scripts/tests/synthetic-elf-fixture.sh
source "${TESTS_DIR}/synthetic-elf-fixture.sh"
PKG="${TESTS_DIR}/../06-packaging"
CENSUS="${PKG}/check-ort-provenance.sh"
PY="${PREFLIGHT_PYTHON:-python3}"
# shellcheck source=../06-packaging/check-ort-provenance.sh
source "${CENSUS}"

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT

CHAIN_SHA="$(printf 'c%.0s' {1..64})"
FOREIGN_SHA="$(printf 'f%.0s' {1..64})"
_fact() { local IFS=$'\t'; printf '%s\n' "$*"; }
# A healthy image's facts: chain roots, one prefix, its core lib, a capi copy, a registered consumer.
_base() {
  local _r
  while IFS= read -r _r; do _fact CHAIN "${_r}"; done < <(ort_census_chain_roots)
  _fact ALLOW /usr/local/lib/onnxruntime-cpu
  _fact REF "${CHAIN_SHA}" /usr/local/lib/onnxruntime-cpu/lib/libonnxruntime.so.1.30.0 '/opt/onnxruntime|/opt/onnxruntime/include'
  _fact CORE "${CHAIN_SHA}" /usr/local/lib/onnxruntime-cpu/lib/libonnxruntime.so.1.30.0
  _fact BIN "${CHAIN_SHA}" /usr/local/lib/onnxruntime-cpu/lib/libonnxruntime.so.1.30.0 /opt/onnxruntime name
  _fact BIN "${CHAIN_SHA}" /opt/venv/lib/python3.14/site-packages/onnxruntime/capi/libonnxruntime.so.1.30.0 /opt/onnxruntime name
  _fact USE /opt/ffmpeg/lib/libavfilter.so.11 ffmpeg OrtGetApiBase libonnxruntime.so.1 "${FOREIGN_SHA}"
  _fact RES /opt/ffmpeg/lib/libavfilter.so.11 libonnxruntime.so.1 /usr/local/lib/onnxruntime-cpu/lib/libonnxruntime.so.1.30.0 "${CHAIN_SHA}"
  _fact DIST /opt/venv/lib/python3.14/site-packages onnxruntime
  _fact STAMP ffmpeg /opt/ffmpeg/ort-provenance/ffmpeg.json ffmpeg "${CHAIN_SHA}"
}
_done() { _fact PROBE_DONE; }
_v() { ort_census_verdicts "$1" "${2:-0}" amd64 "${@:3}"; }

t_case "a healthy image has no finding, armed or not"
t_assert_eq "" "$(_v "$(_base; _done)")" "clean"
t_assert_eq "" "$(_v "$(_base; _done)" 1)" "clean with STAMP armed"
t_assert_eq "" "$(_v "$(_base; _done | sed 's/$/\r/')")" "CRLF probe text (python on Windows) reads the same"

t_case "FOREIGN: another build root, POSIX or Windows, under any name"
t_assert_contains "$(_v "$(_base; _fact BIN "${FOREIGN_SHA}" /opt/x/libfoo.so 'C:\__w\1\s' fp; _done)")" \
  "FOREIGN	/opt/x/libfoo.so	built under C:\\__w\\1\\s" "Windows ML's root, renamed"
t_assert_contains "$(_v "$(_base; _fact BIN "${FOREIGN_SHA}" /opt/x/libonnxruntime.so.1 '/home/tlwu/onnxruntime|/opt/onnxruntime' name; _done)")" \
  "FOREIGN	/opt/x/libonnxruntime.so.1	built under /home/tlwu/onnxruntime" "a foreign root wins over a chain one"
t_assert_contains "$(_v "$(_base; _fact BIN "${FOREIGN_SHA}" /opt/x/libonnxruntime.so '|' name; _done)")" \
  "FOREIGN	/opt/x/libonnxruntime.so	built with relative" "relative source paths"
t_assert_contains "$(_v "$(_base; _fact BIN "${FOREIGN_SHA}" /opt/x/libonnxruntime.so . name; _done)")" \
  "FOREIGN	/opt/x/libonnxruntime.so	built with relative" "a lone relative root, as the probe prints it ('.')"
t_assert_contains "$(_v "$(_base; _fact REF "${FOREIGN_SHA}" /usr/local/lib/onnxruntime-cpu/lib/libx.so .; _done)")" \
  "FOREIGN	/usr/local/lib/onnxruntime-cpu/lib/libx.so	the chain reference itself was built under ." "a reference with relative roots only is not the chain"

t_case "STALE: the chain's root, other bytes; the capi arm names a missing manifest"
t_assert_contains "$(_v "$(_base; _fact BIN "${FOREIGN_SHA}" /opt/old/libonnxruntime.so.1 /opt/onnxruntime name; _done)")" \
  "STALE	/opt/old/libonnxruntime.so.1" "stale chain build"
t_assert_contains "$(_v "$(_base; _fact NOMANIFEST /usr/local/lib/onnxruntime-cpu/ort-provenance.sha256; \
  _fact BIN "${FOREIGN_SHA}" /opt/venv/lib/python3.14/site-packages/onnxruntime/capi/onnxruntime_pybind11_state.so /opt/onnxruntime name; _done)")" \
  "no chain wheel manifest at /usr/local/lib/onnxruntime-cpu/ort-provenance.sha256" "the hint names the cause"
t_assert_contains "$(_v "$(_base; _fact BIN "${FOREIGN_SHA}" /opt/onnxruntime-android-x/libonnxruntime.so '/opt/onnxruntime-androidx' name; _done)")" \
  "FOREIGN" "a root that merely starts with a chain root's text is not under it"

t_case "UNPROVEN: an ORT name, no fingerprint, foreign bytes; an unreadable ORT file"
t_assert_contains "$(_v "$(_base; _fact BIN "${FOREIGN_SHA}" /opt/ep/libonnxruntime_providers_webgpu.so - name; _done)")" \
  "UNPROVEN	/opt/ep/libonnxruntime_providers_webgpu.so" "prebuilt EP"
t_assert_contains "$(_v "$(_base; _fact UNREAD /opt/x/libonnxruntime.so 'Permission denied'; _done)")" \
  "UNPROVEN	/opt/x/libonnxruntime.so	unreadable" "unreadable is not clean"

t_case "ELSEWHERE: a chain copy outside its homes; capi and archives in a home are fine"
t_assert_contains "$(_v "$(_base; _fact BIN "${CHAIN_SHA}" /opt/opencv5/lib/libonnxruntime.so.1.30.0 /opt/onnxruntime name; _done)")" \
  "ELSEWHERE	/opt/opencv5/lib/libonnxruntime.so.1.30.0" "OpenCV's install-rule copy"
t_assert_eq "" "$(_v "$(_base; _fact BIN "${CHAIN_SHA}" '/usr/local/lib/onnxruntime-cpu/w.whl!onnxruntime/capi/x.so' - name; _done)")" \
  "a member of an archive inside a home"
t_assert_eq "" "$(_v "$(_base | grep -v -e '^ALLOW'; _fact BIN "${CHAIN_SHA}" /opt/opencv5/lib/libonnxruntime.so.1.30.0 - name; _done)")" \
  "no ALLOW line (tree mode) = no ELSEWHERE arm"

t_case "the cp314t twin store: an ORT twin's chain member is at home there, another bytes are not"
t_assert_eq "" "$(_v "$(_base; _fact BIN "${CHAIN_SHA}" '/opt/wheels-free-threaded/onnxruntime_dnnl-1.30.0-cp314-cp314t-linux_x86_64.whl!onnxruntime/capi/libonnxruntime.so.1.30.0' /opt/onnxruntime name; _done)")" \
  "a twin's chain member in the twin store"
t_assert_contains "$(_v "$(_base; _fact BIN "${FOREIGN_SHA}" '/opt/wheels-free-threaded/onnxruntime_dnnl-1.30.0-cp314-cp314t-linux_x86_64.whl!onnxruntime/capi/onnxruntime_pybind11_state.so' /opt/onnxruntime name; _done)")" \
  "STALE	/opt/wheels-free-threaded/onnxruntime_dnnl-1.30.0-cp314-cp314t-linux_x86_64.whl!onnxruntime/capi/onnxruntime_pybind11_state.so" "a twin member no cp314t manifest row names"
t_assert_contains "$(_v "$(_base; _fact BIN "${CHAIN_SHA}" '/opt/wheels-free-threaded/other-1-cp314-cp314t-linux_x86_64.whl!libonnxruntime.so.1.30.0' /opt/onnxruntime name; _done)")" \
  "ELSEWHERE	/opt/wheels-free-threaded/other-1-cp314-cp314t-linux_x86_64.whl!libonnxruntime.so.1.30.0" "only an ORT twin may carry ORT there"

t_case "UNREGISTERED: an ORT user outside the contract; tree mode and chain artefacts are exempt"
t_assert_contains "$(_v "$(_base; _fact USE /opt/app/libmystery.so - OrtGetApiBase - "${FOREIGN_SHA}"; _done)")" \
  "UNREGISTERED	/opt/app/libmystery.so" "unregistered"
t_assert_eq "" "$(_v "$(_base; _fact USE /opt/app/libmystery.so '*' OrtGetApiBase - "${FOREIGN_SHA}"; _done)")" "no contract = no arm"
t_assert_eq "" "$(_v "$(_base; _fact REF "${FOREIGN_SHA}" /opt/android/onnxruntime/lib/libonnxruntime4j_jni.so -; \
  _fact USE /opt/android/onnxruntime/lib/libonnxruntime4j_jni.so - OrtGetApiBase - "${FOREIGN_SHA}"; _done)")" "a chain file is not a consumer"

t_case "STAMP (armed only): missing, another consumer's, another ORT's"
t_assert_contains "$(_v "$(_base | grep -v -e '^STAMP'; _fact STAMP ffmpeg /opt/ffmpeg/ort-provenance/ffmpeg.json MISSING -; _done)" 1)" \
  "STAMP	/opt/ffmpeg/ort-provenance/ffmpeg.json" "missing"
t_assert_contains "$(_v "$(_base | grep -v -e '^STAMP'; _fact STAMP ffmpeg /opt/ffmpeg/ort-provenance/ffmpeg.json opencv "${CHAIN_SHA}"; _done)" 1)" \
  "STAMP	" "another consumer's stamp"
t_assert_contains "$(_v "$(_base | grep -v -e '^STAMP'; _fact STAMP ffmpeg /opt/ffmpeg/ort-provenance/ffmpeg.json ffmpeg "${FOREIGN_SHA}"; _done)" 1)" \
  "STAMP	" "gated against another ORT"
t_assert_eq "" "$(_v "$(_base | grep -v -e '^STAMP'; _fact STAMP ffmpeg /opt/ffmpeg/ort-provenance/ffmpeg.json MISSING -; _done)" 0)" "unarmed"
t_assert_eq "" "$(_v "$(_base | grep -v -e '^STAMP'; _fact STAMP opencv /opt/opencv5/ort-provenance/opencv.json MISSING -; _fact STAMP ffmpeg /opt/ffmpeg/ort-provenance/ffmpeg.json ffmpeg "${CHAIN_SHA}"; _done)" 1)" \
  "an absent consumer needs no stamp"

t_case "DIST: two distributions own the onnxruntime import package"
t_assert_contains "$(_v "$(_base; _fact DIST /opt/venv/lib/python3.14/site-packages onnxruntime,onnxruntime-gpu; _done)")" \
  "DIST	/opt/venv/lib/python3.14/site-packages" "two owners"

t_case "UNRESOLVED: nothing on the search path, or a non-chain file first"
t_assert_contains "$(_v "$(_base; _fact RES /opt/app/libx.so libonnxruntime.so.1 - -; _done)")" \
  "UNRESOLVED	/opt/app/libx.so	no libonnxruntime.so.1" "nothing found"
t_assert_contains "$(_v "$(_base; _fact RES /opt/app/libx.so libonnxruntime.so.1 /opt/opencv5/lib/libonnxruntime.so.1 "${FOREIGN_SHA}"; _done)")" \
  "resolves to /opt/opencv5/lib/libonnxruntime.so.1, which is not the chain ORT" "shadowed"

t_case "NONE: no probe marker, no reference, no ORT binary"
t_assert_contains "$(_v "$(_base)")" "NONE	-	the probe did not complete" "no PROBE_DONE"
t_assert_contains "$(_v "$(_base | grep -v -e '^REF'; _done)")" "NONE	-	no chain ORT reference" "empty reference"
t_assert_contains "$(_v "$(_base | grep -v -e '^BIN'; _done)")" "NONE	-	the scan found no ORT binary" "nothing scanned"
t_assert_contains "$(_v "")" "NONE" "no probe output at all"

t_case "the reference itself must carry a chain root; a manifest row is graded by the bytes that match it"
t_assert_contains "$(_v "$(_base; _fact REF "${FOREIGN_SHA}" /usr/local/lib/onnxruntime-gpu/lib/libonnxruntime_providers_cuda.so 'N:\_work\1\s'; _done)")" \
  "FOREIGN	/usr/local/lib/onnxruntime-gpu/lib/libonnxruntime_providers_cuda.so	the chain reference itself" "reference self-check"
t_assert_eq "" "$(_v "$(_base; _fact REF "${FOREIGN_SHA}" 'w.whl!onnxruntime/capi/x.so' '?'; _done)")" "manifest rows carry no roots"
_capi=/opt/venv/lib/python3.14/site-packages/onnxruntime/capi/onnxruntime_pybind11_state.so
_mrow() { _fact REF "${FOREIGN_SHA}" 'w.whl!onnxruntime/capi/onnxruntime_pybind11_state.so' '?'; }
t_assert_contains "$(_v "$(_base; _mrow; _fact BIN "${FOREIGN_SHA}" "${_capi}" '/home/tlwu/onnxruntime|N:\_work\1\s' name; _done)")" \
  "FOREIGN	${_capi}	its sha is a chain wheel manifest row, but it was built under /home/tlwu/onnxruntime, N:\\_work\\1\\s" \
  "a manifest does not make PyPI's bytes chain"
t_assert_eq "" "$(_v "$(_base; _mrow; _fact BIN "${FOREIGN_SHA}" "${_capi}" /opt/onnxruntime name; _done)")" "a chain-rooted manifest member"
t_assert_eq "" "$(_v "$(_base; _mrow; _fact BIN "${FOREIGN_SHA}" "${_capi}" - name; _done)")" "an unfingerprinted one (providers_shared)"

t_case "exemptions waive one path, and fail when stale or malformed; another arch's entry waives nothing"
_bad="$(_base; _fact BIN "${CHAIN_SHA}" /opt/opencv5/lib/libonnxruntime.so.1 - name; _done)"
t_assert_contains "$(_v "${_bad}" 0 'amd64:/opt/opencv5/lib/libonnxruntime.so.1:item 6')" \
  "EXEMPT	/opt/opencv5/lib/libonnxruntime.so.1" "waived, still printed"
t_assert_contains "$(_v "${_bad}" 0 'arm64:/opt/opencv5/lib/libonnxruntime.so.1:item 6')" "ELSEWHERE" "another arch"
t_assert_contains "$(_v "$(_base; _done)" 0 '*:/opt/gone.so:fixed')" "EXEMPT-STALE	/opt/gone.so" "stale"
t_assert_contains "$(_v "$(_base; _done)" 0 'no-colons')" "EXEMPT-STALE	no-colons	malformed" "malformed"

# ---- the probe, over synthetic ELF trees ------------------------------------------------------------
PROBE="$(_ort_host_dir "${PKG}")/ort_census_probe.py"
_probe() { MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*' "${PY}" "${PROBE}" "$@"; }
# The symbol option retains the ORT export variants; the shared fixture owns the ELF layout.
_elf() { t_write_synthetic_elf "${PY}" --symbol "${ORT_TEST_SYM:-}" "$@"; }
CHAIN_SRC=/opt/onnxruntime/onnxruntime/core/session/inference_session.cc
WINML_SRC='C:\__w\1\s\onnxruntime\core\session\inference_session.cc'
# FFmpeg compiles its configure line into every lib and tool, and the chain's names an ORT include dir.
FFMPEG_CONFIG="--enable-libonnxruntime --extra-cflags='-I/usr/local/lib/onnxruntime-cpu/include -I/usr/local/lib/onnxruntime-cpu/include/onnxruntime/core/session' --extra-ldflags=-L/usr/local/lib/onnxruntime-cpu/lib"

_ref="${_work}/ref"
_elf "${_ref}/lib/libonnxruntime.so.1" "" "" "${CHAIN_SRC}" OrtGetApiBase
_bundle="${_work}/bundle"
_elf "${_bundle}/lib/libAccelerANTgine.so" libonnxruntime.so.1 '$ORIGIN' OrtGetApiBase
cp "${_ref}/lib/libonnxruntime.so.1" "${_bundle}/lib/"

t_case "G6: a bundle carrying the chain ORT beside its importer passes (main, exit 0)"
t_assert_eq 0 "$(t_rc bash "${CENSUS}" --reference "${_ref}/lib" "${_bundle}")" "clean bundle"
t_assert_contains "$(bash "${CENSUS}" --reference "${_ref}/lib" "${_bundle}" 2>&1)" "ORT census PASS" "says so"

t_case "G6 models an explicit launcher path without rewriting a plugin's ELF"
_loader_bundle="${_work}/loader-bundle"
_elf "${_loader_bundle}/lib/libmigraphx-ep.so" libonnxruntime.so.1 "" OrtGetApiBase
cp "${_ref}/lib/libonnxruntime.so.1" "${_loader_bundle}/lib/"
t_assert_eq 1 "$(t_rc bash "${CENSUS}" --reference "${_ref}/lib" "${_loader_bundle}")" "default search stays strict"
t_assert_eq 0 "$(t_rc bash "${CENSUS}" --reference "${_ref}/lib" --ld-library-path /lib "${_loader_bundle}")" "explicit launcher path resolves the image core"
_elf "${_loader_bundle}/first/libonnxruntime.so.1" "" "" "${WINML_SRC}"
_out="$(bash "${CENSUS}" --reference "${_ref}/lib" --ld-library-path /first:/lib "${_loader_bundle}" 2>&1)"
t_assert_contains "${_out}" "UNRESOLVED   /lib/libmigraphx-ep.so -- libonnxruntime.so.1 resolves to /first/libonnxruntime.so.1" "earlier foreign core stays fatal"
mv "${_loader_bundle}/lib/libonnxruntime.so.1" "${_work}/saved-loader-core"
t_assert_eq 1 "$(t_rc bash "${CENSUS}" --reference "${_ref}/lib" --ld-library-path /lib "${_loader_bundle}")" "an explicit path cannot supply missing bytes"

t_case "G6: a stale copy, an importer without RUNPATH, a renamed foreign ORT and a foreign wheel fail (exit 1)"
_elf "${_work}/ref2/lib/libonnxruntime.so.1" "" "" "${CHAIN_SRC}" 'FileVersion 1.31'
_out="$(bash "${CENSUS}" --reference "${_work}/ref2/lib" "${_bundle}" 2>&1)"
t_assert_contains "${_out}" "STALE        /lib/libonnxruntime.so.1" "the bundle's copy is not this chain"
t_assert_contains "${_out}" "UNRESOLVED   /lib/libAccelerANTgine.so -- libonnxruntime.so.1 resolves to /lib/libonnxruntime.so.1" "resolved, but to a stale file"
t_assert_eq 1 "$(t_rc bash "${CENSUS}" --reference "${_work}/ref2/lib" "${_bundle}")" "exit 1"
_elf "${_bundle}/bin/libhelper.so" libonnxruntime.so.1 "" OrtGetApiBase
_elf "${_bundle}/lib/libvendored.so" "" "" "${WINML_SRC}"
_elf "${_work}/pypi/libonnxruntime.so.1" "" "" '/home/tlwu/onnxruntime/onnxruntime/core/x.cc'
(cd "${_work}/pypi" && "${PY}" -c 'import zipfile; z = zipfile.ZipFile("../bundle/onnxruntime-1.27.0-cp314-cp314-manylinux_2_28_x86_64.whl", "w"); z.write("libonnxruntime.so.1", "onnxruntime/capi/libonnxruntime.so.1"); z.close()')
_out="$(bash "${CENSUS}" --reference "${_ref}/lib" "${_bundle}" 2>&1)"
t_assert_contains "${_out}" "UNRESOLVED   /bin/libhelper.so -- no libonnxruntime.so.1 on its ld.so search path" "no RUNPATH, no copy"
t_assert_contains "${_out}" "FOREIGN      /lib/libvendored.so -- built under C:\\__w\\1\\s" "renamed, found by content"
t_assert_contains "${_out}" "FOREIGN      /onnxruntime-1.27.0-cp314-cp314-manylinux_2_28_x86_64.whl!onnxruntime/capi/libonnxruntime.so.1" "a wheel member"
t_assert_eq 2 "$(t_rc bash "${CENSUS}")" "no directory = usage error"

t_case "a dlopen user's RUNPATH resolves the one versioned core a wheel ships, which must still be the chain's"
# OrchestrANT's orchestrant._oxidant: no DT_NEEDED, a RUNPATH to the chain wheel's capi, the core under its full version.
_py="${_work}/py-bundle/site-packages"
_elf "${_py}/orchestrant/_oxidant.so" "" '$ORIGIN/../onnxruntime/capi' OrtGetApiBase
mkdir -p "${_py}/onnxruntime/capi"
cp "${_ref}/lib/libonnxruntime.so.1" "${_py}/onnxruntime/capi/libonnxruntime.so.1.31.1"
t_assert_eq 0 "$(t_rc bash "${CENSUS}" --reference "${_ref}/lib" "${_work}/py-bundle")" "the chain core beside it passes"
_elf "${_py}/orchestrant/_nopath.so" "" "" OrtGetApiBase
_out="$(bash "${CENSUS}" --reference "${_ref}/lib" "${_work}/py-bundle" 2>&1)"
t_assert_contains "${_out}" "UNRESOLVED   /site-packages/orchestrant/_nopath.so -- no libonnxruntime.so on its ld.so search path" "no RUNPATH stays unresolved"
rm "${_py}/orchestrant/_nopath.so"
cp "${_ref}/lib/libonnxruntime.so.1" "${_py}/onnxruntime/capi/libonnxruntime.so.1.30.0"
t_assert_eq 1 "$(t_rc bash "${CENSUS}" --reference "${_ref}/lib" "${_work}/py-bundle")" "two versioned cores name no one file"
rm "${_py}/onnxruntime/capi/libonnxruntime.so.1.30.0"
# The amd bundle: the plugin MIGraphX EP's core libonnxruntime.so.1 beside the wheel's full-version core.
cp "${_ref}/lib/libonnxruntime.so.1" "${_py}/onnxruntime/capi/libonnxruntime.so.1"
t_assert_eq 0 "$(t_rc bash "${CENSUS}" --reference "${_ref}/lib" "${_work}/py-bundle")" "the plugin core beside the wheel's names no second one"
rm "${_py}/onnxruntime/capi/libonnxruntime.so.1"
_elf "${_py}/onnxruntime/capi/libonnxruntime.so.1.31.1" "" "" "${WINML_SRC}"
_out="$(bash "${CENSUS}" --reference "${_ref}/lib" "${_work}/py-bundle" 2>&1)"
t_assert_contains "${_out}" "UNRESOLVED   /site-packages/orchestrant/_oxidant.so -- libonnxruntime.so resolves to /site-packages/onnxruntime/capi/libonnxruntime.so.1.31.1, which is not the chain ORT" "a foreign core stays fatal"

t_case "the fingerprint is a whole NUL-terminated ORT source path; a directory literal is not one"
# The roots roots_in reads off each buffer ('.' = relative), ';'-separated.
_roots() {
  MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*' "${PY}" - "$(_ort_host_dir "${PKG}")" "${FFMPEG_CONFIG}" <<'PY' | tr -d '\r'
import sys

sys.dont_write_bytecode = True  # no __pycache__ in a tree that is a build context
sys.path.insert(0, sys.argv[1])
import ort_census_probe as p

FFMPEG_CONFIG = sys.argv[2]
print(";".join("|".join(r or "." for r in p.roots_in(buf)) for buf in (
    b"\0/opt/onnxruntime/onnxruntime/core/session/inference_session.cc\0",
    b"\0C:\\temp\\onnx-src\\onnxruntime\\core\\providers\\dml\\a.cpp\0",
    b"\0/opt/onnxruntime/onnxruntime/contrib_ops/cuda/bert/b.cuh",
    b"invalid Once state/opt/onnxruntime/onnxruntime/core//workspace/x/crates/inferenceresources\0",
    b"invalid Once stateC:\\temp\\onnx-src\\onnxruntime\\core\\C:\\ws\\crates\\inferenceresources\0",
    b"\0/opt/onnxruntime/onnxruntime/core/x.hpp is missing\0",
    b"\0" + FFMPEG_CONFIG.encode() + b"\0",
)))
PY
}
t_assert_eq '/opt/onnxruntime;C:\temp\onnx-src;/opt/onnxruntime;;;;' "$(_roots)" \
  "__FILE__ paths (.cc, .cpp, a .cuh at the end of the data) count; directory strings (rustc-packed, FFmpeg's configure line) and a path-shaped word without its NUL do not"

# What OxidANT da6b2e8's liboxidant.so carries: rustc packs &str literals with no NUL between them.
OXIDANT_RUN='Failed to run ONNX model (ort)internal error: entered unreachable code: invalid Once state/opt/onnxruntime/onnxruntime/core//workspace/third_party/OxidANT/crates/inferenceresourcesmodelsyolov10m.onnxModel returned no outputs'
_dl="${_work}/dlopen"
_elf "${_dl}/lib/liboxidant.so" "" '$ORIGIN' "${OXIDANT_RUN}" OrtGetApiBase
cp "${_ref}/lib/libonnxruntime.so.1" "${_dl}/lib/libonnxruntime.so"
mapfile -t _targs < <(_ort_census_tree_args "${_dl}" "${_ref}/lib" "")

t_case "G6: a dlopen-only consumer naming the chain directory is an importer and passes beside the chain ORT"
_facts="$(_probe "${_targs[@]}" | tr -d '\r')"
t_assert_contains "${_facts}" "USE	/lib/liboxidant.so	*	OrtGetApiBase" "an importer"
t_assert_contains "${_facts}" "RES	/lib/liboxidant.so	libonnxruntime.so	/lib/libonnxruntime.so" "resolved through its \$ORIGIN RUNPATH"
t_assert_eq "" "$(printf '%s\n' "${_facts}" | grep -e '^BIN.*liboxidant' || true)" "never an ORT instance"
t_assert_eq 0 "$(t_rc bash "${CENSUS}" --reference "${_ref}/lib" "${_dl}")" "exit 0"

t_case "G6: the same consumer with no ORT beside it, or a one-byte-off one, fails (mutations)"
cp "${_ref}/lib/libonnxruntime.so.1" "${_dl}/lib/libonnxruntime.so"
printf 'x' >> "${_dl}/lib/libonnxruntime.so"
_out="$(bash "${CENSUS}" --reference "${_ref}/lib" "${_dl}" 2>&1)"
t_assert_contains "${_out}" "STALE        /lib/libonnxruntime.so" "the copy is not this chain"
t_assert_contains "${_out}" "UNRESOLVED   /lib/liboxidant.so -- libonnxruntime.so resolves to /lib/libonnxruntime.so, which is not the chain ORT" "and it loads that copy"
rm -f "${_dl}/lib/libonnxruntime.so"
_out="$(bash "${CENSUS}" --reference "${_ref}/lib" "${_dl}" 2>&1)"
t_assert_contains "${_out}" "UNRESOLVED   /lib/liboxidant.so -- no libonnxruntime.so on its ld.so search path" "nothing to dlopen"
t_assert_eq 1 "$(t_rc bash "${CENSUS}" --reference "${_ref}/lib" "${_dl}")" "exit 1"

t_case "G6: an ORT built with relative source paths is FOREIGN, not an unfingerprinted UNPROVEN"
_elf "${_work}/rel/lib/libonnxruntime.so.1" "" "" 'onnxruntime/core/session/inference_session.cc' OrtGetApiBase
t_assert_contains "$(bash "${CENSUS}" --reference "${_ref}/lib" "${_work}/rel" 2>&1)" \
  "FOREIGN      /lib/libonnxruntime.so.1 -- built with relative (remapped) source paths" "a lone relative root survives the probe"

_ren="${_work}/renamed"
mkdir -p "${_ren}/lib"
cp "${_ref}/lib/libonnxruntime.so.1" "${_ren}/lib/libonnxruntime.so"
mapfile -t _targs < <(_ort_census_tree_args "${_ren}" "${_ref}/lib" "")
# _ren_census <gnu|sysv>:<shndx> : libhelper.so with that OrtGetApiBase symbol beside the chain ORT; facts, verdicts, exit.
_ren_census() {
  local out rc
  ORT_TEST_SYM="$1" _elf "${_ren}/lib/libhelper.so" "" '$ORIGIN'
  out="$(bash "${CENSUS}" --reference "${_ref}/lib" "${_ren}" 2>&1)"
  rc=$?
  printf '%s\n%s\nexit %s\n' "$(_probe "${_targs[@]}" | tr -d '\r')" "${out}" "${rc}"
}

t_case "G6: a file that DEFINES OrtGetApiBase is ORT under any name; one that imports it is an importer (mutations)"
# With an $ORIGIN RUNPATH beside the chain ORT an importer's modeled dlopen passes, so a renamed ORT must not be one.
for _style in gnu sysv; do
  _r="$(_ren_census "${_style}:11")"
  t_assert_contains "${_r}" "	/lib/libhelper.so	-	def" "an ORT instance by its dynamic symbols (${_style})"
  t_assert_contains "${_r}" "UNPROVEN     /lib/libhelper.so -- an ORT under another name (it defines OrtGetApiBase)" "graded by its bytes (${_style})"
  t_assert_contains "${_r}" "exit 1" "and red (${_style})"
  _r="$(_ren_census "${_style}:0")"
  t_assert_contains "${_r}" "USE	/lib/libhelper.so	*	OrtGetApiBase" "an undefined symbol is a reference (${_style})"
  t_assert_contains "${_r}" "exit 0" "resolved to the chain ORT beside it (${_style})"
done

# A native AMD package: the plugin module must stay the image's bytes, so it has no run path, and the launcher's library path finds the core.
_pkg="${_work}/package"
_elf "${_pkg}/lib/libmigraphx-ep.so" libonnxruntime.so.1 "" CreateEpFactories
cp "${_ref}/lib/libonnxruntime.so.1" "${_pkg}/lib/"
mkdir -p "${_pkg}/lib/glibc" "${_pkg}/alt"
_module_res="UNRESOLVED   /lib/libmigraphx-ep.so -- libonnxruntime.so.1 resolves to"
# _census <census args>...: the census's lines against the reference fixture, then "exit <status>".
_census() {
  local out rc
  out="$(bash "${CENSUS}" --reference "${_ref}/lib" "$@" 2>&1)"
  rc=$?
  printf '%s\nexit %s\n' "${out}" "${rc}"
}

t_case "G6 --library-path: a module without a run path is UNRESOLVED alone and resolves on the launcher's library path"
t_assert_eq "  UNRESOLVED   /lib/libmigraphx-ep.so -- no libonnxruntime.so.1 on its ld.so search path
ORT census FAILED: 1 finding(s) in ${_pkg}
exit 1" "$(_census "${_pkg}")" "without the option, as before"
t_assert_eq "" "$(_ort_census_tree_args "${_pkg}" "${_ref}/lib" "" | grep -e 'ld-library-path' || true)" "no option, no library path for the probe"
t_assert_eq "ORT census PASS: every ONNX Runtime binary in ${_pkg} (library path lib/glibc:lib) is the chain build
exit 0" "$(_census --library-path lib/glibc:lib "${_pkg}")" "passes, and says what it assumed"
t_assert_eq "/lib/glibc:/lib:/" "$(_ort_census_library_path "${_pkg}" "lib/glibc/:./lib:.")" "the probe gets paths below its root, never host paths"
mapfile -t _targs < <(_ort_census_tree_args "${_pkg}" "${_ref}/lib" "" /lib/glibc:/lib)
t_assert_contains "$(_probe "${_targs[@]}" | tr -d '\r')" "RES	/lib/libmigraphx-ep.so	libonnxruntime.so.1	/lib/libonnxruntime.so.1" "found in the bundle's own lib"
t_assert_contains "$(bash "${CENSUS}" --help)" "[--library-path DIR[:DIR...]] BUNDLE" "the usage names it"

t_case "G6 --library-path: what the import resolves to must still be the chain ORT, in the loader's order"
_elf "${_pkg}/lib/glibc/libonnxruntime.so.1" "" "" "${WINML_SRC}"
_r="$(_census --library-path lib/glibc:lib "${_pkg}")"
t_assert_contains "${_r}" "${_module_res} /lib/glibc/libonnxruntime.so.1, which is not the chain ORT" "the first entry wins, and it is foreign"
t_assert_contains "${_r}" "ORT census FAILED: 2 finding(s) in ${_pkg} (library path lib/glibc:lib)
exit 1" "the foreign file and the import, red"
mv "${_pkg}/lib/glibc/libonnxruntime.so.1" "${_pkg}/lib/libonnxruntime.so.1"
t_assert_contains "$(_census --library-path lib/glibc:lib "${_pkg}")" "${_module_res} /lib/libonnxruntime.so.1, which is not the chain ORT" "a foreign core beside the module"
mv "${_pkg}/lib/libonnxruntime.so.1" "${_pkg}/alt/libonnxruntime.so.1"
cp "${_ref}/lib/libonnxruntime.so.1" "${_pkg}/lib/"
_elf "${_pkg}/lib/libAccelerANTgine.so" libonnxruntime.so.1 '$ORIGIN' OrtGetApiBase
t_assert_contains "$(_census --library-path alt:lib "${_pkg}")" "UNRESOLVED   /lib/libAccelerANTgine.so -- libonnxruntime.so.1 resolves to /alt/libonnxruntime.so.1" \
  "a library path precedes the importer's own RUNPATH"
rm -f "${_pkg}/alt/libonnxruntime.so.1" "${_pkg}/lib/libAccelerANTgine.so"

t_case "G6 --library-path: a path outside the bundle, a missing one, an empty one and --image are usage errors (exit 2)"
# _refused <reason> <census args>...: that reason alone, exit 2, and no census ran.
_refused() { t_assert_eq "check-ort-provenance: --library-path $1"$'\n'"exit 2" "$(_census "${@:2}")" "refused: ${*:2}"; }
_refused "entry 'lib/nope' is no directory inside ${_pkg}" --library-path lib/nope:lib "${_pkg}"
_refused "entry '/lib' is absolute; name it relative to the bundle root" --library-path /lib "${_pkg}"
_refused "entry '${_pkg}/lib' is absolute; name it relative to the bundle root" --library-path "${_pkg}/lib" "${_pkg}"
_refused "entry '../ref/lib' leaves the bundle" --library-path ../ref/lib "${_pkg}"
_refused "entry 'lib/../lib' leaves the bundle" --library-path lib/../lib "${_pkg}"
_refused "needs DIR[:DIR...] with no empty entry, not ''" --library-path '' "${_pkg}"
_refused "needs DIR[:DIR...] with no empty entry, not 'lib::lib'" --library-path lib::lib "${_pkg}"
_refused "needs DIR[:DIR...] with no empty entry, not 'lib"$'\n'"lib'" --library-path $'lib\nlib' "${_pkg}"
_refused "needs DIR[:DIR...] with no empty entry, not ''" "${_pkg}" --library-path
if t_posix_symlinks; then
  ln -s "${_ref}/lib" "${_pkg}/out"
  _refused "entry 'out' is no directory inside ${_pkg}" --library-path out "${_pkg}"
  rm -f "${_pkg}/out"
else
  echo "  note: this host cannot create symlinks; the link-out-of-the-bundle case runs where it can"
fi
# The loader opens what a stated directory names: such a name is the hit, and the chain core behind it proves nothing.
mkdir "${_pkg}/lib/glibc/libonnxruntime.so.1"
t_assert_contains "$(_census --library-path lib/glibc:lib "${_pkg}")" "${_module_res} /lib/glibc/libonnxruntime.so.1, which is not the chain ORT" \
  "a directory of the import's name on the stated path ends the search"
rmdir "${_pkg}/lib/glibc/libonnxruntime.so.1"
if t_posix_symlinks; then
  ln -s "${_ref}/lib/libonnxruntime.so.1" "${_pkg}/lib/glibc/libonnxruntime.so.1"
  t_assert_contains "$(_census --library-path lib/glibc:lib "${_pkg}")" "${_module_res} /lib/glibc/libonnxruntime.so.1, which is not the chain ORT" \
    "a link out of the bundle ends it too, even to the chain's own file"
  rm -f "${_pkg}/lib/glibc/libonnxruntime.so.1"
fi
t_assert_contains "$(_census --library-path lib/glibc:lib "${_pkg}")" "ORT census PASS" "the clean package passes again"
_out="$(_ort_census_run() { echo "ORT census ran: $*"; }; ort_census_main --image --library-path lib 2>&1; echo "exit $?")"
t_assert_eq "check-ort-provenance: --library-path describes a bundle's launcher; --image reads the system's own LD_LIBRARY_PATH
exit 2" "${_out}" "--image is refused before any scan"

t_case "G6 --library-path: a Python bundle's capi holds the plugin and the chain core its launcher's library path finds"
_capi=runtime/lib/python3.15/site-packages/onnxruntime/capi
_pyb="${_work}/python-bundle"
_elf "${_pyb}/${_capi}/libmigraphx-ep.so" libonnxruntime.so.1 "" CreateEpFactories
cp "${_ref}/lib/libonnxruntime.so.1" "${_pyb}/${_capi}/libonnxruntime.so.1"
t_assert_contains "$(_census "${_pyb}")" "UNRESOLVED   /${_capi}/libmigraphx-ep.so -- no libonnxruntime.so.1 on its ld.so search path" \
  "what OrchestrANT's AMD inventory met, without the path"
t_assert_contains "$(_census --library-path "${_capi}" "${_pyb}")" "ORT census PASS: every ONNX Runtime binary in ${_pyb} (library path ${_capi})" \
  "python-app-bundle.sh states capi, which every launcher hands the loader"
_elf "${_pyb}/${_capi}/libonnxruntime.so.1" "" "" "${WINML_SRC}"
t_assert_contains "$(_census --library-path "${_capi}" "${_pyb}")" \
  "UNRESOLVED   /${_capi}/libmigraphx-ep.so -- libonnxruntime.so.1 resolves to /${_capi}/libonnxruntime.so.1, which is not the chain ORT" \
  "a core there that is not the chain's stays red"

t_case "G1 image mode: ld.so.conf order and LD_LIBRARY_PATH decide which copy an importer gets"
_img="${_work}/img"
mkdir -p "${_img}/etc/ld.so.conf.d"
printf 'include /etc/ld.so.conf.d/*.conf\n' > "${_img}/etc/ld.so.conf"
printf '/opt/opencv5/lib\n' > "${_img}/etc/ld.so.conf.d/000-opencv.conf"
printf '/usr/local/lib/onnxruntime-cpu/lib\n' > "${_img}/etc/ld.so.conf.d/onnxruntime.conf"
_elf "${_img}/usr/local/lib/onnxruntime-cpu/lib/libonnxruntime.so.1" "" "" "${CHAIN_SRC}" OrtGetApiBase
_elf "${_img}/opt/ffmpeg/lib/libavfilter.so.11" libonnxruntime.so.1 "" OrtGetApiBase "${FFMPEG_CONFIG}"
mkdir -p "${_img}/opt/opencv5/lib" "${_img}/opt/venv/lib/python3.14/site-packages/onnxruntime/capi"
cp "${_img}/usr/local/lib/onnxruntime-cpu/lib/libonnxruntime.so.1" "${_img}/opt/opencv5/lib/"
cp "${_img}/usr/local/lib/onnxruntime-cpu/lib/libonnxruntime.so.1" "${_img}/opt/venv/lib/python3.14/site-packages/onnxruntime/capi/"
for _d in onnxruntime-1.30.0 onnxruntime_gpu-1.30.0; do
  mkdir -p "${_img}/opt/venv/lib/python3.14/site-packages/${_d}.dist-info"
  printf 'onnxruntime/__init__.py,,\n' > "${_img}/opt/venv/lib/python3.14/site-packages/${_d}.dist-info/RECORD"
done
printf 'not a zip' > "${_img}/opt/venv/lib/python3.14/site-packages/scipy-1.18.0-cp314-cp314-linux_x86_64.whl"
printf 'not a zip' > "${_img}/opt/onnxruntime-1.27.0-cp314-cp314-linux_x86_64.whl"
_iargs=(--image --root "$(_ort_host_dir "${_img}")" --ld-library-path "" --ref /usr/local/lib/onnxruntime-cpu --allow /usr/local/lib/onnxruntime-cpu
  --chain-root /opt/onnxruntime --core /usr/local/lib/onnxruntime-cpu/lib/libonnxruntime.so.1
  --contract 'ffmpeg|libavfilter.so*|/opt/ffmpeg/ort-provenance/ffmpeg.json' --ref-manifest /usr/local/lib/onnxruntime-cpu/ort-provenance.sha256)
_facts="$(_probe "${_iargs[@]}")"
t_assert_contains "${_facts}" "RES	/opt/ffmpeg/lib/libavfilter.so.11	libonnxruntime.so.1	/opt/opencv5/lib/libonnxruntime.so.1" "000-opencv.conf wins the lookup"
t_assert_contains "${_facts}" "NOMANIFEST	/usr/local/lib/onnxruntime-cpu/ort-provenance.sha256" "a missing manifest is reported, not fatal on its own"
t_assert_contains "${_facts}" "UNREAD	/opt/onnxruntime-1.27.0-cp314-cp314-linux_x86_64.whl" "an unreadable ORT archive cannot be proven"
t_assert_eq "" "$(printf '%s\n' "${_facts}" | grep -e scipy || true)" "a corrupt non-ORT archive is not an ORT finding"
_out="$(_v "${_facts}" 1)"
t_assert_contains "${_out}" "ELSEWHERE	/opt/opencv5/lib/libonnxruntime.so.1" "the OpenCV copy is out of place"
t_assert_contains "${_out}" "DIST	/opt/venv/lib/python3.14/site-packages" "two ORT distributions"
t_assert_contains "${_facts}" "DIST	/opt/venv/lib/python3.14/site-packages	onnxruntime,onnxruntime-gpu" "owners are distribution names, not dist-info folder names"
t_assert_contains "${_out}" "STAMP	/opt/ffmpeg/ort-provenance/ffmpeg.json" "armed: ffmpeg is present and unstamped"
_elf "${_img}/opt/opencv5/lib/libonnxruntime.so.1" "" "" "${WINML_SRC}"
_out="$(_v "$(_probe "${_iargs[@]}")")"
t_assert_contains "${_out}" "UNRESOLVED	/opt/ffmpeg/lib/libavfilter.so.11	libonnxruntime.so.1 resolves to /opt/opencv5/lib/libonnxruntime.so.1" "a foreign copy first in ld.so order"
_elf "${_img}/opt/foreign/libonnxruntime.so.1" "" "" "${WINML_SRC}"
_facts="$(_probe "${_iargs[@]}" --ld-library-path /opt/foreign)"
t_assert_contains "${_facts}" "libonnxruntime.so.1	/opt/foreign/libonnxruntime.so.1" "LD_LIBRARY_PATH beats ld.so.conf"
# An absolute symlink behind a relative directory symlink (/lib -> usr/lib, as merged-usr ships it).
if MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*' "${PY}" -c 'import os, sys
r = sys.argv[1]
os.makedirs(os.path.join(r, "usr", "lib", "abs"))
os.symlink("/usr/local/lib/onnxruntime-cpu/lib/libonnxruntime.so.1", os.path.join(r, "usr", "lib", "abs", "libabs.so.1"))
os.symlink("usr/lib", os.path.join(r, "lib"), target_is_directory=True)' "$(_ort_host_dir "${_img}")" 2>/dev/null; then
  t_assert_contains "$(_probe --root "$(_ort_host_dir "${_img}")" --core /lib/abs/libabs.so.1 --scan /etc)" \
    "	/usr/local/lib/onnxruntime-cpu/lib/libonnxruntime.so.1" "both links resolve inside the root, never on the host"
else
  echo "  note: this host cannot create symlinks; the in-root symlink case runs where it can"
fi

t_case "the manifest collect-artifacts.sh writes is what the census reads, pinned to this build's ORT version"
_fn="$(t_fn_src "${TESTS_DIR}/../03-media/runtime/collect-artifacts.sh" write_ort_wheel_manifest)" || exit 1
_venv="$(_ort_host_dir "${TESTS_DIR}/../01-core")/versions.env"
_ver="$(sed -n '/^ONNXRUNTIME_VERSION=v\{0,1\}/{s///p;q;}' "${_venv}")"
for _p in pfx pfx0; do
  mkdir -p "${_work}/${_p}/wheels"
  (cd "${_ref}/lib" && "${PY}" -c 'import sys, zipfile
for n in ("onnxruntime_gpu-%s-cp314-cp314-linux_x86_64.whl" % sys.argv[1], "onnxruntime_genai-%s-cp314-cp314-linux_x86_64.whl" % sys.argv[1],
          "onnxruntime-1.0.0-cp314-cp314-linux_x86_64.whl"):
    z = zipfile.ZipFile("../../%s/wheels/%s" % (sys.argv[2], n), "w"); z.write("libonnxruntime.so.1", "onnxruntime/capi/libonnxruntime.so.1"); z.close()' "${_ver:-unparsed}" "${_p}")
done
_pfx="${_work}/pfx"
# _wm <prefix> <versions.env>: the extracted writer in its own shell; the caller's ONNXRUNTIME_VERSION reaches it.
_wm() { bash -c "${_fn}"$'\n'"python3() { command ${PY} \"\$@\"; }; write_ort_wheel_manifest '$(_ort_host_dir "$1")' '$2'"; }
ONNXRUNTIME_VERSION='' t_assert_ok _wm "${_pfx}" "${_venv}"
t_assert_eq 1 "$(grep -c -e "onnxruntime_gpu-${_ver:-unparsed}-" "${_pfx}/ort-provenance.sha256" || true)" "the chain gpu wheel member is listed"
t_assert_eq 0 "$(grep -c -e 'genai' "${_pfx}/ort-provenance.sha256" || true)" "genai is not ORT, even at the ORT version"
t_assert_eq 0 "$(grep -c -e 'onnxruntime-1.0.0-' "${_pfx}/ort-provenance.sha256" || true)" "another ORT version is not this chain"
ONNXRUNTIME_VERSION=v1.0.0 t_assert_ok _wm "${_pfx}" "${_venv}"
t_assert_eq 1 "$(grep -c -e 'onnxruntime-1.0.0-' "${_pfx}/ort-provenance.sha256" || true)" "the build's ONNXRUNTIME_VERSION wins over versions.env"
ONNXRUNTIME_VERSION='' t_assert_fails _wm "${_work}/pfx0" /nonexistent
t_assert_ok test ! -e "${_work}/pfx0/ort-provenance.sha256"
t_assert_contains "${_ORT_CENSUS_MANIFESTS}" "/usr/local/lib/onnxruntime-cpu/ort-provenance.sha256" "the census reads the cpu manifest"
t_assert_contains "${_ORT_CENSUS_MANIFESTS}" "/usr/local/lib/onnxruntime-gpu/ort-provenance.sha256" "and the gpu one"
t_assert_contains "${_ORT_CENSUS_MANIFESTS}" "/usr/local/lib/onnxruntime-cpu/ort-provenance-free-threaded.sha256" "and the twins' cpu one"
t_assert_contains "${_ORT_CENSUS_MANIFESTS}" "/usr/local/lib/onnxruntime-gpu/ort-provenance-free-threaded.sha256" "and the twins' gpu one"
_coll="${TESTS_DIR}/../03-media/runtime/collect-artifacts.sh"
_l_cpu="$(grep -n -x -e 'write_ort_wheel_manifest /usr/local/lib/onnxruntime-cpu' "${_coll}" | cut -d: -f1 || true)"
_l_gpu="$(grep -n -x -e 'write_ort_wheel_manifest /usr/local/lib/onnxruntime-gpu' "${_coll}" | cut -d: -f1 || true)"
_l_mv="$(grep -n -e '^for wheel_source_dir in' "${_coll}" | cut -d: -f1 || true)"
t_assert_ok test "${_l_cpu:-0}" -gt 0
t_assert_ok test "${_l_gpu:-0}" -gt 0
t_assert_ok test "${_l_cpu:-99999}" -lt "${_l_mv:-0}"
t_assert_ok test "${_l_gpu:-99999}" -lt "${_l_mv:-0}"

t_case "the manifest follows the chain wheel through repair-wheels.sh: stripped and retagged it verifies, a foreign one never"
_rw="$(t_fn_src "${TESTS_DIR}/../03-media/runtime/repair-wheels.sh" ort_manifest_rows)" || exit 1
# The raw census fixture isolates the WebGPU layer; test-onnx-webgpu-delivery.sh exercises its real callbacks.
_delivery_stub="${_work}/delivery-stub"; mkdir -p "${_delivery_stub}"
printf '%s\n' 'def prepare_delivery(*args): pass' 'def publish_deliveries(*args): pass' > "${_delivery_stub}/ort_webgpu_delivery.py"
_fw="${_work}/follow"
_fwh="${_fw}/opt/wheels"
_fpfx="${_fw}/usr/local/lib/onnxruntime-cpu"
_fman="${_fpfx}/ort-provenance.sha256"
mkdir -p "${_fwh}" "${_fpfx}/wheels"
# _rows <check|follow>: the extracted rewriter over the fixture wheelhouse and manifest (host paths for a Windows python).
_rows() { bash -c "${_rw}"$'\n'"python3() { command ${PY} \"\$@\"; }; _SCRIPT_DIR='${_delivery_stub}'; ort_manifest_rows $1 '$(_ort_host_dir "${_fwh}")' '$(_ort_host_dir "${_fpfx}")/ort-provenance.sha256'"; }
# _whl <dir under the fixture> <wheel name> <member file>: a wheel whose pybind module holds that file's bytes.
_whl() {
  (cd "${_fw}" && "${PY}" -c 'import sys, zipfile
z = zipfile.ZipFile(sys.argv[1], "w"); z.write(sys.argv[2], "onnxruntime/capi/onnxruntime_pybind11_state.so"); z.close()' "$1/$2" "$3")
}
_elf "${_fw}/built.so" "" "" "${CHAIN_SRC}" '.symtab .strtab .debug_info'
_elf "${_fw}/stripped.so" "" "" "${CHAIN_SRC}"
_elf "${_fw}/pypi.so" "" "" '/home/tlwu/onnxruntime/onnxruntime/core/session/inference_session.cc'
_built="onnxruntime-${_ver:-unparsed}-cp314-cp314-linux_aarch64.whl"
_retag="onnxruntime-${_ver:-unparsed}-cp314-cp314-manylinux_2_39_aarch64.whl"
_whl usr/local/lib/onnxruntime-cpu/wheels "${_built}" built.so
ONNXRUNTIME_VERSION='' t_assert_ok _wm "${_fpfx}" "${_venv}"
cp "${_fman}" "${_fw}/as-built.sha256"
mv "${_fpfx}/wheels/${_built}" "${_fwh}/"
t_assert_ok _rows check
rm -f "${_fwh}/${_built}"
_whl opt/wheels "${_retag}" stripped.so
t_assert_ok _rows follow
t_assert_contains "$(cat "${_fman}")" "  ${_retag}!onnxruntime/capi/onnxruntime_pybind11_state.so" "re-pointed at the retagged wheel"
_capi_rel=opt/venv/lib/python3.14/site-packages/onnxruntime/capi/onnxruntime_pybind11_state.so
mkdir -p "${_fw}/img/${_capi_rel%/*}" "${_fw}/img/usr/local/lib/onnxruntime-cpu"
# _fcensus <manifest>: G1's verdicts over an image whose venv holds the member at _capi_rel, graded by that manifest.
_fcensus() {
  cp "$1" "${_fw}/img/usr/local/lib/onnxruntime-cpu/ort-provenance.sha256"
  _v "$(_probe --image --root "$(_ort_host_dir "${_fw}/img")" --ld-library-path "" --chain-root /opt/onnxruntime \
    --ref-manifest /usr/local/lib/onnxruntime-cpu/ort-provenance.sha256)"
}
cp "${_fw}/stripped.so" "${_fw}/img/${_capi_rel}"
t_assert_eq "" "$(_fcensus "${_fman}")" "the stripped member verifies against the followed manifest"
t_assert_contains "$(_fcensus "${_fw}/as-built.sha256")" "STALE	/${_capi_rel}" "the as-built hashes call it STALE: the defect"
cp "${_fw}/pypi.so" "${_fw}/img/${_capi_rel}"
t_assert_contains "$(_fcensus "${_fman}")" "FOREIGN	/${_capi_rel}" "a foreign member does not verify"
cp "${_fw}/as-built.sha256" "${_fman}"
rm -f "${_fwh}"/*.whl
_whl opt/wheels "${_built}" pypi.so
t_assert_fails _rows check
t_assert_contains "$(_rows check 2>&1)" "no wheel in" "a foreign wheel under the chain wheel's name is refused"
_whl opt/wheels "${_retag}" stripped.so
t_assert_fails _rows follow
t_assert_eq "$(cat "${_fw}/as-built.sha256")" "$(cat "${_fman}")" "two wheels of that name: nothing is re-pointed"
rm -f "${_fwh}/${_built}"
_whl opt/wheels "onnxruntime_gpu-${_ver:-unparsed}-cp314-cp314-manylinux_2_39_aarch64.whl" pypi.so
t_assert_ok _rows follow
t_assert_eq 0 "$(grep -c -e 'onnxruntime_gpu' "${_fman}" || true)" "another wheel never enters the manifest"
cp "${_fw}/as-built.sha256" "${_fman}"
rm -f "${_fwh}"/*.whl
_whl opt/wheels "${_built}" built.so
_whl opt/wheels "onnxruntime-${_ver:-unparsed}-cp314-cp314-manylinux_2_27_aarch64.whl" pypi.so
t_assert_fails _rows check
t_assert_contains "$(_rows check 2>&1)" "other wheels share its name, platform tag aside" "a twin the retag would rename onto the chain wheel"
_rwf="${TESTS_DIR}/../03-media/runtime/repair-wheels.sh"
_seq="$(grep -E -e '^ *(ort_manifest_rows (check|follow) |strip_cross_wheels$|exit 0$|rmdir "\$\{REPAIRED_WHEELS_DIR\}")' "${_rwf}" \
  | sed -E -e 's/^ +//' -e 's/ ".*$//' -e 's/^rmdir.*/rmdir/' | tr '\n' '|')"
t_assert_eq 'ort_manifest_rows check|strip_cross_wheels|ort_manifest_rows follow|exit 0|rmdir|ort_manifest_rows follow|' "${_seq}" \
  "proved before the strip, followed after it on the cross and the native path"
t_assert_contains "$(cat "${_rwf}")" '_ORT_MANIFESTS=(/usr/local/lib/onnxruntime-*/ort-provenance.sha256)'
t_assert_ok bash -c 'for m in $1; do case "${m}" in /usr/local/lib/onnxruntime-*/ort-provenance.sha256 | /usr/local/lib/onnxruntime-*/ort-provenance-free-threaded.sha256) ;; *) exit 1 ;; esac; done' _ \
  "${_ORT_CENSUS_MANIFESTS}"
_l_rep="$(grep -n -e 'runtime/repair-wheels.sh &&' "${TESTS_DIR}/../03-media/runtime/finalize-media.sh" | cut -d: -f1 || true)"
_l_ver="$(grep -n -e 'runtime/verify-wheels.sh &&' "${TESTS_DIR}/../03-media/runtime/finalize-media.sh" | cut -d: -f1 || true)"
_l_col="$(grep -n -e 'runtime/collect-artifacts.sh &&' "${TESTS_DIR}/../03-media/runtime/finalize-media.sh" | cut -d: -f1 || true)"
_l_ins="$(grep -n -e 'uv pip install --no-deps /opt/wheels/\*\.whl' "${TESTS_DIR}/../03-media/runtime/finalize-media.sh" | cut -d: -f1 || true)"
t_assert_ok test "${_l_col:-0}" -gt 0
t_assert_ok test "${_l_col:-0}" -lt "${_l_rep:-0}"
t_assert_ok test "${_l_rep:-99999}" -lt "${_l_ver:-0}"
t_assert_ok test "${_l_ver:-99999}" -lt "${_l_ins:-0}"

t_case "wiring: the runtime smoke runs the census in-image, on every arch, with the image's refs"
SMOKE="${PKG}/smoke-runtime-image.sh"
t_assert_contains "$(sed -n '/^main()/,/^}/p' "${SMOKE}")" 'check_ort_census "${image_tag}" "${target_arch}"' "called from main()"
t_assert_contains "$(cat "${SMOKE}")" 'source "${_SCRIPT_DIR}/check-ort-provenance.sh"' "the census is sourced"
_cc="$(t_fn_src "${SMOKE}" check_ort_census)" || exit 1
t_assert_contains "${_cc}" 'mapfile -t args < <(ort_census_image_args)' "image args"
t_assert_contains "${_cc}" 'ort_census_verdicts "${probe}" "${armed}" "${target_arch}"' "armed STAMP and arch-scoped exemptions"
t_assert_contains "${_cc}" '*) bad=$((bad + 1)); fail "ORT census:' "every non-EXEMPT verdict fails"
_ia="$(ort_census_image_args | tr '\n' ' ')"
for _want in '--image' '--ref /usr/local/lib/onnxruntime-cpu' '--ref /usr/local/lib/onnxruntime-gpu' '--ref /opt/android/onnxruntime' '--ref /usr/local/lib/onnxruntime-ep-qnn' \
  '--ref-manifest /usr/local/lib/onnxruntime-cpu/ort-provenance.sha256' '--core /usr/local/lib/onnxruntime-cpu/lib/libonnxruntime.so.1' \
  '--chain-root /opt/onnxruntime' '--contract genai|' '--contract amdgpu-ep|libmigraphx-ep.so|'; do
  t_assert_contains "${_ia}" "${_want}" "image args carry ${_want}"
done

t_case "the plugin QNN EP, built from the fork under its work dir, is chain bytes, not FOREIGN (the second arm64 proof chain failed here)"
_qnn_ref="$(_v "$(_base; _fact REF "${FOREIGN_SHA}" /usr/local/lib/onnxruntime-ep-qnn/lib/libonnxruntime_providers_qnn.so '/tmp/onnxruntime-ep-qnn/seeds/onnxruntime-qnn|/tmp/onnxruntime-ep-qnn/build/Release/_deps/ort_core-src'; _done)")"
t_assert_eq 0 "$(printf '%s\n' "${_qnn_ref}" | grep -c 'FOREIGN' || true)" "${_qnn_ref}"
t_assert_contains "$(_v "$(_base; _fact REF "${FOREIGN_SHA}" /usr/local/lib/onnxruntime-ep-qnn/lib/libonnxruntime_providers_qnn.so '/tmp/somewhere-else/onnxruntime-qnn'; _done)")" \
  "FOREIGN	/usr/local/lib/onnxruntime-ep-qnn/lib/libonnxruntime_providers_qnn.so	the chain reference itself was built under /tmp/somewhere-else/onnxruntime-qnn" "another work dir is not the chain"

t_case "the declared chain roots are where the chain builds ORT"
_common="$(cat "${TESTS_DIR}/../03-media/build/onnxruntime/build/lib/common.sh")"
_src="$(printf '%s\n' "${_common}" | sed -n 's/.*ORT_SRC_DIR="\${ORT_SRC_DIR:-\([^}]*\)}".*/\1/p' | head -1)"
t_assert_contains "$(ort_census_chain_roots)" "${_src:-unparsed}" "ORT_SRC_DIR default"
t_assert_contains "$(cat "${TESTS_DIR}/../03-media/build/onnxruntime/android/build-android.sh")" 'onnxruntime-android' "android clone dir"
t_assert_contains "$(ort_census_chain_roots)" /opt/onnxruntime-android "and its root is declared"

t_case "a bundle's default references: each chain ORT's lib/, and ORT Web's root, where its wasm builds sit"
_refs_dir="${_work}/default-refs"
mkdir -p "${_refs_dir}/cpu/lib" "${_refs_dir}/web"
_out="$(_ORT_CENSUS_REFS="${_refs_dir}/cpu ${_refs_dir}/web ${_refs_dir}/absent" _ORT_CENSUS_MANIFESTS="" _ort_census_tree_args /bundle "" "")"
t_assert_contains "${_out}" "--ref"$'\n'"${_refs_dir}/cpu/lib" "a chain ORT by its lib/"
t_assert_contains "${_out}" "--ref"$'\n'"${_refs_dir}/web" "ORT Web by its root (OmniAccelerANT's ObservANT page, TP-W8.10)"
t_assert_eq 0 "$(printf '%s\n' "${_out}" | grep -c -- "${_refs_dir}/absent" || true)" "an absent reference is no reference"

# Playwright's Firefox ships its own ORT: a foreign, browser-private copy, registered by the hashes the verified zip yields.
_FF=/opt/ms-playwright/firefox-1572/firefox
XUL_SHA="$(printf 'e%.0s' {1..64})"
_FF_WANT="$(ort_census_foreign_want playwright-firefox amd64)"
_ff() {
  _fact BIN "${FOREIGN_SHA}" "${_FF}/libonnxruntime.so" '/builds/worker/fetches/onnxruntime|/builds/worker/fetches/onnxruntime/include' name
  _fact USE "${_FF}/libxul.so" - OrtGetApiBase - "${XUL_SHA}"
}
_ffpins() {
  _fact FMETA playwright-firefox "${1:-${_FF_WANT}}"
  _fact FPIN playwright-firefox "${FOREIGN_SHA}" "${_FF}/libonnxruntime.so"
  _fact FPIN playwright-firefox "${XUL_SHA}" "${_FF}/libxul.so"
}

t_case "Firefox's ORT is FOREIGN and libxul UNREGISTERED without its manifest"
_out="$(_v "$(_base; _ff; _done)")"
t_assert_contains "${_out}" "FOREIGN	${_FF}/libonnxruntime.so	built under /builds/worker/fetches/onnxruntime"
t_assert_contains "${_out}" "UNREGISTERED	${_FF}/libxul.so"

t_case "registered by the census contract, at the bytes its manifest pins, both hold"
t_assert_contains "$(ort_census_contract)" "playwright-firefox||foreign:/opt/ms-playwright/ort-foreign.sha256"
t_assert_eq "" "$(_v "$(_base; _ff; _ffpins; _done)")" "clean"
t_assert_eq "revision=$(sed -n 's/^PLAYWRIGHT_FIREFOX_REVISION=//p' "${TESTS_DIR}/../01-core/tool-pins.env") zip=$(sed -n 's/^PLAYWRIGHT_FIREFOX_LINUX_X64_SHA256=//p' "${TESTS_DIR}/../01-core/tool-pins.env")" \
  "${_FF_WANT}" "the header the pins imply"

t_case "a registered copy whose bytes changed is FOREIGN, its user too (mutation)"
t_assert_contains "$(_v "$(_base; _ff | sed "s/${FOREIGN_SHA}/${CHAIN_SHA}/"; _ffpins; _done)")" \
  "FOREIGN	${_FF}/libonnxruntime.so	playwright-firefox's browser-private ORT changed: sha ${CHAIN_SHA}"
t_assert_contains "$(_v "$(_base; _ff | sed "s/${XUL_SHA}/${FOREIGN_SHA}/"; _ffpins; _done)")" \
  "FOREIGN	${_FF}/libxul.so	playwright-firefox's browser-private ORT changed"

t_case "a manifest the pins did not write is FOREIGN: a Firefox bump re-pins it, nothing else may (mutation)"
t_assert_contains "$(_v "$(_base; _ff; _ffpins 'revision=1571 zip=abc'; _done)")" \
  "FOREIGN	playwright-firefox	its manifest was written for 'revision=1571 zip=abc', but the pins say '${_FF_WANT}'"
t_assert_contains "$(_v "$(_base; _ff; _ffpins | grep -v FMETA; _done)")" "its manifest was written for ''" "a manifest without its header"
t_assert_eq "" "$(ort_census_foreign_want playwright-firefox riscv64)" "riscv64 pins no Firefox"

t_case "a pinned path the scan never met is FOREIGN-STALE; an unpinned libxul stays UNREGISTERED (mutation)"
t_assert_contains "$(_v "$(_base; _ff | grep -v libxul; _ffpins; _done)")" "FOREIGN-STALE	${_FF}/libxul.so"
t_assert_contains "$(_v "$(_base; _ff; _fact USE /opt/other/libxul.so - OrtGetApiBase - "${XUL_SHA}"; _ffpins; _done)")" "UNREGISTERED	/opt/other/libxul.so"

t_case "nothing may link against the browser-private copy (mutation)"
t_assert_contains "$(_v "$(_base; _ff; _ffpins; _fact RES /opt/app/libapp.so libonnxruntime.so "${_FF}/libonnxruntime.so" "${FOREIGN_SHA}"; _done)")" \
  "LINKED	/opt/app/libapp.so	libonnxruntime.so resolves to playwright-firefox's browser-private ORT ${_FF}/libonnxruntime.so"

t_case "the probe reads the manifest as FMETA and FPIN rows, and a foreign entry has no stamp"
_fimg="${_work}/fimg"
mkdir -p "${_fimg}/opt/ms-playwright"
printf '# revision=1572 zip=abc\n%s  %s\n' "${XUL_SHA}" "${_FF}/libxul.so" > "${_fimg}/opt/ms-playwright/ort-foreign.sha256"
_ffacts="$(_probe --root "$(_ort_host_dir "${_fimg}")" --contract 'playwright-firefox||foreign:/opt/ms-playwright/ort-foreign.sha256')"
t_assert_contains "${_ffacts}" "FMETA	playwright-firefox	revision=1572 zip=abc"
t_assert_contains "${_ffacts}" "FPIN	playwright-firefox	${XUL_SHA}	${_FF}/libxul.so"
t_assert_eq 0 "$(printf '%s\n' "${_ffacts}" | grep -c '^STAMP' || true)" "no G2 stamp is asked of a browser"
rm "${_fimg}/opt/ms-playwright/ort-foreign.sha256"
t_assert_eq 0 "$(_probe --root "$(_ort_host_dir "${_fimg}")" --contract 'playwright-firefox||foreign:/opt/ms-playwright/ort-foreign.sha256' | grep -c -e '^FPIN' -e '^FMETA' || true)" \
  "no manifest, no registration"
t_assert_contains "$(cat "${TESTS_DIR}/../../Dockerfile.torch")" "ENV PLAYWRIGHT_BROWSERS_PATH=/opt/ms-playwright" "the installer writes the manifest where the contract reads it"

t_summary
