#!/usr/bin/env node
// llama-web-check.js --lib DIR --model FILE [--browser cpu|webgpu] [--plain] [--older]: llama.cpp's browser build answers "abc" with "defgh" in headless Chrome. See docs/web-ai-runtimes.md#llamacpp
'use strict';

const fs = require('node:fs');
const { findChrome, launch, sleep } = require('./check-docs-sidebars.js');
const { CASES } = require('./ort-web-loader-check.js');
const { olderBrowser } = require('./older-browser.js');
const { within, readOptions, serveRoutes, ISOLATION } = require('./ort-web-detector-parity.js');

const BROWSERS = Object.freeze({ cpu: CASES['no-adapter'].flags, webgpu: CASES.jspi.flags });
const PROMPT = 'abc';
const ANSWER = 'defgh';

// Runs in the page.
async function answer({ prompt, tokens, gpu }) {
  const { Wllama } = await import('/lib/wllama.js');
  const lines = [];
  const note = (...parts) => { lines.push(parts.join(' ')); };
  const wllama = new Wllama({ default: '/lib/wllama.wasm' }, { logger: { debug: note, log: note, warn: note, error: note } });
  wllama.setCompat({ wasm: '/lib/wllama-compat.wasm' });
  try {
    const blob = await (await fetch('/model.gguf')).blob();
    await wllama.loadModel([blob], { n_ctx: 64, n_gpu_layers: gpu ? 99 : 0 });
    const reply = await wllama.createCompletion({ prompt, max_tokens: tokens, temperature: 0 });
    const offloaded = lines.map((line) => /offloaded (\d+)\/(\d+) layers to GPU/.exec(line)).find(Boolean);
    return { text: reply.choices[0].text, threads: wllama.isMultithread(), gpu: offloaded ? offloaded.slice(1, 3).map(Number) : [0, 0] };
  } catch (error) {
    return { error: `${error.message || error}\n${lines.slice(-20).join('\n')}` };
  }
}

function route({ lib, model }, pathname) {
  if (pathname === '/') return { body: '<!doctype html><meta charset="utf-8"><title>llama.cpp check</title>', type: 'text/html' };
  if (pathname === '/model.gguf') return { file: model };
  const file = pathname.startsWith('/lib/') ? within(lib, pathname.slice('/lib/'.length)) : null;
  return file ? { file } : null;
}

/** What is wrong with the reply, or null: the text, the module this browser needs, the threads an isolated page gives, and every layer on the GPU that was asked for. */
function verdict(reply, { plain, gpu, module }) {
  if (reply.error) return reply.error;
  if (reply.text !== ANSWER) return `"${PROMPT}" was answered with "${reply.text}", not "${ANSWER}"`;
  if (String(reply.modules) !== module) return `the page loaded ${reply.modules}, not ${module}`;
  if (reply.threads === plain) return `threads are ${reply.threads ? 'on' : 'off'} on ${plain ? 'a plain' : 'an isolated'} page`;
  const [on, all] = reply.gpu;
  if (gpu ? !all || on !== all : on) return `${on} of ${all} layers ran on the GPU`;
  return null;
}

async function main() {
  const opts = readOptions(process.argv.slice(2), { defaults: { browser: 'cpu', plain: false, older: false }, required: ['lib', 'model'], switches: { '--plain': 'plain', '--older': 'older' },
    options: { '--lib': 'lib', '--model': 'model', '--browser': 'browser' } });
  if (!Object.hasOwn(BROWSERS, opts.browser)) throw new Error(`--browser is one of ${Object.keys(BROWSERS).join(', ')}, not ${opts.browser}`);
  for (const file of [opts.lib, opts.model]) if (!fs.existsSync(file)) throw new Error(`${file} does not exist`);
  const chrome = findChrome();
  if (!chrome) throw new Error('no Chrome (CHROME_EXECUTABLE, chrome, chromium): the family image carries Chrome for Testing');
  const modules = new Set();
  const server = await serveRoutes((pathname) => { if (pathname.endsWith('.wasm')) modules.add(pathname.slice('/lib/'.length)); return route(opts, pathname); }, opts.plain ? {} : ISOLATION);
  const gpu = opts.browser === 'webgpu';
  let browser;
  try {
    browser = await launch(chrome, BROWSERS[opts.browser], () => {});
    await browser.send('Page.navigate', { url: `http://127.0.0.1:${server.address().port}/` });
    for (let i = 0; i < 300 && !browser.loaded.length; i++) await sleep(100);
    const args = JSON.stringify({ prompt: PROMPT, tokens: ANSWER.length, gpu });
    const sent = await browser.send('Runtime.evaluate', { expression: `${opts.older ? `(${olderBrowser})();` : ''}(${answer})(${args})`, awaitPromise: true, returnByValue: true }, 180000);
    const reply = (sent.result && sent.result.result && sent.result.result.value) || { error: JSON.stringify(sent.result || sent.error) };
    reply.modules = [...modules];
    const wrong = verdict(reply, { plain: opts.plain, gpu, module: opts.older ? 'wllama-compat.wasm' : 'wllama.wasm' });
    if (wrong) throw new Error(wrong);
    process.stdout.write(`llama-web-check: answers (${gpu ? 'webgpu' : 'cpu'}, ${reply.threads ? 'threads' : 'one thread'}, ${reply.modules})\n`);
  } finally {
    try { if (browser) await browser.close(); } finally { server.close(); }
  }
}

if (require.main === module) main().catch((error) => { process.stderr.write(`llama-web-check: ${error.message}\n`); process.exitCode = 1; });
else module.exports = { verdict };
