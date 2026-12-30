#!/usr/bin/env bash
# smoke-web-engines.sh <image-tag> [arch]: every browser engine the image ships computes in the image's own Chrome. See docs/web-ai-runtimes.md#the-image-gate
set -euo pipefail

_SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# <name> <args...>: one browser run, its report in ${work}/<name>, so the runs can go side by side.
web_smoke_run() {
  local rc=0
  node "${_SCRIPTS}/web-engines-check.js" --site "${work}/site" --iree-models "${work}/iree" "${@:2}" > "${work}/$1" 2>&1 || rc=$?
  printf '%s' "${rc}" > "${work}/$1.rc"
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
  python3 -I "${_SCRIPTS}/lib/compile-iree-web.py" "${_SCRIPTS}/lib/iree-web-probe.mlir" --out "${work}/iree"
  web_smoke_run isolated --require ort/auto,ort/cpu,opencv/cpu,litert/cpu,iree/cpu &
  web_smoke_run plain --plain --require ort/cpu,opencv/cpu,litert/cpu,iree/cpu &
  web_smoke_run webnn --browser webnn --require ort/npu,litert/npu &
  # Chrome's software adapter: it proves the shaders and the calls, not a real GPU.
  web_smoke_run webgpu --browser webgpu --require iree/gpu &
  wait
  web_smoke_said isolated "opencv/cpu: computes (cpu, threads)" "litert/cpu: computes (wasm, litert_wasm_threaded_internal)" \
    "ort/auto: computes (wasm, cpu)" "iree/cpu: computes (cpu, threads)" "litert/npu: no-webnn" || failed=1
  web_smoke_said plain "opencv/cpu: computes (cpu, simd)" "litert/cpu: computes (wasm, litert_wasm_internal)" "iree/cpu: computes (cpu, simd)" || failed=1
  web_smoke_said webnn "ort/npu: computes (webnn, " "litert/npu: computes (webnn, " || failed=1
  web_smoke_said webgpu "iree/gpu: computes (webgpu, simd)" || failed=1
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
