#!/usr/bin/env bash
# The hub's tiny GenAI model decoded greedily in the image's Chrome on ORT Web's CPU build, through the loader, against its fixture and the native GenAI; in amd64 CI also ModelANT's text-generation-v1. See docs/docs-sites.md#generating-text-with-ort-web
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
CHECK="${TESTS_DIR}/../ort-web-loader-check.js"
TINY="${TESTS_DIR}/../lib/tiny-genai-model.py"
STAGE="${TESTS_DIR}/../lib/stage-ort-web.py"
CONTRACT_FIXTURE="${TESTS_DIR}/../lib/genai-contract-fixture.py"
# shellcheck source=../lib/ort-web-llm-gate.sh
source "${TESTS_DIR}/../lib/ort-web-llm-gate.sh"
SOURCE="${ORT_WEB_SOURCE:-/usr/local/lib/onnxruntime-web}"
t_private_tmpdir
w="$(t_mktemp -d)"

t_skip_unless_chrome
t_skip_unless "ORT Web's CPU build in ${SOURCE}" test -f "${SOURCE}/ort-wasm-simd-threaded.wasm"
# The image builds the ort.*.mjs bundles on amd64 only; elsewhere ORT_WEB_JS_DIR may name the npm package's JS of the same version.
src="${SOURCE}"
if ! compgen -G "${SOURCE}/ort.wasm*.mjs" > /dev/null; then
  # Only the amd64 image must carry the bundles, so elsewhere their absence is no failure.
  if [ -z "${ORT_WEB_JS_DIR:-}" ] && [ "$(uname -m)" != x86_64 ]; then echo "SKIP: no ort.*.mjs bundles on $(uname -m) and no ORT_WEB_JS_DIR"; exit 0; fi
  t_skip_unless "ort.*.mjs bundles in ${SOURCE} or ORT_WEB_JS_DIR" test -n "${ORT_WEB_JS_DIR:-}"
  src="$(t_mktemp -d)"
  # The stager refuses links, so the build files are copied beside the npm JS.
  cp "${SOURCE}"/* "${src}/"
  cp "${ORT_WEB_JS_DIR}"/ort.{jspi,webgpu,wasm}*.mjs "${src}/"
fi

t_case "the tiny model and ORT Web are staged"
t_assert_eq 0 "$(t_rc python3 -I "${TINY}" --out "${w}/tiny")"
out="$(python3 -I "${STAGE}" --source "${src}" --out "${w}/site" 2>&1)"
t_assert_eq 0 "$?" "${out}"

t_case "the native GenAI decodes the fixture the browser is held to"
out="$(python3 -I "${TINY}" --out "${w}/native" --check 2>&1)"
rc=$?
# Without the wheel the fixture alone is the oracle, measured on the image's GenAI when it was written.
[ "${rc}" -eq 2 ] || t_assert_eq 0 "${rc}" "${out}"

for where in worker page; do
  t_case "in Chrome, the CPU build in the ${where} decodes every fixture case it can and refuses the rest by name"
  out="$(node "${CHECK}" --site "${w}/site" --case no-adapter --in "${where}" --generate "${w}/tiny" --out "${w}/${where}.json" 2>&1)"
  t_assert_eq 0 "$?" "${out}"
  t_assert_contains "${out}" "in the ${where}: cpu (no-adapter)"
  t_assert_contains "${out}" "generate greedy to the budget: [100,101,102,103] length"
  # Each replayed case answers as the fixture says, except that a valid schema is refused: no guidance runs in the browser.
  verdict="$(node -e '
    const fs = require("fs");
    const r = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
    const fixture = JSON.parse(fs.readFileSync(process.argv[2], "utf8"));
    if (r.error) { console.log(`refused: ${r.error.message}`); process.exit(); }
    const bad = [];
    let replayed = 0;
    for (const c of fixture.cases) {
      const g = r.generation.find((x) => x.name === c.name);
      if (!g) { bad.push(`${c.name}: no answer`); continue; }
      if (g.skipped) continue;
      replayed += 1;
      const schema = c.options.json_schema;
      const object = schema !== undefined && (() => { try { const v = JSON.parse(schema); return v !== null && typeof v === "object" && !Array.isArray(v); } catch { return false; } })();
      const want = object ? { error: "json_schema_unsupported" } : c.expect.error ? { error: c.expect.error } : { ids: c.expect.ids, finish: c.expect.finish };
      const got = g.error ? { error: g.error } : { ids: g.ids, finish: g.finish_reason };
      if (JSON.stringify(got) !== JSON.stringify(want)) bad.push(`${c.name}: ${JSON.stringify(got)}, want ${JSON.stringify(want)}`);
    }
    const s = r.provenance.session || {};
    console.log(bad.length ? bad.join("; ") : `${replayed} cases agree, ${s.on_provider} of ${s.nodes} nodes on the CPU, verified ${r.provenance.verified}`);
  ' "${w}/${where}.json" "${w}/tiny/fixture.json" 2>&1)"
  t_assert_eq "9 cases agree, 5 of 5 nodes on the CPU, verified true" "${verdict}"
done

gate="$(ort_web_llm_gate "$(uname -m)" "${ORT_WEB_LLM_DIR:-}" "${CI:-}")"
t_case "the released model's gate: ${gate}"
t_assert_eq 0 "$(case "${gate}" in fail:*) echo 1 ;; *) echo 0 ;; esac)" "${gate}"
if [ "${gate}" = run ]; then
  t_case "in Chrome, the CPU build decodes ModelANT's text-generation-v1 cases for $(basename "${ORT_WEB_LLM_DIR}")"
  # The check reads fixture.json beside the model, so the released directory stays as fetched and a linked copy gets it.
  llm="${w}/$(basename "${ORT_WEB_LLM_DIR}")"
  mkdir -p "${llm}" && ln -s "${ORT_WEB_LLM_DIR}"/* "${llm}/"
  out="$(python3 -I "${CONTRACT_FIXTURE}" --model "${llm}" --contract "${ORT_WEB_LLM_CONTRACT:-}" --out "${llm}/fixture.json" 2>&1)"
  t_assert_eq 0 "$?" "${out}"
  out="$(node "${CHECK}" --site "${w}/site" --case no-adapter --in worker --generate "${llm}" --out "${w}/llm.json" 2>&1)"
  t_assert_eq 0 "$?" "${out}"
  printf '%s\n' "${out}"
  out="$(python3 -I "${CONTRACT_FIXTURE}" --model "${llm}" --contract "${ORT_WEB_LLM_CONTRACT:-}" --report "${w}/llm.json" 2>&1)"
  t_assert_eq 0 "$?" "${out}"
  printf '%s\n' "${out}"
fi

t_summary
