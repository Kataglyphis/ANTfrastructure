#!/usr/bin/env bash
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# shellcheck source=log-bootstrap.sh
source "${BASH_SOURCE[0]%/*}/log-bootstrap.sh" || return
# Whether ort-web-generate-chrome-check.sh decodes a released language model in Chrome: amd64 CI only. docs/docs-sites.md#generating-text-with-ort-web

# ort_web_llm_gate <arch> <model dir or ''> <ci or ''>: prints run, skip: <why> or fail: <why>.
ort_web_llm_gate() {
  local arch="$1" dir="$2" ci="$3"
  # The model is 70 MB and a minute of CPU decode per case even on amd64, so arm64 hosts and the Pi run the tiny model only.
  if [ "${arch}" != x86_64 ]; then echo "skip: the released model runs in amd64 CI only, not on ${arch}"; return 0; fi
  if [ -z "${dir}" ]; then
    # amd64 CI names the model on purpose, so a lost variable there is a failure, not a quiet skip.
    if [ -n "${ci}" ]; then echo 'fail: amd64 CI runs the released model, but ORT_WEB_LLM_DIR names none'; else echo 'skip: ORT_WEB_LLM_DIR names no model'; fi
    return 0
  fi
  if [ ! -f "${dir}/genai_config.json" ]; then echo "fail: ${dir} is no GenAI model directory"; return 0; fi
  echo run
}
