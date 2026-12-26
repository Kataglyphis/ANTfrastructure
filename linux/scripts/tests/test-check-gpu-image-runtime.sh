#!/usr/bin/env bash
# check-gpu-image-runtime.sh on a stand-in image: its runtime is one wheel's, and AMD's plugin module and texts are there.
set -u
# shellcheck source=linux/scripts/tests/gpu-package-fixture.sh
source "$(dirname "${BASH_SOURCE[0]}")/gpu-package-fixture.sh"
t_skip_unless 'a C compiler that builds ELF' t_cc_builds_elf
t_private_tmpdir
gate="${_T_SCRIPTS}/06-packaging/check-gpu-image-runtime.sh"
gpu_fixture_start
image="${GPU_FIXTURE}/image" prefix="${GPU_FIXTURE}/prefix" lib="${GPU_FIXTURE}/prefix/lib"
printf 'int core(void) { return 17; }\n' > "${GPU_FIXTURE}/core.c"
cc -shared -fPIC -g "${GPU_FIXTURE}/core.c" -o "${image}/onnxruntime/capi/libonnxruntime.so.1"
gpu_fixture_wheel
mkdir -p "${prefix}"
cp -R "${image}/onnxruntime/capi" "${lib}"
check() { bash "${gate}" "$1" "${lib}"; }
refusal() { check "$1" 2>&1; }

t_case 'the prefix needs its headers, and the provider is one of the two'
t_assert_contains "$(refusal cuda)" "no ONNX Runtime headers beside ${lib}"
mkdir "${prefix}/include"
touch "${prefix}/include/onnxruntime_cxx_api.h"
t_assert_rc 2 check rocm
t_assert_rc 2 bash "${gate}"

t_case "NVIDIA's libraries are the wheel's own bytes"
t_assert_contains "$(refusal cuda)" "PASS: this image's cuda runtime"
printf x >> "${lib}/libonnxruntime_providers_cuda.so"
t_assert_contains "$(refusal cuda)" "${lib} is not one chain wheel's"
cp "${image}/onnxruntime/capi/libonnxruntime_providers_cuda.so" "${lib}/"
strip --strip-all "${lib}/libonnxruntime.so.1"
t_assert_contains "$(refusal cuda)" "${lib} is not one chain wheel's"

t_case "AMD's core is the wheel's after strip, with no provider beside it"
mv "${lib}/"libonnxruntime_providers_* "${GPU_FIXTURE}/"
t_assert_ok check migraphx
t_assert_ok env ONNXRUNTIME_OUTPUT_DIR="${prefix}" bash "${gate}" migraphx
t_assert_contains "$(refusal cuda)" "no libonnxruntime_providers_shared.so in ${lib}"
printf x >> "${lib}/libonnxruntime.so.1"
t_assert_contains "$(refusal migraphx)" "${lib} is not one chain wheel's"
strip --strip-all "${image}/onnxruntime/capi/libonnxruntime.so.1" -o "${lib}/libonnxruntime.so.1"
t_assert_ok check migraphx

t_case "AMD's plugin needs its texts and its module"
mv "${image}/plugin/provenance.txt" "${GPU_FIXTURE}/"
t_assert_contains "$(refusal migraphx)" "the plugin's texts are incomplete"
mv "${GPU_FIXTURE}/provenance.txt" "${image}/plugin/"
mv "${image}/plugin/lib/libmigraphx-ep.so" "${GPU_FIXTURE}/"
t_assert_contains "$(refusal migraphx)" 'no MIGraphX plugin module at'
t_assert_eq '' "$(ls -A "${TMPDIR}")" 'nothing stays behind'
t_summary
