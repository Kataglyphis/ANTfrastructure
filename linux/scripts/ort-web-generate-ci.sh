#!/usr/bin/env bash
# ort-web-generate-ci.sh: the generation suite in the amd64 image with SmolLM2 and ModelANT's text-generation-v1, which only this run decodes in Chrome. See docs/docs-sites.md#generating-text-with-ort-web
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
lock="${root}/linux/scripts/lib/ort-web-generate.lock"
python3 -I "${root}/linux/scripts/lib/fetch-data-lock.py" --lock "${lock}" --dest "${work}/models" --cache "${work}/cache" \
  --extract --only smollm2_135m_instruct-web
# The web model's cases are only in its own release's contract; an older one names no case for it.
python3 -I "${root}/linux/scripts/lib/fetch-data-lock.py" --lock "${lock}" --dest "${work}/data" --cache "${work}/cache" \
  --only smollm2_135m_instruct_web.contract.tar.gz
tar -xzf "${work}/data/smollm2_135m_instruct_web.contract.tar.gz" -C "${work}/data" contracts/text-generation-v1.json
ORT_WEB_LLM_DIR="${work}/models/smollm2_135m_instruct-web" ORT_WEB_LLM_CONTRACT="${work}/data/contracts/text-generation-v1.json" CI="${CI:-true}" \
  bash "${root}/linux/scripts/tests/ort-web-generate-chrome-check.sh"
