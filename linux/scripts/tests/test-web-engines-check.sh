#!/usr/bin/env bash
# web-engines-check.js in Chrome over a stand-in engine: --plain, --require and a failing engine. See docs/web-ai-runtimes.md#choosing-an-engine-in-an-app
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# test-deps: linux/scripts/*.js shared/web/javascript/*.mjs linux/scripts/lib/stage-web-engines.py
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/web-opencv-fixture.sh"
# test-tier: integration
t_private_tmpdir
w="$(t_mktemp -d)"
t_skip_unless_chrome

fake_opencv "${w}/lib/opencv-web"
t_case "the stand-in stages like the image's engine"
web_engines_stage stage-web-engines --engine opencv --source "${w}/lib"
cp -R "${w}/site" "${w}/bent"
for f in "${w}"/bent/opencv/*/opencv.js; do printf '\n' >> "${f}"; done

web_engines_check isolated site --require opencv/cpu &
web_engines_check plain site --plain --require opencv/cpu &
web_engines_check lacking site --require ort/npu &
web_engines_check changed bent &
wait

t_case "an isolated page runs the threaded build, and --plain leaves the isolation out"
web_engines_said isolated 0 "opencv/cpu: computes (cpu, threads)"
web_engines_said plain 0 "opencv/cpu: computes (cpu, simd)"
t_case "an engine the site lacks is named, and fails the check only when it is required"
t_assert_contains "$(cat "${w}/isolated")" "ort/npu: not-staged"
web_engines_said lacking 1 "ort/npu did not compute"
t_case "an engine whose bytes changed fails the check"
web_engines_said changed 1 "opencv/cpu: FAIL hash-mismatch"

t_summary
