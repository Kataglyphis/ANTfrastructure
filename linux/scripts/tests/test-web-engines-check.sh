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

# fake_engine <folder> <script> <wasm> <version>: both builds of an engine, each with the script on stdin, and a licence text.
fake_engine() {
  mkdir -p "$1/simd" "$1/threads" "$1/licenses"
  tee "$1/simd/$2" > "$1/threads/$2"
  printf '\0asm\1\0\0\0' | tee "$1/simd/$3" > "$1/threads/$3"
  printf 'stand-in' | tee "$1/LICENSE" > "$1/licenses/library-LICENSE"
  printf '%s' "$4" > "$1/VERSION"
}

# The image's opencv-web, its answers for the check's model built in.
fake_engine "${w}/lib/opencv-web" opencv.js opencv_js.wasm 5.1.0 <<'JS'
module.exports = (async () => {
  class Mat { constructor() { this.data32F = new Float32Array(48); } delete() {} }
  return { Mat, Size: class {}, Scalar: class {}, getBuildInformation: () => 'OpenCV 5.1.0', FS_createDataFile() {}, FS_unlink() {}, blobFromImage: () => new Mat(),
    readNetFromONNX: () => ({ setInput(b) { this.x = b.data32F; }, delete() {}, forward() {
      const m = new Mat(); m.matSize = [1, 1, 4, 4]; m.data32F = Float32Array.from({ length: 16 }, (_, i) => this.x[i] + 2 * this.x[16 + i] + 3 * this.x[32 + i]); return m; } }) };
})();
JS
# The image's iree-web, which refuses a module compiled for another target than its build.
fake_engine "${w}/lib/iree-web" iree-web.js iree-web.wasm 3.15.0 <<< 'glue'
printf 'calls' > "${w}/lib/iree-web/webgpu_imports.mjs"
cat > "${w}/lib/iree-web/iree-web.mjs" <<'JS'
export async function openIree({ threads, module }) {
  const target = new TextDecoder().decode(module);
  if (target !== (threads ? 'threads' : 'simd')) throw new Error(`compiled for ${target}`);
  return { close() {}, run: async (x) => [{ dims: [1, 1, 4, 4], data: Float32Array.from({ length: 16 }, (_, i) => x[i] + 2 * x[16 + i] + 3 * x[32 + i]) }] };
}
JS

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

mkdir -p "${w}/models/iree" "${w}/wrong-models/iree"
printf threads | tee "${w}/models/iree/threads.vmfb" > "${w}/wrong-models/iree/simd.vmfb"
printf simd | tee "${w}/models/iree/simd.vmfb" > "${w}/wrong-models/iree/threads.vmfb"
t_case "the stand-ins stage like the image's engines"
web_engines_stage stage-web-engines --engine opencv --engine iree --source "${w}/lib"
cp -R "${w}/site" "${w}/bent"
for f in "${w}"/bent/opencv/*/opencv.js; do printf '\n' >> "${f}"; done

web_engines_check isolated site --models "${w}/models" --require opencv/cpu,iree/cpu &
web_engines_check plain site --models "${w}/models" --plain --require opencv/cpu,iree/cpu &
web_engines_check modelless site --require iree/cpu &
web_engines_check swapped site --models "${w}/wrong-models" &
web_engines_check lacking site --require ort/npu &
web_engines_check changed bent &
wait

t_case "an isolated page runs the threaded build, and --plain leaves the isolation out"
web_engines_said isolated 0 "opencv/cpu: computes (cpu, threads)"
web_engines_said plain 0 "opencv/cpu: computes (cpu, simd)"
t_case "IREE gets the module compiled for the build this page runs"
web_engines_said isolated 0 "iree/cpu: computes (cpu, threads)"
web_engines_said plain 0 "iree/cpu: computes (cpu, simd)"
web_engines_said swapped 1 "iree/cpu: FAIL Error: compiled for simd"
t_case "without a compiled module IREE's row says so, and fails the check only when it is required"
t_assert_contains "$(cat "${w}/lacking")" "iree/cpu: no-model"
web_engines_said modelless 1 "iree/cpu did not compute"
t_case "an engine the site lacks is named, and fails the check only when it is required"
t_assert_contains "$(cat "${w}/isolated")" "ort/npu: not-staged"
web_engines_said lacking 1 "ort/npu did not compute"
t_case "an engine whose bytes changed fails the check"
web_engines_said changed 1 "opencv/cpu: FAIL hash-mismatch"

t_summary
