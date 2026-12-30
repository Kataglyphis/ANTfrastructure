#!/usr/bin/env bash
# The ORT Web loader in the image's Chrome under each condition of ort-web-loader-check.js, in the page and in a worker, against the stand-in ORT. See docs/docs-sites.md#loading-ort-web-in-an-app
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# test-deps: linux/scripts/*.js shared/web/javascript/ort-web-loader.mjs
source "${TESTS_DIR}/test-harness.sh"
# test-tier: integration
CHECK="${TESTS_DIR}/../ort-web-loader-check.js"
t_private_tmpdir
w="$(t_mktemp -d)"

# mutation-gate: needs a WebGPU adapter
t_skip_unless_chrome
site="$(t_mktemp -d)"
printf 'a fake session reads no model' > "${w}/model.onnx"
# case: what the loader must choose and answer there; the insecure page cannot check the files.
for spec in "jspi:jspi (jspi-webgpu)" "asyncify:asyncify (no-jspi)" "no-adapter:cpu (no-adapter)" "no-webgpu:cpu (no-webgpu)" \
  "insecure:cpu (no-secure-context), refused: unverifiable" "not-isolated:jspi (jspi-webgpu)" \
  "webnn:jspi (webnn)" "no-webnn:jspi (jspi-webgpu)"; do
  case_name="${spec%%:*}"
  for where in page worker; do
    t_case "in Chrome, ${case_name} in the ${where}"
    out="$(node "${CHECK}" --site "${site}" --case "${case_name}" --in "${where}" --fake-ort --model "${w}/model.onnx" --input-dims 1,2 \
      --out "${w}/${case_name}-${where}.json" 2>&1)"
    t_assert_eq 0 "$?" "${out}"
    t_assert_contains "${out}" "in the ${where}: ${spec#*:}"
  done
done
t_case "in Chrome, the not-isolated page runs one thread and the jspi session is proven on WebGPU"
out="$(node -e '
  const read = (f) => JSON.parse(require("fs").readFileSync(f, "utf8"));
  const [lone, jspi, cpu] = process.argv.slice(1).map(read);
  console.log(lone.provenance.threads, lone.provenance.threads_note, lone.provenance.capabilities.cross_origin_isolated,
    jspi.provenance.session.on_provider, jspi.provenance.session.proven, jspi.provenance.verified, cpu.provenance.session.placements.CPUExecutionProvider);
' "${w}/not-isolated-worker.json" "${w}/jspi-worker.json" "${w}/no-webgpu-page.json" 2>&1)"
t_assert_eq "1 not-isolated false 1 true true 1" "${out}"
t_case "in Chrome, WebNN answers behind its flag alone, and the report says which provider ran and why not"
out="$(node -e '
  const [on, off] = process.argv.slice(1).map((f) => JSON.parse(require("fs").readFileSync(f, "utf8")).provenance);
  console.log(on.provider, on.webnn.device, on.webnn.ready, Object.keys(on.session.placements).join(), on.session.proven, off.provider, off.webnn.ready, off.webnn.note);
' "${w}/webnn-worker.json" "${w}/no-webnn-page.json" 2>&1)"
t_assert_eq "webnn npu true WebNNExecutionProvider true webgpu false no-webnn" "${out}"

# _app_step <name> <check args...>: the check on the app's worker into ${w}/<name>.json; it must succeed.
_app_step() {
  local name="$1" out
  shift
  out="$(node "${CHECK}" --site "${site}" --case no-adapter --worker app/worker.mjs "$@" --out "${w}/${name}.json" 2>&1)"
  t_assert_eq 0 "$?" "${out}"
}
# _report <name> <JS expression over r, the report>: that value of ${w}/<name>.json.
_report() { node -e "const r = JSON.parse(require('fs').readFileSync(process.argv[1], 'utf8')); console.log($2);" "${w}/$1.json" 2>&1; }

t_case "in Chrome, an app's worker plans, loads and detects, the image sent beside the request"
mkdir -p "${site}/app"
cat > "${site}/app/worker.mjs" <<'JS'
onmessage = (event) => {
  const carried = typeof event.data === 'string' ? { request: event.data } : event.data;
  const m = JSON.parse(carried.request);
  const f = carried.frame;
  const extra = m.op === 'detect' ? { bytes: carried.image.byteLength, threshold: m.threshold }
    : m.op === 'detectFrame' ? { frame: `${f.width}x${f.height}:${f instanceof ImageBitmap}`, threshold: m.threshold } : {};
  postMessage(JSON.stringify({ id: m.id, ok: true, provenance: { build: m.build ?? m.backend, reason: 'requested', op: m.op }, ...extra }));
};
JS
printf 'twelve bytes' > "${w}/image.jpg"
_app_step app --build cpu --image "${w}/image.jpg" --threshold 0.3
t_assert_eq "plan load detect cpu 12 0.3" "$(_report app "[r.steps.plan.provenance.op, r.steps.load.provenance.op, r.steps.detect.provenance.op, r.steps.detect.provenance.build, r.steps.detect.bytes, r.steps.detect.threshold].join(' ')")"
_app_step choice --backend opencv
t_assert_eq "opencv opencv" "$(_report choice "[r.steps.plan.provenance.build, r.steps.load.provenance.build].join(' ')")" "a visitor's choice goes with every step"

t_case "in Chrome, --camera plays a file as the fake camera and the app's worker gets one frame as an ImageBitmap"
# One 64x48 4:2:0 frame; Chrome loops the file as its only camera.
python3 -c 'import sys; sys.stdout.buffer.write(b"YUV4MPEG2 W64 H48 F30:1 Ip A1:1 C420jpeg\nFRAME\n" + bytes(64 * 48) + bytes([128]) * (2 * 32 * 24))' \
  > "${w}/camera.y4m"
_app_step camera --build cpu --camera "${w}/camera.y4m" --threshold 0.3
t_assert_eq "detectFrame 64x48:true 0.3 true" "$(_report camera "[r.steps.detect.provenance.op, r.steps.detect.frame, r.steps.detect.threshold, r.flags.some((f) => f.endsWith('camera.y4m'))].join(' ')")"

t_summary
