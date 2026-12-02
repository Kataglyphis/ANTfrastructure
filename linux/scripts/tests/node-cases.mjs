// node-cases.mjs SUITE ARGS... NAMES: runs the named cases of SUITE's default export, each ending in its own "ok NAME" or "FAIL NAME" line, for the harness's t_node_cases.
import { pathToFileURL } from 'node:url';

const [suite, ...rest] = process.argv.slice(2);
const names = rest.at(-1);
const { default: cases } = await import(pathToFileURL(suite).href);
// One failure does not hide the next.
for (const name of names.split(' ')) {
  try { await cases[name](); process.stdout.write(`ok ${name}\n`); } catch (error) { process.stdout.write(`FAIL ${name}: ${error.stack}\n`); }
}
