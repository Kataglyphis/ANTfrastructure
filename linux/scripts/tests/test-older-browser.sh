#!/usr/bin/env bash
# older-browser.js: a browser without JSPI and relaxed SIMD, and nothing else missing. See docs/web-ai-runtimes.md#safari
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"

t_needs "node" command -v node
_out="$(node - "${TESTS_DIR}/../older-browser.js" <<'JS'
const { olderBrowser } = require(process.argv[2]);
const module = (...rest) => new Uint8Array([0, 97, 115, 109, 1, 0, 0, 0, ...rest]);
const probes = {
  simd: module(1, 5, 1, 96, 0, 1, 123, 3, 2, 1, 0, 10, 10, 1, 8, 0, 65, 0, 253, 15, 253, 98, 11),
  relaxed: module(1, 5, 1, 96, 0, 1, 123, 3, 2, 1, 0, 10, 15, 1, 13, 0, 65, 1, 253, 15, 65, 2, 253, 15, 253, 128, 2, 11),
};
const starts = (source) => WebAssembly.instantiate(source).then(() => true, () => false);
const report = async (when) => {
  for (const [name, bytes] of Object.entries(probes)) console.log(when, name, WebAssembly.validate(bytes), WebAssembly.validate(bytes.buffer), await starts(bytes));
};
WebAssembly.Suspending ??= function Suspending() {};
WebAssembly.promising ??= () => {};
(async () => {
  await report('before');
  olderBrowser();
  await report('after');
  console.log('a compiled module', await starts(new WebAssembly.Module(probes.relaxed)));
  console.log('jspi', typeof WebAssembly.Suspending, typeof WebAssembly.promising);
})();
JS
)"

t_case "plain SIMD stays, relaxed SIMD goes, whichever way an engine asks"
t_assert_eq "before simd true true true,before relaxed true true true,after simd true true true,after relaxed false false false," "$(grep -e '^before' -e '^after' <<< "${_out}" | tr '\n' ',')"

t_case "an engine's own module still starts"
t_assert_contains "${_out}" "a compiled module true"

t_case "JSPI is gone"
t_assert_contains "${_out}" "jspi undefined undefined"

t_summary
