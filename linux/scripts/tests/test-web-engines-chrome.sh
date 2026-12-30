#!/usr/bin/env bash
# web-engines.mjs in the image's Chrome over the image's own engines, in a module worker. See docs/web-ai-runtimes.md#choosing-an-engine-in-an-app
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# test-deps: linux/scripts/*.js shared/web/javascript/*.mjs linux/scripts/lib/stage-ort-web.py linux/scripts/lib/stage-web-engines.py
source "${TESTS_DIR}/test-harness.sh"
# test-tier: integration
CHECK="${TESTS_DIR}/../web-engines-check.js"
PY="${PREFLIGHT_PYTHON:-python3}"
RUNTIMES=/usr/local/lib
t_private_tmpdir
w="$(t_mktemp -d)"
t_skip_unless_chrome
t_skip_unless "the image's web runtimes in ${RUNTIMES}" test -d "${RUNTIMES}/litert-web"

# A stand-in for opencv.js with the check's model built in, for an image that predates opencv-web.
_fake_opencv() {
  local build
  for build in simd threads; do
    mkdir -p "$1/${build}"
    printf '\0asm\1\0\0\0' > "$1/${build}/opencv_js.wasm"
    cat > "$1/${build}/opencv.js" <<'JS'
module.exports = (async () => {
  class Mat { constructor() { this.data32F = new Float32Array(48); } delete() {} }
  return { Mat, Size: class {}, Scalar: class {}, getBuildInformation: () => 'OpenCV 5.1.0', FS_createDataFile() {}, FS_unlink() {}, blobFromImage: () => new Mat(),
    readNetFromONNX: () => ({ setInput(b) { this.x = b.data32F; }, delete() {}, forward() {
      const m = new Mat(); m.matSize = [1, 1, 4, 4]; m.data32F = Float32Array.from({ length: 16 }, (_, i) => this.x[i] + 2 * this.x[16 + i] + 3 * this.x[32 + i]); return m; } }) };
})();
JS
  done
  mkdir -p "$1/licenses"
  printf 'stand-in' | tee "$1/LICENSE" > "$1/licenses/zlib-LICENSE"
  printf '5.1.0' > "$1/VERSION"
}

mkdir -p "${w}/lib"
ln -s "${RUNTIMES}/litert-web" "${w}/lib/litert-web"
if [ -d "${RUNTIMES}/opencv-web" ]; then ln -s "${RUNTIMES}/opencv-web" "${w}/lib/opencv-web"; else _fake_opencv "${w}/lib/opencv-web"; fi
t_case "the image's engines stage into one site"
out="$("${PY}" -I "${TESTS_DIR}/../lib/stage-ort-web.py" --out "${w}/site" 2>&1 && "${PY}" -I "${TESTS_DIR}/../lib/stage-web-engines.py" --source "${w}/lib" --out "${w}/site" 2>&1)"
t_assert_eq 0 "$?" "${out}"

# check <name> <args...>: the check's report into ${w}/<name>, its exit code beside it; the browsers run side by side.
check() {
  local name="$1"
  shift
  node "${CHECK}" --site "${w}/${site:-site}" "$@" > "${w}/${name}" 2>&1
  echo "$?" > "${w}/${name}.rc"
}
cp -R "${w}/site" "${w}/bent-site"
for f in "${w}"/bent-site/litert/*/core.js; do printf '\n' >> "${f}"; done
check isolated --require ort/auto,ort/cpu,opencv/cpu,litert/cpu &
check plain --plain --require ort/cpu,opencv/cpu,litert/cpu &
check webnn --browser webnn --require ort/npu,litert/npu &
check lacking --require ort/npu &
site=bent-site check bent &
wait
said() { t_assert_eq "$2" "$(cat "${w}/$1.rc")" "$(cat "${w}/$1")"; }

t_case "an isolated page runs every CPU engine, with threads"
said isolated 0
t_assert_contains "$(cat "${w}/isolated")" "opencv/cpu: computes (cpu, threads)"
t_assert_contains "$(cat "${w}/isolated")" "litert/cpu: computes (wasm, litert_wasm_threaded_internal)"
t_assert_contains "$(cat "${w}/isolated")" "ort/auto: computes (wasm, cpu)"
t_assert_contains "$(cat "${w}/isolated")" "litert/npu: no-webnn"
t_case "a plain page runs them without threads"
said plain 0
t_assert_contains "$(cat "${w}/plain")" "opencv/cpu: computes (cpu, simd)"
t_assert_contains "$(cat "${w}/plain")" "litert/cpu: computes (wasm, litert_wasm_internal)"
t_case "behind Chrome's flag, WebNN runs both engines that have it"
said webnn 0
t_assert_contains "$(cat "${w}/webnn")" "ort/npu: computes (webnn, "
t_assert_contains "$(cat "${w}/webnn")" "litert/npu: computes (webnn, "
t_case "a required engine that this browser lacks, and one whose bytes changed, fail the check"
said lacking 1
t_assert_contains "$(cat "${w}/lacking")" "ort/npu did not compute"
said bent 1
t_assert_contains "$(cat "${w}/bent")" "litert/cpu: FAIL hash-mismatch"

t_summary
