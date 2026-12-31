#!/usr/bin/env node
// web-engines-check.js --site DIR [--browser cpu|webgpu|webnn] [--plain] [--older] [--models DIR] [--require ENGINE/DEVICE,...]: each engine web-engines.mjs finds ready computes in headless Chrome. See docs/web-ai-runtimes.md#choosing-an-engine-in-an-app
'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { findChrome, launch, sleep } = require('./check-docs-sidebars.js');
const { CASES } = require('./ort-web-loader-check.js');
const { olderBrowser } = require('./older-browser.js');
const { within, readOptions, serveRoutes, ISOLATION } = require('./ort-web-detector-parity.js');

const MODULES = path.join(__dirname, '..', '..', 'shared', 'web', 'javascript');
const BROWSERS = Object.freeze({ cpu: CASES['no-adapter'].flags, webgpu: CASES.jspi.flags, webnn: CASES.webnn.flags });
// Over an input of [1, 3, 4, 4]: the ONNX model answers r + 2g + 3b per pixel, the LiteRT one x + x.
const MODELS = Object.freeze({
  onnx: 'CAgSADqCAQomCgF4CgF3EgF5IgRDb252KhUKDGtlcm5lbF9zaGFwZUABQAGgAQcSAWcqGwgBCAMIAQgBEAFCAXdKDAAAgD8AAABAAABAQFobCgF4EhYKFAgBEhAK'
    + 'AggBCgIIAwoCCAQKAggEYhsKAXkSFgoUCAESEAoCCAEKAggBCgIIBAoCCARCBAoAEA0=',
  tflite: 'GAAAAFRGTDMAAA4AFAAQAAwACAAAAAQADgAAABAAAAAYAAAAHAAAAAMAAAABAAAABAAAAEz///8BAAAAMAAAAAEAAAAQAAAAAAAKAAoAAAAAAAQACgAAAAEAAAAA'
    + 'AA4AGAAUABAADAAIAAQADgAAADgAAAAQAAAAFAAAABgAAAAcAAAAAQAAADgAAAABAAAAAQAAAAEAAAAAAAAAAgAAAIQAAABMAAAABAAAAG1haW4AAA4AFAAAABAADAALAAQA'
    + 'DgAAACgAAAAAAAALCAAAAAwAAAABAAAAAQAAAAIAAAAAAAAAAAAAAAQABAAEAAAA2P///xwAAAAEAAAABAAAAAEAAAADAAAABAAAAAQAAAABAAAAeQAAAAwADAAIAAAAAAAE'
    + 'AAwAAAAcAAAABAAAAAQAAAABAAAAAwAAAAQAAAAEAAAAAQAAAHgAAAA=',
});

const EXECUTORCH = JSON.parse(fs.readFileSync(path.join(__dirname, '03-media', 'build', 'executorch-web', 'probe.json'), 'utf8'));

// Runs in a module worker: the probe for an empty choice, else that engine over three inputs.
async function answer({ choice, base, models }) {
  const { openEngine, planEngine, probeEngines } = await import(new URL('/web-engines.mjs', base).href);
  if (!choice) return { engines: await probeEngines({ base }) };
  // A compiled model is for one target, and only the browser knows which it needs.
  const compiled = models[choice.engine];
  const source = compiled ? compiled[(await planEngine({ engine: choice.engine, device: choice.device, base })).target] : models[choice.format];
  if (!source) return { note: 'no-model' };
  const model = Uint8Array.from(atob(source), (c) => c.charCodeAt(0));
  const opened = await openEngine({ engine: choice.engine, device: choice.device, base, model, dims: [1, 3, 4, 4] });
  for (let round = 0; round < 3; round++) {
    const x = Float32Array.from({ length: 48 }, (_, i) => i + round);
    const want = choice.format !== 'tflite' ? Array.from({ length: 16 }, (_, i) => x[i] + 2 * x[16 + i] + 3 * x[32 + i]) : Array.from(x, (v) => 2 * v);
    const got = Array.from((await opened.run(x)).data);
    if (got.length !== want.length || got.some((v, i) => Math.abs(v - want[i]) > 1e-3)) throw new Error(`input ${round}: ${got.slice(0, 4)}, not ${want.slice(0, 4)}`);
  }
  const { provider, build, wasm = null } = opened.provenance;
  await opened.release();
  return { provider, build: wasm || build };
}

const worker = (older) => `${older ? `(${olderBrowser})();` : ''}const answer = ${answer};\nonmessage = (m) => answer(m.data).then(postMessage, (e) => postMessage({ error: \`\${e.code || e.name}: \${e.message || e}\` }));\n`;

// Runs in the page. LiteRT.js loads once per scope, so each choice gets a worker of its own.
function inWorker(o) {
  return new Promise((resolve) => {
    const worker = new Worker('/worker.mjs', { type: 'module' });
    const done = (reply) => { worker.terminate(); resolve(reply); };
    worker.onmessage = (m) => done(m.data);
    worker.onerror = (e) => done({ error: e.message || 'the worker failed' });
    worker.postMessage(o);
  });
}

function route({ site, older }, pathname) {
  if (pathname === '/') return { body: '<!doctype html><meta charset="utf-8"><title>Web engines check</title>', type: 'text/html' };
  if (pathname === '/worker.mjs') return { body: worker(older), type: 'text/javascript' };
  const file = pathname.startsWith('/site/') ? within(site, pathname.slice('/site/'.length)) : within(MODULES, pathname.slice(1));
  return file ? { file } : null;
}

// <folder>/<engine>/<target><suffix>, as that engine's compile script writes its probe model.
function compiledModels(folder, engine, suffix) {
  const from = path.join(folder, engine);
  const files = folder && fs.existsSync(from) ? fs.readdirSync(from).filter((name) => name.endsWith(suffix)) : [];
  return Object.fromEntries(files.map((name) => [path.basename(name, suffix), fs.readFileSync(path.join(from, name), 'base64')]));
}

async function ask(browser, { origin, models }, choice) {
  const args = JSON.stringify({ choice, base: `${origin}/site/`, models });
  const reply = await browser.send('Runtime.evaluate', { expression: `(${inWorker})(${args})`, awaitPromise: true, returnByValue: true }, 180000);
  return (reply.result && reply.result.result && reply.result.result.value) || { error: JSON.stringify(reply.result || reply.error) };
}

/** One line per engine and device, and the names of those that failed or that `required` names and this browser lacks. */
async function check(browser, page, required) {
  const probe = await ask(browser, page, null);
  if (probe.error) throw new Error(probe.error);
  const failed = [];
  for (const choice of probe.engines) {
    const name = `${choice.engine}/${choice.device}`;
    const result = choice.ready ? await ask(browser, page, choice) : { note: choice.note };
    if (result.error || (result.note && required.includes(name))) failed.push(name);
    process.stdout.write(`web-engines-check: ${name}: ${result.error ? `FAIL ${result.error}` : result.note ?? `computes (${result.provider}, ${result.build})`}\n`);
  }
  return failed;
}

async function main() {
  const opts = readOptions(process.argv.slice(2), { defaults: { browser: 'cpu', plain: false, older: false, require: '', models: '' }, required: ['site'], switches: { '--plain': 'plain', '--older': 'older' },
    options: { '--site': 'site', '--browser': 'browser', '--require': 'require', '--models': 'models' } });
  if (!Object.hasOwn(BROWSERS, opts.browser)) throw new Error(`--browser is one of ${Object.keys(BROWSERS).join(', ')}, not ${opts.browser}`);
  if (!fs.existsSync(opts.site)) throw new Error(`${opts.site} does not exist`);
  const chrome = findChrome();
  if (!chrome) throw new Error('no Chrome (CHROME_EXECUTABLE, chrome, chromium): the family image carries Chrome for Testing');
  const server = await serveRoutes((pathname) => route(opts, pathname), opts.plain ? {} : ISOLATION);
  const origin = `http://127.0.0.1:${server.address().port}`;
  let browser;
  try {
    browser = await launch(chrome, BROWSERS[opts.browser], () => {});
    await browser.send('Page.navigate', { url: `${origin}/` });
    for (let i = 0; i < 300 && !browser.loaded.length; i++) await sleep(100);
    const models = { ...MODELS, iree: compiledModels(opts.models, 'iree', '.vmfb'), tvm: compiledModels(opts.models, 'tvm', '.wasm'), executorch: EXECUTORCH };
    const failed = await check(browser, { origin, models }, opts.require.split(',').filter(Boolean));
    if (failed.length) throw new Error(`${failed.join(', ')} did not compute`);
  } finally {
    try { if (browser) await browser.close(); } finally { server.close(); }
  }
}

main().catch((error) => { process.stderr.write(`web-engines-check: ${error.message}\n`); process.exitCode = 1; });
