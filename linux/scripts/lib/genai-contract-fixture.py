#!/usr/bin/env python3
"""ModelANT's text-generation-v1 cases as a fixture the ORT Web loader check replays, and the verdict on its answers."""
# See docs/docs-sites.md#generating-text-with-ort-web

from __future__ import annotations

import argparse
import importlib
import json
import sys
from pathlib import Path
from typing import Any


def cases_for(contract: dict[str, Any], model_dir: Path) -> list[dict[str, Any]]:
    """The contract's cases for this model directory, which the contract names by its directory name."""
    cases = [c for c in contract.get("cases", []) if c.get("model") == model_dir.name]
    if not cases:
        raise SystemExit(f"genai-contract-fixture: the contract has no case for {model_dir.name}")
    for case in cases:
        # The check replays one prompt, the fixture's own, so a case with several messages has no ids here.
        if len(case["messages"]) != 1 or case["messages"][0]["role"] != "user":
            raise SystemExit(f"genai-contract-fixture: {case['name']}: only a single user message is replayed")
    return cases


def write_fixture(model_dir: Path, contract: dict[str, Any], out: Path) -> dict[str, Any]:
    """The fixture: the prompt ids GenAI's tokenizer and chat template give, as the contract's semantics say."""
    og = importlib.import_module("onnxruntime_genai")
    tok = og.Tokenizer(og.Model(str(model_dir)))
    cases = cases_for(contract, model_dir)
    if len({c["messages"][0]["content"] for c in cases}) != 1:
        raise SystemExit("genai-contract-fixture: the fixture holds one prompt, and these cases have several")
    messages = cases[0]["messages"]
    text = tok.apply_chat_template(json.dumps(messages), add_generation_prompt=True)
    fixture = {"prompt": messages[0]["content"], "prompt_ids": [int(t) for t in tok.encode(text)],
               "cases": [{"name": c["name"], "messages": c["messages"], "options": {"max_new_tokens": c["max_new_tokens"]},
                          "expect": {"ids": c["expected_ids"], "must_contain": c["must_contain"]}} for c in cases]}
    out.write_text(json.dumps(fixture, indent=1) + "\n", encoding="utf-8")
    return fixture


def verdicts(model_dir: Path, contract: dict[str, Any], report: dict[str, Any]) -> list[str]:
    """One line per case: exact ids, or other ids whose text holds must_contain, or a failure."""
    og = importlib.import_module("onnxruntime_genai")
    tok = og.Tokenizer(og.Model(str(model_dir)))
    answers = {g.get("name"): g for g in report.get("generation") or []}
    lines = []
    for case in cases_for(contract, model_dir):
        got = answers.get(case["name"]) or {}
        ids = got.get("ids")
        if ids is None:
            lines.append(f"FAIL {case['name']}: no ids ({got.get('error') or got.get('skipped') or report.get('error')})")
        elif ids == case["expected_ids"]:
            lines.append(f"exact {case['name']}: {ids}")
        else:
            # The step's rule: where exact ids differ, the decoded text must still hold must_contain.
            text = tok.decode(ids)
            word = "contains" if case["must_contain"] in text else "FAIL"
            lines.append(f"{word} {case['name']}: {ids} decode to {text!r}, must contain {case['must_contain']!r}")
    return lines


def main() -> int:
    """CLI entry: 0 written or every case passes, 1 a case fails, 2 no GenAI wheel."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", required=True, type=Path, help="the GenAI model directory the contract names")
    parser.add_argument("--contract", required=True, type=Path, help="text-generation-v1.json")
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--out", type=Path, help="write the fixture here")
    mode.add_argument("--report", type=Path, help="judge this ort-web-loader-check.js report")
    args = parser.parse_args()
    contract = json.loads(args.contract.read_text(encoding="utf-8"))
    try:
        if args.out:
            fixture = write_fixture(args.model, contract, args.out)
            print(f"genai-contract-fixture: {len(fixture['cases'])} case(s), {len(fixture['prompt_ids'])} prompt ids")
            return 0
        lines = verdicts(args.model, contract, json.loads(args.report.read_text(encoding="utf-8")))
    except ModuleNotFoundError as exc:
        if exc.name != "onnxruntime_genai":
            raise
        print("genai-contract-fixture: onnxruntime_genai is not importable here", file=sys.stderr)
        return 2
    print("\n".join(lines))
    return 1 if any(line.startswith("FAIL") for line in lines) else 0


if __name__ == "__main__":
    sys.exit(main())
