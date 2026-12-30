#!/usr/bin/env bash
# web-engines-check.js in Chrome over a stand-in engine: --plain, --require and a failing engine. See docs/web-ai-runtimes.md#choosing-an-engine-in-an-app
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# test-deps: linux/scripts/*.js shared/web/javascript/*.mjs linux/scripts/lib/stage-web-engines.py
source "${TESTS_DIR}/test-harness.sh"
# test-tier: integration
t_private_tmpdir
w="$(t_mktemp -d)"
t_skip_unless_chrome

# fake_opencv <folder>: the image's opencv-web, its answers for the check's model built in.
fake_opencv() {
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

# web_engines_check <name> <site> <args...>: the check's report into ${w}/<name>, its exit code beside it, so runs can go side by side.
web_engines_check() {
  local w="${w:?the suite has no work folder}"
  node "${TESTS_DIR}/../web-engines-check.js" --site "${w}/$2" "${@:3}" > "${w}/$1" 2>&1
  echo "$?" > "${w}/$1.rc"
}

# web_engines_said <name> <exit code> <text>...: what that run answered.
web_engines_said() {
  local w="${w:?the suite has no work folder}" text
  t_assert_eq "$2" "$(cat "${w}/$1.rc")" "$(cat "${w}/$1")"
  for text in "${@:3}"; do t_assert_contains "$(cat "${w}/$1")" "${text}"; done
}

# web_engines_stage <script name> <args...>: that stage script writes into ${w}/site.
web_engines_stage() {
  local out rc=0
  out="$("${PREFLIGHT_PYTHON:-python3}" -I "${TESTS_DIR}/../lib/$1.py" --out "${w:?the suite has no work folder}/site" "${@:2}" 2>&1)" || rc=$?
  t_assert_eq 0 "${rc}" "${out}"
}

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
