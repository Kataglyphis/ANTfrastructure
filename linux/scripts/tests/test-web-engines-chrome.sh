#!/usr/bin/env bash
# web-engines.mjs in the image's Chrome over the image's own engines, in a module worker. See docs/web-ai-runtimes.md#choosing-an-engine-in-an-app
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# test-deps: linux/scripts/*.js shared/web/javascript/*.mjs linux/scripts/lib/stage-ort-web.py linux/scripts/lib/stage-web-engines.py
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/web-opencv-fixture.sh"
# test-tier: integration
RUNTIMES=/usr/local/lib
t_private_tmpdir
w="$(t_mktemp -d)"
t_skip_unless_chrome
t_skip_unless "the image's web runtimes in ${RUNTIMES}" test -d "${RUNTIMES}/litert-web"

mkdir -p "${w}/lib"
ln -s "${RUNTIMES}/litert-web" "${w}/lib/litert-web"
if [ -d "${RUNTIMES}/opencv-web" ]; then ln -s "${RUNTIMES}/opencv-web" "${w}/lib/opencv-web"; else fake_opencv "${w}/lib/opencv-web"; fi
t_case "the image's engines stage into one site"
web_engines_stage stage-ort-web
web_engines_stage stage-web-engines --source "${w}/lib"

web_engines_check isolated site --require ort/auto,ort/cpu,opencv/cpu,litert/cpu &
web_engines_check plain site --plain --require ort/cpu,opencv/cpu,litert/cpu &
web_engines_check webnn site --browser webnn --require ort/npu,litert/npu &
wait

t_case "an isolated page runs every CPU engine, with threads"
web_engines_said isolated 0 "opencv/cpu: computes (cpu, threads)" "litert/cpu: computes (wasm, litert_wasm_threaded_internal)" \
  "ort/auto: computes (wasm, cpu)" "litert/npu: no-webnn"
t_case "a plain page runs them without threads"
web_engines_said plain 0 "opencv/cpu: computes (cpu, simd)" "litert/cpu: computes (wasm, litert_wasm_internal)"
t_case "behind Chrome's flag, WebNN runs both engines that have it"
web_engines_said webnn 0 "ort/npu: computes (webnn, " "litert/npu: computes (webnn, "

t_summary
