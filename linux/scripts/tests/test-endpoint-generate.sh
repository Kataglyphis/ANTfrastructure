#!/usr/bin/env bash
# The endpoint generate in node against a fake fetch: the contract's requests, whole answers and streams replayed, a server that does not stream, the body, the limits, the figures, every refusal, the HTTP and network errors, silence, cancel, the time budget and the gen backend agentRun calls. See docs/docs-sites.md#generating-text-over-an-endpoint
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
import { mock } from 'node:test';
import assert from 'node:assert/strict';
const [modulePath, contracts] = process.argv.slice(3);
const E = await import(pathToFileURL(modulePath).href);
const load = (name) => JSON.parse(readFileSync(`${contracts}/${name}`, 'utf8'));
const tools = load('openai-tool-calls.json');
const lines = load('openai-stream-lines.json').cases;
const answers = load('openai-chat-answers.json').cases;
// A short wait for the server, so a mutant that loses the line it waits for fails in seconds, not minutes.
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

// A server: the lines go out in uneven slices, CRLF ended, so a reader that splits per chunk breaks; `stall` keeps it open, `mute` holds its answer back.
function fake({ body = null, lines: ls = [], status = 200, slice = 7, stall = false, mute = false, refuse = null } = {}) {
  const server = { calls: [] };
  server.fetch = (url, init) => new Promise((resolve, reject) => {
    server.calls.push({ url, init, body: JSON.parse(init.body) });
    let feed;
    const stream = new ReadableStream({ start(controller) { feed = controller; } });
    const gone = () => { const why = new DOMException('aborted', 'AbortError'); reject(why); feed.error(why); };
    if (refuse) { reject(refuse); return; }
    if (init.signal.aborted) { gone(); return; }
    init.signal.addEventListener('abort', gone);
    const send = (text) => { const bytes = new TextEncoder().encode(text); for (let i = 0; i < bytes.length; i += slice) feed.enqueue(bytes.slice(i, i + slice)); };
    const answer = () => resolve(new Response(stream, { status }));
    Object.assign(server, { send, answer, end: () => feed.close(), fail: (why) => feed.error(why) });
    send(body ?? ls.map((l) => `${l}\r\n`).join(''));
    if (!stall) feed.close();
    if (!mute) answer();
  });
  server.aborted = () => server.calls[0].init.signal.aborted;
  return server;
}
const run = (server, extra = {}) => E.generate({ endpoint, messages: ask, options: { max_new_tokens: 8 }, fetch: server.fetch, ...extra });
const rejects = async (code, promise, why) => assert.rejects(promise, (error) => error.code === code, why);
// What a run showed before it failed, and the failure's `code`, `message` and `status`.
const refusal = async (server, extra = {}) => {
  const shown = [];
  const error = await run(server, { ...extra, onText: (t) => shown.push(t) }).then(() => assert.fail('it answered'), (e) => e);
  return { shown: shown.join(''), code: error.code, message: error.message, ...(error.status ? { status: error.status } : {}) };
};
const says = (content, finish = null) => `data: ${JSON.stringify({ choices: [{ delta: { content }, finish_reason: finish }] })}`;
const settled = () => new Promise((resolve) => { setImmediate(resolve); });
const pass = async (millis) => { await settled(); mock.timers.tick(millis); await settled(); };
// The case moves the clock itself, so minutes of silence take no time.
const timed = (test) => async () => {
  mock.timers.enable({ apis: ['setTimeout', 'Date'] });
  try { await test(); } finally { mock.timers.reset(); }
};
const figures = (got) => [got.prompt_tokens, got.completion_tokens, got.time_to_first_token_ms, got.decode_tokens_per_s];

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
    const bytewise = await run(fake({ lines: [says('été 🐈'), '', says('', 'stop')], slice: 1 }));
    assert.equal(bytewise.text, 'été 🐈', 'a character split over two reads stays whole');
    const open = fake({ lines: lines[0].lines, stall: true });
    assert.equal((await run(open)).text, 'Paris', '[DONE] ends the answer though the connection stays open');
    assert.equal(open.aborted(), true, 'a finished answer lets the connection go');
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
    assert.equal((await run(fake({ lines: lines[0].lines }), { stream: false })).text, 'Paris', 'the reply says whether it is a stream, not the request');
  },
  async unstreamed() {
    const twice = { choices: [{ message: { content: 'Twice.' }, finish_reason: 'length' }], usage: { prompt_tokens: 9, completion_tokens: 3 } };
    // Each look at the clock is a millisecond later, so a rate read from the one piece would show.
    let at = 0;
    for (const body of [JSON.stringify(twice), JSON.stringify(twice, null, 2)]) {
      const shown = [];
      const server = fake({ body });
      const got = await run(server, { now: () => (at += 1), onText: (t) => shown.push(t) });
      assert.deepEqual([server.calls[0].body.stream, shown, got.finish_reason, ...figures(got)], [true, ['Twice.'], 'length', 9, 3, 1, null], 'one piece without a decode rate');
    }
    const bare = await run(fake({ body: '{"choices":[{"message":{"content":"Yes"}}]}' }));
    assert.deepEqual([bare.text, bare.finish_reason, bare.raw_finish_reason, bare.prompt_tokens, bare.completion_tokens], ['Yes', 'stop', null, null, null], 'it came whole, and without usage it claims no counts');
    const noReply = "the endpoint's answer is no chat reply";
    const empty = `${noReply}: it is empty`;
    const broken = [['<html>\n</html>\n', `${noReply}: <html>\n</html>`], ['x'.repeat(5000), `${noReply}: ${'x'.repeat(2000)}`], ['', empty], [' \r\n', empty],
      ['{"error":{"message":"model gone"}}', 'model gone'], ['{"error":"model gone"}', 'model gone'],
      ...['{"choices":[]}', '{"id":"x"}', '{"choices":[7]}', '{"choices":"none"}'].map((b) => [b, `the endpoint's answer has no choices: ${b}`])];
    for (const [body, message] of broken) assert.deepEqual(await refusal(fake({ body })), { shown: '', code: 'generation_failed', message }, body.slice(0, 40));
    assert.equal((await refusal({ fetch: async () => new Response(null, { status: 204 }) })).message, empty, 'a response without a body');
    const endless = fake({ body: 'x\n'.repeat(E.STREAM_LINE_LIMIT / 2 + 1), slice: 1 << 16, stall: true });
    const large = { shown: '', code: 'stream_line_too_long', message: 'the endpoint sent an answer over 1 MiB that is no stream, and this client holds no more' };
    assert.deepEqual(await refusal(endless), large, 'lines that never become a stream are given up at the limit');
    assert.equal(endless.aborted(), true);
    // An answer over many lines has the room of one line; an é is one character and two bytes.
    const spread = (content) => JSON.stringify({ choices: [{ message: { content } }] }, null, 1);
    const room = E.STREAM_LINE_LIMIT - spread('').length;
    for (const stream of [true, false]) {
      assert.equal((await run(fake({ body: spread('x'.repeat(room)), slice: 1 << 16 }), { stream })).text.length, room, 'an answer at the limit');
      for (const over of ['x'.repeat(room + 1), 'é'.repeat(room / 2 + 1)]) assert.deepEqual(await refusal(fake({ body: spread(over), slice: 1 << 16 }), { stream }), large);
    }
  },
  async fields() {
    const nothing = { text: '', thinking: '', finish: null, usage: null, done: false, tool_calls: [] };
    for (const chunk of ['{"choices":[7],"usage":[3]}', '{"choices":{"delta":{"content":"Hi"}},"usage":"none"}', '{"choices":[{"delta":"Hi","finish_reason":5}]}',
      '{"choices":[{"delta":{"content":["Hi"],"reasoning":7,"tool_calls":"none"}}],"error":null}', '{"choices":[{"delta":{},"finish_reason":""}]}', '{"choices":[{"delta":null}]}']) {
      assert.deepEqual(readLines([`data: ${chunk}`]), nothing, chunk);
    }
    assert.throws(() => readLines(['data: {"choices":[{"delta":{"tool_calls":[null]}}]}']), { code: 'generation_failed', message: 'tool call null has no name' });
    const later = readLines([says('Hi', 'length'), 'data: {"choices":[],"usage":{"prompt_tokens":9,"completion_tokens":1}}', says('')]);
    assert.deepEqual([later.finish, later.usage], ['length', [9, 1]], 'a later chunk without them keeps the reason and the counts');
    const whole = (choice) => pick(E.readAnswer(`{"choices":[${choice}]}`), ['text', 'finish']);
    for (const content of ['7', '[]']) assert.deepEqual(whole(`{"message":{"content":${content}},"finish_reason":""}`), { text: '', finish: null }, content);
    for (const [data, words] of [['', 'it is empty'], ['{"choices":[{"delta"', '{"choices":[{"delta"'], ['42', '42']]) {
      assert.throws(() => readLines([`data: ${data}`]), { code: 'generation_failed', message: `an unreadable stream chunk: ${words}` }, data);
    }
  },
  async limits() {
    const room = E.STREAM_LINE_LIMIT - says('', 'stop').length;
    const sent = (body) => fake({ body, slice: 1 << 16 });
    // As natively, the line end is no part of the line.
    for (const end of ['', '\n', '\r\n']) assert.equal((await run(sent(`${says('x'.repeat(room), 'stop')}${end}`))).text.length, room, `a line at the limit, ended by ${JSON.stringify(end)}`);
    const refused = { shown: 'Tw', code: 'stream_line_too_long', message: 'the endpoint sent a line over 1 MiB, the limit this client and the native one keep' };
    // An é is one character and two bytes.
    for (const over of ['x'.repeat(room + 1), 'é'.repeat(Math.ceil((room + 1) / 2))]) assert.deepEqual(await refusal(sent(`${says('Tw')}\n${says(over, 'stop')}\n`)), refused);
  },
  figures: timed(async () => {
    const server = fake({ stall: true });
    const answer = run(server, { now: Date.now });
    await pass(200);
    server.send(`${says('Twi')}\n\n`);
    await pass(500);
    server.send(`${says('ce.', 'stop')}\n\ndata: {"choices":[],"usage":{"prompt_tokens":9,"completion_tokens":6}}\n\ndata: [DONE]\n\n`);
    assert.deepEqual(figures(await answer), [9, 6, 200, 10]);
    const uncounted = await run(fake({ lines: ['data: {"choices":[{"delta":{"reasoning":"hm"}}]}', says('Twi'), says('ce.', 'length')] }));
    assert.deepEqual([uncounted.prompt_tokens, uncounted.completion_tokens], [null, 3], 'without usage the pieces are counted, thinking too');
  }),
  async body() {
    const server = fake({ lines: lines[0].lines });
    await E.generate({ endpoint: { ...endpoint, apiKey: 'k', headers: { 'X-Lane': 'a' }, requestExtra: { num_ctx: 4096, max_tokens: 1, chat_template_kwargs: { enable_thinking: false } } },
      messages: ask, tools: tools.requests[0].tools, options: { max_new_tokens: 8, seed: 3, stop: ['\n'], json_schema: '{"type":"object"}' }, fetch: server.fetch });
    const { url, init, body } = server.calls[0];
    assert.equal(url, 'http://llm.test/v1/chat/completions');
    const slashes = fake({ lines: lines[0].lines });
    await run(slashes, { endpoint: { ...endpoint, url: 'http://llm.test//' } });
    assert.equal(slashes.calls[0].url, url, 'a base URL may end in slashes');
    assert.deepEqual(slashes.calls[0].init.headers, { 'Content-Type': 'application/json' }, 'no key sends no Authorization');
    const capitals = fake({ lines: lines[0].lines });
    await run(capitals, { endpoint: { ...endpoint, url: 'HTTP://llm.test' } });
    assert.equal(capitals.calls[0].url, 'HTTP://llm.test/v1/chat/completions', 'a scheme may stand in capitals');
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
    const json = '{"error":{"message":"model \'x\' not found"}}';
    for (const [status, body, message] of [[503, 'the model is loading\n', 'the model is loading'], [404, json, json], [502, '', 'its body is empty']]) {
      assert.deepEqual(await refusal(fake({ body, status })), { shown: '', code: 'endpoint_status', message, status });
    }
    assert.deepEqual(await refusal(fake({ refuse: new TypeError('Failed to fetch') })), { shown: '', code: 'endpoint_unreachable', message: 'http://llm.test/: Failed to fetch' });
    assert.deepEqual(await refusal(fake({ lines: [says('Tw')] })), { shown: 'Tw', code: 'generation_failed', message: 'the stream ended without a finish reason' });
    // A refused answer must not leave the server generating it: the request is aborted, though the server goes on.
    const gone = { shown: 'Tw', code: 'generation_failed', message: 'model gone' };
    for (const [sent, refused] of [[{ lines: [says('Tw'), 'data: {"error":{"message":"model gone"}}'] }, gone], [{ lines: [says('Tw'), 'data: {"error":"model gone"}'] }, gone],
      [{ body: `${'x'.repeat(1999)}é and the rest`, status: 500 }, { shown: '', code: 'endpoint_status', message: `${'x'.repeat(1999)}\ufffd`, status: 500 }],
      [{ body: `data: ${'x'.repeat(E.STREAM_LINE_LIMIT + 1)}`, slice: 1 << 16 }, { shown: '', code: 'stream_line_too_long' }]]) {
      const server = fake({ ...sent, stall: true });
      const got = await refusal(server);
      assert.deepEqual(pick(got, Object.keys(refused)), refused);
      assert.equal(server.aborted(), true, 'a refused answer is aborted');
    }
    const cut = fake({ lines: [says('Tw')], stall: true });
    const half = refusal(cut);
    await settled();
    cut.fail(new TypeError('network error'));
    assert.deepEqual(await half, { shown: 'Tw', code: 'endpoint_unreachable', message: 'http://llm.test/ broke off its answer: network error' });
  },
  silence: timed(async () => {
    const patient = { endpoint: { url: 'http://llm.test/', model: 'qwen3' } };
    // Every byte starts the wait again: this answer takes 25 minutes.
    const slow = fake({ stall: true, mute: true });
    const answer = run(slow, patient);
    await pass(299999);
    slow.answer();
    for (const line of lines[0].lines) { await pass(299999); slow.send(`${line}\n`); await settled(); }
    assert.equal((await answer).text, 'Paris');
    for (const [sent, shown] of [[{ mute: true }, ''], [{ lines: [says('Tw')] }, 'Tw'], [{ body: 'the model', status: 503 }, '']]) {
      const server = fake({ ...sent, stall: true });
      let over = false;
      const given = refusal(server, patient).finally(() => { over = true; });
      await pass(299999);
      assert.equal(over, false, 'the wait is not over yet');
      await pass(1);
      assert.deepEqual(await given, { shown, code: 'endpoint_timed_out', message: 'http://llm.test/ sent nothing for 300 s' }, JSON.stringify(sent));
      assert.equal(server.aborted(), true, 'a silent server is given up');
    }
  }),
  async cancel() {
    const stop = new AbortController();
    const got = await run(fake({ lines: lines[0].lines.slice(0, 1), stall: true }), { signal: stop.signal, onText: () => stop.abort() });
    assert.deepEqual([got.text, got.finish_reason], ['Pa', 'cancelled']);
    const early = new AbortController();
    early.abort();
    const server = fake({ lines: lines[0].lines });
    assert.equal((await run(server, { signal: early.signal })).finish_reason, 'cancelled', 'cancelled before it began');
    const waiting = new AbortController();
    const mute = fake({ mute: true });
    const unanswered = run(mute, { signal: waiting.signal });
    await settled();
    waiting.abort();
    assert.deepEqual([(await unanswered).finish_reason, mute.aborted()], ['cancelled', true], 'cancelled while the server is silent');
    const halt = new AbortController();
    const shown = [];
    await run(fake({ lines: lines[0].lines, slice: 1 << 16 }), { signal: halt.signal, onText: (t) => { shown.push(t); halt.abort(); } });
    assert.deepEqual(shown, ['Pa'], 'no text follows a cancel, though it had arrived');
  },
  async deadline() {
    const got = await run(fake({ lines: lines[0].lines.slice(0, 1), stall: true }), { options: { max_new_tokens: 8, max_millis: 30 } });
    assert.deepEqual([got.text, got.finish_reason], ['Pa', 'length'], 'the time budget ends it as length');
    const called = await run(fake({ lines: tools.stream[0].lines.slice(0, 4), stall: true }), { options: { max_new_tokens: 8, max_millis: 30 } });
    assert.equal(called.finish_reason, 'tool_calls', 'a reason the server gave stands');
    // A timer past its range runs at once, which would end this answer at its first word.
    const ample = fake({ lines: lines[0].lines.slice(0, 1), stall: true });
    setTimeout(() => ample.send(`${lines[0].lines.slice(1).join('\n')}\n`), 30);
    assert.equal((await run(ample, { options: { max_new_tokens: 8, max_millis: Number.MAX_SAFE_INTEGER } })).finish_reason, 'stop', 'a budget longer than any timer');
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

names="requests answers chunks streamed whole unstreamed fields limits figures body refusals errors silence cancel deadline backend"
t_node_cases "the endpoint generate in node" "${names}" "${w}/endpoint.test.mjs" "${ENDPOINT_GEN}" "${CONTRACTS}"

t_summary
