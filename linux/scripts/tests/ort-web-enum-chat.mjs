// ort-web-enum-chat.mjs: a stand-in chat module for ort-web-loader-check.js --chat over the hub's tiny model: its byte tokenizer, and a guide that knows only a one-value enum. See docs/docs-sites.md#generating-text-with-ort-web
const EOS = 256;
const bytes = (text) => Array.from(new TextEncoder().encode(text));

/** The schema's one value as JSON text, then only the end token; `seen` gets each commit and each free. */
export function enumGuide(schemaJson, seen = { commits: [], frees: 0 }) {
  const schema = JSON.parse(schemaJson);
  if (!Array.isArray(schema.enum) || schema.enum.length !== 1) throw new Error('the stand-in compiler knows only a one-value enum');
  const answer = bytes(JSON.stringify(schema.enum[0]));
  return {
    mask() {
      const words = new Uint32Array(Math.ceil((EOS + 1) / 32));
      const id = seen.commits.length < answer.length ? answer[seen.commits.length] : EOS;
      words[id >>> 5] |= 1 << (id & 31);
      return words;
    },
    commit(id) { seen.commits.push(id); },
    free() { seen.frees += 1; },
  };
}

export async function load({ gen, ort, session, spec }) {
  const decode = (ids) => new TextDecoder().decode(Uint8Array.from(ids.filter((id) => id < EOS)));
  return {
    async generate({ messages, tools, options }) {
      const [m] = messages;
      if (tools || messages.length !== 1 || m.role !== 'user' || m.content.includes('\u0000')) return { skipped: 'the stand-in takes one user message and no tools' };
      return gen.generate({ ort, session, spec, promptIds: bytes(m.content), options, decode, guide: (schema) => enumGuide(schema) });
    },
  };
}
