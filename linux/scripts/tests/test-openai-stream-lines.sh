#!/usr/bin/env bash
# shared/contracts' OpenAI stream lines, whole answers and tool calls: one outcome each, the tool cases through a reference reader that a dropped call fails.
set -euo pipefail
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONTRACTS="${TESTS_DIR}/../../../shared/contracts"
"${PREFLIGHT_PYTHON:-python3}" -I - "${1:-${CONTRACTS}/openai-stream-lines.json}" "${2:-${CONTRACTS}/openai-chat-answers.json}" \
  "${3:-${CONTRACTS}/openai-tool-calls.json}" <<'PY'
import json
import re
import sys


TOOL_SECTIONS = ("requests", "answers", "stream", "template")


def load(path, sections=("cases",)):
    """The file's case lists by section, each non-empty with unique names; one section comes back as its list."""
    with open(path, encoding="utf-8") as fh:
        doc = json.load(fh)
    assert doc["schema_version"] == 1, f"{path}: schema_version must be 1"
    for section in sections:
        names = [case["name"] for case in doc[section]]
        assert names and len(set(names)) == len(names), f"{path}: {section} is empty or two cases share a name"
    return doc[sections[0]] if len(sections) == 1 else {s: doc[s] for s in sections}


class Refused(Exception):
    """What the contract refuses, its message the case's error."""


def read_request(case):
    tools, names = [], set()
    for tool in case["tools"]:
        fn = tool.get("function") or {}
        if tool.get("type") != "function" or not fn.get("name"):
            raise Refused("invalid_options")
        if fn["name"] in names:
            raise Refused("invalid_options")
        names.add(fn["name"])
        tools.append({k: v for k, v in tool.items() if k != "acts"})
    choice = case.get("tool_choice", "auto")
    if isinstance(choice, dict) and choice["function"]["name"] not in names:
        raise Refused("invalid_options")
    messages, asked = [], set()
    for m in case["messages"]:
        if m["role"] == "tool":
            if m.get("tool_call_id") not in asked:
                raise Refused("invalid_options")
            messages.append(m)
        elif m.get("tool_calls"):
            asked.update(c["id"] for c in m["tool_calls"])
            wire = [{"id": c["id"], "type": "function", "function": {"name": c["name"], "arguments": c["arguments"]}}
                    for c in m["tool_calls"]]
            messages.append(dict(m, tool_calls=wire))
        else:
            messages.append(m)
    body = {"messages": messages}
    if tools:
        body.update(tools=tools, tool_choice=choice)
    return {"body": body}


def wire_calls(entries):
    calls = []
    for c in entries:
        fn = c.get("function") or {}
        if not fn.get("name"):
            raise Refused(f"tool call {c.get('id')!r} has no name")
        calls.append({"id": c["id"], "name": fn["name"], "arguments": fn.get("arguments", "")})
    return calls


def read_answer(body):
    choice = json.loads(body)["choices"][0]
    m = choice["message"]
    return {"text": m.get("content") or "", "thinking": "", "finish": choice["finish_reason"], "usage": None,
            "tool_calls": wire_calls(m.get("tool_calls") or [])}


def read_stream(lines):
    text, finish, done, slots = "", None, False, {}
    for line in lines:
        payload = line[5:].strip()
        if payload == "[DONE]":
            done = True
            break
        choice = json.loads(payload)["choices"][0]
        delta = choice["delta"]
        text += delta.get("content") or ""
        for part in delta.get("tool_calls") or []:
            slot = slots.setdefault(part["index"], {"id": None, "function": {"name": None, "arguments": ""}})
            slot["id"] = part.get("id") or slot["id"]
            fn = part.get("function") or {}
            slot["function"]["name"] = fn.get("name") or slot["function"]["name"]
            slot["function"]["arguments"] += fn.get("arguments") or ""
        finish = choice.get("finish_reason") or finish
    calls = wire_calls([slots[i] for i in sorted(slots)])
    return {"text": text, "thinking": "", "finish": finish, "usage": None, "done": done, "tool_calls": calls}


JSON_CALL = re.compile(r"<tool_call>\s*(\{.*?\})\s*</tool_call>", re.DOTALL)
CODER_CALL = re.compile(r"<tool_call>\s*<function=([\w.-]+)>(.*?)</function>\s*</tool_call>", re.DOTALL)
PARAM = re.compile(r"<parameter=([\w.-]+)>(.*?)</parameter>", re.DOTALL)
OPEN_CALL = re.compile(r"<tool_call>.*\Z", re.DOTALL)


def read_template(text):
    found = []
    for m in JSON_CALL.finditer(text):
        obj = json.loads(m.group(1))
        found.append((m.start(), obj["name"], obj.get("arguments", {})))
    for m in CODER_CALL.finditer(text):
        found.append((m.start(), m.group(1), {k: v.strip("\n") for k, v in PARAM.findall(m.group(2))}))
    visible = OPEN_CALL.sub("", CODER_CALL.sub("", JSON_CALL.sub("", text))).strip()
    calls = [{"id": f"call_{i}", "name": n, "arguments": a} for i, (_, n, a) in enumerate(sorted(found), 1)]
    return {"text": visible, "tool_calls": calls}


def replay(doc, mutate=lambda calls: calls):
    failed = []

    def check(section, name, expect, run):
        try:
            got = run()
            if "tool_calls" in got:
                got["tool_calls"] = mutate(got["tool_calls"])
            ok = "error" not in expect and got == expect
        except Refused as why:
            ok = "error" in expect and expect["error"] in str(why)
        if not ok:
            failed.append(f"{section}: {name}")

    for c in doc["requests"]:
        check("requests", c["name"], c["expect"], lambda c=c: read_request(c))
    for c in doc["answers"]:
        check("answers", c["name"], c["expect"], lambda c=c: read_answer(c["body"]))
    for c in doc["stream"]:
        check("stream", c["name"], c["expect"], lambda c=c: read_stream(c["lines"]))
    for c in doc["template"]:
        check("template", c["name"], c["expect"], lambda c=c: read_template(c["text"]))
    return failed


def outcome(name, expect, keys):
    if "error" in expect:
        assert set(expect) == {"error"} and isinstance(expect["error"], str) and expect["error"], (
            f"{name}: an error case names only its message"
        )
        return
    assert set(expect) == keys, f"{name}: {sorted(expect)}"
    finish = expect["finish"]
    # Owner D8 (CON288): the raw finish_reason, so only an empty one is malformed.
    assert finish is None or (isinstance(finish, str) and finish), f"{name}: finish is the raw reason or null"
    usage = expect["usage"]
    assert usage is None or (len(usage) == 2 and all(type(n) is int and n >= 0 for n in usage)), (
        f"{name}: usage is two whole, non-negative counts or null"
    )


stream = load(sys.argv[1])
for case in stream:
    name = case["name"]
    assert case["lines"] and all(isinstance(line, str) for line in case["lines"]), f"{name}: lines are strings"
    outcome(name, case["expect"], {"text", "thinking", "finish", "usage", "done"})
    assert "error" in case["expect"] or isinstance(case["expect"]["done"], bool), f"{name}: done is a bool"
answers = load(sys.argv[2])
for case in answers:
    assert isinstance(case["body"], str) and case["body"], f"{case['name']}: the body is the answer's text"
    outcome(case["name"], case["expect"], {"text", "thinking", "finish", "usage"})
tools = load(sys.argv[3], TOOL_SECTIONS)
failed = replay(tools)
assert not failed, f"the reference reader fails: {failed}"
mutants = {"drops the last call": lambda calls: calls[:-1],
           "keeps only the first call": lambda calls: calls[:1],
           "reverses the calls": lambda calls: calls[::-1],
           "drops the arguments": lambda calls: [dict(c, arguments="") for c in calls]}
for what, mutate in mutants.items():
    assert replay(tools, mutate), f"a reader that {what} passes every tool case"
print(f"openai tool calls: {sum(map(len, tools.values()))} cases pass the reference reader; "
      f"{len(mutants)} broken readers each fail one")
print(f"openai contracts: {len(stream)} stream cases and {len(answers)} whole answers, each with one outcome")
PY
