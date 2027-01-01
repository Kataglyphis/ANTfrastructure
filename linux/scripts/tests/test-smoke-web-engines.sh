#!/usr/bin/env bash
# smoke-web-engines.sh: the container it starts, the arches it skips, and what a browser run must answer. See docs/web-ai-runtimes.md#the-image-gate
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SUBJECT="${TESTS_DIR}/../06-packaging/smoke-web-engines.sh"
t_private_tmpdir
w="$(t_mktemp -d)"

mkdir -p "${w}/bin"
printf '#!/bin/sh\necho "nerdctl $*"\n' > "${w}/bin/nerdctl"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "${ASKED}"\ncase "$*" in *"${BROKEN:-no such script}"*) exit 1 ;; *compile-tvm-web*) echo "TVM-WEB OK" ;; esac\n' > "${w}/bin/python3"
# Answers like a healthy image, less the text DROP names; FAIL names the run that exits 1.
cat > "${w}/bin/node" <<'SH'
#!/bin/sh
case "$*" in *llama-web-check*--older*--plain*) name=older-chat-plain ;; *llama-web-check*webgpu*--older*) name=older-chat-webgpu ;; *llama-web-check*--older*) name=older-chat ;; *--older*) name=older ;;
  *llama-web-check*--plain*) name=chat-plain ;; *llama-web-check*webgpu*) name=chat-webgpu ;; *llama-web-check*) name=chat ;; *--plain*) name=plain ;; *"--browser webnn"*) name=webnn ;; *"--browser webgpu"*) name=webgpu ;; *) name=isolated ;; esac
printf '%s\n' "$*" >> "${ASKED}"
case "${name}" in
  isolated) printf '%s\n' 'opencv/cpu: computes (cpu, threads)' 'litert/cpu: computes (wasm, litert_wasm_threaded_internal)' 'ort/auto: computes (wasm, cpu)' 'iree/cpu: computes (cpu, threads)' 'executorch/cpu: computes (cpu, threads-relaxed)' 'tvm/cpu: computes (cpu, runtime)' 'litert/npu: no-webnn' ;;
  plain) printf '%s\n' 'opencv/cpu: computes (cpu, simd)' 'litert/cpu: computes (wasm, litert_wasm_internal)' 'iree/cpu: computes (cpu, simd)' 'executorch/cpu: computes (cpu, simd-relaxed)' 'tvm/cpu: computes (cpu, runtime)' ;;
  webnn) printf '%s\n' 'ort/npu: computes (webnn, jspi)' 'litert/npu: computes (webnn, x)' ;;
  webgpu) printf '%s\n' 'iree/gpu: computes (webgpu, simd)' 'executorch/gpu: computes (webgpu, webgpu)' 'tvm/gpu: computes (webgpu, runtime)' ;;
  older) printf '%s\n' 'ort/gpu: computes (webgpu, asyncify)' 'litert/gpu: computes (webgpu, litert_wasm_compat_internal)' 'litert/cpu: computes (wasm, litert_wasm_compat_internal)' 'executorch/cpu: computes (cpu, threads)' ;;
  chat) echo 'answers (cpu, threads, wllama.wasm)' ;;
  chat-plain) echo 'answers (cpu, one thread, wllama.wasm)' ;;
  chat-webgpu) echo 'answers (webgpu, threads, wllama.wasm)' ;;
  older-chat) echo 'answers (cpu, threads, wllama-compat.wasm)' ;;
  older-chat-plain) echo 'answers (cpu, one thread, wllama-compat.wasm)' ;;
  older-chat-webgpu) echo 'answers (webgpu, threads, wllama-compat.wasm)' ;;
esac | grep -vF -e "${DROP:-no such text}"
[ "${name}" != "${FAIL:-}" ]
SH
# A module is its own text here; one that says "damaged" cannot be read.
printf '#!/bin/sh\ngrep -q damaged "$2" && exit 1\ncp "$2" "$4"\n' > "${w}/bin/wasm-dis"
chmod +x "${w}"/bin/*

_RELAXED=(executorch-web/{simd,threads}-relaxed/executorch-web.wasm litert-web/wasm/litert_wasm_{internal,jspi_internal,threaded_internal}.wasm llama-web/wllama.wasm)
# <file> <text>: a module of the image.
_module() { mkdir -p "${w}/lib/$(dirname "$1")"; printf '(module %s)\n' "$2" > "${w}/lib/$1"; }
for file in onnxruntime-web/ort.wasm opencv-web/simd/opencv_js.wasm iree-web/simd/iree-web.wasm executorch-web/simd/executorch-web.wasm; do _module "${file}" "(f32x4.add) relaxed_order"; done
mkdir -p "${w}/lib/litert-web/core/wasm" && ln -s core/wasm "${w}/lib/litert-web/wasm"  # as the image has it
for file in "${_RELAXED[@]}"; do _module "${file}" "(f32x4.relaxed_madd)"; done
_module llama-web/wllama.wasm "(i32x4.dot_i8x16_i7x16_add_s)"

_inside() { : > "${w}/asked"; PATH="${w}/bin:${PATH}" ASKED="${w}/asked" EMSCRIPTEN_ROOT="${w}/bin" WEB_SMOKE_LIB="${w}/lib" bash "${SUBJECT}" --inside 2>&1; echo "RC=$?"; }

t_case "amd64 starts the image offline, with the hub's scripts read-only"
out="$(NERDCTL_BIN="${w}/bin/nerdctl" bash "${SUBJECT}" example:latest-amd64 amd64)"
for text in "--platform linux/amd64 --network none" "/linux/scripts:/gate/linux/scripts:ro" "/shared/web/javascript:/gate/shared/web/javascript:ro" \
  "example:latest-amd64 bash /gate/linux/scripts/06-packaging/smoke-web-engines.sh --inside"; do
  t_assert_contains "${out}" "${text}"
done

t_case "an arch without Chrome for Testing starts nothing and says so"
for arch in arm64 riscv64; do
  t_assert_eq "[web-engines] ${arch}: skipped, this image has no Chrome for Testing" "$(NERDCTL_BIN="${w}/bin/nerdctl" bash "${SUBJECT}" example:latest "${arch}")"
done

t_case "eleven healthy browser runs pass, and each names the engines it needs"
out="$(_inside)"
t_assert_contains "${out}" "RC=0"
t_assert_contains "$(cat "${w}/asked")" "--require ort/auto,ort/cpu,opencv/cpu,litert/cpu,iree/cpu,executorch/cpu,tvm/cpu"
t_assert_contains "$(cat "${w}/asked")" "--plain --require ort/cpu,opencv/cpu,litert/cpu,iree/cpu,executorch/cpu,tvm/cpu"
t_assert_contains "$(cat "${w}/asked")" "--browser webnn --require ort/npu,litert/npu"
t_assert_contains "$(cat "${w}/asked")" "--browser webgpu --require iree/gpu,executorch/gpu,tvm/gpu"
t_assert_contains "$(cat "${w}/asked")" "--browser webgpu --older --require ort/gpu,ort/cpu,opencv/cpu,litert/gpu,litert/cpu,iree/gpu,iree/cpu,executorch/gpu,executorch/cpu,tvm/gpu,tvm/cpu"

t_case "a red browser run fails the gate, whichever it is, and prints its report"
for name in isolated plain webnn webgpu older chat chat-plain chat-webgpu older-chat older-chat-plain older-chat-webgpu; do
  out="$(FAIL="${name}" _inside)"
  t_assert_contains "${out}" "RC=1" "${name}"
  t_assert_contains "${out}" "[web-engines] ${name}: " "${name}"
done

t_case "the image's own compilers make the IREE and TVM modules, and one that does not compile is red"
t_assert_contains "$(cat "${w}/asked")" "/lib/compile-iree-web.py "
t_assert_grep "${w}/asked" 'lib/iree-web-probe.mlir --out [^ ]*/models/iree$'
t_assert_eq "cpu webgpu" "$(sed -n 's|.*/compile-tvm-web.py [^ ]*/probe.json --out [^ ]*/models/tvm --target ||p' "${w}/asked" | LC_ALL=C sort | xargs)"
t_assert_eq 5 "$(_inside > /dev/null; grep -c -e '--models [^ ]*/models ' "${w}/asked")" "each run gets the compiled modules"
for name in compile-iree-web compile-tvm-web tvm-web-probe llama-web-probe stage-web-engines "--target webgpu"; do
  t_assert_contains "$(BROKEN="${name}" _inside)" "RC=1" "${name}"
done

t_case "a run that passes on another build than it must is red"
out="$(DROP="(cpu, threads)" _inside)"
t_assert_contains "${out}" "RC=1"
t_assert_contains "${out}" "isolated: missing 'opencv/cpu: computes (cpu, threads)'"

t_case "a module that needs relaxed SIMD, or cannot be read, is red unless its engine has another build"
for text in "(f32x4.relaxed_madd)" "(i16x8.relaxed_q15mulr_s)" "(i8x16.relaxed_swizzle)" "(i32x4.dot_i8x16_i7x16_add_s)" damaged; do
  _module executorch-web/simd/executorch-web.wasm "${text}"
  out="$(_inside)"
  t_assert_contains "${out}" "RC=1" "${text}"
  t_assert_contains "${out}" "relaxed SIMD is in: executorch-web/simd-relaxed/executorch-web.wasm executorch-web/simd/executorch-web.wasm executorch-web/threads-relaxed"
done
_module executorch-web/simd/executorch-web.wasm "(f32x4.add)"
_module llama-web/wllama.wasm "(f32x4.add)"
t_assert_contains "$(_inside)" "relaxed SIMD is in: executorch-web/simd-relaxed"
_module llama-web/wllama.wasm "(f32x4.relaxed_madd)"

t_case "llama.cpp answers from the image's own runtime and a model made here"
t_assert_eq 6 "$(_inside > /dev/null; grep -c -e 'llama-web-check.js --lib /usr/local/lib/llama-web --model [^ ]*/probe.gguf --browser ' "${w}/asked")"

t_summary
