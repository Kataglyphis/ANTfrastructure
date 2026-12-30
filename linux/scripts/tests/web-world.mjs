// web-world.mjs: a browser's scope and its fetch as stand-ins, for the web modules' suites in node.
import { createHash } from 'node:crypto';

export const ADAPTER = { info: { vendor: 'google', architecture: 'swiftshader', device: '', description: 'SwiftShader' } };
export const SOFTWARE = { info: { ...ADAPTER.info, isFallbackAdapter: true } };
export const sha = (text) => createHash('sha256').update(text).digest('hex');

// answers: what each successive requestAdapter() call gets ('null', 'adapter', 'software', 'throws', 'hangs'); the last one repeats.
export function scope({ secure = true, isolated = true, jspi = true, gpu = 'adapter', subtle = true, cores = 8, answers = null, ml = null } = {}) {
  const calls = [];
  const timers = [];
  const requestAdapter = async () => {
    const answer = answers ? answers[Math.min(calls.length, answers.length - 1)] : gpu;
    calls.push('requestAdapter');
    if (answer === 'throws') throw new Error('device lost');
    if (answer === 'hangs') return new Promise(() => {});
    return { adapter: ADAPTER, software: SOFTWARE }[answer] ?? null;
  };
  const lines = [];
  return { calls, timers, lines, isSecureContext: secure, crossOriginIsolated: isolated,
    WebAssembly: jspi === true ? { Suspending: function () {}, promising: function () {} } : jspi === 'half' ? { Suspending: function () {} } : {},
    navigator: { hardwareConcurrency: cores, gpu: gpu === 'none' ? undefined : { requestAdapter }, ...(ml ? { ml } : {}) },
    setTimeout: (f, ms) => { timers.push(ms); return setTimeout(f, gpu === 'hangs' ? 0 : ms); }, clearTimeout,
    crypto: subtle ? globalThis.crypto : {}, location: { href: 'https://example.test/app/index.html' },
    console: { log: (...a) => lines.push(['log', ...a]), info() {}, warn() {}, error: (...a) => lines.push(['error', ...a]), debug() {} } };
}

// fetch over the fixture site, recording each URL; serve() changes what one path answers.
export function fetcher(files, serve = {}) {
  const urls = [];
  const fetch = async (url) => {
    urls.push(url);
    const rel = new URL(url).pathname.replace(/^\/app\//, '');
    const body = rel in serve ? serve[rel] : files[rel];
    if (body === undefined || body === 404) return { ok: false, status: 404 };
    const bytes = new TextEncoder().encode(body);
    return { ok: true, status: 200, arrayBuffer: async () => bytes.buffer, json: async () => JSON.parse(body) };
  };
  return { fetch, urls };
}
