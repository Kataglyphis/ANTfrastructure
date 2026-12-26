"""The tiny GenAI model, read back with a stdlib protobuf walker; generation itself is proven where the wheel exists."""
import importlib.util
import json
import pathlib
import struct
import subprocess
import sys
import tempfile
import unittest
from types import ModuleType, SimpleNamespace
from unittest import mock

GENERATOR = pathlib.Path(sys.argv.pop(1)).resolve()


def load() -> ModuleType:
    """The generator as a fresh module, so a test may patch its constants."""
    spec = importlib.util.spec_from_file_location("tiny_genai_model", GENERATOR)
    if spec is None or spec.loader is None:
        raise ImportError(GENERATOR)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def varint(data: bytes, i: int) -> tuple[int, int]:
    """(value, next offset) of the varint at `i`."""
    value = shift = 0
    while True:
        byte = data[i]
        i += 1
        value |= (byte & 0x7F) << shift
        shift += 7
        if not byte & 0x80:
            return value, i


def fields(data: bytes) -> list[tuple[int, int | bytes]]:
    """Every (field number, value) of one message; only varint and length-delimited wire types occur."""
    out: list[tuple[int, int | bytes]] = []
    i = 0
    while i < len(data):
        key, i = varint(data, i)
        if key & 7 == 0:
            value, i = varint(data, i)
            out.append((key >> 3, value))
        elif key & 7 == 2:
            size, i = varint(data, i)
            out.append((key >> 3, data[i:i + size]))
            i += size
        else:
            raise AssertionError(f"unexpected wire type {key & 7}")
    return out


def get(msg: bytes, field: int) -> list:
    """All values of one field."""
    return [v for f, v in fields(msg) if f == field]


def text(msg: bytes, field: int) -> str:
    """A single string field."""
    (value,) = get(msg, field)
    return value.decode()


class TinyGenaiModel(unittest.TestCase):
    def setUp(self) -> None:
        self.gen = load()
        self.tmp = tempfile.TemporaryDirectory()
        self.out = pathlib.Path(self.tmp.name) / "model"
        self.oracle = self.gen.write(self.out)
        self.model = (self.out / "model.onnx").read_bytes()
        (self.graph,) = get(self.model, 7)

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def config(self, name: str) -> dict:
        return json.loads((self.out / name).read_text(encoding="utf-8"))

    def test_the_directory_and_its_oracle(self) -> None:
        names = sorted(p.name for p in self.out.iterdir())
        self.assertEqual(["fixture.json", "genai_config.json", "model.onnx", "tokenizer.json",
                          "tokenizer_config.json"], names)
        self.assertEqual(self.oracle, self.config("fixture.json"))
        self.assertEqual({"prompt": "abc", "prompt_ids": [97, 98, 99], "continuation": "defg",
                          "continuation_ids": [100, 101, 102, 103], "max_length": 7, "eos_token_id": 256,
                          "schema_case": {"schema": {"enum": [7]}, "answer": "7"}},
                         {k: v for k, v in self.oracle.items() if k not in {"cases", "tool_cases"}})

    def test_the_cases_name_one_outcome_each_in_the_contracts_terms(self) -> None:
        cases = self.oracle["cases"]
        self.assertEqual(len({c["name"] for c in cases}), len(cases), "names are unique")
        kinds = {c["expect"].get("error") for c in cases} - {None}
        self.assertEqual(kinds, {"invalid_options", "generation_failed", "context_length_exceeded"})
        greedy = cases[0]["expect"]
        self.assertEqual((greedy["text"], greedy["ids"], greedy["finish"]),
                         (self.oracle["continuation"], self.oracle["continuation_ids"], "length"))
        for case in cases:
            self.assertTrue(("error" in case["expect"]) != ("text" in case["expect"]), case["name"])

    def test_the_tool_cases_force_a_call_the_model_never_predicts(self) -> None:
        cases = {c["name"]: c for c in self.oracle["tool_cases"]}
        self.assertEqual(len(cases), len(self.oracle["tool_cases"]), "names are unique")
        forced = [c for c in cases.values() if c["expect"].get("tool_calls")]
        self.assertEqual(2, len(forced))
        for case in forced:
            call = case["expect"]["tool_calls"][0]
            (tool,) = case["tools"]
            self.assertEqual(call["name"], tool["function"]["name"])
            self.assertEqual(call["arguments"], {"n": tool["function"]["parameters"]["properties"]["n"]["enum"][0]})
            self.assertNotIn("7", self.oracle["continuation"], "only a live mask may produce the call")
        auto = cases["auto leaves the model its text"]["expect"]
        self.assertEqual((auto["text"], auto["tool_calls"]), (self.oracle["continuation"], []))
        self.assertEqual({"invalid_options"}, {c["expect"]["error"] for c in cases.values() if "error" in c["expect"]})

    def test_the_refusals_before_genai_hold_what_they_name(self) -> None:
        by_name = {c["name"]: c for c in self.oracle["cases"]}
        self.assertNotIn(by_name["a role outside the four"]["messages"][0]["role"],
                         {"system", "user", "assistant", "tool"})
        # JSON holds no NaN: the string stands for it, and each binding's replay turns it into one.
        self.assertEqual(by_name["a NaN temperature"]["options"]["temperature"], "NaN")
        over = by_name["the prompt and the budget over the context"]["options"]["max_new_tokens"]
        context = self.config("genai_config.json")["model"]["context_length"]
        self.assertGreater(len(self.oracle["prompt_ids"]) + over, context)
        self.assertIn("\0", by_name["a NUL byte in a message"]["messages"][0]["content"])
        self.assertEqual(by_name["a NUL byte in a stop string"]["options"]["stop"], ["\0"])

    def test_the_schema_case_names_an_answer_the_model_never_predicts(self) -> None:
        case = self.oracle["schema_case"]
        self.assertEqual(json.loads(case["answer"]), case["schema"]["enum"][0])
        self.assertNotIn(case["answer"], self.oracle["continuation"], "only a live mask may produce it")

    def test_the_model_header(self) -> None:
        self.assertEqual([8], get(self.model, 1))
        (opset,) = get(self.model, 8)
        self.assertEqual(([b""], [17]), (get(opset, 1), get(opset, 2)))

    def test_the_graph_wires_logits_and_the_cache(self) -> None:
        nodes = [(text(n, 4), [v.decode() for v in get(n, 1)], text(n, 2)) for n in get(self.graph, 1)]
        self.assertEqual([
            ("Gather", ["successor_logits", "input_ids"], "logits"),
            ("Gather", ["kv_table", "input_ids"], "kv_new"),
            ("Unsqueeze", ["kv_new", "head_axis"], "kv_heads"),
            ("Concat", ["past_key_values.0.key", "kv_heads"], "present.0.key"),
            ("Concat", ["past_key_values.0.value", "kv_heads"], "present.0.value"),
        ], nodes)
        concat_axes = [[(text(a, 1), get(a, 3)) for a in get(n, 5)] for n in get(self.graph, 1)][3:]
        self.assertEqual([[("axis", [2])], [("axis", [2])]], concat_axes)

    def test_a_shared_buffer_model_hands_its_fixed_size_cache_through(self) -> None:
        shared = pathlib.Path(self.tmp.name) / "shared"
        self.assertEqual(self.oracle, self.gen.write(shared, shared_buffer=True))
        (graph,) = get((shared / "model.onnx").read_bytes(), 7)
        nodes = [(text(n, 4), [v.decode() for v in get(n, 1)], text(n, 2)) for n in get(graph, 1)]
        self.assertEqual([
            ("Gather", ["successor_logits", "input_ids"], "logits"),
            ("Identity", ["past_key_values.0.key"], "present.0.key"),
            ("Identity", ["past_key_values.0.value"], "present.0.value"),
        ], nodes)
        # Present must have the past's size: DirectML writes both into one buffer.
        types = {text(v, 1): get(v, 2) for v in [*get(graph, 11), *get(graph, 12)]}
        for name in ("key", "value"):
            self.assertEqual(types[f"past_key_values.0.{name}"], types[f"present.0.{name}"])
        search = json.loads((shared / "genai_config.json").read_text(encoding="utf-8"))["search"]
        self.assertIs(True, search["past_present_share_buffer"])
        self.assertIs(False, self.config("genai_config.json")["search"]["past_present_share_buffer"])

    def test_the_config_names_the_graph_inputs_and_outputs(self) -> None:
        inputs = [text(v, 1) for v in get(self.graph, 11)]
        outputs = [text(v, 1) for v in get(self.graph, 12)]
        decoder = self.config("genai_config.json")["model"]["decoder"]
        named_in = [decoder["inputs"][k] for k in ("input_ids", "attention_mask")]
        named_in += [decoder["inputs"][k] % 0 for k in ("past_key_names", "past_value_names")]
        named_out = [decoder["outputs"]["logits"]]
        named_out += [decoder["outputs"][k] % 0 for k in ("present_key_names", "present_value_names")]
        self.assertEqual(inputs, named_in)
        self.assertEqual(outputs, named_out)
        self.assertEqual(1, decoder["num_hidden_layers"])

    def test_the_context_holds_a_run_to_the_end_token(self) -> None:
        context = self.config("genai_config.json")["model"]["context_length"]
        self.assertGreaterEqual(context, len("\u00ff".encode()) + 0x100 - 0xBF)
        self.assertEqual(context, self.config("tokenizer_config.json")["model_max_length"])

    def test_every_logit_row_picks_the_successor(self) -> None:
        tensors = {text(t, 8): t for t in get(self.graph, 5)}
        table = tensors["successor_logits"]
        vocab = self.gen.VOCAB
        self.assertEqual([vocab, vocab], get(table, 1))
        (raw,) = get(table, 9)
        rows = struct.unpack(f"<{vocab * vocab}f", raw)
        picks = [max(range(vocab), key=lambda c, r=r: rows[r * vocab + c]) for r in range(vocab)]
        self.assertEqual([min(r + 1, 256) for r in range(vocab)], picks)

    def test_byte_tokens_are_their_byte_values(self) -> None:
        vocab = self.config("tokenizer.json")["model"]["vocab"]
        self.assertEqual(257, len(vocab))
        self.assertEqual(257, len(set(vocab.values())))
        spots = (vocab["a"], vocab["\u0120"], vocab["\u0100"], vocab["\u0143"], vocab["<|endoftext|>"])
        self.assertEqual((97, 32, 0, 0xAD, 256), spots)
        self.assertEqual("GPT2Tokenizer", self.config("tokenizer_config.json")["tokenizer_class"])

    def test_a_continuation_off_the_rule_is_refused(self) -> None:
        with mock.patch.object(self.gen, "CONTINUATION", "dxfg"), \
                self.assertRaisesRegex(AssertionError, "successor rule"):
            self.gen.write(pathlib.Path(self.tmp.name) / "broken")

    def test_the_check_mode_reports_its_verdict(self) -> None:
        run = subprocess.run([sys.executable, "-I", str(GENERATOR), "--out", str(self.out), "--check"],
                             capture_output=True, text=True, check=False)
        shared = subprocess.run([sys.executable, "-I", str(GENERATOR), "--out", str(self.out), "--shared-buffer", "--check"],
                                capture_output=True, text=True, check=False)
        search = self.config("genai_config.json")["search"]
        self.assertIs(True, search["past_present_share_buffer"], "the option reached the config")
        for ran in (run, shared):
            if importlib.util.find_spec("onnxruntime_genai") is None:
                self.assertEqual(2, ran.returncode, ran.stderr)
                self.assertIn("TINY-GENAI NO-GENAI", ran.stderr)
            else:
                self.assertEqual(0, ran.returncode, ran.stderr)
                self.assertIn("TINY-GENAI OK: 'abc' -> 'defg'", ran.stdout)

    def test_a_host_without_genai_refuses_the_check(self) -> None:
        # The child blocks the import itself, so this branch runs wherever GenAI is installed, too.
        block = ("import sys; sys.modules['onnxruntime_genai'] = None; "
                 "sys.argv = sys.argv[1:]; import runpy; runpy.run_path(sys.argv[0], run_name='__main__')")
        run = subprocess.run([sys.executable, "-I", "-c", block, str(GENERATOR), "--out", str(self.out), "--check"],
                             capture_output=True, text=True, check=False)
        self.assertEqual(2, run.returncode, run.stderr)
        self.assertIn("TINY-GENAI NO-GENAI", run.stderr)


class FakeGenerator:
    """Just enough of GenAI's generator for the check mode: the successor rule and chosen hidden rows."""

    def __init__(self, rows: list[list[float]]) -> None:
        self.rows, self.last = rows, 0

    def append_tokens(self, tokens: list[int]) -> None:
        self.last = tokens[-1]

    def is_done(self) -> bool:
        return self.last >= ord("g")

    def generate_next_token(self) -> None:
        self.last += 1

    def get_next_tokens(self) -> list[int]:
        return [self.last]

    def get_output(self, name: str) -> list[list[list[float]]]:
        if name != "hidden_states":
            raise AssertionError(name)
        return [self.rows]


def fake_genai(rows: list[list[float]]) -> SimpleNamespace:
    """A stand-in `onnxruntime_genai` answering every decode correctly and pooling from `rows`."""
    tokenizer = mock.Mock()
    tokenizer.encode = lambda text: list(text.encode())
    tokenizer.decode = lambda tokens: bytes(tokens).decode()
    tokenizer.apply_chat_template = lambda messages, add_generation_prompt: json.loads(messages)[0]["content"]
    return SimpleNamespace(
        Model=lambda path: path,
        Tokenizer=lambda model: tokenizer,
        GeneratorParams=lambda model: mock.Mock(),
        Generator=lambda model, params: FakeGenerator(rows),
    )


class HiddenStates(unittest.TestCase):
    def setUp(self) -> None:
        self.gen = load()
        self.tmp = tempfile.TemporaryDirectory()
        self.out = pathlib.Path(self.tmp.name) / "model"
        self.oracle = self.gen.write(self.out, hidden_states=True)
        (self.graph,) = get((self.out / "model.onnx").read_bytes(), 7)

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def test_the_oracle_is_the_unit_mean_of_the_prompts_rows(self) -> None:
        # 97, 98 and 99 in base 4 plus one; their mean is [2, 3, 1, 3], of length sqrt(23).
        self.assertEqual([2.0, 3.0, 1.0, 2.0], self.gen.hidden_row(97))
        for got, want in zip(self.oracle["embedding"], (2, 3, 1, 3), strict=True):
            self.assertAlmostEqual(want / 23 ** 0.5, got)

    def test_the_graph_outputs_a_table_row_per_token(self) -> None:
        nodes = [(text(n, 4), [v.decode() for v in get(n, 1)], text(n, 2)) for n in get(self.graph, 1)]
        self.assertIn(("Gather", ["hidden_table", "input_ids"], "hidden_states"), nodes)
        self.assertIn("hidden_states", [text(v, 1) for v in get(self.graph, 12)])
        table = {text(t, 8): t for t in get(self.graph, 5)}["hidden_table"]
        vocab, size = self.gen.VOCAB, self.gen.HEAD_SIZE
        self.assertEqual([vocab, size], get(table, 1))
        (raw,) = get(table, 9)
        rows = struct.unpack(f"<{vocab * size}f", raw)
        self.assertEqual(self.gen.hidden_row(98), list(rows[98 * size:99 * size]))

    def test_no_two_byte_tokens_share_a_row(self) -> None:
        rows = {tuple(self.gen.hidden_row(byte)) for byte in range(self.gen.BYTE_TOKENS)}
        self.assertEqual(self.gen.BYTE_TOKENS, len(rows))

    def test_the_config_names_the_output(self) -> None:
        config = json.loads((self.out / "genai_config.json").read_text(encoding="utf-8"))
        self.assertEqual("hidden_states", config["model"]["decoder"]["outputs"]["hidden_states"])

    def test_the_plain_model_has_neither_the_output_nor_the_oracle_field(self) -> None:
        plain = pathlib.Path(self.tmp.name) / "plain"
        oracle = self.gen.write(plain)
        self.assertNotIn("embedding", oracle)
        (graph,) = get((plain / "model.onnx").read_bytes(), 7)
        self.assertNotIn("hidden_states", [text(v, 1) for v in get(graph, 12)])
        config = json.loads((plain / "genai_config.json").read_text(encoding="utf-8"))
        self.assertNotIn("hidden_states", config["model"]["decoder"]["outputs"])

    def test_the_check_mode_grades_the_pooled_output(self) -> None:
        good = [self.gen.hidden_row(byte) for byte in b"abc"]
        with mock.patch.object(self.gen.importlib, "import_module", return_value=fake_genai(good)):
            self.assertEqual([], self.gen.check(self.out))
        with mock.patch.object(self.gen.importlib, "import_module", return_value=fake_genai([[1.0, 0.0, 0.0, 0.0]])):
            (problem,) = self.gen.check(self.out)
        self.assertIn("hidden_states pooled to", problem)


if __name__ == "__main__":
    unittest.main(verbosity=2)
