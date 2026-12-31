// iree-web-cases.mjs <iree-web.mjs> <empty folder>: test-iree-web.sh's cases for the interface, over a stand-in for Emscripten's module.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const [source, folder] = process.argv.slice(2);
fs.mkdirSync(folder);
fs.copyFileSync(source, path.join(folder, 'iree-web.mjs'));
fs.writeFileSync(path.join(folder, 'webgpu_imports.mjs'), 'export const createImports = (context) => { context.insertWebGPUHandle = (d) => (context.device = d, 7); return { context }; };\n');
// The bridge as the interface meets it: memory, one result of each kind, and a state that settles in a later poll.
fs.writeFileSync(path.join(folder, 'glue.mjs'), `export default async (options) => {
  const m = globalThis.made = { options, HEAPU8: new Uint8Array(4096), calls: [], live: new Set(), top: 8 };
  const say = (name) => (...a) => { m.calls.push([name, ...a].join(' ')); m.state = 0; queueMicrotask(() => { m.state = m.fail === name ? -1 : 1; options.iree.proactor.wake(); }); return m.stuck === name ? 1 : 0; };
  return Object.assign(m, { _malloc: (n) => { if (n > (options.free ?? 4096)) return 0; const at = m.top; m.top += (n + 23) & ~15; m.live.add(at); return at; }, _free: (at) => m.live.delete(at), UTF8ToString: () => 'INTERNAL; broken',
    _iw_state: () => m.state, _iw_message: () => 0, _iw_poll() {}, _iw_open: say('open'), _iw_load: say('load'), _iw_close: say('close'),
    _iw_run: (x, n, s, rank) => { m.input = Array.from(new Float32Array(m.HEAPU8.buffer, x, n)); m.shape = Array.from(new Uint32Array(m.HEAPU8.buffer, s, rank)); return say('run')(); },
    _iw_result_count: () => 2, _iw_result_type: (i) => [0x21000020, 0x10000040][i], _iw_result_data: (i) => 2048 + 64 * i, _iw_result_bytes: () => 16,
    _iw_result_rank: (i) => 2 - i, _iw_result_dim: (i, d) => [[1, 4], [2]][i][d], PThread: { terminateAllThreads: () => m.calls.push('threads ended') } });
};\n`);
const { openIree } = await import(pathToFileURL(path.join(folder, 'iree-web.mjs')).href);
const glue = pathToFileURL(path.join(folder, 'glue.mjs')).href;
const MODULE = Uint8Array.from({ length: 70 }, (_, i) => i);

const cases = {
  async cpu() {
    const opened = await openIree({ module: MODULE, glue, options: { wasmBinary: 'bytes' } });
    const m = globalThis.made;
    assert.equal(m.options.wasmBinary, 'bytes');
    const [, at, length] = m.calls[1].split(' ').map(Number);
    assert.deepEqual([m.calls[0], at % 64, length, Array.from(m.HEAPU8.slice(at, at + 70))], ['open 0 0', 0, 70, Array.from(MODULE)], 'the module lies on a 64-byte boundary');
    new Float32Array(m.HEAPU8.buffer, 2048, 4).set([1.5, 2, 3, 4]);
    new BigInt64Array(m.HEAPU8.buffer, 2112, 2).set([5n, -6n]);
    const held = m.live.size;
    const results = await opened.run(Float32Array.of(9, 8, 7), [1, 3]);
    assert.deepEqual([m.input, m.shape], [[9, 8, 7], [1, 3]]);
    assert.deepEqual(results.map(({ data, dims }) => [data, dims]), [[Float32Array.of(1.5, 2, 3, 4), [1, 4]], [BigInt64Array.of(5n, -6n), [2]]]);
    assert.equal(m.live.size, held, 'a run frees its input');
    await opened.close();
    assert.equal(m.live.size, 0, 'closing frees the module');
  },
  async threads() {
    const opened = await openIree({ threads: 3, module: MODULE, glue });
    assert.deepEqual([globalThis.made.options.threads, globalThis.made.calls[0]], [3, 'open 0 3']);
    await opened.close();
    assert.equal(globalThis.made.calls.at(-1), 'threads ended');
  },
  async failure() {
    const opened = await openIree({ module: MODULE, glue });
    const held = globalThis.made.live.size;
    globalThis.made.fail = 'run';
    await assert.rejects(opened.run(Float32Array.of(1), [1]), /IREE: INTERNAL; broken/);
    assert.equal(globalThis.made.live.size, held, 'a failed run frees its input too');
    globalThis.made.fail = null;
    globalThis.made.stuck = 'run';
    await assert.rejects(opened.run(Float32Array.of(1), [1]), /no thread to work on/);
    await assert.rejects(openIree({ module: MODULE, glue, options: { free: 100 } }), /no memory for 134 bytes/);
    assert.deepEqual(Array.from(globalThis.made.HEAPU8.slice(0, 70)), Array(70).fill(0), 'without memory nothing is written, above all not at address 0');
    const small = await openIree({ module: MODULE, glue, options: { free: 140 } });
    await assert.rejects(small.run(new Float32Array(40), [40]), /no memory for 164 bytes/);
  },
  async gpu() {
    const asked = [];
    const limits = { maxStorageBufferBindingSize: 1, maxBufferSize: 2, maxStorageBuffersPerShaderStage: 3, maxBindGroups: 4 };
    const gpu = { requestAdapter: async () => ({ limits, requestDevice: async (o) => { asked.push(o); return { destroy: () => asked.push('destroyed') }; } }) };
    Object.defineProperty(globalThis, 'navigator', { configurable: true, value: { gpu } });
    await (await openIree({ device: 'gpu', module: MODULE, glue })).close();
    assert.deepEqual(asked, [{ requiredLimits: { maxStorageBufferBindingSize: 1, maxBufferSize: 2, maxStorageBuffersPerShaderStage: 3 } }, 'destroyed']);
    assert.equal(globalThis.made.calls[0], 'open 7 0');
    await (await openIree({ device: 'gpu', gpuDevice: { destroy: () => asked.push('theirs') }, module: MODULE, glue })).close();
    assert.equal(asked.length, 2, "a caller's device is neither requested nor destroyed");
    gpu.requestAdapter = async () => null;
    await assert.rejects(openIree({ device: 'gpu', module: MODULE, glue }), /WebGPU has no adapter/);
  },
  async timers() {
    const opened = await openIree({ module: MODULE, glue });
    const { options, HEAPU8 } = globalThis.made;
    const { proactor } = options.iree;
    const drain = (capacity) => { const n = proactor.ring_drain(1024, capacity); return Array.from(new Int32Array(HEAPU8.buffer, 1024, 2 * n)); };
    proactor.timer_start(11, 0n);
    proactor.timer_start(12, BigInt(Math.round((performance.now() + 60000) * 1e6)));
    assert.deepEqual([proactor.timer_cancel(12), proactor.timer_cancel(12)], [1, 0], 'a timer is cancelled once');
    proactor.timer_start(13, 0n);
    await new Promise((resolve) => { setTimeout(resolve, 20); });
    assert.deepEqual([drain(1), drain(4), drain(4)], [[11, 0], [13, 0], []], 'a full ring keeps the rest');
    await opened.close();
  },
};
for (const run of Object.values(cases)) await run();
console.log(Object.keys(cases).join(' '));
