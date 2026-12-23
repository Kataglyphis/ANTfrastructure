#!/usr/bin/env bash
# The endpoint generate in node against a fake fetch: the contract's requests, whole answers and streams replayed, the body, every refusal, the HTTP and network errors, cancel, the time budget, the timeout and the gen backend agentRun calls. See docs/docs-sites.md#generating-text-over-an-endpoint
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
ENDPOINT_GEN="${TESTS_DIR}/../../../shared/web/javascript/endpoint-generate.mjs"
CONTRACTS="${TESTS_DIR}/../../../shared/contracts"
t_private_tmpdir
w="$(t_mktemp -d)"

t_skip_unless "node" node --version

cat > "${w}/endpoint.test.mjs" <<'EOF'
import { pathToFileURL } from 'node:url';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
const [modulePath, contracts] = process.argv.slice(3);
const E = await import(pathToFileURL(modulePath).href);
const load = (name) => JSON.parse(readFileSync(`${contracts}/${name}`, 'utf8'));
const tools = load('openai-tool-calls.json');
const lines = load('openai-stream-lines.json').cases;
const answers = load('openai-chat-answers.json').cases;
// A short request timeout, so a mutant that loses the line it waits for fails in seconds, not minutes.
const endpoint = { url: 'http://llm.test/', model: 'qwen3', timeoutMillis: 3000 };
const ask = [{ role: 'user', content: 'Show me README.md.' }];
const pick = (got, keys) => Object.fromEntries(keys.map((k) => [k, got[k]]));
const read = 'text thinking finish usage'.split(' ');
// An error case passes only when the refusal's code is, or its message holds, the case's words.
const replay = (cases, run, keys) => {
  for (const c of cases) {
    if (c.expect.error) assert.throws(() => run(c), (e) => e.code === c.expect.error || e.message.includes(c.expect.error), c.name);
    else assert.deepEqual(pick(run(c), keys ?? Object.keys(c.expect)), c.expect, c.name);
  }
};
const readLines = (ls) => { const r = new E.StreamReader(); for (const l of ls) r.push(l); return r.result(); };

// A server: the lines go out in uneven slices, CRLF ended, so a reader that splits per chunk breaks; `stall` keeps it open.
function fake({ body = null, lines: ls = null, status = 200, stall = false, refuse = null } = {}) {
  const calls = [];
  const fetch = async (url, init) => {
    calls.push({ url, init, body: JSON.parse(init.body) });
    if (refuse) throw refuse;
    if (init.signal.aborted) throw new DOMException('aborted', 'AbortError');
    const text = body ?? ls.map((l) => `${l}\r\n`).join('');
    const bytes = new TextEncoder().encode(text);
    const stream = new ReadableStream({
      start(controller) {
        init.signal.addEventListener('abort', () => controller.error(new DOMException('aborted', 'AbortError')));
        for (let i = 0; i < bytes.length; i += 7) controller.enqueue(bytes.slice(i, i + 7));
        if (!stall) controller.close();
      },
    });
    return new Response(stream, { status });
  };
  return { fetch, calls };
}
const run = (server, extra = {}) => E.generate({ endpoint, messages: ask, options: { max_new_tokens: 8 }, fetch: server.fetch, ...extra });
const rejects = async (code, promise, why) => assert.rejects(promise, (error) => error.code === code, why);

export default {
  async requests() {
    replay(tools.requests, (c) => ({ body: E.chatRequest(c) }));
  },
  async answers() {
    replay(tools.answers, (c) => E.readAnswer(c.body));
    replay(answers, (c) => E.readAnswer(c.body), read);
  },
  async chunks() {
    replay(tools.stream, (c) => readLines(c.lines));
    replay(lines, (c) => readLines(c.lines), [...read, 'done']);
  },
  async streamed() {
    for (const c of tools.stream) {
      const pieces = [];
      const server = fake({ lines: c.lines });
      const answer = run(server, { tools: tools.requests[0].tools, onText: (t) => pieces.push(t) });
      if (c.expect.error) { await rejects('generation_failed', answer, c.name); continue; }
      // A stream that never said how it ended is no answer, as natively.
      if (c.expect.finish === null) { await rejects('generation_failed', answer, c.name); continue; }
      const got = await answer;
      assert.deepEqual({ text: got.text, calls: got.tool_calls, finish: got.finish_reason, raw: got.raw_finish_reason },
        { text: c.expect.text, calls: c.expect.tool_calls, finish: 'tool_calls', raw: 'tool_calls' }, c.name);
      assert.equal(pieces.join(''), c.expect.text, `${c.name}: the text streams`);
      assert.equal(server.calls[0].body.stream, true);
    }
    const thought = [];
    const usage = await run(fake({ lines: lines[0].lines }));
    const said = { text: 'Paris', finish_reason: 'stop', prompt_tokens: 7, completion_tokens: 2, answered_by: 'endpoint', model: 'qwen3' };
    assert.deepEqual(pick(usage, Object.keys(said)), said);
    const thinking = await run(fake({ lines: lines.find((c) => c.name.startsWith('reasoning')).lines }), { onThinking: (t) => thought.push(t) });
    assert.deepEqual({ text: thinking.text, kept: thinking.thinking, given: thought.join(''), pieces: thinking.completion_tokens },
      { text: 'answer', kept: 'think more', given: 'think more', pieces: 3 }, 'thinking stays apart, each piece counts without usage');
    const filtered = await run(fake({ lines: lines.find((c) => c.name.startsWith('a finish reason beyond')).lines }));
    assert.deepEqual([filtered.finish_reason, filtered.raw_finish_reason], ['stop', 'content_filter']);
    const cutShort = await run(fake({ lines: lines.find((c) => c.name === 'finish reason length').lines }));
    assert.equal(cutShort.finish_reason, 'length');
    await rejects('generation_failed', run(fake({ lines: ['data: {"error":{"message":"model gone"}}'] })), 'an error chunk');
    await rejects('stream_line_too_long', run(fake({ body: `data: ${'x'.repeat(E.STREAM_LINE_LIMIT + 1)}` })), 'an endless line');
  },
  async whole() {
    for (const c of [...tools.answers, ...answers]) {
      const answer = run(fake({ body: c.body }), { stream: false });
      if (c.expect.error) { await assert.rejects(answer, (e) => e.code === 'generation_failed' && e.message.includes(c.expect.error), c.name); continue; }
      const got = await answer;
      assert.deepEqual([got.text, got.thinking, got.raw_finish_reason, got.tool_calls], [c.expect.text, c.expect.thinking, c.expect.finish, c.expect.tool_calls ?? []], c.name);
      if (c.expect.usage) assert.deepEqual([got.prompt_tokens, got.completion_tokens], c.expect.usage, c.name);
    }
    const server = fake({ body: answers[0].body });
    await run(server, { stream: false });
    assert.equal(server.calls[0].body.stream, false);
    assert.equal(server.calls[0].body.stream_options, undefined, 'a whole answer asks for no stream options');
  },
  async body() {
    const server = fake({ lines: lines[0].lines });
    await E.generate({ endpoint: { ...endpoint, apiKey: 'k', headers: { 'X-Lane': 'a' }, requestExtra: { num_ctx: 4096, max_tokens: 1, chat_template_kwargs: { enable_thinking: false } } },
      messages: ask, tools: tools.requests[0].tools, options: { max_new_tokens: 8, seed: 3, stop: ['\n'], json_schema: '{"type":"object"}' }, fetch: server.fetch });
    const { url, init, body } = server.calls[0];
    assert.equal(url, 'http://llm.test/v1/chat/completions');
    assert.equal(init.method, 'POST');
    assert.deepEqual(init.headers, { 'Content-Type': 'application/json', 'X-Lane': 'a', Authorization: 'Bearer k' });
    const sent = { model: 'qwen3', max_tokens: 8, temperature: 0, num_ctx: 4096, seed: 3, stop: ['\n'], tool_choice: 'auto', stream_options: { include_usage: true },
      chat_template_kwargs: { enable_thinking: false } };
    assert.deepEqual(pick(body, Object.keys(sent)), sent, "the caller's max_tokens wins over requestExtra's");
    assert.deepEqual(body.tools, tools.requests[0].expect.body.tools, 'the acts flag stays home');
    assert.deepEqual(body.response_format, { type: 'json_schema', json_schema: { name: 'response', schema: { type: 'object' }, strict: true } });
    const knobs = (moved) => E.chatBody({ model: 'm', messages: ask, options: { max_new_tokens: 1, ...moved } });
    assert.deepEqual(pick(knobs({ top_k: 40, top_p: 0.9 }), ['top_k', 'top_p']), { top_k: undefined, top_p: undefined }, 'greedy sends no sampling knobs');
    assert.deepEqual(pick(knobs({ temperature: 0.7 }), ['top_k', 'top_p']), { top_k: undefined, top_p: undefined }, 'unmoved knobs are the server\'s');
    assert.deepEqual(pick(knobs({ temperature: 0.7, top_k: 40, top_p: 0.9 }), ['top_k', 'top_p']), { top_k: 40, top_p: 0.9 });
    assert.equal('tools' in knobs({}), false, 'no tools sends no tool keys');
  },
  async refusals() {
    const server = fake({ lines: lines[0].lines });
    const refused = (change) => rejects('invalid_options', run(server, change), JSON.stringify(change));
    // ort-web-generate.mjs's own suite proves each option check; one shows they run here.
    await refused({ options: { max_new_tokens: 0 } });
    await refused({ endpoint: { ...endpoint, model: '' } });
    await refused({ endpoint: { ...endpoint, url: 'llm.test' } });
    await refused({ messages: undefined, promptIds: [1, 2] });
    await refused({ messages: [] });
    assert.equal(server.calls.length, 0, 'a refusal sends nothing');
  },
  async errors() {
    const down = await run(fake({ body: '<html>503 overloaded</html>', status: 503 })).catch((e) => e);
    assert.deepEqual({ code: down.code, status: down.status, body: down.message.includes('503 overloaded') }, { code: 'endpoint_status', status: 503, body: true });
    await rejects('endpoint_unreachable', run(fake({ refuse: new TypeError('Failed to fetch') })), 'no server');
    // A refused answer must not leave the server generating it: the request is aborted.
    for (const sent of [{ lines: [lines[0].lines[0], 'data: {"error":{"message":"model gone"}}'] }, { body: `data: ${'x'.repeat(E.STREAM_LINE_LIMIT + 1)}` }]) {
      const server = fake({ ...sent, stall: true });
      await assert.rejects(run(server));
      assert.equal(server.calls[0].init.signal.aborted, true, 'a refused stream is aborted');
    }
  },
  async cancel() {
    const stop = new AbortController();
    const got = await run(fake({ lines: lines[0].lines.slice(0, 1), stall: true }), { signal: stop.signal, onText: () => stop.abort() });
    assert.deepEqual([got.text, got.finish_reason], ['Pa', 'cancelled']);
    const early = new AbortController();
    early.abort();
    const server = fake({ lines: lines[0].lines });
    assert.equal((await run(server, { signal: early.signal })).finish_reason, 'cancelled', 'cancelled before it began');
  },
  async deadline() {
    const got = await run(fake({ lines: lines[0].lines.slice(0, 1), stall: true }), { options: { max_new_tokens: 8, max_millis: 30 } });
    assert.deepEqual([got.text, got.finish_reason], ['Pa', 'length'], 'the time budget ends it as length');
    const called = await run(fake({ lines: tools.stream[0].lines.slice(0, 4), stall: true }), { options: { max_new_tokens: 8, max_millis: 30 } });
    assert.equal(called.finish_reason, 'tool_calls', 'a reason the server gave stands');
    await rejects('endpoint_timed_out', E.generate({ endpoint: { ...endpoint, timeoutMillis: 30 }, messages: ask, options: { max_new_tokens: 8 }, fetch: fake({ lines: [], stall: true }).fetch }));
  },
  async backend() {
    const server = fake({ lines: tools.stream[0].lines });
    const gen = E.endpointGen(endpoint, { fetch: server.fetch });
    const pieces = [];
    // agentRun's own keys ride along; the endpoint reads only what its server needs.
    const got = await gen.generate({ ort: {}, session: {}, spec: {}, guide: () => null, onToken: () => assert.fail('no token ids'), messages: ask, tools: tools.requests[0].tools,
      options: { max_new_tokens: 8 }, signal: new AbortController().signal, onText: (t) => pieces.push(t) });
    assert.deepEqual({ kind: gen.kind, model: gen.model, calls: got.tool_calls, finish: got.finish_reason, ids: got.ids },
      { kind: 'endpoint', model: 'qwen3', calls: tools.stream[0].expect.tool_calls, finish: 'tool_calls', ids: [] });
    await rejects('invalid_options', gen.generate({ options: { max_new_tokens: 8 }, promptIds: [1] }), 'prompt ids alone');
  },
};
EOF

names="requests answers chunks streamed whole body refusals errors cancel deadline backend"
t_node_cases "the endpoint generate in node" "${names}" "${w}/endpoint.test.mjs" "${ENDPOINT_GEN}" "${CONTRACTS}"

t_summary
