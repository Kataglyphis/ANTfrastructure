#!/usr/bin/env bash
# ort-web-generate-ci.sh: the generation suite in the amd64 image with SmolLM2 and ModelANT's text-generation-v1, which only this run decodes in Chrome. See docs/docs-sites.md#generating-text-with-ort-web
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
python3 -I "${root}/linux/scripts/lib/fetch-data-lock.py" --lock "${root}/linux/scripts/lib/ort-web-generate.lock" \
  --dest "${work}/models" --cache "${work}/cache" --extract
# ModelANT ships every contract in one archive, and the parity lock pins it already.
python3 -I "${root}/linux/scripts/lib/fetch-data-lock.py" --lock "${root}/linux/scripts/lib/ort-web-parity.lock" \
  --dest "${work}/data" --cache "${work}/cache" --only deim_dfine_n_coco.contract.tar.gz
tar -xzf "${work}/data/deim_dfine_n_coco.contract.tar.gz" -C "${work}/data" contracts/text-generation-v1.json
ORT_WEB_LLM_DIR="${work}/models/smollm2_135m_instruct-cpu" ORT_WEB_LLM_CONTRACT="${work}/data/contracts/text-generation-v1.json" CI="${CI:-true}" \
  bash "${root}/linux/scripts/tests/ort-web-generate-chrome-check.sh"
