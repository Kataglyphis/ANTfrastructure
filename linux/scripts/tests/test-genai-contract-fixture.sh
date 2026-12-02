#!/usr/bin/env bash
# genai-contract-fixture.py against a stand-in onnxruntime_genai, and the released-model gate of ort-web-generate-chrome-check.sh. See docs/docs-sites.md#generating-text-with-ort-web
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
t_private_tmpdir
w="$(t_mktemp -d)"
HELPER="${TESTS_DIR}/../lib/genai-contract-fixture.py"
# shellcheck source=../lib/ort-web-llm-gate.sh
source "${TESTS_DIR}/../lib/ort-web-llm-gate.sh"

t_case "the released model runs in amd64 CI only, and a lost model there fails"
mkdir -p "${w}/model" && echo '{}' > "${w}/model/genai_config.json"
t_assert_contains "$(ort_web_llm_gate aarch64 "${w}/model" true)" "skip: the released model runs in amd64 CI only"
t_assert_eq run "$(ort_web_llm_gate x86_64 "${w}/model" true)"
t_assert_eq run "$(ort_web_llm_gate x86_64 "${w}/model" '')"
t_assert_contains "$(ort_web_llm_gate x86_64 '' true)" "fail: amd64 CI runs the released model"
t_assert_contains "$(ort_web_llm_gate x86_64 '' '')" "skip: ORT_WEB_LLM_DIR names no model"
t_assert_contains "$(ort_web_llm_gate x86_64 "${w}" true)" "is no GenAI model directory"

t_case "the fixture holds the chat prompt's ids, and a verdict is exact, contains or a failure"
out="$(python3 -I "${TESTS_DIR}/genai_contract_fixture_tests.py" "${HELPER}" 2>&1)"
t_assert_eq 0 "$?" "${out}"
t_assert_contains "${out}" "OK"

t_summary
