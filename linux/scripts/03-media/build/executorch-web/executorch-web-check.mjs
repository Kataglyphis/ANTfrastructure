// executorch-web-check.mjs <build folder>: the build loads in node and its CPU kernels compute the probe model. See docs/web-ai-runtimes.md § ExecuTorch
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const folder = path.resolve(process.argv[2]);
const probe = JSON.parse(readFileSync(new URL('probe.json', import.meta.url), 'utf8'));
// Node does not count a promise that only a worker can settle as work left to do.
const awake = setInterval(() => {}, 1000);
const { default: load } = await import(pathToFileURL(path.join(folder, 'executorch-web.js')).href);
const runtime = await load({ threads: 2 });
const model = runtime.Module.load(Uint8Array.from(Buffer.from(probe.cpu, 'base64')));
const x = Float32Array.from({ length: 48 }, (_, i) => i);
const outputs = await model.forward(runtime.Tensor.fromArray([1, 3, 4, 4], x));
clearInterval(awake);
const got = Array.from(outputs[0].data);
if (got.length !== 16 || got.some((v, i) => Math.abs(v - (x[i] + 2 * x[16 + i] + 3 * x[32 + i])) > 1e-3)) throw new Error(`the probe model answered ${got.slice(0, 4)}`);
if (runtime.PThread && runtime.PThread.runningWorkers.length !== 1) throw new Error(`${runtime.PThread.runningWorkers.length} threads help the first, not 1`);
console.log(`executorch-web-check: ${path.basename(folder)} computes`);
process.exit(0);
