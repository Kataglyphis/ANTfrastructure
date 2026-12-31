#!/usr/bin/env bash
# web-engines.mjs in node against stand-in engines: the choices, the probe, the file checks and what each engine gets. See docs/web-ai-runtimes.md#choosing-an-engine-in-an-app
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: shared/web/javascript/ort-web-loader.mjs linux/scripts/*.js linux/scripts/tests/web-engines-cases.mjs linux/scripts/tests/web-world.mjs

t_skip_unless "node with WebCrypto (19 and later)" node -e 'process.exit(globalThis.crypto && crypto.subtle ? 0 : 1)'
t_node_cases "an app's engine choice" "choices probe plan opencv files litert iree executorch tvm ort" "${TESTS_DIR}/web-engines-cases.mjs"

t_summary
