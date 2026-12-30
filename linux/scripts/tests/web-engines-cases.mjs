// web-engines-cases.mjs: test-web-engines.sh's cases, over stand-in engines in web-world.mjs's browser.
import assert from 'node:assert/strict';
import * as E from '../../../shared/web/javascript/web-engines.mjs';
import loaderCheck from '../ort-web-loader-check.js';
import { fetcher, scope, sha } from './web-world.mjs';

const refused = (code) => (error) => error.name === 'WebEngineError' && error.code === code;
const DIMS = [1, 3, 2, 2];
const X = Float32Array.from({ length: 12 }, (_, i) => i);

// opencv.js as the engine meets it: a script that fills module.exports with a promise of cv.
const OPENCV = `module.exports = (async () => { const log = Module.wasmBinary.log = [];
  class Mat { constructor(...a) { this.args = a; this.data32F = new Float32Array(12); } delete() { log.push('delete'); } }
  return { CV_8UC3: 16, Mat, Size: class { constructor(w, h) { this.wh = [w, h]; } }, Scalar: class {}, log,
    getBuildInformation: () => 'General configuration for OpenCV 5.1.0 =====', FS_createDataFile: (d, n, m) => log.push('write ' + n + ' ' + m.length), FS_unlink: (p) => log.push('unlink ' + p),
    readNetFromONNX: (p) => ({ setInput(b) { this.blob = b; }, delete() {}, forward(name) {
      const m = new Mat(); m.matSize = [1, 12]; m.data32F = this.blob.data32F.map((v) => v * (name ? 3 : 2)); return m; } }),
    blobFromImage: () => new Mat() }; })();`;
const GLUE = 'globalThis.glueRan = (globalThis.glueRan || 0) + 1;';
const LITERT = ['litert_wasm_internal', 'litert_wasm_compat_internal', 'litert_wasm_jspi_internal', 'litert_wasm_threaded_internal'];

function site() {
  const files = Object.fromEntries(Object.entries(loaderCheck.fakeOrt()).map(([file, text]) => [`ort/${file}`, text]));
  const build = (engine, name, i, entries) => {
    const path = `${engine}/${String(i).repeat(16)}/`;
    return { build: name, path, files: Object.entries(entries).map(([file, text]) => { files[path + file] = text; return { file, sha256: sha(text), size: text.length }; }) };
  };
  const manifests = {
    opencv: { schema_version: 1, engine: 'opencv', version: '5.1.0', builds: ['simd', 'threads'].map((b, i) => build('opencv', b, i + 1, { 'opencv.js': OPENCV, 'opencv_js.wasm': b })) },
    litert: { schema_version: 1, engine: 'litert', version: '2.6.0', builds: [build('litert', 'core', 3, { 'core.js': 'core', 'wasm-utils.js': 'utils',
      ...Object.fromEntries(LITERT.flatMap((n) => [[`${n}.js`, GLUE], [`${n}.wasm`, n]])) })] },
    iree: { schema_version: 1, engine: 'iree', version: '3.15.0', builds: ['simd', 'threads'].map((b, i) => build('iree', b, i + 4, { 'iree-web.mjs': 'interface', 'iree-web.js': b, 'iree-web.wasm': `wasm ${b}`, 'webgpu_imports.mjs': 'calls' })) },
  };
  return { files, manifests };
}

function world({ ml = false, serve = {}, missing = [], relaxed = true, ...browser } = {}) {
  const { files, manifests } = site();
  for (const [engine, manifest] of Object.entries(manifests)) files[`${engine}/manifest.json`] = JSON.stringify(manifest);
  for (const engine of missing) delete files[`${engine}/manifest.json`];
  const { fetch, urls } = fetcher(files, serve);
  const seen = { urls, litert: [], ort: [], iree: [] };
  const sc = Object.assign(scope({ ...browser, ml: ml ? { createContext: async () => ({}) } : null }), {
    eval: globalThis.eval, importScripts: () => { throw new TypeError('module worker'); } });
  class Tensor { constructor(data, shape) { this.values = data; this.shape = shape; } async data() { return this.values; } delete() { seen.litert.push('delete'); } }
  const litert = { Tensor, supportsFeature: async () => relaxed,
    loadLiteRt: async (path) => { sc.importScripts(path); seen.litert.push(`load ${path.split('/').pop()}`, sc.Module.mainScriptUrlOrBlob === path, new TextDecoder().decode(sc.Module.wasmBinary)); },
    loadAndCompile: async (model, { accelerator }) => { seen.litert.push(accelerator); return { delete() { seen.litert.push('released'); }, getOutputDetails: () => [{ name: 'a' }, { name: 'b' }],
      run: async ([x]) => [2, 3].map((k) => new Tensor(x.values.map((v) => v * k), [1, 12])) }; } };
  const iree = { openIree: async ({ device, threads, module, glue, options }) => {
    seen.iree.push(`${device} ${threads} ${module.length} ${glue.slice(-14)} ${new TextDecoder().decode(options.wasmBinary)}`);
    return { close: async () => { seen.iree.push('closed'); }, run: async (x, shape) => [2, 3].map((k) => ({ dims: [1, shape.reduce((a, b) => a * b)], data: x.map((v) => v * k) })) }; } };
  const ort = { env: { wasm: {}, versions: { web: '1.31.1' } }, Tensor: class { constructor(type, data, dims) { Object.assign(this, { type, data, dims }); } },
    InferenceSession: { create: async (model, options) => { seen.ort.push(options); return { inputNames: ['images'], outputNames: ['a', 'b'], release: async () => {},
      run: async ({ images }) => ({ a: { dims: [1, 12], getData: async () => images.data.map((v) => v * 2) }, b: { dims: [1, 12], getData: async () => images.data.map((v) => v * 3) } }) }; } } };
  return { seen, scope: sc, options: { scope: sc, fetch, importModule: async (url) => (url.includes('/litert/') ? litert : url.endsWith('/iree-web.mjs') ? iree : ort) } };
}
const open = (w, engine, device, more = {}) => E.openEngine({ engine, device, model: new Uint8Array(5), dims: DIMS, ...more, ...w.options });
const states = async (w) => Object.fromEntries((await E.probeEngines(w.options)).map((e) => [`${e.engine}/${e.device}`, e.note ?? 'ready']));

export default {
  async choices() {
    await assert.rejects(open(world(), 'tfjs', 'cpu'), refused('unknown-engine'));
    await assert.rejects(open(world(), 'constructor', 'cpu'), refused('unknown-engine'));
    await assert.rejects(open(world(), 'opencv', 'gpu'), refused('unknown-device'));
    assert.deepEqual(Object.entries(E.ENGINES).map(([e, { format, devices }]) => `${e} ${format} ${devices}`), ['ort onnx auto,gpu,cpu,npu', 'opencv onnx cpu', 'litert tflite gpu,cpu,npu', 'iree vmfb gpu,cpu']);
  },
  async probe() {
    const full = world({ ml: true });
    assert.deepEqual(new Set(Object.values(await states(full))), new Set(['ready']));
    assert.deepEqual(full.seen.urls.map((u) => u.replace('https://example.test/app/', '')).sort(), ['iree/manifest.json', 'litert/manifest.json', 'opencv/manifest.json', 'ort/manifest.json'], 'a probe fetches no engine');
    const bare = await states(world({ gpu: 'null', missing: ['opencv'] }));
    assert.deepEqual([bare['ort/auto'], bare['ort/cpu'], bare['ort/gpu'], bare['ort/npu'], bare['opencv/cpu'], bare['litert/gpu'], bare['iree/gpu'], bare['iree/cpu']], ['ready', 'ready', 'no-webgpu', 'no-webnn', 'not-staged', 'no-webgpu', 'no-webgpu', 'ready']);
    assert.equal((await states(world({ serve: { 'opencv/manifest.json': '<!doctype html>' } })))['opencv/cpu'], 'not-staged', "a single-page app's index page is no manifest");
    assert.equal((await states(world({ serve: { 'opencv/manifest.json': '{"schema_version":2,"engine":"opencv"}' } })))['opencv/cpu'], 'not-staged');
  },
  async plan() {
    const plan = async (engine, device, o) => { const w = world(o); return { p: await E.planEngine({ engine, device, ...w.options }), urls: w.seen.urls.length }; };
    const cv = await plan('opencv', 'cpu', { isolated: false });
    assert.deepEqual([cv.p.build, cv.p.verified, cv.urls], ['simd', false, 1], 'the manifest alone is fetched');
    const lite = await plan('litert', 'npu', { ml: true });
    assert.deepEqual([lite.p.provider, lite.p.version, lite.p.webnn.ready, lite.urls], ['webnn', '2.6.0', true, 1]);
    const ort = await plan('ort', 'npu', { ml: true });
    assert.deepEqual([ort.p.provider, ort.p.verified, ort.urls], ['webnn', false, 1]);
    const target = async (device, o) => { const { p, urls } = await plan('iree', device, o); return `${p.target} ${p.build} ${urls}`; };
    assert.deepEqual([await target('gpu'), await target('cpu'), await target('cpu', { isolated: false })], ['webgpu simd 1', 'threads threads 1', 'simd simd 1'], 'the target names the module to download');
    await assert.rejects(plan('ort', 'npu'), refused('no-webnn'));
    await assert.rejects(plan('opencv', 'cpu', { missing: ['opencv'] }), refused('not-staged'));
    await assert.rejects(plan('opencv', 'npu'), refused('unknown-device'));
  },
  async opencv() {
    const iso = world();
    const m = await open(iso, 'opencv', 'cpu');
    assert.deepEqual([m.provenance.build, m.provenance.version, m.provenance.provider, m.provenance.verified], ['threads', '5.1.0', 'cpu', true]);
    assert.deepEqual([...(await m.run(X)).data], [...X.map((v) => v * 2)]);
    const again = await m.run(X.map((v) => v + 1));
    assert.deepEqual([again.dims, again.data[11]], [[1, 12], 24], 'the one blob is refilled');
    m.release();
    assert.equal((await open(world({ isolated: false }), 'opencv', 'cpu')).provenance.build, 'simd', 'threads need an isolated page');
    assert.equal((await (await open(world(), 'opencv', 'cpu', { output: 'named' })).run(X)).data[1], 3);
  },
  async files() {
    await assert.rejects(open(world({ serve: { [`opencv/${'2'.repeat(16)}/opencv.js`]: 'other bytes' } }), 'opencv', 'cpu'), refused('hash-mismatch'));
    await assert.rejects(open(world({ subtle: false }), 'opencv', 'cpu'), refused('unverifiable'));
    await assert.rejects(open(world({ missing: ['opencv'] }), 'opencv', 'cpu'), refused('not-staged'));
    await assert.rejects(open(world({ serve: { 'opencv/manifest.json': '<!doctype html>' } }), 'opencv', 'cpu'), refused('not-staged'));
    const { manifests } = site();
    const bad = (change) => { const m = structuredClone(manifests.opencv); change(m.builds[1]); return { serve: { 'opencv/manifest.json': JSON.stringify(m) } }; };
    await assert.rejects(open(world(bad((b) => { b.path = 'opencv/../../x/'; })), 'opencv', 'cpu'), refused('bad-manifest'));
    await assert.rejects(open(world(bad((b) => { b.path = `litert/${'3'.repeat(16)}/`; })), 'opencv', 'cpu'), refused('bad-manifest'));
    await assert.rejects(open(world(bad((b) => { delete b.files; })), 'opencv', 'cpu'), refused('bad-manifest'));
    await assert.rejects(open(world(bad((b) => { b.files.pop(); })), 'opencv', 'cpu'), refused('bad-manifest'));
  },
  async litert() {
    const pick = async (device, o) => { const v = world(o); const m = await open(v, 'litert', device); return `${m.provenance.wasm.replace(/litert_wasm_?|_?internal/g, '') || 'plain'} ${m.provenance.provider}`; };
    assert.equal(await pick('cpu', {}), 'threaded wasm');
    assert.equal(await pick('cpu', { isolated: false }), 'plain wasm');
    assert.equal(await pick('cpu', { relaxed: false }), 'compat wasm');
    assert.equal(await pick('gpu', {}), 'jspi webgpu');
    assert.equal(await pick('gpu', { jspi: false }), 'plain webgpu');
    assert.equal(await pick('npu', { ml: true }), 'jspi webnn');
    await assert.rejects(open(world({ gpu: 'null' }), 'litert', 'gpu'), refused('no-webgpu'));
    await assert.rejects(open(world(), 'litert', 'npu'), refused('no-webnn'));
    const v = world();
    globalThis.glueRan = 0;
    const theirs = v.scope.importScripts;
    const m = await open(v, 'litert', 'cpu', { output: 'b' });
    assert.equal(globalThis.glueRan, 1, 'the checked glue ran in place of importScripts');
    assert.equal(v.scope.importScripts, theirs, "the worker's own importScripts is back");
    assert.deepEqual(v.seen.litert.slice(0, 4), ['load litert_wasm_threaded_internal.js', true, 'litert_wasm_threaded_internal', 'wasm']);
    assert.equal(m.provenance.verified, true);
    assert.deepEqual([...(await m.run(X)).data], [...X.map((x) => x * 3)]);
    assert.equal(v.seen.litert.filter((s) => s === 'delete').length, 3, 'the input and both outputs are freed');
    await assert.rejects((await open(world(), 'litert', 'cpu', { output: 'z' })).run(X), refused('no-output'));
  },
  async iree() {
    const w = world();
    const m = await open(w, 'iree', 'cpu');
    assert.deepEqual([m.provenance.provider, m.provenance.target, m.provenance.version, m.provenance.threads, m.provenance.verified], ['cpu', 'threads', '3.15.0', 4, true]);
    assert.deepEqual((await m.run(X)), { dims: [1, 12], data: X.map((v) => v * 2) });
    await m.release();
    await open(world({ isolated: false }), 'iree', 'cpu').then((o) => assert.equal(o.provenance.threads, 0));
    const gpu = world({ cores: 32 });
    assert.equal((await open(gpu, 'iree', 'gpu')).provenance.provider, 'webgpu');
    assert.deepEqual([...w.seen.iree, ...gpu.seen.iree], [`cpu 4 5 ${'5'.repeat(2)}/iree-web.js wasm threads`, 'closed', `gpu 0 5 ${'4'.repeat(2)}/iree-web.js wasm simd`], 'the checked bytes and the checked glue');
    assert.equal((await open(world({ cores: 64 }), 'iree', 'cpu')).provenance.threads, 8, 'more threads than eight cost more than they give');
    assert.equal((await (await open(world(), 'iree', 'cpu', { output: 1 })).run(X)).data[1], 3);
    await assert.rejects(open(world(), 'iree', 'cpu', { output: 'b' }), refused('no-output'));
    await assert.rejects((await open(world(), 'iree', 'cpu', { output: 2 })).run(X), refused('no-output'));
    await assert.rejects(open(world({ gpu: 'null' }), 'iree', 'gpu'), refused('no-webgpu'));
  },
  async ort() {
    const build = async (device, o) => { const v = world(o); const m = await open(v, 'ort', device); return `${m.provenance.build} ${m.provenance.provider} ${v.seen.ort[0].graphOptimizationLevel}`; };
    assert.equal(await build('auto', {}), 'jspi webgpu undefined');
    assert.equal(await build('auto', { gpu: 'software' }), 'cpu wasm undefined', 'a software adapter is slower than the CPU build');
    assert.equal(await build('gpu', { gpu: 'software' }), 'jspi webgpu undefined', 'asked for, it is used');
    assert.equal(await build('cpu', {}), 'cpu wasm undefined');
    assert.equal(await build('npu', { ml: true }), 'jspi webnn disabled', 'ORT aborts on DEIM with its optimizer on');
    await assert.rejects(open(world({ gpu: 'null' }), 'ort', 'gpu'), refused('no-webgpu'));
    await assert.rejects(open(world(), 'ort', 'npu'), refused('no-webnn'));
    assert.equal((await (await open(world(), 'ort', 'cpu', { output: 'b' })).run(X)).data[2], 6);
    assert.equal((await (await open(world(), 'ort', 'cpu')).run(X)).data[2], 4, 'the first output by default');
    await assert.rejects((await open(world(), 'ort', 'cpu', { output: 'z' })).run(X), refused('no-output'));
  },
};
