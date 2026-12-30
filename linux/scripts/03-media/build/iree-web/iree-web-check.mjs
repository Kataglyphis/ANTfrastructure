// iree-web-check.mjs <iree-web folder> <simd|threads>: the build loads in node, opens the CPU and refuses bytes that are no module. See docs/web-ai-runtimes.md § IREE
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const [folder, build] = process.argv.slice(2);
const { openIree } = await import(pathToFileURL(path.resolve(folder, 'iree-web.mjs')).href);
// Node does not count a promise that only a worker can settle as work left to do.
const awake = setInterval(() => {}, 1000);
const threads = build === 'threads' ? 2 : 0;
const refusal = await openIree({ device: 'cpu', threads, module: new Uint8Array(64) }).then(() => 'none', (error) => error.message);
clearInterval(awake);
if (!/INVALID_ARGUMENT|flatbuffer/.test(refusal)) throw new Error(`${build}: 64 zero bytes as a module gave: ${refusal}`);
console.log(`iree-web-check: ${build} opens the CPU`);
process.exit(0);
