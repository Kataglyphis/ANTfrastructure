#!/usr/bin/env bash
# The ORT Web generation loop in node against a fake decoder: the config reading, every refusal, the KV cache fed back, greedy and seeded sampling, stop ids and strings, the GPU-held cache, cancel, the time budget, a guide's token mask, and the loader check's fixture replay and its verdict. See docs/docs-sites.md#generating-text-with-ort-web
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
GENERATOR="${TESTS_DIR}/../../../shared/web/javascript/ort-web-generate.mjs"
TINY="${TESTS_DIR}/../lib/tiny-genai-model.py"
CHECK="${TESTS_DIR}/../ort-web-loader-check.js"
VERDICT="${TESTS_DIR}/../lib/ort-web-fixture-verdict.js"
t_private_tmpdir
w="$(t_mktemp -d)"

t_skip_unless "node" node --version
t_case "the tiny model the loop runs on is written"
t_assert_eq 0 "$(t_rc python3 -I "${TINY}" --out "${w}/tiny")"

cat > "${w}/generate.test.mjs" <<'EOF'
import assert from 'node:assert/strict';
import { readFileSync, unlinkSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { pathToFileURL } from 'node:url';
const [genPath, checkPath, verdictPath, enumChat, tiny, names] = process.argv.slice(2);
const G = await import(pathToFileURL(genPath).href);
const config = JSON.parse(readFileSync(`${tiny}/genai_config.json`, 'utf8'));
const fixture = JSON.parse(readFileSync(`${tiny}/fixture.json`, 'utf8'));
const spec = G.decoderSpec(config);

// Only what the loop calls of ORT: a tensor that keeps its type, data and dims.
const Tensor = function Tensor(type, data, dims) { this.type = type; this.data = data; this.dims = dims; };
const ort = { Tensor };
// The tiny model's rule in JS: each token's logits peak at its successor, and the cache grows by one row per token.
// spread: logits fall off with the distance from the successor, so sampling has more than one candidate.
function session({ vocab = 257, eos = 256, withPositions = false, spread = false, gpu = null, rule = (t) => Math.min(t + 1, eos) } = {}) {
  const feeds = [];
  return { feeds, inputNames: ['input_ids', 'attention_mask', ...(withPositions ? ['position_ids'] : []), 'past_key_values.0.key', 'past_key_values.0.value'],
    async run(f) {
      feeds.push(f);
      const ids = Array.from(f.input_ids.data, Number);
      const logits = new Float32Array(ids.length * vocab);
      ids.forEach((t, row) => { if (spread) for (let j = 0; j < vocab; j++) logits[row * vocab + j] = -Math.abs(j - rule(t)); else logits[row * vocab + rule(t)] = 10; });
      const grow = (past) => Object.assign(new Tensor('float32', new Float32Array(past.data.length + ids.length * 4), [1, 1, past.dims[2] + ids.length, 4]),
        gpu ? { location: 'gpu-buffer', dispose() { gpu.push(this.dims[2]); } } : {});
      return { logits: new Tensor('float32', logits, [1, ids.length, vocab]), 'present.0.key': grow(f['past_key_values.0.key']), 'present.0.value': grow(f['past_key_values.0.value']) };
    } };
}
const refuses = async (code, options, ids = fixture.prompt_ids, extra = {}) => {
  const s = session();
  await assert.rejects(G.generate({ ort, session: s, spec, promptIds: ids, options, ...extra }), (e) => e.code === code, `${JSON.stringify(options)} is ${code}`);
  assert.equal(s.feeds.length, 0, 'a refusal runs nothing');
};

const cases = {
  async spec() {
    assert.deepEqual([spec.layers, spec.kvHeads, spec.headSize, spec.context, spec.eos], [1, 1, 4, 512, [256]]);
    assert.deepEqual([spec.pastKeys, spec.presentValues, spec.logits], [['past_key_values.0.key'], ['present.0.value'], 'logits']);
    const many = G.decoderSpec({ model: { ...config.model, eos_token_id: [2, 7], decoder: { ...config.model.decoder, num_hidden_layers: 3, num_key_value_heads: 2 } } });
    assert.deepEqual([many.pastKeys[2], many.presentKeys[1], many.eos, many.kvHeads], ['past_key_values.2.key', 'present.1.key', [2, 7], 2]);
    assert.throws(() => G.decoderSpec({ model: { ...config.model, eos_token_id: null } }), (e) => e.code === 'invalid_model');
    assert.throws(() => G.decoderSpec({ model: { ...config.model, context_length: 0 } }), (e) => e.code === 'invalid_model');
  },
  async greedy() {
    const s = session();
    const streamed = [];
    const r = await G.generate({ ort, session: s, spec, promptIds: fixture.prompt_ids, options: { max_new_tokens: 4 }, onToken: (t) => streamed.push(t) });
    assert.deepEqual([r.ids, r.finish_reason, r.prompt_tokens, r.completion_tokens], [fixture.continuation_ids, 'length', 3, 4]);
    assert.deepEqual(streamed, fixture.continuation_ids, 'each token streams as it comes');
    assert.deepEqual(s.feeds.map((f) => Array.from(f.input_ids.data, Number)), [[97, 98, 99], [100], [101], [102]], 'the prompt once, then one token per run');
    assert.deepEqual(s.feeds.map((f) => f['past_key_values.0.key'].dims[2]), [0, 3, 4, 5], 'each run gets the cache the last one returned');
    assert.deepEqual(s.feeds.map((f) => f.attention_mask.dims[1]), [3, 4, 5, 6], 'the mask covers the past and the new tokens');
    assert.equal(s.feeds[0].input_ids.type, 'int64');
    assert.equal(s.feeds[0].position_ids, undefined, 'no position_ids where the decoder has none');
  },
  async positions() {
    const s = session({ withPositions: true });
    await G.generate({ ort, session: s, spec, promptIds: [97, 98, 99], options: { max_new_tokens: 2 } });
    assert.deepEqual(s.feeds.map((f) => Array.from(f.position_ids.data, Number)), [[0, 1, 2], [3]]);
  },
  async eos() {
    const s = session();
    const r = await G.generate({ ort, session: s, spec, promptIds: [0xfe], options: { max_new_tokens: 10 } });
    assert.deepEqual([r.ids, r.finish_reason], [[255, 256], 'stop'], 'the end token is kept and ends the answer');
  },
  async tie() {
    const s = session({ rule: () => 5 });
    const tied = { ...s, async run(f) { const out = await s.run(f); out.logits.data.fill(1); return out; } };
    const r = await G.generate({ ort, session: tied, spec, promptIds: [1], options: { max_new_tokens: 1 } });
    assert.deepEqual(r.ids, [0], 'a tie keeps the lowest id');
  },
  async cancel() {
    const control = new AbortController();
    const r = await G.generate({ ort, session: session(), spec, promptIds: [97], options: { max_new_tokens: 5 }, signal: control.signal, onToken: () => control.abort() });
    assert.deepEqual([r.ids, r.finish_reason], [[98], 'cancelled']);
  },
  async deadline() {
    // A clock that moves 10 ms a read; the third token's check reads 80 ms since the start.
    let t = 0;
    const now = () => (t += 10);
    const r = await G.generate({ ort, session: session(), spec, promptIds: [97], options: { max_new_tokens: 20, max_millis: 60 }, now });
    assert.deepEqual([r.ids, r.finish_reason], [[98, 99], 'length'], 'the time budget ends the answer as length');
    const free = await G.generate({ ort, session: session(), spec, promptIds: [97], options: { max_new_tokens: 3 }, now });
    assert.equal(free.ids.length, 3, 'no max_millis, no time limit');
    await refuses('invalid_options', { max_new_tokens: 1, max_millis: -1 });
    await refuses('invalid_options', { max_new_tokens: 1, max_millis: NaN });
  },
  async refusals() {
    await refuses('invalid_options', { max_new_tokens: 0 });
    await refuses('invalid_options', { max_new_tokens: 1.5 });
    await refuses('invalid_options', { max_new_tokens: 1 }, []);
    await refuses('invalid_options', { max_new_tokens: 1, temperature: NaN });
    await refuses('invalid_options', { max_new_tokens: 1, temperature: -1 });
    await refuses('invalid_options', { max_new_tokens: 1, json_schema: '[]' });
    await refuses('invalid_options', { max_new_tokens: 1, json_schema: '7' });
    await refuses('invalid_options', { max_new_tokens: 1, json_schema: '{' });
    await refuses('invalid_options', { max_new_tokens: 1, stop: ['\u0000'] });
    await refuses('json_schema_unsupported', { max_new_tokens: 1, json_schema: '{"enum":[7]}' });
    await refuses('invalid_options', { max_new_tokens: 1, temperature: Infinity });
    for (const top_p of [0, -0.1, 1.5, NaN]) await refuses('invalid_options', { max_new_tokens: 1, temperature: 1, top_p });
    for (const top_k of [-1, 2.5]) await refuses('invalid_options', { max_new_tokens: 1, temperature: 1, top_k });
    for (const seed of [-1, 2 ** 31, 0.5]) await refuses('invalid_options', { max_new_tokens: 1, temperature: 1, seed });
    await refuses('invalid_options', { max_new_tokens: 1, stop_token_ids: [-1] });
    await refuses('stop_unsupported', { max_new_tokens: 1, stop: ['.'] });
    await refuses('context_length_exceeded', { max_new_tokens: 510 });
    const r = await G.generate({ ort, session: session(), spec, promptIds: [97, 98, 99], options: { max_new_tokens: 509, temperature: 0 } });
    assert.equal(r.finish_reason, 'stop', 'the prompt and the budget exactly at the context run');
  },
  async sampling() {
    const run = (options, extra = {}) => G.generate({ ort, session: session({ spread: true }), spec, promptIds: [97], options: { max_new_tokens: 12, ...options }, ...extra });
    const a = await run({ temperature: 1, top_k: 0, seed: 7 });
    const b = await run({ temperature: 1, top_k: 0, seed: 7 });
    assert.deepEqual(a.ids, b.ids, 'one seed, the same ids');
    const seen = new Set();
    for (const seed of [1, 2, 3, 4]) seen.add(JSON.stringify((await run({ temperature: 1, top_k: 0, seed })).ids));
    assert.ok(seen.size > 1, 'other seeds give other answers');
    const greedy = (await run({})).ids;
    assert.notDeepEqual(a.ids, greedy, 'temperature 1 samples');
    assert.deepEqual((await run({ temperature: 1, top_k: 1, seed: 3 })).ids, greedy, 'top_k 1 is greedy');
    assert.deepEqual((await run({ temperature: 1, top_p: 0.01, top_k: 0, seed: 3 })).ids, greedy, 'a tiny nucleus is greedy');
    assert.deepEqual((await run({ temperature: 0, top_k: 0, seed: 3 })).ids, greedy, 'temperature 0 ignores top_k and the seed');
    // Each logit falls by 1 a step away, so at temperature 1 the successor has about 46% of the mass and its two neighbours 17% each.
    const row = Float32Array.from({ length: 9 }, (_, j) => -Math.abs(j - 4));
    const counts = new Array(9).fill(0);
    const draw = G.seededRandom(11);
    for (let i = 0; i < 4000; i++) counts[G.sampleToken(row, { temperature: 1, top_p: 1, top_k: 0 }, draw)] += 1;
    assert.ok(Math.abs(counts[4] / 4000 - 0.46) < 0.03 && Math.abs(counts[3] / 4000 - 0.17) < 0.03, JSON.stringify(counts));
    const nucleus = new Set();
    for (let i = 0; i < 500; i++) nucleus.add(G.sampleToken(row, { temperature: 1, top_p: 0.75, top_k: 0 }, draw));
    assert.deepEqual([...nucleus].sort(), [3, 4, 5], 'top_p 0.75 keeps the successor and its two neighbours');
    const topk = new Set();
    for (let i = 0; i < 500; i++) topk.add(G.sampleToken(row, { temperature: 1, top_p: 1, top_k: 2 }, draw));
    assert.deepEqual([...topk].sort(), [3, 4], 'top_k 2 keeps the two highest, the lower id first on a tie');
    const hot = new Set();
    for (let i = 0; i < 500; i++) hot.add(G.sampleToken(row, { temperature: 0.05, top_p: 1, top_k: 0 }, draw));
    assert.deepEqual([...hot], [4], 'a low temperature sharpens to the top logit');
    assert.deepEqual(Array.from({ length: 3 }, G.seededRandom(1)), Array.from({ length: 3 }, G.seededRandom(1)));
  },
  async stops() {
    const ids = await G.generate({ ort, session: session(), spec, promptIds: [97], options: { max_new_tokens: 10, stop_token_ids: [100] } });
    assert.deepEqual([ids.ids, ids.finish_reason], [[98, 99, 100], 'stop'], 'a stop id is kept and ends the answer, as the end token does');
    const decode = (list) => String.fromCharCode(...list);
    const text = await G.generate({ ort, session: session(), spec, promptIds: [97], options: { max_new_tokens: 10, stop: ['de', 'zz'] }, decode });
    assert.deepEqual([text.ids, text.text, text.finish_reason], [[98, 99, 100, 101], 'bc', 'stop'], 'the text ends before the earliest stop string');
    const none = await G.generate({ ort, session: session(), spec, promptIds: [97], options: { max_new_tokens: 3, stop: ['zz'] }, decode });
    assert.deepEqual([none.text, none.finish_reason], ['bcd', 'length']);
    assert.equal((await G.generate({ ort, session: session(), spec, promptIds: [97], options: { max_new_tokens: 2 } })).text, null, 'no decode, no text');
  },
  async gpu() {
    assert.deepEqual(G.sessionOptions(spec, 'wasm'), {}, 'the CPU build keeps its outputs where ORT puts them');
    assert.deepEqual(G.sessionOptions(spec, 'webgpu'), { preferredOutputLocation: { 'present.0.key': 'gpu-buffer', 'present.0.value': 'gpu-buffer' } });
    const freed = [];
    const s = session({ gpu: freed });
    const r = await G.generate({ ort, session: s, spec, promptIds: [97, 98, 99], options: { max_new_tokens: 3 } });
    assert.deepEqual(r.ids, [100, 101, 102]);
    assert.deepEqual(freed, [3, 3, 4, 4, 5, 5], 'each GPU-held past is freed once its successor exists, the last one at the end');
    assert.ok(r.run_ms >= 0, 'the time in session.run is reported');
  },
  async guided() {
    const EOS = 256;
    const seen = { commits: [], frees: 0 };
    const { enumGuide } = await import(pathToFileURL(enumChat).href);
    const guide = (schema) => enumGuide(schema, seen);
    const options = { max_new_tokens: 8, json_schema: '{"enum":[7]}' };
    const r = await G.generate({ ort, session: session(), spec, promptIds: fixture.prompt_ids, options, guide });
    assert.deepEqual([r.ids, r.finish_reason], [[55, EOS], 'stop'], 'the mask holds the answer to the schema, against the successor rule');
    assert.deepEqual(seen, { commits: [55, EOS], frees: 1 }, 'each drawn id is committed, and the constraint freed once');
    const odd = () => ({ mask: () => Uint32Array.from({ length: 9 }, () => 0xaaaaaaaa), commit() {} });
    const sampled = await G.generate({ ort, session: session({ spread: true }), spec, promptIds: [97], options: { max_new_tokens: 6, temperature: 1, top_k: 0, seed: 5, json_schema: '{}' }, guide: odd });
    assert.ok(sampled.ids.every((id) => id % 2 === 1), `sampling draws only what the mask allows: ${sampled.ids}`);
    const none = () => ({ mask: () => new Uint32Array(9), commit() {}, free() { seen.frees += 1; } });
    await assert.rejects(G.generate({ ort, session: session(), spec, promptIds: [97], options, guide: none }), (e) => e.code === 'generation_failed', 'a mask that allows nothing fails');
    assert.equal(seen.frees, 2, 'a failed run frees its constraint too');
    await refuses('generation_failed', options, [97], { guide: () => { throw new Error('bad ref'); } });
    await refuses('invalid_options', { max_new_tokens: 1, json_schema: '[]' }, [97], { guide });
    const plain = await G.generate({ ort, session: session(), spec, promptIds: [97], options: { max_new_tokens: 2 }, guide: () => assert.fail('no schema, no guide call') });
    assert.deepEqual(plain.ids, [98, 99]);
    assert.deepEqual(Array.from(G.maskRow(Float32Array.of(1, 2, 3), Uint32Array.of(0b101))), [1, -Infinity, 3]);
  },
  async verdict() {
    const { verdict } = createRequire(import.meta.url)(verdictPath);
    const provenance = { verified: true, session: { on_provider: 5, nodes: 5 } };
    const answers = Object.fromEntries(fixture.cases.map((c) => [c.name, c.expect.error ? { error: c.expect.error } : { ids: c.expect.ids, text: c.expect.text, finish_reason: c.expect.finish }]));
    const report = (chat, extra = {}) => ({ chat, provenance, generation: [...fixture.cases, ...fixture.tool_cases].map((c) => ({ name: c.name, ...answers[c.name], ...extra[c.name] })) });
    const schema = 'a schema whose one answer the model never predicts';
    const refused = Object.fromEntries([schema, 'a schema object the grammar compiler refuses'].map((n) => [n, { error: 'json_schema_unsupported' }]));
    assert.match(verdict(report('', refused), fixture), /^12 cases agree, 5 of 5/, 'without a chat module a schema object is refused');
    assert.match(verdict(report('', {}), fixture), /^a schema whose.*want \{"error":"json_schema_unsupported"\}/);
    const tools = Object.fromEntries(fixture.tool_cases.map((c) => [c.name, c.expect.error ? { error: c.expect.error }
      : { text: c.expect.text, finish_reason: c.expect.finish, tool_calls: c.expect.tool_calls.map((t, i) => ({ id: `call_${i + 1}`, name: t.name, arguments: JSON.stringify(t.arguments, null, 1) })) }]));
    assert.match(verdict(report('chat.mjs', tools), fixture), /^16 cases agree, 5 of 5/, 'with one, the schema decodes and the tool cases count, arguments as JSON values');
    const named = 'the named function';
    assert.match(verdict(report('chat.mjs', { ...tools, [named]: { ...tools[named], tool_calls: [] } }), fixture), /^the named function: .*"tool_calls":\[\]/, 'a dropped call fails');
    assert.match(verdict(report('chat.mjs', { ...tools, [named]: { skipped: 'x' } }), fixture), /^15 cases agree, 1 skipped/);
  },
  async replay() {
    const { replayFixture, externalData } = createRequire(import.meta.url)(checkPath);
    assert.equal(externalData(tiny), '', 'the tiny graph holds its weights');
    writeFileSync(`${tiny}/model.onnx.data`, '');
    assert.equal(externalData(tiny), 'model.onnx.data', 'a GenAI export\'s weights file beside the graph is named');
    unlinkSync(`${tiny}/model.onnx.data`);
    // The page's fetch, answered from the model directory on disk.
    globalThis.fetch = async (url) => { const body = readFileSync(`${tiny}/${url.slice('genai/'.length)}`); return { json: async () => JSON.parse(body), arrayBuffer: async () => body.buffer }; };
    const loader = { createSession: async () => ({ ...session(), release: async () => {} }) };
    const replies = await replayFixture(loader, { ort, provenance: { provider: 'wasm' } }, { generate: 'genai/', generator: pathToFileURL(genPath).href });
    const by = Object.fromEntries(replies.map((r) => [r.name, r]));
    assert.equal(replies.length, fixture.cases.length, 'every fixture case answers');
    const greedy = by['greedy to the budget'];
    assert.deepEqual([greedy.ids, greedy.finish_reason, greedy.prompt_tokens], [fixture.continuation_ids, 'length', 3], 'the fixture prompt\'s own ids go in');
    assert.equal(by['a NaN temperature'].error, 'invalid_options', 'the fixture\'s "NaN" becomes a NaN');
    assert.equal(by['a schema whose one answer the model never predicts'].error, 'json_schema_unsupported');
    for (const name of ['no messages', 'a role outside the four', 'a NUL byte in a message']) assert.match(by[name].skipped, /tokenizer/, name);
    assert.equal(replies.filter((r) => r.skipped).length, 3, 'only cases with other messages are skipped');
    const chat = `data:text/javascript,${encodeURIComponent('export async function load() { return { async generate({ messages, tools }) { return { via: "chat", tools: Boolean(tools), n: messages.length }; } }; }')}`;
    const viaChat = await replayFixture(loader, { ort, provenance: { provider: 'wasm' } }, { generate: 'genai/', generator: pathToFileURL(genPath).href, chat });
    assert.equal(viaChat.length, fixture.cases.length + fixture.tool_cases.length, 'a chat module replays the tool cases too');
    assert.ok(viaChat.every((r) => r.via === 'chat'), 'every case goes through the chat layer, none skipped');
    assert.equal(viaChat.filter((r) => r.tools).length, fixture.tool_cases.length, 'each tool case brings its tools');
  },
};
// Every case runs in one node, so one failure does not hide the next.
for (const name of names.split(' ')) {
  try { await cases[name](); process.stdout.write(`ok ${name}\n`); } catch (error) { process.stdout.write(`FAIL ${name}: ${error.stack}\n`); }
}
EOF

names="spec greedy positions eos tie cancel deadline refusals sampling stops gpu guided verdict replay"
out="$(node "${w}/generate.test.mjs" "${GENERATOR}" "${CHECK}" "${VERDICT}" "${TESTS_DIR}/ort-web-enum-chat.mjs" "${w}/tiny" "${names}" 2>&1)"
for name in ${names}; do
  t_case "the greedy loop in node: ${name}"
  t_assert_contains "${out}" "ok ${name}"
done

t_summary
