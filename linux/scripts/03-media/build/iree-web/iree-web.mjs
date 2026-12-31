// Runs a compiled IREE module (.vmfb) on the CPU or through WebGPU. See docs/web-ai-runtimes.md § IREE
import { createImports as webgpuImports } from './webgpu_imports.mjs';

const TYPES = { 0x21000020: Float32Array, 0x10000040: BigInt64Array, 0x10000020: Int32Array, 0x11000020: Int32Array, 0x11000040: BigInt64Array, 0x13000008: Uint8Array, 0x20000020: Float32Array };

// The proactor's six imports without a thread to block: completions queue here, and a microtask hands them over.
function proactorImports(context) {
  const done = [];
  const timers = new Map();
  let queued = false;
  const drain = () => {
    if (queued) return;
    queued = true;
    queueMicrotask(() => { queued = false; context.drain(); });
  };
  context.complete = (token, status) => { done.push(token, status); drain(); };
  return {
    ring_drain(pointer, capacity) {
      const part = done.splice(0, 2 * capacity);
      new Int32Array(context.memory.buffer, pointer >>> 0, part.length).set(part);
      if (done.length) drain();
      return part.length / 2;
    },
    poll_wait: () => 1,
    timer_start(token, deadline) {
      timers.set(token, setTimeout(() => { timers.delete(token); context.complete(token, 0); }, Math.max(0, Number(deadline) / 1e6 - performance.now())));
    },
    timer_cancel(token) {
      const timer = timers.get(token);
      clearTimeout(timer);
      return timers.delete(token) ? 1 : 0;
    },
    wake: drain,
    schedule_drain: drain,
  };
}

// A device with every limit a kernel may need; the default ones stop at 128 MiB a buffer.
async function requestDevice(gpu) {
  const adapter = await gpu?.requestAdapter();
  if (!adapter) throw new Error('IREE: WebGPU has no adapter here');
  const { maxStorageBufferBindingSize, maxBufferSize, maxStorageBuffersPerShaderStage } = adapter.limits;
  return adapter.requestDevice({ requiredLimits: { maxStorageBufferBindingSize, maxBufferSize, maxStorageBuffersPerShaderStage } });
}

/** Opens a module compiled for `device`; `threads` picks the threaded build, `options` goes to Emscripten. `run` answers every result. */
export async function openIree({ device = 'cpu', threads = 0, module, gpuDevice = null, glue = null, options = {} }) {
  const context = { inline: true, gpu: globalThis.navigator?.gpu, drain() {} };
  const own = device === 'gpu' && !gpuDevice ? await requestDevice(context.gpu) : null;
  const iree = { proactor: proactorImports(context), webgpu: webgpuImports(context) };
  let changed = () => {};
  const { default: createModule } = await import(glue ?? (threads ? './threads/iree-web.js' : './simd/iree-web.js'));
  const wasm = await createModule({ iree, threads, changed: () => changed(), ...options });
  context.memory = { get buffer() { return wasm.HEAPU8.buffer; } };
  context.drain = () => { wasm._iw_poll(); changed(); };
  // Starts one call of the bridge and waits until its work has ended.
  const work = (name, ...args) => new Promise((resolve, reject) => {
    const look = () => {
      const state = wasm._iw_state();
      if (!state) return;
      changed = () => {};
      if (state > 0) resolve(); else reject(new Error(`IREE: ${wasm.UTF8ToString(wasm._iw_message())}`));
    };
    if (wasm[name](...args)) reject(new Error('IREE: no thread to work on'));
    changed = look;
    look();
  });
  const allocate = (bytes) => {
    const at = wasm._malloc(bytes);
    if (!at) throw new Error(`IREE: no memory for ${bytes} bytes`);
    return at;
  };
  await work('_iw_open', device === 'gpu' ? context.insertWebGPUHandle(gpuDevice ?? own) : 0, threads);
  const data = allocate(module.length + 64);
  const aligned = (data + 63) & ~63;
  wasm.HEAPU8.set(module, aligned);
  await work('_iw_load', aligned, module.length);
  return {
    async run(input, dims) {
      const x = allocate(input.byteLength + 4 * dims.length);
      const shape = x + input.byteLength;
      try {
        new Float32Array(wasm.HEAPU8.buffer, x, input.length).set(input);
        new Uint32Array(wasm.HEAPU8.buffer, shape, dims.length).set(dims);
        await work('_iw_run', x, input.length, shape, dims.length);
        return Array.from({ length: wasm._iw_result_count() }, (_, i) => {
          const type = wasm._iw_result_type(i) >>> 0;
          const Type = TYPES[type] || Uint8Array;
          const bytes = wasm.HEAPU8.slice(wasm._iw_result_data(i), wasm._iw_result_data(i) + wasm._iw_result_bytes(i));
          return { data: new Type(bytes.buffer), type, dims: Array.from({ length: wasm._iw_result_rank(i) }, (_, d) => wasm._iw_result_dim(i, d)) };
        });
      } finally {
        wasm._free(x);
      }
    },
    async close() {
      await work('_iw_close');
      wasm._free(data);
      wasm.PThread?.terminateAllThreads();
      own?.destroy();
    },
  };
}
