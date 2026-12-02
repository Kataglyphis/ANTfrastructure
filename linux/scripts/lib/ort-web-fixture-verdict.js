#!/usr/bin/env node
// ort-web-fixture-verdict.js REPORT FIXTURE: one line, how ort-web-loader-check.js's --generate replay answered the fixture's cases. See docs/docs-sites.md#generating-text-with-ort-web
'use strict';

const fs = require('node:fs');

function isSchemaObject(schema) {
  if (schema === undefined || schema === null) return false;
  try { const v = JSON.parse(schema); return v !== null && typeof v === 'object' && !Array.isArray(v); } catch { return false; }
}

// A tool call's arguments compare as JSON values, so a reader's spacing is no difference.
function calls(list) {
  return (list || []).map((t) => ({ name: t.name, arguments: typeof t.arguments === 'string' ? JSON.parse(t.arguments) : t.arguments }));
}

function verdict(report, fixture) {
  if (report.error) return `refused: ${report.error.message}`;
  // A chat module brings the guide, so a schema object decodes; without one it is refused by name.
  const guided = Boolean(report.chat);
  const bad = [];
  let replayed = 0;
  let skipped = 0;
  const cases = [...fixture.cases, ...(guided ? fixture.tool_cases || [] : [])];
  for (const c of cases) {
    const g = (report.generation || []).find((x) => x.name === c.name);
    if (!g) { bad.push(`${c.name}: no answer`); continue; }
    if (g.skipped) { skipped += 1; continue; }
    replayed += 1;
    let want;
    let got;
    if (!guided && isSchemaObject(c.options.json_schema)) want = { error: 'json_schema_unsupported' };
    else if (c.expect.error) want = { error: c.expect.error };
    else if (c.tools) want = { text: c.expect.text, tool_calls: calls(c.expect.tool_calls), finish: c.expect.finish };
    else if (c.expect.ids) want = { ids: c.expect.ids, finish: c.expect.finish };
    else want = { text: c.expect.text, finish: c.expect.finish };
    if (g.error) got = { error: g.error };
    else if (want.tool_calls) got = { text: g.text, tool_calls: calls(g.tool_calls), finish: g.finish_reason };
    else if (want.ids) got = { ids: g.ids, finish: g.finish_reason };
    else got = { text: g.text, finish: g.finish_reason };
    if (JSON.stringify(got) !== JSON.stringify(want)) bad.push(`${c.name}: ${JSON.stringify(got)}, want ${JSON.stringify(want)}`);
  }
  const s = (report.provenance && report.provenance.session) || {};
  return bad.length ? bad.join('; ')
    : `${replayed} cases agree${skipped ? `, ${skipped} skipped` : ''}, ${s.on_provider} of ${s.nodes} nodes on the CPU, verified ${report.provenance.verified}`;
}

if (require.main === module) {
  const [report, fixture] = process.argv.slice(2).map((file) => JSON.parse(fs.readFileSync(file, 'utf8')));
  process.stdout.write(`${verdict(report, fixture)}\n`);
} else module.exports = { verdict };
