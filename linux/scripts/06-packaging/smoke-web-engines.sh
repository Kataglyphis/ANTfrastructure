#!/usr/bin/env bash
# smoke-web-engines.sh <image-tag> [arch]: every browser engine the image ships computes in the image's own Chrome. See docs/web-ai-runtimes.md#the-image-gate
set -euo pipefail

_SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
: "${WEB_SMOKE_LIB:=/usr/local/lib}"

# <name> <args...>: one browser run, its report in ${work}/<name>, so the runs can go side by side.
web_smoke_run() {
  local rc=0
  node "${_SCRIPTS}/web-engines-check.js" --site "${work}/site" --models "${work}/models" "${@:2}" > "${work}/$1" 2>&1 || rc=$?
  printf '%s' "${rc}" > "${work}/$1.rc"
}

# <name> <args...>: the same for llama.cpp, which chats and so is none of web-engines.mjs's engines.
web_smoke_chat() {
  local rc=0
  node "${_SCRIPTS}/llama-web-check.js" --lib /usr/local/lib/llama-web --model "${work}/probe.gguf" "${@:2}" > "${work}/$1" 2>&1 || rc=$?
  printf '%s' "${rc}" > "${work}/$1.rc"
}

# The probe model for each TVM device; the two links run side by side.
web_smoke_tvm_models() {
  local target failed=0
  python3 "${_SCRIPTS}/lib/tvm-web-probe.py" "${work}/probe.json"
  for target in cpu webgpu; do
    python3 "${_SCRIPTS}/lib/compile-tvm-web.py" "${work}/probe.json" --out "${work}/models/tvm" --target "${target}" > "${work}/tvm-${target}" 2>&1 &
  done
  wait
  for target in cpu webgpu; do
    grep -e 'TVM-WEB OK' "${work}/tvm-${target}" || { cat "${work}/tvm-${target}" >&2; failed=1; }
  done
  return "${failed}"
}

# The modules with relaxed SIMD in them. Safari before 27.3 compiles none of these, and Chrome cannot show that, as it always has relaxed SIMD.
WEB_SMOKE_RELAXED="executorch-web/simd-relaxed/executorch-web.wasm executorch-web/threads-relaxed/executorch-web.wasm litert-web/wasm/litert_wasm_internal.wasm litert-web/wasm/litert_wasm_jspi_internal.wasm litert-web/wasm/litert_wasm_threaded_internal.wasm llama-web/wllama.wasm"

# <file>: its name if it uses relaxed SIMD, or if it cannot be read.
web_smoke_uses_relaxed() {
  local text
  text="$(mktemp)"
  if ! "$(dirname "${EMSCRIPTEN_ROOT}")/bin/wasm-dis" --all-features "$1" -o "${text}" 2>/dev/null \
    || grep -qE -e '\([if](8x16|16x8|32x4|64x2)\.(relaxed_|dot_i8x16_i7x16)' "${text}"; then
    printf '%s\n' "$1"
  fi
  rm -f "${text}"
}

web_smoke_relaxed() {
  local found
  export -f web_smoke_uses_relaxed
  # -H, because litert-web/wasm is a link in the image.
  found="$(cd "${WEB_SMOKE_LIB}" && find -H onnxruntime-web opencv-web litert-web/wasm iree-web executorch-web llama-web -name '*.wasm' -print0 \
    | xargs -0 -P 4 -n 1 bash -c 'web_smoke_uses_relaxed "$1"' _ | LC_ALL=C sort | xargs)"
  [ "${found}" = "${WEB_SMOKE_RELAXED}" ] && { echo "[web-engines] relaxed SIMD: only where an engine has another build for older browsers"; return 0; }
  echo "[web-engines] relaxed SIMD is in: ${found}; it may only be in: ${WEB_SMOKE_RELAXED}" >&2
  return 1
}

# <name> <text>...: that run passed and answered each text.
web_smoke_said() {
  local text rc=0
  [ "$(cat "${work}/$1.rc" 2>/dev/null)" = 0 ] || rc=1
  for text in "${@:2}"; do
    grep -qF -e "${text}" "${work}/$1" || { echo "[web-engines] $1: missing '${text}'" >&2; rc=1; }
  done
  [ "${rc}" = 0 ] && { echo "[web-engines] $1: ok"; return 0; }
  sed "s/^/[web-engines] $1: /" "${work}/$1" >&2
  return 1
}

web_smoke_inside() {
  local work failed=0
  work="$(mktemp -d)"
  python3 -I "${_SCRIPTS}/lib/stage-ort-web.py" --out "${work}/site" >/dev/null
  python3 -I "${_SCRIPTS}/lib/stage-web-engines.py" --out "${work}/site" >/dev/null
  python3 -I "${_SCRIPTS}/lib/compile-iree-web.py" "${_SCRIPTS}/lib/iree-web-probe.mlir" --out "${work}/models/iree"
  python3 -I "${_SCRIPTS}/lib/llama-web-probe.py" "${work}/probe.gguf"
  web_smoke_tvm_models
  web_smoke_run isolated --require ort/auto,ort/cpu,opencv/cpu,litert/cpu,iree/cpu,executorch/cpu,tvm/cpu &
  web_smoke_run plain --plain --require ort/cpu,opencv/cpu,litert/cpu,iree/cpu,executorch/cpu,tvm/cpu &
  web_smoke_run webnn --browser webnn --require ort/npu,litert/npu &
  # Chrome's software adapter: it proves the shaders and the calls, not a real GPU.
  web_smoke_run webgpu --browser webgpu --require iree/gpu,executorch/gpu,tvm/gpu &
  web_smoke_run older --browser webgpu --older --require ort/gpu,ort/cpu,opencv/cpu,litert/gpu,litert/cpu,iree/gpu,iree/cpu,executorch/gpu,executorch/cpu,tvm/gpu,tvm/cpu &
  wait
  web_smoke_chat chat --browser cpu &
  web_smoke_chat chat-plain --browser cpu --plain &
  web_smoke_chat chat-webgpu --browser webgpu &
  web_smoke_chat older-chat --browser cpu --older &
  web_smoke_chat older-chat-plain --browser cpu --older --plain &
  web_smoke_chat older-chat-webgpu --browser webgpu --older &
  wait
  web_smoke_relaxed || failed=1
  web_smoke_said isolated "opencv/cpu: computes (cpu, threads)" "litert/cpu: computes (wasm, litert_wasm_threaded_internal)" \
    "ort/auto: computes (wasm, cpu)" "iree/cpu: computes (cpu, threads)" \
    "executorch/cpu: computes (cpu, threads-relaxed)" "tvm/cpu: computes (cpu, runtime)" "litert/npu: no-webnn" || failed=1
  web_smoke_said plain "opencv/cpu: computes (cpu, simd)" "litert/cpu: computes (wasm, litert_wasm_internal)" "iree/cpu: computes (cpu, simd)" \
    "executorch/cpu: computes (cpu, simd-relaxed)" "tvm/cpu: computes (cpu, runtime)" || failed=1
  web_smoke_said webnn "ort/npu: computes (webnn, " "litert/npu: computes (webnn, " || failed=1
  web_smoke_said webgpu "iree/gpu: computes (webgpu, simd)" "executorch/gpu: computes (webgpu, webgpu)" "tvm/gpu: computes (webgpu, runtime)" || failed=1
  web_smoke_said older "ort/gpu: computes (webgpu, asyncify)" "litert/gpu: computes (webgpu, litert_wasm_compat_internal)" "litert/cpu: computes (wasm, litert_wasm_compat_internal)" \
    "executorch/cpu: computes (cpu, threads)" || failed=1
  web_smoke_said chat "answers (cpu, threads, wllama.wasm)" || failed=1
  web_smoke_said chat-plain "answers (cpu, one thread, wllama.wasm)" || failed=1
  web_smoke_said chat-webgpu "answers (webgpu, threads, wllama.wasm)" || failed=1
  web_smoke_said older-chat "answers (cpu, threads, wllama-compat.wasm)" || failed=1
  web_smoke_said older-chat-plain "answers (cpu, one thread, wllama-compat.wasm)" || failed=1
  web_smoke_said older-chat-webgpu "answers (webgpu, threads, wllama-compat.wasm)" || failed=1
  return "${failed}"
}

main() {
  if [ "${1:-}" = --inside ]; then web_smoke_inside; return; fi
  local tag="${1:-}" arch="${2:-amd64}" repo
  [ -n "${tag}" ] || { echo "usage: $0 <image-tag> [arch]" >&2; return 2; }
  # The image has Chrome for Testing on amd64 only.
  [ "${arch}" = amd64 ] || { echo "[web-engines] ${arch}: skipped, this image has no Chrome for Testing"; return 0; }
  repo="$(cd "${_SCRIPTS}/../.." && pwd)"
  "${NERDCTL_BIN:-nerdctl}" run --rm --init --platform "linux/${arch}" --network none \
    -v "${repo}/linux/scripts:/gate/linux/scripts:ro" -v "${repo}/shared/web/javascript:/gate/shared/web/javascript:ro" \
    "${tag}" bash /gate/linux/scripts/06-packaging/smoke-web-engines.sh --inside
}

main "$@"
