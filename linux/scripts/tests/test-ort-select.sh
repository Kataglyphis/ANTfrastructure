#!/usr/bin/env bash
# ort-select.sh picks one chain ONNX Runtime or refuses, and the image gate judges what a linked program really loads (CON196).
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
PACKAGING="${TESTS_DIR}/../06-packaging"
source "${PACKAGING}/check-ort-selection.sh"

_work="$(t_mktemp -d)"
_root="${_work}/lib" _cpu="${_work}/lib/onnxruntime-cpu/lib" _gpu="${_work}/lib/onnxruntime-gpu/lib"
_amd="${_work}/lib/onnxruntime-ep-amdgpu/lib/libmigraphx-ep.so"
mkdir -p "${_cpu}" "${_gpu}" "${_amd%/*}"
touch "${_cpu}/libonnxruntime.so" "${_gpu}/libonnxruntime.so" "${_gpu}/libonnxruntime_providers_cuda.so" "${_amd}"
sed "s|prefix=/usr/local/lib|prefix=${_root}|" "${PACKAGING}/ort-select.sh" > "${_work}/ort-select.sh"
unset ORT_AMDGPU_EP_ROOT
_facts='printf "%s|%s|%s|%s" "${ORT_LIB_LOCATION}" "${ORT_DYLIB_PATH}" "${ORT_PROVIDER_LIBRARY}" "${LD_LIBRARY_PATH}"'
_run() { LD_LIBRARY_PATH=/other bash "${_work}/ort-select.sh" "$@" 2>&1; }

t_case "each provider gets its own library, its plugin and the first place on the loader path"
t_assert_eq "${_cpu}|${_cpu}/libonnxruntime.so||${_cpu}:/other" "$(_run cpu bash -c "${_facts}")"
t_assert_eq "${_gpu}|${_gpu}/libonnxruntime.so|${_gpu}/libonnxruntime_providers_cuda.so|${_gpu}:/other" "$(_run cuda bash -c "${_facts}")"
t_assert_eq "${_cpu}|${_cpu}/libonnxruntime.so|${_amd}|${_cpu}:/other" "$(_run migraphx bash -c "${_facts}")"

t_case "sourcing it changes the calling shell, and the command's exit code is passed on"
t_assert_eq "${_gpu}" "$(bash -c 'source "$1" cuda && printf %s "${ORT_LIB_LOCATION}"' _ "${_work}/ort-select.sh")"
t_assert_eq 7 "$(_run cpu bash -c 'exit 7'; echo $?)"

t_case "a missing library or plugin is refused by name, sourced or run, and the command never starts"
mv "${_amd}" "${_amd}.away"
mv "${_gpu}/libonnxruntime.so" "${_gpu}/away"
t_assert_eq "ort-select: 'migraphx' needs ${_amd}, which this image does not ship
1" "$(_run migraphx echo started; echo $?)"
t_assert_contains "$(_run cuda echo started)" "'cuda' needs ${_gpu}/libonnxruntime.so, which"
t_assert_eq 1 "$(bash -c 'set -e; source "$1" cuda; echo on' _ "${_work}/ort-select.sh" 2>/dev/null; echo $?)"

t_case "an unknown provider and a missing command are usage errors"
t_assert_eq 2 "$(_run tensorrt true >/dev/null; echo $?)"
t_assert_eq 2 "$(_run cpu >/dev/null; echo $?)"

# What the probe printed in the published :latest-rocm on 2026-12-29, and the same shape for an nvidia image.
_C=/usr/local/lib/onnxruntime-cpu/lib _G=/usr/local/lib/onnxruntime-gpu/lib
_no() { echo "ORTSEL $1 REFUSED ort-select: '$1' needs /x, which this image does not ship"; }
_cpu_ok="ORTSEL cpu LIB ${_C}
ORTSEL cpu CORE ${_C}/libonnxruntime.so.1.31.1"
_rocm="${_cpu_ok}
$(_no cuda)
ORTSEL migraphx LIB ${_C}
ORTSEL migraphx PROVIDER /usr/local/lib/onnxruntime-ep-amdgpu/lib/libmigraphx-ep.so
ORTSEL migraphx CORE ${_C}/libonnxruntime.so.1.31.1"
_nvidia="${_cpu_ok}
$(_no migraphx)
ORTSEL cuda LIB ${_G}
ORTSEL cuda PROVIDER ${_G}/libonnxruntime_providers_cuda.so
ORTSEL cuda CORE ${_G}/libonnxruntime.so.1.31.1"
# <probe> <nvidia> <amd>: the failures.
_bad() { ort_selection_verdict "$@" | grep '^BAD' || true; }

t_case "the CPU, rocm and nvidia images pass with one line per provider"
t_assert_eq "" "$(_bad "${_cpu_ok}"$'\n'"$(_no cuda)"$'\n'"$(_no migraphx)" false false)"
t_assert_eq "" "$(_bad "${_rocm}" false true)"
t_assert_eq "" "$(_bad "${_nvidia}" true false)"
t_assert_eq 3 "$(ort_selection_verdict "${_nvidia}" true false | grep -c '^OK')"

t_case "a foreign, a second and a wrong ONNX Runtime each fail"
t_assert_contains "$(_bad "${_nvidia/CORE ${_G}/CORE /opt/opencv5/lib}" true false)" "loads the foreign ONNX Runtime /opt/opencv5/lib/libonnxruntime.so.1.31.1"
t_assert_contains "$(_bad "${_nvidia}"$'\n'"ORTSEL cuda CORE ${_C}/libonnxruntime.so.1.31.1" true false)" "for cuda loads 2 ONNX Runtime cores"
t_assert_contains "$(_bad "${_nvidia/cuda LIB ${_G}/cuda LIB ${_C}}" true false)" "ort-select.sh gives '${_C}' for cuda"

t_case "a provider that does not load, or is not refused where it is absent, fails"
t_assert_contains "$(_bad "$(grep -v PROVIDER <<< "${_nvidia}")" true false)" "for cuda does not load ${_G}/libonnxruntime_providers_cuda.so"
t_assert_contains "$(_bad "${_cpu_ok}"$'\n'"ORTSEL cuda ERROR libcublas.so.13: cannot open shared object file" true false)" "ONNX Runtime for cuda: libcublas.so.13"
t_assert_contains "$(_bad "${_nvidia}" false false)" "does not refuse cuda"
t_assert_contains "$(_bad "${_rocm}" true true)" "ONNX Runtime for cuda: ort-select: 'cuda' needs"

t_case "an empty probe fails every row"
t_assert_eq 3 "$(_bad "" false true | grep -c .)"

t_case "the smoke runs the probe on every image, and the image ships the script it tests"
_gate="$(t_fn_src "${PACKAGING}/check-gpu-runtime.sh" check_gpu_runtime)"
t_assert_contains "${_gate}" 'ort_selection_verdict'
t_assert_contains "${_gate}" '_rt_run bash -c "$(ort_selection_probe_script)"'
t_assert_contains "$(ort_selection_probe_script)" 'source /opt/scripts/packaging/ort-select.sh "${p}"'
t_assert_contains "$(cat "${TESTS_DIR}/../../Dockerfile.package")" '06-packaging/ort-select.sh /opt/scripts/packaging/ort-select.sh'

t_summary
