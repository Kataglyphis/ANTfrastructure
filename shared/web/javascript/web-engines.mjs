// web-engines.mjs: one interface over the browser engines the image ships, so a visitor picks what runs a model. See the hub's web-ai-runtimes.md § Choosing an engine in an app
import { createSession, loadOrtWeb, planOrtWeb, probeCapabilities, probeWebnn } from './ort-web-loader.mjs';

export const SCHEMA_VERSION = 1;
// format: the model file the engine reads. devices: what a visitor may ask it for.
export const ENGINES = Object.freeze({
  ort: Object.freeze({ format: 'onnx', devices: Object.freeze(['auto', 'gpu', 'cpu', 'npu']) }),
  opencv: Object.freeze({ format: 'onnx', devices: Object.freeze(['cpu']) }),
  litert: Object.freeze({ format: 'tflite', devices: Object.freeze(['gpu', 'cpu', 'npu']) }),
  iree: Object.freeze({ format: 'vmfb', devices: Object.freeze(['gpu', 'cpu']) }),
});
const LITERT_ACCELERATORS = Object.freeze({ gpu: 'webgpu', cpu: 'wasm', npu: 'webnn' });
const BUILD_PATH = /^(opencv|litert|iree)\/[0-9a-f]{16}\/$/;

/** A refusal: `code` names it, `provenance` holds what was chosen before it. */
export class WebEngineError extends Error {
  constructor(code, message, provenance = null) {
    super(message);
    this.name = 'WebEngineError';
    this.code = code;
    this.provenance = provenance;
  }
}

function assertChoice(engine, device) {
  if (!Object.hasOwn(ENGINES, engine)) throw new WebEngineError('unknown-engine', `no engine ${engine}: one of ${Object.keys(ENGINES).join(', ')}`);
  if (!ENGINES[engine].devices.includes(device)) {
    throw new WebEngineError('unknown-device', `${engine} has no device ${device}: one of ${ENGINES[engine].devices.join(', ')}`);
  }
}

function context({ base = null, scope = globalThis, fetch: fetchFn = (...a) => scope.fetch(...a), importModule = (url) => import(url) } = {}) {
  return { root: new URL(base ?? './', scope.location && scope.location.href), scope, fetch: fetchFn, importModule };
}

// The engine's manifest as stage-web-engines.py writes it; null when the site does not carry the engine.
async function stagedManifest(engine, { root, fetch }) {
  const url = new URL(`${engine}/manifest.json`, root).href;
  const response = await fetch(url, { cache: 'no-cache' });
  if (!response.ok) return null;
  // A single-page app answers a missing file with its index page.
  const manifest = await response.json().catch(() => null);
  return manifest && manifest.schema_version === SCHEMA_VERSION && (engine === 'ort' || manifest.engine === engine) ? manifest : null;
}

function stagedBuild(manifest, engine, build) {
  const entry = manifest && Array.isArray(manifest.builds) ? manifest.builds.find((b) => b && b.build === build) : null;
  if (!entry) throw new WebEngineError('not-staged', `this site does not carry ${engine}'s ${build} build`);
  if (!BUILD_PATH.test(entry.path || '') || !entry.path.startsWith(`${engine}/`) || !Array.isArray(entry.files)) {
    throw new WebEngineError('bad-manifest', `${engine}'s ${build} build has no plain path or no files`);
  }
  return entry;
}

function hex(buffer) {
  return Array.from(new Uint8Array(buffer), (b) => b.toString(16).padStart(2, '0')).join('');
}

// The named files' bytes, each compared with the manifest before anything runs.
async function checkedFiles(entry, names, { root, scope, fetch }) {
  const subtle = scope.crypto && scope.crypto.subtle;
  if (!subtle) throw new WebEngineError('unverifiable', 'no crypto.subtle (it needs a secure context): the engine files cannot be checked');
  return Promise.all(names.map(async (name) => {
    const item = entry.files.find((f) => f.file === name);
    if (!item) throw new WebEngineError('bad-manifest', `${entry.path} lists no ${name}`);
    const url = new URL(entry.path + name, root).href;
    const response = await fetch(url);
    if (!response.ok) throw new WebEngineError('fetch-failed', `${url}: HTTP ${response.status}`);
    const bytes = await response.arrayBuffer();
    const actual = hex(await subtle.digest('SHA-256', bytes));
    if (actual !== item.sha256) throw new WebEngineError('hash-mismatch', `${url}: sha256 ${actual}, the manifest says ${item.sha256}`);
    return { url, bytes: new Uint8Array(bytes), text: () => new TextDecoder().decode(bytes) };
  }));
}

function realAdapter(caps) {
  return !!(caps.adapter && !caps.adapter.is_fallback);
}

/** Every engine and device with whether it runs here, and why not. `note` is null when it does; nothing but manifests is fetched. */
export async function probeEngines(options = {}) {
  const at = context(options);
  const [caps, npu, ...manifests] = await Promise.all([probeCapabilities({ scope: at.scope }), probeWebnn('npu', { scope: at.scope }),
    ...Object.keys(ENGINES).map((engine) => stagedManifest(engine, at).catch(() => null))]);
  const notes = { auto: null, cpu: null, gpu: caps.adapter ? null : 'no-webgpu', npu: npu.ready ? null : npu.note };
  return Object.keys(ENGINES).flatMap((engine, i) => ENGINES[engine].devices.map((device) => {
    const note = manifests[i] ? notes[device] : 'not-staged';
    return { engine, device, format: ENGINES[engine].format, ready: note === null, note };
  }));
}

// auto takes the GPU only when a real adapter answers: a software one is slower than the CPU build.
async function ortOptions(device, at) {
  if (device === 'cpu') return { build: 'cpu' };
  if (device === 'npu') return { webnn: 'npu' };
  const capabilities = await probeCapabilities({ scope: at.scope });
  return device === 'auto' && !realAdapter(capabilities) ? { build: 'cpu', capabilities } : { capabilities };
}

async function planOrt(device, at) {
  const options = { base: at.root.href, scope: at.scope, fetch: at.fetch, ...(await ortOptions(device, at)) };
  const { provenance } = await planOrtWeb(options);
  if (device === 'gpu' && provenance.provider !== 'webgpu') {
    throw new WebEngineError('no-webgpu', `WebGPU is unavailable here: ${provenance.reason_text || provenance.reason}`, provenance);
  }
  if (device === 'npu' && provenance.provider !== 'webnn') {
    throw new WebEngineError('no-webnn', `WebNN is unavailable here: ${provenance.webnn.note}`, provenance);
  }
  return { options, provenance };
}

async function openOrt(device, model, dims, output, at) {
  const { options } = await planOrt(device, at);
  const loaded = await loadOrtWeb({ ...options, importModule: at.importModule });
  // ORT 1.31.1 aborts on DEIM under WebNN while its graph optimizer is on.
  const session = await createSession(loaded, model, { scope: at.scope, options: loaded.provenance.provider === 'webnn' ? { graphOptimizationLevel: 'disabled' } : {} });
  return {
    provenance: loaded.provenance,
    async run(data) {
      const outputs = await session.run({ [session.inputNames[0]]: new loaded.ort.Tensor('float32', data, dims) });
      const tensor = outputs[output ?? session.outputNames[0]];
      if (!tensor) throw new WebEngineError('no-output', `the model has no output ${output}: ${session.outputNames.join(', ')}`);
      return { dims: Array.from(tensor.dims), data: await tensor.getData() };
    },
    release: () => session.release(),
  };
}

function planned(engine, provider, manifest, build, capabilities) {
  const entry = stagedBuild(manifest, engine, build);
  return { entry, provenance: { schema_version: SCHEMA_VERSION, engine, build, provider, path: entry.path, version: manifest.version ?? null, verified: false, capabilities } };
}

async function planOpencv(_device, at) {
  const caps = await probeCapabilities({ scope: at.scope });
  return planned('opencv', 'cpu', await stagedManifest('opencv', at), caps.cross_origin_isolated ? 'threads' : 'simd', caps);
}

async function openOpencv(device, model, dims, output, at) {
  const { entry, provenance } = await planOpencv(device, at);
  const [script, wasm] = await checkedFiles(entry, ['opencv.js', 'opencv_js.wasm'], at);
  const base = new URL(entry.path, at.root).href;
  const holder = { exports: {} };
  // opencv.js is no module: as a function body it leaves the page's globals alone and runs in a module worker.
  const factory = new Function('Module', 'module', 'exports', 'define', `${script.text()}\n;return module.exports;`);
  const made = factory({ wasmBinary: wasm.bytes, locateFile: (file) => base + file, mainScriptUrlOrBlob: script.url }, holder, holder.exports, undefined);
  const cv = await (typeof made === 'function' ? made() : made);
  provenance.verified = true;
  provenance.version = (/OpenCV (\d+\.\d+\.\d+\S*)/.exec(cv.getBuildInformation()) || [])[1] ?? null;
  const [, , height, width] = dims;
  cv.FS_createDataFile('/', 'model.onnx', model, true, false, false);
  const net = cv.readNetFromONNX('/model.onnx');
  cv.FS_unlink('/model.onnx');
  // OpenCV.js binds no constructor for a 4-D Mat, so blobFromImage makes the one that every run refills.
  const seed = new cv.Mat(height, width, cv.CV_8UC3);
  const blob = cv.blobFromImage(seed, 1, new cv.Size(width, height), new cv.Scalar(0, 0, 0), false, false);
  seed.delete();
  return {
    provenance,
    async run(data) {
      blob.data32F.set(data);
      net.setInput(blob);
      const result = output === null ? net.forward() : net.forward(output);
      const answer = { dims: Array.from(result.matSize), data: result.data32F.slice() };
      result.delete();
      return answer;
    },
    release() { blob.delete(); net.delete(); },
  };
}

// The LiteRT build for this browser: JSPI for a GPU or an NPU, threads for the CPU, each only with relaxed SIMD.
async function litertBuild(litert, device, caps) {
  if (!(await litert.supportsFeature('relaxedSimd'))) return 'litert_wasm_compat_internal';
  if (device !== 'cpu') return caps.jspi ? 'litert_wasm_jspi_internal' : 'litert_wasm_internal';
  return caps.cross_origin_isolated ? 'litert_wasm_threaded_internal' : 'litert_wasm_internal';
}

// LiteRT.js fetches its glue with importScripts, which a module worker refuses; the checked text runs in its place.
async function loadLitert(litert, glue, wasm, base, scope) {
  const before = Object.getOwnPropertyDescriptor(scope, 'importScripts');
  const run = scope.eval;
  scope.Module = { wasmBinary: wasm.bytes, locateFile: (file) => base + file, mainScriptUrlOrBlob: glue.url };
  Object.defineProperty(scope, 'importScripts', { configurable: true, writable: true, value: () => { run(glue.text()); } });
  try {
    await litert.loadLiteRt(glue.url);
  } finally {
    delete scope.importScripts;
    if (before) Object.defineProperty(scope, 'importScripts', before);
  }
}

function assertAdapter(device, caps) {
  if (device === 'gpu' && !caps.adapter) throw new WebEngineError('no-webgpu', 'WebGPU is unavailable here');
}

async function planLitert(device, at) {
  const caps = await probeCapabilities({ scope: at.scope });
  assertAdapter(device, caps);
  const npu = device === 'npu' ? await probeWebnn('npu', { scope: at.scope }) : null;
  if (npu && !npu.ready) throw new WebEngineError('no-webnn', `WebNN is unavailable here: ${npu.note}`);
  const plan = planned('litert', LITERT_ACCELERATORS[device], await stagedManifest('litert', at), 'core', caps);
  if (npu) plan.provenance.webnn = npu;
  return plan;
}

async function openLitert(device, model, dims, output, at) {
  const { entry, provenance } = await planLitert(device, at);
  const [core] = await checkedFiles(entry, ['core.js', 'wasm-utils.js'], at);
  const litert = await at.importModule(core.url);
  const name = await litertBuild(litert, device, provenance.capabilities);
  const [glue, wasm] = await checkedFiles(entry, [`${name}.js`, `${name}.wasm`], at);
  await loadLitert(litert, glue, wasm, new URL(entry.path, at.root).href, at.scope);
  const compiled = await litert.loadAndCompile(model, { accelerator: LITERT_ACCELERATORS[device] });
  Object.assign(provenance, { verified: true, wasm: name });
  return {
    provenance,
    async run(data) {
      const input = new litert.Tensor(data, dims);
      const tensors = await compiled.run([input]);
      input.delete();
      const index = output === null ? 0 : compiled.getOutputDetails().findIndex((d) => d.name === output);
      if (index < 0) throw new WebEngineError('no-output', `the model has no output ${output}`);
      const answer = { dims: Array.from(tensors[index].shape), data: await tensors[index].data() };
      for (const tensor of tensors) tensor.delete();
      return answer;
    },
    release: () => compiled.delete(),
  };
}

// A module is compiled for one target, so provenance.target names the one this browser needs before any download.
async function planIree(device, at) {
  const caps = await probeCapabilities({ scope: at.scope });
  assertAdapter(device, caps);
  const build = device === 'cpu' && caps.cross_origin_isolated ? 'threads' : 'simd';
  const plan = planned('iree', device === 'gpu' ? 'webgpu' : 'cpu', await stagedManifest('iree', at), build, caps);
  plan.provenance.target = device === 'gpu' ? 'webgpu' : build;
  return plan;
}

async function openIree(device, model, dims, output, at) {
  const { entry, provenance } = await planIree(device, at);
  if (output !== null && !Number.isInteger(output)) throw new WebEngineError('no-output', `a compiled module keeps no output names: ${output} is not its position`);
  const [runtime, glue, wasm] = await checkedFiles(entry, ['iree-web.mjs', 'iree-web.js', 'iree-web.wasm', 'webgpu_imports.mjs'], at);
  const iree = await at.importModule(runtime.url);
  const cores = (at.scope.navigator && at.scope.navigator.hardwareConcurrency) || 2;
  const threads = provenance.build === 'threads' ? Math.min(8, Math.max(1, Math.ceil(cores / 2))) : 0;
  const opened = await iree.openIree({ device, threads, module: model, glue: glue.url, options: { wasmBinary: wasm.bytes } });
  Object.assign(provenance, { verified: true, threads });
  return {
    provenance,
    async run(data) {
      const results = await opened.run(data, dims);
      const result = results[output ?? 0];
      if (!result) throw new WebEngineError('no-output', `the module has ${results.length} outputs, none at ${output}`);
      return { dims: result.dims, data: result.data };
    },
    release: () => opened.close(),
  };
}

const PLAN = { ort: planOrt, opencv: planOpencv, litert: planLitert, iree: planIree };
const OPEN = { ort: openOrt, opencv: openOpencv, litert: openLitert, iree: openIree };

/** What openEngine would run here, as its provenance; nothing but a manifest is fetched, and a device that cannot run is refused. */
export async function planEngine({ engine = 'ort', device = ENGINES[engine]?.devices[0], ...options }) {
  assertChoice(engine, device);
  return (await PLAN[engine](device, context(options))).provenance;
}

/** The model on the engine: `run(Float32Array)` answers `{ dims, data }` of `output`, the model's first one by default. One float input of `dims`. */
export async function openEngine({ engine = 'ort', device = ENGINES[engine]?.devices[0], model, dims, output = null, ...options }) {
  assertChoice(engine, device);
  const opened = await OPEN[engine](device, model, dims, output, context(options));
  return { engine, device, ...opened };
}
